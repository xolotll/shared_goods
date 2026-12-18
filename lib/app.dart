import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/app_providers.dart';
import 'core/ui/feedback.dart';
import 'core/ui/theme.dart';
import 'features/auth/auth_gate.dart';
import 'features/groups/invite_deep_link.dart';

class SharedGoodsApp extends ConsumerWidget {
  const SharedGoodsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Основной цвет настраивается в профиле («Оформление») и применяется
    // к светлой и темной темам сразу, без перезапуска.
    final seedColor = Color(ref.watch(themeSeedProvider));
    return MaterialApp(
      title: 'SharedGoods',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light(seedColor: seedColor),
      darkTheme: AppTheme.dark(seedColor: seedColor),
      home: const InviteLinkGate(child: RootScreen()),
    );
  }
}

/// Пока инициализация не завершена — сплэш; после — сессия или логин.
class RootScreen extends ConsumerWidget {
  const RootScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bootstrap = ref.watch(bootstrapProvider);
    return bootstrap.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: ErrorView(
          message: 'Не удалось загрузить данные: $e',
          onRetry: () => ref.invalidate(bootstrapProvider),
        ),
      ),
      data: (_) => const AuthGate(),
    );
  }
}
