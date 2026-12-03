import '../model/rental.dart';

sealed class OrderReturnEvent {
  const OrderReturnEvent();
}

final class OrderReturnSubmitted extends OrderReturnEvent {
  const OrderReturnSubmitted(this.request);
  final OrderReturnRequest request;
}
