/// Конфигурация приложения на старте.
///
/// Подключение бэкенда (каталог backend/ этого репозитория):
/// адрес передается при сборке — и приложение перейдет с локального
/// демо-режима на реальное «облако»:
///
/// ```
/// flutter build apk --release \
///   --dart-define=API_BASE_URL=https://api.example.com
/// ```
///
/// Если `API_BASE_URL` при сборке не передан, используется
/// [defaultApiBaseUrl] — сервер в домашней Wi-Fi сети. Адрес можно
/// поменять на устройстве без пересборки: Профиль → «Сервер».
///
/// Пустая строка (`--dart-define=API_BASE_URL=`, например в CI web-
/// сборки) — локальный демо-режим: данные только на устройстве.
class AppConfig {
  const AppConfig._();

  /// Адрес Go-бэкенда по умолчанию: ноут в домашней Wi-Fi сети.
  static const String defaultApiBaseUrl = 'http://192.168.1.2:8080';

  /// Адрес Go-бэкенда без завершающего слеша.
  ///
  /// `String.fromEnvironment` — константа сборки; нормализация
  /// выполняется один раз здесь.
  static final String apiBaseUrl = normalize(const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: defaultApiBaseUrl));

  /// Работаем с реальным бэкендом?
  static bool get useBackend => apiBaseUrl.isNotEmpty;

  /// Обрезает пробелы и завершающие слеши; добавляет схему http://,
  /// если ввели просто «192.168.1.2:8080».
  static String normalize(String url) {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (u.isNotEmpty && !u.contains('://')) {
      u = 'http://$u';
    }
    return u;
  }
}
