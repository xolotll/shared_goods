import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/sync/remote_data_source.dart';
import '../../domain/sync/sync_models.dart';
import 'api_client.dart';

/// «Облако» поверх Go-бэкенда: снимок + пакет операций.
///
/// Контракт (см. [RemoteDataSource]):
/// * [loadAll] бросает исключение на временном сбое (сеть, 5xx, 401) —
///   вызывающий решает, работать ли на локальном кэше (offline-first:
///   НЕ затирает кэш пустым снимком);
/// * [applyOps] бросает исключение на временном сбое — оффлайн-очередь
///   сохранится и повторит попытку. Постоянно отклоненные сервером
/// *операции* (rejected в results) логируются и покидают очередь:
///   одна «отравленная» операция не должна блокировать синхронизацию.
///   401 (истекшая сессия) тоже «временный»: очередь дождется
///   повторного входа пользователя.
class ApiRemoteDataSource implements RemoteDataSource {
  ApiRemoteDataSource({required this.client});

  final ApiClient client;

  @override
  Future<void> initialize() async {
    // Мягкая проверка доступности бэкенда: результат не влияет на старт.
    try {
      await client.request('GET', '/v1/health', auth: false);
    } on Exception catch (e) {
      debugPrint('ApiRemoteDataSource: бэкенд недоступен при старте: $e');
    }
  }

  @override
  Future<Snapshot> loadAll() async {
    final data = await client.request('GET', '/v1/sync');
    if (data is! Map) {
      throw ApiException(500, 'internal', 'неожиданный формат снимка');
    }
    return Snapshot.fromJson(data.cast<String, dynamic>());
  }

  @override
  Future<void> applyOps(List<ChangeOp> ops) async {
    if (ops.isEmpty) return;
    final body = {
      'ops': ops.map((op) => op.toJson()).toList(),
    };
    Map<String, dynamic>? results;
    try {
      final data = await client.request('POST', '/v1/sync/ops', body: body);
      if (data is Map) {
        final raw = data['results'];
        if (raw is List) results = _indexResults(raw);
      }
    } on ApiException catch (e) {
      // 401 — сессия истекла: очередь остается, дождется повторного входа.
      // 4xx на весь запрос (битый JSON и т.п.) — постоянный отказ, не ретраим.
      // 5xx — временный сбой: повторим позже.
      if (e.statusCode == 401 || e.statusCode >= 500) {
        rethrow;
      }
      debugPrint('ApiRemoteDataSource: пакет отклонен целиком: $e');
      return;
    }
    // Построчно: отклоненные сервером операции выбрасываем из очереди
    // (клиентская бизнес-логика должна была не допустить их; остаток —
    // неточные часы или устаревшая версия данных).
    for (var i = 0; i < ops.length; i++) {
      final status = results?['$i'];
      if (status != null && status != 'applied') {
        debugPrint('ApiRemoteDataSource: операция ${ops[i].type} '
            '${ops[i].entityId} отклонена сервером ($status) — удалена из очереди');
      }
    }
  }

  /// results: [{index, status}] -> {index: status}.
  Map<String, dynamic> _indexResults(List raw) {
    final out = <String, dynamic>{};
    for (final e in raw) {
      if (e is Map) {
        final index = e['index'];
        final status = e['status'];
        if (index is int && status is String) {
          out['$index'] = status;
        }
      }
    }
    return out;
  }
}
