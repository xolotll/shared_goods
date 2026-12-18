import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/widgets/app_image.dart';
import '../../../core/ui/widgets/common_widgets.dart';
import '../../../domain/models/characteristic.dart';
import '../../../domain/models/product.dart';
import '../../../domain/models/rating.dart';
import '../../auth/providers.dart';
import '../../categories/providers.dart';
import '../../groups/providers.dart';
import '../../ratings/rating_math.dart';
import '../../ratings/rating_summary.dart';
import '../providers.dart';
import 'comments_section.dart';
import 'product_form_screen.dart';
import '../widgets/rating_field.dart';

/// Карточка товара: характеристики с полями своей оценки, чужие оценки,
/// личный и общий баллы, индикатор расхождения, справочные значения,
/// комментарии.
class ProductDetailScreen extends ConsumerWidget {
  const ProductDetailScreen({super.key, required this.productId});

  final String productId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final product = ref.watch(productProvider(productId)).value;
    final me = ref.watch(sessionProvider).value;
    if (product == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final group = ref.watch(groupProvider(product.groupId)).value;
    final meNonNull = me;
    if (group == null || meNonNull == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final charMap = ref.watch(characteristicMapProvider(product.groupId));
    final members = ref.watch(membersProvider(product.groupId)).value ?? [];
    final ratings = ref.watch(productRatingsProvider(productId)).value ?? [];

    final byUserThenChar = RatingMath.byUserThenChar(ratings);
    final summary = computeProductRatingSummary(
      product: product,
      allCharacteristics: charMap,
      ratingsByUserThenChar: byUserThenChar,
      settings: group.settings,
      currentUserId: meNonNull.id,
    );

    final evaluated = RatingMath.evaluatedOf(product, charMap);
    final info = RatingMath.infoOf(product, charMap);
    final category = ref
        .watch(categoriesProvider(product.groupId))
        .value
        ?.where((c) => c.id == product.categoryId)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: 'Редактировать товар',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ProductFormScreen(
                  groupId: product.groupId,
                  productId: product.id,
                ),
              ),
            ),
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        // Pull-to-refresh: полный цикл синхронизации (очередь -> снимок).
        onRefresh: () => ref.read(syncServiceProvider).refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
          children: [
            _Header(product: product, categoryEmoji: category?.emoji),
            _SummaryStrip(summary: summary),
            if (summary.hideFromMe) _LockedBanner(progress: summary),
            _InfoSection(product: product, infoCharacteristics: info),
            _RatingSection(
              product: product,
              characteristics: evaluated,
              byUserThenChar: byUserThenChar,
              members: members,
              summary: summary,
              currentUserId: meNonNull.id,
            ),
            CommentsSection(productId: product.id),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.product, this.categoryEmoji});

  final Product product;
  final String? categoryEmoji;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PhotoImage(
          path: product.photoPath,
          height: 220,
          width: double.infinity,
          placeholder: const SizedBox.shrink(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  product.name,
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (categoryEmoji != null)
                Text(categoryEmoji!, style: const TextStyle(fontSize: 26)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              if (product.price != null && product.price!.isNotEmpty)
                _InfoPill(icon: Icons.payments_outlined, text: product.price!),
              if (product.linkUrl != null && product.linkUrl!.isNotEmpty)
                _InfoPill(
                  icon: Icons.link_rounded,
                  text: 'Ссылка',
                  onTap: () => _openLink(context, product.linkUrl!),
                ),
              if (product.notes != null && product.notes!.isNotEmpty)
                _InfoPill(
                  icon: Icons.sticky_note_2_outlined,
                  text: product.notes!,
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Future<void> _openLink(BuildContext context, String url) async {
    final normalized = url.startsWith('http') ? url : 'https://$url';
    final uri = Uri.tryParse(normalized);
    if (uri == null || !await canLaunchUrl(uri)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ссылка: $url')));
      }
      return;
    }
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.text, this.onTap});

  final IconData icon;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: scheme.onSurfaceVariant),
          const SizedBox(width: 5),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
    return onTap != null
        ? InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: child,
          )
        : child;
  }
}

class _SummaryStrip extends StatelessWidget {
  const _SummaryStrip({required this.summary});

