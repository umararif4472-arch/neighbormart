import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/data/models/listing.dart';
import 'package:neighbor_mart/data/services/ai/ai_filters.dart';
import 'package:neighbor_mart/data/services/ai/listing_match.dart';
import 'package:neighbor_mart/data/services/ai/smart_search_logic.dart';

/// smartSearch tests — the listings page fetch is a fake, so the
/// relaxation ladder and the fuzzy fallback run against fixtures
/// (port of web smartSearch.test.ts).

ItemListing itemListing(
  String id, {
  String? title,
  String? description,
  ListingType listingType = ListingType.borrow,
  int price = 0,
  String category = 'Tools',
}) {
  final now = DateTime.parse('2026-12-01T00:00:00.000Z');
  return ItemListing(
    id: id,
    ownerId: 'u-x',
    listingType: listingType,
    title: title ?? 'Listing $id',
    description: description ?? 'A test listing.',
    price: price,
    currency: 'PKR',
    priceUnit: PriceUnit.fixed,
    location: const ListingLocation(
      lat: 31.5,
      lng: 74.3,
      city: 'Lahore',
      area: 'DHA',
    ),
    createdAt: now,
    updatedAt: now,
    details: ItemListingDetails(
      category: category,
      condition: 'Good',
      depositAmount: null,
      maxDurationDays: 7,
      pickupPreference: 'either',
      pickupInstructions: 'Porch pickup.',
    ),
  );
}

const noFilters = AiSearchFilters.empty;

