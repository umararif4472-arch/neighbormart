import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/firebase/firebase_init.dart';
import '../../models/listing.dart';

/// One bounded page of browse listings for smart search / advisor
/// ranking. Live mode runs the canonical browse query (active only,
/// optional section / deal-type facets, newest first, one page);
/// any Firestore failure falls back to filtering the caller's local
/// list — a failed read must never crash search.
class ListingQueryService {
  /// Optional Firestore override (tests); defaults to the singleton.
  final FirebaseFirestore? firestore;

  ListingQueryService({this.firestore});

  Future<List<Listing>> fetchPage({
    ListingSection? section,
    ListingType? dealType,
    required int pageSize,
    List<Listing> localFallback = const [],
  }) async {
    if (firebaseReady) {
      try {
        final db = firestore ?? FirebaseFirestore.instance;
        Query<Map<String, dynamic>> query = db
            .collection('listings')
            .where('status', isEqualTo: 'active');
        if (section != null) {
          query = query.where('section', isEqualTo: section.name);
        }
        if (dealType != null) {
          query = query.where('listingType', isEqualTo: dealType.name);
        }
        query = query.orderBy('createdAt', descending: true).limit(pageSize);
        final snap = await query.get();
        return snap.docs
            .map((d) => ListingFirestoreMap.fromMap(d.id, d.data()))
            .toList();
      } catch (_) {
        // Fall through to the local list below.
      }
    }
    final filtered =
        localFallback
            .where(
              (l) =>
                  l.status == ListingStatus.active &&
                  (section == null || l.section == section) &&
                  (dealType == null || l.listingType == dealType),
            )
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return filtered.take(pageSize).toList();
  }
}
