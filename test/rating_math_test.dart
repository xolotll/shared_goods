import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/domain/models/characteristic.dart';
import 'package:shared_goods/domain/models/group.dart';
import 'package:shared_goods/domain/models/rating.dart';
import 'package:shared_goods/features/ratings/rating_math.dart';

void main() {
  group('Characteristic: нормализация баллов', () {
    test('шкала 1–5 переводится в 0..10', () {
      final c = Characteristic(
        id: 'c',
        groupId: 'g',
        name: 'Качество',
        type: CharacteristicType.scale5,
      );
      expect(c.minPoints, 1);
      expect(c.maxPoints, 5);
      expect(c.normalizedPoints(1), 0);
      expect(c.normalizedPoints(3), 5);
      expect(c.normalizedPoints(5), 10);
    });

    test('шкала 1–10 переводится в 0..10', () {
      final c = Characteristic(
        id: 'c',
        groupId: 'g',
        name: 'Качество',
        type: CharacteristicType.scale10,
      );
      expect(c.normalizedPoints(1), 0);
      expect(c.normalizedPoints(10), 10);
    });

    test('да/нет: шкала 5 -> Да=5, Нет=1', () {
      final c = Characteristic(
        id: 'c',
        groupId: 'g',
        name: 'Наличие',
        type: CharacteristicType.yesNo,
        scale: 5,
      );
      expect(c.minPoints, 1);
      expect(c.maxPoints, 5);
      expect(c.normalizedPoints(5), 10); // Да
      expect(c.normalizedPoints(1), 0); // Нет
    });

    test('да/нет: шкала 10 -> Да=10, Нет=0', () {
      final c = Characteristic(
        id: 'c',
        groupId: 'g',
        name: 'Наличие',
        type: CharacteristicType.yesNo,
        scale: 10,
      );
      expect(c.minPoints, 0);
      expect(c.maxPoints, 10);
      expect(c.normalizedPoints(10), 10);
      expect(c.normalizedPoints(0), 0);
    });

    test('справочная характеристика не оценочная', () {
      final c = Characteristic(
        id: 'c',
        groupId: 'g',
        name: 'Цена',
        type: CharacteristicType.info,
        infoKind: InfoKind.price,
      );
      expect(c.isEvaluated, isFalse);
    });
  });

  group('RatingMath', () {
    final quality = Characteristic(
      id: 'quality',
      groupId: 'g',
      name: 'Качество',
      type: CharacteristicType.scale5,
    );
    final price = Characteristic(
      id: 'price',
      groupId: 'g',
      name: 'Цена',
      type: CharacteristicType.scale5,
      weight: 2,
    );
    final chars = [quality, price];

    Rating r(String user, String char, double points) => Rating(
          productId: 'p',
          characteristicId: char,
          userId: user,
          points: points,
          updatedAt: DateTime(2026, 1, 1),
        );

    test('byUserThenChar группирует оценки по пользователю', () {
      final map = RatingMath.byUserThenChar([r('u1', 'quality', 5), r('u1', 'price', 3), r('u2', 'quality', 4)]);
      expect(map.keys.toSet(), {'u1', 'u2'});
      expect(map['u1']!['quality']!.points, 5);
      expect(map['u1']!['price']!.points, 3);
      expect(map['u2']!['price'], isNull);
    });

    test('личный балл — взвешенное среднее нормализованных оценок', () {
      // u1: quality=5 (->10) вес 1, price=1 (->0) вес 2 => (1*10 + 2*0)/3
      final map = RatingMath.byUserThenChar([r('u1', 'quality', 5), r('u1', 'price', 1)]);
      final score = RatingMath.personalScore(chars, map, 'u1')!;
      expect(score, closeTo(10 / 3, 1e-9));
    });

    test('личный балл не меняется от неоцененных характеристик', () {
      // Оценена только quality. Price есть в списке, но без оценки —
      // она пропускается, а не считается за 0.
      final map = RatingMath.byUserThenChar([r('u1', 'quality', 5)]);
      final withAll = RatingMath.personalScore(chars, map, 'u1');
      final onlyRated = RatingMath.personalScore([quality], map, 'u1');

      expect(withAll, closeTo(10, 1e-9));
      expect(withAll, onlyRated);
    });

    test('личный балл null, если пользователь ничего не оценил', () {
      final map = RatingMath.byUserThenChar([r('u2', 'quality', 5)]);
      expect(RatingMath.personalScore(chars, map, 'u1'), isNull);
    });

    test('общий балл — среднее личных баллов (участники равны)', () {
      // u1: (1*10 + 2*0)/3 = 10/3; u2: quality=5(->10), price=3(->5) => (10+10)/3 = 20/3
      // среднее = (10/3 + 20/3)/2 = 5
      final map = RatingMath.byUserThenChar([
        r('u1', 'quality', 5),
        r('u1', 'price', 1),
        r('u2', 'quality', 5),
        r('u2', 'price', 3),
      ]);
      expect(RatingMath.groupScore(chars, map), closeTo(5, 1e-9));
    });

    test('общий балл null без оценивших', () {
      expect(RatingMath.groupScore(chars, RatingMath.byUserThenChar([])), isNull);
    });

    test('расхождение — максимум минус минимум личных баллов', () {
      final map = RatingMath.byUserThenChar([
        r('u1', 'quality', 5),
        r('u1', 'price', 1),
        r('u2', 'quality', 5),
        r('u2', 'price', 3),
      ]);
      expect(RatingMath.divergence(chars, map), closeTo(10 / 3, 1e-9));
    });

    test('расхождение null меньше двух оценивших', () {
      final map = RatingMath.byUserThenChar([r('u1', 'quality', 5)]);
      expect(RatingMath.divergence(chars, map), isNull);
    });

    test('isDisputed: порог по умолчанию 3 балла', () {
      final map = RatingMath.byUserThenChar([
        r('u1', 'quality', 5),
        r('u1', 'price', 1),
        r('u2', 'quality', 5),
        r('u2', 'price', 3),
      ]);
      // расхождение 10/3 >= 3
      expect(RatingMath.isDisputed(const GroupSettings(), chars, map), isTrue);
      expect(
        RatingMath.isDisputed(
            const GroupSettings(divergenceThreshold: 3.5), chars, map),
        isFalse,
      );
    });

    test('среднее по характеристике — в её родной шкале', () {
      final map = RatingMath.byUserThenChar([
        r('u1', 'quality', 5),
        r('u2', 'quality', 3),
      ]);
      expect(RatingMath.characteristicAverage(quality, map), 4);
    });

    test('среднее по характеристике null без оценок', () {
      expect(
        RatingMath.characteristicAverage(quality, RatingMath.byUserThenChar([])),
        isNull,
      );
    });
  });
}
