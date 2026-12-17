import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../../core/storage/key_value_storage.dart';
import '../../core/utils/ids.dart';
import '../../domain/failures.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/auth_repository.dart';
import '../store.dart';

/// Запись «учетных данных» в локальном бэкенде.
@immutable
class _Credential {
  const _Credential({
    required this.userId,
    required this.email,
    required this.passwordHash,
  });

  final String userId;
  final String email;
  final String passwordHash;

  Map<String, dynamic> toJson() =>
      {'userId': userId, 'email': email, 'passwordHash': passwordHash};

  factory _Credential.fromJson(Map<String, dynamic> json) => _Credential(
        userId: json['userId'] as String,
        email: json['email'] as String,
        passwordHash: json['passwordHash'] as String,
      );
}

/// Локальный «бэкенд» аутентификации (демо-режим).
///
/// Учетные записи хранятся в KeyValueStorage; профиль пользователя
/// публикуется в общий [DataStore] и синхронизируется как обычная сущность —
/// так же, как это было бы с Firebase Auth + Firestore.
class LocalAuthRepository implements AuthRepository {
  LocalAuthRepository({
    required this.storage,
    required this.store,
    this.supportsSocialSignIn = false,
  });

  final KeyValueStorage storage;
  final DataStore store;

  @override
  final bool supportsSocialSignIn;

  static const _usersKey = 'auth_users_v1';
  static const _sessionKey = 'auth_session_v1';

  final ValueNotifier<String?> _sessionUserId = ValueNotifier(null);

  @override
  UserProfile? get currentUser => store.userById(_sessionUserId.value);

  Map<String, _Credential> _readUsers() {
    final raw = storage.read(_usersKey);
    if (raw == null || raw.isEmpty) return {};
    return (jsonDecode(raw) as Map).map((k, v) => MapEntry(
        k as String, _Credential.fromJson((v as Map).cast<String, dynamic>())));
  }

  Future<void> _writeUsers(Map<String, _Credential> users) =>
      storage.write(_usersKey,
          jsonEncode(users.map((k, v) => MapEntry(k, v.toJson()))));

  /// Вызывается при старте приложения.
  @override
  Future<void> restoreSession() async {
    final userId = storage.read(_sessionKey);
    if (userId == null || userId.isEmpty) return;
    final cred = _readUsers().values.where((c) => c.userId == userId).firstOrNull;
    if (cred == null) {
      await storage.remove(_sessionKey);
      return;
    }
    _sessionUserId.value = userId;
    // Профиль мог еще не догрузиться в кэш (перезапуск до первой
    // синхронизации) — восстановим из данных аккаунта, как при signIn.
    if (store.userById(userId) == null) {
      final now = DateTime.now();
      store.putUser(UserProfile(
        id: cred.userId,
        email: cred.email,
        name: cred.email.split('@').first,
        createdAt: now,
        updatedAt: now,
      ));
    }
  }

  @override
  Stream<UserProfile?> watchSession() {
    late final StreamController<UserProfile?> controller;
    StreamSubscription<void>? storeSub;
    int listeners = 0;

    void push() {
      if (!controller.isClosed) {
        controller.add(store.userById(_sessionUserId.value));
      }
    }

    controller = StreamController<UserProfile?>.broadcast(
      onListen: () {
        if (listeners++ == 0) {
          _sessionUserId.addListener(push);
          storeSub = store.changes.listen((_) => push());
        }
        // Текущее значение — микротаской ПОСЛЕ onListen: если отдать его
        // прямо здесь, событие получат только уже подписанные. Riverpod
        // же подписывается дважды (future + состояние), и основной подписчик
        // терял бы первое событие — сессия навсегда оставалась «loading».
        scheduleMicrotask(push);
      },
      onCancel: () {
        if (--listeners == 0) {
          _sessionUserId.removeListener(push);
          storeSub?.cancel();
          storeSub = null;
        }
      },
    );
    return controller.stream;
  }

  @override
  Future<UserProfile> signUp({
    required String name,
    required String email,
    required String password,
  }) async {
    final trimmedName = name.trim();
    final trimmedEmail = email.trim().toLowerCase();
    if (trimmedName.isEmpty) {
      throw const ValidationFailure('Введите имя');
    }
    if (!isValidEmail(trimmedEmail)) {
      throw const ValidationFailure('Похоже, в email опечатка');
    }
    if (password.length < 6) {
      throw const ValidationFailure('Пароль должен быть не короче 6 символов');
    }

    final users = _readUsers();
    final exists = users.values.any((c) => c.email == trimmedEmail);
    if (exists) {
      throw const AppFailure('Пользователь с таким email уже зарегистрирован');
    }

    final now = DateTime.now();
    final user = UserProfile(
      id: const IdGenerator().newId(),
      email: trimmedEmail,
      name: trimmedName,
      createdAt: now,
      updatedAt: now,
    );
    users[user.email] = _Credential(
      userId: user.id,
      email: user.email,
      passwordHash: hashPassword(password),
    );
    await _writeUsers(users);
    store.putUser(user);
    await storage.write(_sessionKey, user.id);
    _sessionUserId.value = user.id;
    return user;
  }

  @override
  Future<UserProfile> signIn({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim().toLowerCase();
    final users = _readUsers();
    final cred = users.values
        .where((c) => c.email == trimmedEmail)
        .firstOrNull;
    if (cred == null || cred.passwordHash != hashPassword(password)) {
      throw const AppFailure('Неверный email или пароль');
    }
    await storage.write(_sessionKey, cred.userId);
    _sessionUserId.value = cred.userId;

    // Профиль мог еще не прийти в кэш (первый вход) — восстановим из данных аккаунта.
    var profile = store.userById(cred.userId);
    if (profile == null) {
      profile = UserProfile(
        id: cred.userId,
        email: cred.email,
        name: cred.email.split('@').first,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      store.putUser(profile);
    }
    return profile;
  }

  @override
  Future<UserProfile> signInWithSocial(SocialProvider provider) {
    // Подключается Firebase Auth / Sign in with Apple при настройке прод-бэкенда.
    throw AppFailure(
      'Вход через ${provider == SocialProvider.google ? 'Google' : 'Apple'} '
      'появится после подключения Firebase/Supabase — см. README',
    );
  }

  @override
  Future<void> resetPassword(String email) async {
    final trimmedEmail = email.trim().toLowerCase();
    if (!isValidEmail(trimmedEmail)) {
      throw const ValidationFailure('Введите корректный email');
    }
    // Не раскрываем, есть ли аккаунт с таким email.
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }

  @override
  Future<void> signOut() async {
    await storage.remove(_sessionKey);
    _sessionUserId.value = null;
  }

  @override
  Future<void> updateProfile({
    String? name,
    String? photoUrl,
    bool removePhoto = false,
  }) async {
    final current = currentUser;
    if (current == null) throw const AccessDeniedFailure('Сначала войдите');
    if (name != null && name.trim().isEmpty) {
      throw const ValidationFailure('Имя не может быть пустым');
    }
    store.putUser(current.copyWith(
      name: name?.trim(),
      photoUrl: removePhoto ? null : photoUrl,
      updatedAt: DateTime.now(),
    ));
  }
}
