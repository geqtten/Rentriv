import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../data/organization_repository.dart';

class PointsPage extends StatelessWidget {
  const PointsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<WorkspaceBloc>().state;
    final locations = state.snapshot?.locations ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('Точки проката')),
      body: PageBody(
        children: [
          FilledButton.icon(
            onPressed: state.offline
                ? null
                : () async {
                    final repository = context.read<OrganizationRepository>();
                    final workspace = context.read<WorkspaceBloc>();
                    final key = const Uuid().v4();
                    final result = await formSheet(
                      context,
                      title: 'Добавить точку',
                      inputs: [
                        field('name', 'Название'),
                        field(
                          'timezone',
                          'Часовой пояс',
                          initial: 'Europe/Moscow',
                        ),
                      ],
                      save: (values) async {
                        await repository.addPoint(
                          name: values['name'] as String,
                          timezone: values['timezone'] as String,
                          key: key,
                        );
                        return {};
                      },
                    );
                    if (result != null && !workspace.isClosed) {
                      await workspace.refresh();
                    }
                  },
            icon: const Icon(Icons.add),
            label: const Text('Добавить точку'),
          ),
          const SizedBox(height: 14),
          for (final point in locations) ...[
            Surface(
              child: Row(
                children: [
                  const Icon(Icons.storefront_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          point.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          point.timezone,
                          style: const TextStyle(color: muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}
