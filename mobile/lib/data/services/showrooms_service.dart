import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/firebase/firebase_init.dart';
import '../models/listing.dart';
import '../models/showroom.dart';

/// Result of loading the directory: the showrooms to show, and
/// whether they are the clearly-labelled demo samples (used when
/// no verified showroom exists yet, Firebase is unavailable, or
/// the read fails — the feature must never look broken/empty).
class ShowroomsResult {
  final List<Showroom> showrooms;
  final bool isSampleData;
  const ShowroomsResult(this.showrooms, {required this.isSampleData});
}

/// Stores & Showrooms data layer (additive). Reads the shared
/// `showrooms` collection (verified only, per the planned rules)
/// and showroom products from the existing `listings` collection
/// via their optional `showroomId`. Registration creates
/// `showrooms/{ownerUid}` with status `pending` for admin review —
/// one showroom per user, enforced by the document id itself.
class ShowroomsService {
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  Future<ShowroomsResult> fetchVerifiedShowrooms() async {
    if (!firebaseReady) {
      return ShowroomsResult(kSampleShowrooms, isSampleData: true);
    }
    try {
      final snap = await _db
          .collection('showrooms')
          .where('status', isEqualTo: ShowroomStatus.verified.name)
          .limit(50)
          .get();
      final rows = snap.docs
          .map((d) => Showroom.fromMap(d.id, d.data()))
          .where((s) => s.name.isNotEmpty)
          .toList();
      if (rows.isEmpty) {
        return ShowroomsResult(kSampleShowrooms, isSampleData: true);
      }
      rows.sort((a, b) => b.ratingAvg.compareTo(a.ratingAvg));
      return ShowroomsResult(rows, isSampleData: false);
    } catch (_) {
      // Rules not deployed yet / offline: show samples, never crash.
      return ShowroomsResult(kSampleShowrooms, isSampleData: true);
    }
  }

  /// Active products belonging to [showroom]. Sample showrooms
  /// return their sample products; real ones query `listings` by
  /// `showroomId` (status filtered client-side to avoid needing a
  /// composite index before the web indexes land).
  Future<List<Listing>> fetchProducts(Showroom showroom) async {
    if (showroom.isSample) {
      return kSampleShowroomProducts
          .where((l) => l.showroomId == showroom.id)
          .toList();
    }
    if (!firebaseReady) return const [];
    try {
      final snap = await _db
          .collection('listings')
          .where('showroomId', isEqualTo: showroom.id)
          .limit(50)
          .get();
      final rows = snap.docs
          .map((d) => ListingFirestoreMap.fromMap(d.id, d.data()))
          .where((l) => l.isVisible)
          .toList();
      rows.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return rows;
    } catch (_) {
      return const [];
    }
  }

  /// Register (or update a still-pending registration for) the
  /// signed-in owner's showroom. Document id = owner uid, status
  /// forced `pending`. Returns false when Firebase is unavailable
  /// (demo/offline) so the UI can say so honestly instead of
  /// pretending the registration was received.
  Future<bool> registerShowroom(Showroom draft) async {
    if (!firebaseReady) return false;
    await _db
        .collection('showrooms')
        .doc(draft.ownerId)
        .set(draft.toRegistrationMap(), SetOptions(merge: true));
    return true;
  }
}

// ---------------------------------------------------------------------------
// Demo samples — shown ONLY when no verified showroom exists yet, and
// labelled "Sample" in the UI. These are not real businesses.

final DateTime _sampleDate = DateTime(2026, 12, 1);

final List<Showroom> kSampleShowrooms = [
  Showroom(
    id: 'sample-rana-motors',
    ownerId: 'sample-rana-motors',
    name: 'Rana Motors',
    slug: 'rana-motors',
    brand: 'Toyota · Honda · Suzuki',
    businessType: ShowroomBusinessType.car,
    city: 'Lahore',
    area: 'Jail Road',
    phone: '0300 0000000',
    whatsapp: '0300 0000000',
    hours: 'Mon–Sat, 10 AM – 8 PM',
    about:
        'Sample showroom for demo. Cars for rent and sale — and we '
        'purchase your car at a fair, inspected price.',
    offers: const ShowroomOffers(sell: true, rent: true, purchase: true),
    status: ShowroomStatus.verified,
    ratingAvg: 4.8,
    ratingCount: 126,
    productCount: 3,
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    isSample: true,
  ),
  Showroom(
    id: 'sample-woodcraft',
    ownerId: 'sample-woodcraft',
    name: 'WoodCraft Furniture',
    slug: 'woodcraft-furniture',
    brand: 'Solid sheesham · MDF',
    businessType: ShowroomBusinessType.furniture,
    city: 'Sahiwal',
    area: 'High Street',
    phone: '0300 0000000',
    whatsapp: '0300 0000000',
    hours: 'Daily, 11 AM – 9 PM',
    about:
        'Sample store for demo. New furniture for sale and event '
        'furniture on rent; we also purchase good used furniture.',
    offers: const ShowroomOffers(sell: true, rent: true, purchase: true),
    status: ShowroomStatus.verified,
    ratingAvg: 4.6,
    ratingCount: 58,
    productCount: 2,
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    isSample: true,
  ),
  Showroom(
    id: 'sample-techpoint',
    ownerId: 'sample-techpoint',
    name: 'TechPoint Electronics',
    slug: 'techpoint-electronics',
    brand: 'Samsung · LG · Haier',
    businessType: ShowroomBusinessType.electronics,
    city: 'Lahore',
    area: 'Hall Road',
    phone: '0300 0000000',
    whatsapp: '0300 0000000',
    hours: 'Mon–Sat, 11 AM – 10 PM',
    about:
        'Sample store for demo. TVs, ACs and appliances for sale, '
        'with seasonal rentals and purchase of your used electronics.',
    offers: const ShowroomOffers(sell: true, rent: true, purchase: true),
    status: ShowroomStatus.verified,
    ratingAvg: 4.7,
    ratingCount: 203,
    productCount: 2,
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    isSample: true,
  ),
];

