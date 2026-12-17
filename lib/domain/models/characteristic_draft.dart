import 'package:flutter/foundation.dart';

import 'characteristic.dart';

/// Черновик новой характеристики — то, что заполняет пользователь в форме
/// (сама сущность получает id только при сохранении).
@immutable
class CharacteristicDraft {
  const CharacteristicDraft({
    required this.name,
    required this.type,
    this.infoKind = InfoKind.text,
    this.scale = 5,
    this.weight = 1,
    this.existingId,
  });

  final String name;
  final CharacteristicType type;
  final InfoKind infoKind;
  final int scale;
  final double weight;

  /// Если редактируется существующая характеристика — её id.
  final String? existingId;

  CharacteristicDraft copyWith({
    String? name,
    CharacteristicType? type,
    InfoKind? infoKind,
    int? scale,
    double? weight,
  }) =>
      CharacteristicDraft(
        name: name ?? this.name,
        type: type ?? this.type,
        infoKind: infoKind ?? this.infoKind,
        scale: scale ?? this.scale,
        weight: weight ?? this.weight,
        existingId: existingId,
      );

  @override
  bool operator ==(Object other) =>
      other is CharacteristicDraft &&
      other.name == name &&
      other.type == type &&
      other.infoKind == infoKind &&
      other.scale == scale &&
      other.weight == weight &&
      other.existingId == existingId;

  @override
  int get hashCode => Object.hash(name, type, infoKind, scale, weight, existingId);
}
