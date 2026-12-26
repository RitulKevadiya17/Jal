import 'package:flutter/foundation.dart';

import 'api.dart';
import 'json.dart';

/// What the app knows about the signed-in person. Screens listen to it.
class Session extends ChangeNotifier {
  Session._();
  static final instance = Session._();

  Json? me; // customer: GET /me
  Json? pme; // partner: GET /partner/me

  String? get role => api.role;

  Future<Json> loadMe() async {
    me = await api.get('/me');
    notifyListeners();
    return me!;
  }

  Future<Json> loadPartner() async {
    pme = await api.get('/partner/me');
    notifyListeners();
    return pme!;
  }

  /// Reloads whichever side is in use; errors are shown, not thrown.
  Future<void> refresh() async {
    try {
      if (role == 'partner') {
        await loadPartner();
      } else {
        await loadMe();
      }
    } on ApiException catch (e) {
      toast(e.message);
    }
  }

  Future<void> signOut() async {
    await api.clear();
    me = null;
    pme = null;
    notifyListeners();
  }
}

final session = Session.instance;
