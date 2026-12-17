import 'package:flutter/material.dart';

import '../../../../domain/models/characteristic.dart';
import '../../../../domain/models/characteristic_draft.dart';

/// Результат редактирования характеристики.
typedef OnSaveDraft = void Function(CharacteristicDraft draft);

/// Шторка «Характеристика»: название, тип, шкала да/нет, вес.
/// Используется и при создании, и при редактировании.
Future<void> showCharacteristicSheet(
  BuildContext context, {
  CharacteristicDraft? initial,
  required OnSaveDraft onSave,
  String? extraActionLabel,
  void Function(CharacteristicDraft draft)? onExtraAction,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CharacteristicSheet(
      initial: initial,
      onSave: onSave,
      extraActionLabel: extraActionLabel,
      onExtraAction: onExtraAction,
    ),
  );
}

class _CharacteristicSheet extends StatefulWidget {
  const _CharacteristicSheet({
    this.initial,
    required this.onSave,
    this.extraActionLabel,
    this.onExtraAction,
  });

  final CharacteristicDraft? initial;
  final OnSaveDraft onSave;
  final String? extraActionLabel;
  final void Function(CharacteristicDraft draft)? onExtraAction;

  @override
  State<_CharacteristicSheet> createState() => _CharacteristicSheetState();
}

class _CharacteristicSheetState extends State<_CharacteristicSheet> {
  late final TextEditingController _name;
  late CharacteristicType _type;
  late InfoKind _infoKind;
  late int _scale;
  late double _weight;

  static const weightPresets = [0.5, 1.0, 1.5, 2.0, 2.5, 3.0];

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _name = TextEditingController(text: init?.name ?? '');
    _type = init?.type ?? CharacteristicType.scale5;
    _infoKind = init?.infoKind ?? InfoKind.text;
    _scale = init?.scale ?? 5;
    _weight = init?.weight ?? 1.0;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  CharacteristicDraft get _draft => CharacteristicDraft(
        name: _name.text,
        type: _type,
        infoKind: _infoKind,
        scale: _scale,
        weight: _weight,
        existingId: widget.initial?.existingId,
      );

  void _save() {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Введите название характеристики')));
      return;
    }
    widget.onSave(_draft);
    Navigator.of(context).pop();
  }

  void _runExtra() {
    if (_name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Введите название характеристики')));
      return;
    }
    widget.onExtraAction?.call(_draft);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.initial?.existingId == null
                  ? 'Новая характеристика'
                  : 'Редактирование характеристики',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Название',
                hintText: 'Например: «Расположение» или «Цена»',
              ),
            ),
            const SizedBox(height: 16),
            Text('Тип', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (type, label) in [
                  (CharacteristicType.scale5, 'Шкала 1–5'),
                  (CharacteristicType.scale10, 'Шкала 1–10'),
                  (CharacteristicType.yesNo, 'Да / Нет'),
                  (CharacteristicType.info, 'Справочное значение'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _type == type,
                    onSelected: (selected) {
                      if (!selected) return;
                      setState(() {
                        _type = type;
                        if (type == CharacteristicType.scale5) _scale = 5;
                        if (type == CharacteristicType.scale10) _scale = 10;
                        if (type == CharacteristicType.yesNo) _scale = 5;
                      });
                    },
                  ),
              ],
            ),
            if (_type == CharacteristicType.yesNo) ...[
              const SizedBox(height: 16),
              Text('Баллы для «Да / Нет»',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(
                    value: 5,
                    label: Text('Да = 5, Нет = 1'),
                  ),
                  ButtonSegment(
                    value: 10,
                    label: Text('Да = 10, Нет = 0'),
                  ),
                ],
                selected: {_scale},
                onSelectionChanged: (s) => setState(() => _scale = s.first),
              ),
            ],
            if (_type == CharacteristicType.info) ...[
              const SizedBox(height: 16),
              Text('Что за значение',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (kind, label) in [
                    (InfoKind.text, 'Текст'),
                    (InfoKind.number, 'Число'),
                    (InfoKind.price, 'Цена'),
                    (InfoKind.link, 'Ссылка'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _infoKind == kind,
                      onSelected: (selected) {
                        if (selected) setState(() => _infoKind = kind);
                      },
                    ),
                  ],
              ),
            ],
            if (_type != CharacteristicType.info) ...[
              const SizedBox(height: 16),
              Text('Вес во взвешенном среднем',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                '×0,5 — маловажно, ×3,0 — решающая характеристика',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in weightPresets)
                    ChoiceChip(
                      label: Text(
                        '×${preset.toString().replaceAll('.0', '').replaceAll('.', ',')}',
                      ),
                      selected: _weight == preset,
                      onSelected: (selected) {
                        if (selected) setState(() => _weight = preset);
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _save,
              child: const Text('Сохранить'),
            ),
            if (widget.extraActionLabel != null &&
                widget.onExtraAction != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _runExtra,
                child: Text(widget.extraActionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
