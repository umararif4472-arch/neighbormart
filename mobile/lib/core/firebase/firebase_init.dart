import 'package:firebase_core/firebase_core.dart';

/// Firebase bootstrap (Phase 3), mirroring the web's
/// `isFirebaseConfigured` switch.
///
/// On Android the config comes from `android/app/google-services.json`
/// (downloaded from the Firebase console — see the Phase 3 setup steps).
/// When that file is absent, [Firebase.initializeApp] throws; we catch
/// it and the app keeps running on its local mock data exactly as
/// before, with [firebaseReady] false so auth UI can explain itself.
bool firebaseReady = false;

Future<bool> initFirebase() async {
  try {
    await Firebase.initializeApp();
    firebaseReady = true;
    // App Check is intentionally NOT activated in the app right now.
    //
    // History: this build previously activated firebase_app_check
    // with the DEBUG provider. On a real device that token is not
    // registered in the console, so the debug-token exchange fails,
    // token retrieval throws, and every firebase_ai call died
    // client-side with an "App verification failed" error — the app
    // was blocking itself. Since 2026-12-02 the Firebase AI Logic API
    // in the console is set to UNENFORCED (monitoring only), so AI
    // calls go out with no App Check token and are accepted.
    //
    // App Check activation returns together with the Play Integrity
    // registration of the Android app, which must land BEFORE Google
    // re-enforces App Check for AI Logic on 21 Jan 2027. When that
    // happens: add firebase_app_check back as a direct dependency,
    // activate with the Play Integrity provider here, and only then
    // ship. (The plugin is present transitively via firebase_ai, but
    // without activation it never installs a provider or fetches a
    // token, so AI calls simply go out tokenless.)
  } catch (_) {
    firebaseReady = false;
  }
  return firebaseReady;
}
