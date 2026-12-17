// Скрываем аннотацию Category из Flutter, чтобы не конфликтовала
// с доменной моделью Category.
import 'package:flutter/foundation.dart' hide Category;

import '../models/category.dart';
import '../models/characteristic.dart';
import '../models/group.dart';
import '../models/product.dart';
import '../models/product_comment.dart';
import '../models/rating.dart';
import '../models/user_profile.dart';

/// Тип сущности для операций синхронизации.
enum EntityType {
  user,
  group,
  category,
  characteristic,
  product,
  rating,
  comment,
}

/// Одна локальная мутация, ждущая отправки в «облако».
///
/// [payload] — полное JSON-представление сущности (upsert всей записью —
/// простая и надежная стратегия: конфликт разрешается по updatedAt, LWW).
@immutable
class ChangeOp {
  const ChangeOp({
    required this.type,
    required this.entityId,
    required this.deleted,
    required this.payload,
    required this.updatedAt,
  });

  final EntityType type;
  final String entityId;
  final bool deleted;
  final Map<String, dynamic> payload;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'entityId': entityId,
        'deleted': deleted,
        'payload': payload,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory ChangeOp.fromJson(Map<String, dynamic> json) => ChangeOp(
        type: EntityType.values.byName(json['type'] as String),
        entityId: json['entityId'] as String,
        deleted: (json['deleted'] as bool?) ?? false,
        payload: (json['payload'] as Map).cast<String, dynamic>(),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );

  @override
  bool operator ==(Object other) =>
      other is ChangeOp &&
      other.type == type &&
      other.entityId == entityId &&
      other.deleted == deleted &&
      mapEquals(other.payload, payload) &&
      other.updatedAt == updatedAt;

  @override
  int get hashCode =>
      Object.hash(type, entityId, deleted, Object.hashAll(payload.keys),
          Object.hashAll(payload.values), updatedAt);
}

/// Полный снимок данных, отдаваемый бэкендом при первой загрузке.
@immutable
class Snapshot {
  const Snapshot({
    required this.users,
    required this.groups,
    required this.categories,
    required this.characteristics,
    required this.products,
    required this.ratings,
    required this.comments,
  });

  final List<UserProfile> users;
  final List<Group> groups;
  final List<Category> categories;
  final List<Characteristic> characteristics;
  final List<Product> products;
  final List<Rating> ratings;
  final List<ProductComment> comments;

  Map<String, dynamic> toJson() => {
        'users': users.map((e) => e.toJson()).toList(),
        'groups': groups.map((e) => e.toJson()).toList(),
        'categories': categories.map((e) => e.toJson()).toList(),
        'characteristics': characteristics.map((e) => e.toJson()).toList(),
        'products': products.map((e) => e.toJson()).toList(),
        'ratings': ratings.map((e) => e.toJson()).toList(),
        'comments': comments.map((e) => e.toJson()).toList(),
      };

  factory Snapshot.fromJson(Map<String, dynamic> json) => Snapshot(
        users: (json['users'] as List)
            .map((e) => UserProfile.fromJson(e as Map<String, dynamic>))
            .toList(),
        groups: (json['groups'] as List)
            .map((e) => Group.fromJson(e as Map<String, dynamic>))
            .toList(),
        categories: (json['categories'] as List)
            .map((e) => Category.fromJson(e as Map<String, dynamic>))
            .toList(),
        characteristics: (json['characteristics'] as List)
            .map((e) => Characteristic.fromJson(e as Map<String, dynamic>))
            .toList(),
        products: (json['products'] as List)
            .map((e) => Product.fromJson(e as Map<String, dynamic>))
            .toList(),
        ratings: (json['ratings'] as List)
            .map((e) => Rating.fromJson(e as Map<String, dynamic>))
            .toList(),
        comments: (json['comments'] as List)
            .map((e) => ProductComment.fromJson(e as Map<String, dynamic>))
            .toList(),
      );

  static const empty = Snapshot(
    users: [],
    groups: [],
    categories: [],
    characteristics: [],
    products: [],
    ratings: [],
    comments: [],
  );
}
