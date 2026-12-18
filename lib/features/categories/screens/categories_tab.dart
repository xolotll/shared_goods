import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/feedback.dart';
import '../../../core/ui/widgets/common_widgets.dart';
import '../../../domain/failures.dart';
import '../../../domain/models/category.dart';
import '../providers.dart';
import 'category_form_screen.dart';

/// Вкладка «Категории» группы.
class CategoriesTab extends ConsumerWidget {
  const CategoriesTab({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(categoriesProvider(groupId));

    // Pull-to-refresh: полный цикл синхронизации (очередь -> снимок).
    Future<void> refresh() => ref.read(syncServiceProvider).refresh();

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CategoryFormScreen(groupId: groupId),
          ),
        ),
        tooltip: 'Новая категория',
        child: const Icon(Icons.add),
      ),
      body: categoriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => PullToRefreshBox(
          onRefresh: refresh,
          child: ErrorView(
            message: 'Не удалось загрузить категории',
            onRetry: () => ref.invalidate(categoriesProvider(groupId)),
          ),
        ),
        data: (categories) {
          if (categories.isEmpty) {
            return PullToRefreshBox(
              onRefresh: refresh,
              child: EmptyState(
                icon: Icons.category_outlined,
                title: 'Категорий пока нет',
                message:
                    'Создайте первую категорию — можно из готового шаблона '
                    '(«Техника», «Квартира / Аренда», «Одежда / Обувь», '
                    '«Рестораны / Доставка», «Авто») и с любым набором характеристик.',
                actionLabel: 'Создать категорию',
                onAction: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => CategoryFormScreen(groupId: groupId),
                  ),
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
              children: [
                for (final category in categories)
                  _CategoryCard(category: category, groupId: groupId),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CategoryCard extends ConsumerWidget {
  const _CategoryCard({required this.category, required this.groupId});

  final Category category;
  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final chars = ref.watch(characteristicsProvider(groupId)).value ?? [];
    final own = chars
        .where((c) => category.characteristicIds.contains(c.id))
        .toList();
    final evaluated = own.where((c) => c.isEvaluated).length;
    final productCount =
        ref.watch(categoryProductCountProvider(category.id)).value ?? 0;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) =>
                CategoryFormScreen(groupId: groupId, categoryId: category.id),
          ),
        ),
        onLongPress: () => _confirmDelete(context, ref, category),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Text(category.emoji, style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.name,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Товаров: $productCount · '
                      'Характеристик: ${own.length} (оценочных: $evaluated)',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    if (own.isNotEmpty)
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final c in own.take(4))
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                c.name,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          if (own.length > 4)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                '+${own.length - 4}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.outline,
                                ),
                              ),
                            ),
                        ],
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

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Category category,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Удалить «${category.name}»?'),
        content: const Text(
          'Если в категории есть товары, сначала перенесите или удалите их.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref
          .read(catalogRepositoryProvider)
          .deleteCategory(categoryId: category.id);
    } on AppFailure catch (e) {
      if (context.mounted) showErrorSnackBar(context, e);
    }
  }
}
