import 'blob_storage.dart';

/// Платформы без IndexedDB (мобильные/десктопные сборки): фото там
/// хранятся обычными файлами, blob-хранилище не используется. Если
/// ссылка blob:// попала на устройство через синхронизацию — картинка
/// корректно деградирует в placeholder.
BlobStorage createPlatformBlobStorage() => EmptyBlobStorage();
