import '../../inspection/model/inspection.dart';
import '../model/rental.dart';

sealed class RentalEvent {
  const RentalEvent();
}

final class RentalRequested extends RentalEvent {
  const RentalRequested();
}

final class RentalInspectionRequested extends RentalEvent {
  const RentalInspectionRequested(this.item, this.kind);
  final RentalItem item;
  final InspectionKind kind;
}
