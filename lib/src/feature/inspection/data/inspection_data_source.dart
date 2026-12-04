import 'dart:convert';
import 'dart:typed_data';

import '../../../core/data/api.dart';
import '../../../core/data/json.dart';
import '../../../core/data/local_store.dart';
import '../model/inspection.dart';
import '../model/inspection_draft.dart';

abstract interface class InspectionLocalDataSource {
  Future<InspectionDraft?> read(InspectionScope scope);
  Future<void> write(InspectionScope scope, InspectionDraft draft);
  Future<List<LocalInspectionSummary>> drafts(
    String userId,
    String organizationId,
  );
}

final class InspectionLocalDataSourceImpl implements InspectionLocalDataSource {
  InspectionLocalDataSourceImpl(this._store);
  final LocalStore _store;
  Future<void> _indexWrites = Future.value();

  String _key(InspectionScope scope) =>
      'inspection:${scope.userId}:${scope.organizationId}:${scope.inspectionId}';

  String _index(String userId, String organizationId) => 'draft-index:$userId:$organizationId';

  @override
  Future<InspectionDraft?> read(InspectionScope scope) async {
    final raw = await _store.read(_key(scope));
    return raw == null ? null : InspectionDraft.fromJson(object(jsonDecode(raw)));
  }

  @override
  Future<void> write(InspectionScope scope, InspectionDraft draft) async {
    await _store.write(_key(scope), jsonEncode(draft.toJson()));
    final index = _index(scope.userId, scope.organizationId);
    final queued = _indexWrites.then((_) async {
      final raw = await _store.read(index);
      final items = raw == null ? <String, dynamic>{} : object(jsonDecode(raw));
      final record = draft.record;
      if (record.isDraft) {
        items[record.id] = LocalInspectionSummary.fromRecord(record).toJson();
      } else {
        items.remove(record.id);
      }
      await _store.write(index, jsonEncode(items));
    });
    _indexWrites = queued.catchError((Object _) {});
    await queued;
  }

  @override
  Future<List<LocalInspectionSummary>> drafts(
    String userId,
    String organizationId,
  ) async {
    await _indexWrites;
    final raw = await _store.read(_index(userId, organizationId));
    if (raw == null) return [];
    return object(jsonDecode(raw)).values
        .map((row) => LocalInspectionSummary.fromJson(object(row)))
        .toList()
        .reversed
        .toList();
  }
}

abstract interface class InspectionRemoteDataSource {
  Future<InspectionRecord> get(String id);
  Future<InspectionRecord> saveFields(String id, PendingFields pending);
  Future<({String id, int revision, String? notes})> uploadPhoto(
    String id,
    String angle,
    PendingPhoto photo,
  );
  Future<InspectionRecord> confirm(String id, int revision, String key);
  Future<void> cancel(String id, int revision);
  Future<void> requestComparison(String id);
  Future<void> retryDocument(String id);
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

final class InspectionRemoteDataSourceImpl implements InspectionRemoteDataSource {
  const InspectionRemoteDataSourceImpl(this._api);
  final Api _api;

  @override
  Future<InspectionRecord> get(String id) async =>
      InspectionRecord.fromJson(object(await _api.json('/inspections/$id')));

  @override
  Future<InspectionRecord> saveFields(String id, PendingFields pending) async =>
      InspectionRecord.fromJson(
        await _mutate(
          '/inspections/$id',
          {...pending.fields.toJson(), 'revision': pending.revision},
          method: 'PATCH',
          key: pending.key,
        ),
      );

  @override
  Future<({String id, int revision, String? notes})> uploadPhoto(
    String id,
    String angle,
    PendingPhoto photo,
  ) async {
    final result = await _mutate('/inspections/$id/photos', {
      'data': photo.data,
      'source': photo.source.name,
      'captured_at': photo.capturedAt.toIso8601String(),
      'angle': angle,
      'revision': photo.revision,
    }, key: photo.key);
    return (
      id: result['id'] as String,
      revision: result['revision'] as int,
      notes: result['notes'] as String?,
    );
  }

  @override
  Future<InspectionRecord> confirm(String id, int revision, String key) async =>
      InspectionRecord.fromJson(
        await _mutate('/inspections/$id/confirm', {
          'revision': revision,
        }, key: key),
      );

  @override
  Future<void> cancel(String id, int revision) async {
    await _mutate('/inspections/$id/cancel', {'revision': revision});
  }

  @override
  Future<void> requestComparison(String id) async {
    await _mutate('/inspections/$id/ai-jobs', {});
  }

  @override
  Future<void> retryDocument(String id) async {
    await _mutate('/inspections/$id/document/retry', {});
  }

  @override
  Future<void> reviewFinding(
    String id,
    FindingDecision decision,
    String comment,
  ) async {
    await _mutate('/ai-findings/$id', {
      'review_status': decision.name,
      'comment': comment,
    }, method: 'PATCH');
  }

  @override
  Future<String> createCorrection(String id, String reason, String key) async =>
      (await _mutate('/inspections/$id/corrections', {
            'reason': reason,
          }, key: key))['id']
          as String;

  @override
  Future<Uint8List> photo(String id) => _api.bytes('/photos/$id');

  @override
  Future<Uint8List> document(String id) => _api.bytes('/inspections/$id/document');

  @override
  Future<String> shareDocument(String id, {bool forReview = false}) async {
    final link = forReview ? 'review-links' : 'links';
    final reply = await _mutate('/inspections/$id/document/$link', {});
    return Uri.parse(_api.base).resolve(reply['path'] as String).toString();
  }

  @override
  Future<void> revokeDocumentLinks(String id) async {
    await _mutate('/inspections/$id/document/links', {}, method: 'DELETE');
  }

  Future<Json> _mutate(
    String path,
    Json body, {
    String method = 'POST',
    String? key,
  }) async => object(await _api.json(path, method: method, body: body, key: key));
}
