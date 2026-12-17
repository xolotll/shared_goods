import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/domain/models/characteristic.dart';
import 'package:shared_goods/domain/models/group.dart';
import 'package:shared_goods/domain/models/product.dart';
import 'package:shared_goods/domain/models/rating.dart';
import 'package:shared_goods/features/ratings/rating_math.dart';
import 'package:shared_goods/features/ratings/rating_summary.dart';

void main() {
  final quality = Characteristic(
    id: 'quality',
    groupId: 'g',
    name: 'Качество',
    type: CharacteristicType.scale5,
  );
  final delivery = Characteristic(
    id: 'delivery',
    groupId: 'g',
    name: 'Доставка',
    type: CharacteristicType.scale10,
  );
  final link = Characteristic(
    id: 'link',
    groupId: 'g',
    name: 'Ссылка',
    type: CharacteristicType.info,
    infoKind: InfoKind.link,
  );

  final charMap = {quality.id: quality, delivery.id: delivery, link.id: link};

  final product = Product(
    id: 'p',
    groupId: 'g',
    categoryId: null,
    name: 'Товар',
    infoValues: const {},
    characteristicIds: [quality.id, delivery.id, link.id],
    createdById: 'me',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  Rating r(String user, String char, double points) => Rating(
        productId: product.id,
        characteristicId: char,
        userId: user,
        points: points,
        updatedAt: DateTime(2026, 1, 1),
      );

  ProductRatingSummary summarize(Map<String, Map<String, Rating>> ratings,
          {bool hide = false, String me = 'me'}) =>
      computeProductRatingSummary(
        product: product,
        allCharacteristics: charMap,
        ratingsByUserThenChar: ratings,
        settings: GroupSettings(hideOthersRatingsUntilRated: hide),
        currentUserId: me,
      );

  test('справочные характеристики не считаются оценочными', () {
    final s = summarize(const {});
    expect(s.evaluatedCount, 2); // quality + delivery, без link
    expect(s.myRatedCount, 0);
  });

  test('товар без оценочных характеристик считается полностью оцененным', () {
    final summary = computeProductRatingSummary(
      product: Product(
        id: 'p2',
        groupId: 'g',
        categoryId: null,
        name: 'Только справочные',
        infoValues: const {},
        characteristicIds: [link.id],
        createdById: 'me',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ),
      allCharacteristics: charMap,
      ratingsByUserThenChar: const {},
      settings: const GroupSettings(hideOthersRatingsUntilRated: true),
      currentUserId: 'me',
    );
    expect(summary.fullyRatedByMe, isTrue);
    expect(summary.hideFromMe, isFalse);
  });

  group('скрытие чужих оценок до выставления своих', () {
    test('скрыто, пока я не оценил всё (даже частично оценено)', () {
      final s = summarize(RatingMath.byUserThenChar([r('me', 'quality', 5)]),
          hide: true);
      expect(s.myRatedCount, 1);
      expect(s.fullyRatedByMe, isFalse);
      expect(s.hideFromMe, isTrue);
    });

    test('открыто, когда я оценил все оценочные характеристики', () {
      final s = summarize(
        RatingMath.byUserThenChar(
            [r('me', 'quality', 5), r('me', 'delivery', 9)]),
        hide: true,
      );
      expect(s.fullyRatedByMe, isTrue);
      expect(s.hideFromMe, isFalse);
    });

    test('открыто, если настройка скрытия выключена', () {
      final s = summarize(const {}, hide: false);
      expect(s.hideFromMe, isFalse);
    });

    test('фильтр «неоцененные мной»: ничего или не всё оценено', () {
      final none = summarize(const {}, hide: false);
      expect(none.notRatedByMe, isTrue);

      final partial =
          summarize(RatingMath.byUserThenChar([r('me', 'quality', 4)]), hide: false);
      expect(partial.notRatedByMe, isTrue);

      final full = summarize(
        RatingMath.byUserThenChar(
            [r('me', 'quality', 4), r('me', 'delivery', 8)]),
        hide: false,
      );
      expect(full.notRatedByMe, isFalse);
    });
  });

  test('личный и общий баллы и спорность считаются вместе', () {
    // me: quality=5 (->10) delivery=9 (->(9-1)/9*10 = 8.888..)
    final ratings = RatingMath.byUserThenChar([
      r('me', 'quality', 5),
      r('me', 'delivery', 9),
      r('friend', 'quality', 1), // -> 0
      r('friend', 'delivery', 1), // -> 0
    ]);
    final s = summarize(ratings, hide: false);

    final mine = RatingMath.personalScore(
        RatingMath.evaluatedOf(product, charMap), ratings, 'me')!;
    final other = RatingMath.personalScore(
        RatingMath.evaluatedOf(product, charMap), ratings, 'friend')!;

    expect(s.personalScore, closeTo(mine, 1e-9));
    expect(s.groupScore, closeTo((mine + other) / 2, 1e-9));
    expect(s.divergence, closeTo(mine - other, 1e-9));
    expect(s.disputed, isTrue); // расхождение ~9 > 3
  });
}
