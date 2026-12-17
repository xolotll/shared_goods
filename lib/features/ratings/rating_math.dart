import 'package:flutter/foundation.dart';

import '../../domain/models/characteristic.dart';
import '../../domain/models/group.dart';
import '../../domain/models/product.dart';
import '../../domain/models/rating.dart';

/// Расчет оценок товара.
///
/// Все оценочные характеристики нормализуются к 10-балльной шкале
/// (шкала 1–5 и 1–10 переводятся в 0..10, «Да/Нет» — в крайние баллы своей
/// шкалы), после чего считается взвешенное среднее.
class RatingMath {
  const RatingMath._();

  /// Оценочные характеристики товара в порядке карточки.
  static List<Characteristic> evaluatedOf(Product product, Map<String, Characteristic> all) {
    return product.characteristicIds
        .map((id) => all[id])
        .whereType<Characteristic>()
        .where((c) => c.isEvaluated)
        .toList(growable: false);
  }

  /// Справочные характеристики товара.
  static List<Characteristic> infoOf(Product product, Map<String, Characteristic> all) {
    return product.characteristicIds
        .map((id) => all[id])
        .whereType<Characteristic>()
        .where((c) => !c.isEvaluated)
        .toList(growable: false);
  }

  /// Взвешенное среднее баллов одного пользователя по товару.
  ///
  /// Учитываются только оцененные характеристики с выставленной оценкой —
  /// добавление новой неоцененной характеристики среднее не меняет.
  /// Возвращает null, если пользователь еще ничего не оценил.
  static double? personalScore(
    List<Characteristic> characteristics,
    Map<String, Map<String, Rating>> ratingsByUserThenChar,
    String userId,
  ) {
    final own = ratingsByUserThenChar[userId];
    if (own == null) return null;
    final nonNullOwn = own;
    return _weighted(
      characteristics.map((c) => MapEntry(c, nonNullOwn[c.id])),
    );
  }

  /// Общий средний балл группы: среднее личных оценок всех,
  /// кто оценил товар (каждый участник входит с равным весом,
  /// даже если оценил разное количество характеристик).
  static double? groupScore(
    List<Characteristic> characteristics,
    Map<String, Map<String, Rating>> ratingsByUserThenChar,
  ) {
    final scores = <double>[];
    for (final userId in ratingsByUserThenChar.keys) {
      final s = personalScore(characteristics, ratingsByUserThenChar, userId);
      if (s != null) scores.add(s);
    }
    if (scores.isEmpty) return null;
    return scores.sum / scores.length;
  }

  /// Максимальная разница между личными оценками участников (0..10).
  /// null, если меньше двух оценивших.
  static double? divergence(
    List<Characteristic> characteristics,
    Map<String, Map<String, Rating>> ratingsByUserThenChar,
  ) {
    final scores = <double>[];
    for (final userId in ratingsByUserThenChar.keys) {
      final s = personalScore(characteristics, ratingsByUserThenChar, userId);
      if (s != null) scores.add(s);
    }
    if (scores.length < 2) return null;
    var min = scores.first;
    var max = scores.first;
    for (final s in scores) {
      if (s < min) min = s;
      if (s > max) max = s;
    }
    return max - min;
  }

  /// Товар «спорный», если разница >= порога группы.
  static bool isDisputed(
    GroupSettings settings,
    List<Characteristic> characteristics,
    Map<String, Map<String, Rating>> ratingsByUserThenChar,
  ) {
    final d = divergence(characteristics, ratingsByUserThenChar);
    return d != null && d >= settings.divergenceThreshold;
  }

  /// Оценки, сгруппированные: userId -> (characteristicId -> Rating).
  static Map<String, Map<String, Rating>> byUserThenChar(List<Rating> ratings) {
    final result = <String, Map<String, Rating>>{};
    for (final r in ratings) {
      result.putIfAbsent(r.userId, () => {})[r.characteristicId] = r;
    }
    return result;
  }

  /// Среднее по одной характеристике среди всех оценивших её.
  static double? characteristicAverage(
    Characteristic characteristic,
    Map<String, Map<String, Rating>> ratingsByUserThenChar,
  ) {
    final points = <double>[];
    for (final perChar in ratingsByUserThenChar.values) {
      final r = perChar[characteristic.id];
      if (r != null) points.add(r.points);
    }
    if (points.isEmpty) return null;
    return points.sum / points.length;
  }

  static double? _weighted(Iterable<MapEntry<Characteristic, Rating?>> entries) {
    double weightedSum = 0;
    double weightSum = 0;
    for (final e in entries) {
      if (e.value == null) continue;
      weightedSum += e.key.weight * e.key.normalizedPoints(e.value!.points);
      weightSum += e.key.weight;
    }
    if (weightSum == 0) return null;
    return weightedSum / weightSum;
  }
}

extension _SumX on List<double> {
  double get sum => fold(0, (a, b) => a + b);
}

/// Помощник для решейдинга: пересобирает карту характеристик по id.
@immutable
class CharacteristicIndex {
  const CharacteristicIndex.of(this.byId);

  final Map<String, Characteristic> byId;

  static CharacteristicIndex build(Iterable<Characteristic> list) =>
      CharacteristicIndex.of({for (final c in list) c.id: c});
}
