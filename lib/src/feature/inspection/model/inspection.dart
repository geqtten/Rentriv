import 'package:flutter/foundation.dart' show mapEquals, Uint8List;

import '../../../core/data/immutable_json.dart';
import '../../../core/data/json.dart';

enum InspectionKind {
  issue('issue', 'Выдача', 'I'),
  returnOfEquipment('return', 'Возврат', 'R'),
  orderReturn('order_return', 'Возврат заказа', 'OR');

  const InspectionKind(this.value, this.label, this.actSuffix);
  final String value, label, actSuffix;

  static InspectionKind fromValue(Object? value) =>
      values.firstWhere((kind) => kind.value == value);
}

enum InspectionStatus { draft, confirmed, cancelled }

enum FindingDecision { accepted, rejected, uncertain }

enum PhotoSource { camera, gallery }

final class InspectionFields {
  InspectionFields({
    required this.notes,
    required this.condition,
    required Map<String, String> checklist,
    required Map<String, bool?> kit,
  }) : checklist = Map.unmodifiable(checklist),
       kit = Map.unmodifiable(kit);

  factory InspectionFields.fromJson(Json json) => InspectionFields(
    notes: json['notes'] as String? ?? '',
    condition: json['condition'] as String? ?? 'available',
    checklist: object(json['checklist']).cast<String, String>(),
    kit: object(json['kit']).cast<String, bool?>(),
  );

  final String notes;
  final String condition;
  final Map<String, String> checklist;
  final Map<String, bool?> kit;

  InspectionFields withNotes(String value) => InspectionFields(
    notes: value,
    condition: condition,
    checklist: checklist,
    kit: kit,
  );
  InspectionFields withCondition(String value) => InspectionFields(
    notes: notes,
    condition: value,
    checklist: checklist,
    kit: kit,
  );
  InspectionFields withAnswer(String item, String answer) => InspectionFields(
    notes: notes,
    condition: condition,
    checklist: {...checklist, item: answer},
    kit: kit,
  );
  InspectionFields withKitCheck(String item, bool present) => InspectionFields(
    notes: notes,
    condition: condition,
    checklist: checklist,
    kit: {...kit, item: present},
  );

  bool sameAs(InspectionFields other) =>
      notes == other.notes &&
      condition == other.condition &&
      mapEquals(checklist, other.checklist) &&
      mapEquals(kit, other.kit);

  Json toJson() => {
    'notes': notes,
    'condition': condition,
    'checklist': checklist,
    'kit': kit,
  };
}

final class InspectionRecord {
  InspectionRecord.fromJson(Json json)
    : _json = immutableJson(json),
      fields = InspectionFields.fromJson(json),
      revision = json['revision'] as int,
      id = json['id'] as String,
      kind = InspectionKind.fromValue(json['kind']),
      status = InspectionStatus.values.byName(json['status'] as String);

  final Json _json;
  final String id;
  final int revision;
  final InspectionKind kind;
  final InspectionStatus status;
  final InspectionFields fields;

  Json toJson() => _json;
  bool get isDraft => status == InspectionStatus.draft;
  String get itemId => _json['item_id'] as String;
  String get orderReference => _json['external_ref'] as String? ?? '';
  String get sku => _json['sku'] as String? ?? '';
  int get quantity => _json['quantity'] as int? ?? 1;
  String get equipmentName => _json['equipment_name'] as String? ?? '';
  String get inventoryNumber => _json['inventory_no'] as String? ?? '';
  String get locationName => _json['location_name'] as String? ?? '';
  String get operatorName => _json['operator'] as String? ?? '';
  String? get confirmedAt => _json['confirmed_at'] as String?;
  String? get previousId => _json['previous_id'] as String?;
  String? get reason => _json['reason'] as String?;
  int get version => _json['version'] as int? ?? 1;
  String? get documentStatus => _json['document_state'] as String?;
  Json get customerReview => object(_json['customer_review']);
  String? get customerReviewDecision => customerReview['decision'] as String?;
  String? get customerReviewDate => customerReview['responded_at'] as String?;
  String get customerReviewRemarks => customerReview['remarks'] as String? ?? '';
  List<String> get angles => strings(_json['angles']);
  List<String> get checklistLabels => strings(_json['checklist_schema']);
  Map<String, bool?> get issueKit => object(_json['before_kit']).cast<String, bool?>();
  List<InspectionPhoto> get photos =>
      rows(_json['photos']).map(InspectionPhoto.fromJson).toList(growable: false);
  List<InspectionPhoto> get issuePhotos =>
      rows(_json['before_photos']).map(InspectionPhoto.fromJson).toList(growable: false);
  List<InspectionFinding> get acceptedFindings =>
      rows(_json['accepted_findings']).map(InspectionFinding.fromJson).toList(growable: false);
  InspectionComparison? get comparison =>
      _json['ai'] == null ? null : InspectionComparison.fromJson(object(_json['ai']));

  InspectionRecord withUploadedPhoto(InspectionPhoto photo, int revision, {String? notes}) =>
      InspectionRecord.fromJson({
        ..._json,
        'revision': revision,
        'notes': notes ?? fields.notes,
        'photos': [
          ...photos.where((old) => old.angle != photo.angle).map((photo) => photo.toJson()),
          photo.toJson(),
        ],
        'ai': null,
      });
}

final class InspectionPhoto {
  const InspectionPhoto({required this.id, required this.angle});

  factory InspectionPhoto.fromJson(Json json) =>
      InspectionPhoto(id: json['id'] as String, angle: json['angle'] as String);

  final String id, angle;

  Json toJson() => {'id': id, 'angle': angle};
}

final class InspectionComparison {
  InspectionComparison.fromJson(Json json)
    : status = json['state'] as String,
      error = json['error'] as String?,
      pairCount = json['pair_count'] as int?,
      findings = List.unmodifiable(
        rows(json['findings']).map(InspectionFinding.fromJson),
      );

  final String status;
  final String? error;
  final int? pairCount;
  final List<InspectionFinding> findings;

  bool get isInProgress => status == 'queued' || status == 'running';
}

final class InspectionFinding {
  InspectionFinding.fromJson(Json json)
    : id = json['id'] as String,
      angle = json['angle'] as String,
      description = json['description'] as String,
      location = json['location'] as String? ?? '',
      comment = json['comment'] as String? ?? '',
      notesEntry = json['notes_entry'] as String?,
      beforeId = json['before_id'] as String?,
      afterId = json['after_id'] as String?,
      status = json['status'] as String? ?? '',
      decision = FindingDecision.values
          .where((value) => value.name == json['review_status'])
          .firstOrNull;

  final String id, angle, description, location, comment, status;
  final String? beforeId, afterId, notesEntry;
  final FindingDecision? decision;

  bool get possibleChange => status == 'possible_change';
  bool get includedInNotes => notesEntry != null;

  String get remark => [
    '$angle — $description',
    if (comment.isNotEmpty) comment,
  ].join(' ');
}

final class InspectionPhotoSelection {
  InspectionPhotoSelection({
    required this.angle,
    required Uint8List bytes,
    required this.source,
  }) : bytes = Uint8List.fromList(bytes).asUnmodifiableView();

  final String angle;
  final Uint8List bytes;
  final PhotoSource source;
}
