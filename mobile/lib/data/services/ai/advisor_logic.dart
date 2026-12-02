import 'dart:convert';
import 'dart:math' as math;

import '../../../core/utils/formatters.dart';
import '../../models/listing.dart';
import 'ai_errors.dart';
import 'ai_filters.dart';
import 'listing_match.dart';

/// AI Voice Shopping Assistant — the Smart Product Advisor (port of web
/// advisorService.ts, minus the model call and the listings fetch,
/// which live in other layers).
///
/// Pipeline: natural speech/text (Urdu, Roman Urdu, English, mixed)
///   → structured requirements (validated here)
///   → deterministic ranking over REAL active listings
///   → honest scenarios: A strong matches, B closest alternatives with
///     named compromises, C nothing suitable (with the limiting factor).
///
/// Hard rules (Umar's brief):
///  - the budget is a ceiling: a listing priced above maxBudgetPkr is
///    EXCLUDED, never silently included;
///  - recommendation reasons are built only from actual listing fields
///    — no invented specs, prices, or availability;
///  - budgets are cross-checked by a local deterministic parser for
///    Pakistani expressions (sawa/dedh lakh, …) which wins on conflict.

// ---------------------------------------------------------------------------
// Budget expressions — deterministic local parser
// ---------------------------------------------------------------------------

const Map<String, num> _numberWords = {
  'ek': 1,
  'aik': 1,
  'one': 1,
  'do': 2,
  'two': 2,
  'teen': 3,
  'tin': 3,
  'three': 3,
  'char': 4,
  'chaar': 4,
  'four': 4,
  'paanch': 5,
  'panch': 5,
  'five': 5,
  'chhe': 6,
  'che': 6,
  'six': 6,
  'saat': 7,
  'sat': 7,
  'seven': 7,
  'aath': 8,
  'ath': 8,
  'eight': 8,
  'nau': 9,
  'no': 9,
  'nine': 9,
  'das': 10,
  'ten': 10,
};

/// Urdu-Indic digits (۰۱۲۳…) → Latin, so one parser serves both scripts.
String _normalizeDigits(String text) {
  return text.replaceAllMapped(RegExp('[\u06F0-\u06F9]'), (m) {
    return String.fromCharCode(0x30 + (m.group(0)!.codeUnitAt(0) - 0x06F0));
  });
}

num? _numberToken(String? token) {
  if (token == null) return null;
  final asNumber = num.tryParse(token.replaceAll(',', ''));
  if (asNumber != null && asNumber.isFinite) return asNumber;
  return _numberWords[token];
}

int _toAmount(String token) => int.parse(token.replaceAll(',', ''));

