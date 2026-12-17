import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/data/repositories/local_catalog_repository.dart';
import 'package:shared_goods/data/repositories/local_comment_repository.dart';
import 'package:shared_goods/data/repositories/local_group_repository.dart';
import 'package:shared_goods/data/repositories/local_product_repository.dart';
import 'package:shared_goods/data/repositories/local_rating_repository.dart';
import 'package:shared_goods/data/store.dart';
import 'package:shared_goods/domain/failures.dart';
import 'package:shared_goods/domain/models/characteristic.dart';
import 'package:shared_goods/domain/models/characteristic_draft.dart';
import 'package:shared_goods/domain/models/group.dart';

void main() {
  const owner = 'user-owner';
  const friend = 'user-friend';

  late DataStore store;
  late LocalGroupRepository groups;
  late LocalCatalogRepository catalog;
  late LocalProductRepository products;
  late LocalRatingRepository ratings;
  late LocalCommentRepository comments;

  setUp(() {
    store = DataStore();
    groups = LocalGroupRepository(store: store);
    catalog = LocalCatalogRepository(store: store);
    products = LocalProductRepository(store: store, catalog: catalog);
    ratings = LocalRatingRepository(store: store);
    comments = LocalCommentRepository(store: store);
  });

  group('LocalGroupRepository', () {
    test('создание группы: владелец первый участник, код приглашения есть', () async {
      final g = await groups.createGroup(ownerId: owner, name: '  Квартира  ');
      expect(g.name, 'Квартира');
      expect(g.memberIds, [owner]);
      expect(g.isOwner(owner), isTrue);
      expect(g.inviteCode, matches(RegExp(r'^[A-Z2-9]{4}-[A-Z2-9]{4}$')));
    });

    test('пустое название отклоняется', () async {
      expect(
        () => groups.createGroup(ownerId: owner, name: '   '),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('вход по коду (регистронезависимо), повторный вход не ошибка', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');

      final joined =
          await groups.joinByCode(userId: friend, code: g.inviteCode.toLowerCase());
      expect(joined.group.memberIds, contains(friend));
      expect(joined.alreadyMember, isFalse);
      expect(store.groupById(g.id)!.memberIds, contains(friend));

      // Повторный вход по «своей» ссылке — не ошибка: группа откроется.
      final again = await groups.joinByCode(userId: friend, code: g.inviteCode);
      expect(again.alreadyMember, isTrue);
      expect(again.group.id, g.id);
      expect(store.groupById(g.id)!.memberIds, [owner, friend]);

      expect(
        () => groups.joinByCode(userId: friend, code: 'XXXX-YYYY'),
        throwsA(isA<AppFailure>()),
      );
    });

    test('настройки меняет только владелец', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      const settings = GroupSettings(hideOthersRatingsUntilRated: true);

      expect(
        () => groups.updateSettings(groupId: g.id, actorId: friend, settings: settings),
        throwsA(isA<AccessDeniedFailure>()),
      );

      await groups.updateSettings(groupId: g.id, actorId: owner, settings: settings);
      expect(
          store.groupById(g.id)!.settings.hideOthersRatingsUntilRated, isTrue);
    });

    test('владелец не может покинуть группу', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      expect(
        () => groups.leaveGroup(groupId: g.id, userId: owner),
        throwsA(isA<AppFailure>()),
      );
    });

    test('участник покидает группу', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      await groups.joinByCode(userId: friend, code: g.inviteCode);
      await groups.leaveGroup(groupId: g.id, userId: friend);
      expect(store.groupById(g.id)!.memberIds, [owner]);
    });

    test('удаление группы стирает её данные каскадом', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final category = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final product = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: category.id);
      await ratings.setRating(
          productId: product.id,
          characteristicId: category.characteristicIds.first,
          userId: owner,
          points: 5);
      await comments.addComment(
          productId: product.id, authorId: owner, text: 'норм');

      expect(
        () => groups.deleteGroup(groupId: g.id, actorId: friend),
        throwsA(isA<AccessDeniedFailure>()),
      );

      await groups.deleteGroup(groupId: g.id, actorId: owner);
      expect(store.groupById(g.id), isNull);
      expect(store.categoryById(category.id), isNull);
      expect(store.productById(product.id), isNull);
      expect(store.ratingsOfProduct(product.id), isEmpty);
      expect(store.commentsOfProduct(product.id), isEmpty);
    });

    test('код приглашения можно перевыпустить', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final oldCode = g.inviteCode;
      await groups.regenerateInviteCode(groupId: g.id, actorId: owner);
      expect(store.groupById(g.id)!.inviteCode, isNot(oldCode));
    });
  });

  group('LocalCatalogRepository', () {
    test('категория создается с характеристиками из шаблона', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
        groupId: g.id,
        name: 'Техника',
        emoji: '📱',
        characteristics: const [
          CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          CharacteristicDraft(
              name: 'Цена', type: CharacteristicType.info, infoKind: InfoKind.price),
        ],
      );

      expect(cat.characteristicIds, hasLength(2));
      final chars = store.characteristicsOf(g.id);
      expect(chars.map((c) => c.name), containsAll(['Качество', 'Цена']));
      expect(
          chars.firstWhere((c) => c.name == 'Качество').isEvaluated, isTrue);
      expect(chars.firstWhere((c) => c.name == 'Цена').isEvaluated, isFalse);
    });

    test('пустое имя характеристики отклоняется', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      expect(
        () => catalog.createCategory(
            groupId: g.id,
            name: 'Категория',
            emoji: '📦',
            characteristics: const [
              CharacteristicDraft(name: '  ', type: CharacteristicType.scale5),
            ]),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('нельзя удалить категорию с товарами', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(groupId: g.id, name: 'Техника', emoji: '📱');
      await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);

      expect(
        () => catalog.deleteCategory(categoryId: cat.id),
        throwsA(isA<AppFailure>()),
      );

      // Пустую — можно.
      final empty =
          await catalog.createCategory(groupId: g.id, name: 'Пустая', emoji: '📦');
      await catalog.deleteCategory(categoryId: empty.id);
      expect(store.categoryById(empty.id), isNull);
    });

    test('закрепление характеристики за категорией дописывает её существующим товарам',
        () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final existing = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);

      final attached = await catalog.attachCharacteristicToCategory(
        categoryId: cat.id,
        draft: const CharacteristicDraft(
            name: 'Батарея', type: CharacteristicType.scale10, weight: 2),
      );

      // Появилась и у категории, и у существующего товара как неоцененная.
      expect(store.categoryById(cat.id)!.characteristicIds, contains(attached.id));
      expect(
          store.productById(existing.id)!.characteristicIds, contains(attached.id));

      // Новая характеристика не ломает средние: оценок по ней просто нет.
      expect(
          store.ratingsOfProduct(existing.id)
              .where((r) => r.characteristicId == attached.id),
          isEmpty);
    });

    test('открепление: товары и оценки сохраняются, новые товары её не получают',
        () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
            CharacteristicDraft(name: 'Батарея', type: CharacteristicType.scale10),
          ]);
      final p1 = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);
      await ratings.setRating(
          productId: p1.id,
          characteristicId: cat.characteristicIds.last,
          userId: owner,
          points: 9);

      final detachedId = cat.characteristicIds.last;
      await catalog.detachCharacteristicFromCategory(
          categoryId: cat.id, characteristicId: detachedId);

      // Категория жива и больше не содержит открепленную характеристику.
      expect(store.categoryById(cat.id)!.characteristicIds,
          isNot(contains(detachedId)));
      final fresh = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Мышь', categoryId: cat.id);
      expect(
          store.productById(fresh.id)!.characteristicIds,
          isNot(contains(detachedId)));
      // Старый товар сохранил характеристику и оценку по ней.
      expect(
          store.productById(p1.id)!.characteristicIds, contains(detachedId));
      expect(
          store.ratingsOfProduct(p1.id)
              .any((r) => r.characteristicId == detachedId),
          isTrue);
    });

    test('редактирование характеристики меняет имя и вес', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final id = cat.characteristicIds.single;
      final updated = await catalog.updateCharacteristic(
        characteristicId: id,
        draft: const CharacteristicDraft(
            name: 'Надежность', type: CharacteristicType.scale5, weight: 3),
      );
      expect(updated.name, 'Надежность');
      expect(updated.weight, 3);
      expect(store.characteristicById(id)!.weight, 3);
    });
  });

  group('LocalProductRepository', () {
    test('товар наследует характеристики категории, пустое имя отклоняется',
        () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);

      expect(
        () => products.createProduct(
            groupId: g.id, createdById: owner, name: '  '),
        throwsA(isA<ValidationFailure>()),
      );

      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);
      expect(p.characteristicIds, cat.characteristicIds);

      // Несуществующая категория — ошибка.
      expect(
        () => products.createProduct(
            groupId: g.id, createdById: owner, name: 'X', categoryId: 'nope'),
        throwsA(isA<NotFoundFailure>()),
      );
    });

    test('добавление характеристики «только для этого товара»', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final p1 = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);
      final p2 = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Мышь', categoryId: cat.id);

      final added = await products.addCharacteristicToProduct(
        productId: p1.id,
        draft:
            const CharacteristicDraft(name: 'Тачпад', type: CharacteristicType.yesNo),
      );

      expect(store.productById(p1.id)!.characteristicIds, contains(added.id));
      // Личная: у другого товара категории её нет.
      expect(
          store.productById(p2.id)!.characteristicIds, isNot(contains(added.id)));
      expect(store.categoryById(cat.id)!.characteristicIds, isNot(contains(added.id)));
    });

    test('добавление с закреплением за категорией видно всем товарам категории',
        () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(groupId: g.id, name: 'Техника', emoji: '📱');
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);

      await products.addCharacteristicToProduct(
        productId: p.id,
        draft: const CharacteristicDraft(
            name: 'Батарея', type: CharacteristicType.scale10),
        pinToCategory: true,
      );

      expect(store.categoryById(cat.id)!.characteristicIds, hasLength(1));
      expect(store.productById(p.id)!.characteristicIds, hasLength(1));
    });

    test('закрепление без категории — понятная ошибка', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук');

      expect(
        () => products.addCharacteristicToProduct(
          productId: p.id,
          draft:
              const CharacteristicDraft(name: 'X', type: CharacteristicType.scale5),
          pinToCategory: true,
        ),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('смена категории пересобирает характеристики: закрепленные новой + личные',
        () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final tech = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final clothes = await catalog.createCategory(
          groupId: g.id,
          name: 'Одежда',
          emoji: '👕',
          characteristics: const [
            CharacteristicDraft(name: 'Материал', type: CharacteristicType.scale5),
          ]);

      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Футболка-гаджет', categoryId: tech.id);
      // Личная характеристика.
      final own = await products.addCharacteristicToProduct(
        productId: p.id,
        draft: const CharacteristicDraft(
            name: 'Личное', type: CharacteristicType.yesNo),
      );

      await products.updateProduct(
          productId: p.id, name: 'Футболка', categoryId: clothes.id);

      final updated = store.productById(p.id)!;
      expect(updated.name, 'Футболка');
      // От новой категории...
      expect(
          updated.characteristicIds,
          containsAll([
            store.categoryById(clothes.id)!.characteristicIds.single,
            own.id, // ...и личные.
          ]));
      expect(updated.characteristicIds,
          isNot(contains(tech.characteristicIds.single)));
    });

    test('удаление характеристики из товара сохраняет оценки в базе', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);
      final charId = cat.characteristicIds.single;
      await ratings.setRating(
          productId: p.id, characteristicId: charId, userId: owner, points: 4);

      await products.removeCharacteristicFromProduct(
          productId: p.id, characteristicId: charId);

      expect(store.productById(p.id)!.characteristicIds, isEmpty);
      expect(store.ratingsOfProduct(p.id).single.points, 4); // история жива
    });

    test('справочное значение записывается и чистится', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(
                name: 'Ссылка', type: CharacteristicType.info, infoKind: InfoKind.link),
          ]);
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);
      final charId = cat.characteristicIds.single;

      await products.setInfoValue(
          productId: p.id, characteristicId: charId, value: '  ozon.ru ');
      expect(store.productById(p.id)!.infoValues[charId], 'ozon.ru');

      await products.setInfoValue(
          productId: p.id, characteristicId: charId, value: '   ');
      expect(store.productById(p.id)!.infoValues, isEmpty);
    });

    test('удаление товара стирает его оценки и комментарии', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(groupId: g.id, name: 'Техника', emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);
      await ratings.setRating(
          productId: p.id,
          characteristicId: cat.characteristicIds.single,
          userId: owner,
          points: 5);
      await comments.addComment(productId: p.id, authorId: owner, text: 'норм');

      await products.deleteProduct(productId: p.id);

      expect(store.productById(p.id), isNull);
      expect(store.ratingsOfProduct(p.id), isEmpty);
      expect(store.commentsOfProduct(p.id), isEmpty);
    });
  });

  group('LocalRatingRepository', () {
    test('оценка создается и обновляется одним и тем же вызовом', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(
          groupId: g.id,
          name: 'Техника',
          emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);
      final charId = cat.characteristicIds.single;

      await ratings.setRating(
          productId: p.id, characteristicId: charId, userId: owner, points: 3);
      await ratings.setRating(
          productId: p.id, characteristicId: charId, userId: owner, points: 5);

      final list = store.ratingsOfProduct(p.id);
      expect(list, hasLength(1)); // не задублировалась
      expect(list.single.points, 5);
      expect(list.single.userId, owner);
    });

    test('оценка не принадлежащей товару характеристики игнорируется', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук');

      await ratings.setRating(
          productId: p.id, characteristicId: 'alien', userId: owner, points: 5);
      expect(store.ratingsOfProduct(p.id), isEmpty);
    });

    test('clearRating снимает оценку', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final cat = await catalog.createCategory(groupId: g.id, name: 'Техника', emoji: '📱',
          characteristics: const [
            CharacteristicDraft(name: 'Качество', type: CharacteristicType.scale5),
          ]);
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук', categoryId: cat.id);
      final charId = cat.characteristicIds.single;

      await ratings.setRating(
          productId: p.id, characteristicId: charId, userId: owner, points: 3);
      await ratings.clearRating(
          productId: p.id, characteristicId: charId, userId: owner);
      expect(store.ratingsOfProduct(p.id), isEmpty);
    });
  });

  group('LocalCommentRepository', () {
    test('добавление, редактирование и удаление своего комментария', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук');

      final c = await comments.addComment(
          productId: p.id, authorId: owner, text: '  беру  ');
      expect(c.text, 'беру');
      expect(store.commentCountOfProduct(p.id), 1);

      await comments.updateComment(
          commentId: c.id, actorId: owner, text: 'не беру');
      expect(store.commentById(c.id)!.text, 'не беру');

      await comments.deleteComment(commentId: c.id, actorId: owner);
      expect(store.commentById(c.id), isNull);
    });

    test('чужой комментарий редактировать и удалять нельзя', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук');
      final c = await comments.addComment(
          productId: p.id, authorId: owner, text: 'норм');

      expect(
        () => comments.updateComment(
            commentId: c.id, actorId: friend, text: 'взлом'),
        throwsA(isA<AccessDeniedFailure>()),
      );
      expect(
        () => comments.deleteComment(commentId: c.id, actorId: friend),
        throwsA(isA<AccessDeniedFailure>()),
      );
      expect(store.commentById(c.id)!.text, 'норм');
    });

    test('пустой комментарий отклоняется', () async {
      final g = await groups.createGroup(ownerId: owner, name: 'Квартира');
      final p = await products.createProduct(
          groupId: g.id, createdById: owner, name: 'Ноутбук');
      expect(
        () => comments.addComment(productId: p.id, authorId: owner, text: '   '),
        throwsA(isA<ValidationFailure>()),
      );
    });
  });
}
