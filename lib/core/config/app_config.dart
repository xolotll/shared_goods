import 'package:flutter/foundation.dart' show kIsWeb;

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
/// Спец-значение `API_BASE_URL=self` — «бэкенд там же, откуда открыта
/// страница»: для web-версии, которую раздает сам Go-бэкенд
/// (`SG_WEB_DIR`). Тогда API и страница — один origin: не нужны ни
/// CORS, ни HTTPS, а смена IP/порта бэкенда не требует пересборки.
///
/// Важно для PWA: страница по HTTPS не может обращаться к http://-адресу
/// (mixed content) — браузеры, и особенно iOS, блокируют такие запросы
/// молча: запрос не отправляется вовсе. Поэтому GitHub Pages-сборке
/// нужен https-бэкенд, а http-серверу домашней сети — раздача web-версии
/// с того же origin (`self`).
class AppConfig {
  const AppConfig._();

  /// Спец-значение `API_BASE_URL`: API — origin текущей страницы.
  static const String selfOrigin = 'self';

  /// Адрес Go-бэкенда по умолчанию: ноут в домашней Wi-Fi сети.
  static const String defaultApiBaseUrl = 'http://192.168.1.2:8080';

  /// Адрес Go-бэкенда без завершающего слеша.
  ///
  /// `String.fromEnvironment` — константа сборки; нормализация
  /// выполняется один раз здесь.
  static final String apiBaseUrl = _resolveApiBaseUrl();

  static String _resolveApiBaseUrl() {
    final raw = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: defaultApiBaseUrl,
    );
    if (raw.trim() == selfOrigin) {
      // Мобильная платформа не имеет «origin страницы» — собираем по
      // обычному правилу (демо-сервер домашней сети).
      return kIsWeb ? _pageOrigin() : defaultApiBaseUrl;
    }
    return normalize(raw);
  }

  /// Origin страницы: схема+хост+порт, без пути и параметров.
  ///
  /// Для web-версии, открытой с самого бэкенда (SG_WEB_DIR), это и
  /// есть адрес API. Пустой хост (file://, about:) — страница без
  /// сервера: остаемся на [defaultApiBaseUrl].
  static String _pageOrigin() {
    final uri = Uri.base;
    if (uri.host.isEmpty) return defaultApiBaseUrl;
    var origin = '${uri.scheme}://${uri.host}';
    if (uri.hasPort) origin = '$origin:${uri.port}';
    return origin;
  }

  /// Работаем с реальным бэкендом?
  static bool get useBackend => apiBaseUrl.isNotEmpty;

  /// Адрес web-версии приложения по умолчанию (GitHub Pages этого
  /// репозитория). От него строятся ссылки-приглашения.
  static const String defaultWebAppUrl =
      'https://xolotll.github.io/shared_goods/';

  /// Адрес web-версии приложения: из сборки
  /// (`--dart-define=WEB_APP_URL=https://app.example.com/`) или
  /// [defaultWebAppUrl]. В браузере не используется — там ссылка
  /// строится от текущего адреса страницы (см. app_providers).
  static final String webAppUrl = _webUrlOf(const String.fromEnvironment(
    'WEB_APP_URL',
    defaultValue: defaultWebAppUrl,
  ));

  /// Обрезает пробелы; хвостовой слеш обязателен, чтобы `?invite=...`
  /// дописывался к базовому пути, а не к последнему сегменту.
  static String _webUrlOf(String url) {
    var u = normalize(url);
    if (u.isNotEmpty && !u.endsWith('/')) u = '$u/';
    return u;
  }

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
