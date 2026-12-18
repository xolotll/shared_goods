import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/app_config.dart';
import '../data/repositories/local_auth_repository.dart';
import '../data/repositories/local_catalog_repository.dart';
import '../data/repositories/local_comment_repository.dart';
import '../data/repositories/local_group_repository.dart';
import '../data/repositories/local_product_repository.dart';
import '../data/repositories/local_rating_repository.dart';
import '../data/repositories/remote_auth_repository.dart';
import '../data/repositories/remote_group_repository.dart';
import '../data/api/api_client.dart';
import '../data/api/api_remote_data_source.dart';
import '../data/api/photo_uploader.dart';
import '../data/store.dart';
import '../data/sync/local_remote_data_source.dart';
import '../data/sync/outbox_queue.dart';
import '../data/sync/sync_service.dart';
import '../domain/repositories/auth_repository.dart';
import '../domain/repositories/catalog_repository.dart';
import '../domain/repositories/comment_repository.dart';
import '../domain/repositories/group_repository.dart';
import '../domain/repositories/product_repository.dart';
import '../domain/repositories/rating_repository.dart';
import '../domain/sync/remote_data_source.dart';
import '../features/groups/invite_links.dart' show webBaseUrlOf;
import 'storage/key_value_storage.dart';
import 'ui/theme.dart';

/// Хранилище «ключ-строка»: SharedPreferences в приложении,
/// in-memory в тестах. Переопределяется в main().
final storageProvider = Provider<KeyValueStorage>((ref) {
  throw UnimplementedError(
    'storageProvider должен быть переопределен в main()',
  );
});

/// Ключ сохраненного адреса сервера (настройка «Сервер» в профиле).
const String kServerUrlKey = 'server_url';

/// Эффективный адрес API: сохраненный на устройстве (профиль →
/// «Сервер») или зашитый при сборке. Хранение различает три состояния:
/// ключа нет — адрес из сборки; пустая строка — принудительный
/// демо-режим; непустая строка — конкретный сервер.
final apiBaseUrlProvider = StateProvider<String>((ref) {
  final stored = ref.watch(storageProvider).read(kServerUrlKey);
  return stored == null ? AppConfig.apiBaseUrl : AppConfig.normalize(stored);
});

/// Работаем с реальным бэкендом (по текущему адресу)?
bool useBackendOf(Ref ref) => ref.watch(apiBaseUrlProvider).isNotEmpty;

/// Ключ сохраненного основного цвета (настройка «Оформление» в профиле).
const String kThemeSeedColorKey = 'theme_seed_color_v1';

/// Основной цвет приложения: ARGB выбранного пресета. Не задан —
/// стандартный индиго ([AppTheme.defaultSeed]). Подключается в
/// MaterialApp (app.dart); смена значения перекрашивает всё приложение.
final themeSeedProvider = StateProvider<int>((ref) {
  final stored = ref.watch(storageProvider).read(kThemeSeedColorKey);
  final parsed = stored == null || stored.isEmpty ? null : int.tryParse(stored);
  return parsed ?? AppTheme.defaultSeed.toARGB32();
});

/// Применение основного цвета (настройка «Оформление» в профиле):
/// сохраняет в хранилище и перестраивает тему.
final setThemeSeedColorProvider = Provider<Future<void> Function(int argb)>((
  ref,
) {
  return (int argb) async {
    await ref.read(storageProvider).write(kThemeSeedColorKey, '$argb');
    ref.read(themeSeedProvider.notifier).state = argb;
  };
});

/// Применение нового адреса сервера (настройка «Сервер» в профиле):
/// сохраняет в хранилище и перестраивает зависимые провайдеры.
///
/// Пустая строка — принудительный демо-режим. Значение, совпавшее
/// с адресом сборки, очищает сохраненное (не храним лишнего).
/// Очередь несинхронизированных изменений сбрасывается: операции
/// адресованы старому серверу, который их либо не примет, либо это
/// чужие для него данные.
final setApiBaseUrlProvider = Provider<Future<void> Function(String)>((ref) {
  return (String rawUrl) async {
    final url = AppConfig.normalize(rawUrl);
    final storage = ref.read(storageProvider);
    if (url == AppConfig.apiBaseUrl) {
      await storage.remove(kServerUrlKey);
    } else {
      await storage.write(kServerUrlKey, url);
    }
    await ref.read(outboxProvider).clear();
    ref.read(apiBaseUrlProvider.notifier).state = url;
  };
});

/// Локальный кэш всех данных (offline-first).
final storeProvider = Provider<DataStore>((ref) {
  final store = DataStore();
  ref.onDispose(store.dispose);
  return store;
});

/// HTTP-клиент Go-бэкенда. Создается всегда, используется —
/// только когда адрес сервера непуст (иначе не отправляет запросов).
final apiClientProvider = Provider<ApiClient>((ref) {
  final client = ApiClient(
    baseUrl: ref.watch(apiBaseUrlProvider),
    storage: ref.watch(storageProvider),
  );
  ref.onDispose(client.dispose);
  return client;
});

