import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/ui/theme.dart';
import '../../../core/ui/widgets.dart';
import '../bloc/inspection_bloc.dart';
import '../model/inspection.dart';
import '../model/inspection_draft.dart';
import 'inspection_result.dart';

enum InspectionStep {
  checks('Проверка'),
  photos('Фото'),
  summary('Итог');

  const InspectionStep(this.label);
  final String label;

  InspectionStep? get next => switch (this) {
    checks => photos,
    photos => summary,
    summary => null,
  };
}

final class InspectionProgressView {
  InspectionProgressView.from(InspectionDraft draft)
    : photos = draft.record.angles
          .where(
            (angle) =>
                draft.photos.containsKey(angle) ||
                draft.record.photos.any((photo) => photo.angle == angle),
          )
          .length,
      requiredPhotos = draft.record.angles.length,
      checks = draft.record.checklistLabels.where(draft.fields.checklist.containsKey).length,
      requiredChecks = draft.record.checklistLabels.length,
      kit = draft.fields.kit.values.where((value) => value != null).length,
      requiredKit = draft.fields.kit.length;

  final int photos, requiredPhotos, checks, requiredChecks, kit, requiredKit;

  int get total => requiredPhotos + requiredChecks + requiredKit;
  int get done => photos + checks + kit;
  int get remaining => total - done;
  bool get complete => remaining == 0;

  InspectionStep get lastAvailableStep {
    if (checks < requiredChecks || kit < requiredKit) return InspectionStep.checks;
    if (photos < requiredPhotos) return InspectionStep.photos;
    return InspectionStep.summary;
  }

  String? missingFor(InspectionStep step) => switch (step) {
    InspectionStep.checks when checks < requiredChecks && kit < requiredKit =>
      'Заполните чек-лист и проверьте комплектность.',
    InspectionStep.checks when checks < requiredChecks => 'Ответьте на все пункты чек-листа.',
    InspectionStep.checks when kit < requiredKit => 'Укажите наличие всех комплектующих.',
    InspectionStep.photos when photos < requiredPhotos =>
      'Добавьте фото всех обязательных ракурсов.',
    _ => null,
  };
}

class InspectionSection extends StatelessWidget {
  const InspectionSection(this.title, {super.key, this.count});
  final String title;
  final String? count;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (count != null) Text(count!, style: const TextStyle(color: muted)),
      ],
    ),
  );
}

class InspectionSteps extends StatelessWidget {
  const InspectionSteps({
    super.key,
    required this.state,
    required this.step,
    required this.lastAvailableStep,
    required this.onSelected,
  });

  final InspectionState state;
  final InspectionStep step, lastAvailableStep;
  final ValueChanged<InspectionStep> onSelected;

  @override
  Widget build(BuildContext context) {
    final processing = state is InspectionProcessing ? state as InspectionProcessing : null;
    final uploaded = processing?.photosUploaded;
    final status = uploaded != null
        ? 'Загружено фото $uploaded из ${processing!.photoTotal}'
        : state.unsynced
        ? 'Есть несинхронизированные изменения'
        : 'Черновик сохранён';
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Material(
          color: accentTint,
          borderRadius: BorderRadius.circular(13),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                for (final item in InspectionStep.values)
                  Expanded(
                    child: Semantics(
                      selected: item == step,
                      enabled: item.index <= lastAvailableStep.index,
                      button: true,
                      inMutuallyExclusiveGroup: true,
                      child: Ink(
                        decoration: BoxDecoration(
                          color: item == step ? Colors.white : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: InkWell(
                          onTap: item.index <= lastAvailableStep.index
                              ? () => onSelected(item)
                              : null,
                          borderRadius: BorderRadius.circular(9),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 40),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                                child: Text(
                                  item.label,
                                  textAlign: TextAlign.center,
                                  style: text.labelLarge?.copyWith(
                                    color: item == step ? ink : muted,
                                    fontWeight: item == step ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            Icon(
              state.unsynced ? Icons.cloud_upload_outlined : Icons.check,
              size: 15,
              color: muted,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(status, style: text.bodySmall?.copyWith(color: muted)),
            ),
          ],
        ),
      ],
    );
  }
}

class InspectionChecks extends StatelessWidget {
  const InspectionChecks({
    super.key,
    required this.draft,
    required this.disabled,
  });

  final InspectionDraft draft;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<InspectionBloc>();
    final fields = draft.fields;
    final record = draft.record;
    final progress = InspectionProgressView.from(draft);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _CheckGroup(
          title: 'Чек-лист',
          count: '${progress.checks} / ${progress.requiredChecks}',
          emptyMessage: 'Шаблон не содержит пунктов проверки.',
          items: [
            for (final check in record.checklistLabels)
              _CheckRow(
                title: check,
                choices: const {'yes': 'Да', 'no': 'Нет', 'na': 'Неприменимо'},
                selected: fields.checklist[check],
                change: disabled
                    ? null
                    : (value) => bloc.add(InspectionAnswerChanged(check, value)),
              ),
          ],
        ),
        _CheckGroup(
          title: 'Комплектность',
          count: '${progress.kit} / ${progress.requiredKit}',
          emptyMessage: 'Комплектующие не указаны в шаблоне.',
          items: [
            for (final part in fields.kit.entries)
              _CheckRow(
                title: part.key,
                subtitle: switch (record.issueKit[part.key]) {
                  true => 'При выдаче был в комплекте',
                  false => 'При выдаче отсутствовал',
                  null => null,
                },
                choices: const {'yes': 'В наличии', 'no': 'Отсутствует'},
                selected: switch (part.value) {
                  true => 'yes',
                  false => 'no',
                  null => null,
                },
                change: disabled
                    ? null
                    : (value) => bloc.add(InspectionKitChecked(part.key, value == 'yes')),
              ),
          ],
        ),
      ],
    );
  }
}

