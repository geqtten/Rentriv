import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/adaptive_dialog.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../bloc/inspection_bloc.dart';
import '../model/inspection.dart';
import 'inspection_form.dart';
import 'inspection_photos.dart';
import 'inspection_result.dart';

class InspectionPage extends StatelessWidget {
  const InspectionPage(this.id, {super.key});

  final String id;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) =>
        InspectionBloc(repository: context.read(), inspectionId: id)
          ..add(const InspectionRequested()),
    child: const _InspectionView(),
  );
}

class _InspectionView extends StatefulWidget {
  const _InspectionView();

  @override
  State<_InspectionView> createState() => _InspectionViewState();
}

class _InspectionViewState extends State<_InspectionView> with WidgetsBindingObserver {
  late final InspectionBloc _bloc;
  late final Timer _poll;
  late final Timer _offlineRetry;
  final _scroll = ScrollController();
  InspectionStep _step = InspectionStep.checks;
  bool _pickingPhoto = false;

  @override
  void initState() {
    super.initState();
    _bloc = context.read<InspectionBloc>();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _pollStatus());
    _offlineRetry = Timer.periodic(const Duration(seconds: 9), (_) {
      if (_canRefresh && _bloc.state.offline) _bloc.add(const InspectionSyncRequested());
    });
  }

  bool get _canRefresh {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final state = _bloc.state;
    return (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        !state.busy &&
        !state.conflict &&
        !_pickingPhoto;
  }

  void _pollStatus() {
    final state = _bloc.state;
    if (!_canRefresh || state.offline) return;

    final record = state.record;
    if (record?.comparison?.isInProgress == true ||
        ['queued', 'running'].contains(record?.documentStatus) ||
        record?.customerReviewDecision == 'pending') {
      _bloc.requestStatus();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (lifecycle != AppLifecycleState.resumed) return;
    final state = _bloc.state;
    if (state.busy || state.conflict || _pickingPhoto) return;
    if (state.offline || state.unsynced) {
      _bloc.add(const InspectionSyncRequested());
    } else {
      _pollStatus();
    }
  }

  @override
  void dispose() {
    _poll.cancel();
    _offlineRetry.cancel();
    _scroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _selectStep(InspectionStep step) {
    final draft = _bloc.state.draft;
    if (step == _step || draft == null || !draft.record.isDraft) return;
    if (step.index > InspectionProgressView.from(draft).lastAvailableStep.index) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _step = step);
  }

  Future<void> _cancel() async {
    if (!await confirmAction(
      context,
      'Отменить черновик?',
      'Осмотр будет отменён, позиция вернётся в предыдущий статус.',
      confirmLabel: 'Отменить черновик',
      destructive: true,
    )) {
      return;
    }
    if (!mounted) return;
    final result = await _bloc.execute(const InspectionCancelled());
    if (mounted && result.record?.status == InspectionStatus.cancelled) {
      context.read<WorkspaceBloc>().add(const WorkspaceRequested());
      context.pop();
    }
  }

  String _action(InspectionKind? kind) => switch (kind) {
    InspectionKind.orderReturn => 'возврат заказа',
    InspectionKind.returnOfEquipment => 'возврат',
    _ => 'выдачу',
  };

  Future<void> _finish(InspectionKind kind) async {
    final action = _action(kind);
    if (!await confirmAction(
      context,
      'Подтвердить $action?',
      'Осмотр будет зафиксирован. Исправление создаёт новую версию.',
    )) {
      return;
    }
    if (mounted) _bloc.add(const InspectionConfirmed());
  }

  void _onState(BuildContext context, InspectionState state) {
    final draft = state.draft;
    if (draft != null && draft.record.isDraft) {
      final lastAvailableStep = InspectionProgressView.from(draft).lastAvailableStep;
      if (_step.index > lastAvailableStep.index) _selectStep(lastAvailableStep);
    } else if (state is InspectionReady && state.record?.status == InspectionStatus.confirmed) {
      context.read<WorkspaceBloc>().add(const WorkspaceRequested());
    }
  }

  @override
  Widget build(BuildContext context) {
    final canManage = context.select(
      (WorkspaceBloc bloc) => bloc.state.snapshot?.profile.role.canManageInventory ?? false,
    );
    return BlocConsumer<InspectionBloc, InspectionState>(
      listenWhen: (previous, current) =>
          previous.record?.status != current.record?.status ||
          (current.record?.isDraft == true && previous.draft != current.draft),
      listener: _onState,
      builder: (context, state) {
        final record = state.record;
        final draft = state.draft;
        final kind = record?.kind;
        final editing = record?.isDraft ?? false;
        final isSummary = editing && _step == InspectionStep.summary;
        final text = Theme.of(context).textTheme;
        final disabled = state.busy || state.conflict;
        final progress = draft == null ? null : InspectionProgressView.from(draft);
        final next = _step.next;
        final blocked =
            progress == null ||
            (next == null
                ? !progress.complete || state.offline
                : next.index > progress.lastAvailableStep.index);
        final hint = progress?.missingFor(_step);
        return Scaffold(
          appBar: AppBar(
            title: Text(kind?.label ?? 'Осмотр'),
            actions: [
              IconButton(
                tooltip: 'Синхронизировать',
                onPressed: state.busy ? null : () => _bloc.add(const InspectionSyncRequested()),
                icon: Icon(
                  state.unsynced ? Icons.cloud_upload_outlined : Icons.sync,
                ),
              ),
              if (editing)
                PopupMenuButton<String>(
                  enabled: !disabled,
                  onSelected: (_) => _cancel(),
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'cancel',
                      child: Text('Отменить черновик'),
                    ),
                  ],
                ),
            ],
          ),
          body: record == null && state.error == null
              ? const Center(child: CircularProgressIndicator())
              : PageBody(
                  controller: _scroll,
                  children: [
                    if (state.error case final error?) ...[
                      Notice(
                        error,
                        danger: !state.offline,
                        icon: state.offline ? Icons.cloud_off_outlined : Icons.info_outline,
                      ),
                      if (state.conflict)
                        TextButton(
                          onPressed: () async {
                            if (await confirmAction(
                                  context,
                                  'Открыть версию сервера?',
                                  'Несинхронизированные изменения на этом устройстве будут удалены.',
                                  confirmLabel: 'Открыть версию сервера',
                                  destructive: true,
                                ) &&
                                mounted) {
                              _bloc.add(
                                const InspectionServerVersionAccepted(),
                              );
                            }
                          },
                          child: const Text('Открыть версию сервера'),
                        ),
                      const SizedBox(height: 10),
                    ],
                    if (record != null && draft != null && progress != null) ...[
                      Text(
                        record.equipmentName,
                        style: isSummary ? text.titleLarge : text.headlineMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${record.inventoryNumber} · ${record.locationName}',
                        style: text.bodySmall?.copyWith(color: muted),
                      ),
                      if (kind == InspectionKind.orderReturn) ...[
                        const SizedBox(height: 6),
                        Text('Заказ ${record.orderReference} · ${record.quantity} шт.'),
                        if (record.sku.isNotEmpty)
                          Text('Артикул · ${record.sku}', style: const TextStyle(color: muted)),
                      ],
                      const SizedBox(height: 12),
                      if (editing) ...[
                        InspectionSteps(
                          state: state,
                          step: _step,
                          lastAvailableStep: progress.lastAvailableStep,
                          onSelected: _selectStep,
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (editing && _step == InspectionStep.checks)
                        InspectionChecks(draft: draft, disabled: disabled),
                      if (!editing || _step == InspectionStep.photos)
                        InspectionPhotos(
                          draft: draft,
                          progress: progress,
                          editable: editing && !disabled,
                          lockedPhotos: state.offline,
                          onPickerStateChanged: (active) => _pickingPhoto = active,
                        ),
                      if (isSummary)
                        InspectionSummaryForm(
                          state: state,
                          draft: draft,
                          progress: progress,
                          disabled: disabled,
                          canManage: canManage,
                        ),
                      if (!editing)
                        InspectionResult(
                          record: record,
                          canManage: canManage,
                          busy: state.busy,
                        ),
                    ],
                  ],
                ),
          bottomNavigationBar: !editing
              ? null
              : ActionFooter(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hint != null) ...[
                        Text(
                          hint,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: muted),
                        ),
                        const SizedBox(height: 8),
                      ],
                      FilledButton(
                        onPressed: disabled || blocked
                            ? null
                            : next == null
                            ? () => _finish(kind!)
                            : () => _selectStep(next),
                        child: Text(next == null ? 'Подтвердить ${_action(kind)}' : 'Далее'),
                      ),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
