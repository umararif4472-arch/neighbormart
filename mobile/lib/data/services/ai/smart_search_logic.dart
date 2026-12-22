import 'dart:math' as math;

import '../../../core/utils/formatters.dart';
import '../../models/listing.dart';
import 'ai_filters.dart';
import 'listing_match.dart';

/// Smart search execution (port of web smartSearch.ts).
///
/// Turns AI-parsed filters into actual listings, in three steps:
///   1. EXACT — section + deal type run through the page fetcher;
///      category + max price are applied client-side over the page.
///   2. RELAX — while results are thin (< 3), loosen one dimension at
///      a time in a fixed order (budget ×1.5 → drop budget → drop deal
///      type → drop category), narrating each loosening in plain
///      English so the user knows why results widened.
///   3. FUZZY — if exact matching found nothing at all, rank the ~100
///      most recent listings by fuzzy closeness to the keywords.
///
/// The fetch itself is injected ([ListingPageFetcher]) so this file
/// stays pure logic with no backend dependency.

/// Results at or above this count stop the relaxation ladder.
const int kSmartSearchTarget = 3;

/// How many fuzzy matches the fallback returns at most.
const int kFuzzyResultLimit = 12;

/// How many recent listings the fuzzy fallback scans.
const int kFuzzyScanSize = 100;

typedef ListingPageFetcher = Future<List<Listing>> Function({
  ListingSection? section,
  ListingType? dealType,
  required int pageSize,
});

// ---------------------------------------------------------------------------
// Relaxation planning (pure — the order is a product decision, keep it here)
// ---------------------------------------------------------------------------

class RelaxationStep {
  final AiSearchFilters filters;

  /// What this step loosened vs the original request; null for step 0.
  final String? note;

  const RelaxationStep({required this.filters, required this.note});
}

AiSearchFilters _withFilters(
  AiSearchFilters f, {
  ListingSection? section,
  String? category,
  bool clearCategory = false,
  ListingType? dealType,
  bool clearDealType = false,
  int? maxBudgetPkr,
  bool clearBudget = false,
  List<String>? keywords,
}) {
  return AiSearchFilters(
    section: section ?? f.section,
    category: clearCategory ? null : (category ?? f.category),
    dealType: clearDealType ? null : (dealType ?? f.dealType),
    maxBudgetPkr: clearBudget ? null : (maxBudgetPkr ?? f.maxBudgetPkr),
    keywords: keywords ?? f.keywords,
  );
}

/// The ladder of filter sets to try, strictest first. A step exists
/// only when its dimension was actually set in the parsed filters:
///   0. as parsed
///   1. budget ×1.5          (only when a budget was given)
///   2. budget dropped       (only when a budget was given)
///   3. deal type dropped    (only when a deal type was given)
///   4. category dropped     (only when a category was given)
List<RelaxationStep> planRelaxation(AiSearchFilters filters) {
  final steps = <RelaxationStep>[RelaxationStep(filters: filters, note: null)];
  var current = filters;

  if (current.maxBudgetPkr != null) {
    final raised = (current.maxBudgetPkr! * 1.5).round();
    final original = current.maxBudgetPkr!;
    current = _withFilters(current, maxBudgetPkr: raised);
    steps.add(
      RelaxationStep(
        filters: current,
        note:
            'Nothing under ${formatRs(original)} — showing up to ${formatRs(raised)}.',
      ),
    );
    current = _withFilters(current, clearBudget: true);
    steps.add(
      RelaxationStep(
        filters: current,
        note: 'Nothing within that budget — showing all prices.',
      ),
    );
  }

  if (current.dealType != null) {
    final dealType = current.dealType!;
    current = _withFilters(current, clearDealType: true);
    steps.add(
      RelaxationStep(
        filters: current,
        note: switch (dealType) {
          ListingType.borrow =>
            'Nothing free to borrow — showing rentals and items for sale too.',
          ListingType.rent =>
            'Nothing for rent matched — showing all deal types.',
          ListingType.sell =>
            'Nothing for sale matched — showing all deal types.',
          ListingType.purchase =>
            'No showroom purchase offers matched — showing all deal types.',
        },
      ),
    );
  }

  if (current.category != null) {
    final category = current.category!;
    current = _withFilters(current, clearCategory: true);
    steps.add(
      RelaxationStep(
        filters: current,
        note: 'Nothing in $category — showing all categories.',
      ),
    );
  }

  return steps;
}

