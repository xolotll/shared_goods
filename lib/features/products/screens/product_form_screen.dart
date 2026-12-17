import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/app_providers.dart';
import '../../../core/storage/blob_storage.dart';
import '../../../core/ui/feedback.dart';
import '../../../core/ui/widgets/app_image.dart';
import '../../../core/utils/ids.dart';
import '../../../domain/failures.dart';
import '../../../domain/models/characteristic.dart';
import '../../../domain/models/characteristic_draft.dart';
import '../../auth/providers.dart';
import '../../categories/providers.dart';
import '../../categories/widgets/characteristic_sheet.dart';

/// Создание/редактирование товара: название, категория (характеристики
/// подтягиваются автоматически), фото, цена/ссылка/заметки,
/// «+ Добавить характеристику» — только товару или закрепить за категорией.
class ProductFormScreen extends ConsumerStatefulWidget {
  const ProductFormScreen({super.key, required this.groupId, this.productId});

  final String groupId;
  final String? productId;

  @override
  ConsumerState<ProductFormScreen> createState() => _ProductFormScreenState();
}

/// Строка-черновик характеристики в форме товара.
class _Row {
  _Row(this.draft, {required this.isFromCategory, this.pinToCategory = false});

  CharacteristicDraft draft;

  /// Уже была в товаре при открытии формы.
  final bool isFromCategory;

  /// Новая: закрепить за категорией (а не только за этим товаром).
  final bool pinToCategory;

  /// Контроллер значения для справочных характеристик.
  TextEditingController? infoController;
}

