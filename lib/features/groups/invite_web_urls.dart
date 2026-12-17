/// Очистка адреса страницы браузера от параметра `?invite=` после
/// того, как приглашение обработано — иначе каждая перезагрузка
/// страницы заново открывала бы шит входа в группу.
library;

export 'invite_web_urls_stub.dart' if (dart.library.html) 'invite_web_urls_web.dart';
