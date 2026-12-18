import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/feedback.dart';
import '../../../core/ui/widgets/common_widgets.dart';
import '../../../domain/models/product.dart';
import '../../auth/providers.dart';
import '../../categories/providers.dart';
import '../../groups/providers.dart';
import '../../ratings/rating_math.dart';
import '../../ratings/rating_summary.dart';
import '../providers.dart';
import 'product_card.dart';
import 'product_detail_screen.dart';
import 'product_form_screen.dart';

enum ProductSortMode {
  newest('Сначала новые'),
  groupRating('По общей оценке'),
  personalRating('По моей оценке'),
  disputedFirst('Спорные вначале');

  const ProductSortMode(this.label);
  final String label;
}

/// Вкладка «Товары»: поиск, фильтры, сортировка, карточки.
class ProductsTab extends ConsumerStatefulWidget {
  const ProductsTab({super.key, required this.groupId});

  final String groupId;

  @override
  ConsumerState<ProductsTab> createState() => _ProductsTabState();
}

class _ProductsTabState extends ConsumerState<ProductsTab> {
  final _search = TextEditingController();
  String? _categoryFilter;
  bool _onlyUnrated = false;
  ProductSortMode _sort = ProductSortMode.newest;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final group = ref.watch(groupProvider(widget.groupId)).value;
    final me = ref.watch(sessionProvider).value;
    if (group == null || me == null) {
      return const Center(child: CircularProgressIndicator());
    }

    final products = ref.watch(productsProvider(widget.groupId)).value ?? [];
    final charMap = ref.watch(characteristicMapProvider(widget.groupId));
    final ratings = ref.watch(groupRatingsProvider(widget.groupId)).value ?? [];
    final categories =
        ref.watch(categoriesProvider(widget.groupId)).value ?? [];
    final categoriesById = {for (final c in categories) c.id: c};

    // Сводка по каждому товару.
    final summaries = <String, ProductRatingSummary>{};
    final byUserThenChar = RatingMath.byUserThenChar(ratings);
    for (final product in products) {
      summaries[product.id] = computeProductRatingSummary(
        product: product,
        allCharacteristics: charMap,
        ratingsByUserThenChar: byUserThenChar,
        settings: group.settings,
        currentUserId: me.id,
      );
    }

    var visible = products.where((p) {
      if (_search.text.trim().isNotEmpty &&
          !p.name.toLowerCase().contains(_search.text.trim().toLowerCase())) {
        return false;
      }
      if (_categoryFilter != null && p.categoryId != _categoryFilter) {
        return false;
      }
      if (_onlyUnrated) {
        final summary = summaries[p.id]!;
        if (!summary.notRatedByMe) return false;
      }
      return true;
    }).toList();

    int compareTo(Product a, Product b) {
      final sa = summaries[a.id]!;
      final sb = summaries[b.id]!;
      switch (_sort) {
        case ProductSortMode.newest:
          return b.createdAt.compareTo(a.createdAt);
        case ProductSortMode.groupRating:
          final ga = sa.groupScore ?? -1;
          final gb = sb.groupScore ?? -1;
          if (ga == gb) return b.createdAt.compareTo(a.createdAt);
          return gb.compareTo(ga);
        case ProductSortMode.personalRating:
          final pa = sa.personalScore ?? -1;
          final pb = sb.personalScore ?? -1;
          if (pa == pb) return b.createdAt.compareTo(a.createdAt);
          return pb.compareTo(pa);
        case ProductSortMode.disputedFirst:
          if (sa.disputed != sb.disputed) return sa.disputed ? -1 : 1;
          final ga = sa.groupScore ?? -1;
          final gb = sb.groupScore ?? -1;
          return gb.compareTo(ga);
      }
    }

    visible.sort(compareTo);

    // Pull-to-refresh: полный цикл синхронизации (очередь -> снимок).
    Future<void> refresh() => ref.read(syncServiceProvider).refresh();

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        // heroTag: null обязателен: экран группы держит вкладки в IndexedStack,
        // и два FAB с одинаковым дефолтным Hero-тегом ломают анимации
        // переходов (в т.ч. закрытие форм) исключением «multiple heroes».
        heroTag: null,
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ProductFormScreen(groupId: widget.groupId),
          ),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Товар'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: 'Поиск по названию...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                      ),
                isDense: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          // Высота ряда чипов — по содержимому (Row), а не фиксированная:
          // при крупном системном шрифте чипы выше 44px, и жесткий
          // SizedBox вызывал бы «pixel overflowed on the bottom».
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('Неоцененные мной'),
                  selected: _onlyUnrated,
                  onSelected: (v) => setState(() => _onlyUnrated = v),
                  showCheckmark: false,
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Все категории'),
                  selected: _categoryFilter == null,
                  onSelected: (_) => setState(() => _categoryFilter = null),
                  showCheckmark: false,
                ),
                for (final category in categories) ...[
                  const SizedBox(width: 8),
                  FilterChip(
                    label: Text('${category.emoji} ${category.name}'),
                    selected: _categoryFilter == category.id,
                    onSelected: (_) =>
                        setState(() => _categoryFilter = category.id),
                    showCheckmark: false,
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${visible.length} из ${products.length}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                PopupMenuButton<ProductSortMode>(
                  initialValue: _sort,
                  onSelected: (mode) => setState(() => _sort = mode),
                  itemBuilder: (_) => [
                    for (final mode in ProductSortMode.values)
                      PopupMenuItem(value: mode, child: Text(mode.label)),
                  ],
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.sort_rounded, size: 18),
                      const SizedBox(width: 4),
                      Text(
                        _sort.label,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const Icon(Icons.arrow_drop_down_rounded, size: 18),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: products.isEmpty
                ? PullToRefreshBox(
                    onRefresh: refresh,
                    child: _emptyForNoProducts(context),
                  )
                : visible.isEmpty
                ? PullToRefreshBox(
                    onRefresh: refresh,
                    child: EmptyState(
                      icon: Icons.filter_alt_off_outlined,
                      title: 'Ничего не нашлось',
                      message:
                          'Под фильтры не попал ни один товар — попробуйте '
                          'изменить условия или добавить новый товар.',
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: refresh,
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(0, 4, 0, 96),
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final product = visible[index];
                        return ProductCard(
                          product: product,
                          summary: summaries[product.id]!,
                          category: categoriesById[product.categoryId],
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  ProductDetailScreen(productId: product.id),
                            ),
                          ),
                          onLongPress: () => _confirmDelete(context, product),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _emptyForNoProducts(BuildContext context) {
    return EmptyState(
      icon: Icons.inventory_2_outlined,
      title: 'В группе пока нет товаров',
      message:
          'Добавьте первый товар — например, из категории «Техника»: '
          'характеристики подтянутся автоматически, и каждый участник '
          'сможет выставить свои оценки.',
      actionLabel: 'Добавить товар',
      onAction: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ProductFormScreen(groupId: widget.groupId),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Product product) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Удалить «${product.name}»?'),
        content: const Text(
          'Удалятся все оценки и комментарии к этому товару.',
        ),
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
    await ref
        .read(productRepositoryProvider)
        .deleteProduct(productId: product.id);
  }
}
