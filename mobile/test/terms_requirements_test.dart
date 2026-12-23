import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/data/models/borrow_request.dart';
import 'package:neighbor_mart/data/models/firestore_maps.dart';
import 'package:neighbor_mart/data/models/listing.dart';
import 'package:neighbor_mart/data/models/terms.dart';
import 'package:neighbor_mart/state/app_state.dart';
import 'package:neighbor_mart/ui/features/terms/terms_widgets.dart';

VehicleListing _vehicle({
  ListingType type = ListingType.rent,
  bool withDriver = false,
  ListingRequirements? requirements,
  bool ownerAcknowledged = false,
  int price = 5000,
  PriceUnit unit = PriceUnit.day,
}) {
  final now = DateTime(2026, 12, 23);
  return VehicleListing(
    id: 'v-terms-test',
    ownerId: 'u-owner',
    listingType: type,
    title: 'Test Corolla',
    description: 'A test vehicle listing.',
    price: price,
    priceUnit: unit,
    location: const ListingLocation(
      lat: 31.5,
      lng: 74.3,
      city: 'Lahore',
      area: 'DHA',
    ),
    createdAt: now,
    updatedAt: now,
    requirements: requirements,
    ownerAcknowledged: ownerAcknowledged,
    details: VehicleDetails(
      make: 'Toyota',
      model: 'Corolla',
      year: 2021,
      mileageKm: 40000,
      fuelType: VehicleFuelType.petrol,
      transmission: VehicleTransmission.automatic,
      condition: 'Good',
      withDriver: withDriver,
      registrationCity: 'Lahore',
    ),
  );
}

