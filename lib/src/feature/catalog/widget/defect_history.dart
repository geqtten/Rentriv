import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/widgets.dart';
import '../data/catalog_repository.dart';
import '../model/equipment_defect.dart';

class DefectHistory extends StatefulWidget {
  const DefectHistory({
    super.key,
    required this.equipmentId,
    required this.repository,
    required this.canManage,
  });

  final String equipmentId;
  final CatalogRepository repository;
  final bool canManage;

  @override
  State<DefectHistory> createState() => _DefectHistoryState();
}

class _DefectHistoryState extends State<DefectHistory> {
  final _defects = <EquipmentDefect>[];
  bool _busy = false, _more = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final page = await widget.repository.defects(
        widget.equipmentId,
        append ? _defects.length : 0,
      );
      if (!mounted) return;
      setState(() {
        if (!append) _defects.clear();
        _defects.addAll(page);
        _more = page.length == 50;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final saved = await openSheet<bool>(
      context,
      _DefectEditor(equipmentId: widget.equipmentId, repository: widget.repository),
    );
    if (mounted && saved == true) await _load();
  }

  Future<void> _update(EquipmentDefect defect, RepairStatus status) async {
    setState(() => _busy = true);
    try {
      await widget.repository.updateRepair(widget.equipmentId, defect.id, status);
      if (!mounted) return;
      setState(() => _busy = false);
      await _load();
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      message(context, error);
    }
  }

  Future<void> _photo(EquipmentDefect defect, int index) async {
    final photo = widget.repository.defectPhoto(widget.equipmentId, defect.id, index);
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: FutureBuilder(
          future: photo,
          builder: (context, snapshot) {
            if (snapshot.data case final bytes?) {
              return InteractiveViewer(child: Image.memory(bytes));
            }
            if (snapshot.hasError) return Notice(snapshot.error.toString(), danger: true);
            return const SizedBox(height: 160, child: Center(child: CircularProgressIndicator()));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Журнал повреждений')),
    body: PageBody(
      onRefresh: _load,
      children: [
        FilledButton.icon(
          onPressed: _busy ? null : _add,
          icon: const Icon(Icons.add),
          label: const Text('Зафиксировать повреждение'),
        ),
        const SizedBox(height: 12),
        if (_error != null) ...[
          Notice(_error!, danger: true),
          TextButton(onPressed: _load, child: const Text('Повторить')),
        ],
        if (_defects.isEmpty && _error == null && !_busy)
          const Empty('Повреждения не зарегистрированы', Icons.build_outlined),
        for (final defect in _defects) ...[
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(defect.description, style: Theme.of(context).textTheme.titleMedium),
                if (defect.angle.isNotEmpty) Text(defect.angle),
                Text('Обнаружено · ${dateLabel(defect.detectedAt, withTime: true)}'),
                Text(defect.status.label),
                if (defect.repairedAt case final date?)
                  Text('Ремонт завершён · ${dateLabel(date, withTime: true)}'),
                Wrap(
                  spacing: 4,
                  children: [
                    for (var index = 0; index < defect.photoCount; index++)
                      TextButton.icon(
                        onPressed: () => _photo(defect, index),
                        icon: const Icon(Icons.photo_outlined),
                        label: Text('Фото ${index + 1}'),
                      ),
                    if (defect.inspectionId case final id?)
                      TextButton(
                        onPressed: () => context.push('/inspections/$id'),
                        child: const Text('Открыть осмотр'),
                      ),
                  ],
                ),
                if (widget.canManage && defect.status != RepairStatus.repaired)
                  Wrap(
                    spacing: 8,
                    children: [
                      if (defect.status == RepairStatus.open)
                        OutlinedButton(
                          onPressed: _busy ? null : () => _update(defect, RepairStatus.inRepair),
                          child: const Text('Начать ремонт'),
                        ),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _update(defect, RepairStatus.repaired),
                        child: const Text('Отметить устранённым'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (_busy) const Center(child: CircularProgressIndicator()),
        if (_more && !_busy)
          OutlinedButton(onPressed: () => _load(append: true), child: const Text('Показать ещё')),
      ],
    ),
  );
}

class _DefectEditor extends StatefulWidget {
  const _DefectEditor({required this.equipmentId, required this.repository});
  final String equipmentId;
  final CatalogRepository repository;

  @override
  State<_DefectEditor> createState() => _DefectEditorState();
}

class _DefectEditorState extends State<_DefectEditor> {
  final _description = TextEditingController();
  final _angle = TextEditingController();
  final _photos = <Uint8List>[];
  final _key = const Uuid().v4();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _description.dispose();
    _angle.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Сделать снимок'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Выбрать из галереи'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    await _run(() async {
      final shot = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 85,
        requestFullMetadata: false,
      );
      final bytes = await shot?.readAsBytes();
      if (!mounted || bytes == null) return;
      final total = _photos.fold<int>(bytes.length, (size, photo) => size + photo.length);
      if (total > 8 * 1024 * 1024) {
        throw const FormatException('Суммарный размер фото должен быть до 8 МБ.');
      }
      setState(() => _photos.add(bytes));
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _suggest() => _run(() async {
    final suggestion = await widget.repository.suggestDefect(_photos.first);
    if (!mounted) return;
    if (suggestion.isEmpty) {
      throw const FormatException('По этому снимку не удалось описать повреждение.');
    }
    _description.text = suggestion;
  });

  Future<void> _save() => _run(() async {
    await widget.repository.addDefect(
      widget.equipmentId,
      _description.text.trim(),
      _angle.text.trim(),
      _photos,
      _key,
    );
    if (mounted) Navigator.pop(context, true);
  });

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Text('Зафиксировать повреждение', style: Theme.of(context).textTheme.headlineSmall),
      const SizedBox(height: 12),
      TextField(
        controller: _description,
        enabled: !_busy,
        onChanged: (_) => setState(() {}),
        minLines: 2,
        maxLines: 5,
        maxLength: 2000,
        decoration: const InputDecoration(labelText: 'Описание'),
      ),
      TextField(
        controller: _angle,
        enabled: !_busy,
        maxLength: 200,
        decoration: const InputDecoration(labelText: 'Место повреждения'),
      ),
      for (final (index, photo) in _photos.indexed)
        ListTile(
          leading: Image.memory(photo, width: 56, height: 48, fit: BoxFit.cover),
          title: Text('Фото ${index + 1}'),
          trailing: IconButton(
            tooltip: 'Убрать фото',
            icon: const Icon(Icons.close),
            onPressed: _busy ? null : () => setState(() => _photos.removeAt(index)),
          ),
        ),
      if (_photos.length < 5)
        OutlinedButton.icon(
          onPressed: _busy ? null : _addPhoto,
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('Добавить фото'),
        ),
      if (_photos.isNotEmpty)
        TextButton.icon(
          onPressed: _busy || _description.text.trim().isNotEmpty ? null : _suggest,
          icon: const Icon(Icons.auto_awesome_outlined),
          label: const Text('Предложить описание по первому фото'),
        ),
      if (_error != null) Notice(_error!, danger: true),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: _busy || _description.text.trim().isEmpty ? null : _save,
        child: Text(_busy ? 'Выполняется…' : 'Сохранить повреждение'),
      ),
    ],
  );
}
