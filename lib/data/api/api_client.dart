import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/storage/key_value_storage.dart';

/// Ошибка от сервера: известный статус + машинный код.
class ApiException implements Exception {
  ApiException(this.statusCode, this.code, this.message);

  final int statusCode;
  final String code;
  final String message;

  @override
  String toString() => 'ApiException($statusCode, $code): $message';
}

/// Сеть недоступна (нет соединения, таймаут, обрыв).
class ApiNetworkException implements Exception {
  ApiNetworkException([this.cause]);

  final Object? cause;

  @override
  String toString() => 'ApiNetworkException: $cause';
}

/// HTTP-клиент поверх Go-бэкенда (см. backend/).
///
/// * токен сессии хранится в [KeyValueStorage] и ставится
///   в заголовок Authorization автоматически;
/// * 401 от сервера вызывает [onUnauthorized] (провайдер подключает
///   туда сброс сессии, UI уходит на экран входа);
/// * сетевые сбои — [ApiNetworkException], ответы об ошибках — [ApiException].
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.storage,
    http.Client? client,
  }) : _client = client ?? http.Client();

  static const _tokenKey = 'api_token_v1';
  static const _timeout = Duration(seconds: 20);

  final String baseUrl;
  final KeyValueStorage storage;
  final http.Client _client;

  /// Вызывается один раз при первом 401 (сессия истекла/отозвана).
  void Function()? onUnauthorized;

  bool _unauthorizedNotified = false;

  String? get token => storage.read(_tokenKey);

  Future<void> setToken(String? value) async {
    _unauthorizedNotified = false;
    if (value == null || value.isEmpty) {
      await storage.remove(_tokenKey);
    } else {
      await storage.write(_tokenKey, value);
    }
  }

  void dispose() => _client.close();

  /// Универсальный JSON-запрос. Возвращает декодированное тело
  /// (Map/List/String/null).
  Future<dynamic> request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool auth = true,
  }) async {
    http.Request request;
    try {
      request = http.Request(method, Uri.parse('$baseUrl$path'));
      debugPrint('API REQUEST: ${request.method} ${request.url}');
      debugPrint('API BASE URL: $baseUrl');
    } catch (e) {
      throw ApiNetworkException(e);
    }
    if (auth) {
      final t = token;
      if (t == null || t.isEmpty) {
        throw ApiException(401, 'unauthorized', 'нет активной сессии');
      }
      request.headers['Authorization'] = 'Bearer $t';
    }
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }

    http.StreamedResponse streamed;
    try {
      streamed = await _client.send(request).timeout(_timeout);
    } on Exception catch (e, st) {
      debugPrint('API NETWORK ERROR: $e');
      debugPrint('$st');
      throw ApiNetworkException(e);
    } on Error catch (e, st) {
      debugPrint('API ERROR: $e');
      debugPrint('$st');
      throw ApiNetworkException(e);
    }

    final response = await http.Response.fromStream(streamed);
    return _decodeResponse(response, auth);
  }

  dynamic _decodeResponse(http.Response response, bool auth) {
    if (response.statusCode == 401 && auth) {
      if (!_unauthorizedNotified) {
        _unauthorizedNotified = true;
        onUnauthorized?.call();
      }
      throw ApiException(401, 'unauthorized', 'сессия истекла');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      var code = 'error';
      var message = 'HTTP ${response.statusCode}';
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map && decoded['error'] is Map) {
          final err = decoded['error'] as Map;
          code = (err['code'] as String?) ?? code;
          message = (err['message'] as String?) ?? message;
        }
      } catch (_) {
        // тело не JSON — оставляем HTTP-статус
      }
      throw ApiException(response.statusCode, code, message);
    }
    if (response.body.isEmpty) return null;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  /// Загрузка файла (multipart, поле `file`).
  /// Возвращает ответ сервера (Map с id и path).
  Future<Map<String, dynamic>> uploadFile(
    Uint8List bytes,
    String filename,
  ) async {
    final uri = Uri.parse('$baseUrl/v1/files');
    final request = http.MultipartRequest('POST', uri)
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final t = token;
    if (t == null || t.isEmpty) {
      throw ApiException(401, 'unauthorized', 'нет активной сессии');
    }
    request.headers['Authorization'] = 'Bearer $t';

    http.StreamedResponse streamed;
    try {
      streamed = await _client.send(request).timeout(const Duration(seconds: 60));
    } on Exception catch (e) {
      throw ApiNetworkException(e);
    }
    final response = await http.Response.fromStream(streamed);
    final decoded = _decodeResponse(response, true);
    if (decoded is Map) return decoded.cast<String, dynamic>();
    throw ApiException(500, 'internal', 'неожиданный ответ сервера');
  }

  /// Удобные обертки для типовых вызовов.
  Future<dynamic> get(String path) => request('GET', path);

  Future<dynamic> post(String path, {Map<String, dynamic>? body}) =>
      request('POST', path, body: body);
}