void main() {
  group('planRelaxation', () {
    test('builds the full ladder in order: ×1.5 budget, drop budget, drop deal, drop category', () {
      final steps = planRelaxation(
        const AiSearchFilters(
          section: ListingSection.items,
          category: 'Tools',
          dealType: ListingType.borrow,
          maxBudgetPkr: 2000,
          keywords: ['drill'],
        ),
      );
      expect(steps, hasLength(5));
      expect(steps[0].note, isNull);
      expect(steps[0].filters.maxBudgetPkr, 2000);
      expect(steps[1].filters.maxBudgetPkr, 3000);
      expect(steps[1].note, contains('Rs 2,000'));
      expect(steps[1].note, contains('Rs 3,000'));
      expect(steps[2].filters.maxBudgetPkr, isNull);
      expect(steps[2].note, contains('all prices'));
      expect(steps[3].filters.dealType, isNull);
      expect(steps[3].note, contains('Nothing free to borrow'));
      expect(steps[4].filters.category, isNull);
      expect(steps[4].note, contains('all categories'));
      // Section and keywords are never relaxed away.
      expect(steps[4].filters.section, ListingSection.items);
      expect(steps[4].filters.keywords, ['drill']);
    });

    test('only includes steps for dimensions that were set', () {
      expect(planRelaxation(noFilters), hasLength(1));
      expect(
        planRelaxation(const AiSearchFilters(maxBudgetPkr: 500)),
        hasLength(3),
      );
      expect(
        planRelaxation(const AiSearchFilters(dealType: ListingType.rent)),
        hasLength(2),
      );
      expect(
        planRelaxation(const AiSearchFilters(category: 'Tools')),
        hasLength(2),
      );
    });
  });

  group('matchesCategory', () {
    test(
      'matches items categories case-insensitively and treats null as any',
      () {
        final drill = itemListing('a', category: 'Tools');
        expect(matchesCategory(drill, 'Tools'), isTrue);
        expect(matchesCategory(drill, 'tools'), isTrue);
        expect(matchesCategory(drill, 'Kitchen'), isFalse);
        expect(matchesCategory(drill, null), isTrue);
      },
    );
  });

  group('fuzzyMatchListings', () {
    final fixtures = [
      itemListing(
        'drill',
        title: 'Cordless Drill — Bosch 12V',
        description: 'Strong drill for walls.',
      ),
      itemListing(
        'ladder',
        title: 'Aluminium Ladder 8ft',
        description: 'Sturdy ladder.',
      ),
      itemListing(
        'tent',
        title: 'Camping Tent for 4',
        description: 'Family tent, used twice.',
        category: 'Outdoor & Camping',
      ),
    ];

    test('finds the drill from a typo keyword, best match first', () {
      final hits = fuzzyMatchListings(fixtures, ['dril']);
      expect(hits.length, greaterThan(0));
      expect(hits[0].id, 'drill');
    });

    test('returns nothing for unrelated keywords or no keywords', () {
      expect(fuzzyMatchListings(fixtures, ['xylophone']), isEmpty);
      expect(fuzzyMatchListings(fixtures, const []), isEmpty);
    });
  });

  group('runSmartSearch', () {
    test(
      'returns exact matches without relaxing when there are enough',
      () async {
        final listings = [
          itemListing('d1', title: 'Drill A'),
          itemListing('d2', title: 'Drill B'),
          itemListing('d3', title: 'Drill C'),
          itemListing('d4', title: 'Drill D'),
        ];
        var calls = 0;
        Future<List<Listing>> fetcher({
          ListingSection? section,
          ListingType? dealType,
          required int pageSize,
        }) async {
          calls++;
          return listings;
        }

        final result = await runSmartSearch(
          const AiSearchFilters(
            section: ListingSection.items,
            category: 'Tools',
            dealType: ListingType.borrow,
            keywords: ['drill'],
          ),
          fetchPage: fetcher,
        );
        expect(result.listings, hasLength(4));
        expect(result.relaxedNotes, isEmpty);
        expect(result.usedFuzzy, isFalse);
        expect(calls, 1);
      },
    );

    test('relaxes the budget ×1.5 and narrates it when the exact price finds nothing', () async {
      final listings = [
        itemListing(
          'r1',
          title: 'Drill X',
          listingType: ListingType.rent,
          price: 2500,
        ),
        itemListing(
          'r2',
          title: 'Drill Y',
          listingType: ListingType.rent,
          price: 2500,
        ),
        itemListing(
          'r3',
          title: 'Drill Z',
          listingType: ListingType.rent,
          price: 2800,
        ),
      ];
      Future<List<Listing>> fetcher({
        ListingSection? section,
        ListingType? dealType,
        required int pageSize,
      }) async => listings;

      final result = await runSmartSearch(
        const AiSearchFilters(
          section: ListingSection.items,
          category: 'Tools',
          dealType: ListingType.rent,
          maxBudgetPkr: 2000,
          keywords: ['drill'],
        ),
        fetchPage: fetcher,
      );
      expect(result.listings, hasLength(3));
      expect(result.usedFuzzy, isFalse);
      expect(result.relaxedNotes, hasLength(1));
      expect(result.relaxedNotes[0], contains('Rs 3,000'));
    });

    test(
      'keeps the best thin result and its notes instead of falling to fuzzy',
      () async {
        final forSale = itemListing(
          's1',
          title: 'Drill for sale',
          listingType: ListingType.sell,
          price: 9000,
        );
        // Behave like the real service: section/deal type filter in the query.
        Future<List<Listing>> fetcher({
          ListingSection? section,
          ListingType? dealType,
          required int pageSize,
        }) async {
          return [forSale].where((l) {
            final typeOk = dealType == null || l.listingType == dealType;
            final sectionOk = section == null || l.section == section;
            return typeOk && sectionOk;
          }).toList();
        }

        final result = await runSmartSearch(
          const AiSearchFilters(
            section: ListingSection.items,
            category: 'Tools',
            dealType: ListingType.borrow,
            keywords: ['drill'],
          ),
          fetchPage: fetcher,
        );
        expect(result.listings, hasLength(1));
        expect(result.listings[0].id, 's1');
        expect(result.usedFuzzy, isFalse);
        expect(
          result.relaxedNotes.any((n) => n.contains('Nothing free to borrow')),
          isTrue,
        );
      },
    );

    test(
      'falls back to fuzzy matching when exact matching finds nothing at all',
      () async {
        final fixtures = [
          itemListing(
            'drill',
            title: 'Cordless Drill — Bosch 12V',
            description: 'Strong drill.',
          ),
          itemListing(
            'ladder',
            title: 'Aluminium Ladder 8ft',
            description: 'Sturdy ladder.',
          ),
        ];
        Future<List<Listing>> fetcher({
          ListingSection? section,
          ListingType? dealType,
          required int pageSize,
        }) async => pageSize == 100 ? fixtures : <Listing>[];

        final result = await runSmartSearch(
          const AiSearchFilters(
            section: ListingSection.items,
            category: 'Tools',
            keywords: ['dril'],
          ),
          fetchPage: fetcher,
        );
        expect(result.usedFuzzy, isTrue);
        expect(result.listings.length, greaterThan(0));
        expect(result.listings[0].id, 'drill');
      },
    );

    test(
      'returns an honest empty result when nothing matches anywhere',
      () async {
        Future<List<Listing>> fetcher({
          ListingSection? section,
          ListingType? dealType,
          required int pageSize,
        }) async => <Listing>[];

        final result = await runSmartSearch(
          const AiSearchFilters(
            section: ListingSection.items,
            keywords: ['hoverboard'],
          ),
          fetchPage: fetcher,
        );
        expect(result.listings, isEmpty);
        expect(result.usedFuzzy, isFalse);
      },
    );
  });
}
