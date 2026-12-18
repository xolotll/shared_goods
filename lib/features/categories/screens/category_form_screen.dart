import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/feedback.dart';
import '../../../domain/failures.dart';
import '../../../domain/models/characteristic.dart';
import '../../../domain/models/characteristic_draft.dart';
import '../category_templates.dart';
import '../widgets/characteristic_sheet.dart';

/// Создание или редактирование категории.
///
/// При создании можно взять готовый шаблон («Техника», «Квартира / Аренда»,
/// «Одежда / Обувь», «Рестораны / Доставка», «Авто») — и отредактировать
/// набор характеристик до или после сохранения.
class CategoryFormScreen extends ConsumerStatefulWidget {
  const CategoryFormScreen({super.key, required this.groupId, this.categoryId});

  final String groupId;
  final String? categoryId;

  bool get isEditing => categoryId != null;

  @override
  ConsumerState<CategoryFormScreen> createState() => _CategoryFormScreenState();
}

class _CharRow {
  _CharRow(this.draft, {required this.wasInCategory});

  CharacteristicDraft draft;
  bool wasInCategory;
}

class _CategoryFormScreenState extends ConsumerState<CategoryFormScreen> {
  final _name = TextEditingController();
  String _emoji = '📦';
  final List<_CharRow> _rows = [];
  final Set<String> _originalIds = {};
  bool _busy = false;
  bool _nameTouched = false;

