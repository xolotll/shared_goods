import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'screens/login_screen.dart';
import 'providers.dart';
import '../groups/screens/groups_screen.dart';

/// Роутинг по сессии: не вошли -> логин, вошли -> список групп.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: session.maybeWhen(
        data: (user) => user == null
            ? const LoginScreen(key: ValueKey('auth'))
            : GroupsScreen(key: ValueKey('groups-${user.id}')),
        orElse: () => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      ),
    );
  }
}
