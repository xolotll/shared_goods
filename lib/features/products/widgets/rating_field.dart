import 'package:flutter/material.dart';

import '../../../../domain/models/characteristic.dart';

/// Контрол выставления своей оценки:
/// шкала 1–5 — чипы, шкала 1–10 — слайдер, да/нет — сегменты.
class RatingField extends StatelessWidget {
  const RatingField({
    super.key,
    required this.characteristic,
    required this.currentPoints,
    required this.onChanged,
    required this.onCleared,
  });

  final Characteristic characteristic;
  final double? currentPoints;
  final ValueChanged<double> onChanged;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context) {
    return switch (characteristic.type) {
      CharacteristicType.scale5 => _ChipsScale(
          characteristic: characteristic,
          currentPoints: currentPoints,
          onChanged: onChanged,
          onCleared: onCleared),
      CharacteristicType.scale10 => _SliderScale(
          characteristic: characteristic,
          currentPoints: currentPoints,
          onChanged: onChanged,
          onCleared: onCleared),
      CharacteristicType.yesNo => _YesNoField(
          characteristic: characteristic,
          currentPoints: currentPoints,
          onChanged: onChanged,
          onCleared: onCleared),
      CharacteristicType.info => const SizedBox.shrink(),
    };
  }
}

class _ChipsScale extends StatelessWidget {
  const _ChipsScale({
    required this.characteristic,
    required this.currentPoints,
    required this.onChanged,
    required this.onCleared,
  });

  final Characteristic characteristic;
  final double? currentPoints;
  final ValueChanged<double> onChanged;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var value = 1.0; value <= 5; value++)
              ChoiceChip(
                label: Text(value.toInt().toString()),
                selected: currentPoints == value,
                onSelected: (_) => onChanged(value),
                labelStyle: TextStyle(
                  color: currentPoints == value ? scheme.onPrimary : null,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SliderScale extends StatelessWidget {
  const _SliderScale({
    required this.characteristic,
    required this.currentPoints,
    required this.onChanged,
    required this.onCleared,
  });

  final Characteristic characteristic;
  final double? currentPoints;
  final ValueChanged<double> onChanged;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final value = (currentPoints ?? 0).clamp(1.0, 10.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 10,
                  inactiveTrackColor:
                      scheme.surfaceContainerHighest,
                ),
                child: Slider(
                  value: currentPoints == null ? 5.5 : value,
                  min: 1,
                  max: 10,
                  divisions: 9,
                  onChanged: (v) => onChanged(v.roundToDouble()),
                ),
              ),
            ),
            Container(
              width: 44,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: currentPoints == null
                    ? scheme.surfaceContainerHighest
                    : scheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                currentPoints == null ? '—' : value.toInt().toString(),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: currentPoints == null
                      ? scheme.outline
                      : scheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _YesNoField extends StatelessWidget {
  const _YesNoField({
    required this.characteristic,
    required this.currentPoints,
    required this.onChanged,
    required this.onCleared,
  });

  final Characteristic characteristic;
  final double? currentPoints;
  final ValueChanged<double> onChanged;
  final VoidCallback onCleared;

  @override
  Widget build(BuildContext context) {
    final yes = characteristic.maxPoints;
    final no = characteristic.minPoints;
    final isYes = currentPoints == yes;
    final isNo = currentPoints == no;

    return SegmentedButton<bool>(
      segments: [
        ButtonSegment(
          value: true,
          label: const Text('Да'),
          icon: isYes
              ? const Icon(Icons.check_circle_rounded, size: 18)
              : null,
        ),
        ButtonSegment(
          value: false,
          label: const Text('Нет'),
          icon: isNo ? const Icon(Icons.cancel_rounded, size: 18) : null,
        ),
      ],
      selected: {
        if (isYes) true,
        if (isNo) false,
      },
      onSelectionChanged: (selection) {
        final selected = selection.first;
        onChanged(selected ? yes : no);
      },
      showSelectedIcon: false,
    );
  }
}

/// Строка чужих оценок по характеристике: аватары + баллы + среднее.
class OthersRatingsRow extends StatelessWidget {
  const OthersRatingsRow({
    super.key,
    required this.entries,
    required this.average,
    required this.maxPoints,
  });

  final List<OthersRatingEntry> entries;
  final double? average;
  final double maxPoints;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (entries.isEmpty && average == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final entry in entries)
            Tooltip(
              message: '${entry.userName}: ${_fmt(entry.points)}',
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    UserAvatarTiny(user: entry),
                    const SizedBox(width: 4),
                    Text(_fmt(entry.points),
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          if (average case final double avg)
            Text(
              'среднее: ${_fmt(avg)}',
              style: TextStyle(
                fontSize: 12,
                color: scheme.onSurfaceVariant,
                fontStyle: FontStyle.italic,
              ),
            ),
        ],
      ),
    );
  }

  String _fmt(double points) {
    final rounded = (points * 10).roundToDouble() / 10;
    return rounded == rounded.roundToDouble()
        ? rounded.toInt().toString()
        : rounded.toStringAsFixed(1).replaceAll('.', ',');
  }
}

class OthersRatingEntry {
  const OthersRatingEntry({
    required this.userId,
    required this.userName,
    required this.userPhotoUrl,
    required this.points,
  });

  final String userId;
  final String userName;
  final String? userPhotoUrl;
  final double points;
}

/// Мини-аватар (24px) для строк чужих оценок.
class UserAvatarTiny extends StatelessWidget {
  const UserAvatarTiny({super.key, required this.user});

  final OthersRatingEntry user;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initials = user.userName.trim().split(' ').isEmpty
        ? '?'
        : (user.userName.trim().split(' ').first.isNotEmpty
            ? user.userName.trim().split(' ').first[0].toUpperCase()
            : '?');
    return CircleAvatar(
      radius: 11,
      backgroundColor: scheme.primaryContainer,
      child: Text(
        initials,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: scheme.onPrimaryContainer,
        ),
      ),
    );
  }
}
