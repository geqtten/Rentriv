import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../model/rental.dart';

String rentalName(Rental rental) => rental.isOrderReturn
    ? 'Заказ № ${rental.contract}'
    : rental.contract.isEmpty
    ? 'Аренда ${rental.id.substring(0, 6).toUpperCase()}'
    : 'Договор № ${rental.contract}';

class RentalTile extends StatelessWidget {
  const RentalTile(this.rental, {super.key});
  final Rental rental;

  @override
  Widget build(BuildContext context) {
    final items = rental.items;
    final description = items.isEmpty
        ? 'Позиции отсутствуют'
        : items.length == 1
        ? rental.isOrderReturn
              ? '${items.first.name} · ${items.first.quantity} шт.'
              : items.first.name
        : '${items.first.name} + ещё ${items.length - 1}';
    return Surface(
      onTap: () => context.push('/rentals/${rental.id}'),
      child: Row(
        children: [
          const Icon(Icons.receipt_long_outlined, size: 22),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  rentalName(rental),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 5),
          Status(rental.status.name),
        ],
      ),
    );
  }
}

class RentalsList extends StatefulWidget {
  const RentalsList({
    super.key,
    required this.rentals,
    this.initial = 'all',
    this.query = '',
  });
  final List<Rental> rentals;
  final String initial, query;

  @override
  State<RentalsList> createState() => _RentalsListState();
}

class _RentalsListState extends State<RentalsList> {
  late String _filter = widget.initial;
  late String _query = widget.query.trim().toLowerCase();
  late final _search = TextEditingController(text: widget.query);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.rentals.where(
      (rental) =>
          rental.matches(_query) &&
          switch (_filter) {
            'draft' => rental.hasDraft,
            'active' => rental.status.hasIssuedItems,
            'closed' => rental.status == RentalStatus.closed,
            'orders' => rental.isOrderReturn,
            _ => true,
          },
    );
    return PageBody(
      onRefresh: context.read<WorkspaceBloc>().refresh,
      children: [
        OutlinedButton.icon(
          onPressed: () => context.push('/drafts'),
          icon: const Icon(Icons.cloud_upload_outlined),
          label: const Text('Черновики на устройстве'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _search,
          onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
          decoration: const InputDecoration(
            hintText: 'Договор, заказ, клиент или товар',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 11),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (value, label) in [
                ('all', 'Все'),
                ('active', 'Активные'),
                ('draft', 'Черновики'),
                ('closed', 'Закрытые'),
                ('orders', 'Возвраты заказов'),
              ]) ...[
                ChoiceChip(
                  label: Text(label),
                  selected: _filter == value,
                  onSelected: (_) => setState(() => _filter = value),
                ),
                const SizedBox(width: 7),
              ],
            ],
          ),
        ),
        const SizedBox(height: 9),
        if (shown.isEmpty) const Empty('Операции не найдены', Icons.receipt_long_outlined),
        for (final rental in shown) ...[
          RentalTile(rental),
          const SizedBox(height: 9),
        ],
      ],
    );
  }
}
