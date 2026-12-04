import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../../workspace/model/workspace.dart';
import '../data/catalog_repository.dart';
import '../model/equipment.dart';
import '../model/product_category.dart';
import 'categories_page.dart';
import 'equipment_photo.dart';

Future<void> editEquipment(
  BuildContext context,
  WorkspaceSnapshot workspace, [
  Equipment? item,
]) async {
  if (workspace.locations.isEmpty) {
    message(context, 'Для новой позиции создайте точку.');
    return;
  }
  final bloc = context.read<WorkspaceBloc>();
  final result = await openSheet<Equipment>(
    context,
    _EquipmentEditor(
      item: item,
      workspace: workspace,
      preferredPoint: bloc.state.point,
      repository: context.read(),
    ),
  );
  if (result != null && !bloc.isClosed) bloc.add(const WorkspaceRequested());
}

class _EquipmentEditor extends StatefulWidget {
  const _EquipmentEditor({
    required this.item,
    required this.workspace,
    required this.preferredPoint,
    required this.repository,
  });
  final Equipment? item;
  final WorkspaceSnapshot workspace;
  final String preferredPoint;
  final CatalogRepository repository;

  @override
  State<_EquipmentEditor> createState() => _EquipmentEditorState();
}

class _EquipmentEditorState extends State<_EquipmentEditor> {
  late final _item = widget.item;
  late final _name = TextEditingController(text: _item?.name);
  late final _model = TextEditingController(text: _item?.model);
  late final _inventory = TextEditingController(text: _item?.inventoryNumber);
  late final _serial = TextEditingController(text: _item?.serialNumber);
  late final _sku = TextEditingController(text: _item?.sku);
  late final _specifications = TextEditingController(
    text: _item?.specifications,
  );
  late final _kit = TextEditingController(text: _item?.kit.join('\n'));
  late String _point = widget.preferredPoint.isEmpty
      ? widget.workspace.locations.first.id
      : widget.preferredPoint;
  late final _categories = [...widget.workspace.categories];
  late ProductCategory? _category = _categories
      .where(
        (category) =>
            _item != null &&
            (category.id != null
                ? category.id == _item.categoryId
                : category.name == _item.category),
      )
      .firstOrNull;
  late final _attributes = <String, Object?>{...?_item?.attributes};
  final _key = const Uuid().v4();
  bool _busy = false;
  String? _error, _createdId;
  Uint8List? _cover;

