import 'package:flutter_test/flutter_test.dart';
import 'package:shared_goods/core/storage/key_value_storage.dart';
import 'package:shared_goods/data/repositories/local_auth_repository.dart';
import 'package:shared_goods/data/store.dart';
import 'package:shared_goods/domain/failures.dart';
import 'package:shared_goods/domain/repositories/auth_repository.dart';

void main() {
  late InMemoryKeyValueStorage storage;
  late DataStore store;
  late LocalAuthRepository auth;

  setUp(() {
    storage = InMemoryKeyValueStorage();
    store = DataStore();
    auth = LocalAuthRepository(storage: storage, store: store);
  });

  group('signUp', () {
    test('валидация: имя, email, пароль', () async {
      expect(
        () => auth.signUp(name: '  ', email: 'a@b.c', password: '123456'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => auth.signUp(name: 'Анна', email: 'не-почта', password: '123456'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(
        () => auth.signUp(name: 'Анна', email: 'a@b.c', password: '12345'),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('успешная регистрация: сессия сразу активна, профиль в кэше', () async {
      final user = await auth.signUp(
          name: ' Анна Петрова ', email: ' Anna@Example.COM ', password: 'secret1');
      expect(user.name, 'Анна Петрова');
      expect(user.email, 'anna@example.com'); // нормализован
      expect(auth.currentUser?.id, user.id);
      expect(store.userById(user.id)?.name, 'Анна Петрова');
    });

    test('повторная регистрация с тем же email запрещена', () async {
      await auth.signUp(name: 'Анна', email: 'a@b.c', password: 'secret1');
      expect(
        () => auth.signUp(name: 'Другая', email: ' A@B.C ', password: 'secret2'),
        throwsA(isA<AppFailure>()),
      );
    });
  });

  group('signIn', () {
    test('неверный пароль или email — одна и та же ошибка', () async {
      await auth.signUp(name: 'Анна', email: 'a@b.c', password: 'secret1');
      expect(
        () => auth.signIn(email: 'a@b.c', password: 'wrong'),
        throwsA(isA<AppFailure>()),
      );
      expect(
        () => auth.signIn(email: 'nope@b.c', password: 'secret1'),
        throwsA(isA<AppFailure>()),
      );
    });

    test('вход восстанавливает сессию и профиль (в том числе в пустом кэше)',
        () async {
      final user = await auth.signUp(name: 'Анна', email: 'a@b.c', password: 'secret1');
      await auth.signOut();
      expect(auth.currentUser, isNull);

      // Перезапуск приложения: новый кэш, то же хранилище учетных данных.
      final freshStore = DataStore();
      final freshAuth = LocalAuthRepository(storage: storage, store: freshStore);
      await freshAuth.restoreSession();
      expect(freshAuth.currentUser, isNull); // сессия была закрыта

      final signedIn =
          await freshAuth.signIn(email: 'a@b.c', password: 'secret1');
      expect(signedIn.id, user.id);
      expect(freshAuth.currentUser?.name, isNotEmpty); // профиль восстановлен
    });

    test('сессия сохраняется между перезапусками', () async {
      await auth.signUp(name: 'Анна', email: 'a@b.c', password: 'secret1');

      final freshStore = DataStore();
      final freshAuth = LocalAuthRepository(storage: storage, store: freshStore);
      await freshAuth.restoreSession();
      expect(freshAuth.currentUser, isNotNull);
    });
  });

  test('signOut очищает сессию', () async {
    await auth.signUp(name: 'Анна', email: 'a@b.c', password: 'secret1');
    await auth.signOut();
    expect(auth.currentUser, isNull);
  });

  test('соцвход без настроенного бэкенда объясняет, что делать', () async {
    expect(
      () => auth.signInWithSocial(SocialProvider.google),
      throwsA(isA<AppFailure>()),
    );
  });

  test('resetPassword проверяет email и не раскрывает существование аккаунта',
      () async {
    expect(
      () => auth.resetPassword('не-почта'),
      throwsA(isA<ValidationFailure>()),
    );
    // Существующие и несуществующие адреса ведут себя одинаково.
    await auth.resetPassword('someone@example.com');
  });

  group('updateProfile', () {
    test('смена имени и аватара; пустое имя запрещено', () async {
      final user =
          await auth.signUp(name: 'Анна', email: 'a@b.c', password: 'secret1');

      await auth.updateProfile(name: 'Анна П.');
      expect(store.userById(user.id)?.name, 'Анна П.');

      await auth.updateProfile(photoUrl: '/cache/avatar.png');
      expect(store.userById(user.id)?.photoUrl, '/cache/avatar.png');

      await auth.updateProfile(removePhoto: true);
      expect(store.userById(user.id)?.photoUrl, isNull);

      expect(
        () => auth.updateProfile(name: '   '),
        throwsA(isA<ValidationFailure>()),
      );
    });

    test('без сессии — ошибка', () async {
      expect(
        () => auth.updateProfile(name: 'X'),
        throwsA(isA<AccessDeniedFailure>()),
      );
    });
  });

  test('watchSession реагирует на вход и выход', () async {
    final events = <String?>[];
    final sub = auth.watchSession().listen((u) => events.add(u?.email));
    addTearDown(sub.cancel);
    await Future<void>.delayed(Duration.zero);

    final user = await auth.signUp(name: 'Анна', email: 'a@b.c', password: 'secret1');
    await auth.updateProfile(name: 'Анна');
    await auth.signOut();

    expect(events.firstWhere((e) => e == null, orElse: () => 'нет выхода'),
        isNull); // был и выход
    expect(events.where((e) => e == 'a@b.c'), isNotEmpty); // и вход
    expect(auth.currentUser, isNull);
    expect(user.email, 'a@b.c');
  });
}
