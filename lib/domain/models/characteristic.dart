import 'package:flutter/foundation.dart';

/// Тип характеристики.
enum CharacteristicType {
  /// Оценочная шкала 1–5.
  scale5,

  /// Оценочная шкала 1–10.
  scale10,

  /// Да / Нет — оценочная, конвертируется в баллы.
  yesNo,

  /// Справочное значение — не влияет на рейтинг.
  info,
}

/// Подтип справочного значения (используется только для [CharacteristicType.info]).
enum InfoKind { text, number, price, link }

/// Характеристика товара (описатель категории или товара).
@immutable
class Characteristic {
  const Characteristic({
    required this.id,
    required this.groupId,
    required this.name,
    required this.type,
    this.infoKind = InfoKind.text,
    this.scale = 5,
    this.weight = 1,
  });

  final String id;
  final String groupId;
  final String name;
  final CharacteristicType type;

  /// Для type == info — что за справочное значение.
  final InfoKind infoKind;

  /// Шкала (5 или 10) для scale5/scale10 и да/нет.
  ///
  /// Для да/нет: шкала 5 -> Да = 5 баллов, Нет = 1; шкала 10 -> Да = 10, Нет = 0.
  final int scale;

  /// Вес характеристик во взвешенном среднем (0.5..3.0), только для оценочных.
  final double weight;

  bool get isEvaluated => type != CharacteristicType.info;

  /// Минимальное количество баллов характеристики.
  double get minPoints => switch (type) {
        CharacteristicType.scale5 => 1,
        CharacteristicType.scale10 => 1,
        CharacteristicType.yesNo => scale >= 10 ? 0 : 1,
        CharacteristicType.info => 0,
      };

  /// Максимальное количество баллов характеристики.
  double get maxPoints => switch (type) {
        CharacteristicType.scale5 => 5,
        CharacteristicType.scale10 => 10,
        CharacteristicType.yesNo => scale >= 10 ? 10 : 5,
        CharacteristicType.info => 0,
      };

  /// Переводит «сырые» баллы в нормализованную оценку 0..10.
  double normalizedPoints(double points) {
    final range = maxPoints - minPoints;
    if (range <= 0) return 0;
    return (points - minPoints) / range * 10;
  }

  Characteristic copyWith({
    String? name,
    CharacteristicType? type,
    InfoKind? infoKind,
    int? scale,
    double? weight,
  }) =>
      Characteristic(
        id: id,
        groupId: groupId,
        name: name ?? this.name,
        type: type ?? this.type,
        infoKind: infoKind ?? this.infoKind,
        scale: scale ?? this.scale,
        weight: weight ?? this.weight,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'groupId': groupId,
        'name': name,
        'type': type.name,
        'infoKind': infoKind.name,
        'scale': scale,
        'weight': weight,
      };

  factory Characteristic.fromJson(Map<String, dynamic> json) => Characteristic(
        id: json['id'] as String,
        groupId: json['groupId'] as String,
        name: json['name'] as String,
        type: CharacteristicType.values
            .byName((json['type'] as String?) ?? CharacteristicType.info.name),
        infoKind:
            InfoKind.values.byName((json['infoKind'] as String?) ?? 'text'),
        scale: (json['scale'] as num?)?.toInt() ?? 5,
        weight: (json['weight'] as num?)?.toDouble() ?? 1,
      );

  @override
  bool operator ==(Object other) =>
      other is Characteristic &&
      other.id == id &&
      other.groupId == groupId &&
      other.name == name &&
      other.type == type &&
      other.infoKind == infoKind &&
      other.scale == scale &&
      other.weight == weight;

  @override
  int get hashCode =>
      Object.hash(id, groupId, name, type, infoKind, scale, weight);
}
