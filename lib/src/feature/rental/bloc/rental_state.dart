import '../model/rental.dart';

sealed class RentalState {
  const RentalState({this.rental});
  final Rental? rental;
}

final class RentalLoading extends RentalState {
  const RentalLoading({super.rental});
}

final class RentalReady extends RentalState {
  const RentalReady({required Rental super.rental});
}

final class RentalFailure extends RentalState {
  const RentalFailure(this.error, {super.rental});
  final Object error;
}

final class RentalInspectionOpened extends RentalState {
  const RentalInspectionOpened(
    this.inspectionId, {
    required Rental super.rental,
  });
  final String inspectionId;
}
