import '../../domain/failures.dart';
import '../../domain/models/group.dart';
import '../../domain/repositories/group_repository.dart';
import '../api/api_client.dart';
import 'local_group_repository.dart';

/// Группы поверх Go-бэкенда.
///
/// Всё, кроме входа по коду приглашения, работает как в демо-режиме:
/// операции идут через локальный кэш и оффлайн-очередь, сервер проверяет
/// права. Вход по коду — единственная операция, требующая RPC: группа,
/// в которой пользователь еще не состоит, недоступна его локальному кэшу.
class RemoteGroupRepository extends LocalGroupRepository {
  RemoteGroupRepository({
    required super.store,
    required this.client,
    this.onJoined,
  });

  final ApiClient client;

  /// Полный re-pull данных после успешного входа в группу
  /// (категории/товары/оценки новой группы должны появиться сразу).
  final Future<void> Function()? onJoined;

  @override
  Future<JoinGroupResult> joinByCode({
    required String userId,
    required String code,
  }) async {
    final normalized = code.trim().toUpperCase();
    if (normalized.isEmpty) {
      throw const ValidationFailure('Введите код приглашения');
    }
    Map<String, dynamic> data;
    try {
      data = await client.post('/v1/groups/join', body: {'code': normalized});
    } on ApiException catch (e) {
      switch (e.code) {
        case 'not_found':
          throw const AppFailure('Группа с таким кодом не найдена');
        case 'rate_limited':
          throw const AppFailure(
              'Слишком много попыток — подождите минуту и попробуйте снова');
        default:
          throw const AppFailure('Сервер недоступен, попробуйте позже');
      }
    } on ApiNetworkException {
      throw const AppFailure('Нет соединения с сервером — проверьте сеть');
    }

    final rawGroup = data['group'];
    if (rawGroup is! Map) {
      throw const AppFailure('Неожиданный ответ сервера');
    }
    final group = Group.fromJson(rawGroup.cast<String, dynamic>());

    // Группа уже на сервере — в локальный кэш без постановки в очередь.
    store.putGroup(group, local: false);

    if (data['alreadyMember'] == true) {
      // Повторный вход по «своей» ссылке — не ошибка: откроем группу.
      return JoinGroupResult(group, alreadyMember: true);
    }

    // Подтянуть данные новой группы (категории, товары, оценки).
    try {
      await onJoined?.call();
    } on Exception catch (_) {
      // Данные группы приедут на следующей синхронизации — не блокируем вход.
    }
    return JoinGroupResult(group);
  }
}
