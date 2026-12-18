import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/widgets/app_image.dart';
import '../../../core/ui/widgets/common_widgets.dart';
import '../../../domain/models/category.dart';
import '../../../domain/models/product.dart';
import '../../ratings/rating_summary.dart';
import '../providers.dart';

/// Карточка товара в списке: название, категория, личная и общая оценки,
/// индикатор расхождения, количество комментариев.
class ProductCard extends ConsumerWidget {
  const ProductCard({
    super.key,
    required this.product,
    required this.summary,
    required this.category,
    this.onTap,
    this.onLongPress,
  });

  final Product product;
  final ProductRatingSummary summary;
  final Category? category;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final commentCount = ref.watch(commentCountProvider(product.id)).value ?? 0;

    final groupScoreWidget = summary.hideFromMe
        ? ConstrainedBox(
            // При крупном системном шрифте подсказка не должна распирать
            // правую колонку карточки: ограничиваем ширину, текст
            // переносится на несколько строк.
            constraints: const BoxConstraints(maxWidth: 150),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.lock_outline_rounded,
                    size: 14,
                    color: scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'оцените, чтобы увидеть',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : ScoreBadge(label: 'общая', score: summary.groupScore);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              PhotoImage(
                path: product.photoPath,
                width: 56,
                height: 56,
                borderRadius: BorderRadius.circular(12),
                placeholder: _photoPlaceholder(scheme),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (category != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${category!.emoji} ${category!.name}',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          )
                        else
                          Text(
                            'Без категории',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.outline,
                            ),
                          ),
                        if (!summary.hideFromMe && summary.disputed)
                          DivergenceBadge(
                            divergence: summary.divergence,
                            compact: true,
                          ),
                        if (summary.evaluatedCount > 0 &&
                            summary.myRatedCount < summary.evaluatedCount)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.errorContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              'мною оценено ${summary.myRatedCount}/${summary.evaluatedCount}',
                              style: TextStyle(
                                fontSize: 11,
                                color: scheme.onErrorContainer,
                              ),
                            ),
                          ),
                        if (commentCount > 0)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 12,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                '$commentCount',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ScoreBadge(label: 'моя', score: summary.personalScore),
                  const SizedBox(height: 6),
                  groupScoreWidget,
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photoPlaceholder(ColorScheme scheme) => Container(
    width: 56,
    height: 56,
    decoration: BoxDecoration(
      color: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(Icons.inventory_2_outlined, color: scheme.outline),
  );
}