class _CheckGroup extends StatelessWidget {
  const _CheckGroup({
    required this.title,
    required this.count,
    required this.emptyMessage,
    required this.items,
  });

  final String title;
  final String count;
  final String emptyMessage;
  final List<_CheckRow> items;

  @override
  Widget build(BuildContext context) => Surface(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title, style: Theme.of(context).textTheme.titleMedium),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                color: canvas,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Text(
                  count,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(color: muted),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(emptyMessage, style: const TextStyle(color: muted)),
          ),
        for (final (index, item) in items.indexed) ...[
          if (index > 0) const Divider(),
          item,
        ],
      ],
    ),
  );
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({
    required this.title,
    this.subtitle,
    required this.choices,
    this.selected,
    this.change,
  });

  final String title;
  final String? subtitle, selected;
  final Map<String, String> choices;
  final ValueChanged<String>? change;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Column(
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        if (subtitle case final text?)
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted, fontSize: 12),
          ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final choice in choices.entries)
              Semantics(
                selected: selected == choice.key,
                inMutuallyExclusiveGroup: true,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    backgroundColor: selected == choice.key ? ink : canvas,
                    foregroundColor: selected == choice.key ? Colors.white : ink,
                    disabledBackgroundColor: selected == choice.key ? accentTint : canvas,
                    disabledForegroundColor: muted,
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  onPressed: change == null ? null : () => change!(choice.key),
                  child: Text(choice.value, textAlign: TextAlign.center),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class InspectionSummaryForm extends StatelessWidget {
  const InspectionSummaryForm({
    super.key,
    required this.state,
    required this.draft,
    required this.progress,
    required this.disabled,
    required this.canManage,
  });
  final InspectionState state;
  final InspectionDraft draft;
  final InspectionProgressView progress;
  final bool disabled, canManage;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<InspectionBloc>();
    final record = draft.record;
    final isReturn = record.kind == InspectionKind.returnOfEquipment;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (!progress.complete)
          Notice(
            'Заполните обязательные поля и добавьте все ракурсы. Осталось ${progress.remaining}.',
          ),
        if (isReturn) ComparisonReview(state: state),
        Surface(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Замечания', style: theme.titleMedium),
              const SizedBox(height: 8),
              TextFormField(
                key: ValueKey(record.revision),
                initialValue: draft.fields.notes,
                enabled: !disabled,
                minLines: 1,
                maxLines: 5,
                onChanged: (value) => bloc.add(InspectionNotesChanged(value)),
                decoration: const InputDecoration(
                  labelText: 'Комментарий сотрудника',
                  alignLabelWithHint: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                ),
              ),
            ],
          ),
        ),
        if (isReturn && canManage)
          DropdownButtonFormField<String>(
            initialValue: draft.fields.condition,
            decoration: const InputDecoration(
              labelText: 'Доступность после возврата',
            ),
            items: const [
              DropdownMenuItem(value: 'available', child: Text('Доступно')),
              DropdownMenuItem(value: 'review', child: Text('На проверке')),
              DropdownMenuItem(
                value: 'unavailable',
                child: Text('Недоступно'),
              ),
            ],
            onChanged: disabled
                ? null
                : (value) {
                    if (value != null) {
                      bloc.add(InspectionConditionChanged(value));
                    }
                  },
          ),
      ],
    );
  }
}
