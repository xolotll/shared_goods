import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/storage/key_value_storage.dart';
import '../../domain/sync/sync_models.dart';

/// Оффлайн-очередь изменений: всё, что еще не долетело до «облака».
///
/// Переживает перезапуск приложения (лежит в хранилище), поэтому
/// изменения, сделанные без сети, будут отправлены при следующем запуске.
class OutboxQueue {
  OutboxQueue({required this.storage});

  final KeyValueStorage storage;
  static const _key = 'shared_goods_outbox_v1';

  final ValueNotifier<int> pendingCount = ValueNotifier(0);
  List<ChangeOp> _ops = [];
  bool _loaded = false;

  List<ChangeOp> get ops => List.unmodifiable(_ops);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    _ops = readJsonList(storage, _key)
        .map((e) => ChangeOp.fromJson(e))
        .toList();
    _notify();
  }

  /// Добавляет операцию. Если по той же сущности уже есть операции —
  /// они сворачиваются в последнюю (поверх того же базового состояния).
  Future<void> add(ChangeOp op) async {
    await load();
    _ops
      ..removeWhere((o) =>
          o.type == op.type && o.entityId == op.entityId)
      ..add(op);
    await _persist();
  }

  Future<void> removeAll(Iterable<ChangeOp> ops) async {
    await load();
    final remove = ops.toSet();
    _ops.removeWhere((o) => remove.contains(o));
    await _persist();
  }

  Future<void> clear() async {
    _ops = [];
    await _persist();
  }

  Future<void> _persist() async {
    await writeJsonList(storage, _key,
        _ops.map((e) => e.toJson()).toList());
    _notify();
  }

  void _notify() => pendingCount.value = _ops.length;
}
