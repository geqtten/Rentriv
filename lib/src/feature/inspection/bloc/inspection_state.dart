import '../../../core/data/api.dart';
import '../model/inspection.dart';
import '../model/inspection_draft.dart';

enum InspectionOperation {
  opening,
  saving,
  synchronizing,
  refreshing,
  confirming,
  cancelling,
  comparing,
  reviewing,
  retryingDocument,
}

sealed class InspectionState {
  const InspectionState({this.draft});

  final InspectionDraft? draft;
  InspectionRecord? get record => draft?.record;
  bool get busy => this is InspectionProcessing;
  bool get unsynced => draft?.unsynced ?? false;
  String? get error => switch (this) {
    InspectionFailure(:final cause) => cause.toString(),
    _ => null,
  };
  bool get offline => switch (this) {
    InspectionFailure(cause: ApiFailure(status: 0)) => true,
    InspectionReady(:final isOffline) => isOffline,
    _ => false,
  };
  bool get conflict => switch (this) {
    InspectionFailure(
      cause: ApiFailure(code: 'version_conflict' || 'locked_inspection'),
    ) =>
      true,
    _ => false,
  };
}

final class InspectionIdle extends InspectionState {
  const InspectionIdle();
}

final class InspectionProcessing extends InspectionState {
  const InspectionProcessing(
    this.operation, {
    super.draft,
    this.photosUploaded,
    this.photoTotal,
  });

  final InspectionOperation operation;
  final int? photosUploaded, photoTotal;
}

final class InspectionReady extends InspectionState {
  const InspectionReady({
    required InspectionDraft super.draft,
    this.isOffline = false,
  });

  final bool isOffline;
}

final class InspectionFailure extends InspectionState {
  const InspectionFailure({required this.cause, super.draft});

  final Object cause;
}