/// Extract a PKR amount from a Pakistani budget expression, or null.
/// Handles: "1.3 lakh" / "1.3 lac" → 130000, "do lakh" → 200000,
/// "sawa lakh" → 125000, "sawa do lakh" → 225000, "dedh lakh" → 150000,
/// "adha lakh" → 50000, "1 crore" → 10000000, "10 hazar" → 10000,
/// "130k" → 130000, "Rs. 130,000" → 130000, a bare "130000" → 130000,
/// and the Urdu-script equivalents (ڈیڑھ لاکھ, سوا لاکھ).
int? normalizeBudgetExpression(String text) {
  if (text.isEmpty) return null;
  final work = _normalizeDigits(text.toLowerCase());
  const numPattern = r'(\d[\d,]*(?:\.\d+)?|[a-z]+)';
  // Latin unit words need real word boundaries ("black" contains
  // "lac"); Urdu-script units sit outside \b, ASCII-only in JS regexes
  // (Dart RegExp \b has the same ASCII semantics).
  const croreUnit = r'(?:\b(?:crore|karor|karod)\b|کروڑ)';
  const lakhUnit = r'(?:\b(?:lakh|lac|lacs|lakhs)\b|لاکھ)';
  const hazarUnit = r'(?:\b(?:hazar|thousand)\b|ہزار)';

  // Crore family.
  var m = RegExp('(?:sawa\\s+)?$numPattern?\\s*$croreUnit').firstMatch(work);
  if (m != null) {
    final base = _numberToken(m.group(1)) ?? 1;
    final sawa = RegExp(r'^\s*sawa\s').hasMatch(m.group(0)!);
    return ((base + (sawa ? 0.25 : 0)) * 10000000).round();
  }
  if (RegExp(r'ڈیڑھ\s*کروڑ').hasMatch(work)) return 15000000;

  // Dedh (1.5) lakh — a fixed idiom, checked before the generic lakh rule.
  if (RegExp('(?:dedh|ڈیڑھ)\\s*$lakhUnit').hasMatch(work)) return 150000;
  // Adha (0.5) lakh.
  if (RegExp('(?:adha|aadha|آدھا)\\s*$lakhUnit').hasMatch(work)) return 50000;

  // Lakh family, incl. sawa (n + 0.25).
  m = RegExp('(?:sawa\\s+)?$numPattern?\\s*$lakhUnit').firstMatch(work);
  if (m != null) {
    final base = _numberToken(m.group(1)) ?? 1;
    final sawa =
        RegExp(r'^\s*sawa\s').hasMatch(m.group(0)!) || work.contains('سوا');
    return ((base + (sawa ? 0.25 : 0)) * 100000).round();
  }

  // Hazar / thousand / k suffix.
  m = RegExp('$numPattern\\s*$hazarUnit').firstMatch(work);
  if (m != null) {
    final base = _numberToken(m.group(1));
    if (base != null) return (base * 1000).round();
  }
  m = RegExp(r'(\d+(?:\.\d+)?)\s*k\b').firstMatch(work);
  if (m != null) return (num.parse(m.group(1)!) * 1000).round();

  // "Rs 130,000" / "budget 5000" — an explicit money context.
  m = RegExp(r'(?:rs\.?|pkr|budget|rupay|rupees?)\s*(\d[\d,]{1,12})')
      .firstMatch(work);
  if (m != null) return _toAmount(m.group(1)!);
  m = RegExp(r'(\d[\d,]{1,12})\s*(?:rs\.?|pkr|rupay|rupees?)').firstMatch(work);
  if (m != null) return _toAmount(m.group(1)!);

  // A bare large number is a budget; small bare numbers are usually
  // quantities or years, so they are ignored.
  m = RegExp(r'\b(\d{1,3}(?:,\d{3})+|\d{5,9})\b').firstMatch(work);
  if (m != null) return _toAmount(m.group(1)!);

  return null;
}

// ---------------------------------------------------------------------------
// Language detection (heuristic fallback — the model also reports it)
// ---------------------------------------------------------------------------

enum AdvisorLanguage {
  ur,
  romanUr,
  en,
  mixed;

  String get code => switch (this) {
    AdvisorLanguage.ur => 'ur',
    AdvisorLanguage.romanUr => 'roman-ur',
    AdvisorLanguage.en => 'en',
    AdvisorLanguage.mixed => 'mixed',
  };

  static AdvisorLanguage? fromCode(String? code) {
    for (final l in AdvisorLanguage.values) {
      if (l.code == code) return l;
    }
    return null;
  }
}

final RegExp _romanUrduMarkers = RegExp(
  r'\b(hai|hain|mujhe|chahiye|chahye|mera|meri|mere|karo|acha|acchi|acha|lena|rozana|zyada|kam|bhi|aur|wali|wala|walay|ke\s+liye|kaafi|ghar|paise)\b',
  caseSensitive: false,
);
final RegExp _englishMarkers = RegExp(
  r'\b(the|need|want|looking|for|with|good|daily|under|please|find|something|used|new)\b',
  caseSensitive: false,
);

AdvisorLanguage detectAdvisorLanguage(String text) {
  if (RegExp('[\u0600-\u06FF]').hasMatch(text)) return AdvisorLanguage.ur;
  final roman = _romanUrduMarkers.allMatches(text).length;
  final english = _englishMarkers.allMatches(text).length;
  if (roman >= 2 && english >= 2) return AdvisorLanguage.mixed;
  if (roman >= 1) return AdvisorLanguage.romanUr;
  return AdvisorLanguage.en;
}

// ---------------------------------------------------------------------------
// Requirements — shape, validation, session merging
// ---------------------------------------------------------------------------

class AdvisorRequirements {
  ListingSection? section;
  String? category;
  ListingType? dealType;
  int? maxBudgetPkr;

  /// What the product is FOR, in the user's words ("daily university commute").
  String purpose;

  /// Non-negotiables the user stated.
  List<String> mustHaves;

  /// Nice-to-haves — relaxed first, never treated as strict filters.
  List<String> preferences;

