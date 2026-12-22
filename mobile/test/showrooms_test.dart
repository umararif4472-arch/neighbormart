import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:neighbor_mart/core/theme/app_theme.dart';
import 'package:neighbor_mart/data/models/firestore_maps.dart';
import 'package:neighbor_mart/data/models/listing.dart';
import 'package:neighbor_mart/data/models/showroom.dart';
import 'package:neighbor_mart/data/services/showrooms_service.dart';
import 'package:neighbor_mart/state/app_state.dart';
import 'package:neighbor_mart/ui/features/showrooms/showroom_widgets.dart';
import 'package:neighbor_mart/ui/features/showrooms/showrooms_screen.dart';

class FakeShowroomsService extends ShowroomsService {
  Showroom? registered;

  @override
  Future<ShowroomsResult> fetchVerifiedShowrooms() async =>
      ShowroomsResult(kSampleShowrooms, isSampleData: true);

  @override
  Future<List<Listing>> fetchProducts(Showroom showroom) async =>
      kSampleShowroomProducts
          .where((l) => l.showroomId == showroom.id)
          .toList();

  @override
  Future<bool> registerShowroom(Showroom draft) async {
    registered = draft;
    return true;
  }
}

void main() {
  group('Listing purchase + showroom fields', () {
    test('fromMap parses purchase listing with showroom badge fields', () {
      final listing = ListingFirestoreMap.fromMap('p1', {
        'ownerId': 'owner-1',
        'section': 'vehicles',
        'listingType': 'purchase',
        'title': 'Your car — we purchase it',
        'description': 'Bring it in.',
        'price': 5000000,
        'priceUnit': 'fixed',
        'photos': <String>[],
        'location': {'lat': 0, 'lng': 0, 'city': 'Lahore', 'area': 'Jail Road'},
        'status': 'active',
        'createdAt': '2026-12-22T10:00:00.000Z',
        'updatedAt': '2026-12-22T10:00:00.000Z',
        'showroomId': 'owner-1',
        'showroomName': 'Rana Motors',
        'details': <String, dynamic>{},
      });
      expect(listing.listingType, ListingType.purchase);
      expect(listing.showroomId, 'owner-1');
      expect(listing.showroomName, 'Rana Motors');
      final map = listing.toFirestoreMap();
      expect(map['listingType'], 'purchase');
      expect(map['showroomId'], 'owner-1');
      expect(map['showroomName'], 'Rana Motors');
    });

    test('individual listing serializes without showroom fields', () {
      final listing = kSampleShowroomProducts.first.copyWith(
        clearShowroom: true,
      );
      expect(listing.showroomId, isNull);
      final map = listing.toFirestoreMap();
      expect(map.containsKey('showroomId'), isFalse);
      expect(map.containsKey('showroomName'), isFalse);
    });

    test('copyWith attaches showroom and preserves type/details', () {
      final base = kSampleShowroomProducts.first.copyWith(clearShowroom: true);
      final attached = base.copyWith(
        showroomId: 's1',
        showroomName: 'Rana Motors',
      );
      expect(attached, isA<VehicleListing>());
      expect(attached.listingType, ListingType.rent);
      expect(attached.showroomName, 'Rana Motors');
      // Status copy keeps the showroom attribution too.
      final paused = listingWithStatus(attached, ListingStatus.paused);
      expect(paused.showroomId, 's1');
    });

    test('unknown listingType falls back instead of crashing', () {
      final listing = ListingFirestoreMap.fromMap('x1', {
        'section': 'items',
        'listingType': 'future-kind',
        'details': <String, dynamic>{},
        'location': <String, dynamic>{},
      });
      expect(listing.listingType, ListingType.borrow);
      expect(listing.showroomId, isNull);
    });
  });

  group('Showroom model', () {
    test('registration map forces pending and owner uid fields', () {
      final now = DateTime(2026, 12, 22);
      final draft = Showroom(
        id: 'uid-9',
        ownerId: 'uid-9',
        name: 'Rana Motors',
        slug: Showroom.slugify('Rana Motors!'),
        businessType: ShowroomBusinessType.car,
        city: 'Lahore',
        offers: const ShowroomOffers(purchase: true),
        status: ShowroomStatus.verified, // must still write pending
        createdAt: now,
        updatedAt: now,
      );
      final map = draft.toRegistrationMap();
      expect(map['status'], 'pending');
      expect(map['ownerId'], 'uid-9');
      expect(map['slug'], 'rana-motors');
      expect((map['offers'] as Map)['purchase'], isTrue);
      expect(draft.initials, 'RM');
    });

    test('fromMap is tolerant of missing/unknown values', () {
      final s = Showroom.fromMap('uid-1', {
        'name': 'Test Store',
        'businessType': 'spaceships',
        'status': 'whatever',
      });
      expect(s.businessType, ShowroomBusinessType.other);
      expect(s.status, ShowroomStatus.pending);
      expect(s.ownerId, 'uid-1');
      expect(s.isSample, isFalse);
    });

    test('samples are marked sample and cover rent/sell/purchase', () {
      expect(kSampleShowrooms.every((s) => s.isSample), isTrue);
      final types = kSampleShowroomProducts.map((l) => l.listingType).toSet();
      expect(
        types,
        containsAll([ListingType.rent, ListingType.sell, ListingType.purchase]),
      );
      expect(
        kSampleShowroomProducts.every((l) => l.showroomName != null),
        isTrue,
      );
      expect(
        filterByDeal(kSampleShowroomProducts, ListingType.purchase).length,
        2,
      );
      expect(
        filterByDeal(kSampleShowroomProducts, null).length,
        kSampleShowroomProducts.length,
      );
    });
  });

  testWidgets('directory shows samples, badge and purchase filter', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: AppState(),
        child: MaterialApp(
          theme: buildAppTheme(),
          home: ShowroomsScreen(service: FakeShowroomsService()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stores & Showrooms'), findsOneWidget);
    expect(find.textContaining('Sample showrooms for demo'), findsOneWidget);
    expect(find.text('Rana Motors'), findsWidgets);
    expect(find.text('Sample'), findsWidgets);
    expect(find.text('Register your store / showroom'), findsOneWidget);

    // Purchase filter narrows products to purchase offers.
    final chip = find.byKey(const ValueKey('showroom-deal-purchase'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.textContaining('we purchase it'), findsWidgets);
    expect(find.textContaining('for rent (sample)'), findsNothing);
  });
}
