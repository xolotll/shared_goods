import 'package:flutter/foundation.dart';

import '../../domain/models/characteristic.dart';
import '../../domain/models/group.dart';
import '../../domain/models/product.dart';
import '../../domain/models/rating.dart';
import 'rating_math.dart';

/// Сводка рейтингов товара для UI: личный балл, общий балл группы,
/// расхождение, «спорность», прогресс моего оценивания и нужно ли
/// скрывать чужие оценки.
@immutable
class ProductRatingSummary {
  const ProductRatingSummary({
    required this.personalScore,
    required this.groupScore,
    required this.divergence,
    required this.disputed,
    required this.hideFromMe,
    required this.evaluatedCount,
    required this.myRatedCount,
  });

  /// Личный средний балл текущего пользователя (0..10) или null.
  final double? personalScore;

  /// Общий средний балл группы (0..10) или null.
  final double? groupScore;

  /// Максимальная разница между личными оценками участников.
  final double? divergence;

  /// Разница >= порога группы -> «спорный».
  final bool disputed;

  /// Включено ли скрытие чужих оценок для меня (пока не оценил всё сам).
  final bool hideFromMe;

  /// Сколько оценочных характеристик у товара.
  final int evaluatedCount;

  /// Сколько из них я уже оценил.
  final int myRatedCount;

  /// Оценил ли я все оценочные характеристики товара.
  bool get fullyRatedByMe => evaluatedCount == 0 || myRatedCount >= evaluatedCount;

  /// Есть ли у меня хоть одна оценка (для фильтра «неоцененные»).
  bool get notRatedByMe => myRatedCount == 0 || !fullyRatedByMe;
}

/// Расчет сводки по товару. Чистая функция — покрыта тестами.
ProductRatingSummary computeProductRatingSummary({
  required Product product,
  required Map<String, Characteristic> allCharacteristics,
  required Map<String, Map<String, Rating>> ratingsByUserThenChar,
  required GroupSettings settings,
  required String currentUserId,
}) {
  final evaluated =
      RatingMath.evaluatedOf(product, allCharacteristics);
  final personal =
      RatingMath.personalScore(evaluated, ratingsByUserThenChar, currentUserId);
  final group = RatingMath.groupScore(evaluated, ratingsByUserThenChar);
  final div = RatingMath.divergence(evaluated, ratingsByUserThenChar);

  final mine = ratingsByUserThenChar[currentUserId] ?? const <String, Rating>{};
  final myRatedCount = evaluated
      .where((c) => mine.containsKey(c.id))
      .length;

  final fullyRated =
      evaluated.isEmpty || myRatedCount >= evaluated.length;
  final hideFromMe =
      settings.hideOthersRatingsUntilRated && !fullyRated;

  return ProductRatingSummary(
    personalScore: personal,
    groupScore: group,
    divergence: div,
    disputed: div != null && div >= settings.divergenceThreshold,
    hideFromMe: hideFromMe,
    evaluatedCount: evaluated.length,
    myRatedCount: myRatedCount,
  );
}
