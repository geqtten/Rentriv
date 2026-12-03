import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class LocalStore {
  Future<File> _file(String key) async {
    final directory = await getApplicationSupportDirectory();
    final cache = Directory('${directory.path}/rentriv');
    await cache.create(recursive: true);
    return File('${cache.path}/${base64Url.encode(utf8.encode(key))}.json');
  }

  Future<String?> read(String key) async {
    final file = await _file(key);
    return await file.exists() ? file.readAsString() : null;
  }

  Future<void> write(String key, String value) async {
    final file = await _file(key);
    final temporary = await File('${file.path}.tmp').writeAsString(value, flush: true);
    await temporary.rename(file.path);
  }

  Future<void> delete(String key) async {
    final file = await _file(key);
    if (await file.exists()) await file.delete();
  }
}
