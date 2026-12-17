import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/feedback.dart';
import '../../../domain/failures.dart';
import '../../../domain/models/group.dart';
import '../../auth/providers.dart';
import '../providers.dart';

/// Настройки группы: имя, скрытие оценок, порог расхождения,
/// выход из группы / удаление группы.
class GroupSettingsTab extends ConsumerWidget {
  const GroupSettingsTab({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(groupProvider(groupId)).value;
    final me = ref.watch(sessionProvider).value;
    if (group == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final isOwner = me != null && group.isOwner(me.id);

    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Название группы',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text(group.name)),
                    if (isOwner)
                      IconButton(
                        tooltip: 'Переименовать',
                        onPressed: () => _renameDialog(context, ref, group),
                        icon: const Icon(Icons.edit_outlined),
                      )
                    else
                      Icon(Icons.lock_outline_rounded,
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ],
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Оценки',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: group.settings.hideOthersRatingsUntilRated,
                  onChanged: isOwner
                      ? (v) => _updateSettings(
                          context, ref, group,
                          group.settings.copyWith(
                              hideOthersRatingsUntilRated: v))
                      : null,
                  title: const Text('Скрывать чужие оценки до выставления своей'),
                  subtitle: const Text(
                    'Участник не видит оценки других и общие средние, '
                    'пока сам не оценит все характеристики товара',
                  ),
                ),
                if (!isOwner)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Изменять настройки может только владелец группы',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ),
                const Divider(height: 32),
                Text('Порог расхождения: ${group.settings.divergenceThreshold.toStringAsFixed(0)} ${group.settings.divergenceThreshold == 3 ? 'балла' : 'баллов'}',
                    style: Theme.of(context).textTheme.bodyMedium),
                Slider(
                  value: group.settings.divergenceThreshold,
                  min: 1,
                  max: 10,
                  divisions: 9,
                  label: group.settings.divergenceThreshold.toStringAsFixed(0),
                  onChanged: isOwner
                      ? (v) => _updateSettings(context, ref, group,
                          group.settings.copyWith(divergenceThreshold: v))
                      : null,
                ),
                Text(
                  'Если личные оценки участников отличаются на это число баллов '
                  'или больше — товар помечается как «спорный».',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Column(
            children: [
              if (!isOwner)
                ListTile(
                  leading: const Icon(Icons.logout_rounded),
                  title: const Text('Выйти из группы'),
                  onTap: () => _leave(context, ref, group, me?.id),
                ),
              if (isOwner) ...[
                ListTile(
                  leading: Icon(Icons.delete_forever_rounded,
                      color: Theme.of(context).colorScheme.error),
                  title: Text(
                    'Удалить группу',
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.error),
                  ),
                  subtitle: const Text('Товары, оценки и комментарии удалятся'),
                  onTap: () => _delete(context, ref, group, me.id),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _updateSettings(
      BuildContext context, WidgetRef ref, Group group, GroupSettings settings) async {
    try {
      final me = ref.read(sessionProvider).value!;
      await ref.read(groupRepositoryProvider).updateSettings(
            groupId: group.id,
            actorId: me.id,
            settings: settings,
          );
    } on AppFailure catch (e) {
      if (context.mounted) showErrorSnackBar(context, e);
    }
  }

  Future<void> _renameDialog(
      BuildContext context, WidgetRef ref, Group group) async {
    final controller = TextEditingController(text: group.name);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Название группы'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Сохранить')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final me = ref.read(sessionProvider).value!;
      await ref.read(groupRepositoryProvider).renameGroup(
            groupId: group.id,
            actorId: me.id,
            name: controller.text,
          );
    } on AppFailure catch (e) {
      if (context.mounted) showErrorSnackBar(context, e);
    }
  }

  Future<void> _leave(
      BuildContext context, WidgetRef ref, Group group, String? userId) async {
    if (userId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Выйти из группы?'),
        content: Text('Вы потеряете доступ к «${group.name}». '
            'Ваши оценки и комментарии останутся в группе.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Остаться')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(groupRepositoryProvider).leaveGroup(
            groupId: group.id,
            userId: userId,
          );
    } on AppFailure catch (e) {
      if (context.mounted) showErrorSnackBar(context, e);
    }
  }

  Future<void> _delete(
      BuildContext context, WidgetRef ref, Group group, String userId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Удалить «${group.name}»?'),
        content: const Text(
            'Удалятся все товары, категории, оценки и комментарии этой группы. '
            'Действие необратимо.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(groupRepositoryProvider).deleteGroup(
            groupId: group.id,
            actorId: userId,
          );
    } on AppFailure catch (e) {
      if (context.mounted) showErrorSnackBar(context, e);
    }
  }
}