  /// e.g. "New", "Good", "used ok" — free text, matched against seller notes.
  String? conditionPreference;
  String? locationText;
  AdvisorLanguage language;
  List<String> keywords;

  AdvisorRequirements({
    this.section,
    this.category,
    this.dealType,
    this.maxBudgetPkr,
    this.purpose = '',
    List<String>? mustHaves,
    List<String>? preferences,
    this.conditionPreference,
    this.locationText,
    this.language = AdvisorLanguage.en,
    List<String>? keywords,
  }) : mustHaves = mustHaves ?? [],
       preferences = preferences ?? [],
       keywords = keywords ?? [];

  static AdvisorRequirements get empty => AdvisorRequirements();
}

class AdvisorValidation {
  final AdvisorRequirements requirements;
  final String? followUpQuestion;

  const AdvisorValidation({required this.requirements, this.followUpQuestion});
}

List<String> _cleanStringList(Object? value, int maxItems, int maxLength) {
  if (value is! List) return [];
  final seen = <String>{};
  final out = <String>[];
  for (final v in value) {
    if (v is! String) continue;
    final cleaned = sanitizeText(v, maxLength).trim();
    if (cleaned.isEmpty) continue;
    if (seen.add(cleaned)) out.add(cleaned);
  }
  return out.length > maxItems ? out.sublist(0, maxItems) : out;
}

/// Coerce an untrusted advisor model payload into safe requirements.
/// Section/category/dealType/budget/keywords reuse the smart-search
/// validator (same enums, same budget clamp); the advisor-only fields
/// are sanitized here. `sourceText` feeds the language heuristic when
/// the model's language claim is missing or implausible.
AdvisorValidation validateAdvisorRequirements(
  Object? raw, {
  String sourceText = '',
}) {
  final rec = raw is Map ? raw : const <String, dynamic>{};
  final base = validateAiSearchFilters(raw);

  final detected = detectAdvisorLanguage(sourceText);
  final claimed = rec['language'] is String
      ? AdvisorLanguage.fromCode(rec['language'] as String)
      : null;
  // Urdu script is unambiguous; otherwise trust the model, else heuristic.
  final language = detected == AdvisorLanguage.ur
      ? AdvisorLanguage.ur
      : (claimed ?? detected);

  final conditionRaw = rec['conditionPreference'] is String
      ? sanitizeText(rec['conditionPreference'] as String, 30).trim()
      : '';
  final locationRaw = rec['locationText'] is String
      ? sanitizeText(rec['locationText'] as String, 60).trim()
      : '';

  final requirements = AdvisorRequirements(
    section: base.section,
    category: base.category,
    dealType: base.dealType,
    maxBudgetPkr: base.maxBudgetPkr,
    purpose: rec['purpose'] is String
        ? sanitizeText(rec['purpose'] as String, 120).trim()
        : '',
    mustHaves: _cleanStringList(rec['mustHaves'], 6, 40),
    preferences: _cleanStringList(rec['preferences'], 6, 40),
    conditionPreference: conditionRaw.isEmpty ? null : conditionRaw,
    locationText: locationRaw.isEmpty ? null : locationRaw,
    language: language,
    keywords: base.keywords,
  );
  final followUpRaw = rec['followUpQuestion'];
  final followUp = followUpRaw is String
      ? sanitizeText(followUpRaw, 200).trim()
      : '';
  return AdvisorValidation(
    requirements: requirements,
    followUpQuestion: followUp.isEmpty ? null : followUp,
  );
}

/// Session merge: a follow-up turn usually changes ONE thing ("used bhi
/// chalegi", "10 hazar aur barha doon") — fields the new parse leaves
/// empty keep their previous values.
AdvisorRequirements mergeAdvisorRequirements(
  AdvisorRequirements? previous,
  AdvisorRequirements next,
) {
  if (previous == null) return next;
  return AdvisorRequirements(
    section: next.section ?? previous.section,
    category: next.category ?? previous.category,
    dealType: next.dealType ?? previous.dealType,
    maxBudgetPkr: next.maxBudgetPkr ?? previous.maxBudgetPkr,
    purpose: next.purpose.isNotEmpty ? next.purpose : previous.purpose,
    mustHaves: next.mustHaves.isNotEmpty ? next.mustHaves : previous.mustHaves,
    preferences: next.preferences.isNotEmpty
        ? next.preferences
        : previous.preferences,
    conditionPreference:
        next.conditionPreference ?? previous.conditionPreference,
    locationText: next.locationText ?? previous.locationText,
    language: next.language,
    keywords: next.keywords.isNotEmpty ? next.keywords : previous.keywords,
  );
}

