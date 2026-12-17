import 'package:collection/collection.dart';

import '../../domain/models/rating.dart';
import '../../domain/repositories/rating_repository.dart';
import '../store.dart';

class LocalRatingRepository implements RatingRepository {
  LocalRatingRepository({required this.store});

  final DataStore store;

  @override
  Stream<List<Rating>> watchProductRatings(String productId) =>
      store.watchRatingsOfProduct(productId);

  @override
  List<Rating> ratingsOfProduct(String productId) =>
      store.ratingsOfProduct(productId);

  @override
  Future<void> setRating({
    required String productId,
    required String characteristicId,
    required String userId,
    required double points,
  }) async {
    final product = store.productById(productId);
    if (product == null) return;
    if (!product.characteristicIds.contains(characteristicId)) return;

    final existing = store.ratingsOfProduct(productId)
        .where((r) =>
            r.characteristicId == characteristicId && r.userId == userId)
        .firstOrNull;

    final updated = (existing ?? Rating(
          productId: productId,
          characteristicId: characteristicId,
          userId: userId,
          points: points,
          updatedAt: DateTime.now(),
        ))
        .copyWith(points: points, updatedAt: DateTime.now());

    store.putRating(updated);
  }

  @override
  Future<void> clearRating({
    required String productId,
    required String characteristicId,
    required String userId,
  }) async {
    final existing = store.ratingsOfProduct(productId)
        .where((r) =>
            r.characteristicId == characteristicId && r.userId == userId)
        .firstOrNull;
    if (existing == null) return;
    store.removeRating(existing.id);
  }
}
