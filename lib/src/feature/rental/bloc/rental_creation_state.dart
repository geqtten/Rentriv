import '../model/rental.dart';

sealed class RentalCreationState {
  const RentalCreationState();
}

final class RentalCreationIdle extends RentalCreationState {
  const RentalCreationIdle();
}

final class RentalCreationSubmitting extends RentalCreationState {
  const RentalCreationSubmitting();
}

final class RentalCreated extends RentalCreationState {
  const RentalCreated(this.rental);
  final Rental rental;
}

final class RentalCreationFailed extends RentalCreationState {
  const RentalCreationFailed(this.error);
  final Object error;
}
