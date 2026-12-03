import '../../../core/data/json.dart';

enum OrganizationRole {
  owner,
  manager,
  operator;

  bool get canManageInventory => this != operator;
  bool get canManagePeople => this == owner;
}

final class Organization {
  Organization.fromJson(Json json) : id = json['id'] as String, name = json['name'] as String;

  final String id, name;
}

final class RentalPoint {
  RentalPoint.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      timezone = json['timezone'] as String;

  final String id, name, timezone;
}

final class OrganizationMember {
  OrganizationMember.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      email = json['email'] as String,
      active = json['active'] as bool,
      role = OrganizationRole.values.byName(json['role'] as String);

  final String id, name, email;
  final bool active;
  final OrganizationRole role;
}

enum InspectionWorkflow {
  rental('rental', 'Аренда'),
  orderReturn('order_return', 'Возврат заказа');

  const InspectionWorkflow(this.value, this.label);
  final String value, label;
}

final class InspectionTemplate {
  InspectionTemplate.fromJson(Json json)
    : category = json['category'] as String,
      categoryId = json['category_id'] as String?,
      workflow = json['workflow'] == 'order_return'
          ? InspectionWorkflow.orderReturn
          : InspectionWorkflow.rental,
      version = json['version'] as int,
      angles = List.unmodifiable(strings(json['angles'])),
      checklist = List.unmodifiable(strings(json['checklist'])),
      kit = List.unmodifiable(strings(json['kit']));

  final String category;
  final String? categoryId;
  final InspectionWorkflow workflow;
  final int version;
  final List<String> angles, checklist, kit;
}

final class InspectionTemplateInput {
  InspectionTemplateInput({
    required this.category,
    this.categoryId,
    this.workflow = InspectionWorkflow.rental,
    required Iterable<String> angles,
    required Iterable<String> checklist,
    required Iterable<String> kit,
  }) : angles = List.unmodifiable(angles),
       checklist = List.unmodifiable(checklist),
       kit = List.unmodifiable(kit);

  final String category;
  final String? categoryId;
  final InspectionWorkflow workflow;
  final List<String> angles, checklist, kit;

  Json toJson() => {
    'category': category,
    'category_id': ?categoryId,
    'workflow': workflow.value,
    'angles': angles,
    'checklist': checklist,
    'kit': kit,
  };
}

final class AuditEvent {
  AuditEvent.fromJson(Json json)
    : action = json['action'] as String,
      actorName = json['actor_name'] as String,
      createdAt = json['created_at'] as String,
      locationName = json['location_name'] as String?;

  final String action, actorName, createdAt;
  final String? locationName;
}
