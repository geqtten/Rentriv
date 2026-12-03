import '../../../core/data/api.dart';
import '../model/workspace.dart';

sealed class WorkspaceState {
  const WorkspaceState({this.snapshot, this.point = ''});

  final WorkspaceSnapshot? snapshot;
  final String point;

  bool get loading => this is WorkspaceLoading;
  bool get offline =>
      this is WorkspaceFailed && (error?.status == 0 || (error?.status ?? 0) >= 500);
  ApiFailure? get error => switch (this) {
    WorkspaceFailed(:final cause) => cause,
    _ => null,
  };
}

final class WorkspaceIdle extends WorkspaceState {
  const WorkspaceIdle();
}

final class WorkspaceLoading extends WorkspaceState {
  const WorkspaceLoading({super.snapshot, required super.point});
}

final class WorkspaceReady extends WorkspaceState {
  const WorkspaceReady({
    required WorkspaceSnapshot super.snapshot,
    required super.point,
  });
}

final class WorkspaceFailed extends WorkspaceState {
  const WorkspaceFailed({
    required this.cause,
    super.snapshot,
    required super.point,
  });

  final ApiFailure cause;
}
