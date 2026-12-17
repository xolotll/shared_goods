import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/app.dart';
import 'package:shared_goods/core/app_providers.dart';
import 'package:shared_goods/core/storage/key_value_storage.dart';

void main() {
  testWidgets('splash -> логин -> регистрация -> список групп', (tester) async {
    final container = ProviderContainer(
      overrides: [
        storageProvider.overrideWithValue(InMemoryKeyValueStorage()),
        // Тесты работают в демо-режиме (как и раньше), независимо
        // от зашитого по умолчанию LAN-адреса.
        apiBaseUrlProvider.overrideWith((ref) => ''),
      ],
    );
    addTearDown(container.dispose);

    // Аналог main(): сплэш грузится, потом рисуется гейт авторизации.
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const SharedGoodsApp(),
    ));

    // Пока bootstrap не завершен — сплэш (latency «облака» = 120 мс).
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    // Не авторизованы: экран входа.
    expect(find.text('Войти'), findsWidgets);

    // Регистрируемся через репозиторий (валидация форм покрыта юнит-тестами),
    // сессия подхватится реактивно через watchSession.
    await container.read(authRepositoryProvider).signUp(
          name: 'Анна Петрова',
          email: 'anna@example.com',
          password: 'secret1',
        );
    await tester.pumpAndSettle();

    // Авторизованы: список групп с пустым состоянием.
    expect(find.text('Мои группы'), findsOneWidget);
    expect(find.text('Пока нет групп'), findsOneWidget);
    expect(find.text('Новая группа'), findsWidgets);

    // Прокачиваем фейковое время за debounce синхронизации (700 мс) и
    // latency «облака» (120 мс), чтобы дрен завершился и не осталось
    // незакрытых таймеров (flutter_test проверяет это в конце теста).
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
  });
}
