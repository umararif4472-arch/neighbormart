import 'package:firebase_auth/firebase_auth.dart';

import '../../core/firebase/firebase_init.dart';
import '../../data/services/ai/ai_errors.dart';
import '../../state/app_state.dart';

/// The uid the AI / alerts / bookings services should act for.
///
/// In live mode the Firestore security rules key everything to the
/// Firebase Auth uid, so that wins whenever Firebase is ready; the
/// demo/local [AppState.currentUser] id is the fallback (mirrors how
/// the rest of the app resolves identity — see auth_service.dart).
/// Returns null when signed out: AI calls then pass no user id (the
/// web does the same — no per-user cap, and alerts/bookings are
/// simply unavailable).
String? aiUserId(AppState state) {
  if (firebaseReady) {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }
  if (!state.isLoggedIn) return null;
  try {
    return state.currentUser.id;
  } catch (_) {
    return null;
  }
}

/// User-facing text for an AI failure: the service's own friendly
/// message when it is an [AiServiceError], else a generic fallback.
String aiErrorText(Object error) {
  if (error is AiServiceError) return error.message;
  return 'Something went wrong — please try again.';
}
