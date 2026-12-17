import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// [ImageProvider] для фото товара/аватара:
/// * http(s) — URL загруженного на бэкенд фото (виден всем участникам);
/// * прочее — локальный файл (демо-режим или офлайн).
///
/// Возвращает null, если показывать нечего (placeholder).
ImageProvider? photoImageProvider(String? path) {
  if (path == null || path.isEmpty) return null;
  if (path.startsWith('http://') || path.startsWith('https://')) {
    return NetworkImage(path);
  }
  // В браузере локальных файлов нет — только сетевые URL.
  if (kIsWeb) return null;
  try {
    final file = File(path);
    if (!file.existsSync()) return null;
    return FileImage(file);
  } catch (_) {
    return null;
  }
}

/// Фото товара/аватара с плавной деградацией: сеть -> файл -> placeholder.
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
