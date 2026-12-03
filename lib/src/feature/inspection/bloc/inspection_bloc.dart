import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/api.dart';
import '../../../core/logic/bloc_transformer.dart';
import '../data/inspection_repository.dart';
import '../model/inspection_draft.dart';
import 'inspection_event.dart';
import 'inspection_state.dart';

export 'inspection_event.dart';
export 'inspection_state.dart';

final class InspectionBloc extends Bloc<InspectionEvent, InspectionState> {
  InspectionBloc({
    required InspectionRepository repository,
    required String inspectionId,
  }) : _repository = repository,
       scope = repository.scope(inspectionId),
       super(const InspectionIdle()) {
    on<InspectionEvent>(_handle, transformer: sequential());
  }

  final InspectionRepository _repository;
  final InspectionScope scope;
  bool _statusRequested = false;

  void requestStatus() {
    if (_statusRequested) return;
    _statusRequested = true;
    add(const InspectionStatusRequested());
  }

  Future<void> _handle(
    InspectionEvent event,
    Emitter<InspectionState> emit,
  ) async {
    if (event is InspectionRequested) {
      await _open(emit);
      return;
    }
    final draft = state.draft;
    if (event is InspectionStatusRequested) {
      try {
        if (draft != null) await _checkStatus(emit, draft);
      } finally {
        _statusRequested = false;
      }
      return;
    }
    if (draft == null) {
      if (event is InspectionSyncRequested) await _open(emit);
      return;
    }
    switch (event) {
      case InspectionNotesChanged(:final notes):
        await _edit(draft.edit(draft.fields.withNotes(notes)), emit);
      case InspectionConditionChanged(:final condition):
        await _edit(draft.edit(draft.fields.withCondition(condition)), emit);
      case InspectionAnswerChanged(:final item, :final answer):
        await _edit(draft.edit(draft.fields.withAnswer(item, answer)), emit);
      case InspectionKitChecked(:final item, :final present):
        await _edit(draft.edit(draft.fields.withKitCheck(item, present)), emit);
      case InspectionPhotoSelected(:final selection):
        if (state.offline && draft.photos[selection.angle]?.revision != null) {
          return;
        }
        final photo = PendingPhoto.fromSelection(selection, const Uuid().v4());
        await _edit(draft.addPhoto(selection.angle, photo), emit);
      case InspectionSyncRequested():
        await _synchronize(emit, draft);
      case InspectionConfirmed():
        await _run(
          InspectionOperation.confirming,
          draft,
          emit,
          (report) => _repository.confirm(scope, draft, report),
        );
      case InspectionCancelled():
        await _run(
          InspectionOperation.cancelling,
          draft,
          emit,
          (_) => _repository.cancel(scope, draft),
        );
      case InspectionComparisonRequested():
        await _afterSync(
          InspectionOperation.comparing,
          draft,
          emit,
          () => _repository.requestComparison(scope),
        );
      case InspectionFindingReviewed(
        :final findingId,
        :final decision,
        :final comment,
      ):
        await _afterSync(
          InspectionOperation.reviewing,
          draft,
          emit,
          () => _repository.reviewFinding(findingId, decision, comment),
        );
      case InspectionDocumentRetried():
        await _afterSync(
          InspectionOperation.retryingDocument,
          draft,
          emit,
          () => _repository.retryDocument(scope),
        );
      case InspectionServerVersionAccepted():
        await _run(
          InspectionOperation.refreshing,
          draft,
          emit,
          (_) => _repository.load(scope),
        );
      case InspectionRequested() || InspectionStatusRequested():
        break;
    }
  }

  Future<void> _open(Emitter<InspectionState> emit) async {
    emit(const InspectionProcessing(InspectionOperation.opening));
    InspectionDraft? cached;
    try {
      cached = await _repository.cached(scope);
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
    }
    await _synchronize(emit, cached);
  }

  Future<void> _edit(
    InspectionDraft draft,
    Emitter<InspectionState> emit,
  ) async {
    if (!draft.record.isDraft || state.conflict) return;
    emit(InspectionReady(draft: draft, isOffline: state.offline));
    try {
      await _repository.cache(scope, draft);
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(
        InspectionFailure(
          cause: 'Не удалось сохранить черновик на устройстве.',
          draft: draft,
        ),
      );
    }
  }

  Future<void> _synchronize(
    Emitter<InspectionState> emit,
    InspectionDraft? draft,
  ) => _run(InspectionOperation.synchronizing, draft, emit, (report) async {
    if (draft != null && draft.unsynced) {
      await _repository.synchronize(scope, draft, report);
    }
    return _repository.load(scope);
  });

  Future<void> _afterSync(
    InspectionOperation operation,
    InspectionDraft draft,
    Emitter<InspectionState> emit,
    Future<void> Function() action,
  ) => _run(operation, draft, emit, (report) async {
    if (draft.unsynced) await _repository.synchronize(scope, draft, report);
    await action();
    return _repository.load(scope);
  });

  Future<void> _checkStatus(
    Emitter<InspectionState> emit,
    InspectionDraft draft,
  ) async {
    if (draft.photos.isNotEmpty || state.offline || state.conflict) return;
    try {
      final record = await _repository.status(scope);
      if (record.revision != draft.record.revision) return;
      final updated = draft.unsynced
          ? draft.withRecord(record)
          : InspectionDraft.fromRecord(record);
      await _repository.cache(scope, updated);
      emit(InspectionReady(draft: updated));
    } on ApiFailure {
      // A periodic refresh should not interrupt editing.
    }
  }

  Future<void> _run(
    InspectionOperation operation,
    InspectionDraft? initial,
    Emitter<InspectionState> emit,
    Future<InspectionDraft> Function(InspectionProgress report) execute,
  ) async {
    var current = initial;
    emit(InspectionProcessing(operation, draft: initial));
    try {
      final updated = await execute((draft, {uploaded, total}) {
        current = draft;
        emit(
          InspectionProcessing(
            operation,
            draft: draft,
            photosUploaded: uploaded,
            photoTotal: total,
          ),
        );
      });
      emit(InspectionReady(draft: updated));
    } on ApiFailure catch (failure) {
      final cannotRead =
          (operation == InspectionOperation.synchronizing ||
              operation == InspectionOperation.refreshing) &&
          (failure.status == 401 || failure.status == 403 || failure.status == 404);
      emit(InspectionFailure(cause: failure, draft: cannotRead ? null : current));
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(
        InspectionFailure(
          cause: 'Не удалось завершить операцию осмотра.',
          draft: current,
        ),
      );
    }
  }
}

extension InspectionCompletion on InspectionBloc {
  Future<InspectionState> execute(InspectionEvent event) {
    final finished = stream
        .skipWhile((state) => !state.busy)
        .skip(1)
        .firstWhere((state) => !state.busy);
    add(event);
    return finished;
  }
}
