import '../../../core/data/api.dart';
import '../../session/data/session_repository.dart';
import '../model/workspace.dart';
import '../model/rental_analytics.dart';
import 'workspace_data_source.dart';

abstract interface class WorkspaceRepository {
  Future<WorkspaceSnapshot?> cached(String point);
  Future<WorkspaceSnapshot> load(String point, {String? organizationId});
  Future<RentalAnalytics> analytics(String point, int days);
}

final class WorkspaceRepositoryImpl implements WorkspaceRepository {
  const WorkspaceRepositoryImpl({
    required WorkspaceRemoteDataSource remoteDataSource,
    required WorkspaceLocalDataSource localDataSource,
    required SessionRepository sessionRepository,
  }) : _remote = remoteDataSource,
       _local = localDataSource,
       _session = sessionRepository;

  final WorkspaceRemoteDataSource _remote;
  final WorkspaceLocalDataSource _local;
  final SessionRepository _session;

  @override
  Future<WorkspaceSnapshot?> cached(String point) async {
    final session = _session.session;
    final organizationId = session?.organizationId;
    if (session == null || organizationId == null) return null;
    return _local.read(
      userId: session.userId,
      organizationId: organizationId,
      point: point,
    );
  }

  @override
  Future<WorkspaceSnapshot> load(String point, {String? organizationId}) async {
    final organizations = await _remote.organizations();
    if (organizations.isEmpty) {
      throw const ApiFailure('Для аккаунта нет доступных организаций.', 403);
    }
    final selected = organizationId ?? _session.session?.organizationId;
    final organization =
        organizations.where((row) => row['id'] == selected).firstOrNull ?? organizations.first;
    await _session.setOrganization(organization['id'] as String);
    final result = await _remote.load(point, organizations);
    try {
      await _local.write(result, point: point);
    } on Object {
      // The response can still be displayed if the device has no storage available.
    }
    return result;
  }

  @override
  Future<RentalAnalytics> analytics(String point, int days) => _remote.analytics(point, days);
}
