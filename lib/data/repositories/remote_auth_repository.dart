import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/storage/key_value_storage.dart';
import '../../core/utils/ids.dart';
import '../../domain/failures.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/auth_repository.dart';
import '../store.dart';
import '../api/api_client.dart';

/// Аутентификация на Go-бэкенде (backend/).
///
/// * Регистрация/вход — HTTP, токен сессии хранится в [storage];
/// * профиль пользователя публикуется в общий [DataStore] БЕЗ постановки
///   в оффлайн-очередь (local: false) — профиль и так уже на сервере;
/// * правки профиля идут обычной операцией синхронизации (как в демо-режиме),
///   сервер применяет их к своей копии;
/// * при старте без сети сессия восстанавливается из кэшированного профиля
///   (offline-first: приложение работает, синхронизация догонит позже);
/// * после входа дергается [onSessionStarted] (полный re-pull данных нового
///   аккаунта) — иначе кэш продолжал бы показывать данные предыдущего;
/// * при входе ДРУГОГО пользователя на устройстве сначала дергается
///   [onAccountSwitch] (офлайн-очередь прежнего аккаунта выбрасывается:
///   сервер все равно отклонил бы ее операции от чужого имени).
class RemoteAuthRepository implements AuthRepository {
  RemoteAuthRepository({
    required this.client,
    required this.storage,
    required this.store,
    this.onAccountSwitch,
    this.onSessionStarted,
  });

  final ApiClient client;
  final KeyValueStorage storage;
  final DataStore store;

  /// Вход другого пользователя на этом устройстве (очистить его следы).
  final Future<void> Function()? onAccountSwitch;

  /// Успешный signIn/signUp: вытолкнуть очередь и тянуть свежий снимок.
  final Future<void> Function()? onSessionStarted;

  static const _sessionKey = 'api_session_user_v1';
  static const _profileKey = 'api_session_profile_v1';

  @override
  final bool supportsSocialSignIn = false;

  final ValueNotifier<String?> _sessionUserId = ValueNotifier(null);

  @override
  UserProfile? get currentUser => store.userById(_sessionUserId.value);

  // ---------------------------------------------------------------------
  // Сессия
  // ---------------------------------------------------------------------