ListingLocation _loc(String city, String area) =>
    ListingLocation(lat: 31.52, lng: 74.35, city: city, area: area);

VehicleDetails _car(String make, String model, int year, int km) =>
    VehicleDetails(
      make: make,
      model: model,
      year: year,
      mileageKm: km,
      fuelType: VehicleFuelType.petrol,
      transmission: VehicleTransmission.automatic,
      condition: 'Inspected by the showroom (sample).',
      withDriver: false,
      registrationCity: 'Lahore',
    );

ItemListingDetails _item(String category) => ItemListingDetails(
  category: category,
  condition: 'Showroom checked (sample).',
  depositAmount: null,
  maxDurationDays: 30,
  pickupPreference: 'either',
  pickupInstructions: 'Visit the store or ask for delivery.',
);

/// Sample products for the sample showrooms — covering Rent, Sell
/// and Purchase so every filter has something to show in the demo.
final List<Listing> kSampleShowroomProducts = [
  VehicleListing(
    id: 'sample-rana-rent-corolla',
    ownerId: 'sample-rana-motors',
    listingType: ListingType.rent,
    title: 'Toyota Corolla Altis 2022 — for rent (sample)',
    description: 'Sample listing. Clean, inspected car for daily rent.',
    price: 12000,
    priceUnit: PriceUnit.day,
    location: _loc('Lahore', 'Jail Road'),
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    showroomId: 'sample-rana-motors',
    showroomName: 'Rana Motors',
    details: _car('Toyota', 'Corolla Altis', 2022, 48000),
  ),
  VehicleListing(
    id: 'sample-rana-sell-civic',
    ownerId: 'sample-rana-motors',
    listingType: ListingType.sell,
    title: 'Honda Civic Oriel 2021 — for sale (sample)',
    description: 'Sample listing. Full option, showroom maintained.',
    price: 6850000,
    priceUnit: PriceUnit.fixed,
    negotiable: true,
    location: _loc('Lahore', 'Jail Road'),
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    showroomId: 'sample-rana-motors',
    showroomName: 'Rana Motors',
    details: _car('Honda', 'Civic Oriel', 2021, 38000),
  ),
  VehicleListing(
    id: 'sample-rana-purchase',
    ownerId: 'sample-rana-motors',
    listingType: ListingType.purchase,
    title: 'Your car — we purchase it (sample)',
    description:
        'Sample listing. Bring your car for a free inspection; '
        'we purchase it the same day at a fair price.',
    price: 5000000,
    priceUnit: PriceUnit.fixed,
    negotiable: true,
    location: _loc('Lahore', 'Jail Road'),
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    showroomId: 'sample-rana-motors',
    showroomName: 'Rana Motors',
    details: _car('Any', 'Any model', 2020, 0),
  ),
  ItemListing(
    id: 'sample-wood-sell-sofa',
    ownerId: 'sample-woodcraft',
    listingType: ListingType.sell,
    title: '7-seater sheesham sofa set — for sale (sample)',
    description: 'Sample listing. Solid wood, premium fabric.',
    price: 185000,
    priceUnit: PriceUnit.fixed,
    location: _loc('Sahiwal', 'High Street'),
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    showroomId: 'sample-woodcraft',
    showroomName: 'WoodCraft Furniture',
    details: _item('Other'),
  ),
  ItemListing(
    id: 'sample-wood-purchase',
    ownerId: 'sample-woodcraft',
    listingType: ListingType.purchase,
    title: 'Your used furniture — we purchase it (sample)',
    description:
        'Sample listing. Send photos; we purchase good used '
        'furniture and pick it up from your home.',
    price: 80000,
    priceUnit: PriceUnit.fixed,
    negotiable: true,
    location: _loc('Sahiwal', 'High Street'),
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    showroomId: 'sample-woodcraft',
    showroomName: 'WoodCraft Furniture',
    details: _item('Other'),
  ),
  ItemListing(
    id: 'sample-tech-sell-tv',
    ownerId: 'sample-techpoint',
    listingType: ListingType.sell,
    title: 'Samsung 55" 4K Smart TV — for sale (sample)',
    description: 'Sample listing. Official warranty, sealed pack.',
    price: 164999,
    priceUnit: PriceUnit.fixed,
    location: _loc('Lahore', 'Hall Road'),
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    showroomId: 'sample-techpoint',
    showroomName: 'TechPoint Electronics',
    details: _item('Electronics'),
  ),
  ItemListing(
    id: 'sample-tech-rent-ac',
    ownerId: 'sample-techpoint',
    listingType: ListingType.rent,
    title: 'Haier 1.5 ton inverter AC — seasonal rent (sample)',
    description: 'Sample listing. Installed at your home for the season.',
    price: 9000,
    priceUnit: PriceUnit.month,
    location: _loc('Lahore', 'Hall Road'),
    createdAt: _sampleDate,
    updatedAt: _sampleDate,
    showroomId: 'sample-techpoint',
    showroomName: 'TechPoint Electronics',
    details: _item('Electronics'),
  ),
];
