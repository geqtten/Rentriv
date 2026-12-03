import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../rental/model/rental.dart';

import '../../organization/widget/role_label.dart';
import '../../rental/widget/rentals.dart';
import '../bloc/workspace_bloc.dart';
import '../model/workspace.dart';
import 'workspace_picker.dart';

String dayKey(DateTime date) => DateFormat('yyyy-MM-dd').format(date);
List<Rental> returns(WorkspaceSnapshot? workspace) {
  final items = workspace?.rentals ?? const <Rental>[];
  return items
      .where(
        (rental) =>
            rental.status.hasIssuedItems &&
            rental.due != null &&
            rental.items.any((item) => item.status.needsReturn),
      )
      .toList()
    ..sort((a, b) => a.due!.compareTo(b.due!));
}

class HomeTab extends StatelessWidget {
  const HomeTab({super.key, required this.data, required this.state});
  final WorkspaceSnapshot data;
  final WorkspaceState state;

  @override
  Widget build(BuildContext context) {
    final profile = data.profile;
    final counts = data.counts;
    final now = DateTime.now();
    final today = dayKey(now);
    final upcoming = returns(data);
    final due = upcoming.where((row) => row.due == today).length;
    final late = upcoming.where((row) => row.due!.compareTo(today) < 0).length;
    final point = data.locations.where((row) => row.id == state.point).firstOrNull;
    final theme = Theme.of(context).textTheme;
    return PageBody(
      respectBottomPadding: true,
      onRefresh: () => context.read<WorkspaceBloc>().refresh(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
      children: [
        Wrap(
          spacing: 9,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              profile.organizationName,
              style: const TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w700),
            ),
            Text(
              '· ${roleLabel(profile.role)}',
              style: const TextStyle(color: accent, fontSize: 13),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text('Что нужно сделать?', style: theme.headlineMedium),
        const SizedBox(height: 5),
        const Text('Выберите действие, чтобы начать работу.', style: TextStyle(color: muted)),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: state.offline ? null : () => context.push('/new'),
          child: const Text('Выдать оборудование'),
        ),
        const SizedBox(height: 10),
        OutlinedButton(
          onPressed: () => context.push('/rentals?filter=active'),
          child: const Text('Принять возврат'),
        ),
        const SizedBox(height: 10),
        FilledButton.tonal(
          onPressed: state.offline ? null : () => context.push('/scan'),
          child: const Text('Найти по QR-коду'),
        ),
        const SizedBox(height: 10),
        TextButton(
          onPressed: state.offline ? null : () => context.push('/order-return'),
          child: const Text('Возврат по заказу'),
        ),
        if (counts.drafts > 0) ...[
          const SizedBox(height: 13),
          Surface(
            onTap: () => context.push('/rentals?filter=draft'),
            child: Row(
              children: [
                const Icon(Icons.edit_note_outlined, color: accent),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Незавершённые осмотры · ${counts.drafts}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Icon(Icons.chevron_right, color: muted),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Text(
                'Ближайшие возвраты',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(
              onPressed: () => context.push('/rentals?filter=active'),
              child: const Text('Все', style: TextStyle(color: accent)),
            ),
          ],
        ),
        if (upcoming.isEmpty)
          const Empty(
            'Запланированных возвратов нет',
            Icons.event_available_outlined,
          )
        else
          for (final rental in upcoming.take(4)) ...[
            Surface(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: DueReturnTile(rental: rental, today: today),
            ),
            const SizedBox(height: 8),
          ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                due,
                'Вернуть сегодня',
                warning,
                warningTint,
                () => context.push('/notifications?filter=today'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricCard(
                late,
                'Просрочено',
                danger,
                dangerTint,
                () => context.push('/notifications?filter=late'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Surface(
          onTap: () => selectWorkspace(context, data),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(point?.name ?? 'Все точки', style: theme.titleMedium)),
                  Text('${counts.total} ед.', style: const TextStyle(color: muted)),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right, color: accent),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _Metric(counts.available, 'Доступно', accent)),
                  Expanded(child: _Metric(counts.rented, 'Выдано', accent)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.count, this.label, this.color);
  final int count;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$count', style: Theme.of(context).textTheme.headlineMedium?.copyWith(color: color)),
      const SizedBox(height: 4),
      Text(label, style: TextStyle(color: color, fontSize: 12)),
    ],
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard(this.count, this.label, this.foreground, this.background, this.onTap);
  final int count;
  final String label;
  final Color foreground, background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: background,
    borderRadius: BorderRadius.circular(round),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: _Metric(count, label, foreground),
      ),
    ),
  );
}

class DueReturnTile extends StatelessWidget {
  const DueReturnTile({super.key, required this.rental, required this.today});
  final Rental rental;
  final String today;

  @override
  Widget build(BuildContext context) {
    final date = rental.due!;
    final late = date.compareTo(today) < 0;
    final days = DateTime.parse(today).difference(DateTime.parse(date)).inDays;
    final item = rental.items.where((item) => item.status.needsReturn).firstOrNull;
    return ListTile(
      title: Text(
        item?.name ?? rentalName(rental),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((rental.customer).isNotEmpty)
            Text(
              rental.customer,
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          const SizedBox(height: 5),
          StatusBadge(
            late
                ? 'Просрочено · $days дн.'
                : date == today
                ? 'Ожидается сегодня'
                : dateLabel(date),
            foreground: late ? danger : accent,
            background: late ? dangerTint : accentTint,
          ),
        ],
      ),
      trailing: const Icon(Icons.chevron_right, size: 17, color: muted),
      onTap: () => context.push('/rentals/${rental.id}'),
    );
  }
}
