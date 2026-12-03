import 'package:flutter/material.dart';

import '../data/json.dart';
import 'theme.dart';
import 'widgets.dart';

typedef FieldSpec = ({String key, String label, String? initial, int lines});

FieldSpec field(String key, String label, {String? initial, int lines = 1}) =>
    (key: key, label: label, initial: initial, lines: lines);

Future<T?> openSheet<T>(BuildContext context, Widget child) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: canvas,
  builder: (context) => Padding(
    padding: EdgeInsets.only(
      bottom: MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: FractionallySizedBox(heightFactor: .93, child: child),
  ),
);

Future<Json?> formSheet(
  BuildContext context, {
  required String title,
  required List<FieldSpec> inputs,
  required Future<Json> Function(Json) save,
  String action = 'Сохранить',
  String? description,
}) => openSheet<Json>(
  context,
  _FormSheet(
    title: title,
    inputs: inputs,
    save: save,
    action: action,
    description: description,
  ),
);

class _FormSheet extends StatefulWidget {
  const _FormSheet({
    required this.title,
    required this.inputs,
    required this.save,
    required this.action,
    this.description,
  });
  final String title;
  final List<FieldSpec> inputs;
  final Future<Json> Function(Json) save;
  final String action;
  final String? description;

  @override
  State<_FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<_FormSheet> {
  late final controls = {
    for (final input in widget.inputs) input.key: TextEditingController(text: input.initial),
  };
  bool busy = false;
  String? error;

  @override
  void dispose() {
    for (final controller in controls.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    setState(() {
      error = null;
      busy = true;
    });
    try {
      final result = await widget.save(
        controls.map(
          (key, controller) => MapEntry(key, controller.text.trim()),
        ),
      );
      if (mounted) Navigator.pop(context, result);
    } catch (failure) {
      if (mounted) setState(() => error = failure.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Text(widget.title, style: Theme.of(context).textTheme.headlineMedium),
      if (widget.description != null) ...[
        const SizedBox(height: 8),
        Text(widget.description!, style: const TextStyle(color: muted)),
      ],
      const SizedBox(height: 18),
      for (final input in widget.inputs) ...[
        TextField(
          controller: controls[input.key],
          enabled: !busy,
          minLines: input.lines,
          maxLines: input.lines + 2,
          decoration: InputDecoration(
            labelText: input.label,
            alignLabelWithHint: input.lines > 1,
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (error != null) ...[
        Notice(error!, danger: true),
        const SizedBox(height: 12),
      ],
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? 'Сохраняем…' : widget.action),
      ),
    ],
  );
}

List<String> splitLabels(Object? value) => (value as String? ?? '')
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toList();