class _ProductFormScreenState extends ConsumerState<ProductFormScreen> {
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _link = TextEditingController();
  final _notes = TextEditingController();
  final _rows = <_Row>[];
  final IdGenerator _idGen = const IdGenerator();
  final Set<String> _originalIds = {};
  String _categoryId = '';
  String? _photoPath;
  bool _busy = false;
  bool _initialized = false;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _link.dispose();
    _notes.dispose();
    for (final row in _rows) {
      row.infoController?.dispose();
    }
    super.dispose();
  }

  void _initOnce() {
    if (_initialized) return;
    _initialized = true;

    if (widget.productId != null) {
      final product = ref
          .read(productRepositoryProvider)
          .productById(widget.productId!);
      if (product != null) {
        _name.text = product.name;
        _price.text = product.price ?? '';
        _link.text = product.linkUrl ?? '';
        _notes.text = product.notes ?? '';
        _categoryId = product.categoryId ?? '';
        _photoPath = product.photoPath;
        final catalog = ref.read(catalogRepositoryProvider);
        for (final id in product.characteristicIds) {
          _originalIds.add(id);
          final c = catalog.characteristicById(id);
          if (c == null) continue;
          final row = _Row(
            CharacteristicDraft(
              name: c.name,
              type: c.type,
              infoKind: c.infoKind,
              scale: c.scale,
              weight: c.weight,
              existingId: c.id,
            ),
            isFromCategory: true,
          );
          if (!c.isEvaluated) {
            row.infoController =
                TextEditingController(text: product.infoValues[id] ?? '');
          }
          _rows.add(row);
        }
      }
    } else {
      final categories =
          ref.read(categoriesProvider(widget.groupId)).value ?? [];
      _categoryId = categories.isNotEmpty ? categories.first.id : '';
    }
  }

  Future<void> _pickPhoto() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_photoPath != null)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Убрать фото'),
                onTap: () => Navigator.of(sheetContext).pop('remove'),
              ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Выбрать из галереи'),
              onTap: () => Navigator.of(sheetContext).pop('gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Сделать фото'),
              onTap: () => Navigator.of(sheetContext).pop('camera'),
            ),
          ],
        ),
      ),
    );
    if (action == null) return;
    if (action == 'remove') {
      setState(() => _photoPath = null);
      return;
    }
    try {
      final picked = await ImagePicker().pickImage(
        source:
            action == 'gallery' ? ImageSource.gallery : ImageSource.camera,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (picked == null) return;
      if (kIsWeb) {
        // В браузере локальных файлов нет. С бэкендом фото уходит на
        // сервер (его видят все участники группы), в демо-режиме — в
        // локальное хранилище браузера (IndexedDB, ссылка blob://).
        final bytes = await picked.readAsBytes();
        final ext = picked.mimeType == 'image/png' ? '.png' : '.jpg';
        if (ref.read(apiBaseUrlProvider).isNotEmpty) {
          final uploaded = await ref
              .read(photoUploaderProvider)
              .uploadBytes(bytes, 'photo$ext');
          if (uploaded == null) {
            if (mounted) {
              showErrorSnackBar(context, 'Не удалось загрузить фото на сервер');
            }
            return;
          }
          setState(() => _photoPath = uploaded);
        } else {
          final id = _idGen.newId();
          await defaultBlobStorage.put('$id$ext', bytes);
          if (mounted) {
            setState(() => _photoPath = '$kBlobPathPrefix$id$ext');
          }
        }
        return;
      }
      final dir = await getApplicationDocumentsDirectory();
      final fileName =
          'photo_${DateTime.now().millisecondsSinceEpoch}${p.extension(picked.path)}';
      final saved = await File(picked.path).copy(p.join(dir.path, fileName));
      var photoPath = saved.path;
      // С подключенным бэкендом фото грузим на сервер, чтобы его видели
      // все участники группы; без сети/сервера остается локальная копия.
      if (ref.read(apiBaseUrlProvider).isNotEmpty) {
        final uploaded = await ref
            .read(photoUploaderProvider)
            .upload(saved.path);
        if (uploaded != null) photoPath = uploaded;
      }
      setState(() => _photoPath = photoPath);
    } catch (e) {
      if (mounted) {
        showErrorSnackBar(context, 'Не удалось сохранить фото: $e');
      }
    }
  }

  Future<void> _addCharacteristic() {
    final hasCategory = _categoryId.isNotEmpty;
    return showCharacteristicSheet(
      context,
      extraActionLabel: hasCategory
          ? 'Закрепить за категорией «${_categoryName()}»'
          : null,
      onExtraAction: hasCategory
          ? (draft) => _addRow(draft, pinToCategory: true)
          : null,
      onSave: (draft) => _addRow(draft, pinToCategory: false),
    );
  }

  void _addRow(CharacteristicDraft draft, {required bool pinToCategory}) {
    final row = _Row(draft, isFromCategory: false, pinToCategory: pinToCategory);
    if (draft.type == CharacteristicType.info) {
      row.infoController = TextEditingController();
    }
    setState(() => _rows.add(row));
  }

  String _categoryName() {
    final categories = ref.read(categoriesProvider(widget.groupId)).value ?? [];
    for (final c in categories) {
      if (c.id == _categoryId) return c.name;
    }
    return '';
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty) {
      showErrorSnackBar(
          context, const ValidationFailure('Введите название товара'));
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(productRepositoryProvider);
    final userId = ref.read(sessionProvider).value?.id;
    final categoryId = _categoryId.isEmpty ? null : _categoryId;
    try {
      if (userId == null) {
        throw const AccessDeniedFailure('Сессия истекла — войдите снова');
      }

      if (widget.productId == null) {
        final product = await repo.createProduct(
          groupId: widget.groupId,
          createdById: userId,
          name: _name.text,
          categoryId: categoryId,
          photoPath: _photoPath,
          price: _price.text,
          linkUrl: _link.text,
          notes: _notes.text,
        );
        // Новые характеристики: «на лету» (в т.ч. закрепление за категорией).
        for (final row in _rows.where((r) => r.draft.existingId == null)) {
          final entity = await repo.addCharacteristicToProduct(
            productId: product.id,
            draft: row.draft,
            pinToCategory: row.pinToCategory,
          );
          final controller = row.infoController;
          if (controller != null && controller.text.trim().isNotEmpty) {
            await repo.setInfoValue(
              productId: product.id,
              characteristicId: entity.id,
              value: controller.text,
            );
          }
        }
      } else {
        final productId = widget.productId!;
        await repo.updateProduct(
          productId: productId,
          name: _name.text,
          categoryId: categoryId,
          photoPath: _photoPath,
          price: _price.text,
          linkUrl: _link.text,
          notes: _notes.text,
          infoValues: {
            for (final row in _rows)
              if (row.draft.existingId != null &&
                  row.infoController != null &&
                  row.infoController!.text.trim().isNotEmpty)
                row.draft.existingId!: row.infoController!.text.trim(),
          },
        );
        // Новые строки.
        for (final row in _rows.where((r) => r.draft.existingId == null)) {
          final entity = await repo.addCharacteristicToProduct(
            productId: productId,
            draft: row.draft,
            pinToCategory: row.pinToCategory,
          );
          final controller = row.infoController;
          if (controller != null && controller.text.trim().isNotEmpty) {
            await repo.setInfoValue(
              productId: productId,
              characteristicId: entity.id,
              value: controller.text,
            );
          }
        }
        // Убранные строки (по исходному набору характеристик товара).
        final presentIds =
            _rows.map((r) => r.draft.existingId).whereType<String>().toSet();
        for (final id in _originalIds.difference(presentIds)) {
          await repo.removeCharacteristicFromProduct(
              productId: productId, characteristicId: id);
        }
      }
      if (mounted) Navigator.of(context).pop();
    } on AppFailure catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _initOnce();
    final scheme = Theme.of(context).colorScheme;
    final categories = ref.watch(categoriesProvider(widget.groupId)).value ?? [];

    final evaluatedCount = _rows
        .where((r) => r.draft.type != CharacteristicType.info)
        .length;

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.productId == null ? 'Новый товар' : 'Редактирование'),
        actions: [
          // ВАЖНО: в AppBar ширина не ограничена (Row), поэтому глобальный
          // стиль кнопок (мин. ширина = Size.fromHeight -> бесконечность)
          // здесь вызывает ошибку layout. Компактный стиль обязателен.
          FilledButton.tonal(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size(64, 40)),
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Сохранить'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          GestureDetector(
            onTap: _pickPhoto,
            child: Container(
              height: 150,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(16),
                image: photoImageProvider(_photoPath) == null
                    ? null
                    : DecorationImage(
                        image: photoImageProvider(_photoPath)!,
                        fit: BoxFit.cover,
                      ),
              ),
              child: photoImageProvider(_photoPath) == null
                  ? Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: CircleAvatar(
                          radius: 16,
                          backgroundColor:
                              scheme.surface.withValues(alpha: 0.8),
                          child: const Icon(Icons.edit_rounded, size: 18),
                        ),
                      ),
                    )
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_a_photo_outlined,
                            size: 36, color: scheme.outline),
                        const SizedBox(height: 6),
                        Text('Добавить фото (опционально)',
                            style: TextStyle(color: scheme.outline)),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Название товара',
              prefixIcon: Icon(Icons.shopping_bag_outlined),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _categoryId,
            decoration: const InputDecoration(
              labelText: 'Категория',
              prefixIcon: Icon(Icons.category_outlined),
            ),
            items: [
              const DropdownMenuItem<String>(
                value: '',
                child: Text('Без категории'),
              ),
              for (final category in categories)
                DropdownMenuItem(
                  value: category.id,
                  child: Text('${category.emoji} ${category.name}'),
                ),
            ],
            onChanged: (v) => setState(() => _categoryId = v ?? ''),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            decoration: const InputDecoration(
              labelText: 'Цена (опционально)',
              prefixIcon: Icon(Icons.payments_outlined),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _link,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Ссылка (опционально)',
              prefixIcon: Icon(Icons.link_rounded),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Заметка (опционально)',
              prefixIcon: Icon(Icons.sticky_note_2_outlined),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text('Характеристики и оценки ($evaluatedCount)',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              TextButton.icon(
                onPressed: _addCharacteristic,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Добавить'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Характеристики выбранной категории подтягиваются в товар '
            'автоматически. Новую можно добавить только этому товару '
            'или закрепить за категорией целиком.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 8),
          if (_rows.isEmpty)
            Text(
              _categoryId.isEmpty
                  ? 'У товара нет категории — добавьте характеристики вручную.'
                  : 'Характеристики появятся при сохранении.',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            ..._rows.map((row) => _rowTile(context, row)),
        ],
      ),
    );
  }

  Widget _rowTile(BuildContext context, _Row row) {
    final scheme = Theme.of(context).colorScheme;
    final typeLabel = switch (row.draft.type) {
      CharacteristicType.scale5 => 'Шкала 1–5',
      CharacteristicType.scale10 => 'Шкала 1–10',
      CharacteristicType.yesNo => 'Да/Нет',
      CharacteristicType.info => 'Справочное (${_infoLabel(row.draft.infoKind)})',
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          children: [
            ListTile(
              dense: true,
              // Характеристику из категории редактируют в самой категории.
              onTap: row.isFromCategory
                  ? null
                  : () => showCharacteristicSheet(
                        context,
                        initial: row.draft,
                        onSave: (draft) => setState(() => row.draft = draft),
                      ),
              title: Text(row.draft.name),
              subtitle: Text(
                row.isFromCategory
                    ? '$typeLabel · из категории'
                    : row.pinToCategory
                        ? '$typeLabel · закрепится за категорией'
                        : '$typeLabel · только для товара',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
              trailing: IconButton(
                tooltip: 'Убрать из товара',
                onPressed: () => setState(() => _rows.remove(row)),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
            ),
            if (row.infoController != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: TextField(
                  controller: row.infoController,
                  keyboardType: row.draft.infoKind == InfoKind.number ||
                          row.draft.infoKind == InfoKind.price
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.url,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Значение: ${_infoLabel(row.draft.infoKind)}',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _infoLabel(InfoKind kind) => switch (kind) {
        InfoKind.text => 'текст',
        InfoKind.number => 'число',
        InfoKind.price => 'цена',
        InfoKind.link => 'ссылка',
      };
}
