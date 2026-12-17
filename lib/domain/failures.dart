/// Общая ошибка домена с человекочитаемым сообщением (для UI).
class AppFailure implements Exception {
  const AppFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Ошибка доступа: действие разрешено только самому пользователю
/// (свои оценки, свои комментарии) или владельцу группы.
class AccessDeniedFailure extends AppFailure {
  const AccessDeniedFailure(
      [super.message = 'Недостаточно прав для этого действия']);
}

/// Сущность не найдена.
class NotFoundFailure extends AppFailure {
  const NotFoundFailure([super.message = 'Не найдено']);
}

/// Значения не прошли проверку.
class ValidationFailure extends AppFailure {
  const ValidationFailure(super.message);
}
