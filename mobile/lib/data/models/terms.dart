/// Terms & Requirements (Umar-approved, v1) — the compulsory owner
/// requirements for borrow/rent postings and the borrower's accepted
/// snapshot stored on each request.
///
/// Rules baked into this model:
///  * CNIC copy + original CNIC at pickup are locked/default for
///    every borrow/rent listing (see [ListingRequirements.effective]).
///  * A driving licence is compulsory for self-drive vehicles.
///  * Security cheque, cash security deposit (amount), utility bill
///    and guarantor are owner-optional.
///  * NO CNIC/licence images are ever stored in the app — documents
///    are shown/checked physically at pickup. Only the checklist
///    booleans/amount below persist.
///  * Sell/purchase listings and arenas are exempt: they carry no
///    requirements and their requests carry no terms snapshot.
library;

/// Current Terms & Requirements version. Stored on every accepted
/// request as `termsVersion` so a future wording change never
/// rewrites what a borrower already agreed to.
const int kTermsVersion = 1;

/// What the owner requires the borrower/renter to bring/provide at
/// pickup. Serialized on the listing as the `requirements` map with
/// exactly these keys (same shape on web):
/// `{cnicCopy, originalCnic, drivingLicence, securityCheque,
///   securityDeposit, utilityBill, guarantor}`
/// All values are booleans except [securityDeposit], which is the
/// cash deposit amount in PKR (0 = no cash deposit required) — an
/// amount, not a flag, because vehicles/properties have no other
/// deposit field to carry it to the borrower.
class ListingRequirements {
  final bool cnicCopy;
  final bool originalCnic;
  final bool drivingLicence;
  final bool securityCheque;

  /// Cash security deposit amount in PKR. 0 = not required.
  final int securityDeposit;
  final bool utilityBill;
  final bool guarantor;

  const ListingRequirements({
    this.cnicCopy = true,
    this.originalCnic = true,
    this.drivingLicence = false,
    this.securityCheque = false,
    this.securityDeposit = 0,
    this.utilityBill = false,
    this.guarantor = false,
  });

  /// The defaults an old listing (posted before Terms & Requirements,
  /// so it has no requirements map) is treated as having: CNIC copy +
  /// original CNIC, plus a driving licence for a self-drive vehicle.
  factory ListingRequirements.defaults({bool selfDriveVehicle = false}) =>
      ListingRequirements(drivingLicence: selfDriveVehicle);

  /// This checklist with the compulsory rows forced on: CNIC copy and
  /// original CNIC can never be unticked, and a self-drive vehicle
  /// always requires a driving licence — even if a stored/legacy map
  /// says otherwise.
  ListingRequirements effective({bool selfDriveVehicle = false}) {
    return copyWith(
      cnicCopy: true,
      originalCnic: true,
      drivingLicence: drivingLicence || selfDriveVehicle,
    );
  }

  bool get hasSecurityDeposit => securityDeposit > 0;

  ListingRequirements copyWith({
    bool? cnicCopy,
    bool? originalCnic,
    bool? drivingLicence,
    bool? securityCheque,
    int? securityDeposit,
    bool? utilityBill,
    bool? guarantor,
  }) {
    return ListingRequirements(
      cnicCopy: cnicCopy ?? this.cnicCopy,
      originalCnic: originalCnic ?? this.originalCnic,
      drivingLicence: drivingLicence ?? this.drivingLicence,
      securityCheque: securityCheque ?? this.securityCheque,
      securityDeposit: securityDeposit ?? this.securityDeposit,
      utilityBill: utilityBill ?? this.utilityBill,
      guarantor: guarantor ?? this.guarantor,
    );
  }

  Map<String, dynamic> toMap() => <String, dynamic>{
    'cnicCopy': cnicCopy,
    'originalCnic': originalCnic,
    'drivingLicence': drivingLicence,
    'securityCheque': securityCheque,
    'securityDeposit': securityDeposit,
    'utilityBill': utilityBill,
    'guarantor': guarantor,
  };

  /// Tolerant parse: a missing/partial map (legacy listing, or a doc
  /// written by another client) falls back to the compulsory defaults
  /// rather than crashing browse. [securityDeposit] accepts a number;
  /// a stray boolean `true` (flag-style writers) is treated as
  /// "required, amount unknown" = 0 here and surfaced via the
  /// snapshot's separate `deposit` field instead.
  static ListingRequirements? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    bool flag(String key, {bool fallback = false}) =>
        map[key] is bool ? map[key] as bool : fallback;
    final depositRaw = map['securityDeposit'];
    return ListingRequirements(
      cnicCopy: flag('cnicCopy', fallback: true),
      originalCnic: flag('originalCnic', fallback: true),
      drivingLicence: flag('drivingLicence'),
      securityCheque: flag('securityCheque'),
      securityDeposit: depositRaw is num ? depositRaw.toInt() : 0,
      utilityBill: flag('utilityBill'),
      guarantor: flag('guarantor'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ListingRequirements &&
      other.cnicCopy == cnicCopy &&
      other.originalCnic == originalCnic &&
      other.drivingLicence == drivingLicence &&
      other.securityCheque == securityCheque &&
      other.securityDeposit == securityDeposit &&
      other.utilityBill == utilityBill &&
      other.guarantor == guarantor;

  @override
  int get hashCode => Object.hash(
    cnicCopy,
    originalCnic,
    drivingLicence,
    securityCheque,
    securityDeposit,
    utilityBill,
    guarantor,
  );
}

/// The exact terms a borrower/renter accepted, frozen onto the
/// request at send time (`termsSnapshot`) so later listing edits
/// never change what was agreed. Dates are ISO strings, matching
/// `termsAcceptedAt`.
class TermsSnapshot {
  final ListingRequirements requirements;

  /// Total price for the requested period in PKR (0 for free borrow).
  final int priceTotal;

  /// Refundable cash deposit due at pickup in PKR (0 = none).
  final int deposit;

  /// ISO string of the pickup/start date.
  final String pickupAt;

  /// ISO string of the return-by/end date.
  final String returnBy;

  const TermsSnapshot({
    required this.requirements,
    required this.priceTotal,
    required this.deposit,
    required this.pickupAt,
    required this.returnBy,
  });

  Map<String, dynamic> toMap() => <String, dynamic>{
    'requirements': requirements.toMap(),
    'priceTotal': priceTotal,
    'deposit': deposit,
    'pickupAt': pickupAt,
    'returnBy': returnBy,
  };

  static TermsSnapshot? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    return TermsSnapshot(
      requirements:
          ListingRequirements.fromMap(map['requirements']) ??
          const ListingRequirements(),
      priceTotal: (map['priceTotal'] as num?)?.toInt() ?? 0,
      deposit: (map['deposit'] as num?)?.toInt() ?? 0,
      pickupAt: map['pickupAt'] as String? ?? '',
      returnBy: map['returnBy'] as String? ?? '',
    );
  }
}

/// Inclusive day count for a borrow/rent period (same convention as
/// the overlap/max-duration checks in AppState).
int termsPeriodDays(DateTime start, DateTime end) {
  final s = DateTime(start.year, start.month, start.day);
  final e = DateTime(end.year, end.month, end.day);
  final days = e.difference(s).inDays + 1;
  return days < 1 ? 1 : days;
}
