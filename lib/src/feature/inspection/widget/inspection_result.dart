import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/export_file.dart';
import '../../../core/ui/form_sheet.dart';
import '../../../core/ui/theme.dart';
import '../../../core/ui/adaptive_dialog.dart';
import '../../../core/ui/widgets.dart';
import '../bloc/inspection_bloc.dart';
import '../data/inspection_repository.dart';
import '../model/inspection.dart';
import 'inspection_form.dart';
import 'inspection_photos.dart';

enum _DocumentAction { download, share, review, revoke }

class InspectionResult extends StatefulWidget {
  const InspectionResult({
    super.key,
    required this.record,
    required this.canManage,
    required this.busy,
  });
  final InspectionRecord record;
  final bool canManage, busy;

  @override
  State<InspectionResult> createState() => _InspectionResultState();
}

class _InspectionResultState extends State<InspectionResult> {
  bool _documentBusy = false;

  String get _actNumber {
    final record = widget.record;
    return 'FX-${record.itemId.substring(0, 8).toUpperCase()}-${record.kind.actSuffix}';
  }

  Future<void> _document(_DocumentAction action) async {
    if (_documentBusy) return;
    setState(() => _documentBusy = true);
    final repository = context.read<InspectionRepository>();
    final record = widget.record;
    try {
      switch (action) {
        case _DocumentAction.download:
          final bytes = await repository.document(record.id);
          if (!mounted) return;
          await exportFile(
            context,
            bytes,
            '$_actNumber-v${record.version}.pdf',
          );
        case _DocumentAction.share:
          final url = await repository.shareDocument(record.id);
          await Clipboard.setData(ClipboardData(text: url));
          if (mounted) {
            message(context, 'Ссылка скопирована. Она действует 24 часа.');
          }
        case _DocumentAction.review:
          final url = await repository.shareDocument(record.id, forReview: true);
          if (!mounted) return;
          context.read<InspectionBloc>().requestStatus();
          final box = context.findRenderObject();
          await SharePlus.instance.share(
            ShareParams(
              text: 'Акт $_actNumber\n$url',
              sharePositionOrigin: box is RenderBox
                  ? box.localToGlobal(Offset.zero) & box.size
                  : null,
            ),
          );
        case _DocumentAction.revoke:
          if (!await confirmAction(
            context,
            'Отозвать ссылки на акт?',
            'Ссылки, которыми вы поделились, перестанут открываться.',
            confirmLabel: 'Отозвать',
          )) {
            return;
          }
          await repository.revokeDocumentLinks(record.id);
          if (mounted) {
            context.read<InspectionBloc>().requestStatus();
            message(context, 'Ссылки на акт отозваны.');
          }
      }
    } on Object catch (error) {
      if (mounted) message(context, error);
    } finally {
      if (mounted) setState(() => _documentBusy = false);
    }
  }