void main() {
  group('ListingRequirements', () {
    test('defaults are CNIC copy + original, licence only self-drive', () {
      final plain = ListingRequirements.defaults();
      expect(plain.cnicCopy, isTrue);
      expect(plain.originalCnic, isTrue);
      expect(plain.drivingLicence, isFalse);
      expect(
        ListingRequirements.defaults(selfDriveVehicle: true).drivingLicence,
        isTrue,
      );
    });

    test('effective() forces the locked rows back on', () {
      const stored = ListingRequirements(
        cnicCopy: false,
        originalCnic: false,
        securityCheque: true,
        securityDeposit: 10000,
      );
      final eff = stored.effective(selfDriveVehicle: true);
      expect(eff.cnicCopy, isTrue);
      expect(eff.originalCnic, isTrue);
      expect(eff.drivingLicence, isTrue);
      expect(eff.securityCheque, isTrue);
      expect(eff.securityDeposit, 10000);
    });

    test('map shape is exactly the agreed keys; parse is tolerant', () {
      const r = ListingRequirements(
        drivingLicence: true,
        securityDeposit: 25000,
        utilityBill: true,
        guarantor: true,
      );
      expect(r.toMap(), {
        'cnicCopy': true,
        'originalCnic': true,
        'drivingLicence': true,
        'securityCheque': false,
        'securityDeposit': 25000,
        'utilityBill': true,
        'guarantor': true,
      });
      expect(ListingRequirements.fromMap(r.toMap()), r);
      expect(ListingRequirements.fromMap(null), isNull);
      expect(ListingRequirements.fromMap('junk'), isNull);
      // Legacy/partial map: compulsory defaults fill the gaps.
      final partial = ListingRequirements.fromMap({'securityCheque': true})!;
      expect(partial.cnicCopy, isTrue);
      expect(partial.originalCnic, isTrue);
      expect(partial.securityCheque, isTrue);
    });
  });

  group('listing terms applicability + price total', () {
    test('borrow/rent required; sell/purchase/arena exempt', () {
      expect(_vehicle().termsRequired, isTrue);
      expect(_vehicle(type: ListingType.borrow).termsRequired, isTrue);
      expect(_vehicle(type: ListingType.sell).termsRequired, isFalse);
      expect(_vehicle(type: ListingType.purchase).termsRequired, isFalse);
      final s = AppState();
      final arena = s.listings.firstWhere(
        (l) => l.section == ListingSection.arenas,
      );
      expect(arena.listingType, ListingType.rent);
      expect(arena.termsRequired, isFalse);
    });

    test('legacy self-drive vehicle defaults include the licence', () {
      final legacy = _vehicle(); // no requirements stored
      expect(legacy.effectiveRequirements.cnicCopy, isTrue);
      expect(legacy.effectiveRequirements.originalCnic, isTrue);
      expect(legacy.effectiveRequirements.drivingLicence, isTrue);
      expect(
        _vehicle(withDriver: true).effectiveRequirements.drivingLicence,
        isFalse,
      );
    });

    test('priceTotalFor scales by unit; borrow is free', () {
      final start = DateTime(2027, 1, 1);
      final end = DateTime(2027, 1, 3); // 3 inclusive days
      expect(_vehicle().priceTotalFor(start, end), 15000);
      expect(
        _vehicle(unit: PriceUnit.week).priceTotalFor(start, end),
        5000, // one started week
      );
      expect(_vehicle(unit: PriceUnit.month).priceTotalFor(start, end), 5000);
      expect(
        _vehicle(type: ListingType.borrow, price: 0).priceTotalFor(start, end),
        0,
      );
    });
  });

  group('Firestore maps', () {
    test('listing writes requirements + ownerAcknowledged, reads back', () {
      final listing = _vehicle(
        requirements: const ListingRequirements(
          drivingLicence: true,
          securityCheque: true,
          securityDeposit: 50000,
        ),
        ownerAcknowledged: true,
      );
      final map = listing.toFirestoreMap();
      expect(map['requirements'], {
        'cnicCopy': true,
        'originalCnic': true,
        'drivingLicence': true,
        'securityCheque': true,
        'securityDeposit': 50000,
        'utilityBill': false,
        'guarantor': false,
        'ownerAcknowledged': true,
      });
      expect(map['ownerAcknowledged'], isTrue);
      final back = ListingFirestoreMap.fromMap(listing.id, map);
      expect(back.requirements, listing.requirements);
      expect(back.ownerAcknowledged, isTrue);
    });

    test('sell listing serializes exactly as before (no terms keys)', () {
      final map = _vehicle(type: ListingType.sell).toFirestoreMap();
      expect(map.containsKey('requirements'), isFalse);
      expect(map.containsKey('ownerAcknowledged'), isFalse);
    });

    test('request snapshot round-trips; legacy doc parses to nulls', () {
      final request = BorrowRequest(
        id: 'req-terms',
        itemId: 'v-terms-test',
        borrowerId: 'u-borrower',
        period: BorrowPeriod(
          start: DateTime(2027, 1, 1),
          end: DateTime(2027, 1, 3),
        ),
        note: '',
        status: 'pending',
        createdAt: DateTime(2026, 12, 23, 20, 30),
        termsSnapshot: const TermsSnapshot(
          requirements: ListingRequirements(
            drivingLicence: true,
            securityDeposit: 50000,
            guarantor: true,
          ),
          priceTotal: 15000,
          deposit: 50000,
          pickupAt: '2027-01-01T00:00:00.000',
          returnBy: '2027-01-03T00:00:00.000',
        ),
        termsAcceptedAt: '2026-12-23T20:30:00.000',
        termsVersion: kTermsVersion,
      );
      final map = request.toFirestoreMap('u-owner');
      expect(map['termsVersion'], 1);
      expect(map['termsAcceptedAt'], '2026-12-23T20:30:00.000');
      expect((map['termsSnapshot'] as Map)['priceTotal'], 15000);
      expect(
        ((map['termsSnapshot'] as Map)['requirements'] as Map)['guarantor'],
        isTrue,
      );
      final back = BorrowRequestFirestoreMap.fromMap(request.id, map);
      expect(back.termsSnapshot?.deposit, 50000);
      expect(back.termsSnapshot?.requirements.drivingLicence, isTrue);
      expect(back.termsAcceptedAt, request.termsAcceptedAt);
      expect(back.termsVersion, 1);

      final legacy = BorrowRequestFirestoreMap.fromMap('req-old', {
        'listingId': 'i-drill',
        'borrowerId': 'u-borrower',
        'period': {'start': '2026-12-01', 'end': '2026-12-02'},
        'status': 'pending',
        'createdAt': '2026-11-30T10:00:00.000',
      });
      expect(legacy.termsSnapshot, isNull);
      expect(legacy.termsAcceptedAt, isNull);
      expect(legacy.termsVersion, isNull);
    });
  });

  group('AppState enforcement', () {
    test('borrow request blocked until terms accepted, then frozen', () {
      final s = AppState();
      final start = DateTime.now().add(const Duration(days: 30));
      final end = start.add(const Duration(days: 1));
      // Find a borrowable seed item whose only blocker is the terms
      // gate (no approved overlap on those dates).
      var done = false;
      for (final item in s.items) {
        if (item.ownerId == s.currentUser.id || !item.isAvailable) continue;
        if (item.borrowTerms.maxDurationDays < 2) continue;
        final blocked = s.createBorrowRequest(item, start, end, 'hi');
        if (blocked == null || !blocked.contains('Terms & Requirements')) {
          continue;
        }
        final err = s.createBorrowRequest(
          item,
          start,
          end,
          'hi',
          termsAccepted: true,
        );
        expect(err, isNull);
        final req = s.requests.firstWhere((r) => r.itemId == item.id);
        expect(req.termsVersion, 1);
        expect(DateTime.tryParse(req.termsAcceptedAt!), isNotNull);
        expect(req.termsSnapshot, isNotNull);
        expect(req.termsSnapshot!.requirements.cnicCopy, isTrue);
        expect(req.termsSnapshot!.requirements.originalCnic, isTrue);
        expect(
          req.termsSnapshot!.pickupAt,
          DateTime(start.year, start.month, start.day).toIso8601String(),
        );
        done = true;
        break;
      }
      expect(done, isTrue, reason: 'a seed item should be borrowable');
    });

    test('rent vehicle blocked until accepted; snapshot has licence', () {
      final s = AppState();
      final vehicle = s.listings.whereType<VehicleListing>().firstWhere(
        (l) =>
            l.listingType == ListingType.rent &&
            !l.details.withDriver &&
            l.ownerId != s.currentUser.id &&
            l.status == ListingStatus.active,
      );
      final start = DateTime.now().add(const Duration(days: 60));
      final period = BorrowPeriod(
        start: start,
        end: start.add(const Duration(days: 2)),
      );
      final blocked = s.createListingRequest(listing: vehicle, period: period);
      expect(blocked, contains('Terms & Requirements'));
      final err = s.createListingRequest(
        listing: vehicle,
        period: period,
        termsAccepted: true,
      );
      expect(err, isNull);
      final req = s.requests.firstWhere((r) => r.itemId == vehicle.id);
      expect(req.termsSnapshot!.requirements.drivingLicence, isTrue);
      expect(req.termsSnapshot!.requirements.cnicCopy, isTrue);
      expect(
        req.termsSnapshot!.priceTotal,
        vehicle.priceTotalFor(period.start, period.end),
      );
      expect(req.termsVersion, 1);
    });

    test('sell offer needs no terms and stores no snapshot', () {
      final s = AppState();
      final civic = s.listingByIdOrNull('v-civic')!;
      final today = DateTime.now();
      final err = s.createListingRequest(
        listing: civic,
        period: BorrowPeriod(start: today, end: today),
        offerAmount: civic.price,
      );
      expect(err, isNull);
      final req = s.requests.firstWhere(
        (r) => r.itemId == 'v-civic' && r.offerAmount == civic.price,
      );
      expect(req.termsSnapshot, isNull);
      expect(req.termsAcceptedAt, isNull);
      expect(req.termsVersion, isNull);
    });

    test('createItem stores locked checklist + acknowledgement', () {
      final s = AppState();
      final item = s.createItem(
        title: 'Terms test drill',
        category: 'Tools',
        description: 'A drill for the terms test.',
        condition: 'Good',
        maxDurationDays: 5,
        depositAmount: 2000,
        requirements: const ListingRequirements(
          cnicCopy: false, // locked: must be forced back on
          originalCnic: false,
          securityCheque: true,
          securityDeposit: 2000,
        ),
        ownerAcknowledged: true,
      );
      expect(item.requirements!.cnicCopy, isTrue);
      expect(item.requirements!.originalCnic, isTrue);
      expect(item.requirements!.securityCheque, isTrue);
      expect(item.ownerAcknowledged, isTrue);
      expect(item.termsDeposit, 2000);
    });

    test('addListing forces locked rows on a stored checklist', () {
      final s = AppState();
      s.addListing(
        _vehicle(
          requirements: const ListingRequirements(cnicCopy: false),
          ownerAcknowledged: true,
        ),
      );
      final stored = s.listingByIdOrNull('v-terms-test')!;
      expect(stored.requirements!.cnicCopy, isTrue);
      expect(stored.requirements!.drivingLicence, isTrue); // self-drive
      expect(stored.ownerAcknowledged, isTrue);
    });
  });

  group('widgets', () {
    testWidgets('owner section: locked rows disabled, ack toggles', (
      tester,
    ) async {
      var ack = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: StatefulBuilder(
                builder: (context, setState) => OwnerRequirementsSection(
                  value: const ListingRequirements(),
                  onChanged: (_) {},
                  acknowledged: ack,
                  onAcknowledgedChanged: (v) => setState(() => ack = v),
                  showDrivingLicence: true,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Requirements at pickup (compulsory)'), findsOneWidget);
      expect(find.textContaining('Compulsory for self-drive'), findsOneWidget);
      // Locked compulsory checkboxes cannot be unticked.
      final locked = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .where((c) => c.onChanged == null);
      expect(locked.length, 3); // CNIC copy, original, licence
      expect(locked.every((c) => c.value == true), isTrue);

      await tester.ensureVisible(
        find.textContaining('I will physically verify'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('I will physically verify'));
      await tester.pump();
      expect(ack, isTrue);
    });

    testWidgets('borrower sheet: agree required before send', (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showBorrowerTermsSheet(
                    context,
                    title: 'Test Corolla',
                    requirements: const ListingRequirements(
                      drivingLicence: true,
                      securityDeposit: 50000,
                    ),
                    priceTotal: 15000,
                    deposit: 50000,
                    pickupAt: DateTime(2027, 1, 1),
                    returnBy: DateTime(2027, 1, 3),
                    isVehicle: true,
                    selfDriveVehicle: true,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Terms & requirements'), findsOneWidget);
      expect(find.textContaining('Original CNIC'), findsWidgets);
      expect(find.textContaining('traffic challans'), findsOneWidget);
      expect(
        find.textContaining('NeighborMart is only a platform'),
        findsOneWidget,
      );
      final send = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Agree & send request'),
      );
      expect(send.onPressed, isNull); // blocked until agreed

      await tester.tap(find.textContaining('I have read and agree'));
      await tester.pump();
      await tester.tap(find.text('Agree & send request'));
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });

    testWidgets('owner request card shows acceptance + warning', (
      tester,
    ) async {
      final request = BorrowRequest(
        id: 'req-1',
        itemId: 'v-terms-test',
        borrowerId: 'u-borrower',
        period: BorrowPeriod(
          start: DateTime(2027, 1, 1),
          end: DateTime(2027, 1, 3),
        ),
        note: '',
        status: 'pending',
        createdAt: DateTime(2026, 12, 23),
        termsSnapshot: const TermsSnapshot(
          requirements: ListingRequirements(drivingLicence: true),
          priceTotal: 15000,
          deposit: 0,
          pickupAt: '2027-01-01T00:00:00.000',
          returnBy: '2027-01-03T00:00:00.000',
        ),
        termsAcceptedAt: '2026-12-23T20:30:00.000',
        termsVersion: 1,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RequestTermsCard(request: request, isLending: true),
          ),
        ),
      );
      expect(find.textContaining('Terms accepted'), findsOneWidget);
      expect(find.textContaining('Dec 23 2026, 20:30'), findsOneWidget);
      expect(find.textContaining('driving licence'), findsOneWidget);
      expect(
        find.textContaining('physically verify every ticked'),
        findsOneWidget,
      );
    });
  });
}
