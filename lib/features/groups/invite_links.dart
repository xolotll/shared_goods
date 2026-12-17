/// Ссылки-приглашения в группу: `sharedgoods://join/КОД`.
///
/// Чистые функции без зависимостей — полностью покрываются юнит-тестами.
/// Единственный источник формата и для UI (вкладка «Участники»), и для
/// deep-link-обработчика.
library;

const String kInviteLinkScheme = 'sharedgoods';
const String kInviteLinkHost = 'join';

/// Ссылка-приглашение вида `sharedgoods://join/AB3C-D9F2`.
String buildInviteLink(String code) => Uri(
      scheme: kInviteLinkScheme,
      host: kInviteLinkHost,
      pathSegments: [code],
    ).toString();

/// Код приглашения из ссылки или null, если это не ссылка-приглашение.
///
/// Терпим к «мусору» вокруг кода: мессенджеры любят приклеить к концу
/// ссылки точку или запятую, а код состоит только из букв, цифр и
/// дефисов. Регистр не меняется — вход по коду регистронезависимый.
String? parseInviteCode(Uri uri) {
  if (uri.scheme != kInviteLinkScheme || uri.host != kInviteLinkHost) {
    return null;
  }
  if (uri.pathSegments.isEmpty) return null;
  return RegExp(r'[A-Za-z0-9-]+').firstMatch(uri.pathSegments.first)?.group(0);
}
