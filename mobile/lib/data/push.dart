import 'api.dart';

/// Phone notifications (Firebase Cloud Messaging).
///
/// Until Firebase is set up, everything still reaches people as in-app notifications
/// (the bell on Home, the request banner on Today). The server already sends pushes as soon
/// as it has a device token and its FCM_SERVICE_ACCOUNT key.
///
/// Turning on Firebase (see docs/GO-LIVE.md, "Phone notifications"):
///   1. Put android/app/google-services.json from the Firebase project in place, and add the
///      Google services Gradle plugin.
///   2. Add `firebase_core` and `firebase_messaging` to pubspec.yaml.
///   3. In [registerPush]: Firebase.initializeApp(), ask permission (Android 13+), get the token,
///      and call [sendToken]; also listen to onTokenRefresh and call [sendToken] again.
Future<void> registerPush() async {}

Future<void> sendToken(String token) async {
  try {
    await api.post('/devices', {'token': token, 'platform': 'android'});
  } on ApiException {
    // Not important enough to bother the person; tried again next start.
  }
}
