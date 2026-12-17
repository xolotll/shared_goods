import 'dart:async';

import '../../core/storage/key_value_storage.dart';
import '../../domain/models/category.dart';
import '../../domain/models/characteristic.dart';
import '../../domain/models/group.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_comment.dart';
import '../../domain/models/rating.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/sync/remote_data_source.dart';
import '../../domain/sync/sync_models.dart';

/// Локальный «бэкенд»: играет роль облака в демонстрационном режиме.
///
/// Данные хранятся в KeyValueStorage (SharedPreferences) как единый JSON.
/// Реальные реализации (Firestore / Supabase) будут уметь то же самое:
/// [loadAll] и [applyOps] — весь остальной код приложения не меняется.
class LocalRemoteDataSource implements RemoteDataSource {
  LocalRemoteDataSource({required this.storage, this.latency = const Duration(milliseconds: 150)});

  final KeyValueStorage storage;

  /// Имитация сетевой задержки, чтобы поведение было как с настоящим облаком.
  final Duration latency;

  static const _dbKey = 'shared_goods_db_v1';

  Future<void> _delay() => Future.delayed(latency);

  @override
  Future<void> initialize() async => _delay();

  @override
  Future<Snapshot> loadAll() async {
    await _delay();
    final json = readJsonMap(storage, _dbKey);
    if (json == null) return Snapshot.empty;
    return Snapshot.fromJson(json);
  }

  @override
  Future<void> applyOps(List<ChangeOp> ops) async {
    await _delay();
    if (ops.isEmpty) return;
    final json = readJsonMap(storage, _dbKey);
    final snap = json == null ? Snapshot.empty : Snapshot.fromJson(json);

    // Ключ -> сущность. LWW по updatedAt.
    final users = {for (final e in snap.users) e.id: e};
    final groups = {for (final e in snap.groups) e.id: e};
    final categories = {for (final e in snap.categories) e.id: e};
    final characteristics = {for (final e in snap.characteristics) e.id: e};
    final products = {for (final e in snap.products) e.id: e};
    final ratings = {for (final e in snap.ratings) e.id: e};
    final comments = {for (final e in snap.comments) e.id: e};

    for (final op in ops) {
      final map = op.payload;
      final old = switch (op.type) {
        EntityType.user => users[op.entityId],
        EntityType.group => groups[op.entityId],
        EntityType.category => categories[op.entityId],
        EntityType.characteristic => characteristics[op.entityId],
        EntityType.product => products[op.entityId],
        EntityType.rating => ratings[op.entityId],
        EntityType.comment => comments[op.entityId],
      };
      final oldUpdatedAt = switch (old) {
        UserProfile(:final updatedAt) => updatedAt,
        Group(:final updatedAt) => updatedAt,
        Category(:final updatedAt) => updatedAt,
        Characteristic() => op.updatedAt, // у характеристики нет поля updatedAt
        Product(:final updatedAt) => updatedAt,
        Rating(:final updatedAt) => updatedAt,
        ProductComment(:final updatedAt) => updatedAt,
        null => DateTime.fromMillisecondsSinceEpoch(0),
        // Практически недостижимо (типы всегда совпадают), но на будущее.
        Object() => op.updatedAt,
      };
      // LWW: применяем только если операция новее хранимой версии.
      if (oldUpdatedAt.isAfter(op.updatedAt)) continue;

      switch (op.type) {
        case EntityType.user:
          if (op.deleted) {
            users.remove(op.entityId);
          } else {
            users[op.entityId] = UserProfile.fromJson(map);
          }
        case EntityType.group:
          if (op.deleted) {
            groups.remove(op.entityId);
          } else {
            groups[op.entityId] = Group.fromJson(map);
          }
        case EntityType.category:
          if (op.deleted) {
            categories.remove(op.entityId);
          } else {
            categories[op.entityId] = Category.fromJson(map);
          }
        case EntityType.characteristic:
          if (op.deleted) {
            characteristics.remove(op.entityId);
          } else {
            characteristics[op.entityId] = Characteristic.fromJson(map);
          }
        case EntityType.product:
          if (op.deleted) {
            products.remove(op.entityId);
          } else {
            products[op.entityId] = Product.fromJson(map);
          }
        case EntityType.rating:
          if (op.deleted) {
            ratings.remove(op.entityId);
          } else {
            ratings[op.entityId] = Rating.fromJson(map);
          }
        case EntityType.comment:
          if (op.deleted) {
            comments.remove(op.entityId);
          } else {
            comments[op.entityId] = ProductComment.fromJson(map);
          }
      }
    }

    final updated = Snapshot(
      users: users.values.toList(),
      groups: groups.values.toList(),
      categories: categories.values.toList(),
      characteristics: characteristics.values.toList(),
      products: products.values.toList(),
      ratings: ratings.values.toList(),
      comments: comments.values.toList(),
    );
    await writeJsonMap(storage, _dbKey, updated.toJson());
  }
}