enum AdvisorMissing { category, budget }

/// What still blocks a good answer: nothing to search for, or no budget.
AdvisorMissing? advisorMissing(AdvisorRequirements req) {
  if (req.section == null && req.category == null && req.keywords.isEmpty) {
    return AdvisorMissing.category;
  }
  if (req.maxBudgetPkr == null) return AdvisorMissing.budget;
  return null;
}

const Map<AdvisorMissing, Map<AdvisorLanguage, String>> followUpTemplates = {
  AdvisorMissing.category: {
    AdvisorLanguage.en:
        'What are you looking for — for example a bike, a laptop, or a phone?',
    AdvisorLanguage.romanUr:
        'Aap kya dhoondh rahe hain — bike, laptop ya phone?',
    AdvisorLanguage.mixed: 'Aap kya dhoondh rahe hain — bike, laptop ya phone?',
    AdvisorLanguage.ur: 'آپ کیا تلاش کر رہے ہیں — بائیک، لیپ ٹاپ یا فون؟',
  },
  AdvisorMissing.budget: {
    AdvisorLanguage.en: 'What is the most you want to spend?',
    AdvisorLanguage.romanUr:
        'Aap zyada se zyada kitne paise kharch karna chahte hain?',
    AdvisorLanguage.mixed: 'Aap ka maximum budget kitna hai?',
    AdvisorLanguage.ur: 'آپ زیادہ سے زیادہ کتنی رقم خرچ کرنا چاہتے ہیں؟',
  },
};

String followUpTemplate(AdvisorMissing missing, AdvisorLanguage language) =>
    followUpTemplates[missing]![language]!;

final RegExp _relativeBudgetRe = RegExp(
  r'barha|badha|increase|zyada kar|aur daal|add kar',
  caseSensitive: false,
);
final RegExp _usedOkRe = RegExp(
  r'used bhi|used ok|used chalega|used chalegi|second ?hand bhi',
  caseSensitive: false,
);

const String kAdvisorPrompt =
    'You are the Smart Product Advisor for NeighborMart, a local borrow/rent/sell marketplace in Lahore, Pakistan.\n'
    'A user explains what they need in Urdu, Roman Urdu, English, or a mix. Reply with JSON only, matching the requested schema. Omit fields you cannot tell.\n'
    'The message is often a SPEECH transcript: expect noisy Roman Urdu spelling ("chahye", "bajet", "gadi", "motar cycle"), Urdu-English mixing, and missing punctuation — interpret generously and normalize the meaning, not the spelling.\n'
    'Fields:\n'
    '- section: exactly one of items, vehicles, properties, arenas — only when clear.\n'
    '- category: for "items" a product word or an items category; for "vehicles" the make/model words (e.g. "Honda CD 70"); for "properties" the property type; for "arenas" the sport.\n'
    '- dealType: "sell" when they want to BUY something, "rent" for renting, "borrow" when they want it free.\n'
    '- maxBudgetPkr: their maximum budget in PKR as a plain number. Pakistani expressions: "1 lakh" = 100000, "sawa lakh" = 125000, "dedh lakh" = 150000, "1.3 lakh" = 130000, "do lakh" = 200000, "adha lakh" = 50000, "1 crore" = 10000000, "10 hazar" = 10000.\n'
    '- purpose: what they will use it for, in their own words, kept short.\n'
    '- mustHaves: things they clearly require (non-negotiable). preferences: things they would like but could compromise on. Do not put the same thing in both.\n'
    '- conditionPreference: e.g. "New", "Good", or "used ok" — only when they mention new/used/condition.\n'
    '- locationText: area or city they mention, if any.\n'
    '- language: "ur" for Urdu script, "roman-ur" for Urdu in Latin letters, "en" for English, "mixed" for a real mix.\n'
    '- keywords: 1 to 6 short product words.\n'
    '- followUpQuestion: ONLY when the product/category or the budget is genuinely missing — one short question, written in the SAME language the user used. Otherwise omit it.\n'
    'If previous requirements are given, treat the new message as an update: keep everything the user did not change, and return the FULL updated requirements.\n'
    'Never mention or invent specific listings, prices, or availability — you only extract requirements.';

