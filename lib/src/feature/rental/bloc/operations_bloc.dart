import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/logic/bloc_transformer.dart';
import '../data/rental_repository.dart';
import '../model/rental.dart';
import 'operations_event.dart';
import 'operations_state.dart';

export 'operations_event.dart';
export 'operations_state.dart';

final class OperationsBloc extends Bloc<OperationsEvent, OperationsState> {
  OperationsBloc({required this._repository}) : super(OperationsLoading(const [])) {
    on<OperationsEvent>(_handle, transformer: sequential());
  }

  final RentalRepository _repository;
  OperationsRequested? _request;

  Future<void> _handle(
    OperationsEvent event,
    Emitter<OperationsState> emit,
  ) async {
    final List<RentalOperation> previous;
    switch (event) {
      case OperationsRequested():
        _request = event;
        previous = const [];
      case OperationsNextPageRequested():
        if (state case OperationsReady(hasMore: false)) return;
        previous = state.items;
    }
    final request = _request;
    if (request == null) return;
    emit(OperationsLoading(previous));
    try {
      final result = await _repository.operations(
        point: request.point,
        query: request.search,
        kind: request.kind,
        offset: previous.length,
      );
      emit(
        OperationsReady([
          ...previous,
          ...result,
        ], hasMore: result.length == 100),
      );
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(OperationsFailure(previous, error));
    }
  }
}
