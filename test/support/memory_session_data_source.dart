import 'package:rentriv/src/feature/session/data/session_data_source.dart';
import 'package:rentriv/src/feature/session/model/session.dart';

final class MemorySessionDataSource implements SessionDataSource {
  Session? value;

  @override
  Future<Session?> read() async => value;

  @override
  Future<void> write(Session session) async => value = session;

  @override
  Future<void> clear() async => value = null;
}
