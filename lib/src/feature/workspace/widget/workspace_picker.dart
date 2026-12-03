import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/workspace_bloc.dart';
import '../model/workspace.dart';

Future<void> selectWorkspace(
  BuildContext context,
  WorkspaceSnapshot data,
) async {
  final bloc = context.read<WorkspaceBloc>();
  final options = data.locations;
  final organizations = data.organizations;
  final org = data.profile.organizationId;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (organizations.length > 1) ...[
              for (final company in organizations)
                ListTile(
                  leading: const Icon(Icons.domain),
                  title: Text(company.name),
                  selected: company.id == org,
                  onTap: () {
                    Navigator.pop(context);
                    bloc.add(
                      WorkspaceRequested(organizationId: company.id, point: ''),
                    );
                  },
                ),
              const Divider(),
            ],
            ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: const Text('Все доступные точки'),
              selected: bloc.state.point.isEmpty,
              onTap: () {
                Navigator.pop(context);
                bloc.add(const WorkspaceRequested(point: ''));
              },
            ),
            for (final point in options)
              ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: Text(point.name),
                selected: bloc.state.point == point.id,
                onTap: () {
                  Navigator.pop(context);
                  bloc.add(WorkspaceRequested(point: point.id));
                },
              ),
          ],
        ),
      ),
    ),
  );
}
