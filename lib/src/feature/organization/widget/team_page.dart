import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/theme.dart';
import '../../../core/ui/adaptive_dialog.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../data/organization_repository.dart';
import '../model/organization.dart';
import 'role_label.dart';

class TeamPage extends StatefulWidget {
  const TeamPage({super.key});
  @override
  State<TeamPage> createState() => _TeamPageState();
}

class _TeamPageState extends State<TeamPage> {
  List<OrganizationMember>? people;
  String? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await context.read<OrganizationRepository>().members();
      if (mounted) {
        setState(() {
          people = result;
          error = null;
        });
      }
    } catch (failure) {
      if (mounted) setState(() => error = failure.toString());
    }
  }

  Future<void> change(OrganizationMember person) async {
    final active = person.active;
    if (!await confirmAction(
      context,
      active ? 'Закрыть доступ?' : 'Восстановить доступ?',
      '${person.name} · ${person.email}',
      confirmLabel: active ? 'Закрыть доступ' : 'Восстановить доступ',
    )) {
      return;
    }
    if (!mounted) return;
    try {
      await context.read<OrganizationRepository>().setMemberActive(
        person.id,
        !active,
      );
      if (mounted) await load();
    } catch (failure) {
      if (mounted) message(context, failure);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = context.watch<WorkspaceBloc>().state;
    return Scaffold(
      appBar: AppBar(title: const Text('Сотрудники')),
      body: PageBody(
        onRefresh: load,
        children: [
          FilledButton.icon(
            onPressed: ws.offline
                ? null
                : () => openSheet<void>(
                    context,
                    _Invite(
                      locations: ws.snapshot?.locations ?? [],
                      repository: context.read<OrganizationRepository>(),
                    ),
                  ),
            icon: const Icon(Icons.person_add_alt_1_outlined),
            label: const Text('Пригласить сотрудника'),
          ),
          const SizedBox(height: 14),
          if (error != null) Notice(error!, danger: true),
          if (people == null && error == null) const Center(child: CircularProgressIndicator()),
          for (final member in people ?? const <OrganizationMember>[]) ...[
            Surface(
              child: Row(
                children: [
                  const Icon(Icons.badge_outlined),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          member.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          '${roleLabel(member.role)} · ${member.email}',
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  if (member.role != OrganizationRole.owner)
                    Switch(
                      value: member.active,
                      onChanged: (_) => change(member),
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

class _Invite extends StatefulWidget {
  const _Invite({required this.locations, required this.repository});
  final List<RentalPoint> locations;
  final OrganizationRepository repository;
  @override
  State<_Invite> createState() => _InviteState();
}

class _InviteState extends State<_Invite> {
  final email = TextEditingController();
  final points = <String>{};
  String? code, error;
  OrganizationRole role = OrganizationRole.operator;
  bool busy = false;

  @override
  void dispose() {
    email.dispose();
    super.dispose();
  }

  Future<void> send() async {
    setState(() {
      error = null;
      busy = true;
    });
    try {
      final result = await widget.repository.invite(
        email: email.text.trim(),
        role: role,
        points: points.toList(),
      );
      if (mounted) setState(() => code = result);
    } catch (failure) {
      if (mounted) setState(() => error = failure.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      Text(
        'Пригласить сотрудника',
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: 14),
      if (code case final value?) ...[
        const Notice(
          'Передайте код сотруднику. В приложении он действует 48 часов и используется один раз.',
        ),
        const SizedBox(height: 10),
        Surface(child: SelectableText(value)),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: value));
            message(context, 'Код скопирован');
          },
          icon: const Icon(Icons.copy),
          label: const Text('Скопировать код'),
        ),
      ] else ...[
        TextField(
          controller: email,
          enabled: !busy,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Почта сотрудника'),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<OrganizationRole>(
          initialValue: role,
          decoration: const InputDecoration(labelText: 'Роль'),
          items: [OrganizationRole.operator, OrganizationRole.manager]
              .map(
                (value) => DropdownMenuItem(
                  value: value,
                  child: Text(roleLabel(value)),
                ),
              )
              .toList(),
          onChanged: busy ? null : (value) => setState(() => role = value!),
        ),
        const SizedBox(height: 12),
        Text('Доступные точки', style: Theme.of(context).textTheme.titleMedium),
        for (final point in widget.locations)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(point.name),
            value: points.contains(point.id),
            onChanged: busy
                ? null
                : (value) => setState(() {
                    if (value == true) {
                      points.add(point.id);
                    } else {
                      points.remove(point.id);
                    }
                  }),
          ),
        if (error != null) ...[
          Notice(error!, danger: true),
          const SizedBox(height: 8),
        ],
        FilledButton(
          onPressed: busy || points.isEmpty ? null : send,
          child: const Text('Создать приглашение'),
        ),
      ],
    ],
  );
}
