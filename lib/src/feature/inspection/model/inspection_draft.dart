import 'dart:convert';
import 'dart:typed_data';

import '../../../core/data/json.dart';
import 'inspection.dart';

final class InspectionDraft {
  InspectionDraft({
    required this.record,
    required this.fields,
    Map<String, PendingPhoto> photos = const {},
    this.pendingFields,
    this.confirmKey,
  }) : photos = Map.unmodifiable(photos);

  factory InspectionDraft.fromRecord(InspectionRecord record) =>
      InspectionDraft(record: record, fields: record.fields);

  factory InspectionDraft.fromJson(Json json) => InspectionDraft(
    record: InspectionRecord.fromJson(object(json['remote'])),
    fields: InspectionFields.fromJson(object(json['fields'])),
    photos: object(json['photos']).map(
      (angle, photo) => MapEntry(angle, PendingPhoto.fromJson(object(photo))),
    ),
    pendingFields: json['pending_fields'] == null
        ? null
        : PendingFields.fromJson(object(json['pending_fields'])),
    confirmKey: json['confirm_key'] as String?,
  );

  final InspectionRecord record;
  final InspectionFields fields;
  final Map<String, PendingPhoto> photos;
  final PendingFields? pendingFields;
  final String? confirmKey;

  bool get fieldsChanged => record.isDraft && !fields.sameAs(record.fields);
  bool get unsynced => fieldsChanged || photos.isNotEmpty || pendingFields != null;

  InspectionDraft edit(InspectionFields fields) => InspectionDraft(
    record: record,
    fields: fields,
    photos: photos,
    pendingFields: pendingFields,
  );

  InspectionDraft addPhoto(String angle, PendingPhoto photo) => InspectionDraft(
    record: record,
    fields: fields,
    photos: {...photos, angle: photo},
    pendingFields: pendingFields,
  );

  InspectionDraft prepareFields(PendingFields pending) => InspectionDraft(
    record: record,
    fields: fields,
    photos: photos,
    pendingFields: pending,
    confirmKey: confirmKey,
  );

  InspectionDraft acceptFields(InspectionRecord saved) => InspectionDraft(
    record: saved,
    fields: fields.notes.trim() == saved.fields.notes
        ? fields.withNotes(saved.fields.notes)
        : fields,
    photos: photos,
    confirmKey: confirmKey,
  );

  InspectionDraft withRecord(InspectionRecord updated) => InspectionDraft(
    record: updated,
    fields: fields,
    photos: photos,
    pendingFields: pendingFields,
    confirmKey: confirmKey,
  );

  InspectionDraft acceptPhoto(InspectionPhoto photo, int revision, {String? notes}) =>
      InspectionDraft(
        record: record.withUploadedPhoto(photo, revision, notes: notes),
        fields: notes == null ? fields : fields.withNotes(notes),
        photos: {...photos}..remove(photo.angle),
        pendingFields: pendingFields,
        confirmKey: confirmKey,
      );

  InspectionDraft prepareConfirmation(String key) => InspectionDraft(
    record: record,
    fields: fields,
    photos: photos,
    pendingFields: pendingFields,
    confirmKey: key,
  );

  Json toJson() => {
    'remote': record.toJson(),
    'fields': fields.toJson(),
    'photos': photos.map((angle, photo) => MapEntry(angle, photo.toJson())),
    'pending_fields': pendingFields?.toJson(),
    'confirm_key': confirmKey,
  };
}

final class PendingFields {
  const PendingFields({
    required this.fields,
    required this.revision,
    required this.key,
  });

  factory PendingFields.fromJson(Json json) {
    final body = object(json['body']);
    return PendingFields(
      fields: InspectionFields.fromJson(body),
      revision: body['revision'] as int,
      key: json['key'] as String,
    );
  }

  final InspectionFields fields;
  final int revision;
  final String key;

  Json toJson() => {
    'body': {...fields.toJson(), 'revision': revision},
    'key': key,
  };
}

final class PendingPhoto {
  const PendingPhoto({
    required this.data,
    required this.source,
    required this.capturedAt,
    required this.key,
    this.revision,
  });

  factory PendingPhoto.fromSelection(
    InspectionPhotoSelection selection,
    String key,
  ) => PendingPhoto(
    data: base64Encode(selection.bytes),
    source: selection.source,
    capturedAt: DateTime.now().toUtc(),
    key: key,
  );

  factory PendingPhoto.fromJson(Json json) => PendingPhoto(
    data: json['data'] as String,
    source: PhotoSource.values.byName(json['source'] as String),
    capturedAt: DateTime.parse(json['captured_at'] as String),
    key: json['key'] as String,
    revision: json['revision'] as int?,
  );

  final String data;
  final PhotoSource source;
  final DateTime capturedAt;
  final String key;
  final int? revision;

  Uint8List get bytes => base64Decode(data);

  PendingPhoto withRevision(int revision) => PendingPhoto(
    data: data,
    source: source,
    capturedAt: capturedAt,
    key: key,
    revision: revision,
  );

  Json toJson() => {
    'data': data,
    'source': source.name,
    'captured_at': capturedAt.toIso8601String(),
    'key': key,
    'revision': ?revision,
  };
}

final class LocalInspectionSummary {
  const LocalInspectionSummary({
    required this.id,
    required this.name,
    required this.inventoryNumber,
    required this.kind,
    required this.locationName,
  });

  factory LocalInspectionSummary.fromJson(Json json) => LocalInspectionSummary(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    inventoryNumber: json['number'] as String? ?? '',
    kind: InspectionKind.fromValue(json['kind']),
    locationName: json['location'] as String? ?? '',
  );

  factory LocalInspectionSummary.fromRecord(InspectionRecord record) => LocalInspectionSummary(
    id: record.id,
    name: record.equipmentName,
    inventoryNumber: record.inventoryNumber,
    kind: record.kind,
    locationName: record.locationName,
  );

  final String id, name, inventoryNumber, locationName;
  final InspectionKind kind;

  Json toJson() => {
    'id': id,
    'name': name,
    'number': inventoryNumber,
    'kind': kind.value,
    'location': locationName,
  };
}

final class InspectionScope {
  const InspectionScope({
    required this.userId,
    required this.organizationId,
    required this.inspectionId,
  });
  final String userId, organizationId, inspectionId;
}
