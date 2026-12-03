import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

class LocalStore {
  LocalStore({Future<Directory> Function()? supportDirectory})
    : _supportDirectory = supportDirectory ?? getApplicationSupportDirectory;

  static const _prefix = 'rentriv-encrypted:v1:';
  static const _keyName = 'rentriv-offline-encryption-v1';
  final Future<Directory> Function() _supportDirectory;
  final _cipher = AesGcm.with256bits();
  final _secrets = const FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
  );
  Future<Directory>? _ready;
  Future<SecretKey>? _key;

  Future<SecretKey> _loadKey() async {
    try {
      final stored = await _secrets.read(key: _keyName);
      if (stored != null) return SecretKey(base64Decode(stored));
      final key = await _cipher.newSecretKey();
      await _secrets.write(key: _keyName, value: base64Encode(await key.extractBytes()));
      return key;
    } catch (_) {
      _key = null;
      rethrow;
    }
  }

  Future<Directory> _prepare() async {
    try {
      final directory = await _supportDirectory();
      final cache = await Directory('${directory.path}/rentriv').create(recursive: true);
      await for (final entity in cache.list(followLinks: false)) {
        if (entity is! File || !RegExp(r'\.json(\.tmp)?$').hasMatch(entity.path)) continue;
        final handle = await entity.open();
        final List<int> header;
        try {
          header = await handle.read(_prefix.length);
        } finally {
          await handle.close();
        }
        if (ascii.decode(header, allowInvalid: true) != _prefix) {
          await _writeEncrypted(entity, await entity.readAsBytes());
        }
      }
      return cache;
    } catch (_) {
      _ready = null;
      rethrow;
    }
  }

  Future<File> _file(String key) async {
    final cache = await (_ready ??= _prepare());
    return File('${cache.path}/${base64Url.encode(utf8.encode(key))}.json');
  }

  Future<String?> read(String key) async {
    final file = await _file(key);
    if (!await file.exists()) return null;
    final stored = await file.readAsString();
    if (!stored.startsWith(_prefix)) {
      throw const FormatException('Unknown local data format');
    }
    final box = SecretBox.fromConcatenation(
      base64Decode(stored.substring(_prefix.length)),
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    );
    return utf8.decode(
      await _cipher.decrypt(
        box,
        secretKey: await (_key ??= _loadKey()),
        aad: utf8.encode(file.uri.pathSegments.last),
      ),
    );
  }

  Future<void> write(String key, String value) async {
    await _writeEncrypted(await _file(key), utf8.encode(value));
  }

  Future<void> _writeEncrypted(File file, List<int> value) async {
    final box = await _cipher.encrypt(
      value,
      secretKey: await (_key ??= _loadKey()),
      aad: utf8.encode(file.uri.pathSegments.last),
    );
    final staging = await file.parent.createTemp('.write-');
    try {
      final temporary = await File('${staging.path}/data')
          .writeAsString('$_prefix${base64Encode(box.concatenation())}', flush: true);
      await temporary.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<void> delete(String key) async {
    final file = await _file(key);
    if (await file.exists()) await file.delete();
  }
}
