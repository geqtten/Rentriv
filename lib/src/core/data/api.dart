import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'json.dart';

class ApiFailure implements Exception {
  const ApiFailure(this.message, this.status, [this.code = '']);
  final String message;
  final int status;
  final String code;

  @override
  String toString() => message;
}

String apiAddress() {
  const configured = String.fromEnvironment('API_URL');
  if (configured.isNotEmpty) return configured.replaceFirst(RegExp(r'/$'), '');
  final host = defaultTargetPlatform == TargetPlatform.android ? '10.0.2.2' : 'localhost';
  return '${kDebugMode ? 'http' : 'https'}://$host:8080';
}

class Api {
  Api(this.base, [http.Client? client]) : _client = client ?? http.Client();

  final String base;
  final http.Client _client;
  String? access;
  String? organization;
  Future<bool> Function()? refresh;

  Map<String, String> get headers => {
    if (access != null) 'Authorization': 'Bearer $access',
    'X-Organization': ?organization,
  };

  String url(String path) => '$base/api$path';

  Future<http.Response> _request(
    String method,
    String path, {
    Json? body,
    String? key,
    bool allowRefresh = true,
  }) async {
    final originalAccess = access;
    final originalOrganization = organization;
    try {
      final target = Uri.parse(url(path));
      final localDebug =
          kDebugMode &&
          target.scheme == 'http' &&
          const {'localhost', '127.0.0.1', '::1', '10.0.2.2'}.contains(target.host);
      if ((!localDebug && target.scheme != 'https') ||
          target.host.isEmpty ||
          target.userInfo.isNotEmpty) {
        throw const ApiFailure('Для сервера требуется HTTPS.', 0);
      }
      final request = http.Request(method, target)..followRedirects = false;
      request.headers.addAll({
        ...headers,
        if (body != null) 'Content-Type': 'application/json',
        'Idempotency-Key': ?key,
      });
      if (body != null) request.body = jsonEncode(body);
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 35));
      if (response.statusCode == 401 &&
          allowRefresh &&
          originalAccess != null &&
          !path.startsWith('/auth/refresh') &&
          originalOrganization == organization &&
          ((access != null && access != originalAccess) ||
              await (refresh?.call() ?? Future.value(false))) &&
          originalOrganization == organization) {
        return await _request(
          method,
          path,
          body: body,
          key: key,
          allowRefresh: false,
        );
      }
      if (response.statusCode >= 300) {
        Json error = {};
        try {
          error = object(jsonDecode(utf8.decode(response.bodyBytes)));
        } on FormatException {
          // A proxy can return a non-JSON error.
        }
        throw ApiFailure(
          error['message'] as String? ?? 'Сервер отклонил запрос.',
          response.statusCode,
          error['code'] as String? ?? '',
        );
      }
      return response;
    } on TimeoutException {
      throw const ApiFailure('Сервер не ответил. Повторите попытку.', 0);
    } on http.ClientException {
      throw const ApiFailure('Нет соединения с сервером.', 0);
    }
  }

  Future<dynamic> json(
    String path, {
    String method = 'GET',
    Json? body,
    String? key,
    bool allowRefresh = true,
  }) async {
    final response = await _request(
      method,
      path,
      body: body,
      key: key,
      allowRefresh: allowRefresh,
    );
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ApiFailure('Не удалось прочитать ответ сервера.', 502);
    }
  }

  Future<Uint8List> bytes(String path) async {
    return (await _request('GET', path)).bodyBytes;
  }
}