  Future<void> _correction() async {
    final repository = context.read<InspectionRepository>();
    final key = const Uuid().v4();
    final result = await formSheet(
      context,
      title: 'Новая версия осмотра',
      inputs: [field('reason', 'Причина исправления', lines: 2)],
      action: 'Создать черновик',
      save: (values) async => {
        'id': await repository.createCorrection(
          widget.record.id,
          values['reason'] as String,
          key,
        ),
      },
    );
    if (!mounted || result == null) return;
    context.push('/inspections/${result['id']}');
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final fields = record.fields;
    final reviewStatus = switch (record.customerReviewDecision) {
      'pending' => 'Ожидает подтверждения клиента',
      'accepted' => 'Клиент подтвердил акт',
      'remarks' => 'Клиент оставил замечания',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        const InspectionSection('Данные осмотра'),
        Surface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (record.documentStatus != null)
                Text(
                  'Акт $_actNumber',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              Text(
                'Версия ${record.version} · ${dateLabel(record.confirmedAt, withTime: true)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text('Сотрудник · ${record.operatorName}'),
              for (final answer in fields.checklist.entries)
                Text(
                  '${answer.key} · ${switch (answer.value) {
                    'yes' => 'Да',
                    'no' => 'Нет',
                    _ => 'Неприменимо',
                  }}',
                ),
              for (final part in fields.kit.entries)
                Text(
                  '${part.key} · ${part.value == true ? 'В наличии' : 'Отсутствует'}',
                ),
              if (fields.notes.isNotEmpty) Text(fields.notes),
              if (record.reason case final reason?) Text('Причина исправления · $reason'),
              for (final finding in record.acceptedFindings)
                if (!finding.includedInNotes) Text(finding.remark),
            ],
          ),
        ),
        if (record.status == InspectionStatus.confirmed) ...[
          const SizedBox(height: 11),
          if (record.documentStatus == 'ready') ...[
            if (reviewStatus != null) ...[
              Notice(
                reviewStatus,
                icon: record.customerReviewDecision == 'accepted'
                    ? Icons.check_circle_outline
                    : Icons.chat_bubble_outline,
              ),
              if (record.customerReviewDate case final date?)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(dateLabel(date, withTime: true)),
                ),
              if (record.customerReviewRemarks.isNotEmpty)
                Surface(child: Text(record.customerReviewRemarks)),
            ],
            if (record.customerReviewDate == null)
              FilledButton.icon(
                onPressed: _documentBusy ? null : () => _document(_DocumentAction.review),
                icon: const Icon(Icons.send_outlined),
                label: const Text('Отправить клиенту на подтверждение'),
              ),
            OutlinedButton.icon(
              onPressed: _documentBusy ? null : () => _document(_DocumentAction.download),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Скачать PDF'),
            ),
            OutlinedButton.icon(
              onPressed: _documentBusy ? null : () => _document(_DocumentAction.share),
              icon: const Icon(Icons.link),
              label: const Text('Скопировать защищённую ссылку'),
            ),
            TextButton(
              onPressed: _documentBusy ? null : () => _document(_DocumentAction.revoke),
              child: const Text('Отозвать ссылки'),
            ),
          ] else if (record.documentStatus == 'failed')
            OutlinedButton(
              onPressed: widget.busy
                  ? null
                  : () => context.read<InspectionBloc>().add(
                      const InspectionDocumentRetried(),
                    ),
              child: const Text('Повторить формирование PDF'),
            )
          else if (record.documentStatus == null)
            const Notice('Для этой записи PDF отсутствует.')
          else
            const Notice('Акт формируется', icon: Icons.schedule),
          if (widget.canManage && record.documentStatus != null)
            TextButton(
              onPressed: _correction,
              child: const Text('Исправить осмотр новой версией'),
            ),
        ],
      ],
    );
  }
}

class ComparisonReview extends StatelessWidget {
  const ComparisonReview({super.key, required this.state});
  final InspectionState state;

