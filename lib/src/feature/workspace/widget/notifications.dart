import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/ui/widgets.dart';
import '../bloc/workspace_bloc.dart';
import 'overview.dart';

class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key, this.filter});
  final String? filter;
  @override
  Widget build(BuildContext context) {
    final state = context.watch<WorkspaceBloc>().state;
    final today = dayKey(DateTime.now());
    final items = returns(state.snapshot).where((rental) {
      final date = rental.due!;
      return filter == 'late'
          ? date.compareTo(today) < 0
          : filter == 'today'
          ? date == today
          : date.compareTo(today) <= 0;
    }).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(switch (filter) {
          'today' => 'Возвраты сегодня',
          'late' => 'Просроченные возвраты',
          _ => 'Уведомления',
        }),
      ),
      body: PageBody(
        onRefresh: () => context.read<WorkspaceBloc>().refresh(),
        children: [
          if (items.isEmpty)
            const Empty(
              'Нет уведомлений о возвратах',
              Icons.notifications_none,
            ),
          for (final rental in items) ...[
            Surface(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: DueReturnTile(rental: rental, today: today),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
