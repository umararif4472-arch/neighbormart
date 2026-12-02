import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firebase/firebase_init.dart';
import '../models/search_alert.dart';
import 'ai/ai_filters.dart';
import 'api_exception.dart';

/// Saved search alerts — port of web `services/searchAlerts.ts` +
/// `services/live/searchAlerts.ts` behind one class: live mode writes
/// to the `searchAlerts` Firestore collection (owner-private by
/// rules), local mode keeps an in-memory store with identical
/// semantics and errors. Stored only — no notification is ever sent
/// in this release.
class SearchAlertsService {
  /// Optional Firestore override (tests); defaults to the singleton.
  final FirebaseFirestore? firestore;

  SearchAlertsService({this.firestore});

  FirebaseFirestore get _db => firestore ?? FirebaseFirestore.instance;

  // Local-mode store (shared across instances, like the web mock store).
  static final List<SearchAlert> _localAlerts = [];
  static int _localSeq = 0;

  Future<SearchAlert> createSearchAlert(
    String uid,
    String text,
    AiSearchFilters filters,
  ) async {
    if (uid.isEmpty) {
      throw const ApiException('unauthenticated', 'Sign in to save an alert.');
    }
    final clean = sanitizeText(text, 300).trim();
    if (clean.isEmpty) {
      throw const ApiException(
        'invalid',
        'There is nothing to save yet — run a smart search first.',
      );
    }
    final alert = SearchAlert(
      id: '',
      uid: uid,
      text: clean,
      filters: filters,
      createdAt: DateTime.now(),
      active: true,
    );
    if (firebaseReady) {
      final ref = await _db.collection('searchAlerts').add(alert.toMap());
      return SearchAlert(
        id: ref.id,
        uid: alert.uid,
        text: alert.text,
        filters: alert.filters,
        createdAt: alert.createdAt,
        active: alert.active,
      );
    }
    final stored = SearchAlert(
      id: 'alert-${++_localSeq}',
      uid: alert.uid,
      text: alert.text,
      filters: alert.filters,
      createdAt: alert.createdAt,
      active: alert.active,
    );
    _localAlerts.add(stored);
    return stored;
  }

  Future<List<SearchAlert>> getSearchAlerts(String uid) async {
    if (uid.isEmpty) return [];
    if (firebaseReady) {
      // where(uid) only, sorted in memory: alert counts per user are
      // tiny, and this avoids needing a composite index.
      final snap = await _db
          .collection('searchAlerts')
          .where('uid', isEqualTo: uid)
          .get();
      final alerts = snap.docs
          .map((d) => SearchAlert.fromMap(d.id, d.data()))
          .toList();
      alerts.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return alerts;
    }
    final mine = _localAlerts.where((a) => a.uid == uid).toList();
    mine.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return mine;
  }

  Future<void> deleteSearchAlert(String alertId, String uid) async {
    if (firebaseReady) {
      final ref = _db.collection('searchAlerts').doc(alertId);
      final snap = await ref.get();
      if (!snap.exists || snap.data() == null) {
        throw const ApiException('not-found', 'That alert no longer exists.');
      }
      final existing = SearchAlert.fromMap(snap.id, snap.data()!);
      if (existing.uid != uid) {
        throw const ApiException(
          'forbidden',
          'You can only delete your own alerts.',
        );
      }
      await ref.delete();
      return;
    }
    final index = _localAlerts.indexWhere((a) => a.id == alertId);
    if (index == -1) {
      throw const ApiException('not-found', 'That alert no longer exists.');
    }
    if (_localAlerts[index].uid != uid) {
      throw const ApiException(
        'forbidden',
        'You can only delete your own alerts.',
      );
    }
    _localAlerts.removeAt(index);
  }
}
