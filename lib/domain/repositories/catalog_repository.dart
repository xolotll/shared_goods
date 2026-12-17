import '../models/category.dart';
import '../models/characteristic.dart';
import '../models/characteristic_draft.dart';

/// Минимальный интерфейс каталога, нужный товарному репозиторию
/// (чтобы не тянуть целиком CatalogRepository ради двух операций).
abstract class CatalogApi {
  Category? categoryById(String categoryId);

  Future<Characteristic> attachCharacteristicToCategory({
    required String categoryId,
    required CharacteristicDraft draft,
  });
}

/// Абстракция над бэкендом категорий и характеристик.
abstract class CatalogRepository implements CatalogApi {
  Stream<List<Category>> watchCategories(String groupId);

  Stream<List<Characteristic>> watchCharacteristics(String groupId);

  Characteristic? characteristicById(String characteristicId);

  /// Создание категории (опционально из шаблона — сразу с характеристиками).
  Future<Category> createCategory({
    required String groupId,
    required String name,
    required String emoji,
    List<CharacteristicDraft> characteristics = const [],
  });

  /// Сохранение правок категории: имя, эмодзи.
  Future<void> renameCategory({
    required String categoryId,
    required String name,
    String? emoji,
  });

  /// Удаление категории. Запрещено, если в ней есть товары
  /// (сначала перенесите или удалите их).
  Future<void> deleteCategory({required String categoryId});

  /// Добавить характеристику, закрепив за категорией.
  /// Она автоматически дописывается всем существующим товарам категории
  /// как «неоцененная» (старые средние не ломаются).
  @override
  Future<Characteristic> attachCharacteristicToCategory({
    required String categoryId,
    required CharacteristicDraft draft,
  });

  /// Отредактировать характеристику (имя/тип/вес).
  Future<Characteristic> updateCharacteristic({
    required String characteristicId,
    required CharacteristicDraft draft,
  });

  /// Открепить характеристику от категории: существующие товары и оценки
  /// сохраняются, новые товары её больше не получают.
  Future<void> detachCharacteristicFromCategory({
    required String categoryId,
    required String characteristicId,
  });
}
