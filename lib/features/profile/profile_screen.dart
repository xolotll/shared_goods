import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/app_providers.dart';
import '../../core/config/app_config.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/ui/feedback.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/widgets/common_widgets.dart';
import '../../core/utils/ids.dart';
import '../../domain/failures.dart';
import '../auth/providers.dart';
import '../groups/providers.dart';
import '../groups/screens/group_screen.dart';

/// Профиль: аватар, имя, email, список групп, выход из аккаунта.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _busy = false;
  final IdGenerator _idGen = const IdGenerator();

  Future<void> _editName() async {
    final user = ref.read(sessionProvider).value;
    if (user == null) return;
    final controller = TextEditingController(text: user.name);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Как вас зовут?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(authRepositoryProvider)
          .updateProfile(name: controller.text);
    } on AppFailure catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    }
  }

  Future<void> _pickAvatar() async {
    final user = ref.read(sessionProvider).value;
    if (user == null) return;
    final picked = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 600,
      imageQuality: 80,
    );
    if (picked == null) return;
    try {
      if (kIsWeb) {
        // В браузере локальных файлов нет: аватар — на бэкенд (если
        // настроен) или в локальное хранилище браузера (демо-режим).
        final bytes = await picked.readAsBytes();
        final ext = picked.mimeType == 'image/png' ? '.png' : '.jpg';
        String photoUrl;
        if (ref.read(apiBaseUrlProvider).isNotEmpty) {
          final uploaded = await ref
              .read(photoUploaderProvider)
              .uploadBytes(bytes, 'avatar$ext');
          if (uploaded == null) {
            if (mounted) {
              showErrorSnackBar(context, 'Не удалось загрузить фото на сервер');
            }
            return;
          }
          photoUrl = uploaded;
        } else {
          final id = _idGen.newId();
          await defaultBlobStorage.put('$id$ext', bytes);
          photoUrl = '$kBlobPathPrefix$id$ext';
        }
        await ref
            .read(authRepositoryProvider)
            .updateProfile(photoUrl: photoUrl);
        if (mounted) setState(() {});
        return;
      }
      final dir = await getApplicationDocumentsDirectory();
      final fileName =
          'avatar_${DateTime.now().millisecondsSinceEpoch}${p.extension(picked.path)}';
      final saved = await File(picked.path).copy(p.join(dir.path, fileName));
      var photoUrl = saved.path;
      // С подключенным бэкендом аватар грузится на сервер (виден всем).
      if (ref.read(apiBaseUrlProvider).isNotEmpty) {
        final uploaded = await ref
            .read(photoUploaderProvider)
            .upload(saved.path);
        if (uploaded != null) photoUrl = uploaded;
      }
      await ref.read(authRepositoryProvider).updateProfile(photoUrl: photoUrl);
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showErrorSnackBar(context, 'Не удалось сохранить фото: $e');
    }
  }

  /// Настройка «Сервер»: адрес Go-бэкенда меняется без пересборки.
  ///
  /// Пустая строка — принудительный демо-режим (данные только на
  /// устройстве); кнопка «Вернуть из сборки» откатывает к адресу,
  /// зашитому при компиляции.
  Future<void> _editServerUrl() async {
    final controller = TextEditingController(
      text: ref.read(apiBaseUrlProvider),
    );
    final result = await showDialog<String?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Сервер'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Адрес сервера',
                hintText: '192.168.1.2:8080',
                helperText: 'Пусто — демо-режим (без синхронизации)',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'При смене адреса несинхронизированные изменения сбрасываются; '
              'если аккаунт на другом сервере — войдите заново.',
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('reset'),
            child: const Text('Вернуть из сборки'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(null),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null || !mounted) return;
    final url = result == 'reset' ? AppConfig.apiBaseUrl : result;
    await ref.read(setApiBaseUrlProvider)(url);
    if (!mounted) return;
    showErrorSnackBar(context, 'Адрес сервера обновлён');
    // Сессия могла стать недействительной (другой сервер) —
    // возвращаемся на корневой экран: там логин или список групп.
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _signOut() async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Выйти из аккаунта?'),
        content: const Text('Сессия завершится на этом устройстве.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(authRepositoryProvider).signOut();
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).value;
    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final groups = ref.watch(userGroupsProvider(user.id)).value ?? [];
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Профиль')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Hero(
                    tag: 'avatar-${user.id}',
                    child: GestureDetector(
                      onTap: _pickAvatar,
                      child: Stack(
                        children: [
                          UserAvatar(user: user, size: 96),
                          if (user.photoUrl == null)
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: CircleAvatar(
                                radius: 16,
                                backgroundColor: scheme.primary,
                                child: Icon(
                                  Icons.photo_camera_outlined,
                                  size: 16,
                                  color: scheme.onPrimary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          user.name,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Изменить имя',
                        onPressed: _editName,
                        icon: const Icon(Icons.edit_outlined, size: 18),
                      ),
                    ],
                  ),
                  Text(
                    user.email,
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
            child: Text(
              'Мои группы (${groups.length})',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          for (final group in groups)
            Card(
              child: ListTile(
                leading: Text(
                  group.name.characters.first.toUpperCase(),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: scheme.primary,
                  ),
                ),
                title: Text(group.name),
                subtitle: Text(
                  'Участников: ${group.memberIds.length}'
                  '${group.isOwner(user.id) ? ' · вы владелец' : ''}',
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: scheme.onSurfaceVariant,
                ),
                onTap: () => Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => GroupScreen(groupId: group.id),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Сервер'),
                  subtitle: Text(
                    ref.watch(apiBaseUrlProvider).isEmpty
                        ? 'Демо-режим (данные на устройстве)'
                        : ref.watch(apiBaseUrlProvider),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: scheme.onSurfaceVariant,
                  ),
                  onTap: _editServerUrl,
                ),
              ],
            ),
          ),
          _ThemeCard(
            selectedArgb: ref.watch(themeSeedProvider),
            onSelect: (argb) => ref.read(setThemeSeedColorProvider)(argb),
          ),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.logout_rounded),
                  title: const Text('Выйти из аккаунта'),
                  onTap: _busy ? null : _signOut,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Text(
              'Режим синхронизации зависит от адреса сервера (Профиль → '
              '«Сервер»). Подключение Firebase/Supabase — точками расширения '
              'репозиториев, см. README.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.outline),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

/// Настройка «Оформление»: выбор основного цвета приложения.
///
/// Цвет применяется мгновенно (тема пересобирается в MaterialApp) и
/// сохраняется в настройках устройства.
class _ThemeCard extends StatelessWidget {
  const _ThemeCard({required this.selectedArgb, required this.onSelect});

  final int selectedArgb;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.palette_outlined, size: 20, color: scheme.primary),
                const SizedBox(width: 10),
                Text(
                  'Основной цвет',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Кнопки, акценты и индикаторы — применяется сразу',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final preset in seedColorPresets)
                  _SeedColorSwatch(
                    preset: preset,
                    selected: preset.argb == selectedArgb,
                    onTap: () => onSelect(preset.argb),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Кружок-пресет основного цвета; выбранный — с галочкой и обводкой.
class _SeedColorSwatch extends StatelessWidget {
  const _SeedColorSwatch({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final SeedColorPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: preset.label,
      button: true,
      selected: selected,
      child: Tooltip(
        message: preset.label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: preset.color,
              border: Border.all(
                color: selected ? scheme.onSurface : Colors.transparent,
                width: 2.5,
              ),
            ),
            alignment: Alignment.center,
            child: selected
                ? Icon(Icons.check_rounded, size: 22, color: scheme.surface)
                : null,
          ),
        ),
      ),
    );
  }
}
