import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/feedback.dart';
import '../../../core/ui/widgets/common_widgets.dart';
import '../../../data/sync/sync_service.dart';
import '../../../domain/models/group.dart';
import '../../auth/providers.dart';
import '../../profile/profile_screen.dart';
import '../providers.dart';
import 'group_screen.dart';
import 'group_sheets.dart';

/// Главный экран: список групп пользователя.
class GroupsScreen extends ConsumerWidget {
  const GroupsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).value;
    if (user == null) return const Scaffold(body: SizedBox.shrink());

    final groupsAsync = ref.watch(userGroupsProvider(user.id));

    // Pull-to-refresh: полный цикл синхронизации (очередь -> снимок).
    Future<void> refresh() => ref.read(syncServiceProvider).refresh();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои группы'),
        actions: [
          const SyncStatusIcon(),
          IconButton(
            tooltip: 'Войти в группу по коду',
            onPressed: () => showJoinGroupSheet(context),
            icon: const Icon(Icons.group_add_outlined),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton(
              tooltip: 'Профиль',
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ProfileScreen())),
              icon: Hero(
                tag: 'avatar-${user.id}',
                child: UserAvatar(user: user, size: 36),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showCreateGroupSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Новая группа'),
      ),
      body: groupsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => PullToRefreshBox(
          onRefresh: refresh,
          child: ErrorView(
            message: 'Не удалось загрузить группы',
            onRetry: () => ref.invalidate(userGroupsProvider(user.id)),
          ),
        ),
        data: (groups) {
          if (groups.isEmpty) {
            return PullToRefreshBox(
              onRefresh: refresh,
              child: EmptyState(
                icon: Icons.groups_2_outlined,
                title: 'Пока нет групп',
                message:
                    'Создайте первую группу — например, «Квартира с ребятами», '
                    '«Техника» или «Рестораны» — и позовите друзей по коду приглашения.',
                actionLabel: 'Создать группу',
                onAction: () => showCreateGroupSheet(context),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
              children: [
                for (final group in groups)
                  _GroupCard(
                    group: group,
                    isOwner: group.isOwner(user.id),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => GroupScreen(groupId: group.id),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.group, required this.isOwner, this.onTap});

  final Group group;
  final bool isOwner;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.center,
                child: Text(
                  group.name.characters.first.toUpperCase(),
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            group.name,
                            style: Theme.of(context).textTheme.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isOwner) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'Вы владелец группы',
                            child: Icon(
                              Icons.workspace_premium_rounded,
                              size: 16,
                              color: scheme.tertiary,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Участников: ${group.memberIds.length}',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Индикатор состояния синхронизации (оффлайн-очередь -> «облако»).
class SyncStatusIcon extends ConsumerWidget {
  const SyncStatusIcon({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(syncStatusProvider).value ?? const SyncStatus();
    final scheme = Theme.of(context).colorScheme;

    if (status.syncing) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: scheme.primary,
          ),
        ),
      );
    }
    if (status.pendingCount > 0) {
      return IconButton(
        tooltip:
            'Не синхронизировано: ${status.pendingCount} — отправим при подключении',
        onPressed: () => ref.read(syncServiceProvider).drain(),
        icon: Icon(Icons.cloud_upload_outlined, color: scheme.tertiary),
      );
    }
    return IconButton(
      tooltip: 'Все изменения сохранены',
      onPressed: null,
      icon: Icon(Icons.cloud_done_outlined, color: scheme.outline),
    );
  }
}
