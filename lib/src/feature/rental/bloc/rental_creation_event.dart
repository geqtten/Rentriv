import '../model/rental.dart';

sealed class RentalCreationEvent {
  const RentalCreationEvent();
}

final class RentalSubmitted extends RentalCreationEvent {
  const RentalSubmitted(this.request);
  final RentalRequest request;
}