/// Strip markdown code fences some models wrap JSON in, then parse.
Map<String, dynamic> parseAdvisorReplyText(String text) {
  final cleaned = text
      .trim()
      .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
      .replaceFirst(RegExp(r'\s*```$'), '')
      .trim();
  try {
    final parsed = jsonDecode(cleaned);
    if (parsed is! Map) throw StateError('not an object');
    return Map<String, dynamic>.from(parsed);
  } catch (_) {
    throw const AiServiceError(
      AiServiceErrorCode.invalidResponse,
      'The AI reply could not be understood. Try again, or use the normal filters.',
    );
  }
}

class AdvisorParseResult {
  final AdvisorRequirements requirements;
  final AdvisorMissing? missing;
  final String? followUpQuestion;

  const AdvisorParseResult({
    required this.requirements,
    required this.missing,
    required this.followUpQuestion,
  });
}

/// The deterministic half of web parseAdvisorRequest: merge the
/// validated model output into the session, then apply local fixes.
/// The local budget parser cross-checks the model: an explicit
/// lakh/crore expression in the user's own words always wins over the
/// model's number. The model's follow-up question is the validated one
/// (validated.followUpQuestion); the local template fills in when the
/// model didn't ask.
AdvisorParseResult finalizeAdvisorParse({
  required String query,
  required AdvisorRequirements? previous,
  required AdvisorValidation validated,
}) {
  final merged = mergeAdvisorRequirements(previous, validated.requirements);

  // Deterministic local fixes on top of the model output.
  if (_usedOkRe.hasMatch(query)) merged.conditionPreference = null;
  final localBudget = normalizeBudgetExpression(query);
  if (localBudget != null) {
    if (previous?.maxBudgetPkr != null &&
        localBudget < previous!.maxBudgetPkr! &&
        _relativeBudgetRe.hasMatch(query)) {
      // "Agar 10 hazar aur barha doon to?" — a raise, not a new budget.
      merged.maxBudgetPkr = previous.maxBudgetPkr! + localBudget;
    } else {
      merged.maxBudgetPkr = localBudget;
    }
  }

  final missing = advisorMissing(merged);
  final followUpQuestion = missing != null
      ? (validated.followUpQuestion ??
            followUpTemplate(missing, merged.language))
      : null;
  return AdvisorParseResult(
    requirements: merged,
    missing: missing,
    followUpQuestion: followUpQuestion,
  );
}

/// The requirement shape as a saveable search alert (existing collection).
AiSearchFilters advisorFiltersFromRequirements(AdvisorRequirements req) {
  return AiSearchFilters(
    section: req.section,
    category: req.category,
    dealType: req.dealType,
    maxBudgetPkr: req.maxBudgetPkr,
    keywords: req.keywords,
  );
}

// ---------------------------------------------------------------------------
// Ranking — deterministic, field-derived reasons only
// ---------------------------------------------------------------------------

class AdvisorRecommendation {
  final Listing listing;

  /// 0–100 deterministic score (not a probability).
  final int score;
  final int matchPercent;
  final String matchLabel;

  /// Factual notes built ONLY from this listing's own fields.
  final List<String> reasons;

  const AdvisorRecommendation({
    required this.listing,
    required this.score,
    required this.matchPercent,
    required this.matchLabel,
    required this.reasons,
  });
}

/// A recommendation counts as a strong (Scenario A) match at this score.
const int kAdvisorStrongScore = 55;
const int kAdvisorResultLimit = 6;

List<String> _requirementTerms(AdvisorRequirements req) {
  final raw = <String>[
    ...req.keywords,
    ...req.mustHaves,
    ...req.preferences,
    if (req.category != null) req.category!,
    ...req.purpose.split(RegExp(r'\s+')),
  ];
  final seen = <String>{};
  final out = <String>[];
  for (final t in raw) {
    final term = t.toLowerCase().trim();
    if (term.length < 3) continue;
    if (RegExp(r'^\d+$').hasMatch(term)) continue;
    if (seen.add(term)) out.add(term);
  }
  return out.length > 14 ? out.sublist(0, 14) : out;
}

