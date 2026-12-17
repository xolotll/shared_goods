import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/providers.dart';
import 'invite_links.dart';
import 'invite_web_urls.dart';
import 'screens/group_sheets.dart';

/// Поток входящих deep links приложения (холодный старт + работающее
/// приложение). В тестах переопределяется через `overrideWith`, чтобы
/// «прислать» ссылку без плагина.
///
/// На web плагин отдает адрес страницы: ссылка-приглашение — это обычный
/// `https://.../?invite=КОД`, код из нее читает [parseInviteCode].
final deepLinksProvider = StreamProvider<Uri>((ref) async* {
  try {
    final links = AppLinks();
    // Приложение запущено по ссылке (холодный старт).
    final initial = await links.getInitialLink();
    if (initial != null) yield initial;
    // Ссылки на уже запущенном приложении (Android launchMode=singleTop).
    yield* links.uriLinkStream.handleError((Object _) {
      // Ошибка канала — не причина ломать приложение: приглашение
      // можно ввести и руками.
    });
  } catch (_) {
    // Плагин недоступен (например, тестовое окружение) — ссылок нет.
  }
});

/// Код из ссылки-приглашения, ожидающий показа шита входа в группу.
/// Null — обрабатывать нечего.
final pendingInviteCodeProvider = StateProvider<String?>((ref) => null);

/// Слушает ссылки-приглашения (https `?invite=КОД` и кастомную схему
/// `sharedgoods://join/КОД`) и открывает шит «Войти в группу» с
/// предзаполненным кодом.
///
/// Живёт над [RootScreen]: код запоминается и «догонит» пользователя
/// после входа в аккаунт, если ссылку открыли не авторизованным.
class InviteLinkGate extends ConsumerStatefulWidget {
  const InviteLinkGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<InviteLinkGate> createState() => _InviteLinkGateState();
}

class _InviteLinkGateState extends ConsumerState<InviteLinkGate> {
  bool _sheetOpen = false;

  @override
  Widget build(BuildContext context) {
    ref.listen(deepLinksProvider, (_, next) {
      final uri = next.value;
      final code = uri == null ? null : parseInviteCode(uri);
      if (code != null) {
        ref.read(pendingInviteCodeProvider.notifier).state = code;
        // https-ссылку из адреса страницы убираем сразу: код уже
        // обработан, повторное открытие при перезагрузке не нужно.
        removeInviteParamFromBrowserUrl();
      }
    });

    final hasSession = ref.watch(sessionProvider).value != null;
    final pending = ref.watch(pendingInviteCodeProvider);
    if (hasSession && pending != null && !_sheetOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _present(pending));
    }
    return widget.child;
  }

  Future<void> _present(String code) async {
    if (!mounted || _sheetOpen) return;
    _sheetOpen = true;
    try {
      await showJoinGroupSheet(context, initialCode: code);
    } finally {
      _sheetOpen = false;
      if (mounted) {
        ref.read(pendingInviteCodeProvider.notifier).state = null;
      }
    }
  }
}
