import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/data/api.dart';
import '../../../core/logic/bloc_transformer.dart';
import '../data/catalog_repository.dart';
import '../model/equipment.dart';
import 'equipment_event.dart';
import 'equipment_state.dart';

export 'equipment_event.dart';
export 'equipment_state.dart';

final class EquipmentBloc extends Bloc<EquipmentEvent, EquipmentState> {
  EquipmentBloc({
    required this._repository,
    required this._id,
    Equipment? cached,
  }) : super(EquipmentLoading(cached)) {
    on<EquipmentEvent>(_handle, transformer: sequential());
  }

  final CatalogRepository _repository;
  final String _id;

  Future<void> _handle(
    EquipmentEvent event,
    Emitter<EquipmentState> emit,
  ) async {
    final cached = state.equipment;
    emit(EquipmentLoading(cached));
    try {
      if (event case EquipmentConditionChanged(:final condition)) {
        await _repository.changeCondition(_id, condition);
      }
      emit(EquipmentReady(await _repository.equipment(_id)));
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      final allowedCache = error is! ApiFailure || error.status == 0 || error.status >= 500;
      emit(EquipmentFailure(error, allowedCache ? cached : null));
    }
  }
}
