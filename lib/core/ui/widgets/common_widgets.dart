import 'package:flutter/material.dart';

import '../../../domain/models/user_profile.dart';
import '../theme.dart';
import 'app_image.dart';

/// Pull-to-refresh вокруг НЕскроллируемого содержимого (пустые состояния,
/// ошибки, короткие списки): RefreshIndicator требует скроллируемый
/// потомок, иначе жест «потянуть вниз» не срабатывает.
///
/// Для обычных списков оборачивайте их в RefreshIndicator напрямую.
class PullToRefreshBox extends StatelessWidget {
  const PullToRefreshBox({
    super.key,
    required this.onRefresh,
    required this.child,
  });

  final RefreshCallback onRefresh;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [SliverFillRemaining(hasScrollBody: false, child: child)],
      ),
    );
  }
}

/// Аватар пользователя: фото (локальный файл или URL с бэкенда) или инициалы.
class UserAvatar extends StatelessWidget {
  const UserAvatar({super.key, this.user, this.size = 40, this.photoUrl});

  final UserProfile? user;
  final double size;
  final String? photoUrl;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final path = photoUrl ?? user?.photoUrl;
    final child = PhotoImage(
      path: path,
      width: size,
      height: size,
      placeholder: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: scheme.primaryContainer,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text(
          user?.initials ?? '?',
          style: TextStyle(
            color: scheme.onPrimaryContainer,
            fontWeight: FontWeight.w600,
            fontSize: size * 0.38,
          ),
        ),
      ),
    );

    return CircleAvatar(radius: size / 2, child: child);
  }
}

/// Бейдж личной оценки: «8,3» цветной по шкале.
class ScoreBadge extends StatelessWidget {
  const ScoreBadge({super.key, required this.label, required this.score});

  final String label;
  final double? score;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scoreColor(context, score);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatScore(score),
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w700,
              fontSize: 15,
              height: 1.1,
            ),
          ),
          Text(
            label,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 10),
          ),
        ],
      ),
    );
  }
}

/// Индикатор расхождения мнений.
class DivergenceBadge extends StatelessWidget {
  const DivergenceBadge({super.key, this.divergence, this.compact = false});

  final double? divergence;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (divergence == null) return const SizedBox.shrink();
    return Tooltip(
      message:
          'Мнения разошлись на ${formatScore(divergence)} балла — товар «спорный»',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 7 : 10,
          vertical: compact ? 4 : 6,
        ),
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.warning_amber_rounded,
              size: compact ? 14 : 16,
              color: scheme.onTertiaryContainer,
            ),
            if (!compact) ...[
              const SizedBox(width: 4),
              Text(
                'Спорно (±${formatScore(divergence)})',
                style: TextStyle(
                  color: scheme.onTertiaryContainer,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Замок «оцените, чтобы увидеть».
class HiddenScoresPlaceholder extends StatelessWidget {
  const HiddenScoresPlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.lock_outline_rounded,
          size: 14,
          color: scheme.onSurfaceVariant,
        ),
        const SizedBox(width: 4),
        Text(
          'скрыто',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
        ),
      ],
    );
  }
}

/// Чип веса характеристики: «×1,5».
class WeightChip extends StatelessWidget {
  const WeightChip({super.key, required this.weight});

  final double weight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (weight == 1) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '×${weight.toString().replaceAll('.', ',')}',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: scheme.onSecondaryContainer,
        ),
      ),
    );
  }
}

/// Относительное время: «только что», «5 мин назад», «3 дек».
String relativeTime(DateTime time, [DateTime? now]) {
  final nowValue = now ?? DateTime.now();
  final diff = nowValue.difference(time);
  if (diff.inSeconds < 60) return 'только что';
  if (diff.inMinutes < 60) {
    final n = diff.inMinutes;
    final last = n % 10;
    final pre = n % 100 >= 11 && n % 100 <= 14 ? 0 : last;
    final word = pre == 1
        ? 'минуту'
        : (pre >= 2 && pre <= 4 ? 'минуты' : 'минут');
    return '$n $word назад';
  }
  if (diff.inHours < 24) {
    final n = diff.inHours;
    final last = n % 10;
    final pre = n % 100 >= 11 && n % 100 <= 14 ? 0 : last;
    final word = pre == 1 ? 'час' : (pre >= 2 && pre <= 4 ? 'часа' : 'часов');
    return '$n $word назад';
  }
  const months = [
    'янв',
    'фев',
    'мар',
    'апр',
    'мая',
    'июн',
    'июл',
    'авг',
    'сен',
    'окт',
    'ноя',
    'дек',
  ];
  final monthName = months[time.month - 1];
  return time.year == nowValue.year
      ? '${time.day} $monthName'
      : '${time.day} $monthName ${time.year}';
}
