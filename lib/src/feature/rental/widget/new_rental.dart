import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/adaptive_date_picker.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../bloc/rental_creation_bloc.dart';
import '../model/rental.dart';

class NewRental extends StatelessWidget {
  const NewRental({super.key, this.preselected});
  final String? preselected;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => RentalCreationBloc(repository: context.read()),
    child: _RentalForm(preselected: preselected),
  );
}

class _RentalForm extends StatefulWidget {
  const _RentalForm({required this.preselected});
  final String? preselected;

  @override
  State<_RentalForm> createState() => _RentalFormState();
}

class _RentalFormState extends State<_RentalForm> {
  final _contract = TextEditingController();
  final _customer = TextEditingController();
  final _selected = <String>{};
  DateTime? _due;
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (widget.preselected case final id?) _selected.add(id);
  }

  @override
  void dispose() {
    _contract.dispose();
    _customer.dispose();
    super.dispose();
  }

  void _openRental(BuildContext context, RentalCreationState state) {
    if (state case RentalCreated(:final rental)) {
      context.read<WorkspaceBloc>().add(const WorkspaceRequested());
      final firstInspection = rental.items.length == 1 ? rental.items.single.issueId : null;
      context.pushReplacement(
        firstInspection == null ? '/rentals/${rental.id}' : '/inspections/$firstInspection',
      );
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final selected = await showAdaptiveDatePicker(
      context,
      title: 'Плановая дата возврата',
      initialDate: _due ?? now,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (mounted && selected != null) setState(() => _due = selected);
  }

  @override
  Widget build(BuildContext context) {
    final workspace = context.watch<WorkspaceBloc>().state;
    final available =
        workspace.snapshot?.equipment.where((item) => item.status.canBeIssued).toList() ?? [];
    final selected = available.where((item) => _selected.contains(item.id));
    final point = selected.firstOrNull?.locationId;
    return BlocConsumer<RentalCreationBloc, RentalCreationState>(
      listener: _openRental,
      builder: (context, state) {
        final busy = state is RentalCreationSubmitting;
        return Scaffold(
          appBar: AppBar(title: const Text('Выдача')),
          body: PageBody(
            children: [
              Text(
                'Данные аренды',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 15),
              TextField(
                controller: _contract,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Номер договора (необязательно)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _customer,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Клиент (необязательно)',
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: busy ? null : _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  _due == null ? 'Плановая дата возврата' : dateLabel(_due),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Выберите оборудование',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              TextField(
                onChanged: (text) => setState(() => _query = text.trim().toLowerCase()),
                decoration: const InputDecoration(
                  hintText: 'Название или инвентарный номер',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 10),
              if (available.isEmpty)
                const Empty(
                  'Нет доступных позиций',
                  Icons.inventory_2_outlined,
                ),
              for (final item in available.where(
                (item) => item.matches(_query),
              )) ...[
                Surface(
                  padding: EdgeInsets.zero,
                  child: CheckboxListTile(
                    value: _selected.contains(item.id),
                    onChanged: busy || (point != null && point != item.locationId)
                        ? null
                        : (value) => setState(() {
                            if (value == true) {
                              _selected.add(item.id);
                            } else {
                              _selected.remove(item.id);
                            }
                          }),
                    title: Text(item.name),
                    subtitle: Text(
                      '${item.inventoryNumber} · ${item.locationName}',
                    ),
                  ),
                ),
                const SizedBox(height: 6),
              ],
              if (state case RentalCreationFailed(:final error))
                Notice(error.toString(), danger: true),
            ],
          ),
          bottomNavigationBar: ActionFooter(
            child: FilledButton(
              onPressed: busy || selected.isEmpty || workspace.offline
                  ? null
                  : () => context.read<RentalCreationBloc>().add(
                      RentalSubmitted(
                        RentalRequest(
                          equipmentIds: selected.map((item) => item.id),
                          contract: _contract.text.trim(),
                          customer: _customer.text.trim(),
                          due: _due,
                        ),
                      ),
                    ),
              child: Text(
                busy ? 'Создаём черновик…' : 'Начать осмотр (${selected.length})',
              ),
            ),
          ),
        );
      },
    );
  }
}
