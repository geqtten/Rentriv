import '../../../core/data/api.dart';
import '../../../core/data/json.dart';
import '../model/organization.dart';

abstract interface class OrganizationDataSource {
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

final class OrganizationDataSourceImpl implements OrganizationDataSource {
  const OrganizationDataSourceImpl(this._api);
  final Api _api;

  @override
  Future<void> addPoint({
    required String name,
    required String timezone,
    required String key,
  }) async {
    await _api.json(
      '/locations',
      method: 'POST',
      key: key,
      body: {'name': name, 'timezone': timezone},
    );
  }

  @override
  Future<void> publishTemplate(
    InspectionTemplateInput input,
    String key,
  ) async {
    await _api.json(
      '/templates',
      method: 'POST',
      key: key,
      body: input.toJson(),
    );
  }

  @override
  Future<List<OrganizationMember>> members() async =>
      rows(await _api.json('/members')).map(OrganizationMember.fromJson).toList(growable: false);

  @override
  Future<void> setMemberActive(String id, bool active) async {
    await _api.json('/members/$id', method: 'PATCH', body: {'active': active});
  }

  @override
  Future<String> invite({
    required String email,
    required OrganizationRole role,
    required List<String> points,
  }) async {
    final result = object(
      await _api.json(
        '/invitations',
        method: 'POST',
        body: {'email': email, 'role': role.name, 'location_ids': points},
      ),
    );
    return result['token'] as String;
  }

  @override
  Future<List<AuditEvent>> auditEvents({
    required String point,
    required int offset,
  }) async {
    final path = Uri(
      path: '/audit-events',
      queryParameters: {'location': point, 'offset': '$offset'},
    ).toString();
    return rows(await _api.json(path)).map(AuditEvent.fromJson).toList(growable: false);
  }
}
