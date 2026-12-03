import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/logic/bloc_transformer.dart';
import '../data/rental_repository.dart';
import '../model/rental.dart';
import 'rental_creation_event.dart';
import 'rental_creation_state.dart';

export 'rental_creation_event.dart';
export 'rental_creation_state.dart';

final class RentalCreationBloc extends Bloc<RentalCreationEvent, RentalCreationState> {
  RentalCreationBloc({required this._repository}) : super(const RentalCreationIdle()) {
    on<RentalSubmitted>(_onSubmitted, transformer: sequential());
  }

  final RentalRepository _repository;
  RentalRequest? _previous;
  String? _key;

  Future<void> _onSubmitted(
    RentalSubmitted event,
    Emitter<RentalCreationState> emit,
  ) async {
    if (state is RentalCreated) return;
    final request = event.request;
    final previous = _previous;
    if (previous == null ||
        request.contract != previous.contract ||
        request.customer != previous.customer ||
        request.due != previous.due ||
        !listEquals(request.equipmentIds, previous.equipmentIds)) {
      _key = const Uuid().v4();
      _previous = request;
    }
    emit(const RentalCreationSubmitting());
    try {
      final result = await _repository.create(request, _key!);
      emit(RentalCreated(result));
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(RentalCreationFailed(error));
    }
  }
}
