import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../inspection/model/inspection.dart';
import '../bloc/operations_bloc.dart';
import '../model/rental.dart';

class OperationsTab extends StatelessWidget {
  const OperationsTab({super.key, required this.point});
  final String point;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => OperationsBloc(repository: context.read()),
    child: _OperationsView(point: point),
  );
}

class _OperationsView extends StatefulWidget {
  const _OperationsView({required this.point});
  final String point;

  @override
  State<_OperationsView> createState() => _OperationsViewState();
}

class _OperationsViewState extends State<_OperationsView> {
  InspectionKind? _kind;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant _OperationsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.point != oldWidget.point) _load();
  }

  void _load() => context.read<OperationsBloc>().add(
    OperationsRequested(point: widget.point, search: _search, kind: _kind),
  );

  Future<void> _refresh() async {
    final bloc = context.read<OperationsBloc>();
    final done = bloc.stream.firstWhere((state) => state is! OperationsLoading);
    _load();
    await done;
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<OperationsBloc>();
    final state = bloc.state;
    final groups = <DateTime?, List<RentalOperation>>{};
    for (final item in state.items) {
      final date = DateTime.tryParse(item.date ?? '')?.toLocal();
      final day = date == null ? null : DateUtils.dateOnly(date);
      groups.putIfAbsent(day, () => []).add(item);
    }
    return PageBody(
      respectBottomPadding: true,
      onRefresh: _refresh,
      children: [
        TextField(
          onSubmitted: (value) {
            _search = value.trim();
            _load();
          },
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Клиент, товар, договор или заказ',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (kind, label) in [
                (null, 'Все'),
                (InspectionKind.issue, 'Выдачи'),
                (InspectionKind.returnOfEquipment, 'Возвраты аренды'),
                (InspectionKind.orderReturn, 'Возвраты заказов'),
              ]) ...[
                ChoiceChip(
                  label: Text(label),
                  selected: kind == _kind,
                  onSelected: (_) {
                    setState(() => _kind = kind);
                    _load();
                  },
                ),
                const SizedBox(width: 7),
              ],
              TextButton(
                onPressed: () => context.push('/rentals'),
                child: const Text('Аренды'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),
        if (state case OperationsFailure(:final error)) ...[
          Notice(error.toString(), danger: true),
          const SizedBox(height: 8),
        ],
        if (state is OperationsReady && state.items.isEmpty)
          const Empty('Операций пока нет', Icons.swap_horiz_rounded),
        for (final group in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 6, 2, 9),
            child: Text(
              switch (group.key) {
                final day? => DateFormat('d MMMM', 'ru').format(day),
                null => 'Без даты',
              },
              style: const TextStyle(color: muted, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          Surface(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, item) in group.value.indexed) ...[
                  if (index > 0) const Divider(indent: 62, endIndent: 14),
                  _OperationRow(item: item),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (state is OperationsLoading)
          const Center(child: CircularProgressIndicator())
        else if (state is OperationsReady && state.hasMore)
          OutlinedButton(
            onPressed: () => bloc.add(const OperationsNextPageRequested()),
            child: const Text('Показать ещё'),
          ),
      ],
    );
  }
}

class _OperationRow extends StatelessWidget {
  const _OperationRow({required this.item});
  final RentalOperation item;

  @override
  Widget build(BuildContext context) {
    final issue = item.kind == InspectionKind.issue;
    final foreground = issue ? accent : success;
    final date = DateTime.tryParse(item.date ?? '')?.toLocal();
    final description = [item.customer, item.contract].where((part) => part.isNotEmpty).join(' · ');
    return InkWell(
      onTap: () => context.push('/inspections/${item.id}'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: issue ? accentTint : successTint,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Padding(
                padding: const EdgeInsets.all(9),
                child: Icon(
                  issue ? Icons.arrow_forward : Icons.arrow_back,
                  size: 19,
                  color: foreground,
                ),
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.name, style: Theme.of(context).textTheme.titleMedium),
                  if (description.isNotEmpty)
                    Text(description, style: const TextStyle(color: muted, fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (date != null)
                    Text(
                      DateFormat('HH:mm').format(date),
                      style: const TextStyle(color: muted, fontSize: 11),
                    ),
                  Text(
                    item.kind.label,
                    textAlign: TextAlign.end,
                    style: TextStyle(color: foreground, fontSize: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
