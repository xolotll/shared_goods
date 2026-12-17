import '../../core/utils/ids.dart';
import '../../domain/failures.dart';
import '../../domain/models/group.dart';
import '../../domain/repositories/group_repository.dart';
import '../store.dart';

class LocalGroupRepository implements GroupRepository {
  LocalGroupRepository({required this.store, IdGenerator? idGen})
      : _idGen = idGen ?? const IdGenerator();

  final DataStore store;
  final IdGenerator _idGen;

  @override
  Stream<List<Group>> watchUserGroups(String userId) =>
      store.watchGroupsOfUser(userId);

  @override
  Stream<Group?> watchGroup(String groupId) => store.watchGroup(groupId);

  @override
  Group? groupById(String groupId) => store.groupById(groupId);

  @override
  Future<Group> createGroup({
    required String ownerId,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Введите название группы');
    }
    final now = DateTime.now();
    final group = Group(
      id: _idGen.newId(),
      name: trimmed,
      ownerId: ownerId,
      memberIds: [ownerId],
      inviteCode: _idGen.newInviteCode(),
      settings: const GroupSettings(),
      createdAt: now,
      updatedAt: now,
    );
    store.putGroup(group);
    return group;
  }

  @override
  Future<JoinGroupResult> joinByCode({
    required String userId,
    required String code,
  }) async {
    final normalized = code.trim().toUpperCase();
    final target = store.groups
        .where((g) => g.inviteCode.toUpperCase() == normalized)
        .firstOrNull;
    if (target == null) {
      throw const AppFailure('Группа с таким кодом не найдена');
    }
    if (target.memberIds.contains(userId)) {
      // Повторный вход по «своей» ссылке — не ошибка: откроем группу.
      return JoinGroupResult(target, alreadyMember: true);
    }
    final updated = target.copyWith(
      memberIds: [...target.memberIds, userId],
      updatedAt: DateTime.now(),
    );
    store.putGroup(updated);
    return JoinGroupResult(updated);
  }

  void _checkOwner(Group group, String actorId, [String? message]) {
    if (!group.isOwner(actorId)) {
      throw AccessDeniedFailure(
          message ?? 'Изменять настройки группы может только владелец');
    }
  }

  Group _groupOrThrow(String groupId) {
    final group = store.groupById(groupId);
    if (group == null) throw const NotFoundFailure('Группа не найдена');
    return group;
  }

  @override
  Future<void> renameGroup({
    required String groupId,
    required String actorId,
    required String name,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('Название не может быть пустым');
    }
    final group = _groupOrThrow(groupId);
    _checkOwner(group, actorId);
    store.putGroup(group.copyWith(name: trimmed, updatedAt: DateTime.now()));
  }

  @override
  Future<void> updateSettings({
    required String groupId,
    required String actorId,
    required GroupSettings settings,
  }) async {
    final group = _groupOrThrow(groupId);
    _checkOwner(group, actorId);
    store.putGroup(
        group.copyWith(settings: settings, updatedAt: DateTime.now()));
  }

  @override
  Future<void> regenerateInviteCode({
    required String groupId,
    required String actorId,
  }) async {
    final group = _groupOrThrow(groupId);
    _checkOwner(group, actorId);
    store.putGroup(group.copyWith(
      inviteCode: _idGen.newInviteCode(),
      updatedAt: DateTime.now(),
    ));
  }

  @override
  Future<void> leaveGroup({
    required String groupId,
    required String userId,
  }) async {
    final group = _groupOrThrow(groupId);
    if (group.isOwner(userId)) {
      throw const AppFailure(
          'Владелец не может покинуть группу — удалите её или передайте права');
    }
    store.putGroup(group.copyWith(
      memberIds: group.memberIds.where((m) => m != userId).toList(),
      updatedAt: DateTime.now(),
    ));
  }

  @override
  Future<void> deleteGroup({
    required String groupId,
    required String actorId,
  }) async {
    final group = _groupOrThrow(groupId);
    _checkOwner(group, actorId, 'Удалить группу может только владелец');

    // Удаляем все данные группы: товары, оценки, комментарии, характеристики, категории.
    store.batch(() {
      for (final product in store.productsOf(groupId)) {
        for (final rating in store.ratingsOfProduct(product.id)) {
          store.removeRating(rating.id);
        }
        for (final comment in store.commentsOfProduct(product.id)) {
          store.removeComment(comment.id);
        }
        store.removeProduct(product.id);
      }
      for (final category in store.categoriesOf(groupId)) {
        store.removeCategory(category.id);
      }
      for (final characteristic in store.characteristicsOf(groupId)) {
        store.removeCharacteristic(characteristic.id);
      }
      store.removeGroup(groupId);
    });
  }
}
