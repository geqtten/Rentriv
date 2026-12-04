import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../../workspace/bloc/workspace_bloc.dart';
import '../data/organization_repository.dart';
import '../model/organization.dart';

class AuditPage extends StatefulWidget {
  const AuditPage({super.key});
  @override
  State<AuditPage> createState() => _AuditPageState();
}

class _AuditPageState extends State<AuditPage> {
  final events = <AuditEvent>[];
  String? error;
  bool loading = false, more = true;

  @override
  void initState() {
    super.initState();
    load(true);
  }

  Future<void> load([bool reset = false]) async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final point = context.read<WorkspaceBloc>().state.point;
      final data = await context.read<OrganizationRepository>().auditEvents(
        point: point,
        offset: reset ? 0 : events.length,
      );
      if (mounted) {
        setState(() {
          if (reset) events.clear();
          events.addAll(data);
          more = data.length == 100;
        });
      }
    } catch (failure) {
      if (mounted) setState(() => error = failure.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String label(Object? action) => switch (action) {
    'session.login' => 'Вход в приложение',
    'organization.created' => 'Создание организации',
    'location.created' => 'Создание точки',
    'equipment.created' => 'Добавление оборудования',
    'equipment.updated' => 'Изменение оборудования',
    'rental.created' => 'Создание аренды',
    'inspection.return_started' => 'Начало возврата',
    'inspection.updated' => 'Изменение осмотра',
    'inspection.confirmed' => 'Подтверждение осмотра',
    'inspection.corrected' => 'Подтверждение корректировки',
    'inspection.cancelled' => 'Отмена осмотра',
    'correction.started' => 'Создание корректировки',
    'template.published' => 'Публикация шаблона',
    'invitation.created' => 'Создание приглашения',
    'invitation.accepted' => 'Принятие приглашения',
    'membership.access_changed' => 'Изменение доступа',
    'photo.saved' => 'Загрузка фотографии',
    'comparison.requested' => 'Запуск AI-сравнения',
    'comparison.reviewed' => 'Проверка AI-подсказки',
    'document.shared' => 'Создание ссылки на акт',
    'document.review_requested' => 'Запрос подтверждения акта у клиента',
    'document.links_revoked' => 'Отзыв ссылок на акт',
    'defect.recorded' => 'Регистрация повреждения',
    'defect.repair_changed' => 'Изменение статуса ремонта',
    _ => 'Изменение в организации',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Журнал изменений')),
    body: PageBody(
      onRefresh: () => load(true),
      children: [
        if (error != null) ...[
          Notice(error!, danger: true),
          const SizedBox(height: 8),
        ],
        if (events.isEmpty && error == null && !loading)
          const Empty('Событий пока нет', Icons.history),
        for (final event in events) ...[
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label(event.action),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '${event.actorName} · ${dateLabel(event.createdAt, withTime: true)}',
                  style: const TextStyle(color: muted),
                ),
                if (event.locationName != null)
                  Text(
                    event.locationName!,
                    style: const TextStyle(color: muted),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (loading)
          const Center(child: CircularProgressIndicator())
        else if (more && events.isNotEmpty)
          OutlinedButton(onPressed: load, child: const Text('Показать ещё')),
      ],
    ),
  );
}
