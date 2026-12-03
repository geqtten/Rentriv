import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../inspection/model/inspection.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../bloc/rental_bloc.dart';
import '../model/rental.dart';
import 'rentals.dart';

class RentalPage extends StatelessWidget {
  const RentalPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => RentalBloc(
      id: id,
      repository: context.read(),
      cached: context
          .read<WorkspaceBloc>()
          .state
          .snapshot
          ?.rentals
          .where((record) => record.id == id)
          .firstOrNull,
    )..add(const RentalRequested()),
    child: const _RentalView(),
  );
}

class _RentalView extends StatelessWidget {
  const _RentalView();

  Future<void> _refresh(BuildContext context) {
    final bloc = context.read<RentalBloc>();
    final done = bloc.stream.firstWhere((state) => state is! RentalLoading);
    bloc.add(const RentalRequested());
    return done;
  }

  @override
  Widget build(BuildContext context) => BlocConsumer<RentalBloc, RentalState>(
    listener: (context, state) async {
      if (state case RentalInspectionOpened(:final inspectionId)) {
        await context.push('/inspections/$inspectionId');
        if (context.mounted) await _refresh(context);
      }
    },
    builder: (context, state) {
      final rental = state.rental;
      final busy = state is RentalLoading;
      return Scaffold(
        appBar: AppBar(title: Text(rental?.isOrderReturn == true ? 'Возврат заказа' : 'Аренда')),
        body: rental == null && busy
            ? const Center(child: CircularProgressIndicator())
            : PageBody(
                onRefresh: () => _refresh(context),
                children: [
                  if (state case RentalFailure(:final error)) ...[
                    Notice(error.toString(), danger: rental == null),
                    const SizedBox(height: 12),
                  ],
                  if (rental != null) ...[
                    Text(
                      rentalName(rental),
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 9),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Status(rental.status.name),
                    ),
                    const SizedBox(height: 16),
                    Surface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rental.locationName,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (rental.customer.isNotEmpty) Text('Клиент · ${rental.customer}'),
                          if (rental.due case final date?)
                            Text('Плановый возврат · ${dateLabel(date)}'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      rental.isOrderReturn ? 'Товар' : 'Оборудование',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    for (final item in rental.items) ...[
                      _RentalItemCard(item: item, busy: busy, isOrderReturn: rental.isOrderReturn),
                      const SizedBox(height: 9),
                    ],
                  ],
                ],
              ),
      );
    },
  );
}

class _RentalItemCard extends StatelessWidget {
  const _RentalItemCard({required this.item, required this.busy, required this.isOrderReturn});
  final RentalItem item;
  final bool busy, isOrderReturn;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<RentalBloc>();
    void open(InspectionKind kind) => bloc.add(RentalInspectionRequested(item, kind));
    return Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              const SizedBox(width: 6),
              Status(item.status.wireName),
            ],
          ),
          Text(item.inventoryNumber, style: const TextStyle(color: muted)),
          if (isOrderReturn) Text('Количество · ${item.quantity} шт.'),
          if (item.status == RentalItemStatus.orderReturnDraft && item.returnId != null) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: busy ? null : () => open(InspectionKind.orderReturn),
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('Продолжить осмотр'),
            ),
          ],
          if (item.status == RentalItemStatus.issueDraft) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: busy ? null : () => open(InspectionKind.issue),
              icon: const Icon(Icons.assignment_outlined),
              label: const Text('Продолжить выдачу'),
            ),
          ],
          if (item.status.needsReturn) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: busy ? null : () => open(InspectionKind.returnOfEquipment),
              icon: const Icon(Icons.assignment_return_outlined),
              label: Text(
                item.status == RentalItemStatus.returnDraft
                    ? 'Продолжить возврат'
                    : 'Начать возврат',
              ),
            ),
          ],
          if (item.issueId != null && item.status != RentalItemStatus.issueDraft)
            TextButton(
              onPressed: busy ? null : () => open(InspectionKind.issue),
              child: const Text('Осмотр выдачи'),
            ),
          if (item.returnId != null && item.status == RentalItemStatus.returned)
            TextButton(
              onPressed: busy
                  ? null
                  : () => open(
                      isOrderReturn ? InspectionKind.orderReturn : InspectionKind.returnOfEquipment,
                    ),
              child: const Text('Осмотр возврата'),
            ),
        ],
      ),
    );
  }
}