bool _locationMatches(Listing listing, String? locationText) {
  if (locationText == null) return false;
  final haystack = '${listing.location.area} ${listing.location.city}'
      .toLowerCase();
  return locationText
      .toLowerCase()
      .split(RegExp(r'[\s,]+'))
      .where((t) => t.length >= 3)
      .any((token) => haystack.contains(token));
}

bool _conditionMatchesPref(String conditionText, String pref) {
  final cond = conditionText.toLowerCase();
  final wanted = pref.toLowerCase();
  if (RegExp(r'used|second').hasMatch(wanted)) return cond.isNotEmpty;
  return wanted
      .split(RegExp(r'[\s,]+'))
      .where((t) => t.length >= 3)
      .any((token) => cond.contains(token));
}

/// Score one listing, or return null when a HARD rule excludes it.
AdvisorRecommendation? scoreAdvisorListing(
  Listing listing,
  AdvisorRequirements req,
) {
  // Hard rules: wrong section, or priced above the budget ceiling.
  if (req.section != null && listing.section != req.section) return null;
  if (req.maxBudgetPkr != null && listing.price > req.maxBudgetPkr!) {
    return null;
  }
  if (listing.status != ListingStatus.active) return null;

  var score = 15; // in the pool and within budget
  final reasons = <String>[];

  // Price / budget fit.
  if (req.maxBudgetPkr != null) {
    if (listing.price == 0) {
      score += 8;
      reasons.add('Free — nothing to pay');
    } else {
      score += ((1 - listing.price / req.maxBudgetPkr!) * 8).round();
      reasons.add(
        'Priced at ${formatRs(listing.price)} — within your ${formatRs(req.maxBudgetPkr!)} budget',
      );
    }
  } else {
    reasons.add(
      listing.price == 0
          ? 'Free — nothing to pay'
          : 'Priced at ${formatRs(listing.price)}',
    );
  }

  // Category.
  if (req.category != null) {
    if (matchesCategory(listing, req.category)) {
      score += 30;
      reasons.add(
        'Matches what you asked for: ${listingCategoryText(listing)}',
      );
    }
  } else if (req.section != null) {
    score += 10;
  }

  // Purpose / must-have / preference relevance from the listing's own text.
  final haystack =
      '${listing.title} ${listing.description} ${listingCategoryText(listing)}'
          .toLowerCase();
  final matchedTerms = _requirementTerms(req)
      .where((term) => haystack.contains(term))
      .toList();
  if (matchedTerms.isNotEmpty) {
    score += math.min(25, matchedTerms.length * 9);
    reasons.add('Listing mentions: ${matchedTerms.take(3).join(', ')}');
  }

  // Condition preference vs the seller's own condition note.
  final conditionText = conditionTextOf(listing);
  if (req.conditionPreference != null && conditionText != null) {
    if (_conditionMatchesPref(conditionText, req.conditionPreference!)) {
      score += 12;
      reasons.add('Seller describes the condition as: $conditionText');
    }
  } else if (conditionText != null) {
    reasons.add('Seller describes the condition as: $conditionText');
  }

  // Location.
  if (_locationMatches(listing, req.locationText)) {
    score += 10;
    reasons.add(
      'Located in ${listing.location.area}, ${listing.location.city} — the area you mentioned',
    );
  } else {
    reasons.add(
      'Located in ${listing.location.area}, ${listing.location.city}',
    );
  }

  // Deal type the user asked for.
  if (req.dealType != null && listing.listingType == req.dealType) score += 5;

  final finalScore = math.max(5, math.min(100, score));
  return AdvisorRecommendation(
    listing: listing,
    score: finalScore,
    matchPercent: math.min(97, finalScore),
    matchLabel: finalScore >= 70
        ? 'Strong match'
        : finalScore >= kAdvisorStrongScore
        ? 'Good match'
        : finalScore >= 35
        ? 'Close match'
        : 'Possible match',
    reasons: reasons.take(4).toList(),
  );
}

