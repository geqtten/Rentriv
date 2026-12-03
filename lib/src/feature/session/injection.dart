import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../core/data/api.dart';
import 'data/session_data_source.dart';
import 'data/session_remote_data_source.dart';
import 'data/session_repository.dart';

final class SessionContainer {
  SessionContainer.create({
    required Api api,
    SessionDataSource? localDataSource,
  }) : repository = SessionRepositoryImpl(
         localDataSource: localDataSource ?? const SessionDataSourceImpl(FlutterSecureStorage()),
         remoteDataSource: SessionRemoteDataSourceImpl(api),
         api: api,
       );

  final SessionRepository repository;
}
