import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../core/storage/blob_storage.dart';

/// [ImageProvider] для фото из blob-хранилища (web-демо, IndexedDB).
///
/// Чтение IndexedDB асинхронно — потому свой провайдер, а не
/// MemoryImage: байты подгружаются в [loadImage] через Future.
class BlobImageProvider extends ImageProvider<BlobImageProvider> {
  const BlobImageProvider(this.storage, this.key);

  final BlobStorage storage;

  /// Ключ в хранилище (= путь без префикса `blob://`).
  final String key;

  @override
  Future<BlobImageProvider> obtainKey(ImageConfiguration settings) async =>
      this;

  @override
  ImageStreamCompleter loadImage(
    BlobImageProvider key,
    ImageDecoderCallback decode,
  ) {
    return MultiFrameImageStreamCompleter(
      codec: _load(key, decode),
      scale: 1,
    );
  }

  Future<ui.Codec> _load(
    BlobImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await key.storage.get(key.key);
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Фото недоступно в локальном хранилище: ${key.key}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is BlobImageProvider &&
      other.key == key &&
      identical(other.storage, storage);

  @override
  int get hashCode => Object.hash(key, storage);
}

/// [ImageProvider] для фото товара/аватара:
/// * http(s) — URL загруженного на бэкенд фото (виден всем участникам);
/// * `blob://` — фото в локальном хранилище браузера (web-демо);
/// * прочее — локальный файл (демо-режим или офлайн).
///
/// Возвращает null, если показывать нечего (placeholder).
ImageProvider? photoImageProvider(String? path) {
  if (path == null || path.isEmpty) return null;
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return NetworkImage(path);
  }
  if (isBlobPath(path)) {
    return BlobImageProvider(defaultBlobStorage, blobKeyOf(path));
  }
  // В браузере локальных файлов нет — только сетевые URL и blob-хранилище.
  if (kIsWeb) return null;
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    return FileImage(file);
  } catch (_) {
    return null;
  }
}

/// Фото товара/аватара: сеть/blob-хранилище/файл, при ошибке — placeholder.
class PhotoImage extends StatelessWidget {
  const PhotoImage({
    super.key,
    this.path,
    required this.placeholder,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
  });

  final String? path;
  final Widget placeholder;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final provider = photoImageProvider(path);
    if (provider == null) return placeholder;
    Widget image = Image(
      image: provider,
      width: width,
      height: height,
      fit: fit,
      errorBuilder: (_, _, _) => placeholder,
    );
    if (borderRadius != null) {
      image = ClipRRect(borderRadius: borderRadius!, child: image);
    }
    return image;
  }
}
