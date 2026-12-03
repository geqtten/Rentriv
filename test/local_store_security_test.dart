import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentriv/src/core/data/local_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('encrypts existing and new offline files and binds them to their names', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('rentriv-cache-test-');
    addTearDown(() => directory.delete(recursive: true));
    final cache = await Directory('${directory.path}/rentriv').create();
    File file(String key) => File('${cache.path}/${base64Url.encode(utf8.encode(key))}.json');
    const data = '{"notes":"Локальный черновик"}';
    await file('legacy').writeAsString(data);

    final store = LocalStore(supportDirectory: () async => directory);
    expect(await store.read('legacy'), data);
    await store.write('new', data);
    final legacy = await file('legacy').readAsString();
    final current = await file('new').readAsString();
    expect(legacy, startsWith('rentriv-encrypted:v1:'));
    expect(current, isNot(contains('Локальный черновик')));
    expect(legacy, isNot(current));

    final reopened = LocalStore(supportDirectory: () async => directory);
    expect(await reopened.read('new'), data);
    await file('new').writeAsString(legacy);
    await expectLater(reopened.read('new'), throwsA(isA<SecretBoxAuthenticationError>()));
  });
}
