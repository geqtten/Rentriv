import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/widgets.dart';
import '../../session/bloc/session_bloc.dart';
import '../bloc/workspace_bloc.dart';
import '../../catalog/widget/catalog.dart';
import '../../catalog/widget/equipment_editor.dart';
import '../../organization/widget/settings.dart';
import '../../rental/widget/operations_tab.dart';
import 'clients.dart';
import 'overview.dart';
import 'workspace_picker.dart';
import 'workspace_shell.dart';

class WorkspacePage extends StatelessWidget {
  const WorkspacePage({super.key, required this.tab});
  final WorkspaceTab tab;

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<WorkspaceBloc>();
    final state = bloc.state;
    final data = state.snapshot;
    final profile = data?.profile;
    return Scaffold(
      appBar: AppBar(
        title: Text(tab.title),
        actions: [
          if (tab == WorkspaceTab.overview)
            IconButton(
              tooltip: 'Уведомления',
              icon: const Icon(Icons.notifications_none_rounded),
              onPressed: data == null ? null : () => context.push('/notifications'),
            ),
          if (tab == WorkspaceTab.catalog &&
              data != null &&
              (profile?.role.canManageInventory ?? false))
            IconButton(
              tooltip: 'Добавить товар',
              icon: const Icon(Icons.add),
              onPressed: state.offline ? null : () => editEquipment(context, data),
            ),
          if (tab == WorkspaceTab.operations)
            IconButton(
              tooltip: 'Аренды',
              icon: const Icon(Icons.chevron_right),
              onPressed: data == null ? null : () => context.push('/rentals'),
            ),
          if (tab == WorkspaceTab.clients)
            IconButton(
              tooltip: 'Аренды клиентов',
              icon: const Icon(Icons.chevron_right),
              onPressed: data == null ? null : () => context.push('/rentals'),
            ),
          if (tab == WorkspaceTab.profile)
            IconButton(
              tooltip: 'Выбрать организацию и точку',
              icon: const Icon(Icons.chevron_right),
              onPressed: data == null ? null : () => selectWorkspace(context, data),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (state.loading && data != null) const LinearProgressIndicator(minHeight: 2),
          if (state.offline && data != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Notice(
                'Нет сети. Доступны сохранённые черновики.',
                icon: Icons.cloud_off_outlined,
                action: IconButton(
                  tooltip: 'Повторить',
                  onPressed: bloc.refresh,
                  icon: const Icon(Icons.refresh, size: 20),
                ),
              ),
            ),
          Expanded(
            child: data == null
                ? state.loading || state.error == null
                      ? const Center(child: CircularProgressIndicator())
                      : PageBody(
                          respectBottomPadding: true,
                          children: [
                            Notice(state.error!.message, danger: true),
                            const SizedBox(height: 10),
                            FilledButton(
                              onPressed: bloc.refresh,
                              child: const Text('Повторить'),
                            ),
                            TextButton(
                              onPressed: () => context.read<SessionBloc>().add(
                                const SessionLoggedOut(),
                              ),
                              child: const Text('Выйти из аккаунта'),
                            ),
                          ],
                        )
                : switch (tab) {
                    WorkspaceTab.catalog => CatalogPage(workspace: data),
                    WorkspaceTab.operations => OperationsTab(
                      point: state.point,
                      key: ValueKey(data.profile.organizationId),
                    ),
                    WorkspaceTab.clients => ClientsTab(data: data),
                    WorkspaceTab.profile => Settings(workspace: data),
                    WorkspaceTab.overview => HomeTab(data: data, state: state),
                  },
          ),
        ],
      ),
    );
  }
}
