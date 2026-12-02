import 'package:firebase_app_check/firebase_app_check.dart';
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
    // App Check (AI features): the DEBUG provider is used for this
    // TEST build — the Android app is not yet registered in App Check
    // in the console, so AI calls may be rejected until the debug
    // token printed on first run is registered there (App Check →
    // Apps → Manage debug tokens). Failures surface as honest
    // app-check errors from the AI service, never crashes, so
    // activation itself is best-effort here.
    //
    // NOTE: firebase_app_check 0.5.2's activate() takes
    // `providerAndroid:` with an AndroidAppCheckProvider (the old
    // `androidProvider: AndroidProvider.debug` enum API is gone).
    // Play Integrity (const AndroidPlayIntegrityProvider()) is the
    // release path once the app is registered.
    try {
      await FirebaseAppCheck.instance.activate(
        providerAndroid: const AndroidDebugProvider(),
      );
    } catch (_) {}
  } catch (_) {
    firebaseReady = false;
  }
  return firebaseReady;
}