  final ProductRatingSummary summary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: ScoreBadge(
                  label: 'Моя оценка',
                  score: summary.personalScore,
                ),
              ),
              Expanded(
                child: summary.hideFromMe
                    ? Column(
                        children: [
                          Icon(
                            Icons.lock_outline_rounded,
                            color: scheme.onSurfaceVariant,
                            size: 20,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Общая — скрыта\nпока не оцените',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      )
                    : ScoreBadge(
                        label: 'Общая группы',
                        score: summary.groupScore,
                      ),
              ),
              Expanded(
                child: summary.hideFromMe
                    ? const SizedBox.shrink()
                    : summary.disputed
                    ? DivergenceBadge(divergence: summary.divergence)
                    : Column(
                        children: [
                          Icon(
                            Icons.handshake_rounded,
                            color: scheme.primary.withValues(alpha: 0.7),
                            size: 20,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Мнения сходятся',
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.outline,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LockedBanner extends StatelessWidget {
  const _LockedBanner({required this.progress});

  final ProductRatingSummary progress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Card(
        color: scheme.secondaryContainer.withValues(alpha: 0.6),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.lock_rounded, color: scheme.onSecondaryContainer),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'В группе включено скрытие оценок: выставите свои оценки по всем '
                  'характеристикам (${progress.myRatedCount} из ${progress.evaluatedCount}), '
                  'чтобы увидеть мнения других участников и общие средние.',
                  style: TextStyle(
                    fontSize: 13,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoSection extends StatelessWidget {
  const _InfoSection({
    required this.product,
    required this.infoCharacteristics,
  });

  final Product product;
  final List<Characteristic> infoCharacteristics;

  @override
  Widget build(BuildContext context) {
    if (infoCharacteristics.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Справочные данные',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              for (final c in infoCharacteristics)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 150,
                        child: Text(
                          c.name,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          product.infoValues[c.id] ?? '—',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RatingSection extends ConsumerWidget {
  const _RatingSection({
    required this.product,
    required this.characteristics,
    required this.byUserThenChar,
    required this.members,
    required this.summary,
    required this.currentUserId,
  });

  final Product product;
  final List<Characteristic> characteristics;
  final Map<String, Map<String, Rating>> byUserThenChar;
  final List<UserProfile> members;
  final ProductRatingSummary summary;
  final String currentUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (characteristics.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              'У товара нет оценочных характеристик — добавьте их через '
              'редактирование товара или категории.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Оценки',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Ваша оценка сразу участвует в среднем; чужие видно справа.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          for (final c in characteristics)
            _CharacteristicRatingCard(
              product: product,
              characteristic: c,
              byUserThenChar: byUserThenChar,
              members: members,
              hidden: summary.hideFromMe,
              currentUserId: currentUserId,
            ),
        ],
      ),
    );
  }
}

class _CharacteristicRatingCard extends ConsumerWidget {
  const _CharacteristicRatingCard({
    required this.product,
    required this.characteristic,
    required this.byUserThenChar,
    required this.members,
    required this.hidden,
    required this.currentUserId,
  });

  final Product product;
  final Characteristic characteristic;
  final Map<String, Map<String, Rating>> byUserThenChar;
  final List<UserProfile> members;
  final bool hidden;
  final String currentUserId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final own = byUserThenChar[currentUserId]?[characteristic.id];
    final minePoints = own?.points;

    // Чужие оценки (кроме моей) + среднее по характеристике.
    final others = <OthersRatingEntry>[];
    if (!hidden) {
      for (final member in members) {
        if (member.id == currentUserId) continue;
        final r = byUserThenChar[member.id]?[characteristic.id];
        if (r == null) continue;
        others.add(
          OthersRatingEntry(
            userId: member.id,
            userName: member.name,
            userPhotoUrl: member.photoUrl,
            points: r.points,
          ),
        );
      }
    }
    final average = hidden
        ? null
        : RatingMath.characteristicAverage(characteristic, byUserThenChar);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    characteristic.name,
                    style: Theme.of(context).textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                WeightChip(weight: characteristic.weight),
                if (minePoints != null)
                  IconButton(
                    tooltip: 'Сбросить мою оценку',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => ref
                        .read(ratingRepositoryProvider)
                        .clearRating(
                          productId: product.id,
                          characteristicId: characteristic.id,
                          userId: currentUserId,
                        ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: scheme.outline,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            RatingField(
              characteristic: characteristic,
              currentPoints: minePoints,
              onChanged: (points) => ref
                  .read(ratingRepositoryProvider)
                  .setRating(
                    productId: product.id,
                    characteristicId: characteristic.id,
                    userId: currentUserId,
                    points: points,
                  ),
              onCleared: () => ref
                  .read(ratingRepositoryProvider)
                  .clearRating(
                    productId: product.id,
                    characteristicId: characteristic.id,
                    userId: currentUserId,
                  ),
            ),
            if (!hidden)
              OthersRatingsRow(
                entries: others,
                average: average,
                maxPoints: characteristic.maxPoints,
              )
            else
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: HiddenScoresPlaceholder(),
              ),
          ],
        ),
      ),
    );
  }
}
