import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

/// Генератор идентификаторов и кодов приглашения.
class IdGenerator {
  const IdGenerator();

  String newId() => const Uuid().v4();

  /// Код приглашения вида «AB3C-D9F2» (без похожих символов O/0/1/I).
  String newInviteCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    String block(int n) => String.fromCharCodes(
        List.generate(n, (_) => alphabet.codeUnitAt(rnd.nextInt(alphabet.length))));
    return '${block(4)}-${block(4)}';
  }
}

/// Хеш пароля (демо-режим; в продакшене хеширует бэкенд — Firebase/Supabase).
String hashPassword(String password, {String salt = 'shared_goods_v1'}) {
  return sha256.convert(utf8.encode('$salt:$password')).toString();
}

/// Простейшая проверка email.
bool isValidEmail(String email) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email.trim());

/// Обрезка и проверка непустой строки.
String trimNonEmpty(String? s) => (s ?? '').trim();
