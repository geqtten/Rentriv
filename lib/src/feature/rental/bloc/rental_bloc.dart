import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/data/api.dart';
import '../../../core/logic/bloc_transformer.dart';
import '../data/rental_repository.dart';
import '../model/rental.dart';
import 'rental_event.dart';
import 'rental_state.dart';

export 'rental_event.dart';
export 'rental_state.dart';

final class RentalBloc extends Bloc<RentalEvent, RentalState> {
  RentalBloc({
    required this.id,
    required this._repository,
    Rental? cached,
  }) : super(RentalLoading(rental: cached)) {
    on<RentalEvent>(_handle, transformer: sequential());
  }

  final String id;
  final RentalRepository _repository;
  final _pendingKeys = <String, String>{};

  Future<void> _handle(RentalEvent event, Emitter<RentalState> emit) async {
    final rental = state.rental;
    try {
      switch (event) {
        case RentalRequested():
          emit(RentalLoading(rental: rental));
          emit(RentalReady(rental: await _repository.get(id)));
        case RentalInspectionRequested(:final item, :final kind):
          if (rental == null) return;
          final existingId = item.inspectionId(kind);
          if (existingId != null) {
            emit(RentalInspectionOpened(existingId, rental: rental));
            return;
          }
          emit(RentalLoading(rental: rental));
          final id = await _repository.startInspection(
            rentalId: this.id,
            itemId: item.id,
            kind: kind,
            key: _pendingKeys.putIfAbsent(item.id, const Uuid().v4),
          );
          _pendingKeys.remove(item.id);
          emit(RentalInspectionOpened(id, rental: rental));
      }
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      final forbidden =
          error is ApiFailure &&
          (error.status == 401 || error.status == 403 || error.status == 404);
      emit(RentalFailure(error, rental: forbidden ? null : rental));
    }
  }
}
