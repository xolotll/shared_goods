import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/core/storage/key_value_storage.dart';
import 'package:shared_goods/data/repositories/local_group_repository.dart';
import 'package:shared_goods/data/store.dart';
import 'package:shared_goods/data/sync/local_remote_data_source.dart';
import 'package:shared_goods/data/sync/outbox_queue.dart';
import 'package:shared_goods/data/sync/sync_service.dart';
import 'package:shared_goods/domain/models/group.dart';
import 'package:shared_goods/domain/sync/remote_data_source.dart';
import 'package:shared_goods/domain/sync/sync_models.dart';

void main() {
  Group makeGroup(String id, {String name = 'Группа', DateTime? updatedAt}) => Group(
        id: id,
        name: name,
        ownerId: 'u1',
        memberIds: const ['u1'],
        inviteCode: 'CODE-$id',
        settings: const GroupSettings(),
        createdAt: DateTime(2026, 1, 1),
        updatedAt: updatedAt ?? DateTime(2026, 1, 1),
      );

  ChangeOp op(Group g) => ChangeOp(
        type: EntityType.group,
        entityId: g.id,
        deleted: false,
        payload: g.toJson(),
        updatedAt: g.updatedAt,
      );

  test('OutboxQueue сворачивает операции по одной сущности', () async {
    final storage = InMemoryKeyValueStorage();
    final outbox = OutboxQueue(storage: storage);

    await outbox.add(op(makeGroup('g1', name: 'A')));
    await outbox.add(op(makeGroup('g1', name: 'B')));
    await outbox.add(op(makeGroup('g2')));

    expect(outbox.ops, hasLength(2)); // g1 представлен последней версией
    expect(
        outbox.ops
            .singleWhere((o) => o.entityId == 'g1')
            .payload['name'],
        'B');
    expect(outbox.pendingCount.value, 2);
  });

  test('OutboxQueue переживает перезапуск приложения', () async {
    final storage = InMemoryKeyValueStorage();
    final first = OutboxQueue(storage: storage);
    await first.add(op(makeGroup('g1')));

    final second = OutboxQueue(storage: storage);
    await second.load();
    expect(second.ops.map((o) => o.entityId), ['g1']);
  });

  group('LocalRemoteDataSource (демо-«облако»)', () {
    test('applyOps сохраняет сущности, loadAll читает их же', () async {
      final storage = InMemoryKeyValueStorage();
      final remote =
          LocalRemoteDataSource(storage: storage, latency: Duration.zero);

      await remote.applyOps([op(makeGroup('g1', name: 'Квартира'))]);
      final snap = await remote.loadAll();
      expect(snap.groups.single.name, 'Квартира');
    });

    test('LWW: более новая операция побеждает, старая игнорируется', () async {
      final storage = InMemoryKeyValueStorage();
      final remote =
          LocalRemoteDataSource(storage: storage, latency: Duration.zero);

      final newer = makeGroup('g1', name: 'Новая', updatedAt: DateTime(2026, 6, 1));
      await remote.applyOps([op(newer)]);

      // Старая версия не откатывает новую.
      final older = makeGroup('g1', name: 'Старая', updatedAt: DateTime(2026, 5, 1));
      await remote.applyOps([op(older)]);
      expect((await remote.loadAll()).groups.single.name, 'Новая');

      // А более новая — обновляет.
      final newest =
          makeGroup('g1', name: 'Самая новая', updatedAt: DateTime(2026, 7, 1));
      await remote.applyOps([op(newest)]);
      expect((await remote.loadAll()).groups.single.name, 'Самая новая');
    });

    test('удаление с более свежим updatedAt стирает сущность', () async {
      final storage = InMemoryKeyValueStorage();
      final remote =
          LocalRemoteDataSource(storage: storage, latency: Duration.zero);
      await remote.applyOps([op(makeGroup('g1', updatedAt: DateTime(2026, 6, 1)))]);

      await remote.applyOps([
        ChangeOp(
          type: EntityType.group,
          entityId: 'g1',
          deleted: true,
          payload: const {},
          updatedAt: DateTime(2026, 7, 1),
        )
      ]);
      expect((await remote.loadAll()).groups, isEmpty);
    });
  });

  group('SyncService', () {
    test('локальные изменения уходят в «облако» при drain', () async {
      final storage = InMemoryKeyValueStorage();
      final remote = LocalRemoteDataSource(storage: storage, latency: Duration.zero);
      final store = DataStore();
      final outbox = OutboxQueue(storage: storage);
      final sync = SyncService(
          remote: remote, store: store, outbox: outbox, drainDebounce: const Duration(hours: 1));
      addTearDown(sync.dispose);

      final repo = LocalGroupRepository(store: store);
      final g = await repo.createGroup(ownerId: 'u1', name: 'Квартира');
      await Future<void>.delayed(Duration.zero); // очередь успела получить op

      await sync.drain();

      expect(outbox.ops, isEmpty);
      final snap = await remote.loadAll();
      expect(snap.groups.map((e) => e.id), [g.id]);
      expect(sync.currentStatus.isSynced, isTrue);
    });

    test('bootstrap тянет снимок в свежий кэш и сбрасывает накопленную очередь',
        () async {
      final storage = InMemoryKeyValueStorage();
      final remote = LocalRemoteDataSource(storage: storage, latency: Duration.zero);

      // Устройство 1: создало группу офлайн и осинхронизировало.
      final store1 = DataStore();
      final outbox1 = OutboxQueue(storage: storage);
      final sync1 = SyncService(
          remote: remote, store: store1, outbox: outbox1, drainDebounce: const Duration(hours: 1));
      addTearDown(sync1.dispose);
      final g = await LocalGroupRepository(store: store1)
          .createGroup(ownerId: 'u1', name: 'Квартира');
      await Future<void>.delayed(Duration.zero);
      await sync1.drain();

      // Устройство 2: bootstrap получает всё с «облака».
      final store2 = DataStore();
      final outbox2 = OutboxQueue(storage: storage);
      final sync2 = SyncService(
          remote: remote, store: store2, outbox: outbox2, drainDebounce: const Duration(hours: 1));
      addTearDown(sync2.dispose);
      await sync2.bootstrap();

      expect(store2.groupById(g.id)?.name, 'Квартира');
      expect(outbox2.ops, isEmpty);
    });

    test('оффлайн-очередь накапливается и отправляется позже', () async {
      final storage = InMemoryKeyValueStorage();
      final remote = LocalRemoteDataSource(storage: storage, latency: Duration.zero);
      final store = DataStore();
      final outbox = OutboxQueue(storage: storage);
      final sync = SyncService(
          remote: remote, store: store, outbox: outbox, drainDebounce: const Duration(hours: 1));
      addTearDown(sync.dispose);

      final repo = LocalGroupRepository(store: store);
      await repo.createGroup(ownerId: 'u1', name: 'Раз');
      await repo.createGroup(ownerId: 'u1', name: 'Два');
      await Future<void>.delayed(Duration.zero);

      expect(outbox.ops, hasLength(2)); // еще не в облаке
      expect((await remote.loadAll()).groups, isEmpty);

      // «Сеть появилась».
      await sync.drain();
      expect((await remote.loadAll()).groups, hasLength(2));
    });
  });

  group('SyncService: офлайн-старт (реальный бэкенд)', () {
    test('недоступный снимок НЕ затирает локальный кэш', () async {
      final storage = InMemoryKeyValueStorage();
      final store = DataStore();
      final outbox = OutboxQueue(storage: storage);

      // Устройство уже синхронизировалось раньше: в «облаке» есть группа.
      final cloud = LocalRemoteDataSource(storage: storage, latency: Duration.zero);
      final firstSync = SyncService(
          remote: cloud, store: store, outbox: outbox, drainDebounce: const Duration(hours: 1));
      addTearDown(firstSync.dispose);
      await LocalGroupRepository(store: store).createGroup(ownerId: 'u1', name: 'Квартира');
      await Future<void>.delayed(Duration.zero);
      await firstSync.drain();

      // Перезапуск без сети: снимок недоступен.
      final store2 = DataStore();
      final outbox2 = OutboxQueue(storage: storage);
      final sync2 = SyncService(
        remote: const UnreachableRemote(),
        store: store2,
        outbox: outbox2,
        drainDebounce: const Duration(hours: 1),
      );
      addTearDown(sync2.dispose);

      // Оффлайн-правка: группа, не долетевшая до облака.
      final repo2 = LocalGroupRepository(store: store2);
      await repo2.createGroup(ownerId: 'u1', name: 'Дача');
      await Future<void>.delayed(Duration.zero);

      await sync2.bootstrap();

      // Локальные данные живы, офлайн-очередь не потеряна.
      expect(store2.groupsOfUser('u1').map((g) => g.name), contains('Дача'));
      expect(outbox2.ops, isNotEmpty);
    });
  });
}

/// «Облако», которое недоступно: loadAll и applyOps падают
/// (имитация реального бэкенда без сети).
class UnreachableRemote implements RemoteDataSource {
  const UnreachableRemote();

  @override
  Future<void> initialize() async {}

  @override
  Future<Snapshot> loadAll() async => throw Exception('нет сети');

  @override
  Future<void> applyOps(List<ChangeOp> ops) async => throw Exception('нет сети');
}
