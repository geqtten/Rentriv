import '../model/organization.dart';
import 'organization_data_source.dart';

abstract interface class OrganizationRepository {
  Future<void> addPoint({
    required String name,
    required String timezone,
    required String key,
  });
  Future<void> publishTemplate(InspectionTemplateInput input, String key);
  Future<List<OrganizationMember>> members();
  Future<void> setMemberActive(String id, bool active);
  Future<String> invite({
    required String email,
    required OrganizationRole role,
    required List<String> points,
  });
  Future<List<AuditEvent>> auditEvents({
    required String point,
    required int offset,
  });
}

final class OrganizationRepositoryImpl implements OrganizationRepository {
  const OrganizationRepositoryImpl(this._source);
  final OrganizationDataSource _source;

  @override
  Future<void> addPoint({
    required String name,
    required String timezone,
    required String key,
  }) => _source.addPoint(name: name, timezone: timezone, key: key);

  @override
  Future<void> publishTemplate(InspectionTemplateInput input, String key) =>
      _source.publishTemplate(input, key);

  @override
  Future<List<OrganizationMember>> members() => _source.members();

  @override
  Future<void> setMemberActive(String id, bool active) => _source.setMemberActive(id, active);

  @override
  Future<String> invite({
    required String email,
    required OrganizationRole role,
    required List<String> points,
  }) => _source.invite(email: email, role: role, points: points);

  @override
  Future<List<AuditEvent>> auditEvents({
    required String point,
    required int offset,
  }) => _source.auditEvents(point: point, offset: offset);
}
