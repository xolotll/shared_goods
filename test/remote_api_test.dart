import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:shared_goods/core/storage/key_value_storage.dart';
import 'package:shared_goods/data/api/api_client.dart';
import 'package:shared_goods/data/api/api_remote_data_source.dart';
import 'package:shared_goods/data/repositories/remote_auth_repository.dart';
import 'package:shared_goods/data/repositories/remote_group_repository.dart';
import 'package:shared_goods/data/store.dart';
import 'package:shared_goods/domain/failures.dart';
import 'package:shared_goods/domain/sync/sync_models.dart';

http.Response jsonResponse(int status, [Object? body]) => http.Response(
      body == null ? '' : jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

void main() {
  group('ApiClient', () {
    test('ставит Bearer-токен и парсит ответ', () async {
      final storage = InMemoryKeyValueStorage();
      await storage.write('api_token_v1', 'tok-123');
      String? authHeader;
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async {
          authHeader = request.headers['Authorization'];
          return jsonResponse(200, {'ok': true});
        }),
      );
      final data = await client.get('/v1/health');
      expect(authHeader, 'Bearer tok-123');
      expect(data, {'ok': true});
    });

    test('401 дергает onUnauthorized и кидает ApiException', () async {
      final storage = InMemoryKeyValueStorage();
      await storage.write('api_token_v1', 'expired');
      var calls = 0;
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async {
          calls++;
          return jsonResponse(401, {
            'error': {'code': 'unauthorized', 'message': 'nope'},
          });
        }),
      );
      var unauthorized = 0;
      client.onUnauthorized = () => unauthorized++;
      await expectLater(
        client.get('/v1/sync'),
        throwsA(isA<ApiException>()),
      );
      // Несколько запросов с 401 — колбэк один раз (сессия уже сброшена).
      await expectLater(
        client.get('/v1/sync'),
        throwsA(isA<ApiException>()),
      );
      expect(unauthorized, 1);
      expect(calls, 2);
    });

    test('ошибки сервера превращаются в ApiException с кодом', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          return jsonResponse(409, {
            'error': {'code': 'email_taken', 'message': 'taken'},
          });
        }),
      );
      await client.setToken('tok'); // авторизованный запрос
      try {
        await client.post('/x');
        fail('ожидалось исключение');
      } on ApiException catch (e) {
        expect(e.statusCode, 409);
        expect(e.code, 'email_taken');
      }
    });

    test('сетевые сбои — ApiNetworkException', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          throw Exception('no network');
        }),
      );
      await client.setToken('tok'); // авторизованный запрос
      await expectLater(
        client.get('/v1/sync'),
        throwsA(isA<ApiNetworkException>()),
      );
    });
  });

  group('ApiRemoteDataSource', () {
    test('loadAll парсит снимок сервера', () async {
      final storage = InMemoryKeyValueStorage();
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async {
          return jsonResponse(200, {
            'users': [
              {
                'id': 'u1',
                'email': 'a@x.com',
                'name': 'А',
                'photoUrl': null,
                'createdAt': '2026-01-01T10:00:00.000',
                'updatedAt': '2026-01-01T10:00:00.000',
              }
            ],
            'groups': [],
            'categories': [],
            'characteristics': [],
            'products': [],
            'ratings': [],
            'comments': [],
          });
        }),
      );
      await client.setToken('tok'); // снимок — авторизованный запрос
      final snap = await ApiRemoteDataSource(client: client).loadAll();
      expect(snap.users.single.id, 'u1');
      expect(snap.groups, isEmpty);
    });

    test('loadAll без сети -> исключение (кэш не будет затерт)',
        () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          throw Exception('offline');
        }),
      );
      await client.setToken('tok'); // авторизованный запрос без сети
      await expectLater(
        ApiRemoteDataSource(client: client).loadAll(),
        throwsA(isA<ApiNetworkException>()),
      );
    });

    test('applyOps: временный сбой -> исключение (очередь повторит)',
        () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          return jsonResponse(503, {
            'error': {'code': 'internal', 'message': 'later'},
          });
        }),
      );
      await client.setToken('tok'); // авторизованный запрос
      final op = ChangeOp(
        type: EntityType.group,
        entityId: 'g1',
        deleted: false,
        payload: const {},
        updatedAt: DateTime.now(),
      );
      await expectLater(
        ApiRemoteDataSource(client: client).applyOps([op]),
        throwsA(isA<ApiException>()),
      );
    });

    test('applyOps: 401 -> исключение (очередь ждет повторного входа)',
        () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          return jsonResponse(401, {
            'error': {'code': 'unauthorized', 'message': 'expired'},
          });
        }),
      );
      await client.setToken('expired');
      final op = ChangeOp(
        type: EntityType.group,
        entityId: 'g1',
        deleted: false,
        payload: const {},
        updatedAt: DateTime.now(),
      );
      await expectLater(
        ApiRemoteDataSource(client: client).applyOps([op]),
        throwsA(isA<ApiException>()),
      );
    });

    test('applyOps: отклоненные сервером операции не ломают дрен', () async {
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          return jsonResponse(200, {
            'results': [
              {'index': 0, 'status': 'applied'},
              {'index': 1, 'status': 'rejected', 'code': 'forbidden'},
            ]
          });
        }),
      );
      await client.setToken('tok'); // авторизованный запрос
      final now = DateTime.now();
      final ops = [
        ChangeOp(
            type: EntityType.group,
            entityId: 'g1',
            deleted: false,
            payload: const {},
            updatedAt: now),
        ChangeOp(
            type: EntityType.rating,
            entityId: 'p|c|u',
            deleted: false,
            payload: const {},
            updatedAt: now),
      ];
      // Не бросает: дрен очистит очередь целиком.
      await ApiRemoteDataSource(client: client).applyOps(ops);
    });
  });

  group('RemoteAuthRepository', () {
    test('регистрация: токен сохранен, профиль в кэше, сессия активна',
        () async {
      final storage = InMemoryKeyValueStorage();
      final store = DataStore();
      addTearDown(store.dispose);
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async {
          expect(request.url.path, '/v1/auth/register');
          return jsonResponse(201, {
            'token': 'fresh-token',
            'user': _userJson('u1', 'Анна', 'anna@example.com'),
          });
        }),
      );
      final repo = RemoteAuthRepository(
          client: client, storage: storage, store: store);
      final user = await repo.signUp(
          name: 'Анна', email: 'Anna@example.com', password: 'secret1');
      expect(user.id, 'u1');
      expect(client.token, 'fresh-token');
      expect(repo.currentUser?.name, 'Анна');
      // Сессия реактивно видна в потоке.
      final seen = await repo.watchSession().first;
      expect(seen?.id, 'u1');
    });

    test('вход другого пользователя: очередь прежнего выброшена, снимок нового получен',
        () async {
      final storage = InMemoryKeyValueStorage();
      // На устройстве уже был пользователь u1 с несинхронизированной правкой.
      await storage.write('api_session_user_v1', 'u1');
      final outboxCleared = ValueNotifier<int>(0);
      var refreshes = 0;
      final store = DataStore();
      addTearDown(store.dispose);
      var tokenFor = '';
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async {
          if (request.url.path == '/v1/auth/login') {
            return jsonResponse(200, {
              'token': 'token-b',
              'user': _userJson('u2', 'Борис', 'boris@example.com'),
            });
          }
          // Снимок нового пользователя после входа.
          return jsonResponse(200, _emptySnapshot());
        }),
      );
      final repo = RemoteAuthRepository(
        client: client,
        storage: storage,
        store: store,
        onAccountSwitch: () async => outboxCleared.value++,
        onSessionStarted: () async => refreshes++,
      );
      tokenFor = client.token ?? '';
      await repo.signIn(email: 'boris@example.com', password: 'secret1');
      expect(outboxCleared.value, 1, reason: 'очередь прежнего аккаунта выброшена');
      expect(refreshes, 1, reason: 'после входа данные нового аккаунта подтянуты');
      expect(repo.currentUser?.id, 'u2');
      expect(tokenFor, ''); // токен обновился входом
      expect(client.token, 'token-b');
    });

    test('повторный вход того же пользователя: очередь сохранена',
        () async {
      final storage = InMemoryKeyValueStorage();
      await storage.write('api_session_user_v1', 'u1');
      var switches = 0;
      var refreshes = 0;
      final store = DataStore();
      addTearDown(store.dispose);
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async {
          if (request.url.path == '/v1/auth/login') {
            return jsonResponse(200, {
              'token': 'token-a2',
              'user': _userJson('u1', 'Анна', 'anna@example.com'),
            });
          }
          return jsonResponse(200, _emptySnapshot());
        }),
      );
      final repo = RemoteAuthRepository(
        client: client,
        storage: storage,
        store: store,
        onAccountSwitch: () async => switches++,
        onSessionStarted: () async => refreshes++,
      );
      await repo.signIn(email: 'anna@example.com', password: 'secret1');
      expect(switches, 0, reason: 'тот же пользователь — очередь не трогаем');
      expect(refreshes, 1, reason: 'свежий снимок все равно нужен');
    });

    test('регистрация занятого email -> сообщение как в демо-режиме', () async {
      final repo = _repoWithResponse((request) async {
        return jsonResponse(409, {
          'error': {'code': 'email_taken', 'message': 'taken'},
        });
      });
      await expectLater(
        repo.signUp(name: 'А', email: 'a@x.com', password: 'secret1'),
        throwsA(isA<AppFailure>()
            .having((e) => e.message, 'message',
                'Пользователь с таким email уже зарегистрирован')),
      );
    });

    test('вход с неверным паролем -> «Неверный email или пароль»', () async {
      final repo = _repoWithResponse((request) async {
        return jsonResponse(401, {
          'error': {'code': 'invalid_credentials', 'message': 'no'},
        });
      });
      await expectLater(
        repo.signIn(email: 'a@x.com', password: 'wrong'),
        throwsA(isA<AppFailure>()
            .having((e) => e.message, 'message', 'Неверный email или пароль')),
      );
    });

    test('restoreSession: 401 сбрасывает сессию', () async {
      final storage = InMemoryKeyValueStorage();
      await storage.write('api_token_v1', 'expired');
      final store = DataStore();
      addTearDown(store.dispose);
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async => jsonResponse(401)),
      );
      final repo = RemoteAuthRepository(
          client: client, storage: storage, store: store);
      await repo.restoreSession();
      expect(repo.currentUser, isNull);
      expect(client.token, isNull);
    });

    test('restoreSession: офлайн-старт восстанавливает кэшированный профиль',
        () async {
      final storage = InMemoryKeyValueStorage();
      await storage.write('api_token_v1', 'offline-token');
      await storage.write('api_session_user_v1', 'u1');
      await storage.write(
          'api_session_profile_v1', jsonEncode(_userJson('u1', 'Анна', 'a@x.com')));
      final store = DataStore();
      addTearDown(store.dispose);
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async {
          throw Exception('нет сети');
        }),
      );
      final repo = RemoteAuthRepository(
          client: client, storage: storage, store: store);
      await repo.restoreSession();
      expect(repo.currentUser?.name, 'Анна');
    });

    test('signOut: POST logout и чистая сессия', () async {
      final storage = InMemoryKeyValueStorage();
      final store = DataStore();
      addTearDown(store.dispose);
      var loggedOut = false;
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: storage,
        client: http_testing.MockClient((request) async {
          if (request.url.path == '/v1/auth/logout') {
            loggedOut = true;
            return jsonResponse(204);
          }
          fail('signOut не должен звать другие эндпоинты: ${request.url.path}');
        }),
      );
      await client.setToken('tok');
      final repo = RemoteAuthRepository(
          client: client, storage: storage, store: store);
      await repo.signOut();
      expect(loggedOut, isTrue);
      expect(client.token, isNull);
    });
  });

  group('RemoteGroupRepository.joinByCode', () {
    test('успех: группа в кэше, полный re-pull вызван', () async {
      final store = DataStore();
      addTearDown(store.dispose);
      var pulls = 0;
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          expect(request.url.path, '/v1/groups/join');
          return jsonResponse(200, {
            'group': _groupJson('g1', 'Дом', 'AB2C-D9F2'),
            'alreadyMember': false,
          });
        }),
      );
      await client.setToken('tok');
      final repo = RemoteGroupRepository(
        store: store,
        client: client,
        onJoined: () async => pulls++,
      );
      final group = await repo.joinByCode(userId: 'u1', code: 'ab2c-d9f2');
      expect(group.name, 'Дом');
      expect(store.groupById('g1')?.name, 'Дом');
      expect(pulls, 1);
    });

    test('уже участник -> как в демо-режиме, но группа все равно в кэше',
        () async {
      final store = DataStore();
      addTearDown(store.dispose);
      var pulls = 0;
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          return jsonResponse(200, {
            'group': _groupJson('g1', 'Дом', 'AB2C-D9F2'),
            'alreadyMember': true,
          });
        }),
      );
      await client.setToken('tok');
      final repo = RemoteGroupRepository(
        store: store,
        client: client,
        onJoined: () async => pulls++,
      );
      await expectLater(
        repo.joinByCode(userId: 'u1', code: 'AB2C-D9F2'),
        throwsA(isA<AppFailure>()
            .having((e) => e.message, 'message', 'Вы уже участник группы «Дом»')),
      );
      expect(store.groupById('g1'), isNotNull);
      expect(pulls, 0);
    });

    test('код не найден', () async {
      final store = DataStore();
      addTearDown(store.dispose);
      final client = ApiClient(
        baseUrl: 'https://api.example.com',
        storage: InMemoryKeyValueStorage(),
        client: http_testing.MockClient((request) async {
          return jsonResponse(404, {
            'error': {'code': 'not_found', 'message': 'no'},
          });
        }),
      );
      await client.setToken('tok');
      final repo = RemoteGroupRepository(store: store, client: client);
      await expectLater(
        repo.joinByCode(userId: 'u1', code: 'XXXX-XXXX'),
        throwsA(isA<AppFailure>()
            .having((e) => e.message, 'message', 'Группа с таким кодом не найдена')),
      );
    });
  });
}

