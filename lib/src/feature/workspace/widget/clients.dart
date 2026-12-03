import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../rental/model/rental.dart';
import '../model/workspace.dart';
import 'overview.dart' show dayKey;

class ClientsTab extends StatefulWidget {
  const ClientsTab({super.key, required this.data});
  final WorkspaceSnapshot data;
  @override
  State<ClientsTab> createState() => _ClientsTabState();
}

class _ClientsTabState extends State<ClientsTab> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final clients = <String, List<Rental>>{};
    for (final rental in widget.data.rentals) {
      final name = rental.customer;
      if (name.isNotEmpty) clients.putIfAbsent(name, () => []).add(rental);
    }
    final shown = clients.entries
        .where((entry) => entry.key.toLowerCase().contains(query))
        .toList();
    final today = DateTime.now();
    return PageBody(
      respectBottomPadding: true,
      children: [
        TextField(
          onChanged: (value) => setState(() => query = value.toLowerCase().trim()),
          decoration: const InputDecoration(
            hintText: 'Имя или организация',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'Клиенты по договорам · ${clients.length}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 10),
        if (shown.isEmpty) const Empty('Клиенты не найдены', Icons.people_outline),
        for (final client in shown)
          _ClientCard(
            name: client.key,
            rentals: client.value,
            today: today,
          ),
      ],
    );
  }
}

class _ClientCard extends StatelessWidget {
  const _ClientCard({required this.name, required this.rentals, required this.today});
  final String name;
  final List<Rental> rentals;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final active = rentals.where((rental) => rental.status.hasIssuedItems);
    final todayKey = dayKey(today);
    final overdue = active.any(
      (rental) =>
          rental.due != null &&
          rental.due!.compareTo(todayKey) < 0 &&
          rental.items.any((item) => item.status.needsReturn),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Surface(
        onTap: () => context.push(
          '/rentals?query=${Uri.encodeQueryComponent(name)}',
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Icon(Icons.chevron_right, color: muted),
              ],
            ),
            Text(
              'Договоров · ${rentals.length}',

              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 8),
            if (overdue)
              const StatusBadge('Есть просрочка', foreground: danger, background: dangerTint)
            else if (active.isNotEmpty)
              StatusBadge(
                'Активные аренды · ${active.length}',
                foreground: warning,
                background: warningTint,
              )
            else
              const StatusBadge('Нет активных аренд', foreground: success, background: successTint),
          ],
        ),
      ),
    );
  }
}
