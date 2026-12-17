import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../domain/models/category.dart';
import '../../../domain/models/characteristic.dart';

/// Категории группы.
final categoriesProvider =
    StreamProvider.autoDispose.family<List<Category>, String>(
        (ref, groupId) => ref.watch(catalogRepositoryProvider).watchCategories(groupId));

/// Характеристики группы.
final characteristicsProvider =
    StreamProvider.autoDispose.family<List<Characteristic>, String>((ref, groupId) =>
        ref.watch(catalogRepositoryProvider).watchCharacteristics(groupId));

/// Карта характеристик группы по id (для быстрых lookup'ов).
final characteristicMapProvider = Provider.autoDispose
    .family<Map<String, Characteristic>, String>((ref, groupId) {
  final list = ref.watch(characteristicsProvider(groupId)).value ?? [];
  return {for (final c in list) c.id: c};
});

/// Количество товаров в категории.
final categoryProductCountProvider =
    StreamProvider.autoDispose.family<int, String>((ref, categoryId) =>
        ref.watch(storeProvider).watchCategoryProductCount(categoryId));
