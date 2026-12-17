import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/data/store.dart';
import 'package:shared_goods/domain/models/category.dart';
import 'package:shared_goods/domain/models/characteristic.dart';
import 'package:shared_goods/domain/models/group.dart';
import 'package:shared_goods/domain/models/product.dart';
import 'package:shared_goods/domain/models/product_comment.dart';
import 'package:shared_goods/domain/models/rating.dart';
import 'package:shared_goods/domain/models/user_profile.dart';
import 'package:shared_goods/domain/sync/sync_models.dart';

void main() {
  late DataStore store;

  Group group(String id, {List<String> members = const ['u1']}) => Group(
        id: id,
        name: 'Группа $id',
        ownerId: members.first,
        memberIds: members,
        inviteCode: 'CODE-$id',
        settings: const GroupSettings(),
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );

  Product product(String id, String groupId) => Product(
        id: id,
        groupId: groupId,
        categoryId: null,
        name: 'Товар $id',
        infoValues: const {},
        characteristicIds: const [],
        createdById: 'u1',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      );

  setUp(() {
    store = DataStore();
  });

  test('put/get: сущности доступны по id', () {
    final g = group('g1');
    final p = product('p1', 'g1');
    store
      ..putGroup(g)
      ..putProduct(p)
      ..putUser(UserProfile(
        id: 'u1',
        email: 'a@b.c',
        name: 'Анна',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1),
      ));

    expect(store.groupById('g1'), g);
    expect(store.productById('p1'), p);
    expect(store.userById('u1')?.name, 'Анна');
    expect(store.productsOf('g1'), [p]);
    expect(store.groups, [g]);
    expect(store.membersOf('g1').map((u) => u.id), ['u1']);
  });

  test('локальные мутации уходят в onLocalChange, remote — нет', () {
    final ops = <ChangeOp>[];
    store.onLocalChange = ops.add;

    final g = group('g1');
    store.putGroup(g); // local: true по умолчанию
    store.putGroup(group('g2'), local: false); // «пришло с бэкенда»
    store.removeGroup('g1', local: false); // удаление «с бэкенда»
    store.removeGroup('g2', local: true); // локальное удаление

    // В очередь идут только локальные операции.
    expect(ops, hasLength(2));
    expect(ops[0].type, EntityType.group);
    expect(ops[0].entityId, 'g1');
    expect(ops[0].deleted, isFalse);
    expect(ops[0].payload, g.toJson());
    expect(ops[1].deleted, isTrue);
    // Флаг local — только про очередь: данные применяются в любом случае.
    expect(store.groupById('g1'), isNull);
    expect(store.groupById('g2'), isNull);
  });

  test('batch: несколько мутаций — одно событие изменений', () async {
    final changes = <int>[];
    final sub = store.changes.listen((_) => changes.add(changes.length));
    addTearDown(sub.cancel);

    store.batch(() {
      for (var i = 0; i < 5; i++) {
        store.putProduct(product('p$i', 'g1'));
      }
    });
    await Future<void>.delayed(Duration.zero);
    expect(store.productsOf('g1'), hasLength(5));
    expect(changes, hasLength(1));
  });

  test('watch-потоки обновляются и отдают актуальные списки', () async {
    final events = <List<Product>>[];
    final sub = store.watchProducts('g1').listen(events.add);
    addTearDown(sub.cancel);
    // Первый yield приходит сразу.
    await Future<void>.delayed(Duration.zero);
    expect(events.last, isEmpty);

    store.putProduct(product('p1', 'g1'));
    store.putProduct(product('p2', 'g1'));
    await Future<void>.delayed(Duration.zero);
    expect(events.last, hasLength(2));

    store.removeProduct('p1');
    await Future<void>.delayed(Duration.zero);
    expect(events.last.map((p) => p.id), ['p2']);
  });

  test('applyRemoteSnapshot полностью заменяет кэш', () {
    store.putProduct(product('old', 'g1'));

    final g = group('g9');
    final p = product('p9', 'g9');
    final c = Characteristic(
        id: 'c1', groupId: 'g9', name: 'Качество', type: CharacteristicType.scale5);
    final r = Rating(
        productId: 'p9',
        characteristicId: 'c1',
        userId: 'u1',
        points: 5,
        updatedAt: DateTime(2026, 1, 1));
    final comment = ProductComment(
        id: 'cm1',
        productId: 'p9',
        authorId: 'u1',
        text: 'привет',
        createdAt: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 1, 1));

    store.applyRemoteSnapshot(Snapshot(
      users: [
        UserProfile(
          id: 'u1',
          email: 'a@b.c',
          name: 'Анна',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        )
      ],
      groups: [g],
      categories: const [],
      characteristics: [c],
      products: [p],
      ratings: [r],
      comments: [comment],
    ));

    expect(store.productById('old'), isNull); // старое стерто
    expect(store.groups.map((e) => e.id), ['g9']);
    expect(store.productsOf('g9'), [p]);
    expect(store.ratingsOfProduct('p9'), [r]);
    expect(store.commentsOfProduct('p9'), [comment]);
    expect(store.commentCountOfProduct('p9'), 1);
  });

  test('ratingsOfGroup возвращает оценки только по товарам группы', () {
    store.putGroup(group('g1'));
    store.putGroup(group('g2'));
    store.putProduct(product('p1', 'g1'));
    store.putProduct(product('p2', 'g2'));
    store.putRating(Rating(
        productId: 'p1',
        characteristicId: 'c',
        userId: 'u1',
        points: 5,
        updatedAt: DateTime(2026, 1, 1)));
    store.putRating(Rating(
        productId: 'p2',
        characteristicId: 'c',
        userId: 'u1',
        points: 3,
        updatedAt: DateTime(2026, 1, 1)));

    expect(store.ratingsOfGroup('g1'), hasLength(1));
    expect(store.ratingsOfProduct('p1').first.points, 5);
  });

  test('Snapshot ходит через json без конфликта Category с foundation',
      () {
    // Регрессия: flutter/foundation экспортирует свою Category — раньше
    // это ломало типизацию снапшота и DataStore. Проверяем полный цикл.
    final snapshot = Snapshot(
      users: [
        UserProfile(
          id: 'u1',
          email: 'a@b.c',
          name: 'Анна',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        )
      ],
      groups: [group('g1')],
      categories: [
        Category(
          id: 'cat1',
          groupId: 'g1',
          name: 'Техника',
          emoji: '📱',
          characteristicIds: const ['c1'],
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        )
      ],
      characteristics: [
        Characteristic(
            id: 'c1', groupId: 'g1', name: 'Качество', type: CharacteristicType.scale5),
      ],
      products: [product('p1', 'g1')],
      ratings: [
        Rating(
            productId: 'p1',
            characteristicId: 'c1',
            userId: 'u1',
            points: 5,
            updatedAt: DateTime(2026, 1, 1))
      ],
      comments: const [],
    );

    final restored = Snapshot.fromJson(snapshot.toJson());
    expect(restored.categories.single.name, 'Техника');
    expect(restored.categories.single.characteristicIds, ['c1']);
    expect(restored.ratings.single.points, 5);

    store.applyRemoteSnapshot(restored);
    expect(store.categoryById('cat1')!.name, 'Техника');
    expect(store.characteristicsOf('g1').single.isEvaluated, isTrue);
  });
}
