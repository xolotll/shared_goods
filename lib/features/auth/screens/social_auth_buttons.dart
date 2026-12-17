import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../domain/failures.dart';
import '../../../domain/repositories/auth_repository.dart';

/// Кнопки Google/Apple Sign-In.
///
/// Соцвход требует настроенного бэкенда (Firebase Auth / Sign in with Apple).
/// Пока бэкенд локальный, кнопки честно объясняют, как его подключить:
/// реализация сводится к одному методу [AuthRepository.signInWithSocial].
class SocialAuthButtons extends ConsumerWidget {
  const SocialAuthButtons({super.key});

  Future<void> _explain(BuildContext context, WidgetRef ref,
      SocialProvider provider) async {
    final repo = ref.read(authRepositoryProvider);
    final name = provider == SocialProvider.google ? 'Google' : 'Apple';
    try {
      await repo.signInWithSocial(provider);
    } on AppFailure catch (e) {
      if (!context.mounted) return;
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.cloud_off_outlined),
          title: Text('Вход через $name'),
          content: Text(
            '${e.message}\n\n'
            'В репозитории уже есть точка подключения: реализуйте '
            'AuthRepository.signInWithSocial ($name) поверх Firebase Auth — '
            'остальной код менять не нужно.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Понятно'),
            ),
          ],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () =>
                _explain(context, ref, SocialProvider.google),
            icon: const Text('G', style: TextStyle(fontWeight: FontWeight.w700)),
            label: const Text('Google'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _explain(context, ref, SocialProvider.apple),
            icon: const Icon(Icons.apple_rounded),
            label: const Text('Apple'),
          ),
        ),
      ],
    );
  }
}
