import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'api_client.dart';

/// Загрузка фото товара/аватара на бэкенд.
///
/// В демо-режиме фото — локальный путь (виден только на этом устройстве).
/// При подключенном бэкенде фото загружается на сервер, а в поле товара
/// сохраняется URL, который видят все участники группы.
class PhotoUploader {
  PhotoUploader({required this.client});

  final ApiClient client;

  /// Загружает файл [localPath] и возвращает абсолютный URL,
  /// или null, если не вышло (тогда фото остается локальным).
  Future<String?> upload(String localPath) async {
    try {
      final bytes = await File(localPath).readAsBytes();
      return await uploadBytes(bytes, 'photo${_extOf(localPath)}');
    } on Exception catch (e) {
      debugPrint('PhotoUploader: загрузка не удалась: $e');
      return null;
    }
  }

  /// Загружает уже прочитанные байты — единственный рабочий путь на web,
  /// где локальных файлов нет, а image_picker отдает XFile с bytes.
  Future<String?> uploadBytes(Uint8List bytes, String fileName) async {
    try {
      if (bytes.isEmpty) return null;
      final data = await client.uploadFile(bytes, fileName);
      final path = data['path'] as String?;
      if (path == null || path.isEmpty) return null;
      return '${client.baseUrl}$path';
    } on Exception catch (e) {
      debugPrint('PhotoUploader: загрузка не удалась: $e');
      return null;
    }
  }

  String _extOf(String localPath) {
    final ext = p.extension(localPath).toLowerCase();
    return ext.isEmpty ? '.jpg' : ext;
  }
}
