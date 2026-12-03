import '../model/inspection.dart';

sealed class InspectionEvent {
  const InspectionEvent();
}

final class InspectionRequested extends InspectionEvent {
  const InspectionRequested();
}

final class InspectionSyncRequested extends InspectionEvent {
  const InspectionSyncRequested();
}

final class InspectionStatusRequested extends InspectionEvent {
  const InspectionStatusRequested();
}

final class InspectionNotesChanged extends InspectionEvent {
  const InspectionNotesChanged(this.notes);
  final String notes;
}

final class InspectionConditionChanged extends InspectionEvent {
  const InspectionConditionChanged(this.condition);
  final String condition;
}

final class InspectionAnswerChanged extends InspectionEvent {
  const InspectionAnswerChanged(this.item, this.answer);
  final String item, answer;
}

final class InspectionKitChecked extends InspectionEvent {
  const InspectionKitChecked(this.item, this.present);
  final String item;
  final bool present;
}

final class InspectionPhotoSelected extends InspectionEvent {
  const InspectionPhotoSelected(this.selection);
  final InspectionPhotoSelection selection;
}

final class InspectionConfirmed extends InspectionEvent {
  const InspectionConfirmed();
}

final class InspectionCancelled extends InspectionEvent {
  const InspectionCancelled();
}

final class InspectionComparisonRequested extends InspectionEvent {
  const InspectionComparisonRequested();
}

final class InspectionDocumentRetried extends InspectionEvent {
  const InspectionDocumentRetried();
}

final class InspectionFindingReviewed extends InspectionEvent {
  const InspectionFindingReviewed({
    required this.findingId,
    required this.decision,
    required this.comment,
  });
  final String findingId, comment;
  final FindingDecision decision;
}

final class InspectionServerVersionAccepted extends InspectionEvent {
  const InspectionServerVersionAccepted();
}
