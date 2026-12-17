import '../../core/utils/ids.dart';
import '../../domain/failures.dart';
import '../../domain/models/characteristic.dart';
import '../../domain/models/characteristic_draft.dart';
import '../../domain/models/product.dart';
import '../../domain/repositories/catalog_repository.dart';
import '../../domain/repositories/product_repository.dart';
import '../store.dart';

class LocalProductRepository implements ProductRepository {
  LocalProductRepository({
    required this.store,
    required this.catalog,
    IdGenerator? idGen,
  }) : _idGen = idGen ?? const IdGenerator();

  static const _unset = Object();

  final DataStore store;
  final CatalogApi catalog;
  final IdGenerator _idGen;

  @override
  Stream<List<Product>> watchProducts(String groupId) =>
      store.watchProducts(groupId);

  @override
  Product? productById(String productId) => store.productById(productId);

  /// Набор характеристик товара: закрепленные за категорией + «личные».
  List<String> _characteristicIdsForCategory(
    String groupId,
    String? categoryId,
    List<String> keepIds,
  ) {
    final categoryIds =
        categoryId == null ? <String>[] : catalog.categoryById(categoryId)!.characteristicIds;
    return [
      ...categoryIds,
      ...keepIds.where((id) => !categoryIds.contains(id)),
    ];
  }

  @override
  Future<Product> createProduct({
    required String groupId,
    required String createdById,
    required String name,
    String? categoryId,
    String? photoPath,
    String? price,
    String? linkUrl,
    String? notes,
    List<CharacteristicDraft> extraCharacteristics = const [],
    bool pinExtrasToCategory = false,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Введите название товара');
    }
    if (categoryId != null && catalog.categoryById(categoryId) == null) {
      throw const NotFoundFailure('Категория не найдена');
    }

    final now = DateTime.now();
    final product = Product(
      id: _idGen.newId(),
      groupId: groupId,
      categoryId: categoryId,
      name: trimmed,
      photoPath: photoPath,
      price: _clean(price),
      linkUrl: _clean(linkUrl),
      notes: _clean(notes),
      infoValues: const {},
      characteristicIds: _characteristicIdsForCategory(
        groupId,
        categoryId,
        const [],
      ),
      createdById: createdById,
      createdAt: now,
      updatedAt: now,
    );
    store.putProduct(product);

    for (final draft in extraCharacteristics) {
      await addCharacteristicToProduct(
        productId: product.id,
        draft: draft,
        pinToCategory: pinExtrasToCategory,
      );
    }
    return store.productById(product.id) ?? product;
  }

  @override
  Future<void> updateProduct({
    required String productId,
    String? name,
    String? categoryId,
    Object? photoPath = _unset,
    Object? price = _unset,
    Object? linkUrl = _unset,
    Object? notes = _unset,
    Map<String, String>? infoValues,
  }) async {
    final product = store.productById(productId);
    if (product == null) throw const NotFoundFailure('Товар не найден');

    final newCategoryId = categoryId ?? product.categoryId;
    final categoryChanged = newCategoryId != product.categoryId;
    if (newCategoryId != null && catalog.categoryById(newCategoryId) == null) {
      throw const NotFoundFailure('Категория не найдена');
    }

    var characteristicIds = product.characteristicIds;
    if (categoryChanged) {
      // Пересобираем: характеристики новой категории + личные товары.
      final oldCategoryIds = product.categoryId == null
          ? <String>[]
          : catalog.categoryById(product.categoryId!)?.characteristicIds ?? [];
      final personalIds =
          product.characteristicIds.where((id) => !oldCategoryIds.contains(id));
      characteristicIds = _characteristicIdsForCategory(
        product.groupId,
        newCategoryId,
        personalIds.toList(),
      );
    }

    store.putProduct(product.copyWith(
      name: name != null && name.trim().isNotEmpty ? name.trim() : product.name,
      categoryId: newCategoryId,
      photoPath: photoPath == _unset ? product.photoPath : photoPath as String?,
      price: price == _unset ? product.price : _clean(price as String?),
      linkUrl: linkUrl == _unset ? product.linkUrl : _clean(linkUrl as String?),
      notes: notes == _unset ? product.notes : _clean(notes as String?),
      infoValues: infoValues ?? product.infoValues,
      characteristicIds: characteristicIds,
      updatedAt: DateTime.now(),
    ));
  }

  @override
  Future<void> deleteProduct({required String productId}) async {
    final product = store.productById(productId);
    if (product == null) return;
    store.batch(() {
      for (final rating in store.ratingsOfProduct(productId)) {
        store.removeRating(rating.id);
      }
      for (final comment in store.commentsOfProduct(productId)) {
        store.removeComment(comment.id);
      }
      store.removeProduct(productId);
    });
  }

  @override
  Future<Characteristic> addCharacteristicToProduct({
    required String productId,
    required CharacteristicDraft draft,
    bool pinToCategory = false,
  }) async {
    final product = store.productById(productId);
    if (product == null) throw const NotFoundFailure('Товар не найден');

    if (pinToCategory) {
      if (product.categoryId == null) {
        throw const ValidationFailure(
            'У товара нет категории — закрепить характеристику не за чем');
      }
      // Закрепляем за категорией: она появится и у остальных товаров категории.
      return catalog.attachCharacteristicToCategory(
        categoryId: product.categoryId!,
        draft: draft,
      );
    }

    final entity = Characteristic(
      id: draft.existingId ?? _idGen.newId(),
      groupId: product.groupId,
      name: draft.name.trim(),
      type: draft.type,
      infoKind: draft.infoKind,
      scale: switch (draft.type) {
        CharacteristicType.scale5 => 5,
        CharacteristicType.scale10 => 10,
        CharacteristicType.yesNo => draft.scale >= 10 ? 10 : 5,
        CharacteristicType.info => draft.scale,
      },
      weight: draft.weight,
    );
    store.batch(() {
      store.putCharacteristic(entity);
      store.putProduct(product.copyWith(
        characteristicIds: [...product.characteristicIds, entity.id],
        updatedAt: DateTime.now(),
      ));
    });
    return entity;
  }

  @override
  Future<void> removeCharacteristicFromProduct({
    required String productId,
    required String characteristicId,
  }) async {
    final product = store.productById(productId);
    if (product == null) return;
    if (!product.characteristicIds.contains(characteristicId)) return;
    store.putProduct(product.copyWith(
      characteristicIds: product.characteristicIds
          .where((id) => id != characteristicId)
          .toList(),
      updatedAt: DateTime.now(),
    ));
    // Оценки по этой характеристике не удаляем — история сохраняется,
    // но в средние по товару они больше не попадают.
  }

  @override
  Future<void> setInfoValue({
    required String productId,
    required String characteristicId,
    required String value,
  }) async {
    final product = store.productById(productId);
    if (product == null) throw const NotFoundFailure('Товар не найден');
    final infoValues = Map<String, String>.of(product.infoValues);
    if (value.trim().isEmpty) {
      infoValues.remove(characteristicId);
    } else {
      infoValues[characteristicId] = value.trim();
    }
    store.putProduct(product.copyWith(
      infoValues: infoValues,
      updatedAt: DateTime.now(),
    ));
  }

  static String? _clean(String? s) =>
      s == null || s.trim().isEmpty ? null : s.trim();
}
