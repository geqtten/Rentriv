import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../../session/data/session_repository.dart';
import '../model/inspection.dart';
import '../model/inspection_draft.dart';
import 'inspection_data_source.dart';

typedef InspectionProgress = void Function(
  InspectionDraft draft, {
  int? uploaded,
  int? total,
});

abstract interface class InspectionRepository {
  InspectionScope scope(String id);
  Future<InspectionDraft?> cached(InspectionScope scope);
  Future<List<LocalInspectionSummary>> drafts();
  Future<void> cache(InspectionScope scope, InspectionDraft draft);
  Future<InspectionDraft> load(InspectionScope scope);
  Future<InspectionRecord> status(InspectionScope scope);
  Future<InspectionDraft> synchronize(
    InspectionScope scope,
    InspectionDraft draft,
    InspectionProgress report,
  );
  Future<InspectionDraft> confirm(
    InspectionScope scope,
    InspectionDraft draft,
    InspectionProgress report,
  );
  Future<InspectionDraft> cancel(InspectionScope scope, InspectionDraft draft);
  Future<void> requestComparison(InspectionScope scope);
  Future<void> retryDocument(InspectionScope scope);
  Future<void> reviewFinding(
    String id,
    FindingDecision decision,
    String comment,
  );
  Future<String> createCorrection(String id, String reason, String key);
  Future<Uint8List> photo(String id);
  Future<Uint8List> document(String id);
  Future<String> shareDocument(String id, {bool forReview = false});
  Future<void> revokeDocumentLinks(String id);
}

final class InspectionRepositoryImpl implements InspectionRepository {
  const InspectionRepositoryImpl({
    required InspectionLocalDataSource localDataSource,
    required InspectionRemoteDataSource remoteDataSource,
    required SessionRepository sessionRepository,
  }) : _local = localDataSource,
       _remote = remoteDataSource,
       _session = sessionRepository;

  final InspectionLocalDataSource _local;
  final InspectionRemoteDataSource _remote;
  final SessionRepository _session;
  static const _id = Uuid();

  @override
  InspectionScope scope(String id) {
    final session = _session.session;
    return InspectionScope(
      userId: session?.userId ?? '',
      organizationId: session?.organizationId ?? '',
      inspectionId: id,
    );
  }

  @override
  Future<List<LocalInspectionSummary>> drafts() {
    final session = _session.session;
    final organizationId = session?.organizationId;
    if (session == null || organizationId == null) return Future.value([]);
    return _local.drafts(session.userId, organizationId);
  }

  @override
  Future<InspectionDraft?> cached(InspectionScope scope) => _local.read(scope);

  @override
  Future<void> cache(InspectionScope scope, InspectionDraft draft) => _local.write(scope, draft);

  @override
  Future<InspectionDraft> load(InspectionScope scope) async {
    final draft = InspectionDraft.fromRecord(await status(scope));
    await cache(scope, draft);
    return draft;
  }

  @override
  Future<InspectionRecord> status(InspectionScope scope) => _remote.get(scope.inspectionId);

  @override
  Future<InspectionDraft> synchronize(
    InspectionScope scope,
    InspectionDraft draft,
    InspectionProgress report,
  ) async {
    final id = scope.inspectionId;
    var current = draft;
    while (current.fieldsChanged || current.pendingFields != null) {
      final pending =
          current.pendingFields ??
          PendingFields(
            fields: current.fields,
            revision: current.record.revision,
            key: _id.v4(),
          );
      current = current.prepareFields(pending);
      await cache(scope, current);
      report(current);
      final saved = await _remote.saveFields(id, pending);
      current = current.acceptFields(saved);
      await cache(scope, current);
      report(current);
    }
    final angles = current.photos.keys.toList();
    for (final (index, angle) in angles.indexed) {
      final queued = current.photos[angle]!;
      final photo = queued.revision == null ? queued.withRevision(current.record.revision) : queued;
      current = current.addPhoto(angle, photo);
      await cache(scope, current);
      report(current, uploaded: index, total: angles.length);
      final reply = await _remote.uploadPhoto(id, angle, photo);
      current = current.acceptPhoto(
        InspectionPhoto(id: reply.id, angle: angle),
        reply.revision,
        notes: reply.notes,
      );
      await cache(scope, current);
      report(current, uploaded: index + 1, total: angles.length);
    }
    return current;
  }

  @override
  Future<InspectionDraft> confirm(
    InspectionScope scope,
    InspectionDraft draft,
    InspectionProgress report,
  ) async {
    final synced = await synchronize(scope, draft, report);
    final key = synced.confirmKey ?? _id.v4();
    final pending = synced.prepareConfirmation(key);
    await cache(scope, pending);
    report(pending);
    final confirmed = await _remote.confirm(
      scope.inspectionId,
      synced.record.revision,
      key,
    );
    final result = InspectionDraft.fromRecord(confirmed);
    await cache(scope, result);
    return result;
  }

  @override
  Future<InspectionDraft> cancel(
    InspectionScope scope,
    InspectionDraft draft,
  ) async {
    await _remote.cancel(scope.inspectionId, draft.record.revision);
    return load(scope);
  }

  @override
  Future<void> requestComparison(InspectionScope scope) =>
      _remote.requestComparison(scope.inspectionId);

  @override
  Future<void> retryDocument(InspectionScope scope) => _remote.retryDocument(scope.inspectionId);

  @override
  Future<void> reviewFinding(
    String id,
    FindingDecision decision,
    String comment,
  ) => _remote.reviewFinding(id, decision, comment);

  @override
  Future<String> createCorrection(String id, String reason, String key) =>
      _remote.createCorrection(id, reason, key);

  @override
  Future<Uint8List> photo(String id) => _remote.photo(id);

  @override
  Future<Uint8List> document(String id) => _remote.document(id);

  @override
  Future<String> shareDocument(String id, {bool forReview = false}) =>
      _remote.shareDocument(id, forReview: forReview);

  @override
  Future<void> revokeDocumentLinks(String id) => _remote.revokeDocumentLinks(id);
}