  @override
  Future<void> restoreSession() async {
    final token = client.token;
    if (token == null || token.isEmpty) return;
    try {
      final data = await client.get('/v1/auth/me');
      final user = _userFromResponse(data);
      await _activateSession(user);
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        await _clearSession(); // токен истек/отозван
      } else {
        await _restoreFromCache(); // сервер жив, но ответил ошибкой
      }
    } on ApiNetworkException {
      await _restoreFromCache(); // офлайн-старт
    }
  }

  /// Офлайн-восстановление: последний известный профиль из кэша.
  Future<void> _restoreFromCache() async {
    final userId = storage.read(_sessionKey);
    final cached = readJsonMap(storage, _profileKey);
    if (userId == null || userId.isEmpty || cached == null) return;
    try {
      final user = UserProfile.fromJson(cached);
      _sessionUserId.value = user.id;
      store.putUser(user, local: false);
    } catch (e) {
      debugPrint('RemoteAuthRepository: битый кэш профиля: $e');
      await _clearSession();
    }
  }

  Future<void> _activateSession(UserProfile user) async {
    await storage.write(_sessionKey, user.id);
    await writeJsonMap(storage, _profileKey, user.toJson());
    store.putUser(user, local: false);
    _sessionUserId.value = user.id;
  }

  Future<void> _clearSession() async {
    await client.setToken(null);
    await storage.remove(_sessionKey);
    await storage.remove(_profileKey);
    _sessionUserId.value = null;
  }

  /// Реакция на 401 от любого вызова API (подключается в провайдере).
  Future<void> handleUnauthorized() async {
    await storage.remove(_sessionKey);
    await storage.remove(_profileKey);
    _sessionUserId.value = null;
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
        // Текущее значение — микротаской ПОСЛЕ onListen (см. LocalAuthRepository).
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

  // ---------------------------------------------------------------------
  // Вход / регистрация
  // ---------------------------------------------------------------------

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
    final data = await _authCall('register', {
      'name': trimmedName,
      'email': trimmedEmail,
      'password': password,
    });
    return _sessionFromAuth(data);
  }

  @override
  Future<UserProfile> signIn({
    required String email,
    required String password,
  }) async {
    final trimmedEmail = email.trim().toLowerCase();
    final data = await _authCall('login', {
      'email': trimmedEmail,
      'password': password,
    });
    return _sessionFromAuth(data);
  }

  /// Общий вызов с переводом ошибок сервера в сообщения для UI.
  Future<dynamic> _authCall(String action, Map<String, dynamic> body) async {
    try {
      return await client.request(
        'POST',
        '/v1/auth/$action',
        auth: false,
        body: body,
      );
    } on ApiException catch (e) {
      switch (e.code) {
        case 'email_taken':
          throw const AppFailure(
              'Пользователь с таким email уже зарегистрирован');
        case 'invalid_credentials':
          throw const AppFailure('Неверный email или пароль');
        case 'validation':
          throw const AppFailure('Проверьте имя, email и пароль (от 6 символов)');
        case 'rate_limited':
          throw const AppFailure(
              'Слишком много попыток — подождите минуту и попробуйте снова');
        default:
          throw AppFailure('Сервер недоступен, попробуйте позже');
      }
    } on ApiNetworkException {
      throw const AppFailure('Нет соединения с сервером — проверьте сеть');
    }
  }

  UserProfile _userFromResponse(dynamic data) {
    final raw = (data is Map ? data['user'] : null);
    if (raw is! Map) {
      throw const AppFailure('Неожиданный ответ сервера');
    }
    return UserProfile.fromJson(raw.cast<String, dynamic>());
  }

  Future<UserProfile> _sessionFromAuth(dynamic data) async {
    final user = _userFromResponse(data);
    final token = (data is Map ? data['token'] : null) as String?;
    if (token == null || token.isEmpty) {
      throw const AppFailure('Сервер не вернул токен сессии');
    }
    // Другой пользователь на этом устройстве? Следы прежнего выбрасываем.
    final prevUserId = storage.read(_sessionKey);
    if (prevUserId != null &&
        prevUserId.isNotEmpty &&
        prevUserId != user.id) {
      await onAccountSwitch?.call();
    }
    await client.setToken(token);
    await _activateSession(user);
    // Данные нового аккаунта: очередь + свежий снимок (кэш еще держит
    // данные прежнего аккаунта до этого момента).
    try {
      await onSessionStarted?.call();
    } on Exception catch (e) {
      debugPrint('RemoteAuthRepository: стартовая синхронизация отложена: $e');
    }
    return user;
  }

  @override
  Future<UserProfile> signInWithSocial(SocialProvider provider) {
    throw AppFailure(
      'Вход через ${provider == SocialProvider.google ? 'Google' : 'Apple'} '
      'появится после подключения Firebase/Supabase — см. README',
    );
  }

  // ---------------------------------------------------------------------
  // Пароль
  // ---------------------------------------------------------------------

  @override
  Future<void> resetPassword(String email) async {
    final trimmedEmail = email.trim().toLowerCase();
    if (!isValidEmail(trimmedEmail)) {
      throw const ValidationFailure('Введите корректный email');
    }
    try {
      await client.request(
        'POST',
        '/v1/auth/reset-password',
        auth: false,
        body: {'email': trimmedEmail},
      );
    } on ApiNetworkException {
      throw const AppFailure('Нет соединения с сервером — проверьте сеть');
    } on ApiException {
      // Сервер всегда отвечает 202; любые другие исходы молча съедаем:
      // экран восстановления не должен раскрывать деталей.
    }
  }

  // ---------------------------------------------------------------------
  // Профиль
  // ---------------------------------------------------------------------

  @override
  Future<void> signOut() async {
    try {
      await client.post('/v1/auth/logout'); // отзываем сессию на сервере
    } on Exception {
      // нет сети — токен все равно выбрасываем локально
    }
    await _clearSession();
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
    // Правки профиля идут операцией синхронизации (как в демо-режиме):
    // сервер применит их к своей копии пользователя.
    store.putUser(current.copyWith(
      name: name?.trim(),
      photoUrl: removePhoto ? null : photoUrl,
      updatedAt: DateTime.now(),
    ));
  }
}
