import 'dart:convert';

import '../../../core/data/api.dart';
import '../../../core/data/json.dart';
import '../../../core/data/local_store.dart';
import '../model/workspace.dart';
import '../model/rental_analytics.dart';

abstract interface class WorkspaceLocalDataSource {
  Future<WorkspaceSnapshot?> read({
    required String userId,
    required String organizationId,
    required String point,
  });
  Future<void> write(WorkspaceSnapshot snapshot, {required String point});
}

final class WorkspaceLocalDataSourceImpl implements WorkspaceLocalDataSource {
  const WorkspaceLocalDataSourceImpl(this._store);
  final LocalStore _store;

  String _key(String user, String organization, String point) =>
      'workspace:$user:$organization:$point';

  @override
  Future<WorkspaceSnapshot?> read({
    required String userId,
    required String organizationId,
    required String point,
  }) async {
    final raw = await _store.read(_key(userId, organizationId, point));
    return raw == null ? null : WorkspaceSnapshot.fromJson(object(jsonDecode(raw)));
  }

  @override
  Future<void> write(WorkspaceSnapshot snapshot, {required String point}) {
    final profile = snapshot.profile;
    return _store.write(
      _key(profile.userId, profile.organizationId, point),
      jsonEncode(snapshot.toJson()),
    );
  }
}

abstract interface class WorkspaceRemoteDataSource {
  Future<List<Json>> organizations();
  Future<WorkspaceSnapshot> load(String point, List<Json> organizations);
  Future<RentalAnalytics> analytics(String point, int days);
}

final class WorkspaceRemoteDataSourceImpl implements WorkspaceRemoteDataSource {
  const WorkspaceRemoteDataSourceImpl(this._api);
  final Api _api;

  @override
  Future<List<Json>> organizations() async =>
      rows(object(await _api.json('/auth/me'))['organizations']);

  @override
  Future<WorkspaceSnapshot> load(String point, List<Json> organizations) async {
    final path = Uri(
      path: '/workspace',
      queryParameters: {'location': point},
    ).toString();
    return WorkspaceSnapshot.fromJson({
      ...object(await _api.json(path)),
      'organizations': organizations,
    });
  }

  @override
  Future<RentalAnalytics> analytics(String point, int days) async {
    final path = Uri(path: '/analytics', queryParameters: {'location': point, 'days': '$days'});
    return RentalAnalytics.fromJson(object(await _api.json(path.toString())));
  }
}
