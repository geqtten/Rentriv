import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/adaptive_dialog.dart';
import '../../../core/ui/widgets.dart';
import '../../session/bloc/session_bloc.dart';
import '../../workspace/model/workspace.dart';
import '../../workspace/widget/workspace_picker.dart';
import 'role_label.dart';

class Settings extends StatelessWidget {
  const Settings({super.key, required this.workspace});
  final WorkspaceSnapshot workspace;

  @override
  Widget build(BuildContext context) {
    final profile = workspace.profile;
    final owner = profile.role.canManagePeople;
    final operator = !profile.role.canManageInventory;
    return PageBody(
      respectBottomPadding: true,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(round),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                profile.name,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 8),
              if (!profile.email.endsWith('@demo.invalid'))
                Text(
                  profile.email,
                  style: const TextStyle(color: Color(0xffe7ecf5)),
                ),
              const SizedBox(height: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: successTint,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    roleLabel(profile.role),
                    style: const TextStyle(
                      color: success,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 13),
        _Setting(
          profile.organizationName,
          Icons.domain_outlined,
          () => selectWorkspace(context, workspace),
        ),
        _Setting(
          'Уведомления',
          Icons.notifications_none,
          () => context.push('/notifications'),
        ),
        const SizedBox(height: 14),
        if (!operator) ...[
          Text('Управление', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 9),
          if (owner) ...[
            _Setting(
              'Аналитика проката',
              Icons.analytics_outlined,
              () => context.push('/analytics'),
            ),
            _Setting(
              'Точки проката',
              Icons.location_on_outlined,
              () => context.push('/points'),
            ),
            _Setting(
              'Сотрудники',
              Icons.group_outlined,
              () => context.push('/team'),
            ),
          ],
          _Setting(
            'Категории товаров',
            Icons.category_outlined,
            () => context.push('/categories'),
          ),
          _Setting(
            'Шаблоны осмотров',
            Icons.checklist_outlined,
            () => context.push('/templates'),
          ),
          _Setting(
            'Журнал изменений',
            Icons.history,
            () => context.push('/audit'),
          ),
        ],
        const SizedBox(height: 15),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: danger),
            onPressed: () async {
              final bloc = context.read<SessionBloc>();
              if (await confirmAction(
                context,
                'Выйти из аккаунта?',
                'Черновики осмотров останутся на этом устройстве.',
                confirmLabel: 'Выйти',
              )) {
                bloc.add(const SessionLoggedOut());
              }
            },
            icon: const Icon(Icons.logout),
            label: const Text('Выйти из аккаунта'),
          ),
        ),
      ],
    );
  }
}

class _Setting extends StatelessWidget {
  const _Setting(this.title, this.icon, this.open);
  final String title;
  final IconData icon;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Surface(
      onTap: open,
      child: Row(
        children: [
          Icon(icon, size: 22, color: accent),
          const SizedBox(width: 12),
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          const Icon(Icons.chevron_right, color: muted),
        ],
      ),
    ),
  );
}