dynamic _userJson(String id, String name, String email) => {
      'id': id,
      'email': email,
      'name': name,
      'photoUrl': null,
      'createdAt': '2026-01-01T10:00:00.000',
      'updatedAt': '2026-01-01T10:00:00.000',
    };

dynamic _groupJson(String id, String name, String code) => {
      'id': id,
      'name': name,
      'ownerId': 'u0',
      'memberIds': ['u0'],
      'inviteCode': code,
      'settings': {
        'hideOthersRatingsUntilRated': false,
        'divergenceThreshold': 3,
      },
      'createdAt': '2026-01-01T10:00:00.000',
      'updatedAt': '2026-01-01T10:00:00.000',
    };

Map<String, dynamic> _emptySnapshot() => {
      'users': [],
      'groups': [],
      'categories': [],
      'characteristics': [],
      'products': [],
      'ratings': [],
      'comments': [],
    };

RemoteAuthRepository _repoWithResponse(
    http_testing.MockClientHandler handler) {
  final storage = InMemoryKeyValueStorage();
  final store = DataStore();
  addTearDown(store.dispose);
  final client = ApiClient(
    baseUrl: 'https://api.example.com',
    storage: storage,
    client: http_testing.MockClient(handler),
  );
  return RemoteAuthRepository(client: client, storage: storage, store: store);
}
