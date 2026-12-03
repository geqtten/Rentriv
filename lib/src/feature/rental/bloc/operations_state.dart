import '../model/rental.dart';

sealed class OperationsState {
  OperationsState(Iterable<RentalOperation> items) : items = List.unmodifiable(items);
  final List<RentalOperation> items;
}

final class OperationsLoading extends OperationsState {
  OperationsLoading(super.items);
}

final class OperationsReady extends OperationsState {
  OperationsReady(super.items, {required this.hasMore});
  final bool hasMore;
}

final class OperationsFailure extends OperationsState {
  OperationsFailure(super.items, this.error);
  final Object error;
}
