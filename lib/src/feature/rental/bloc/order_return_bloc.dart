import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/logic/bloc_transformer.dart';
import '../data/rental_repository.dart';
import '../model/rental.dart';
import 'order_return_event.dart';
import 'order_return_state.dart';

export 'order_return_event.dart';
export 'order_return_state.dart';

final class OrderReturnBloc extends Bloc<OrderReturnEvent, OrderReturnState> {
  OrderReturnBloc({required this._repository}) : super(const OrderReturnIdle()) {
    on<OrderReturnSubmitted>(_onSubmitted, transformer: sequential());
  }

  final RentalRepository _repository;
  OrderReturnRequest? _request;
  String? _requestKey;

  Future<void> _onSubmitted(OrderReturnSubmitted event, Emitter<OrderReturnState> emit) async {
    if (state is OrderReturnCreated) return;
    if (event.request != _request) {
      _request = event.request;
      _requestKey = const Uuid().v4();
    }
    emit(const OrderReturnSubmitting());
    try {
      final inspection = await _repository.createOrderReturn(event.request, _requestKey!);
      emit(OrderReturnCreated(inspection));
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(OrderReturnFailed(error));
    }
  }
}
