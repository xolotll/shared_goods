import '../failures.dart';
import '../models/user_profile.dart';

/// Соцсети для опционального входа (Google / Apple).
enum SocialProvider { google, apple }

/// Абстракция поверх бэкенда аутентификации.
///
/// Локальная реализация хранит учетные записи в самом приложении
/// (демо-режим). Продакшен-реализация — Firebase Auth или Supabase Auth —
/// подключается одной заменой провайдера, UI не меняется.
abstract class AuthRepository {
  /// Настроен ли соцвход (кнопки показываются всегда, но без
  /// настроенного бэкенда объясняют, что делать).
  bool get supportsSocialSignIn;

  /// Текущий пользователь (или null, если не вошли).
  UserProfile? get currentUser;

  /// Сессия + профиль пользователя, реактивно.
  Stream<UserProfile?> watchSession();

  /// Восстановить сохраненную сессию при старте приложения.
  Future<void> restoreSession();

  /// Регистрация по email/паролю.
  Future<UserProfile> signUp({
    required String name,
    required String email,
    required String password,
  });

  /// Вход по email/паролю.
  Future<UserProfile> signIn({
    required String email,
    required String password,
  });

  /// Вход через Google/Apple. Требует настроенного провайдера
  /// (Firebase / Sign in with Apple), иначе [AppFailure].
  Future<UserProfile> signInWithSocial(SocialProvider provider);

  /// Запрос на восстановление пароля.
  Future<void> resetPassword(String email);

  Future<void> signOut();

  /// Обновление своего профиля (имя, аватар).
  Future<void> updateProfile({
    String? name,
    String? photoUrl,
    bool removePhoto = false,
  });
}
