import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_providers.dart';
import '../../../core/ui/feedback.dart';
import '../../../domain/failures.dart';
import '../../auth/providers.dart';
import 'group_screen.dart';

/// Боттом-шит «Создать группу».
Future<void> showCreateGroupSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _CreateGroupSheet(),
  );
}

/// Боттом-шит «Войти по коду приглашения».
///
/// [initialCode] — предзаполненный код (из ссылки-приглашения).
Future<void> showJoinGroupSheet(BuildContext context, {String? initialCode}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _JoinGroupSheet(initialCode: initialCode),
  );
}

class _CreateGroupSheet extends ConsumerStatefulWidget {
  const _CreateGroupSheet();

  @override
  ConsumerState<_CreateGroupSheet> createState() => _CreateGroupSheetState();
}

class _CreateGroupSheetState extends ConsumerState<_CreateGroupSheet> {
  final _name = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final user = ref.read(sessionProvider).value!;
      final group = await ref.read(groupRepositoryProvider).createGroup(
            ownerId: user.id,
            name: _name.text,
          );
      if (mounted) {
        Navigator.of(context).pop();
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => GroupScreen(groupId: group.id),
        ));
      }
    } on AppFailure catch (e) {
      if (mounted) showErrorSnackBar(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Новая группа',
              style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Например: «Квартира», «Ремонт», «Гаджеты»...',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Название группы',
              prefixIcon: Icon(Icons.flag_outlined),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: const Icon(Icons.add_circle_outline),
            label: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Text('Создать'),
          ),
        ],
      ),
    );
  }
}

class _JoinGroupSheet extends ConsumerStatefulWidget {
  const _JoinGroupSheet({this.initialCode});

  final String? initialCode;

  @override
  ConsumerState<_JoinGroupSheet> createState() => _JoinGroupSheetState();
}

class _JoinGroupSheetState extends ConsumerState<_JoinGroupSheet> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialCode != null) _code.text = widget.initialCode!;
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final user = ref.read(sessionProvider).value;
    if (user == null) return;
    setState(() => _busy = true);
    try {
      final result = await ref.read(groupRepositoryProvider).joinByCode(
            userId: user.id,
            code: _code.text,
          );
      if (mounted) {
        Navigator.of(context).pop();
        if (result.alreadyMember) {
          showErrorSnackBar(
              context, 'Вы уже участник группы «${result.group.name}»');
        }
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => GroupScreen(groupId: result.group.id),
        ));
      }
    } on AppFailure catch (e) {
      if (mounted) showErrorSnackBar(context, _explainFailure(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// В демо-режиме каждое устройство — изолированный «сервер»: код,
  /// созданный на другом устройстве, здесь физически не существует.
  /// Поясняем это, иначе «не найдена» выглядит как поломка.
  String _explainFailure(AppFailure e) {
    final isDemo = ref.read(apiBaseUrlProvider).isEmpty;
    if (isDemo && e.message.contains('не найдена')) {
      return '${e.message}. В демо-режиме данные не синхронизируются '
          'между устройствами: подключите сервер (Профиль → «Сервер») '
          'или введите код там, где группа создана.';
    }
    return e.message;
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Войти в группу', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Введите код приглашения (например, AB2C-D9EF) — его покажет '
            'владелец группы на вкладке «Участники».',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _code,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9-]')),
              LengthLimitingTextInputFormatter(20),
            ],
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(
              labelText: 'Код приглашения',
              prefixIcon: Icon(Icons.vpn_key_outlined),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _busy ? null : _submit,
            icon: const Icon(Icons.login_rounded),
            label: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Text('Присоединиться'),
          ),
        ],
      ),
    );
  }
}