  @override
  void initState() {
    super.initState();
    if (widget.isEditing) {
      final repo = ref.read(catalogRepositoryProvider);
      final category = repo.categoryById(widget.categoryId!);
      if (category != null) {
        _name.text = category.name;
        _emoji = category.emoji;
        _nameTouched = true;
        for (final id in category.characteristicIds) {
          final c = repo.characteristicById(id);
          if (c == null) continue;
          _originalIds.add(id);
          _rows.add(
            _CharRow(
              CharacteristicDraft(
                name: c.name,
                type: c.type,
                infoKind: c.infoKind,
                scale: c.scale,
                weight: c.weight,
                existingId: c.id,
              ),
              wasInCategory: true,
            ),
          );
        }
      }
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _applyTemplate(CategoryTemplate template) {
    setState(() {
      _emoji = template.emoji;
      if (!_nameTouched && !template.isEmptyTemplate) {
        _name.text = template.name;
      }
      _rows
        ..clear()
        ..addAll(
          template.characteristics.map(
            (d) => _CharRow(d.copyWith(), wasInCategory: false),
          ),
        );
    });
  }

  Future<void> _save() async {
    if (_busy) return;
    if (_name.text.trim().isEmpty) {
      showErrorSnackBar(
        context,
        const ValidationFailure('Введите название категории'),
      );
      return;
    }
    setState(() => _busy = true);
    final repo = ref.read(catalogRepositoryProvider);
    try {
      if (widget.isEditing) {
        final categoryId = widget.categoryId!;
        await repo.renameCategory(
          categoryId: categoryId,
          name: _name.text,
          emoji: _emoji,
        );
        // Обновить существующие.
        for (final row in _rows) {
          final id = row.draft.existingId;
          if (id == null) continue;
          await repo.updateCharacteristic(
            characteristicId: id,
            draft: row.draft,
          );
        }
        // Открепить удаленные из списка.
        final presentIds = _rows
            .map((r) => r.draft.existingId)
            .whereType<String>()
            .toSet();
        for (final id in _originalIds.difference(presentIds)) {
          await repo.detachCharacteristicFromCategory(
            categoryId: categoryId,
            characteristicId: id,
          );
        }
        // Добавить новые.
        for (final row in _rows.where((r) => r.draft.existingId == null)) {
          await repo.attachCharacteristicToCategory(
            categoryId: categoryId,
            draft: row.draft,
          );
        }
      } else {
        await repo.createCategory(
          groupId: widget.groupId,
          name: _name.text,
          emoji: _emoji,
          characteristics: _rows.map((r) => r.draft).toList(growable: false),
        );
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
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEditing ? 'Категория' : 'Новая категория'),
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
          if (!widget.isEditing) ...[
            Text(
              'Шаблоны — можно отредактировать как угодно',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            // Высота карточек шаблона — по содержимому (Row), а не
            // фиксированная: при крупном системном шрифте текст выше
            // прежних 84px, и жесткий контейнер давал бы
            // «pixel overflowed on the bottom».
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final template in CategoryTemplates.catalog)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _applyTemplate(template),
                        child: Container(
                          width: 120,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer.withValues(
                              alpha: 0.5,
                            ),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                template.emoji,
                                style: const TextStyle(fontSize: 22),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                template.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => _nameTouched = true,
            decoration: InputDecoration(
              labelText: 'Название категории',
              prefixIcon: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  _emoji,
                  style: const TextStyle(fontSize: 22),
                  textAlign: TextAlign.center,
                ),
              ),
              suffixIcon: IconButton(
                tooltip: 'Выбрать иконку',
                onPressed: _pickEmoji,
                icon: const Icon(Icons.emoji_emotions_outlined),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Характеристики (${_rows.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: _addCharacteristic,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Добавить'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (_rows.isEmpty)
            Text(
              'Оценочные характеристики («Шкала 1–5», «Шкала 1–10», «Да/Нет») '
              'участвуют в расчете рейтинга, справочные («Цена», «Ссылка») — '
              'просто показываются в карточке товара.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            )
          else
            ..._rows.map((row) => _rowTile(context, row)),
        ],
      ),
    );
  }

  Widget _rowTile(BuildContext context, _CharRow row) {
    final scheme = Theme.of(context).colorScheme;
    final typeLabel = switch (row.draft.type) {
      CharacteristicType.scale5 => 'Шкала 1–5',
      CharacteristicType.scale10 => 'Шкала 1–10',
      CharacteristicType.yesNo =>
        'Да/Нет (Да=${row.draft.scale >= 10 ? 10 : 5}, '
            'Нет=${row.draft.scale >= 10 ? 0 : 1})',
      CharacteristicType.info =>
        'Справочное: ${_infoLabel(row.draft.infoKind)}',
    };
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        onTap: () => _editCharacteristic(row),
        title: Text(row.draft.name),
        subtitle: Text(
          typeLabel,
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (row.draft.type != CharacteristicType.info)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '×${row.draft.weight.toString().replaceAll('.', ',')}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            IconButton(
              tooltip: row.wasInCategory
                  ? 'Открепить от категории'
                  : 'Убрать из списка',
              onPressed: () => setState(() => _rows.remove(row)),
              icon: const Icon(Icons.close_rounded, size: 20),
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

  Future<void> _addCharacteristic() {
    return showCharacteristicSheet(
      context,
      onSave: (draft) =>
          setState(() => _rows.add(_CharRow(draft, wasInCategory: false))),
    );
  }

  Future<void> _editCharacteristic(_CharRow row) {
    return showCharacteristicSheet(
      context,
      initial: row.draft,
      onSave: (draft) => setState(() => row.draft = draft),
    );
  }

  Future<void> _pickEmoji() async {
    const emojis = [
      '📦',
      '📱',
      '💻',
      '🏠',
      '👕',
      '🍕',
      '🚗',
      '🛒',
      '🎁',
      '📚',
      '🎮',
      '🎧',
      '🛠️',
      '🪑',
      '🧴',
      '🥫',
      '🐶',
      '🌱',
      '⚽',
      '🎨',
    ];
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Иконка категории'),
        content: SizedBox(
          width: 300,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in emojis)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => Navigator.of(dialogContext).pop(e),
                  child: Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(e, style: const TextStyle(fontSize: 22)),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Отмена'),
          ),
        ],
      ),
    );
    if (picked != null) setState(() => _emoji = picked);
  }
}
