import '../../../core/data/immutable_json.dart';
import '../../../core/data/json.dart';
import '../../catalog/model/equipment.dart';
import '../../catalog/model/product_category.dart';
import '../../organization/model/organization.dart';
import '../../rental/model/rental.dart';

final class WorkspaceProfile {
  WorkspaceProfile.fromJson(Json json)
    : userId = json['user_id'] as String,
      name = json['name'] as String,
      email = json['email'] as String,
      organizationId = json['org_id'] as String,
      organizationName = json['org_name'] as String,
      role = OrganizationRole.values.byName(json['role'] as String);

  final String userId, name, email, organizationId, organizationName;
  final OrganizationRole role;
}

final class WorkspaceSnapshot {
  WorkspaceSnapshot.fromJson(Json json)
    : profile = WorkspaceProfile.fromJson(object(json['profile'])),
      counts = WorkspaceCounts.fromJson(object(json['counts'])),
      equipment = List.unmodifiable(
        rows(json['equipment']).map(Equipment.fromJson),
      ),
      rentals = List.unmodifiable(rows(json['rentals']).map(Rental.fromJson)),
      locations = List.unmodifiable(
        rows(json['locations']).map(RentalPoint.fromJson),
      ),
      organizations = List.unmodifiable(
        rows(json['organizations']).map(Organization.fromJson),
      ),
      templates = List.unmodifiable(
        rows(json['templates']).map(InspectionTemplate.fromJson),
      ),
      categories = List.unmodifiable(_categories(json)),
      _json = immutableJson(json);

  final WorkspaceProfile profile;
  final WorkspaceCounts counts;
  final List<Equipment> equipment;
  final List<Rental> rentals;
  final List<RentalPoint> locations;
  final List<Organization> organizations;
  final List<InspectionTemplate> templates;
  final List<ProductCategory> categories;
  final Json _json;

  Json toJson() => _json;

  static Iterable<ProductCategory> _categories(Json json) {
    if (json.containsKey('categories')) {
      return rows(json['categories']).map(ProductCategory.fromJson);
    }
    final names = {
      for (final item in [...rows(json['equipment']), ...rows(json['templates'])])
        item['category'] as String,
    };
    return names.map((name) => ProductCategory(name: name));
  }
}

final class WorkspaceCounts {
  WorkspaceCounts.fromJson(Json json)
    : total = json['total'] as int? ?? 0,
      available = json['available'] as int? ?? 0,
      rented = json['rented'] as int? ?? 0,
      drafts = json['drafts'] as int? ?? 0;

  final int total, available, rented, drafts;
}
