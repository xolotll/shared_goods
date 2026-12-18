import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/feedback.dart';
import '../../../core/ui/widgets/common_widgets.dart';
import '../../../domain/failures.dart';
import '../../../domain/models/group.dart';
import '../../auth/providers.dart';
import '../invite_links.dart';
import '../providers.dart';

/// Вкладка «Участники»: код приглашения + состав группы.
class GroupMembersTab extends ConsumerWidget {
  const GroupMembersTab({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(groupProvider(groupId)).value;
    final members = ref.watch(membersProvider(groupId)).value ?? [];
    final me = ref.watch(sessionProvider).value;

    if (group == null) {
      return const Center(child: CircularProgressIndicator());
    }

    // Pull-to-refresh: полный цикл синхронизации (очередь -> снимок).
    Future<void> refresh() => ref.read(syncServiceProvider).refresh();

    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
        children: [
          _InviteCard(group: group, isOwner: group.isOwner(me?.id ?? '')),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Состав группы — ${members.length}',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 4),
          for (final member in members)
            _MemberTile(
              member: member,
              isOwner: member.id == group.ownerId,
              isMe: member.id == me?.id,
            ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Демо-режим: зарегистрируйте второй аккаунт на этом же '
              'устройстве и войдите в группу по коду — так можно проверить '
              'совместные оценки и расхождения.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InviteCard extends ConsumerWidget {
  const _InviteCard({required this.group, required this.isOwner});

  final Group group;
  final bool isOwner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final code = group.inviteCode;
    // Настоящая https-ссылка на web-версию приложения: открывается в
    // любом браузере и мессенджере, а на Android с опубликованным
    // assetlinks.json — и в установленном приложении.
    final link = buildInviteLink(
      code,
      webBaseUrl: ref.watch(inviteWebBaseUrlProvider),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.vpn_key_outlined, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Код приглашения',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Передайте его друзьям — или отправьте ссылку: она откроет '
              'приложение и подставит код автоматически.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      code,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Скопировать код',
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: code));
                    showErrorSnackBar(context, 'Код скопирован');
                  },
                  icon: const Icon(Icons.copy_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    link,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.primary,
                      decoration: TextDecoration.underline,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: link));
                    showErrorSnackBar(context, 'Ссылка скопирована');
                  },
                  icon: const Icon(Icons.link_rounded, size: 16),
                  label: const Text('Ссылка'),
                ),
              ],
            ),
            if (isOwner)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () async {
                    try {
                      await ref
                          .read(groupRepositoryProvider)
                          .regenerateInviteCode(
                            groupId: group.id,
                            actorId: group.ownerId,
                          );
                    } on AppFailure catch (e) {
                      if (context.mounted) showErrorSnackBar(context, e);
                    }
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Новый код'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MemberTile extends StatelessWidget {
  const _MemberTile({
    required this.member,
    required this.isOwner,
    required this.isMe,
  });

  final UserProfile member;
  final bool isOwner;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            UserAvatar(user: member, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.name + (isMe ? ' (вы)' : ''),
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    member.email,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (isOwner)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Владелец',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onTertiaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
