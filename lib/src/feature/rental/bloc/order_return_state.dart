sealed class OrderReturnState {
  const OrderReturnState();
}

final class OrderReturnIdle extends OrderReturnState {
  const OrderReturnIdle();
}

final class OrderReturnSubmitting extends OrderReturnState {
  const OrderReturnSubmitting();
}

final class OrderReturnCreated extends OrderReturnState {
  const OrderReturnCreated(this.inspectionId);
  final String inspectionId;
}

final class OrderReturnFailed extends OrderReturnState {
  const OrderReturnFailed(this.error);
  final Object error;
}
