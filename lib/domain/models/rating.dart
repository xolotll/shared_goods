import 'package:flutter/foundation.dart';

/// Оценка конкретного пользователя по конкретной характеристике товара.
///
/// [points] хранится в «родной» шкале характеристики:
/// шкала 1–5 -> 1..5, шкала 1–10 -> 1..10, да/нет -> max/min характеристики.
@immutable
class Rating {
  const Rating({
    required this.productId,
    required this.characteristicId,
    required this.userId,
    required this.points,
    required this.updatedAt,
  });

  /// Детерминированный идентификатор: product|characteristic|user.
  final String productId;
  final String characteristicId;
  final String userId;
  final double points;
  final DateTime updatedAt;

  Rating copyWith({double? points, DateTime? updatedAt}) => Rating(
        productId: productId,
        characteristicId: characteristicId,
        userId: userId,
        points: points ?? this.points,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  String get id => '$productId|$characteristicId|$userId';

  Map<String, dynamic> toJson() => {
        'productId': productId,
        'characteristicId': characteristicId,
        'userId': userId,
        'points': points,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Rating.fromJson(Map<String, dynamic> json) => Rating(
        productId: json['productId'] as String,
        characteristicId: json['characteristicId'] as String,
        userId: json['userId'] as String,
        points: (json['points'] as num).toDouble(),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );

  @override
  bool operator ==(Object other) =>
      other is Rating &&
      other.productId == productId &&
      other.characteristicId == characteristicId &&
      other.userId == userId &&
      other.points == points &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode =>
      Object.hash(productId, characteristicId, userId, points, updatedAt);
}
