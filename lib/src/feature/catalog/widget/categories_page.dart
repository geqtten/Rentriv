import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../bloc/category_save_bloc.dart';
import '../model/product_category.dart';

Future<ProductCategory?> editCategory(BuildContext context, [ProductCategory? category]) async {
  final bloc = CategorySaveBloc(repository: context.read());
  final workspace = context.read<WorkspaceBloc>();
  try {
    final saved = await openSheet<ProductCategory>(
      context,
      BlocProvider.value(
        value: bloc,
        child: _CategoryForm(category: category),
      ),
    );
    if (saved != null && !workspace.isClosed) workspace.add(const WorkspaceRequested());
    return saved;
  } finally {
    await bloc.close();
  }
}

class CategoriesPage extends StatelessWidget {
  const CategoriesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<WorkspaceBloc>();
    final state = bloc.state;
    final categories = state.snapshot?.categories ?? const <ProductCategory>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Категории товаров')),
      body: PageBody(
        onRefresh: bloc.refresh,
        children: [
          FilledButton.icon(
            onPressed: state.offline ? null : () => editCategory(context),
            icon: const Icon(Icons.add),
            label: const Text('Добавить категорию'),
          ),
          const SizedBox(height: 12),
          if (categories.isEmpty) const Empty('Категорий пока нет', Icons.category_outlined),
          for (final category in categories) ...[
            Surface(
              onTap: state.offline ? null : () => editCategory(context, category),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(category.name, style: Theme.of(context).textTheme.titleMedium),
                        if (category.fields.isNotEmpty)
                          Text(
                            category.fields.map((field) => field.label).join(' · '),
                            style: const TextStyle(color: muted),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: muted),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class _CategoryForm extends StatefulWidget {
  const _CategoryForm({this.category});
  final ProductCategory? category;

  @override
  State<_CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<_CategoryForm> {
  late final _name = TextEditingController(text: widget.category?.name);
  late final _fields = [...?widget.category?.fields.map(_FieldEditor.new)];

  @override
  void dispose() {
    _name.dispose();
    for (final field in _fields) {
      field.controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    context.read<CategorySaveBloc>().add(
      CategorySubmitted(
        ProductCategory(
          id: widget.category?.id,
          name: _name.text.trim(),
          fields: [
            for (final field in _fields)
              ProductField(
                id: field.id,
                label: field.controller.text.trim(),
                kind: field.kind,
                required: field.required,
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<CategorySaveBloc, CategorySaveState>(
    listener: (context, state) {
      if (state case CategorySaved(:final category)) Navigator.pop(context, category);
    },
    builder: (context, state) {
      final busy = state is CategorySaving;
      return PageBody(
        children: [
          Text(
            widget.category == null ? 'Новая категория' : 'Редактировать категорию',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            enabled: !busy,
            decoration: const InputDecoration(labelText: 'Название категории'),
          ),
          const SizedBox(height: 16),
          Text('Поля карточки товара', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final field in _fields) ...[
            Surface(
              key: ObjectKey(field),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: field.controller,
                    enabled: !busy,
                    decoration: InputDecoration(
                      labelText: 'Название поля',
                      suffixIcon: IconButton(
                        tooltip: 'Убрать поле',
                        onPressed: busy
                            ? null
                            : () {
                                setState(() => _fields.remove(field));
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => field.controller.dispose(),
                                );
                              },
                        icon: const Icon(Icons.close),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<ProductFieldKind>(
                    initialValue: field.kind,
                    decoration: const InputDecoration(labelText: 'Тип поля'),
                    items: [
                      for (final kind in ProductFieldKind.values)
                        DropdownMenuItem(value: kind, child: Text(kind.label)),
                    ],
                    onChanged: busy || field.id != null
                        ? null
                        : (value) => setState(() => field.kind = value!),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Обязательное поле'),
                    value: field.required,
                    onChanged: busy ? null : (value) => setState(() => field.required = value),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: busy || _fields.length >= 20
                ? null
                : () => setState(() => _fields.add(_FieldEditor())),
            icon: const Icon(Icons.add),
            label: const Text('Добавить поле'),
          ),
          const SizedBox(height: 12),
          if (state case CategorySaveFailed(:final error)) ...[
            Notice(error.toString(), danger: true),
            const SizedBox(height: 12),
          ],
          FilledButton(onPressed: busy ? null : _save, child: const Text('Сохранить категорию')),
        ],
      );
    },
  );
}

class _FieldEditor {
  _FieldEditor([ProductField? field])
    : id = field?.id,
      controller = TextEditingController(text: field?.label),
      kind = field?.kind ?? ProductFieldKind.text,
      required = field?.required ?? false;

  final String? id;
  final TextEditingController controller;
  ProductFieldKind kind;
  bool required;
}