/// Rank a pool of listings; over-budget listings never appear.
List<AdvisorRecommendation> rankAdvisorResults(
  List<Listing> listings,
  AdvisorRequirements req, {
  int limit = kAdvisorResultLimit,
}) {
  final scored = <({AdvisorRecommendation rec, int index})>[];
  for (var i = 0; i < listings.length; i++) {
    final rec = scoreAdvisorListing(listings[i], req);
    if (rec != null) scored.add((rec: rec, index: i));
  }
  scored.sort((a, b) {
    final byScore = b.rec.score.compareTo(a.rec.score);
    if (byScore != 0) return byScore;
    final byDate = b.rec.listing.createdAt.compareTo(a.rec.listing.createdAt);
    return byDate != 0 ? byDate : a.index.compareTo(b.index);
  });
  return scored.take(limit).map((s) => s.rec).toList();
}

// ---------------------------------------------------------------------------
// Scenarios — A strong / B closest alternatives / C honest empty
// ---------------------------------------------------------------------------

enum AdvisorScenario { a, b, c }

enum AdvisorLimitingFactor { budget, category, availability }

class AdvisorOutcome {
  final AdvisorScenario scenario;
  final List<AdvisorRecommendation> recommendations;

  /// For Scenario B: exactly what the top results do NOT fully satisfy.
  final List<String> compromises;

  /// For Scenario C: which requirement is blocking the search.
  final AdvisorLimitingFactor? limitingFactor;

  const AdvisorOutcome({
    required this.scenario,
    required this.recommendations,
    required this.compromises,
    required this.limitingFactor,
  });
}

List<String> _compromisesFor(
  AdvisorRecommendation top,
  AdvisorRequirements req,
) {
  final notes = <String>[];
  final listing = top.listing;
  if (req.category != null && !matchesCategory(listing, req.category)) {
    notes.add(
      'Not exactly "${req.category}" — this is ${listingCategoryText(listing)}',
    );
  }
  if (req.conditionPreference != null) {
    final conditionText = conditionTextOf(listing);
    if (conditionText == null ||
        !_conditionMatchesPref(conditionText, req.conditionPreference!)) {
      notes.add(
        conditionText != null
            ? 'Condition differs from what you asked: seller says "$conditionText"'
            : 'The seller has not stated a condition for this one',
      );
    }
  }
  final haystack =
      '${listing.title} ${listing.description} ${listingCategoryText(listing)}'
          .toLowerCase();
  for (final pref in [...req.preferences, ...req.mustHaves]) {
    final token = pref.toLowerCase().trim();
    if (token.length >= 3 && !haystack.contains(token)) {
      notes.add('Does not mention "$pref" in its listing');
      if (notes.length >= 3) break;
    }
  }
  if (req.locationText != null &&
      !_locationMatches(listing, req.locationText)) {
    notes.add(
      'Not in ${req.locationText} — it is in ${listing.location.area}, ${listing.location.city}',
    );
  }
  if (notes.isEmpty) {
    notes.add(
      'Within your budget, but it only partly matches your preferences',
    );
  }
  return notes.take(3).toList();
}

/// Produce the scenario outcome for an already-fetched pool (web
/// runAdvisorSearch minus the fetch). Budget stays HARD at every step —
/// relaxation here means accepting weaker preference matches
/// (Scenario B), never a higher price.
AdvisorOutcome advisorOutcomeForPool(
  List<Listing> pool,
  AdvisorRequirements req,
) {
  final ranked = rankAdvisorResults(pool, req);

  if (ranked.any((r) => r.score >= kAdvisorStrongScore)) {
    return AdvisorOutcome(
      scenario: AdvisorScenario.a,
      recommendations: ranked,
      compromises: const [],
      limitingFactor: null,
    );
  }
  if (ranked.isNotEmpty) {
    return AdvisorOutcome(
      scenario: AdvisorScenario.b,
      recommendations: ranked,
      compromises: _compromisesFor(ranked.first, req),
      limitingFactor: null,
    );
  }

  // Scenario C — name the limiting requirement honestly.
  final inCategory = pool
      .where(
        (l) =>
            l.status == ListingStatus.active &&
            (req.section == null || l.section == req.section) &&
            matchesCategory(l, req.category),
      )
      .toList();
  final limitingFactor = (req.maxBudgetPkr != null && inCategory.isNotEmpty)
      ? AdvisorLimitingFactor.budget
      : (req.category != null || req.keywords.isNotEmpty)
      ? AdvisorLimitingFactor.category
      : AdvisorLimitingFactor.availability;
  return AdvisorOutcome(
    scenario: AdvisorScenario.c,
    recommendations: const [],
    compromises: const [],
    limitingFactor: limitingFactor,
  );
}
