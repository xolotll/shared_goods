import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Минимальное абстрактное хранилище «ключ-строка».
///
/// Нужно, чтобы слой данных можно было тестировать без плагинов
/// (в памяти) и использовать в приложении через SharedPreferences.
abstract class KeyValueStorage {
  String? read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

/// Реализация поверх SharedPreferences.
class PreferencesKeyValueStorage implements KeyValueStorage {
  PreferencesKeyValueStorage(this._prefs);

  final SharedPreferences _prefs;

  @override
  String? read(String key) => _prefs.getString(key);

  @override
  Future<void> write(String key, String value) => _prefs.setString(key, value);

  @override
  Future<void> remove(String key) => _prefs.remove(key);
}

/// Реализация в памяти (тесты / devtools).
class InMemoryKeyValueStorage implements KeyValueStorage {
  final Map<String, String> _map = {};

  @override
  String? read(String key) => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<void> remove(String key) async => _map.remove(key);
}

/// Утилита: читать JSON-объект из хранилища.
Map<String, dynamic>? readJsonMap(KeyValueStorage storage, String key) {
  final raw = storage.read(key);
  if (raw == null || raw.isEmpty) return null;
  return (jsonDecode(raw) as Map).cast<String, dynamic>();
}

/// Утилита: писать JSON-объект в хранилище.
Future<void> writeJsonMap(
  KeyValueStorage storage,
  String key,
  Map<String, dynamic> value,
) =>
    storage.write(key, jsonEncode(value));

/// Утилита: читать список JSON-объектов.
List<Map<String, dynamic>> readJsonList(KeyValueStorage storage, String key) {
  final raw = storage.read(key);
  if (raw == null || raw.isEmpty) return [];
  return (jsonDecode(raw) as List)
      .map((e) => (e as Map).cast<String, dynamic>())
      .toList();
}

/// Утилита: писать список JSON-объектов.
Future<void> writeJsonList(
  KeyValueStorage storage,
  String key,
  List<Map<String, dynamic>> value,
) =>
    storage.write(key, jsonEncode(value));
