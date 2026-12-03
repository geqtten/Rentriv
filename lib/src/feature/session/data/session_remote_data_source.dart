import '../../../core/data/api.dart';
import '../../../core/data/json.dart';
import '../model/session.dart';

abstract interface class SessionRemoteDataSource {
  Future<Session> authenticate(SignInForm form);
  Future<Session> refresh(String token);
  Future<void> logout(String token);
  Future<SignInOptions> options();
  Future<void> requestRecovery(String email);
  Future<void> resetPassword(String token, String password);
}

final class SessionRemoteDataSourceImpl implements SessionRemoteDataSource {
  const SessionRemoteDataSourceImpl(this._api);

  final Api _api;

  @override
  Future<Session> authenticate(SignInForm form) async {
    final (path, body) = switch (form.action) {
      SignInAction.login => (
        '/auth/login',
        {
          'email': form.email,
          'password': form.password,
          'entry_role': form.role,
        },
      ),
      SignInAction.register => (
        '/auth/register',
        {
          'email': form.email,
          'password': form.password,
          'name': form.name,
          'organization': form.organization,
        },
      ),
      SignInAction.acceptInvitation => (
        '/auth/accept-invitation',
        {
          'token': form.invitationToken,
          'name': form.name,
          'password': form.password,
        },
      ),
      SignInAction.demo => ('/demo', {'entry_role': form.role}),
    };
    return Session.fromJson(await _post(path, body));
  }

  @override
  Future<Session> refresh(String token) async =>
      Session.fromJson(await _post('/auth/refresh', {'refresh': token}));

  @override
  Future<void> logout(String token) async {
    await _post('/auth/logout', {'refresh': token});
  }

  @override
  Future<SignInOptions> options() async {
    final (demo, recovery) = await (
      _enabled('/demo'),
      _enabled('/auth/recovery'),
    ).wait;
    return (demo: demo, recovery: recovery);
  }

  @override
  Future<void> requestRecovery(String email) async {
    await _post('/auth/recovery', {'email': email});
  }

  @override
  Future<void> resetPassword(String token, String password) async {
    await _post('/auth/reset-password', {'token': token, 'password': password});
  }

  Future<bool> _enabled(String path) async {
    final data = object(await _api.json(path, allowRefresh: false));
    return data['enabled'] == true;
  }

  Future<Json> _post(String path, Json body) async => object(
    await _api.json(path, method: 'POST', body: body, allowRefresh: false),
  );
}
