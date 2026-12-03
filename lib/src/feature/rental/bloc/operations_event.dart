import '../../inspection/model/inspection.dart';

sealed class OperationsEvent {
  const OperationsEvent();
}

final class OperationsRequested extends OperationsEvent {
  const OperationsRequested({
    required this.point,
    required this.search,
    this.kind,
  });
  final String point, search;
  final InspectionKind? kind;
}

final class OperationsNextPageRequested extends OperationsEvent {
  const OperationsNextPageRequested();
}
