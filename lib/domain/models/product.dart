import 'package:flutter/foundation.dart';

/// Товар в группе.
@immutable
class Product {
  const Product({
    required this.id,
    required this.groupId,
    required this.categoryId,
    required this.name,
    this.photoPath,
    this.price,
    this.linkUrl,
    this.notes,
    required this.infoValues,
    required this.characteristicIds,
    required this.createdById,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String groupId;

  /// Категория (null — «без категории»).
  final String? categoryId;
  final String name;

  /// Локальный путь к фото (опционально).
  final String? photoPath;

  /// Цена (строкой — как ввели).
  final String? price;

  /// Ссылка (магазин, объявление, меню...).
  final String? linkUrl;

  /// Заметка.
  final String? notes;

  /// Значения справочных характеристик: characteristicId -> значение.
  final Map<String, String> infoValues;

  /// Характеристики этого товара (оценочные + справочные).
  ///
  /// Снапшот на момент создания + то, что добавили «на лету».
  /// Новые характеристики категории дописываются в конец существующим товарам.
  final List<String> characteristicIds;

  final String createdById;
  final DateTime createdAt;
  final DateTime updatedAt;

  Product copyWith({
    String? categoryId,
    String? name,
    Object? photoPath = _unset,
    Object? price = _unset,
    Object? linkUrl = _unset,
    Object? notes = _unset,
    Map<String, String>? infoValues,
    List<String>? characteristicIds,
    DateTime? updatedAt,
  }) =>
      Product(
        id: id,
        groupId: groupId,
        categoryId: categoryId ?? this.categoryId,
        name: name ?? this.name,
        photoPath: photoPath == _unset ? this.photoPath : photoPath as String?,
        price: price == _unset ? this.price : price as String?,
        linkUrl: linkUrl == _unset ? this.linkUrl : linkUrl as String?,
        notes: notes == _unset ? this.notes : notes as String?,
        infoValues: infoValues ?? this.infoValues,
        characteristicIds: characteristicIds ?? this.characteristicIds,
        createdById: createdById,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'groupId': groupId,
        'categoryId': categoryId,
        'name': name,
        'photoPath': photoPath,
        'price': price,
        'linkUrl': linkUrl,
        'notes': notes,
        'infoValues': infoValues,
        'characteristicIds': characteristicIds,
        'createdById': createdById,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        groupId: json['groupId'] as String,
        categoryId: json['categoryId'] as String?,
        name: json['name'] as String,
        photoPath: json['photoPath'] as String?,
        price: json['price'] as String?,
        linkUrl: json['linkUrl'] as String?,
        notes: json['notes'] as String?,
        infoValues:
            ((json['infoValues'] as Map?)?.cast<String, String>() ?? {})
                .map((k, v) => MapEntry(k, v)),
        characteristicIds: (json['characteristicIds'] as List)
            .cast<String>()
            .toList(growable: false),
        createdById: json['createdById'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );

  static const _unset = Object();

  @override
  bool operator ==(Object other) =>
      other is Product &&
      other.id == id &&
      other.groupId == groupId &&
      other.categoryId == categoryId &&
      other.name == name &&
      other.photoPath == photoPath &&
      other.price == price &&
      other.linkUrl == linkUrl &&
      other.notes == notes &&
      mapEquals(other.infoValues, infoValues) &&
      listEquals(other.characteristicIds, characteristicIds) &&
      other.createdById == createdById &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode => Object.hashAll([
        id,
        groupId,
        categoryId,
        name,
        photoPath,
        price,
        linkUrl,
        notes,
        Object.hashAll(infoValues.keys),
        Object.hashAll(infoValues.values),
        Object.hashAll(characteristicIds),
        createdById,
        createdAt,
        updatedAt,
      ]);
}
