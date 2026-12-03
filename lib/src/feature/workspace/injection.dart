import '../../core/data/api.dart';
import '../../core/data/local_store.dart';
import '../session/data/session_repository.dart';
import 'data/workspace_data_source.dart';
import 'data/workspace_repository.dart';

final class WorkspaceContainer {
  WorkspaceContainer.create({
    required Api api,
    required LocalStore store,
    required SessionRepository session,
  }) : repository = WorkspaceRepositoryImpl(
         remoteDataSource: WorkspaceRemoteDataSourceImpl(api),
         localDataSource: WorkspaceLocalDataSourceImpl(store),
         sessionRepository: session,
       );

  final WorkspaceRepository repository;
}
