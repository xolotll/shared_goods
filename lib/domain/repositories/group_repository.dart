import '../models/group.dart';

/// Результат входа в группу по коду приглашения.
class JoinGroupResult {
  const JoinGroupResult(this.group, {this.alreadyMember = false});

  /// Группа, в которую вошли (или в которой уже состояли).
  final Group group;

  /// Пользователь уже был участником (вошел по «своей» ссылке).
  final bool alreadyMember;
}

/// Абстракция над бэкендом групп.
abstract class GroupRepository {
  Stream<List<Group>> watchUserGroups(String userId);

  Stream<Group?> watchGroup(String groupId);

  Group? groupById(String groupId);

  /// Создание группы: участник сразу владелец, генерируется код приглашения.
  Future<Group> createGroup({
    required String ownerId,
    required String name,
  });

  /// Вход по коду приглашения. Уже состоящим в группе не ошибка:
  /// возвращается [JoinGroupResult.alreadyMember] — по своей же ссылке
  /// должно открываться приглашение, а не отказ.
  Future<JoinGroupResult> joinByCode({
    required String userId,
    required String code,
  });

  /// Переименование (только владелец).
  Future<void> renameGroup({
    required String groupId,
    required String actorId,
    required String name,
  });

  /// Настройки группы (только владелец).
  Future<void> updateSettings({
    required String groupId,
    required String actorId,
    required GroupSettings settings,
  });

  /// Перегенерировать код приглашения (только владелец).
  Future<void> regenerateInviteCode({
    required String groupId,
    required String actorId,
  });

  /// Выйти из группы (не может владелец).
  Future<void> leaveGroup({
    required String groupId,
    required String userId,
  });

  /// Удалить группу со всеми данными (только владелец).
  Future<void> deleteGroup({
    required String groupId,
    required String actorId,
  });
}
