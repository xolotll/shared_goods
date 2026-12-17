import '../models/characteristic.dart';
import '../models/characteristic_draft.dart';
import '../models/product.dart';

/// Абстракция над бэкендом товаров.
abstract class ProductRepository {
  Stream<List<Product>> watchProducts(String groupId);

  Product? productById(String productId);

  /// Создание товара. Характеристики берутся из категории (если выбрана),
  /// сверх того можно добавить свои — только для товара или закрепив
  /// за категорией.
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
  });

  /// Правка товара. При смене категории набор характеристик
  /// пересобирается: закрепленные за новой категорией + «личные» товара.
  Future<void> updateProduct({
    required String productId,
    String? name,
    String? categoryId,
    Object? photoPath = _unset,
    Object? price = _unset,
    Object? linkUrl = _unset,
    Object? notes = _unset,
    Map<String, String>? infoValues,
  });

  Future<void> deleteProduct({required String productId});

  /// Добавить характеристику «на лету»: только этому товару или,
  /// если [pinToCategory], — сразу закрепить за категорией (тогда она
  /// появится и у остальных товаров категории).
  Future<Characteristic> addCharacteristicToProduct({
    required String productId,
    required CharacteristicDraft draft,
    bool pinToCategory = false,
  });

  /// Убрать характеристику из карточки этого товара.
  /// Оценки в базе сохраняются, но перестают участвовать в расчетах.
  Future<void> removeCharacteristicFromProduct({
    required String productId,
    required String characteristicId,
  });

  /// Записать значение справочной характеристики товара.
  Future<void> setInfoValue({
    required String productId,
    required String characteristicId,
    required String value,
  });

  static const _unset = Object();
}
