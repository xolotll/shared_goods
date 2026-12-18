/// Ссылки-приглашения в группу.
///
/// Основной формат — обычная https-ссылка на web-версию приложения:
/// `https://<адрес-web-версии>/?invite=КОД`. Она «настоящая» в любом
/// браузере и мессенджере (Firebase Dynamic Links больше не существует —
/// современная замена — именно такие ссылки + App Links на Android),
/// а на Android при публикации assetlinks.json открывает и
/// установленное приложение.
///
/// Поддержан и «старый» формат `sharedgoods://join/КОД` — такие ссылки
/// продолжают открывать уже установленные приложения по кастомной схеме.
///
/// Чистые функции без зависимостей — полностью покрываются юнит-тестами.
/// Единственный источник формата и для UI (вкладка «Участники»), и для
/// deep-link-обработчика.
library;

const String kInviteLinkScheme = 'sharedgoods';
const String kInviteLinkHost = 'join';

/// Параметр с кодом приглашения в https-ссылке.
const String kInviteQueryParam = 'invite';

/// Ссылка-приглашение на группу [code].
///
/// [webBaseUrl] — базовый адрес web-версии (например,
/// `https://example.github.io/app/`); по нему строится https-ссылка
/// `...?invite=КОД`. Если адрес не задан — ссылка кастомной схемы
/// `sharedgoods://join/КОД` (открывает установленное приложение).
String buildInviteLink(String code, {String? webBaseUrl}) {
  final base = webBaseUrl?.trim() ?? '';
  if (base.isEmpty) {
    return Uri(
      scheme: kInviteLinkScheme,
      host: kInviteLinkHost,
      pathSegments: [code],
    ).toString();
  }
  return webInviteLinkOf(base, code);
}

/// https-ссылка-приглашение: <[baseUrl]>?invite=[code].
///
/// Параметры базового адреса (в т.ч. уже открытый `?invite=...`)
/// заменяются: ссылка всегда ведет на «чистую» страницу приложения.
/// Uri собирается заново (а не через replace(fragment: '')), иначе в
/// toString остается хвостовой «#».
String webInviteLinkOf(String baseUrl, String code) {
  final uri = Uri.parse(baseUrl);
  return Uri(
    scheme: uri.scheme,
    userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path.isEmpty ? '/' : uri.path,
    queryParameters: {kInviteQueryParam: code},
  ).toString();
}

/// Код приглашения из ссылки или null, если это не ссылка-приглашение.
///
/// Понимает оба формата:
/// * `https://<любой адрес>/?invite=КОД` — web-версия / App Link;
/// * `sharedgoods://join/КОД` — кастомная схема установленного приложения.
///
/// Терпим к «мусору» вокруг кода: мессенджеры любят приклеить к концу
/// ссылки точку или запятую, а код состоит только из букв, цифр и
/// дефисов. Регистр не меняется — вход по коду регистронезависимый.
String? parseInviteCode(Uri uri) {
  // Кастомная схема установленного приложения.
  if (uri.scheme == kInviteLinkScheme && uri.host == kInviteLinkHost) {
    if (uri.pathSegments.isEmpty) return null;
    return _codeOf(uri.pathSegments.first);
  }
  // https-ссылка web-версии (в браузере app_links отдает адрес страницы,
  // на Android сюда приходит https App Link).
  if (uri.scheme == 'https' || uri.scheme == 'http') {
    final raw = uri.queryParameters[kInviteQueryParam];
    if (raw == null || raw.isEmpty) return null;
    return _codeOf(raw);
  }
  return null;
}

/// Базовый адрес страницы приложения: схема+хост+порт+путь, без
/// параметров и фрагмента. От него (и только от него) строятся
/// https-ссылки-приглашения.
///
/// В браузере это адрес развернутой web-версии, каким бы он ни был
/// (GitHub Pages, свой домен, localhost для разработки).
String webBaseUrlOf(Uri uri) => Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path.isEmpty ? '/' : uri.path,
    ).toString();

String? _codeOf(String raw) =>
    RegExp(r'[A-Za-z0-9-]+').firstMatch(raw)?.group(0);
