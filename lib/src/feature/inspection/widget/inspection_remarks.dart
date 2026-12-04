import 'dart:async';

import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/widgets.dart';

class InspectionRemarks extends StatefulWidget {
  const InspectionRemarks({
    super.key,
    required this.notes,
    required this.revision,
    required this.enabled,
    required this.onChanged,
  });

  final String notes;
  final int revision;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  State<InspectionRemarks> createState() => _InspectionRemarksState();
}

class _InspectionRemarksState extends State<InspectionRemarks> {
  late final _notes = TextEditingController(text: widget.notes);

  @override
  void didUpdateWidget(covariant InspectionRemarks oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision && _notes.text != widget.notes) {
      _notes.text = widget.notes;
    }
  }

  Future<void> _dictate() async {
    final text = await openSheet<String>(context, const _DictationSheet());
    if (!mounted || !widget.enabled || text == null) return;
    final combined = [_notes.text.trimRight(), text].where((part) => part.isNotEmpty).join('\n\n');
    _notes.value = TextEditingValue(
      text: combined,
      selection: TextSelection.collapsed(offset: combined.length),
    );
    widget.onChanged(combined);
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _notes,
    enabled: widget.enabled,
    minLines: 1,
    maxLines: 5,
    onChanged: widget.onChanged,
    decoration: InputDecoration(
      labelText: 'Комментарий сотрудника',
      alignLabelWithHint: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      suffixIcon: IconButton(
        tooltip: 'Продиктовать замечание',
        icon: const Icon(Icons.mic_none),
        onPressed: widget.enabled ? _dictate : null,
      ),
    ),
  );
}

class _DictationSheet extends StatefulWidget {
  const _DictationSheet();

  @override
  State<_DictationSheet> createState() => _DictationSheetState();
}

class _DictationSheetState extends State<_DictationSheet> {
  final _speech = SpeechToText();
  final _text = TextEditingController();
  Timer? _monitor;
  bool _starting = false;
  String? _error;

  Future<void> _toggle() async {
    if (_speech.isListening) {
      await _speech.stop();
      if (mounted) setState(() {});
      return;
    }
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      if (!await _speech.initialize()) {
        if (mounted) {
          setState(() => _error = 'Диктовка недоступна. Проверьте разрешение на микрофон.');
        }
        return;
      }
      final locales = await _speech.locales();
      if (!mounted) return;
      final locale = locales
          .where((item) => item.localeId.toLowerCase().startsWith('ru'))
          .firstOrNull;
      if (locale == null) {
        setState(() => _error = 'В настройках распознавания речи недоступен русский язык.');
        return;
      }
      final existing = _text.text.trimRight();
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: locale.localeId,
          listenMode: ListenMode.dictation,
          cancelOnError: true,
          listenFor: const Duration(seconds: 45),
          pauseFor: const Duration(seconds: 5),
        ),
        onResult: (result) {
          if (!mounted || result.recognizedWords.trim().isEmpty) return;
          final value = [
            existing,
            result.recognizedWords,
          ].where((part) => part.isNotEmpty).join(' ');
          _text.value = TextEditingValue(
            text: value,
            selection: TextSelection.collapsed(offset: value.length),
          );
          setState(() {});
        },
      );
      if (!mounted) {
        await _speech.cancel();
        return;
      }
      _monitor?.cancel();
      _monitor = Timer.periodic(const Duration(milliseconds: 400), (timer) {
        if (_speech.isListening) return;
        timer.cancel();
        if (mounted) setState(() {});
      });
    } on Object {
      if (mounted) setState(() => _error = 'Не удалось начать запись. Попробуйте ещё раз.');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  void dispose() {
    _monitor?.cancel();
    if (_speech.isListening) unawaited(_speech.cancel());
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Text('Диктовка замечания', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 12),
      TextField(
        controller: _text,
        minLines: 2,
        maxLines: 4,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: 'Текст замечания'),
      ),
      if (_error != null) Notice(_error!, danger: true),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _starting ? null : _toggle,
        icon: Icon(_speech.isListening ? Icons.stop_circle_outlined : Icons.mic_none),
        label: Text(_speech.isListening ? 'Остановить запись' : 'Начать запись'),
      ),
      FilledButton(
        onPressed: _text.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _text.text.trim()),
        child: const Text('Добавить к замечаниям'),
      ),
    ],
  );
}
