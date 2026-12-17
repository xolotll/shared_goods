import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/app_providers.dart';
import 'core/storage/key_value_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();

  final container = ProviderContainer(
    overrides: [
      storageProvider.overrideWithValue(PreferencesKeyValueStorage(prefs)),
    ],
  );

  // Загружаем данные с «бэкенда» и восстанавливаем сессию до отрисовки UI.
  await container.read(bootstrapProvider.future);

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const SharedGoodsApp(),
    ),
  );
}
