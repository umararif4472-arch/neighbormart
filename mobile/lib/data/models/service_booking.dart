import 'package:cloud_firestore/cloud_firestore.dart';

/// NeighborMart Services bookings — mirrors web `src/types/service.ts`.
///
/// A booking is a request the team works offline: in this release
/// there is NO online payment — the customer pays when the service is
/// done (cash / bank transfer).
enum ServiceTimeWindow {
  morning,
  afternoon,
  evening;

  String get label => switch (this) {
    ServiceTimeWindow.morning => 'Morning',
    ServiceTimeWindow.afternoon => 'Afternoon',
    ServiceTimeWindow.evening => 'Evening',
  };
}

enum ServiceBookingStatus { requested, confirmed, completed, cancelled }

ServiceTimeWindow _timeWindowFromName(Object? value) {
  for (final w in ServiceTimeWindow.values) {
    if (w.name == value) return w;
  }
  return ServiceTimeWindow.morning;
}

ServiceBookingStatus _statusFromName(Object? value) {
  for (final s in ServiceBookingStatus.values) {
    if (s.name == value) return s;
  }
  return ServiceBookingStatus.requested;
}

DateTime _dateFrom(Object? value) {
  if (value is Timestamp) return value.toDate();
  if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
  return DateTime.now();
}

/// What the booking form submits; the service adds uid/status/snapshots.
class CreateServiceBookingInput {
  final String serviceId;
  final String? listingRef;
  final String area;
  final String phone;

  /// Preferred day, as picked in the form: 'yyyy-mm-dd'.
  final String preferredDate;
  final ServiceTimeWindow timeWindow;
  final String? notes;

  const CreateServiceBookingInput({
    required this.serviceId,
    this.listingRef,
    required this.area,
    required this.phone,
    required this.preferredDate,
    required this.timeWindow,
    this.notes,
  });
}

class ServiceBooking {
  final String id;

  /// Owner — bookings are private to their creator (and admins).
  final String uid;

  /// Catalog id, e.g. 'car-inspection' (see services_catalog.dart).
  final String serviceId;

  /// Service name snapshot at booking time.
  final String serviceName;

  /// Price snapshot at booking time. Null for the percent-priced
  /// service (Sell It For Me — 5% of the final sale price, only if
  /// it sells).
  final int? pricePkr;

  /// Optional free-text link/id of the related listing.
  final String listingRef;

  /// Area of Lahore where the service happens.
  final String area;
  final String phone;

  /// Preferred day, as picked in the form: 'yyyy-mm-dd'.
  final String preferredDate;
  final ServiceTimeWindow timeWindow;
  final String notes;
  final ServiceBookingStatus status;
  final DateTime createdAt;

  const ServiceBooking({
    required this.id,
    required this.uid,
    required this.serviceId,
    required this.serviceName,
    required this.pricePkr,
    required this.listingRef,
    required this.area,
    required this.phone,
    required this.preferredDate,
    required this.timeWindow,
    required this.notes,
    required this.status,
    required this.createdAt,
  });

  ServiceBooking copyWith({ServiceBookingStatus? status}) {
    return ServiceBooking(
      id: id,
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
      status: status ?? this.status,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'serviceId': serviceId,
      'serviceName': serviceName,
      'pricePkr': pricePkr,
      'listingRef': listingRef,
      'area': area,
      'phone': phone,
      'preferredDate': preferredDate,
      'timeWindow': timeWindow.name,
      'notes': notes,
      'status': status.name,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  factory ServiceBooking.fromMap(String id, Map<String, dynamic> map) {
    return ServiceBooking(
      id: id,
      uid: map['uid'] as String? ?? '',
      serviceId: map['serviceId'] as String? ?? '',
      serviceName: map['serviceName'] as String? ?? '',
      pricePkr: (map['pricePkr'] as num?)?.toInt(),
      listingRef: map['listingRef'] as String? ?? '',
      area: map['area'] as String? ?? '',
      phone: map['phone'] as String? ?? '',
      preferredDate: map['preferredDate'] as String? ?? '',
      timeWindow: _timeWindowFromName(map['timeWindow']),
      notes: map['notes'] as String? ?? '',
      status: _statusFromName(map['status']),
      createdAt: _dateFrom(map['createdAt']),
    );
  }
}
