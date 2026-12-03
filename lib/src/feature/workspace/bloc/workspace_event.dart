sealed class WorkspaceEvent {
  const WorkspaceEvent();
}

final class WorkspaceRequested extends WorkspaceEvent {
  const WorkspaceRequested({this.point, this.organizationId});

  final String? point;
  final String? organizationId;
}

final class WorkspaceCleared extends WorkspaceEvent {
  const WorkspaceCleared();
}
