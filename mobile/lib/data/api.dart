import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'json.dart';
import '../core/i18n.dart';

/// Server address, set at build time: phone builds pass it from mobile/api_url.txt (VS Code tasks
/// 12 and 13). Without it the app talks to a server on this laptop (task 17 sets up the USB link).
const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'http://localhost:8080');

/// Shows short messages from anywhere (errors, confirmations).
final messengerKey = GlobalKey<ScaffoldMessengerState>();
final navigatorKey = GlobalKey<NavigatorState>();

void toast(String text) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Tr(text), duration: const Duration(seconds: 3)));
}

class ApiException implements Exception {
  ApiException(this.code, this.message, [this.status = 0]);
  final String code, message;
  final int status;
  @override
  String toString() => message;
}

/// Small JSON client over dart:io (no extra packages).
class Api {
  Api._();
  static final instance = Api._();

  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  String? _token;
  String? role; // customer | partner

  /// Called when the server says the login is no longer valid.
  VoidCallback? onSignedOut;

  // App-private folder (cache's sibling), so the login survives cache clearing.
  File get _file => File('${Directory.systemTemp.parent.path}/files/jallink_login.json');

  Future<bool> load() async {
    try {
      if (!await _file.exists()) return false;
      final j = jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      _token = j['token'] as String?;
      role = j['role'] as String?;
      return _token != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> save(String token, String role) async {
    _token = token;
    this.role = role;
    try {
      await _file.parent.create(recursive: true);
      await _file.writeAsString(jsonEncode({'token': token, 'role': role}));
    } catch (_) {}
  }

  Future<void> clear() async {
    _token = null;
    role = null;
    try {
      if (await _file.exists()) await _file.delete();
    } catch (_) {}
  }

  bool get signedIn => _token != null;

  /// For pictures the server keeps private (partner documents).
  Map<String, String> get authHeaders => _token == null ? const {} : {'authorization': 'Bearer $_token'};

  /// Full address of a server path such as /files/… or /bill/….
  String url(String path) => path.startsWith('http') ? path : '$apiUrl$path';

  Future<Json> get(String path) => _send('GET', path);
  Future<Json> post(String path, [Json? body]) => _send('POST', path, body ?? const {});
  Future<Json> put(String path, [Json? body]) => _send('PUT', path, body ?? const {});
  Future<Json> delete(String path) => _send('DELETE', path);

  Future<Json> _send(String method, String path, [Json? body]) async {
    final uri = Uri.parse('$apiUrl$path');
    try {
      final req = await _client.openUrl(method, uri).timeout(const Duration(seconds: 30));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (_token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final res = await req.close().timeout(const Duration(seconds: 45));
      final text = await res.transform(utf8.decoder).join();
      final data = text.isEmpty ? null : jsonDecode(text);
      if (res.statusCode >= 400) {
        final m = data is Map ? data : const {};
        if (res.statusCode == 401 && _token != null) {
          await clear();
          onSignedOut?.call();
        }
        throw ApiException('${m['error'] ?? 'error'}', '${m['message'] ?? tr('Something went wrong. Please try again.')}', res.statusCode);
      }
      return data is Map ? data.cast<String, dynamic>() : <String, dynamic>{};
    } on SocketException {
      throw ApiException('offline', 'No internet connection. Check your network and try again.');
    } on TimeoutException {
      throw ApiException('timeout', 'The server is taking too long. Please try again.');
    } on HandshakeException {
      throw ApiException('tls', 'Secure connection failed. Check the phone date and time.');
    } on FormatException {
      throw ApiException('bad_reply', 'The server sent something unexpected. Please try again.');
    }
  }
}

final api = Api.instance;

/// Runs a server call from a button: shows the server's message if it fails.
/// Returns null on failure.
Future<Json?> run(Future<Json> Function() call, {String? done}) async {
  try {
    final r = await call();
    if (done != null) toast(done);
    return r;
  } on ApiException catch (e) {
    toast(e.message);
    return null;
  }
}
