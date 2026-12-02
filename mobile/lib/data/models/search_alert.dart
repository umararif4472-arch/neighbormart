import 'package:cloud_firestore/cloud_firestore.dart';

import '../services/ai/ai_filters.dart';

/// Saved search alert (Feature 2 — smart search), mirroring web
/// `src/types/searchAlert.ts`. A signed-in user can save a
/// smart-search request that found nothing, so they can re-run it
/// later. Honest scope: the alert is only stored and listed back to
/// its owner — NO notification is ever sent (there is no push/email
/// sender in this release), and UI copy must never promise one.
class SearchAlert {
  final String id;

  /// Owner — alerts are private to their creator.
  final String uid;

  /// The original natural-language request, as typed/spoken.
  final String text;
  final AiSearchFilters filters;
  final DateTime createdAt;
  final bool active;

  const SearchAlert({
    required this.id,
    required this.uid,
    required this.text,
    required this.filters,
    required this.createdAt,
    required this.active,
  });

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'text': text,
      'filters': filters.toMap(),
      'createdAt': createdAt.toIso8601String(),
      'active': active,
    };
  }

  factory SearchAlert.fromMap(String id, Map<String, dynamic> map) {
    final rawCreated = map['createdAt'];
    final DateTime createdAt;
    if (rawCreated is Timestamp) {
      createdAt = rawCreated.toDate();
    } else if (rawCreated is String) {
      createdAt = DateTime.tryParse(rawCreated) ?? DateTime.now();
    } else {
      createdAt = DateTime.now();
    }
    return SearchAlert(
      id: id,
      uid: map['uid'] as String? ?? '',
      text: map['text'] as String? ?? '',
      filters: validateAiSearchFilters(map['filters']),
      createdAt: createdAt,
      active: map['active'] as bool? ?? true,
    );
  }
}
