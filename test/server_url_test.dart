import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/core/app_providers.dart';
import 'package:shared_goods/core/config/app_config.dart';
import 'package:shared_goods/core/storage/key_value_storage.dart';

/// Настройка «Сервер»: адрес бэкенда меняется на устройстве без
/// пересборки. Провайдер различает три состояния хранилища:
/// ключа нет → адрес из сборки; пустая строка → демо-режим;
/// непустая строка → конкретный сервер.
void main() {
  late InMemoryKeyValueStorage storage;

  ProviderContainer boot() {
    storage = InMemoryKeyValueStorage();
    return ProviderContainer(
      overrides: [storageProvider.overrideWithValue(storage)],
    );
  }

  test('без сохраненного ключа — адрес из сборки', () {
    final container = boot();
    addTearDown(container.dispose);
    expect(container.read(apiBaseUrlProvider), AppConfig.apiBaseUrl);
  });

  test('сохраненный адрес побеждает адрес сборки', () async {
    final container = boot();
    addTearDown(container.dispose);
    await storage.write(kServerUrlKey, 'http://192.168.0.5:9000');
    expect(container.read(apiBaseUrlProvider), 'http://192.168.0.5:9000');
  });

  test('пустая строка — принудительный демо-режим', () async {
    final container = boot();
    addTearDown(container.dispose);
    await storage.write(kServerUrlKey, '');
    expect(container.read(apiBaseUrlProvider), '');
  });

  test('setApiBaseUrl: нормализует и применяет сразу', () async {
    final container = boot();
    addTearDown(container.dispose);

    // Без схемы и с хвостовым слешем — нормализуется.
    await container.read(setApiBaseUrlProvider)('192.168.1.7:8080/');
    expect(storage.read(kServerUrlKey), 'http://192.168.1.7:8080');
    expect(container.read(apiBaseUrlProvider), 'http://192.168.1.7:8080');

    // Пустая строка — демо-режим, ключ при этом хранится.
    await container.read(setApiBaseUrlProvider)('');
    expect(storage.read(kServerUrlKey), '');
    expect(container.read(apiBaseUrlProvider), '');
  });

  test('setApiBaseUrl: совпадение с адресом сборки очищает хранилище',
      () async {
    final container = boot();
    addTearDown(container.dispose);

    await container.read(setApiBaseUrlProvider)('http://192.168.0.5:9000');
    await container
        .read(setApiBaseUrlProvider)(AppConfig.apiBaseUrl);
    expect(storage.read(kServerUrlKey), isNull,
        reason: 'адрес сборки не дублируем в хранилище');
    expect(container.read(apiBaseUrlProvider), AppConfig.apiBaseUrl);
  });
}
