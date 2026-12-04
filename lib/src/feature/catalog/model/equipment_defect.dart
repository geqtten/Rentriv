import '../../../core/data/json.dart';

enum RepairStatus {
  open('open', 'Зафиксировано'),
  inRepair('in_repair', 'В ремонте'),
  repaired('repaired', 'Устранено');

  const RepairStatus(this.value, this.label);
  final String value, label;
}

final class EquipmentDefect {
  EquipmentDefect.fromJson(Json json)
    : id = json['id'] as String,
      inspectionId = json['inspection_id'] as String?,
      description = json['description'] as String,
      angle = json['angle'] as String,
      status = RepairStatus.values.firstWhere((status) => status.value == json['status']),
      detectedAt = json['detected_at'] as String,
      repairedAt = json['repaired_at'] as String?,
      photoCount = json['photo_count'] as int;

  final String id, description, angle, detectedAt;
  final String? inspectionId, repairedAt;
  final RepairStatus status;
  final int photoCount;
}

final class EquipmentPhotoSuggestion {
  EquipmentPhotoSuggestion.fromJson(Json json)
    : name = json['name'] as String,
      model = json['model'] as String,
      serial = json['serial_no'] as String,
      category = json['category'] as String;

  final String name, model, serial, category;
}