  @override
  Widget build(BuildContext context) {
    final comparison = state.record?.comparison;
    final status = comparison?.status;
    final record = state.record;
    final angles = {
      ...?record?.photos.map((photo) => photo.angle),
      ...?state.draft?.photos.keys,
    };
    final hasPairs = record?.issuePhotos.any((photo) => angles.contains(photo.angle)) ?? false;
    final disabled = state.busy || state.conflict || state.offline;
    final bloc = context.read<InspectionBloc>();
    final findings = comparison?.findings ?? const <InspectionFinding>[];
    final pending = findings.where((finding) => finding.possibleChange && finding.decision == null);
    final reviewed = findings.where(
      (finding) => !finding.possibleChange || finding.decision != null,
    );
    final pairCount = comparison?.pairCount;
    final progress = pairCount != null && pairCount > 0
        ? (findings.length / pairCount).clamp(0.0, 1.0)
        : null;
    final insufficient =
        status == 'ready' && findings.every((finding) => finding.status == 'not_comparable');
    final theme = Theme.of(context).textTheme;
    final (label, foreground, background) = switch (status) {
      'queued' || 'running' => ('В работе', accent, accentTint),
      'ready' when pending.isNotEmpty => ('На проверку · ${pending.length}', warning, warningTint),
      'ready' when insufficient => ('Недостаточно данных для сравнения', warning, warningTint),
      'ready' => ('Готово', success, successTint),
      'failed' => ('Ошибка', danger, dangerTint),
      null when !hasPairs => ('Недостаточно данных для сравнения', warning, warningTint),
      _ => ('', accent, accentTint),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Surface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: accentTint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.auto_awesome_outlined, size: 19, color: accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        Text('AI-сравнение', style: theme.titleMedium),
                        if (label.isNotEmpty)
                          StatusBadge(label, foreground: foreground, background: background),
                      ],
                    ),
                  ),
                ],
              ),
              if (comparison?.isInProgress == true) ...[
                const SizedBox(height: 10),
                Text(
                  pairCount == null
                      ? 'Сравниваем снимки…'
                      : 'Сравнено ${findings.length} из $pairCount ракурсов.',
                  style: theme.bodySmall?.copyWith(color: muted),
                ),
                if (progress != null) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(4),
                    backgroundColor: accentTint,
                  ),
                ],
              ],
              if (status == 'failed') ...[
                const SizedBox(height: 8),
                Text(
                  comparison?.error ?? 'Сравнение не завершилось.',
                  style: theme.bodySmall?.copyWith(color: muted),
                ),
              ],
              if (status == null && !hasPairs) ...[
                const SizedBox(height: 8),
                Text(
                  record?.issuePhotos.isEmpty ?? true
                      ? 'В акте выдачи нет фотографий.'
                      : 'Добавьте снимок с тем же ракурсом, что при выдаче.',
                  style: theme.bodySmall?.copyWith(color: muted),
                ),
              ],
              if (hasPairs && (status == null || status == 'failed')) ...[
                const SizedBox(height: 10),
                FilledButton.tonal(
                  onPressed: disabled
                      ? null
                      : () => bloc.add(const InspectionComparisonRequested()),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                  child: Text(status == 'failed' ? 'Повторить сравнение' : 'Сравнить фотографии'),
                ),
              ],
            ],
          ),
        ),
        for (final finding in pending)
          _FindingReview(finding, key: ValueKey(finding.id), disabled: disabled),
        if (reviewed.isNotEmpty)
          Surface(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, finding) in reviewed.indexed) ...[
                  if (index > 0) const Divider(indent: 14, endIndent: 14),
                  _FindingReview(finding, key: ValueKey(finding.id), disabled: disabled),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _FindingReview extends StatelessWidget {
  const _FindingReview(this.finding, {super.key, required this.disabled});
  final InspectionFinding finding;
  final bool disabled;

  String _decisionLabel(FindingDecision decision) => switch (decision) {
    FindingDecision.accepted => 'Принять',
    FindingDecision.rejected => 'Отклонить',
    FindingDecision.uncertain => 'Не удалось проверить',
  };

  Future<void> _review(BuildContext context, FindingDecision decision) async {
    final bloc = context.read<InspectionBloc>();
    Future<InspectionState> submit(String comment) => bloc.execute(
      InspectionFindingReviewed(findingId: finding.id, decision: decision, comment: comment),
    );

    if (decision == FindingDecision.accepted) {
      final state = await submit('');
      if (state case InspectionFailure(:final cause)) {
        if (context.mounted) message(context, cause);
      }
      return;
    }

    await formSheet(
      context,
      title: _decisionLabel(decision),
      inputs: [field('comment', 'Комментарий (необязательно)', lines: 2)],
      save: (fields) async {
        final state = await submit(fields['comment'] as String);
        if (state case InspectionFailure(:final cause)) throw cause;
        return {};
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final requiresDecision = finding.possibleChange && finding.decision == null;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (!finding.includedInNotes) Text(finding.description, style: theme.bodyMedium),
        if (!finding.includedInNotes && finding.location.isNotEmpty)
          Text(finding.location, style: theme.bodySmall?.copyWith(color: muted)),
        if (finding.beforeId != null || finding.afterId != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: InspectionPhotoView(label: 'До', id: finding.beforeId),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InspectionPhotoView(label: 'После', id: finding.afterId),
              ),
            ],
          ),
        if (finding.possibleChange)
          Wrap(
            spacing: 6,
            children: [
              if (finding.decision != FindingDecision.accepted)
                FilledButton.tonal(
                  onPressed: disabled ? null : () => _review(context, FindingDecision.accepted),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  child: const Text('Принять'),
                ),
              for (final decision in [FindingDecision.rejected, FindingDecision.uncertain])
                TextButton(
                  onPressed: disabled ? null : () => _review(context, decision),
                  child: Text(
                    decision == FindingDecision.uncertain ? 'Неясно' : _decisionLabel(decision),
                  ),
                ),
            ],
          ),
      ],
    );

    if (requiresDecision) {
      return Surface(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 6,
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(finding.angle, style: theme.titleMedium),
                const StatusBadge('Возможный дефект', foreground: warning, background: warningTint),
              ],
            ),
            details,
          ],
        ),
      );
    }

    final (icon, label, color) = switch (finding.decision) {
      FindingDecision.accepted => (Icons.check_circle_outline, 'Принято', success),
      FindingDecision.rejected => (Icons.cancel_outlined, 'Отклонено', muted),
      FindingDecision.uncertain => (Icons.help_outline, 'Не удалось проверить', muted),
      null when finding.status == 'not_comparable' => (
        Icons.help_outline,
        'Ракурс не удалось сравнить',
        muted,
      ),
      null => (Icons.check_circle_outline, 'Без видимых изменений', success),
    };
    return ExpansionTile(
      leading: Icon(icon, size: 20, color: color),
      tilePadding: const EdgeInsets.symmetric(horizontal: 14),
      minTileHeight: 58,
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text(finding.angle, style: theme.titleSmall),
      subtitle: Text(label, style: theme.bodySmall?.copyWith(color: color)),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      children: [details],
    );
  }
}
