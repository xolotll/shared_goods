import 'dart:async';

// Скрываем аннотацию Category из Flutter, чтобы не конфликтовала
// с доменной моделью Category.
import 'package:flutter/foundation.dart' hide Category;

import '../domain/models/category.dart';
import '../domain/models/characteristic.dart';
import '../domain/models/group.dart';
import '../domain/models/product.dart';
import '../domain/models/product_comment.dart';
import '../domain/models/rating.dart';
import '../domain/models/user_profile.dart';
import '../domain/sync/sync_models.dart';

/// Локальный кэш всех данных приложения (offline-first).
///
/// * Чтение — синхронное, из памяти.
/// * Запись — мгновенная, оптимистичная: сущность сразу появляется в UI,
///   а операция уходит в оффлайн-очередь (callback [onLocalChange])
///   и позже отправляется в «облако» через [SyncService].
/// * [applyRemoteSnapshot] — перезапись кэша данными с бэкенда (pull).
class DataStore {
  final Map<String, UserProfile> _users = {};
  final Map<String, Group> _groups = {};
  final Map<String, Category> _categories = {};
  final Map<String, Characteristic> _characteristics = {};
  final Map<String, Product> _products = {};
  final Map<String, Rating> _ratings = {};
  final Map<String, ProductComment> _comments = {};

  /// Все локальные мутации уходят сюда для постановки в оффлайн-очередь.
  void Function(ChangeOp op)? onLocalChange;

  final StreamController<void> _changes = StreamController<void>.broadcast();

  /// Пульс «что-то изменилось» — слушатели перечитывают данные сами.
  Stream<void> get changes => _changes.stream;

  bool _inBatch = false;

  /// Несколько мутаций одним событием для UI.
  void batch(void Function() fn) {
    final wasInBatch = _inBatch;
    _inBatch = true;
    try {
      fn();
    } finally {
      _inBatch = wasInBatch;
      if (!_inBatch) _emit();
    }
  }

  void _emit() {
    if (!_changes.isClosed && !_inBatch) _changes.add(null);
  }

  // ---------------------------------------------------------------------
  // Запись
  // ---------------------------------------------------------------------

  void putUser(UserProfile user, {bool local = true}) =>
      _put(_users, user, user.id, EntityType.user, user.updatedAt, local);

  void putGroup(Group group, {bool local = true}) =>
      _put(_groups, group, group.id, EntityType.group, group.updatedAt, local);

  void putCategory(Category category, {bool local = true}) => _put(
      _categories, category, category.id, EntityType.category, category.updatedAt, local);

  void putCharacteristic(Characteristic characteristic, {bool local = true}) =>
      _put(_characteristics, characteristic, characteristic.id,
          EntityType.characteristic, DateTime.now(), local);

  void putProduct(Product product, {bool local = true}) => _put(
      _products, product, product.id, EntityType.product, product.updatedAt, local);

  void putRating(Rating rating, {bool local = true}) => _put(
      _ratings, rating, rating.id, EntityType.rating, rating.updatedAt, local);

  void putComment(ProductComment comment, {bool local = true}) =>
      _put(_comments, comment, comment.id, EntityType.comment,
          comment.updatedAt, local);

  void removeUser(String id, {bool local = true}) =>
      _delete(_users, id, EntityType.user, local);

  void removeGroup(String id, {bool local = true}) =>
      _delete(_groups, id, EntityType.group, local);

  void removeCategory(String id, {bool local = true}) =>
      _delete(_categories, id, EntityType.category, local);

  void removeCharacteristic(String id, {bool local = true}) =>
      _delete(_characteristics, id, EntityType.characteristic, local);

  void removeProduct(String id, {bool local = true}) =>
      _delete(_products, id, EntityType.product, local);

  void removeRating(String id, {bool local = true}) =>
      _delete(_ratings, id, EntityType.rating, local);

