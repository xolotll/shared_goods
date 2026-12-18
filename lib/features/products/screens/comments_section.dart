import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/feedback.dart';
import '../../../core/ui/widgets/common_widgets.dart';
import '../../../domain/failures.dart';
import '../../../domain/models/product_comment.dart';
import '../../auth/providers.dart';
import '../providers.dart';

/// Лента комментариев товара + поле ввода.
/// Редактировать и удалять можно только свои комментарии.
class CommentsSection extends ConsumerStatefulWidget {
  const CommentsSection({super.key, required this.productId});

  final String productId;

  @override
  ConsumerState<CommentsSection> createState() => _CommentsSectionState();
}

class _CommentsSectionState extends ConsumerState<CommentsSection> {
  final _input = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final me = ref.read(sessionProvider).value!;
      await ref
          .read(commentRepositoryProvider)
          .addComment(productId: widget.productId, authorId: me.id, text: text);
      _input.clear();
    } on AppFailure catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final comments =
        ref.watch(productCommentsProvider(widget.productId)).value ?? [];
    final me = ref.watch(sessionProvider).value;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Комментарии (${comments.length})',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          if (comments.isEmpty)
            Text(
              'Обсудите товар: что понравилось, что смущает, кто что голосовал.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (final comment in comments)
              _CommentTile(
                comment: comment,
                author: ref.watch(storeProvider).userById(comment.authorId),
                isMine: me?.id == comment.authorId,
                onEdit: () => _edit(comment),
                onDelete: () => _delete(comment),
              ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: 'Ваш комментарий...',
                    isDense: true,
                    suffixIcon: _sending
                        ? const Padding(
                            padding: EdgeInsets.all(10),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Отправить',
                            onPressed: _send,
                            icon: const Icon(Icons.send_rounded),
                          ),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _edit(ProductComment comment) async {
    final controller = TextEditingController(text: comment.text);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Редактирование комментария'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 4,
          decoration: const InputDecoration(hintText: 'Текст комментария'),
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
      final me = ref.read(sessionProvider).value!;
      await ref
          .read(commentRepositoryProvider)
          .updateComment(
            commentId: comment.id,
            actorId: me.id,
            text: controller.text,
          );
    } on AppFailure catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    }
  }

  Future<void> _delete(ProductComment comment) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить комментарий?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final me = ref.read(sessionProvider).value!;
      await ref
          .read(commentRepositoryProvider)
          .deleteComment(commentId: comment.id, actorId: me.id);
    } on AppFailure catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    }
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    required this.comment,
    required this.author,
    required this.isMine,
    this.onEdit,
    this.onDelete,
  });

  final ProductComment comment;
  final UserProfile? author;
  final bool isMine;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UserAvatar(user: author, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      // Flexible: длинное имя автора обрезается, а не
                      // переполняет строку («pixel overflowed on the right»).
                      Flexible(
                        child: Text(
                          (author?.name ?? 'Участник') +
                              (isMine ? ' (вы)' : ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        relativeTime(comment.createdAt) +
                            (comment.isEdited ? ' · изменён' : ''),
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const Spacer(),
                      if (isMine) ...[
                        _iconAction(
                          context,
                          Icons.edit_outlined,
                          'Изменить',
                          onEdit,
                        ),
                        _iconAction(
                          context,
                          Icons.delete_outline_rounded,
                          'Удалить',
                          onDelete,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(comment.text),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _iconAction(
    BuildContext context,
    IconData icon,
    String tooltip,
    VoidCallback? onTap,
  ) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(
        icon,
        size: 16,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
  }
}
