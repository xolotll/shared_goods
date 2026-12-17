import '../../core/utils/ids.dart';
import '../../domain/failures.dart';
import '../../domain/models/category.dart';
import '../../domain/models/characteristic.dart';
import '../../domain/models/characteristic_draft.dart';
import '../../domain/repositories/catalog_repository.dart';
import '../store.dart';

class LocalCatalogRepository implements CatalogRepository {
  LocalCatalogRepository({required this.store, IdGenerator? idGen})
      : _idGen = idGen ?? const IdGenerator();

  final DataStore store;
  final IdGenerator _idGen;

  @override
  Stream<List<Category>> watchCategories(String groupId) =>
      store.watchCategories(groupId);

  @override
  Stream<List<Characteristic>> watchCharacteristics(String groupId) =>
      store.watchCharacteristics(groupId);

  @override
  Category? categoryById(String categoryId) => store.categoryById(categoryId);

  @override
  Characteristic? characteristicById(String characteristicId) =>
      store.characteristicById(characteristicId);

  Characteristic _createEntity(String groupId, CharacteristicDraft draft) {
    if (draft.name.trim().isEmpty) {
      throw const ValidationFailure('Введите название характеристики');
    }
    final scale = switch (draft.type) {
      CharacteristicType.scale5 => 5,
      CharacteristicType.scale10 => 10,
      CharacteristicType.yesNo => draft.scale >= 10 ? 10 : 5,
      CharacteristicType.info => draft.scale,
    };
    return Characteristic(
      id: draft.existingId ?? _idGen.newId(),
      groupId: groupId,
      name: draft.name.trim(),
      type: draft.type,
      infoKind: draft.infoKind,
      scale: scale,
      weight: draft.weight,
    );
  }

  @override
  Future<Category> createCategory({
    required String groupId,
    required String name,
    required String emoji,
    List<CharacteristicDraft> characteristics = const [],
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Введите название категории');
    }
    final now = DateTime.now();
    final entities = characteristics
        .map((d) => _createEntity(groupId, d))
        .toList(growable: false);

    final category = Category(
      id: _idGen.newId(),
      groupId: groupId,
      name: trimmed,
      emoji: emoji.isEmpty ? '📦' : emoji,
      characteristicIds: entities.map((e) => e.id).toList(growable: false),
      createdAt: now,
      updatedAt: now,
    );

    store.batch(() {
      for (final entity in entities) {
        store.putCharacteristic(entity);
      }
      store.putCategory(category);
    });
    return category;
  }

  @override
  Future<void> renameCategory({
    required String categoryId,
    required String name,
    String? emoji,
  }) async {
    final category = store.categoryById(categoryId);
    if (category == null) throw const NotFoundFailure('Категория не найдена');
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Название не может быть пустым');
    }
    store.putCategory(category.copyWith(
      name: trimmed,
      emoji: emoji,
      updatedAt: DateTime.now(),
    ));
  }

  @override
  Future<void> deleteCategory({required String categoryId}) async {
    final category = store.categoryById(categoryId);
    if (category == null) return;
    final hasProducts = store
        .productsOf(category.groupId)
        .any((p) => p.categoryId == categoryId);
    if (hasProducts) {
      throw const AppFailure(
          'В категории есть товары — сначала удалите или перенесите их');
    }
    store.batch(() {
      for (final id in category.characteristicIds) {
        store.removeCharacteristic(id);
      }
      store.removeCategory(categoryId);
    });
  }

  @override
  Future<Characteristic> attachCharacteristicToCategory({
    required String categoryId,
    required CharacteristicDraft draft,
  }) async {
    final category = store.categoryById(categoryId);
    if (category == null) throw const NotFoundFailure('Категория не найдена');
    final entity = _createEntity(category.groupId, draft);

    store.batch(() {
      store.putCharacteristic(entity);
      // Характеристика закреплена за категорией...
      store.putCategory(category.copyWith(
        characteristicIds: [...category.characteristicIds, entity.id],
        updatedAt: DateTime.now(),
      ));
      // ...и дописывается существующим товарам как неоцененная
      // (средние не ломаются: оценки считаются только по выставленным).
      for (final product in store.productsOf(category.groupId)) {
        if (product.categoryId == categoryId &&
            !product.characteristicIds.contains(entity.id)) {
          store.putProduct(product.copyWith(
            characteristicIds: [...product.characteristicIds, entity.id],
            updatedAt: DateTime.now(),
          ));
        }
      }
    });
    return entity;
  }

  @override
  Future<Characteristic> updateCharacteristic({
    required String characteristicId,
    required CharacteristicDraft draft,
  }) async {
    final entity = store.characteristicById(characteristicId);
    if (entity == null) {
      throw const NotFoundFailure('Характеристика не найдена');
    }
    if (draft.name.trim().isEmpty) {
      throw const ValidationFailure('Введите название характеристики');
    }
    final updated = entity.copyWith(
      name: draft.name.trim(),
      type: draft.type,
      infoKind: draft.infoKind,
      scale: draft.scale,
      weight: draft.weight,
    );
    store.putCharacteristic(updated);
    return updated;
  }

  @override
  Future<void> detachCharacteristicFromCategory({
    required String categoryId,
    required String characteristicId,
  }) async {
    final category = store.categoryById(categoryId);
    if (category == null) return;
    if (!category.characteristicIds.contains(characteristicId)) return;

    store.putCategory(category.copyWith(
      characteristicIds:
          category.characteristicIds.where((id) => id != characteristicId).toList(),
      updatedAt: DateTime.now(),
    ));
    // Сами товары и их оценки не трогаем: оценки сохраняются,
    // новые товары категории эту характеристику больше не получат.
  }
}
