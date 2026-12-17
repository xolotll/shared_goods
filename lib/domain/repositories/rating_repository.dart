import '../models/rating.dart';

/// Абстракция над бэкендом оценок.
abstract class RatingRepository {
  Stream<List<Rating>> watchProductRatings(String productId);

  List<Rating> ratingsOfProduct(String productId);

  /// Выставить/обновить свою оценку.
  Future<void> setRating({
    required String productId,
    required String characteristicId,
    required String userId,
    required double points,
  });

  /// Сбросить свою оценку.
  Future<void> clearRating({
    required String productId,
    required String characteristicId,
    required String userId,
  });
}
