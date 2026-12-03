import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../catalog/model/product_category.dart';
import '../../catalog/widget/categories_page.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../data/organization_repository.dart';
import '../model/organization.dart';

class TemplatesPage extends StatelessWidget {
  const TemplatesPage({super.key});

  Future<void> _edit(BuildContext context, [InspectionTemplate? template]) async {
    final workspace = context.read<WorkspaceBloc>();
    final categoryList = workspace.state.snapshot?.categories ?? const <ProductCategory>[];
    if (categoryList.isEmpty) {
      final created = await editCategory(context);
      if (created == null || !context.mounted) return;
      await _openEditor(context, [created], template, workspace);
      return;
    }
    await _openEditor(context, categoryList, template, workspace);
  }

  Future<void> _openEditor(
    BuildContext context,
    List<ProductCategory> categories,
    InspectionTemplate? template,
    WorkspaceBloc workspace,
  ) async {
    final saved = await openSheet<bool>(
      context,
      _TemplateEditor(
        categories: categories,
        template: template,
        repository: context.read<OrganizationRepository>(),
      ),
    );
    if (saved == true && !workspace.isClosed) workspace.add(const WorkspaceRequested());
  }

  @override
  Widget build(BuildContext context) {
    final workspace = context.watch<WorkspaceBloc>().state;
    final templates = workspace.snapshot?.templates ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('Шаблоны осмотров')),
      body: PageBody(
        children: [
          FilledButton.icon(
            onPressed: workspace.offline ? null : () => _edit(context),
            icon: const Icon(Icons.add),
            label: const Text('Создать шаблон'),
          ),
          const SizedBox(height: 14),
          if (templates.isEmpty) const Empty('Шаблонов пока нет', Icons.checklist_outlined),
          for (final item in templates) ...[
            Surface(
              onTap: workspace.offline ? null : () => _edit(context, item),
              child: Row(
                children: [
                  const Icon(Icons.checklist_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.category, style: Theme.of(context).textTheme.titleMedium),
                        Text(
                          '${item.workflow.label} · Ракурсов ${item.angles.length} · Пунктов ${item.checklist.length}',
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Text('v${item.version}', style: const TextStyle(color: muted)),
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

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({
    required this.categories,
    required this.template,
    required this.repository,
  });

  final List<ProductCategory> categories;
  final InspectionTemplate? template;
  final OrganizationRepository repository;

  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  late final _angles = TextEditingController(text: widget.template?.angles.join('\n'));
  late final _checklist = TextEditingController(text: widget.template?.checklist.join('\n'));
  late final _kit = TextEditingController(text: widget.template?.kit.join('\n'));
  late var _category =
      widget.categories
          .where(
            (entry) => entry.id != null
                ? entry.id == widget.template?.categoryId
                : entry.name == widget.template?.category,
          )
          .firstOrNull ??
      widget.categories.first;
  late var _workflow = widget.template?.workflow ?? InspectionWorkflow.rental;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _angles.dispose();
    _checklist.dispose();
    _kit.dispose();
    super.dispose();
  }

  Future<void> _publish() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.publishTemplate(
        InspectionTemplateInput(
          category: _category.name,
          categoryId: _category.id,
          workflow: _workflow,
          angles: splitLabels(_angles.text),
          checklist: splitLabels(_checklist.text),
          kit: splitLabels(_kit.text),
        ),
        const Uuid().v4(),
      );
      if (mounted) Navigator.pop(context, true);
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locked = _saving || widget.template != null;
    return PageBody(
      children: [
        Text(
          widget.template == null ? 'Новый шаблон' : 'Новая версия шаблона',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<ProductCategory>(
          initialValue: _category,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Категория'),
          items: [
            for (final category in widget.categories)
              DropdownMenuItem(
                value: category,
                child: Text(category.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: locked ? null : (value) => setState(() => _category = value!),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<InspectionWorkflow>(
          initialValue: _workflow,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Операция'),
          items: [
            for (final workflow in InspectionWorkflow.values)
              DropdownMenuItem(value: workflow, child: Text(workflow.label)),
          ],
          onChanged: locked ? null : (value) => setState(() => _workflow = value!),
        ),
        const SizedBox(height: 12),
        const Text('Введите каждый ракурс, пункт проверки и комплектующее с новой строки.'),
        const SizedBox(height: 12),
        for (final (label, controller) in [
          ('Обязательные ракурсы', _angles),
          ('Пункты чек-листа', _checklist),
          ('Комплектующие', _kit),
        ]) ...[
          TextField(
            controller: controller,
            enabled: !_saving,
            minLines: 2,
            maxLines: 5,
            decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
          ),
          const SizedBox(height: 12),
        ],
        if (_error case final error?) ...[Notice(error, danger: true), const SizedBox(height: 12)],
        FilledButton(onPressed: _saving ? null : _publish, child: const Text('Опубликовать')),
      ],
    );
  }
}
