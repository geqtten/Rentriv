import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:qr/qr.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/adaptive_dialog.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../bloc/equipment_bloc.dart';
import '../data/catalog_repository.dart';
import '../model/equipment.dart';
import 'equipment_editor.dart';
import 'equipment_photo.dart';
import 'defect_history.dart';

class EquipmentPage extends StatelessWidget {
  const EquipmentPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) => EquipmentBloc(
      repository: context.read(),
      id: id,
      cached: context
          .read<WorkspaceBloc>()
          .state
          .snapshot
          ?.equipment
          .where((item) => item.id == id)
          .firstOrNull,
    )..add(const EquipmentRequested()),
    child: const _EquipmentView(),
  );
}

class _EquipmentView extends StatelessWidget {
  const _EquipmentView();

  Future<void> _refresh(BuildContext context) {
    final bloc = context.read<EquipmentBloc>();
    final done = bloc.stream.firstWhere((state) => state is! EquipmentLoading);
    bloc.add(const EquipmentRequested());
    return done;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EquipmentBloc>().state;
    final bloc = context.read<EquipmentBloc>();
    final workspace = context.watch<WorkspaceBloc>().state;
    final profile = workspace.snapshot?.profile;
    final canEdit =
        (profile?.role.canManageInventory ?? false) &&
        !workspace.offline &&
        state is EquipmentReady;
    final item = state.equipment;
    final category = workspace.snapshot?.categories
        .where((category) => category.id != null && category.id == item?.categoryId)
        .firstOrNull;

    return BlocListener<EquipmentBloc, EquipmentState>(
      listenWhen: (previous, current) =>
          current is EquipmentReady &&
          previous.equipment?.condition != current.equipment?.condition &&
          previous.equipment != null,
      listener: (context, state) => context.read<WorkspaceBloc>().add(const WorkspaceRequested()),
      child: Scaffold(
        appBar: AppBar(title: const Text('Карточка товара')),
        body: state is EquipmentLoading && item == null
            ? const Center(child: CircularProgressIndicator())
            : PageBody(
                onRefresh: () => _refresh(context),
                children: [
                  if (state case EquipmentFailure(:final error)) ...[
                    Notice(error.toString(), danger: item == null),
                    const SizedBox(height: 10),
                  ],
                  if (item != null) ...[
                    if (item.coverKey != null) ...[
                      EquipmentCover(
                        item,
                        repository: context.read<CatalogRepository>(),
                      ),
                      const SizedBox(height: 13),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Показать QR этикетку',
                          onPressed: () => showInformationDialog(
                            context,
                            title: 'QR · ${item.inventoryNumber}',
                            content: Center(
                              child: SizedBox.square(
                                dimension: 194,
                                child: CustomPaint(painter: _QrPainter(item.qrToken)),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.qr_code_2_rounded),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${item.category} · ${item.inventoryNumber}',
                            style: const TextStyle(color: muted),
                          ),
                        ),
                        Status(item.status.name),
                      ],
                    ),
                    const SizedBox(height: 15),
                    Surface(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Характеристики',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          for (final (label, value) in [
                            ('Точка проката', item.locationName),
                            ('Артикул', item.sku),
                            ('Серийный номер', item.serialNumber),
                            if (item.model != item.name) ('Модель', item.model),
                            for (final field in category?.fields ?? [])
                              if (item.attributes[field.id] case final value?)
                                (
                                  field.label,
                                  switch (value) {
                                    true => 'Да',
                                    false => 'Нет',
                                    _ => value.toString(),
                                  },
                                ),
                            ('Описание', item.specifications),
                            ('Комплектность', item.kit.join(', ')),
                          ])
                            if (value.isNotEmpty) _Specification(label: label, value: value),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: workspace.offline
                          ? null
                          : () {
                              final repository = context.read<CatalogRepository>();
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => DefectHistory(
                                    equipmentId: item.id,
                                    repository: repository,
                                    canManage: canEdit,
                                  ),
                                ),
                              );
                            },
                      icon: const Icon(Icons.build_outlined),
                      label: const Text('Журнал повреждений'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: workspace.offline
                          ? null
                          : () => context.push('/order-return?equipment=${item.id}'),
                      icon: const Icon(Icons.assignment_return_outlined),
                      label: const Text('Возврат по заказу'),
                    ),
                    if (canEdit) ...[
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: () async {
                          await editEquipment(
                            context,
                            workspace.snapshot!,
                            item,
                          );
                          if (context.mounted) await _refresh(context);
                        },
                        child: const Text('Редактировать карточку'),
                      ),
                      if (item.rentalId == null)
                        PopupMenuButton<EquipmentStatus>(
                          onSelected: (value) => bloc.add(EquipmentConditionChanged(value)),
                          itemBuilder: (context) => [
                            for (final status in [
                              EquipmentStatus.available,
                              EquipmentStatus.review,
                              EquipmentStatus.unavailable,
                            ])
                              PopupMenuItem(
                                value: status,
                                child: Status(status.name),
                              ),
                          ],
                          child: const Padding(
                            padding: EdgeInsets.all(14),
                            child: Center(child: Text('Изменить доступность')),
                          ),
                        ),
                    ],
                    const SizedBox(height: 18),
                    Text(
                      'История выдач и возвратов',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    if (item.history.isEmpty) const Empty('Осмотров пока нет', Icons.history),
                    for (final entry in item.history) ...[
                      Surface(
                        onTap: () => context.push('/inspections/${entry.id}'),
                        child: Row(
                          children: [
                            const Icon(Icons.description_outlined),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry.kind.label,
                                    style: Theme.of(context).textTheme.titleMedium,
                                  ),
                                  Text(
                                    '${dateLabel(entry.date, withTime: true)} · ${entry.operatorName}',
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              'v${entry.version}',
                              style: const TextStyle(color: muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 9),
                    ],
                  ],
                ],
              ),
        bottomNavigationBar: item == null || (!item.status.canBeIssued && item.rentalId == null)
            ? null
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 7, 20, 12),
                  child: FilledButton(
                    onPressed: item.rentalId != null
                        ? () => context.push('/rentals/${item.rentalId}')
                        : workspace.offline
                        ? null
                        : () => context.push('/new?equipment=${item.id}'),
                    child: Text(
                      item.rentalId == null ? 'Выдать оборудование' : 'Открыть аренду',
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

class _Specification extends StatelessWidget {
  const _Specification({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: muted)),
        ),
        const SizedBox(width: 14),
        Expanded(
          flex: 2,
          child: Text(value, textAlign: TextAlign.end),
        ),
      ],
    ),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.value)
    : matrix = QrImage(
        QrCode.fromData(data: value, errorCorrectLevel: QrErrorCorrectLevel.M),
      );
  final QrImage matrix;
  final String value;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.shortestSide / (matrix.moduleCount + 8);
    final brush = Paint()..color = const Color(0xff102735);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    for (var y = 0; y < matrix.moduleCount; y++) {
      for (var x = 0; x < matrix.moduleCount; x++) {
        if (matrix.isDark(y, x)) {
          canvas.drawRect(
            Rect.fromLTWH(
              (x + 4) * step,
              (y + 4) * step,
              step + .25,
              step + .25,
            ),
            brush,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.value != value;
}