  @override
  void dispose() {
    for (final controller in [
      _name,
      _model,
      _inventory,
      _serial,
      _sku,
      _specifications,
      _kit,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pick() async {
    try {
      final shot = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 86,
        requestFullMetadata: false,
      );
      if (shot == null || !mounted) return;
      final data = await shot.readAsBytes();
      if (!mounted) return;
      if (data.length > 8 * 1024 * 1024) {
        message(context, 'Фото должно занимать меньше 8 МБ.');
        return;
      }
      setState(() => _cover = data);
    } on Object {
      if (mounted) message(context, 'Не удалось открыть галерею.');
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final category = _category;
      if (category == null) throw const FormatException('Выберите категорию товара.');
      final attributes = _productAttributes(category);
      final input = EquipmentInput(
        name: _name.text.trim(),
        model: _model.text.trim(),
        serial: _serial.text.trim(),
        inventory: _inventory.text.trim(),
        specifications: _specifications.text.trim(),
        kit: splitLabels(_kit.text),
        category: category.name,
        categoryId: category.id,
        sku: _sku.text.trim(),
        attributes: attributes,
        locationId: _item == null ? _point : null,
      );
      final result = await widget.repository.save(
        input,
        requestKey: _key,
        id: _item?.id ?? _createdId,
      );
      _createdId = result.id;
      if (_cover case final bytes?) {
        await widget.repository.putCover(result.id, bytes);
      }
      if (mounted) Navigator.pop(context, result);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _suggest() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final photo = _cover ?? await widget.repository.cover(_item!.id);
      if (!mounted) return;
      final suggestion = await widget.repository.suggestEquipment(photo);
      if (!mounted) return;
      var applied = false;
      for (final (controller, value) in [
        (_name, suggestion.name),
        (_model, suggestion.model),
        (_serial, suggestion.serial),
      ]) {
        if (controller.text.trim().isEmpty && value.trim().isNotEmpty) {
          controller.text = value.trim();
          applied = true;
        }
      }
      if (_category == null) {
        _category = _categories.where((item) => item.name == suggestion.category).firstOrNull;
        applied = applied || _category != null;
      }
      message(
        context,
        applied
            ? 'Проверьте предложенные данные перед сохранением.'
            : 'По этому фото нет подсказок для пустых полей.',
      );
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, Object?> _productAttributes(ProductCategory category) {
    final values = <String, Object?>{};
    for (final field in category.fields) {
      final id = field.id!;
      final value = _attributes[id];
      if (value == null || value is String && value.trim().isEmpty) {
        if (field.required) throw FormatException('Заполните поле «${field.label}».');
        continue;
      }
      if (field.kind == ProductFieldKind.number && value is String) {
        final number = double.tryParse(value.trim().replaceAll(',', '.'));
        if (number == null || !number.isFinite) {
          throw FormatException('Укажите число в поле «${field.label}».');
        }
        values[id] = number;
      } else {
        values[id] = value;
      }
    }
    return values;
  }

  Future<void> _addCategory() async {
    final category = await editCategory(context);
    if (!mounted || category == null) return;
    setState(() {
      _categories.add(category);
      _category = category;
    });
  }

  Widget _attributeField(ProductField field) {
    final id = field.id!;
    final label = field.required ? '${field.label} *' : field.label;
    if (field.kind == ProductFieldKind.boolean) {
      return DropdownButtonFormField<String>(
        key: ValueKey(id),
        initialValue: _attributes[id]?.toString() ?? '',
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: const [
          DropdownMenuItem(value: '', child: Text('Не указано')),
          DropdownMenuItem(value: 'true', child: Text('Да')),
          DropdownMenuItem(value: 'false', child: Text('Нет')),
        ],
        onChanged: _busy ? null : (value) => _attributes[id] = value == '' ? null : value == 'true',
      );
    }
    return TextFormField(
      key: ValueKey(id),
      initialValue: _attributes[id]?.toString(),
      enabled: !_busy,
      keyboardType: field.kind == ProductFieldKind.number
          ? const TextInputType.numberWithOptions(decimal: true, signed: true)
          : null,
      decoration: InputDecoration(labelText: label),
      onChanged: (value) => _attributes[id] = value,
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: PageBody(
          children: [
            Text(
              _item == null ? 'Новый товар' : 'Редактировать карточку',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            Surface(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_cover case final bytes?) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 1.8,
                        child: Image.memory(bytes, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ] else if (_item?.coverKey != null) ...[
                    EquipmentCover(_item!, repository: widget.repository),
                    const SizedBox(height: 10),
                  ],
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.add_a_photo_outlined, size: 19),
                    label: Text(
                      _cover == null && _item?.coverKey == null ? 'Добавить фото' : 'Заменить фото',
                    ),
                  ),
                  if (_cover != null || _item?.coverKey != null)
                    TextButton.icon(
                      onPressed: _busy ? null : _suggest,
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text('Заполнить пустые поля по фото'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Название товара'),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<ProductCategory>(
                    key: ValueKey(_category),
                    initialValue: _category,
                    decoration: const InputDecoration(labelText: 'Категория'),
                    isExpanded: true,
                    items: [
                      for (final category in _categories)
                        DropdownMenuItem(
                          value: category,
                          child: Text(category.name, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: _busy ? null : (value) => setState(() => _category = value),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  onPressed: _busy ? null : _addCategory,
                  tooltip: 'Создать категорию',
                  constraints: const BoxConstraints.tightFor(width: 52, height: 52),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (_categories.isEmpty) ...[
              const SizedBox(height: 6),
              Text('Добавьте первую категорию', style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _sku,
              enabled: !_busy,
              decoration: const InputDecoration(labelText: 'Артикул / SKU'),
              textCapitalization: TextCapitalization.characters,
            ),
            if (_item == null && _createdId == null && widget.workspace.locations.length > 1) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _point,
                decoration: const InputDecoration(labelText: 'Точка хранения'),
                isExpanded: true,
                items: [
                  for (final point in widget.workspace.locations)
                    DropdownMenuItem(value: point.id, child: Text(point.name)),
                ],
                onChanged: _busy ? null : (value) => setState(() => _point = value!),
              ),
            ],
            if (_category?.fields.isNotEmpty ?? false) ...[
              const SizedBox(height: 18),
              Text('Характеристики', style: Theme.of(context).textTheme.titleMedium),
              for (final field in _category!.fields) ...[
                const SizedBox(height: 10),
                _attributeField(field),
              ],
            ],
            const SizedBox(height: 14),
            Surface(
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: const Text('Дополнительные сведения'),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                children: [
                  for (final (label, controller, lines) in [
                    ('Бренд и модель', _model, 1),
                    ('Инвентарный номер', _inventory, 1),
                    ('Серийный номер', _serial, 1),
                    ('Дополнительные характеристики', _specifications, 3),
                    ('Комплектующие, по одному в строке', _kit, 3),
                  ]) ...[
                    TextField(
                      controller: controller,
                      maxLines: lines,
                      enabled:
                          !_busy &&
                          (controller != _inventory || _item == null && _createdId == null),
                      decoration: InputDecoration(labelText: label, alignLabelWithHint: lines > 1),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      ActionFooter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error case final error?) ...[
              Notice(error, danger: true),
              const SizedBox(height: 8),
            ],
            FilledButton(onPressed: _busy ? null : _save, child: const Text('Сохранить товар')),
          ],
        ),
      ),
    ],
  );
}
