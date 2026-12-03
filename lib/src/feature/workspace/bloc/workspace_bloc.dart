import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/data/api.dart';
import '../../../core/logic/bloc_transformer.dart';
import '../data/workspace_repository.dart';
import 'workspace_event.dart';
import 'workspace_state.dart';

export 'workspace_event.dart';
export 'workspace_state.dart';

final class WorkspaceBloc extends Bloc<WorkspaceEvent, WorkspaceState> {
  WorkspaceBloc({required this._repository}) : super(const WorkspaceIdle()) {
    on<WorkspaceEvent>(_handle, transformer: sequential());
  }

  final WorkspaceRepository _repository;

  Future<void> _handle(
    WorkspaceEvent event,
    Emitter<WorkspaceState> emit,
  ) async {
    if (event is WorkspaceCleared) {
      emit(const WorkspaceIdle());
      return;
    }
    final request = event as WorkspaceRequested;
    final point = request.point ?? state.point;
    var cached = request.organizationId == null && point == state.point ? state.snapshot : null;
    emit(WorkspaceLoading(snapshot: cached, point: point));
    try {
      if (cached == null && request.organizationId == null) {
        try {
          cached = await _repository.cached(point);
        } on Object {
          // A storage error does not prevent requesting the live workspace.
        }
        if (cached != null) {
          emit(WorkspaceLoading(snapshot: cached, point: point));
        }
      }
      final data = await _repository.load(
        point,
        organizationId: request.organizationId,
      );
      emit(WorkspaceReady(snapshot: data, point: point));
    } on ApiFailure catch (error) {
      final offline = error.status == 0 || error.status >= 500;
      emit(
        WorkspaceFailed(
          cause: error,
          point: point,
          snapshot: offline ? cached : null,
        ),
      );
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(
        WorkspaceFailed(
          cause: const ApiFailure('Рабочее пространство недоступно.', 500),
          point: point,
          snapshot: cached,
        ),
      );
    }
  }
}

extension WorkspaceRefresh on WorkspaceBloc {
  Future<void> refresh() async {
    if (isClosed) return;
    final finished = stream.firstWhere((state) => !state.loading);
    if (!state.loading) add(const WorkspaceRequested());
    await finished;
  }
}
