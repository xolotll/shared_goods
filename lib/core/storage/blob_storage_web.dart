
import 'dart:typed_data';

import 'package:idb_shim/idb.dart';
import 'package:idb_shim/idb_browser.dart';

import 'blob_storage.dart';

/// IndexedDB-хранилище фото для Web.
class WebIdbBlobStorage implements BlobStorage {
  static const _dbName = 'shared_goods_photos';
  static const _storeName = 'photos';

  Future<Database>? _db;

  Future<Database> _open() {
    return _db ??= getIdbFactory()!.open(
      _dbName,
      version: 1,
      onUpgradeNeeded: (event) {
        final db = event.database;
        if (!db.objectStoreNames.contains(_storeName)) {
          db.createObjectStore(_storeName);
        }
      },
    );
  }

  Future<Transaction> _tx(String mode) async {
    final db = await _open();
    return db.transaction(_storeName, mode);
  }

  @override
  Future<void> put(String key, Uint8List bytes) async {
    final tx = await _tx(idbModeReadWrite);
    await tx.objectStore(_storeName).put(bytes, key);
    await tx.completed;
  }

  @override
  Future<Uint8List?> get(String key) async {
    final tx = await _tx(idbModeReadOnly);
    final result = await tx.objectStore(_storeName).getObject(key);
    await tx.completed;

    if (result == null) return null;
    return _asBytes(result);
  }

  @override
  Future<void> remove(String key) async {
    final tx = await _tx(idbModeReadWrite);
    await tx.objectStore(_storeName).delete(key);
    await tx.completed;
  }

  static Uint8List _asBytes(dynamic result) {
    if (result is Uint8List) return result;
    if (result is ByteBuffer) return result.asUint8List();
    if (result is List<int>) return Uint8List.fromList(result);

    throw UnsupportedError(
      'Неожиданный тип данных фото: ${result.runtimeType}',
    );
  }
}

BlobStorage createPlatformBlobStorage() => WebIdbBlobStorage();