/// Загрузчик фото на бэкенд (используется в продуктовых формах/профиле).
final photoUploaderProvider = Provider<PhotoUploader>((ref) {
  return PhotoUploader(client: ref.watch(apiClientProvider));
});

/// Базовый адрес web-версии приложения — от него строятся
/// ссылки-приглашения (см. features/groups/invite_links.dart).
///
/// В браузере — адрес текущей страницы: приложение может быть развернуто
/// где угодно (GitHub Pages, свой домен, localhost), и ссылка всегда
/// ведет на ЭТУ развернутую версию. В мобильном приложении — адрес из
/// сборки (по умолчанию GitHub Pages этого репозитория).
final inviteWebBaseUrlProvider = Provider<String>((ref) {
  if (kIsWeb) {
    return webBaseUrlOf(Uri.base);
  }
  return AppConfig.webAppUrl;
});

/// «Облако»: с настроенным адресом сервера — Go-бэкенд,
/// без него — локальный файловый «бэкенд» (демо-режим).
final remoteDataSourceProvider = Provider<RemoteDataSource>((ref) {
  if (useBackendOf(ref)) {
    return ApiRemoteDataSource(client: ref.watch(apiClientProvider));
  }
  return LocalRemoteDataSource(
    storage: ref.watch(storageProvider),
    latency: const Duration(milliseconds: 120),
  );
});

/// Оффлайн-очередь изменений.
final outboxProvider = Provider<OutboxQueue>((ref) {
  return OutboxQueue(storage: ref.watch(storageProvider));
});

/// Сервис синхронизации кэша и «облака».
final syncServiceProvider = Provider<SyncService>((ref) {
  final service = SyncService(
    remote: ref.watch(remoteDataSourceProvider),
    store: ref.watch(storeProvider),
    outbox: ref.watch(outboxProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});

/// Статус синхронизации (индикатор облака в UI).
final syncStatusProvider = StreamProvider<SyncStatus>(
  (ref) => ref.watch(syncServiceProvider).status,
);

// --- Репозитории (единственные точки доступа UI к данным) ---

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final store = ref.watch(storeProvider);
  if (useBackendOf(ref)) {
    final client = ref.watch(apiClientProvider);
    final repo = RemoteAuthRepository(
      client: client,
      storage: ref.watch(storageProvider),
      store: store,
      // Вход другого пользователя: его офлайн-очередь выбрасывается
      // (сервер отклонил бы эти операции от чужого имени).
      onAccountSwitch: () async {
        await ref.read(outboxProvider).clear();
      },
      // Успешный вход: очередь + свежий снимок аккаунта (кэш мог держать
      // данные предыдущего пользователя или пустоту после 401).
      onSessionStarted: () => ref.read(syncServiceProvider).refresh(),
    );
    // 401 от любого вызова API = сессия истекла: сбрасываем и уходим на логин.
    client.onUnauthorized = repo.handleUnauthorized;
    return repo;
  }
  return LocalAuthRepository(storage: ref.watch(storageProvider), store: store);
});

final groupRepositoryProvider = Provider<GroupRepository>((ref) {
  final store = ref.watch(storeProvider);
  if (useBackendOf(ref)) {
    return RemoteGroupRepository(
      store: store,
      client: ref.watch(apiClientProvider),
      // После входа в группу — полный re-pull данных.
      onJoined: () => ref.read(syncServiceProvider).refresh(),
    );
  }
  return LocalGroupRepository(store: store);
});

final catalogRepositoryProvider = Provider<CatalogRepository>((ref) {
  return LocalCatalogRepository(store: ref.watch(storeProvider));
});

final productRepositoryProvider = Provider<ProductRepository>((ref) {
  return LocalProductRepository(
    store: ref.watch(storeProvider),
    // CatalogRepository реализует CatalogApi.
    catalog: ref.watch(catalogRepositoryProvider),
  );
});

final ratingRepositoryProvider = Provider<RatingRepository>((ref) {
  return LocalRatingRepository(store: ref.watch(storeProvider));
});

final commentRepositoryProvider = Provider<CommentRepository>((ref) {
  return LocalCommentRepository(store: ref.watch(storeProvider));
});

/// Инициализация: восстановление данных с бэкенда + сессии.
///
/// Синхронизация не должна блокировать запуск: приложение offline-first,
/// очередь изменений доработает позже (данные уже в UI и в outbox).
final bootstrapProvider = FutureProvider<void>((ref) async {
  final auth = ref.watch(authRepositoryProvider);
  await auth.restoreSession();
  try {
    await ref.watch(syncServiceProvider).bootstrap();
  } catch (e) {
    debugPrint('bootstrap: синхронизация при старте не удалась: $e');
  }
});
