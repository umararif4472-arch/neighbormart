import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/listing.dart';
import 'ai_errors.dart';

/// Input sanitization + smart-search filter validation (ports of web
/// utils/sanitize.ts and the filter half of services/aiService.ts).
///
/// React escapes everything it renders on web, so stored-XSS via markup
/// isn't the risk — the real risks are control characters, zero-width /
/// bidi tricks in names and titles, and unbounded text. The same helpers
/// run here so a hand-crafted payload gets the same treatment.

// Control chars (except newline and tab), zero-width chars, and bidi
// overrides, written as unicode escapes so the source stays printable.
final RegExp _controlAndFormat = RegExp(
  '[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u200B-\u200F\u202A-\u202E\u2060-\u2064\uFEFF]',
);

String _truncate(String value, int maxLength) =>
    value.length > maxLength ? value.substring(0, maxLength) : value;

/// Strip dangerous/invisible characters and normalize whitespace.
String sanitizeText(String value, int maxLength) {
  return _truncate(
    value
        .replaceAll(_controlAndFormat, '')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim(),
    maxLength,
  );
}

/// Multi-line variant for descriptions/messages: keeps line breaks.
String sanitizeMultiline(String value, int maxLength) {
  return _truncate(
    value
        .replaceAll(_controlAndFormat, '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim(),
    maxLength,
  );
}

/// The validated filter shape a smart-search parse produces (web
/// AiSearchFilters / SearchAlertFilters — one source of truth).
class AiSearchFilters {
  final ListingSection? section;
  final String? category;
  final ListingType? dealType;
  final int? maxBudgetPkr;
  final List<String> keywords;

  const AiSearchFilters({
    this.section,
    this.category,
    this.dealType,
    this.maxBudgetPkr,
    this.keywords = const [],
  });

  static const AiSearchFilters empty = AiSearchFilters();

  Map<String, dynamic> toMap() => {
    'section': section?.name,
    'category': category,
    'dealType': dealType?.name,
    'maxBudgetPkr': maxBudgetPkr,
    'keywords': keywords,
  };

  /// Tolerant inverse of [toMap]: unknown values are dropped, never thrown.
  factory AiSearchFilters.fromMap(Map<String, dynamic> map) {
    ListingSection? section;
    final rawSection = map['section'];
    if (rawSection is String) {
      for (final s in ListingSection.values) {
        if (s.name == rawSection) section = s;
      }
    }
    ListingType? dealType;
    final rawDealType = map['dealType'];
    if (rawDealType is String) {
      for (final t in ListingType.values) {
        if (t.name == rawDealType) dealType = t;
      }
    }
    final rawBudget = map['maxBudgetPkr'];
    final rawKeywords = map['keywords'];
    return AiSearchFilters(
      section: section,
      category: map['category'] is String ? map['category'] as String : null,
      dealType: dealType,
      maxBudgetPkr: rawBudget is num ? rawBudget.toInt() : null,
      keywords: rawKeywords is List
          ? rawKeywords.whereType<String>().toList()
          : const [],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AiSearchFilters &&
      other.section == section &&
      other.category == category &&
      other.dealType == dealType &&
      other.maxBudgetPkr == maxBudgetPkr &&
      listEquals(other.keywords, keywords);

  @override
  int get hashCode => Object.hash(
    section,
    category,
    dealType,
    maxBudgetPkr,
    Object.hashAll(keywords),
  );
}

ListingSection? _sectionByName(String name) {
  for (final s in ListingSection.values) {
    if (s.name == name) return s;
  }
  return null;
}

ListingType? _dealTypeByName(String name) {
  for (final t in ListingType.values) {
    if (t.name == name) return t;
  }
  return null;
}

/// Coerce an untrusted model payload into safe, valid search filters.
AiSearchFilters validateAiSearchFilters(Object? raw) {
  final rec = raw is Map ? raw : const <String, dynamic>{};

  final sectionRaw = rec['section'];
  final section = sectionRaw is String ? _sectionByName(sectionRaw) : null;

  final dealRaw = rec['dealType'];
  final dealType = dealRaw is String ? _dealTypeByName(dealRaw) : null;

  // Category must belong to the section's real enum where one exists;
  // vehicles/arenas have no enum, so their free text is kept (trimmed).
  final rawCategory = rec['category'] is String
      ? sanitizeText(rec['category'] as String, 40)
      : '';
  String? category;
  if (rawCategory.isNotEmpty) {
    if (section == ListingSection.items) {
      category = kListingItemCategories.contains(rawCategory)
          ? rawCategory
          : null;
    } else if (section == ListingSection.properties) {
      final propertyNames = PropertyType.values.map((t) => t.name).toList();
      category = propertyNames.contains(rawCategory) ? rawCategory : null;
    } else if (section == ListingSection.vehicles ||
        section == ListingSection.arenas) {
      category = rawCategory;
    } else {
      final propertyNames = PropertyType.values.map((t) => t.name).toList();
      category =
          (kListingItemCategories.contains(rawCategory) ||
              propertyNames.contains(rawCategory))
          ? rawCategory
          : null;
    }
  }

  final budgetRaw = rec['maxBudgetPkr'];
  final maxBudgetPkr = (budgetRaw is num && budgetRaw.isFinite && budgetRaw > 0)
      ? (budgetRaw.round() > 500000000 ? 500000000 : budgetRaw.round())
      : null;

  var keywords = <String>[];
  final rawKeywords = rec['keywords'];
  if (rawKeywords is List) {
    final seen = <String>{};
    for (final k in rawKeywords) {
      if (k is! String) continue;
      final cleaned = sanitizeText(k, 24).trim();
      if (cleaned.isEmpty) continue;
      if (seen.add(cleaned)) keywords.add(cleaned);
    }
    if (keywords.length > 6) keywords = keywords.sublist(0, 6);
  }

  return AiSearchFilters(
    section: section,
    category: category,
    dealType: dealType,
    maxBudgetPkr: maxBudgetPkr,
    keywords: keywords,
  );
}

/// Strip markdown code fences some models wrap JSON in, then parse.
AiSearchFilters parseAiSearchText(String text) {
  final cleaned = text
      .trim()
      .replaceFirst(RegExp(r'^```(?:json)?\s*', caseSensitive: false), '')
      .replaceFirst(RegExp(r'\s*```$'), '')
      .trim();
  Object? parsed;
  try {
    parsed = jsonDecode(cleaned);
  } catch (_) {
    throw const AiServiceError(
      AiServiceErrorCode.invalidResponse,
      'The AI reply could not be understood. Try again, or use the normal filters.',
    );
  }
  return validateAiSearchFilters(parsed);
}
