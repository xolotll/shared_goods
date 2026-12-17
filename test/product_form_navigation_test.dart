import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/app.dart';
import 'package:shared_goods/core/app_providers.dart';
import 'package:shared_goods/core/storage/key_value_storage.dart';

/// Регрессионные тесты навигации формы товара: кнопка «назад» в AppBar
/// и системная кнопка Android обязаны возвращать к списку товаров.
void main() {
  Future<ProviderContainer> boot(WidgetTester tester) async {
    final container = ProviderContainer(
      overrides: [
        storageProvider.overrideWithValue(InMemoryKeyValueStorage()),
        // Тесты работают в демо-режиме (как и раньше), независимо
        // от зашитого по умолчанию LAN-адреса.
        apiBaseUrlProvider.overrideWith((ref) => ''),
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

  testWidgets('кнопка «назад» в AppBar закрывает форму товара', (tester) async {
    final container = await boot(tester);
    addTearDown(container.dispose);

    final user = await container.read(authRepositoryProvider).signUp(
        name: 'Анна', email: 'anna@example.com', password: 'secret1');
    await container.read(groupRepositoryProvider).createGroup(
        ownerId: user.id, name: 'Квартира');
    await tester.pumpAndSettle();

    // Список групп -> экран группы -> FAB «Товар» -> форма.
    await tester.tap(find.text('Квартира'));
    await tester.pumpAndSettle();
    expect(find.text('Товар'), findsOneWidget, reason: 'FAB на вкладке «Товары»');
    await tester.tap(find.text('Товар'));
    await tester.pumpAndSettle();
    expect(find.text('Новый товар'), findsOneWidget,
        reason: 'форма добавления товара открыта');

    // Кнопка «назад» есть и работает.
    final back = find.byType(BackButton);
    expect(back, findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();

    expect(find.text('Новый товар'), findsNothing, reason: 'форма закрылась');
    expect(find.text('Товар'), findsOneWidget,
        reason: 'вернулись на вкладку «Товары»');
  });

  testWidgets('системная кнопка «назад» (Android) закрывает форму товара',
      (tester) async {
    final container = await boot(tester);
    addTearDown(container.dispose);

    final user = await container.read(authRepositoryProvider).signUp(
        name: 'Анна', email: 'anna@example.com', password: 'secret1');
    await container
        .read(groupRepositoryProvider)
        .createGroup(ownerId: user.id, name: 'Квартира');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Квартира'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Товар'));
    await tester.pumpAndSettle();
    expect(find.text('Новый товар'), findsOneWidget);

    // То, что делает платформа при системном «назад».
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Новый товар'), findsNothing,
        reason: 'форма закрылась по системному «назад»');
    expect(find.text('Товар'), findsOneWidget,
        reason: 'вернулись на вкладку «Товары»');
  });

  testWidgets('форма редактирования товара тоже закрывается кнопкой «назад»',
      (tester) async {
    final container = await boot(tester);
    addTearDown(container.dispose);

    final user = await container.read(authRepositoryProvider).signUp(
        name: 'Анна', email: 'anna@example.com', password: 'secret1');
    final group = await container
        .read(groupRepositoryProvider)
        .createGroup(ownerId: user.id, name: 'Квартира');
    await tester.pumpAndSettle();
    await container.read(productRepositoryProvider).createProduct(
          groupId: group.id,
          createdById: user.id,
          name: 'Пылесос',
        );
    await tester.pumpAndSettle();

    // Открываем карточку товара -> форма редактирования.
    await tester.tap(find.text('Квартира'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пылесос'));
    await tester.pumpAndSettle();

    // Кнопка-карандаш «Редактировать товар» в AppBar карточки товара.
    final editFinder = find.byTooltip('Редактировать товар');
    expect(editFinder, findsOneWidget,
        reason: 'кнопка редактирования на карточке товара');
    await tester.tap(editFinder);
    await tester.pumpAndSettle();
    expect(find.text('Редактирование'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Редактирование'), findsNothing,
        reason: 'форма редактирования закрылась');
  });
}
