import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/app.dart';
import 'package:shared_goods/core/app_providers.dart';
import 'package:shared_goods/core/storage/key_value_storage.dart';
import 'package:shared_goods/features/groups/invite_deep_link.dart';

/// Регрессионные тесты deep-link приглашений: и ссылка кастомной схемы
/// `sharedgoods://join/КОД`, и настоящая https-ссылка web-версии
/// `https://.../?invite=КОД` открывают шит входа с предзаполненным кодом.
void main() {
  late StreamController<Uri> links;

  Future<ProviderContainer> boot(WidgetTester tester) async {
    links = StreamController<Uri>();
    final container = ProviderContainer(
      overrides: [
        storageProvider.overrideWithValue(InMemoryKeyValueStorage()),
        // Тесты работают в демо-режиме (как и раньше), независимо
        // от зашитого по умолчанию LAN-адреса.
        apiBaseUrlProvider.overrideWith((ref) => ''),
        deepLinksProvider.overrideWith((ref) => links.stream),
      ],
    );
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const SharedGoodsApp(),
    ));
    // Сплэш: bootstrap (latency демо-«облака» = 120 мс).
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
      'ссылка-приглашение открывает шит входа с предзаполненным кодом',
      (tester) async {
    final container = await boot(tester);
    addTearDown(() async {
      await links.close();
      container.dispose();
    });

    await container.read(authRepositoryProvider).signUp(
        name: 'Анна', email: 'anna@example.com', password: 'secret1');
    await tester.pumpAndSettle();
    expect(find.text('Мои группы'), findsOneWidget);

    // Прилетела ссылка-приглашение.
    links.add(Uri.parse('sharedgoods://join/AB3C-D9F2'));
    await tester.pumpAndSettle();

    expect(find.text('Войти в группу'), findsOneWidget);
    expect(find.text('AB3C-D9F2'), findsOneWidget,
        reason: 'код предзаполнен из ссылки');

    // Закрываем шит кликом по барьеру — вторая ссылка открывает его снова.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Войти в группу'), findsNothing,
        reason: 'шит закрылся, состояние сброшено');

    links.add(Uri.parse('sharedgoods://join/ZZ9Y-X8W7'));
    await tester.pumpAndSettle();
    expect(find.text('Войти в группу'), findsOneWidget);
    expect(find.text('ZZ9Y-X8W7'), findsOneWidget);

    // Настоящая https-ссылка web-версии работает так же.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    links.add(Uri.parse(
        'https://xolotll.github.io/shared_goods/?invite=W4X5-Y6Z7'));
    await tester.pumpAndSettle();
    expect(find.text('Войти в группу'), findsOneWidget);
    expect(find.text('W4X5-Y6Z7'), findsOneWidget,
        reason: 'код предзаполнен из https-ссылки');

    // Регистрация запланировала дебаунс-таймер синхронизации (700 мс) —
    // даём ему отработать, чтобы тест не закончился с pending-таймером.
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
  });

  testWidgets('ссылка до входа: шит откроется после входа в аккаунт',
      (tester) async {
    final container = await boot(tester);
    addTearDown(() async {
      await links.close();
      container.dispose();
    });

    expect(
        find.text('Войти в группу'), findsNothing, reason: 'ещё логин-экран');

    // Ссылка пришла, пока пользователь не авторизован, — ждём входа.
    links.add(Uri.parse('sharedgoods://join/AB3C-D9F2'));
    await tester.pumpAndSettle();
    expect(find.text('Войти в группу'), findsNothing,
        reason: 'без сессии шит не показываем');

    await container.read(authRepositoryProvider).signUp(
        name: 'Анна', email: 'anna@example.com', password: 'secret1');
    await tester.pumpAndSettle();

    expect(find.text('Войти в группу'), findsOneWidget,
        reason: 'после входа приглашение догоняет пользователя');
    expect(find.text('AB3C-D9F2'), findsOneWidget);

    // Регистрация запланировала дебаунс-таймер синхронизации (700 мс) —
    // даём ему отработать, чтобы тест не закончился с pending-таймером.
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
  });
}