// ---------------------------------------------------------------------------
// Exact matching over the canonical paged query
// ---------------------------------------------------------------------------

/// Listings that mention a keyword float first (stable partition).
List<Listing> rankByKeywords(List<Listing> listings, List<String> keywords) {
  if (keywords.isEmpty) return listings;
  final needles = keywords.map((k) => k.toLowerCase()).toList();
  bool mentions(Listing listing) {
    final haystack =
        '${listing.title} ${listing.description} ${listingCategoryText(listing)}'
            .toLowerCase();
    return needles.any((needle) => haystack.contains(needle));
  }

  return [...listings.where(mentions), ...listings.where((l) => !mentions(l))];
}

// ---------------------------------------------------------------------------
// Fuzzy fallback (Dart equivalent of the web Fuse.js config)
// ---------------------------------------------------------------------------

Set<String> _bigrams(String s) {
  final out = <String>{};
  for (var i = 0; i + 2 <= s.length; i++) {
    out.add(s.substring(i, i + 2));
  }
  return out;
}

double _dice(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  final aBigrams = _bigrams(a);
  final bBigrams = _bigrams(b);
  if (aBigrams.isEmpty || bBigrams.isEmpty) return 0;
  var shared = 0;
  for (final g in aBigrams) {
    if (bBigrams.contains(g)) shared++;
  }
  return 2 * shared / (aBigrams.length + bBigrams.length);
}

int _levenshtein(String a, String b) {
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var curr = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    curr[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      curr[j] = math.min(
        math.min(curr[j - 1] + 1, prev[j] + 1),
        prev[j - 1] + cost,
      );
    }
    final tmp = prev;
    prev = curr;
    curr = tmp;
  }
  return prev[b.length];
}

/// Score one field against the query: 0 is a perfect match, 1 is no
/// relation. Mirrors Fuse with ignoreLocation + minMatchCharLength 2:
/// an exact substring scores 0; otherwise the best word-level bigram
/// Dice similarity (with a Levenshtein path for short typos, so "dril"
/// matches "drill" strongly) decides.
double _fieldScore(String field, String query) {
  final fl = field.toLowerCase();
  final q = query.toLowerCase().trim();
  if (q.isEmpty) return 1;
  if (fl.contains(q)) return 0;
  var best = 1 - _dice(q, fl);
  final words = fl.split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty);
  for (final word in words) {
    final diceScore = 1 - _dice(q, word);
    final levScore = _levenshtein(q, word) / math.max(q.length, word.length);
    best = math.min(best, math.min(diceScore, levScore));
  }
  // Multi-word queries: also score token by token against the field.
  final queryTokens = q.split(RegExp(r'\s+')).where((t) => t.length >= 2);
  for (final token in queryTokens) {
    if (fl.contains(token)) return math.min(best, 0.1);
    for (final word in words) {
      final diceScore = 1 - _dice(token, word);
      final levScore =
          _levenshtein(token, word) / math.max(token.length, word.length);
      best = math.min(best, math.min(diceScore, levScore));
    }
  }
  return best;
}

