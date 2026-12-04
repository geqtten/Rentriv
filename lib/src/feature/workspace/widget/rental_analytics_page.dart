import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../../core/ui/widgets.dart';
import '../bloc/workspace_bloc.dart';
import '../data/workspace_repository.dart';
import '../model/rental_analytics.dart';

class RentalAnalyticsPage extends StatefulWidget {
  const RentalAnalyticsPage({super.key});

  @override
  State<RentalAnalyticsPage> createState() => _RentalAnalyticsPageState();
}

class _RentalAnalyticsPageState extends State<RentalAnalyticsPage> {
  int _days = 30;
  late Future<RentalAnalytics> _result;

  @override
  void initState() {
    super.initState();
    _result = _load();
  }

  Future<RentalAnalytics> _load() => context.read<WorkspaceRepository>().analytics(
    context.read<WorkspaceBloc>().state.point,
    _days,
  );

  Future<void> _refresh() async {
    setState(() => _result = _load());
    try {
      await _result;
    } on Object {
      // FutureBuilder shows the error.
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspace = context.watch<WorkspaceBloc>().state;
    final location = workspace.snapshot?.locations
        .where((point) => point.id == workspace.point)
        .firstOrNull;
    final number = NumberFormat('0.#', 'ru');
    String percent(double? value) => value == null ? '—' : '${number.format(value)}%';
    return Scaffold(
      appBar: AppBar(title: const Text('Аналитика проката')),
      body: PageBody(
        onRefresh: _refresh,
        children: [
          Text(location?.name ?? 'Все точки', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final (days, label) in [(7, '7 дней'), (30, '30 дней'), (90, '90 дней')])
                ChoiceChip(
                  label: Text(label),
                  selected: days == _days,
                  onSelected: (selected) {
                    if (!selected || days == _days) return;
                    _days = days;
                    _refresh();
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          FutureBuilder(
            future: _result,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) return Notice(snapshot.error.toString(), danger: true);
              final data = snapshot.requireData;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  _Metric(
                    label: 'Загрузка оборудования',
                    value: percent(data.utilization),
                    details: 'Доля времени в аренде · единиц оборудования: ${data.equipmentCount}',
                    progress: data.utilization == null ? null : data.utilization! / 100,
                  ),
                  _Metric(
                    label: 'Возвраты с подтверждёнными дефектами',
                    value: percent(data.damageFrequency),
                    details:
                        '${data.damagedReturns} из ${data.completedReturns} возвращённых единиц',
                    progress: data.damageFrequency == null ? null : data.damageFrequency! / 100,
                  ),
                  _Metric(label: 'Зафиксировано повреждений', value: '${data.confirmedDefects}'),
                  _Metric(
                    label: 'Простой в ремонте',
                    value: '${number.format(data.repairHours)} ч',
                    details: 'Сумма часов ремонта по единицам оборудования',
                  ),
                  _Metric(
                    label: 'Просрочено сейчас',
                    value: '${data.overdueItems}',
                    details: 'Возвращено с опозданием за период: ${data.lateReturns}',
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.details, this.progress});
  final String label, value;
  final String? details;
  final double? progress;

  @override
  Widget build(BuildContext context) => Surface(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text(label, style: Theme.of(context).textTheme.titleMedium),
        Text(value, style: Theme.of(context).textTheme.headlineSmall),
        if (progress case final fraction?)
          LinearProgressIndicator(value: fraction.clamp(0, 1).toDouble()),
        if (details != null) Text(details!),
      ],
    ),
  );
}
