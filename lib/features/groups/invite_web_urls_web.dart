import 'dart:html' as html;

import 'invite_links.dart';

/// Браузер: убираем `?invite=...` из адреса (history.replaceState,
/// без перезагрузки и без новой записи в истории), если он там есть.
void removeInviteParamFromBrowserUrl() {
  try {
    final uri = Uri.parse(html.window.location.href);
    if (!uri.queryParameters.containsKey(kInviteQueryParam)) return;
    final cleaned = webBaseUrlOf(uri);
    html.window.history.replaceState(null, '', cleaned);
  } catch (_) {
    // Чисто косметика: не получилось — оставим адрес как есть.
  }
}