  void removeComment(String id, {bool local = true}) =>
      _delete(_comments, id, EntityType.comment, local);

  void _put<T>(Map<String, T> map, T entity, String id, EntityType type,
      DateTime updatedAt, bool local) {
    final json = (entity as dynamic).toJson() as Map<String, dynamic>;
    map[id] = entity;
    if (local) {
      onLocalChange?.call(ChangeOp(
        type: type,
        entityId: id,
        deleted: false,
        payload: json,
        updatedAt: updatedAt,
      ));
    }
    _emit();
  }

  void _delete<T>(Map<String, T> map, String id, EntityType type, bool local) {
    if (!map.containsKey(id)) return;
    map.remove(id);
    if (local) {
      onLocalChange?.call(ChangeOp(
        type: type,
        entityId: id,
        deleted: true,
        payload: const {},
        updatedAt: DateTime.now(),
      ));
    }
    _emit();
  }

  /// Полная перезапись кэша снимком с бэкенда (pull-синхронизация).
  void applyRemoteSnapshot(Snapshot snapshot) {
    batch(() {
      _users
        ..clear()
        ..addEntries(snapshot.users.map((e) => MapEntry(e.id, e)));
      _groups
        ..clear()
        ..addEntries(snapshot.groups.map((e) => MapEntry(e.id, e)));
      _categories
        ..clear()
        ..addEntries(snapshot.categories.map((e) => MapEntry(e.id, e)));
      _characteristics
        ..clear()
        ..addEntries(snapshot.characteristics.map((e) => MapEntry(e.id, e)));
      _products
        ..clear()
        ..addEntries(snapshot.products.map((e) => MapEntry(e.id, e)));
      _ratings
        ..clear()
        ..addEntries(snapshot.ratings.map((e) => MapEntry(e.id, e)));
      _comments
        ..clear()
        ..addEntries(snapshot.comments.map((e) => MapEntry(e.id, e)));
    });
  }

  // ---------------------------------------------------------------------
  // Чтение
  // ---------------------------------------------------------------------

  List<UserProfile> get users => List.unmodifiable(_users.values);

  List<Group> get groups => List.unmodifiable(_groups.values);

  UserProfile? userById(String? id) =>
      id == null ? null : _users[id];

  Group? groupById(String? id) => id == null ? null : _groups[id];

  Category? categoryById(String? id) => id == null ? null : _categories[id];

  Characteristic? characteristicById(String? id) =>
      id == null ? null : _characteristics[id];

  Product? productById(String? id) => id == null ? null : _products[id];

  ProductComment? commentById(String? id) => id == null ? null : _comments[id];

