import 'dart:async';
import 'dart:typed_data';

// Платформенная реализация: IndexedDB в браузере, заглушка на
// остальных платформах (условный импорт — недоступный файл даже не
// компилируется в целевую сборку).
import 'blob_storage_stub.dart' if (dart.library.html) 'blob_storage_web.dart';

/// Префикс путей фото, хранящихся в браузере (IndexedDB).
///
/// В демо-режиме web-версии нет ни локальных файлов (это браузер), ни
/// бэкенда (это демо) — байты фото кладутся в IndexedDB, а в поле
/// photoPath товара/профиля остается короткая ссылка `blob://<id>`.
const String kBlobPathPrefix = 'blob://';

/// Является ли путь ссылкой на фото в локальном blob-хранилище.
bool isBlobPath(String? path) =>
    path != null && path.startsWith(kBlobPathPrefix);

/// Ключ blob-хранилища из пути `blob://...` (без префикса).
String blobKeyOf(String path) => path.substring(kBlobPathPrefix.length);

/// Бинарное хранилище «ключ -> байты».
///
/// На web — IndexedDB (виден всем вкладкам/аккаунтам этого браузера);
/// на остальных платформах — [EmptyBlobStorage] (фото там хранятся
/// файлами в каталоге приложения, см. формы товара/профиля).
abstract class BlobStorage {
  /// Сохраняет байты под ключом (перезаписывает при коллизии).
  Future<void> put(String key, Uint8List bytes);

  /// Байты по ключу или null, если ключа нет.
  Future<Uint8List?> get(String key);

  /// Удалить ключ (idempotent).
  Future<void> remove(String key);
}

/// Реализация в памяти (тесты).
class InMemoryBlobStorage implements BlobStorage {
  final Map<String, Uint8List> _map = {};

  @override
  Future<void> put(String key, Uint8List bytes) async => _map[key] = bytes;

  @override
  Future<Uint8List?> get(String key) async => _map[key];

  @override
  Future<void> remove(String key) async => _map.remove(key);
}

/// «Пустое» хранилище: читать нечего (фото с префиксом blob:// на
/// платформах без IndexedDB корректно деградируют в placeholder).
class EmptyBlobStorage implements BlobStorage {
  @override
  Future<void> put(String key, Uint8List bytes) async {}

  @override
  Future<Uint8List?> get(String key) async => null;

  @override
  Future<void> remove(String key) async {}
}

/// Единственный для приложения экземпляр blob-хранилища.
///
/// Нужен как общий источник и для записи (выбор фото), и для чтения
/// (виджеты-картинки не имеют доступа к Riverpod-провайдерам).
BlobStorage get defaultBlobStorage => _instance ??= createPlatformBlobStorage();

BlobStorage? _instance;
