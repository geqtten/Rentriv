import '../../../core/data/json.dart';
import '../../inspection/model/inspection.dart';

enum EquipmentStatus {
  available,
  rented,
  reserved,
  review,
  unavailable;

  bool get canBeIssued => this == available;
}

final class Equipment {
  Equipment.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      category = json['category'] as String,
      categoryId = json['category_id'] as String?,
      sku = json['sku'] as String? ?? '',
      attributes = Map.unmodifiable(object(json['attributes'])),
      model = json['model'] as String,
      inventoryNumber = json['inventory_no'] as String,
      serialNumber = json['serial_no'] as String,
      locationId = json['location_id'] as String,
      locationName = json['location_name'] as String,
      status = EquipmentStatus.values.byName(json['status'] as String),
      condition = EquipmentStatus.values.byName(json['condition'] as String),
      specifications = json['specifications'] as String? ?? '',
      qrToken = json['qr_token'] as String,
      rentalId = json['rental_id'] as String?,
      coverKey = json['cover_key'] as String?,
      kit = List.unmodifiable(strings(json['kit'])),
      history = List.unmodifiable(
        rows(json['history']).map(EquipmentHistoryEntry.fromJson),
      );

  final String id,
      name,
      category,
      model,
      inventoryNumber,
      serialNumber,
      locationId,
      locationName,
      specifications,
      qrToken;
  final String? rentalId, coverKey, categoryId;
  final String sku;
  final Map<String, Object?> attributes;
  final EquipmentStatus status, condition;
  final List<String> kit;
  final List<EquipmentHistoryEntry> history;

  bool matches(String query) => [
    name,
    inventoryNumber,
    serialNumber,
    model,
  ].any((value) => value.toLowerCase().contains(query));
}

final class EquipmentHistoryEntry {
  EquipmentHistoryEntry.fromJson(Json json)
    : id = json['id'] as String,
      version = json['version'] as int,
      operatorName = json['operator'] as String,
      date = json['confirmed_at'] as String?,
      kind = InspectionKind.fromValue(json['kind']);

  final String id, operatorName;
  final String? date;
  final int version;
  final InspectionKind kind;
}

final class EquipmentInput {
  EquipmentInput({
    required this.name,
    required this.model,
    required this.serial,
    required this.inventory,
    required this.specifications,
    required Iterable<String> kit,
    this.category,
    this.categoryId,
    this.locationId,
    this.sku = '',
    Map<String, Object?> attributes = const {},
  }) : kit = List.unmodifiable(kit),
       attributes = Map.unmodifiable(attributes);

  final String name, model, inventory, serial, specifications;
  final String? category, categoryId, locationId;
  final String sku;
  final Map<String, Object?> attributes;
  final List<String> kit;

  Json toJson() => {
    'name': name,
    'model': model,
    'serial_no': serial,
    'inventory_no': inventory,
    'kit': kit,
    'specifications': specifications,
    'category': ?category,
    'category_id': ?categoryId,
    'sku': sku,
    'attributes': attributes,
    'location_id': ?locationId,
  };
}