  List<Group> groupsOfUser(String userId) {
    final list = _groups.values.where((g) => g.memberIds.contains(userId)).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  List<Category> categoriesOf(String groupId) {
    final list = _categories.values
        .where((c) => c.groupId == groupId)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  List<Characteristic> characteristicsOf(String groupId) =>
      _characteristics.values.where((c) => c.groupId == groupId).toList();

  List<Product> productsOf(String groupId) {
    final list = _products.values.where((p) => p.groupId == groupId).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  List<Product> productsOfCategory(String categoryId) =>
      _products.values.where((p) => p.categoryId == categoryId).toList();

  /// Все оценки по товарам группы.
  List<Rating> ratingsOfGroup(String groupId) {
    final productIds = _products.values
        .where((p) => p.groupId == groupId)
        .map((p) => p.id)
        .toSet();
    return _ratings.values
        .where((r) => productIds.contains(r.productId))
        .toList();
  }

  /// Профили участников группы (в порядке memberIds).
  List<UserProfile> membersOf(String groupId) {
    final group = _groups[groupId];
    if (group == null) return [];
    return group.memberIds.map(userById).whereType<UserProfile>().toList();
  }

  List<Rating> ratingsOfProduct(String productId) =>
      _ratings.values.where((r) => r.productId == productId).toList();

  List<ProductComment> commentsOfProduct(String productId) {
    final list = _comments.values
        .where((c) => c.productId == productId)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return list;
  }

  int commentCountOfProduct(String productId) => _comments.values
      .where((c) => c.productId == productId)
      .length;

  // ---------------------------------------------------------------------
  // Потоки для UI
  // ---------------------------------------------------------------------

  /// Поток-обертка: сразу отдает текущее состояние, дальше — по пульсу
  /// изменений. Построен на явном контроллере: отмена подписки (dispose
  /// провайдера, конец теста) гарантированно завершается и снимает
  /// внутреннюю подписку — с async*/await for отмена могла не завершаться.
  ///
  /// Текущее значение отправляется микротаской ПОСЛЕ onListen: если
  /// отдать его прямо в onListen (или sync-контроллером), событие получат
  /// только те, кто успел подписаться к моменту add — Riverpod же
  /// подписывается дважды (провайдер .future + состояние), и основной
  /// подписчик терял бы первое событие.
  Stream<List<T>> _watchList<T>(List<T> Function() reader) {
    late StreamController<List<T>> controller;
    StreamSubscription<void>? changesSub;
    void push() {
      if (!controller.isClosed) controller.add(reader());
    }

    controller = StreamController<List<T>>(
      onListen: () {
        changesSub = changes.listen(
          (_) => push(),
          onDone: controller.close,
        );
        scheduleMicrotask(push);
      },
      onPause: () => changesSub?.pause(),
      onResume: () => changesSub?.resume(),
      onCancel: () {
        final sub = changesSub;
        changesSub = null;
        return sub?.cancel();
      },
    );
    return controller.stream;
  }

  Stream<List<UserProfile>> watchUsers() =>
      _watchList(() => users).distinct((a, b) => listEquals(a, b));

  Stream<List<Group>> watchGroupsOfUser(String userId) =>
      _watchList(() => groupsOfUser(userId))
          .distinct((a, b) => listEquals(a, b));

  Stream<Group?> watchGroup(String groupId) =>
      _watchList(() => [groupById(groupId)])
          .map((l) => l.first)
          .distinct((a, b) => a == b);

  Stream<List<Category>> watchCategories(String groupId) =>
      _watchList(() => categoriesOf(groupId))
          .distinct((a, b) => listEquals(a, b));

  Stream<List<Characteristic>> watchCharacteristics(String groupId) =>
      _watchList(() => characteristicsOf(groupId))
          .distinct((a, b) => listEquals(a, b));

  Stream<List<Product>> watchProducts(String groupId) =>
      _watchList(() => productsOf(groupId))
          .distinct((a, b) => listEquals(a, b));

  Stream<int> watchCategoryProductCount(String categoryId) =>
      _watchList(() => [productsOfCategory(categoryId).length])
          .map((l) => l.first)
          .distinct();

  Stream<Product?> watchProduct(String productId) =>
      _watchList(() => [productById(productId)])
          .map((l) => l.first)
          .distinct((a, b) => a == b);

  Stream<List<Rating>> watchRatingsOfProduct(String productId) =>
      _watchList(() => ratingsOfProduct(productId))
          .distinct((a, b) => listEquals(a, b));

  Stream<List<Rating>> watchRatingsOfGroup(String groupId) =>
      _watchList(() => ratingsOfGroup(groupId))
          .distinct((a, b) => listEquals(a, b));

  Stream<List<UserProfile>> watchGroupMembers(String groupId) =>
      _watchList(() => membersOf(groupId))
          .distinct((a, b) => listEquals(a, b));

  Stream<List<ProductComment>> watchComments(String productId) =>
      _watchList(() => commentsOfProduct(productId))
          .distinct((a, b) => listEquals(a, b));

  Stream<int> watchCommentCount(String productId) =>
      _watchList(() => [commentCountOfProduct(productId)])
          .map((l) => l.first)
          .distinct();

  void dispose() => _changes.close();
}
