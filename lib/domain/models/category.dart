import 'package:flutter/foundation.dart';

/// Категория товаров внутри группы.
///
/// [characteristicIds] — характеристики, закрепленные за категорией:
/// новые товары категории автоматически получают весь этот список.
@immutable
class Category {
  const Category({
    required this.id,
    required this.groupId,
    required this.name,
    required this.emoji,
    required this.characteristicIds,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String groupId;
  final String name;
  final String emoji;
  final List<String> characteristicIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  Category copyWith({
    String? name,
    String? emoji,
    List<String>? characteristicIds,
    DateTime? updatedAt,
  }) =>
      Category(
        id: id,
        groupId: groupId,
        name: name ?? this.name,
        emoji: emoji ?? this.emoji,
        characteristicIds: characteristicIds ?? this.characteristicIds,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'groupId': groupId,
        'name': name,
        'emoji': emoji,
        'characteristicIds': characteristicIds,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Category.fromJson(Map<String, dynamic> json) => Category(
        id: json['id'] as String,
        groupId: json['groupId'] as String,
        name: json['name'] as String,
        emoji: (json['emoji'] as String?) ?? '📦',
        characteristicIds: (json['characteristicIds'] as List)
            .cast<String>()
            .toList(growable: false),
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );

  @override
  bool operator ==(Object other) =>
      other is Category &&
      other.id == id &&
      other.groupId == groupId &&
      other.name == name &&
      other.emoji == emoji &&
      listEquals(other.characteristicIds, characteristicIds) &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hashAll([
        id,
        groupId,
        name,
        emoji,
        Object.hashAll(characteristicIds),
        createdAt,
        updatedAt,
      ]);
}
