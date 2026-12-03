import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/data/json.dart';
import '../model/session.dart';

abstract interface class SessionDataSource {
  Future<Session?> read();
  Future<void> write(Session session);
  Future<void> clear();
}

final class SessionDataSourceImpl implements SessionDataSource {
  const SessionDataSourceImpl(this._storage);

  static const _key = 'rentriv-session';
  final FlutterSecureStorage _storage;

  @override
  Future<Session?> read() async {
    final raw = await _storage.read(key: _key);
    return raw == null ? null : Session.fromJson(object(jsonDecode(raw)));
  }

  @override
  Future<void> write(Session session) =>
      _storage.write(key: _key, value: jsonEncode(session.toJson()));

  @override
  Future<void> clear() => _storage.delete(key: _key);
}
