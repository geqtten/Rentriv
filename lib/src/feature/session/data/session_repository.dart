import '../../../core/data/api.dart';
import '../model/session.dart';
import 'session_data_source.dart';
import 'session_remote_data_source.dart';

abstract interface class SessionRepository {
  Session? get session;
  Future<Session?> restore();
  Future<Session> signIn(SignInForm form);
  Future<void> setOrganization(String id);
  Future<void> signOut();
  Future<void> clear();
  Future<SignInOptions> options();
  Future<void> requestRecovery(String email);
  Future<void> resetPassword(String token, String password);
}

final class SessionRepositoryImpl implements SessionRepository {
  SessionRepositoryImpl({
    required SessionDataSource localDataSource,
    required SessionRemoteDataSource remoteDataSource,
    required this._api,
  }) : _local = localDataSource,
       _remote = remoteDataSource {
    _api.refresh = _refresh;
  }

  final SessionDataSource _local;
  final SessionRemoteDataSource _remote;
  final Api _api;
  bool _remember = true;
  Future<bool>? _refreshInFlight;
  Future<void> _storageOperations = Future.value();

  @override
  Session? get session => _session;
  Session? _session;

  @override
  Future<Session?> restore() async {
    _apply(await _local.read());
    return _session;
  }

  @override
  Future<Session> signIn(SignInForm form) async {
    final session = await _remote.authenticate(form);
    _remember = form.remember;
    await _save(session);
    return session;
  }

  @override
  Future<void> setOrganization(String id) async {
    final session = _session;
    if (session == null || session.organizationId == id) return;
    await _save(session.withOrganization(id));
  }

  @override
  Future<void> signOut() async {
    try {
      await _refreshInFlight;
    } on ApiFailure {
      // The persisted session is cleared regardless of connection state.
    }
    final session = _session;
    await clear();
    if (session == null) return;
    try {
      await _remote.logout(session.refreshToken);
    } on ApiFailure {
      // Local logout succeeds even when the API is unreachable.
    }
  }

  @override
  Future<void> clear() async {
    _apply(null);
    await _writeLocal(_local.clear);
  }

  @override
  Future<SignInOptions> options() => _remote.options();

  @override
  Future<void> requestRecovery(String email) => _remote.requestRecovery(email);

  @override
  Future<void> resetPassword(String token, String password) =>
      _remote.resetPassword(token, password);

  Future<bool> _refresh() =>
      _refreshInFlight ??= _renew().whenComplete(() => _refreshInFlight = null);

  Future<bool> _renew() async {
    final old = _session;
    if (old == null) return false;
    try {
      var renewed = await _remote.refresh(old.refreshToken);
      if (_session?.refreshToken != old.refreshToken) return false;
      if (_session?.organizationId case final organization?) {
        renewed = renewed.withOrganization(organization);
      }
      await _save(renewed);
      return true;
    } on ApiFailure catch (failure) {
      if (failure.status != 401) rethrow;
      if (_session?.refreshToken == old.refreshToken) await clear();
      return false;
    }
  }

  Future<void> _save(Session session) async {
    _apply(session);
    await _writeLocal(_remember ? () => _local.write(session) : _local.clear);
  }

  Future<void> _writeLocal(Future<void> Function() write) {
    final result = _storageOperations.then((_) => write());
    _storageOperations = result.catchError((Object _) {});
    return result;
  }

  void _apply(Session? session) {
    _session = session;
    _api.access = session?.accessToken;
    _api.organization = session?.organizationId;
  }
}
