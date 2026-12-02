import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firebase/firebase_init.dart';
import '../models/service_booking.dart';
import 'ai/ai_filters.dart';
import 'api_exception.dart';
import 'service_booking_validation.dart';
import 'services_catalog.dart';

/// NeighborMart Services bookings — port of web
/// `services/serviceBookings.ts` + `services/live/serviceBookings.ts`
/// behind one class. Live mode writes to the `serviceBookings`
/// Firestore collection (owner-private by rules; admins read all and
/// move statuses); local mode keeps an in-memory store with the same
/// semantics for owner flows. Payment stays offline — nothing here
/// charges anyone.
///
/// Local-mode admin note: there is no local user store to check a
/// role against, so [getAllServiceBookings] and
/// [setServiceBookingStatus] always fail with 'forbidden' in local
/// mode (admin work requires the live backend).
class ServiceBookingsService {
  /// Optional Firestore override (tests); defaults to the singleton.
  final FirebaseFirestore? firestore;

  ServiceBookingsService({this.firestore});

  FirebaseFirestore get _db => firestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _bookings =>
      _db.collection('serviceBookings');

  // Local-mode store (shared across instances, like the web mock store).
  static final List<ServiceBooking> _localBookings = [];
  static int _localSeq = 0;

  Future<void> _requireAdmin(String actorId) async {
    if (!firebaseReady) {
      throw const ApiException('forbidden', 'Admin access required.');
    }
    final snap = await _db.collection('users').doc(actorId).get();
    final data = snap.data();
    if (data == null || data['role'] != 'admin') {
      throw const ApiException('forbidden', 'Admin access required.');
    }
  }

  Future<ServiceBooking> _bookingOrThrow(String bookingId) async {
    final snap = await _bookings.doc(bookingId).get();
    if (!snap.exists || snap.data() == null) {
      throw const ApiException('not-found', 'That booking no longer exists.');
    }
    return ServiceBooking.fromMap(snap.id, snap.data()!);
  }

  ServiceBooking _localBookingOrThrow(String bookingId) {
    for (final booking in _localBookings) {
      if (booking.id == bookingId) return booking;
    }
    throw const ApiException('not-found', 'That booking no longer exists.');
  }

  /// Create a booking for one user. The service name and price are
  /// SNAPSHOTTED from the catalog at booking time (null price = the
  /// percent-priced Sell It For Me), and every booking starts
  /// 'requested'.
  Future<ServiceBooking> createServiceBooking(
    String uid,
    CreateServiceBookingInput input,
  ) async {
    if (uid.isEmpty) {
      throw const ApiException('unauthenticated', 'Sign in to book a service.');
    }
    final problem = firstServiceBookingError(
      validateServiceBookingInput(input),
    );
    if (problem != null) throw ApiException('invalid', problem);
    final service = serviceById(input.serviceId);
    if (service == null) {
      throw const ApiException('invalid', 'Pick one of the services.');
    }

    final draft = ServiceBooking(
      id: '',
      uid: uid,
      serviceId: service.id,
      serviceName: service.name,
      pricePkr: service.pricePkr,
      listingRef: sanitizeText(input.listingRef ?? '', 300).trim(),
      area: sanitizeText(input.area, 120).trim(),
      phone: sanitizeText(input.phone, 24).trim(),
      preferredDate: input.preferredDate,
      timeWindow: input.timeWindow,
      notes: sanitizeText(input.notes ?? '', 1000).trim(),
      status: ServiceBookingStatus.requested,
      createdAt: DateTime.now(),
    );
    if (firebaseReady) {
      final ref = await _bookings.add(draft.toMap());
      return draft.copyWithId(ref.id);
    }
    final stored = draft.copyWithId('svcbk-${++_localSeq}');
    _localBookings.add(stored);
    return stored;
  }

  /// One user's bookings, newest first. Never returns anyone else's.
  Future<List<ServiceBooking>> getMyServiceBookings(String uid) async {
    if (uid.isEmpty) return [];
    if (firebaseReady) {
      // where(uid) only, sorted in memory — per-user counts are small
      // and this avoids needing a composite index (same as alerts).
      final snap = await _bookings.where('uid', isEqualTo: uid).get();
      final mine = snap.docs
          .map((d) => ServiceBooking.fromMap(d.id, d.data()))
          .toList();
      mine.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return mine;
    }
    final mine = _localBookings.where((b) => b.uid == uid).toList();
    mine.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return mine;
  }

  /// Owner cancel — only a still-'requested' booking can be cancelled.
  Future<ServiceBooking> cancelServiceBooking(
    String bookingId,
    String uid,
  ) async {
    if (firebaseReady) {
      final booking = await _bookingOrThrow(bookingId);
      if (booking.uid != uid) {
        throw const ApiException(
          'forbidden',
          'You can only cancel your own bookings.',
        );
      }
      if (booking.status != ServiceBookingStatus.requested) {
        throw ApiException(
          'invalid',
          'This booking is already ${booking.status.name} — message the team if you need a change.',
        );
      }
      await _bookings.doc(bookingId).update({'status': 'cancelled'});
      return booking.copyWith(status: ServiceBookingStatus.cancelled);
    }
    final booking = _localBookingOrThrow(bookingId);
    if (booking.uid != uid) {
      throw const ApiException(
        'forbidden',
        'You can only cancel your own bookings.',
      );
    }
    if (booking.status != ServiceBookingStatus.requested) {
      throw ApiException(
        'invalid',
        'This booking is already ${booking.status.name} — message the team if you need a change.',
      );
    }
    final updated = booking.copyWith(status: ServiceBookingStatus.cancelled);
    final index = _localBookings.indexWhere((b) => b.id == bookingId);
    _localBookings[index] = updated;
    return updated;
  }

  /// Admin: every booking, newest first (capped at 100, like the web).
  Future<List<ServiceBooking>> getAllServiceBookings(String actorId) async {
    await _requireAdmin(actorId);
    // Single-field orderBy on createdAt — no composite index needed.
    final snap = await _bookings
        .orderBy('createdAt', descending: true)
        .limit(100)
        .get();
    return snap.docs
        .map((d) => ServiceBooking.fromMap(d.id, d.data()))
        .toList();
  }

  /// Admin: move a booking to confirmed / completed / cancelled.
  Future<void> setServiceBookingStatus(
    String actorId,
    String bookingId,
    ServiceBookingStatus status,
  ) async {
    await _requireAdmin(actorId);
    await _bookingOrThrow(bookingId);
    await _bookings.doc(bookingId).update({'status': status.name});
  }
}

extension on ServiceBooking {
  ServiceBooking copyWithId(String newId) {
    return ServiceBooking(
      id: newId,
      uid: uid,
      serviceId: serviceId,
      serviceName: serviceName,
      pricePkr: pricePkr,
      listingRef: listingRef,
      area: area,
      phone: phone,
      preferredDate: preferredDate,
      timeWindow: timeWindow,
      notes: notes,
      status: status,
      createdAt: createdAt,
    );
  }
}
