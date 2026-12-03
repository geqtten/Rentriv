import '../../core/data/api.dart';
import '../../core/data/local_store.dart';
import '../session/data/session_repository.dart';
import 'data/inspection_data_source.dart';
import 'data/inspection_repository.dart';

final class InspectionContainer {
  InspectionContainer.create({
    required Api api,
    required LocalStore store,
    required SessionRepository session,
  }) : repository = InspectionRepositoryImpl(
         localDataSource: InspectionLocalDataSourceImpl(store),
         remoteDataSource: InspectionRemoteDataSourceImpl(api),
         sessionRepository: session,
       );

  final InspectionRepository repository;
}
