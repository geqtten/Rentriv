import '../../feature/catalog/data/catalog_repository.dart';
import '../../feature/catalog/injection.dart';
import '../../feature/organization/data/organization_repository.dart';
import '../../feature/organization/injection.dart';
import '../../feature/rental/data/rental_repository.dart';
import '../../feature/rental/injection.dart';
import '../../feature/inspection/data/inspection_repository.dart';
import '../../feature/inspection/injection.dart';
import '../../feature/session/data/session_data_source.dart';
import '../../feature/session/data/session_repository.dart';
import '../../feature/session/injection.dart';
import '../../feature/workspace/data/workspace_repository.dart';
import '../../feature/workspace/injection.dart';
import '../data/api.dart';
import '../data/local_store.dart';

final class AppDependencies {
  const AppDependencies({
    required this.session,
    required this.workspace,
    required this.inspection,
    required this.catalog,
    required this.rental,
    required this.organization,
  });

  final SessionRepository session;
  final WorkspaceRepository workspace;
  final InspectionRepository inspection;
  final CatalogRepository catalog;
  final RentalRepository rental;
  final OrganizationRepository organization;
}

AppDependencies composeDependencies({
  required Api api,
  LocalStore? localStore,
  SessionDataSource? sessionDataSource,
}) {
  final store = localStore ?? LocalStore();
  final session = SessionContainer.create(
    api: api,
    localDataSource: sessionDataSource,
  ).repository;
  return AppDependencies(
    session: session,
    workspace: WorkspaceContainer.create(
      api: api,
      store: store,
      session: session,
    ).repository,
    inspection: InspectionContainer.create(
      api: api,
      store: store,
      session: session,
    ).repository,
    catalog: CatalogContainer.create(api).repository,
    rental: RentalContainer.create(api).repository,
    organization: OrganizationContainer.create(api).repository,
  );
}
