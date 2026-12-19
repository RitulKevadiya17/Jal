import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'json.dart';

/// The signed-in person and the latest state the server sent.
/// Every action returns the full fresh state (customer: `me`, supplier: `ps`),
/// so screens just read from here; nothing is calculated on the phone.
class Session {
  const Session({this.role = 'customer', this.phone = '', this.me, this.ps, this.needsSetup = false, this.busy = false});
  final String role; // customer | partner
  final String phone;
  final Json? me; // GET /me
  final Json? ps; // GET /partner/me
  final bool needsSetup; // supplier number that has not set up a business yet
  final bool busy;

  bool get isPartner => role == 'partner';

  Session copyWith({String? role, String? phone, Json? me, Json? ps, bool? needsSetup, bool? busy, bool clearMe = false, bool clearPs = false}) => Session(
        role: role ?? this.role,
        phone: phone ?? this.phone,
        me: clearMe ? null : (me ?? this.me),
        ps: clearPs ? null : (ps ?? this.ps),
        needsSetup: needsSetup ?? this.needsSetup,
        busy: busy ?? this.busy,
      );
}

final sessionProvider = NotifierProvider<SessionCtl, Session>(SessionCtl.new);

/// Customer state shortcut (empty map before it loads).
final meProvider = Provider<Json>((ref) => ref.watch(sessionProvider).me ?? const {});

/// Supplier state shortcut.
final psProvider = Provider<Json>((ref) => ref.watch(sessionProvider).ps ?? const {});

class SessionCtl extends Notifier<Session> {
  @override
  Session build() => const Session();

  Api get _api => Api.instance;

  void _apply(dynamic j) {
    if (j is! Map) return;
    final m = j.cast<String, dynamic>();
    if (m.containsKey('user') && m.containsKey('referral')) state = state.copyWith(me: m);
    if (m.containsKey('member') && m.containsKey('partner')) state = state.copyWith(ps: m);
  }

  /// Runs one server call. Shows the server's message on error and returns null.
  Future<Json?> act(String method, String path, [Json? body]) async {
    state = state.copyWith(busy: true);
    try {
      final j = switch (method) {
        'GET' => await _api.get(path),
        'PUT' => await _api.put(path, body),
        _ => await _api.post(path, body),
      };
      _apply(j);
      return j is Map ? j.cast<String, dynamic>() : <String, dynamic>{};
    } on ApiException catch (e) {
      showAppMessage(e.message);
      return null;
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  /// Same as [act] but returns the error instead of showing it (for forms that show errors inline).
  Future<(Json?, ApiException?)> tryCall(String method, String path, [Json? body]) async {
    state = state.copyWith(busy: true);
    try {
      final j = method == 'GET' ? await _api.get(path) : (method == 'PUT' ? await _api.put(path, body) : await _api.post(path, body));
      _apply(j);
      return (j is Map ? j.cast<String, dynamic>() : <String, dynamic>{}, null);
    } on ApiException catch (e) {
      return (null, e);
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  Future<void> refresh() async {
    if (!_api.hasSession || state.needsSetup) return;
    await act('GET', state.isPartner ? '/partner/me' : '/me');
  }

  // ---------------------------------------------------------------- sign in
  Future<void> requestOtp(String role, String phone) async {
    state = state.copyWith(role: role, phone: phone);
    try {
      await _api.post('/auth/otp', {'phone': phone, 'role': role});
    } on ApiException catch (e) {
      showAppMessage(e.message);
    }
  }

  /// Returns (error text or null, where to go next).
  Future<(String?, String)> verifyOtp(String code) async {
    try {
      final j = await _api.post('/auth/verify', {'phone': state.phone, 'code': code, 'role': state.role}) as Map<String, dynamic>;
      await _api.saveSession('${j['token']}', '${j['role']}');
      final partner = '${j['role']}' == 'partner';
      state = state.copyWith(role: partner ? 'partner' : 'customer', needsSetup: j['needsSetup'] == true);
      if (state.needsSetup) return (null, '/p/setup');
      final got = await act('GET', partner ? '/partner/me' : '/me');
      if (got == null) return ('Could not load your account. Try again.', '');
      return (null, _home());
    } on ApiException catch (e) {
      return (e.message, '');
    }
  }

  String _home() {
    if (state.isPartner) return '/p/today';
    final me = state.me ?? const {};
    return me.b('needsPin') ? '/address?first=1' : '/c/home';
  }

  /// App start: resume a saved session. Returns where to go, or null for sign-in.
  Future<String?> resume() async {
    if (!await _api.loadSession()) return null;
    final partner = _api.role == 'partner';
    state = state.copyWith(role: partner ? 'partner' : 'customer');
    try {
      final j = await _api.get(partner ? '/partner/me' : '/me');
      _apply(j);
      return _home();
    } on ApiException catch (e) {
      if (e.code == 'setup_required') {
        state = state.copyWith(needsSetup: true);
        return '/p/setup';
      }
      return null;
    }
  }

  /// Supplier sign-up. On success the session becomes a full supplier session.
  Future<String?> registerPartner(Json form) async {
    state = state.copyWith(busy: true);
    try {
      final j = await _api.post('/partner/register', form) as Map<String, dynamic>;
      await _api.saveSession('${j['token']}', 'partner');
      state = state.copyWith(needsSetup: false);
      _apply(j['state']);
      return null;
    } on ApiException catch (e) {
      return e.message;
    } finally {
      state = state.copyWith(busy: false);
    }
  }

  Future<void> logout() async {
    await _api.clearSession();
    state = const Session();
  }

  /// After the account is deleted on the server.
  Future<void> forget() => logout();
}
