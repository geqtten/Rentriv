import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../../workspace/model/workspace.dart';
import '../bloc/catalog_browse_bloc.dart';
import '../model/equipment.dart';

class CatalogPage extends StatelessWidget {
  const CatalogPage({super.key, required this.workspace});
  final WorkspaceSnapshot workspace;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => CatalogBrowseBloc(repository: context.read()),
    child: _CatalogView(workspace: workspace),
  );
}

class _CatalogView extends StatefulWidget {
  const _CatalogView({required this.workspace});
  final WorkspaceSnapshot workspace;

  @override
  State<_CatalogView> createState() => _CatalogViewState();
}

class _CatalogViewState extends State<_CatalogView> {
  String _query = '';
  String? _categoryId;
  EquipmentStatus? _status;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void didUpdateWidget(covariant _CatalogView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace.profile.organizationId != widget.workspace.profile.organizationId) {
      _categoryId = null;
    }
    if (oldWidget.workspace != widget.workspace) _search();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _search() {
    _debounce?.cancel();
    final workspace = context.read<WorkspaceBloc>().state;
    context.read<CatalogBrowseBloc>().add(
      CatalogBrowseRequested(
        query: _query,
        point: workspace.point,
        cached: widget.workspace.equipment,
        categoryId: _categoryId,
        status: _status,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspace = context.watch<WorkspaceBloc>().state;
    final browse = context.watch<CatalogBrowseBloc>();
    final items = browse.state.items;
    return PageBody(
      respectBottomPadding: true,
      onRefresh: () async {
        await context.read<WorkspaceBloc>().refresh();
        if (context.mounted) _search();
      },
      children: [
        TextField(
          textInputAction: TextInputAction.search,
          onChanged: (value) {
            _query = value.trim();
            _debounce?.cancel();
            _debounce = Timer(const Duration(milliseconds: 280), _search);
          },
          onSubmitted: (_) => _search(),
          decoration: const InputDecoration(
            hintText: 'Название, артикул или номер',
            prefixIcon: Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton.tonal(
          onPressed: workspace.offline ? null : () => context.push('/scan'),
          child: const Text('Сканировать QR-код'),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('Все'),
                selected: _categoryId == null,
                onSelected: (_) {
                  setState(() => _categoryId = null);
                  _search();
                },
              ),
              for (final category in widget.workspace.categories.where(
                (item) => item.id != null,
              )) ...[
                const SizedBox(width: 7),
                ChoiceChip(
                  label: Text(category.name),
                  selected: _categoryId == category.id,
                  onSelected: (_) {
                    setState(() => _categoryId = category.id);
                    _search();
                  },
                ),
              ],
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Позиций · ${items.length}',
                style: const TextStyle(color: muted),
              ),
            ),
            if (widget.workspace.profile.role.canManageInventory)
              TextButton(
                onPressed: workspace.offline ? null : () => context.push('/categories'),
                child: const Text('Категории'),
              ),
            PopupMenuButton<String>(
              tooltip: 'Фильтр по статусу',
              initialValue: _status?.name ?? '',
              onSelected: (value) {
                setState(
                  () => _status = value.isEmpty ? null : EquipmentStatus.values.byName(value),
                );
                _search();
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: '', child: Text('Все статусы')),
                for (final status in EquipmentStatus.values)
                  PopupMenuItem(value: status.name, child: Status(status.name)),
              ],
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    const Icon(Icons.filter_list, size: 19),
                    const SizedBox(width: 5),
                    Text(_status == null ? 'Статус' : 'Статус · 1'),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (browse.state case CatalogBrowseFailed(:final error)) ...[
          Notice(error.toString(), danger: items.isEmpty),
          const SizedBox(height: 8),
        ],
        if (items.isEmpty && browse.state is CatalogBrowseReady)
          const Empty('Товары не найдены', Icons.inventory_2_outlined),
        for (final item in items) ...[
          Surface(
            onTap: () => context.push('/equipment/${item.id}'),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${item.category} · ${item.sku.isEmpty ? item.inventoryNumber : item.sku}',
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      Status(item.status.name),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: muted, size: 20),
              ],
            ),
          ),
          const SizedBox(height: 9),
        ],
        if (browse.state is CatalogBrowseLoading)
          const Center(child: CircularProgressIndicator())
        else if (browse.state case CatalogBrowseReady(hasMore: true))
          OutlinedButton(
            onPressed: () => browse.add(const CatalogNextPageRequested()),
            child: const Text('Показать ещё'),
          ),
      ],
    );
  }
}