/// Rank listings by fuzzy closeness to the keywords. Pure: score 0 is
/// a perfect match; the 0.45 threshold keeps typo-level closeness
/// ("dril" → "drill") and drops the rest. Field weights mirror the web
/// Fuse config (title 0.5, categoryText 0.3, description 0.2).
List<Listing> fuzzyMatchListings(
  List<Listing> listings,
  List<String> keywords, {
  int limit = kFuzzyResultLimit,
}) {
  final query = keywords.join(' ').trim();
  if (query.isEmpty) return [];
  if (query.length < 2) return [];

  final scored = <({Listing listing, double score, int index})>[];
  for (var i = 0; i < listings.length; i++) {
    final listing = listings[i];
    final titleScore = _fieldScore(listing.title, query);
    final categoryScore = _fieldScore(listingCategoryText(listing), query);
    final descriptionScore = _fieldScore(listing.description, query);
    var combined =
        titleScore * 0.5 + categoryScore * 0.3 + descriptionScore * 0.2;
    // Fuse returns an item when a single key matches well; don't let
    // two unrelated fields bury one strong field match.
    final bestField = math.min(
      titleScore,
      math.min(categoryScore, descriptionScore),
    );
    if (bestField <= 0.3) combined = math.min(combined, bestField + 0.15);
    if (combined <= 0.45) {
      scored.add((listing: listing, score: combined, index: i));
    }
  }
  scored.sort((a, b) {
    final byScore = a.score.compareTo(b.score);
    return byScore != 0 ? byScore : a.index.compareTo(b.index);
  });
  return scored.take(limit).map((s) => s.listing).toList();
}

// ---------------------------------------------------------------------------
// The pipeline
// ---------------------------------------------------------------------------

class SmartSearchResult {
  final List<Listing> listings;

  /// Plain-English notes for each relaxation that was applied.
  final List<String> relaxedNotes;

  /// True when the listings came from the fuzzy fallback.
  final bool usedFuzzy;

  const SmartSearchResult({
    required this.listings,
    required this.relaxedNotes,
    required this.usedFuzzy,
  });
}

Future<SmartSearchResult> runSmartSearch(
  AiSearchFilters filters, {
  required ListingPageFetcher fetchPage,
}) async {
  Future<List<Listing>> fetchExact(AiSearchFilters stepFilters) async {
    final items = await fetchPage(
      section: stepFilters.section,
      dealType: stepFilters.dealType,
      pageSize: 24,
    );
    return items
        .where(
          (listing) =>
              matchesCategory(listing, stepFilters.category) &&
              (stepFilters.maxBudgetPkr == null ||
                  listing.price <= stepFilters.maxBudgetPkr!),
        )
        .toList();
  }

  final steps = planRelaxation(filters);
  final notesSoFar = <String>[];
  var bestListings = <Listing>[];
  var bestNotes = <String>[];

  for (final step in steps) {
    if (step.note != null) notesSoFar.add(step.note!);
    final results = await fetchExact(step.filters);
    if (results.length > bestListings.length) {
      bestListings = results;
      bestNotes = [...notesSoFar];
    }
    if (results.length >= kSmartSearchTarget) {
      return SmartSearchResult(
        listings: rankByKeywords(results, filters.keywords),
        relaxedNotes: [...notesSoFar],
        usedFuzzy: false,
      );
    }
  }

  if (bestListings.isNotEmpty) {
    return SmartSearchResult(
      listings: rankByKeywords(bestListings, filters.keywords),
      relaxedNotes: bestNotes,
      usedFuzzy: false,
    );
  }

  // Nothing exact at any looseness — fuzzy over the recent catalog.
  if (filters.keywords.isNotEmpty) {
    final recent = await fetchPage(
      section: filters.section,
      pageSize: kFuzzyScanSize,
    );
    final fuzzy = fuzzyMatchListings(recent, filters.keywords);
    if (fuzzy.isNotEmpty) {
      return SmartSearchResult(
        listings: fuzzy,
        relaxedNotes: [...notesSoFar],
        usedFuzzy: true,
      );
    }
  }

  return SmartSearchResult(
    listings: const [],
    relaxedNotes: [...notesSoFar],
    usedFuzzy: false,
  );
}
