import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../domain/models/group.dart';
import '../../../domain/models/rating.dart';
import '../../../domain/models/user_profile.dart';

/// Группы текущего пользователя.
final userGroupsProvider =
    StreamProvider.autoDispose.family<List<Group>, String>(
        (ref, userId) => ref.watch(groupRepositoryProvider).watchUserGroups(userId));

/// Одна группа по id.
final groupProvider = StreamProvider.autoDispose.family<Group?, String>(
    (ref, groupId) => ref.watch(groupRepositoryProvider).watchGroup(groupId));

/// Профили участников группы.
final membersProvider =
    StreamProvider.autoDispose.family<List<UserProfile>, String>(
        (ref, groupId) => ref.watch(storeProvider).watchGroupMembers(groupId));

/// Все оценки по товарам группы.
final groupRatingsProvider =
    StreamProvider.autoDispose.family<List<Rating>, String>(
        (ref, groupId) => ref.watch(storeProvider).watchRatingsOfGroup(groupId));
