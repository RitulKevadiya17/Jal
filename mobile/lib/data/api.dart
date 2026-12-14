import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

/// Server address, set at build time:
///   flutter run --dart-define=API_URL=https://jallink-api.onrender.com
/// Empty = offline demo on sample data (no server).
const apiUrl = String.fromEnvironment('API_URL');
bool get isOnline => apiUrl.isNotEmpty;

/// Lets the data layer show a message from anywhere (errors, "server waking up").
final messengerKey = GlobalKey<ScaffoldMessengerState>();

void showAppMessage(String text) {
  messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
}

class ApiException implements Exception {
  ApiException(this.code, this.message, [this.status = 0]);
  final String code, message;
  final int status;
  @override
  String toString() => message;
}

/// Tiny JSON client over dart:io (no extra packages).
class Api {
  Api._();
  static final instance = Api._();

  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  String? _token;
  String? role; // customer | partner

  File get _tokenFile => File('${Directory.systemTemp.path}/jallink_session.json');

  /// Restores a saved session (survives app restarts).
  Future<bool> loadSession() async {
    try {
      final f = _tokenFile;
      if (!await f.exists()) return false;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      _token = j['token'] as String?;
      role = j['role'] as String?;
      return _token != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> saveSession(String token, String role) async {
    _token = token;
    this.role = role;
    try {
      await _tokenFile.writeAsString(jsonEncode({'token': token, 'role': role}));
    } catch (_) {}
  }

  Future<void> clearSession() async {
    _token = null;
    role = null;
    try {
      if (await _tokenFile.exists()) await _tokenFile.delete();
    } catch (_) {}
  }

  bool get hasSession => _token != null;

  /// [quiet]: no "waking up" message (background lookups such as map addresses).
  Future<dynamic> get(String path, {bool quiet = false}) => _send('GET', path, null, quiet);
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) => _send('POST', path, body ?? const {});
  Future<dynamic> put(String path, [Map<String, dynamic>? body]) => _send('PUT', path, body ?? const {});

  Future<dynamic> _send(String method, String path, [Map<String, dynamic>? body, bool quiet = false]) async {
    final uri = Uri.parse('$apiUrl$path');
    // Free servers sleep when idle; the first call can take up to a minute.
    final slow = Timer(const Duration(seconds: 6), () {
      if (!quiet) showAppMessage('Waking up the server… this can take up to a minute the first time.');
    });
    try {
      final req = await _client.openUrl(method, uri).timeout(const Duration(seconds: 75));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (_token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final res = await req.close().timeout(const Duration(seconds: 75));
      final text = await res.transform(utf8.decoder).join();
      final data = text.isEmpty ? null : jsonDecode(text);
      if (res.statusCode >= 400) {
        final m = data is Map ? data : const {};
        if (res.statusCode == 401) await clearSession();
        throw ApiException('${m['error'] ?? 'error'}', '${m['message'] ?? 'Something went wrong'}', res.statusCode);
      }
      return data;
    } on SocketException {
      throw ApiException('offline', 'No internet connection. Check your network and try again.');
    } on TimeoutException {
      throw ApiException('timeout', 'The server is taking too long. Please try again.');
    } on HandshakeException {
      throw ApiException('tls', 'Secure connection failed. Check the phone date and time.');
    } finally {
      slow.cancel();
    }
  }
}
