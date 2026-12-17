import 'dart:async';

// Скрываем аннотацию Category из Flutter, чтобы не конфликтовала
// с доменной моделью Category (как в store.dart).
import 'package:flutter/foundation.dart' hide Category;

import '../../domain/models/category.dart';
import '../../domain/models/characteristic.dart';
import '../../domain/models/group.dart';
import '../../domain/models/product.dart';
import '../../domain/models/product_comment.dart';
import '../../domain/models/rating.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/sync/remote_data_source.dart';
import '../../domain/sync/sync_models.dart';
import '../store.dart';
import 'outbox_queue.dart';

/// Статус синхронизации (для индикатора в UI).
@immutable
class SyncStatus {
  const SyncStatus({
    this.pendingCount = 0,
    this.syncing = false,
    this.lastSyncedAt,
  });

  final int pendingCount;
  final bool syncing;
  final DateTime? lastSyncedAt;

  bool get isSynced => !syncing && pendingCount == 0;

  SyncStatus copyWith({
    int? pendingCount,
    bool? syncing,
    DateTime? lastSyncedAt,
  }) =>
      SyncStatus(
        pendingCount: pendingCount ?? this.pendingCount,
        syncing: syncing ?? this.syncing,
        lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      );

  @override
  bool operator ==(Object other) =>
      other is SyncStatus &&
      other.pendingCount == pendingCount &&
      other.syncing == syncing &&
      other.lastSyncedAt == lastSyncedAt;

  @override
  int get hashCode => Object.hash(pendingCount, syncing, lastSyncedAt);
}

/// Сервис синхронизации:
/// 1. при старте тянет полный снимок с бэкенда в кэш ([DataStore]);
/// 2. все локальные мутации ставятся в оффлайн-очередь ([OutboxQueue]);
/// 3. очередь дренится в бэкенд с дебаунсом (и после перезапуска).
///
/// Если бэкенд недоступен — операции остаются в очереди и повторятся
/// при следующем запуске. UI при этом продолжает работать офлайн.
class SyncService {
  SyncService({
    required this.remote,
    required this.store,
    required this.outbox,
    this.drainDebounce = const Duration(milliseconds: 700),
  }) {
    store.onLocalChange = _onLocalChange;
  }

  final RemoteDataSource remote;
  final DataStore store;
  final OutboxQueue outbox;
  final Duration drainDebounce;

  final _statusCtrl = StreamController<SyncStatus>.broadcast();
  SyncStatus _status = const SyncStatus();

  Stream<SyncStatus> get status => _statusCtrl.stream;
  SyncStatus get currentStatus => _status;

  Timer? _drainTimer;
  bool _draining = false;

  /// Начальная загрузка: pull + сброс накопленной очереди.
  ///
  /// Офлайн-старт: если снимок недоступен (сеть/сервер), приложение
  /// продолжает работу на локальном кэше — данные не затираются пустым
  /// снимком (offline-first), очередь доработает при появлении сети.
  Future<void> bootstrap() async {
    await remote.initialize();
    await outbox.load();
    _pushStatus(syncing: true);
    try {
      try {
        final snapshot = await remote.loadAll();
        store.applyRemoteSnapshot(snapshot);
      } catch (e) {
        debugPrint('SyncService: снимок не получен, работаем на кэше: $e');
      }
      _replayOutboxIntoCache();
      await drain();
    } finally {
      _pushStatus(syncing: false, lastSyncedAt: DateTime.now());
    }
  }

  /// Полное обновление: сначала вытолкнуть накопленную очередь,
  /// затем тянуть свежий снимок. Используется после RPC-операций
  /// (вход в группу по коду приглашения).
  Future<void> refresh() async {
    _pushStatus(syncing: true);
    try {
      await drain();
      try {
        final snapshot = await remote.loadAll();
        store.applyRemoteSnapshot(snapshot);
      } catch (e) {
        debugPrint('SyncService: refresh без снимка, работаем на кэше: $e');
      }
      _replayOutboxIntoCache();
    } finally {
      _pushStatus(syncing: false, lastSyncedAt: DateTime.now());
    }
  }

  /// Возвращает несинхронизированные операции очереди в локальный кэш:
  /// после перезаписи кэша снимком с бэкенда офлайн-правки пользователя
  /// не должны «пропадать» из UI до успешного drain.
  void _replayOutboxIntoCache() {
    for (final op in outbox.ops) {
      try {
        if (op.deleted) {
          switch (op.type) {
            case EntityType.user:
              store.removeUser(op.entityId, local: false);
            case EntityType.group:
              store.removeGroup(op.entityId, local: false);
            case EntityType.category:
              store.removeCategory(op.entityId, local: false);
            case EntityType.characteristic:
              store.removeCharacteristic(op.entityId, local: false);
            case EntityType.product:
              store.removeProduct(op.entityId, local: false);
            case EntityType.rating:
              store.removeRating(op.entityId, local: false);
            case EntityType.comment:
              store.removeComment(op.entityId, local: false);
          }
          continue;
        }
        switch (op.type) {
          case EntityType.user:
            store.putUser(UserProfile.fromJson(op.payload), local: false);
          case EntityType.group:
            store.putGroup(Group.fromJson(op.payload), local: false);
          case EntityType.category:
            store.putCategory(Category.fromJson(op.payload), local: false);
          case EntityType.characteristic:
            store.putCharacteristic(
                Characteristic.fromJson(op.payload), local: false);
          case EntityType.product:
            store.putProduct(Product.fromJson(op.payload), local: false);
          case EntityType.rating:
            store.putRating(Rating.fromJson(op.payload), local: false);
          case EntityType.comment:
            store.putComment(ProductComment.fromJson(op.payload), local: false);
        }
      } catch (e) {
        debugPrint('SyncService: не удалось отыграть операцию очереди: $e');
      }
    }
  }

  void _onLocalChange(ChangeOp op) {
    outbox.add(op).then((_) {
      _pushStatus(pendingCount: outbox.ops.length);
      _scheduleDrain();
    });
  }

  void _scheduleDrain() {
    _drainTimer?.cancel();
    _drainTimer = Timer(drainDebounce, () => drain());
  }

  /// Отправляет всю накопленную очередь в бэкенд.
  Future<void> drain() async {
    if (_draining) return;
    _draining = true;
    try {
      while (outbox.ops.isNotEmpty) {
        _pushStatus(syncing: true, pendingCount: outbox.ops.length);
        final batch = outbox.ops.toList();
        try {
          await remote.applyOps(batch);
          await outbox.removeAll(batch);
        } catch (e) {
          debugPrint('SyncService: не удалось отправить очередь: $e');
          break; // останемся «в оффлайне», повторим позже
        }
      }
    } finally {
      _draining = false;
      _pushStatus(
        syncing: false,
        pendingCount: outbox.ops.length,
        lastSyncedAt: outbox.ops.isEmpty ? DateTime.now() : null,
      );
    }
  }

  void _pushStatus({
    int? pendingCount,
    bool? syncing,
    DateTime? lastSyncedAt,
  }) {
    if (lastSyncedAt != null && outbox.ops.isNotEmpty) lastSyncedAt = null;
    _status = _status.copyWith(
      pendingCount: pendingCount,
      syncing: syncing,
      lastSyncedAt: lastSyncedAt,
    );
    if (!_statusCtrl.isClosed) _statusCtrl.add(_status);
  }

  void dispose() {
    _drainTimer?.cancel();
    _statusCtrl.close();
  }
}
