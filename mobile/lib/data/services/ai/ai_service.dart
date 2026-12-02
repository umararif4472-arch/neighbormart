import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/firebase/firebase_init.dart';
import '../../models/listing.dart';
import '../live_sync.dart' show RateWindowDecision, checkRateWindow;
import 'advisor_logic.dart';
import 'ai_errors.dart';
import 'ai_filters.dart';

/// AI backend services — faithful Dart port of web
/// `src/services/aiService.ts` (Phase 1 AI camera + Feature 2 smart
/// search + the advisor's shared model call).
///
/// One photo is sent to Gemini through Firebase AI Logic (Gemini
/// Developer API backend — no API key in the client, no Cloud
/// Functions, works on the Spark plan) and comes back as a structured
/// suggestion. Every field is validated against the app's real enums
/// before it reaches a form, and ANY failure surfaces as an
/// [AiServiceError] with a friendly message.
///
/// Quota reality: the free Gemini tier is a small PROJECT-WIDE daily
/// pool (roughly 20 Flash requests/day), shared by every user. So
/// results are cached by photo content hash (memory +
/// SharedPreferences) — a cache hit never consumes quota or calls the
/// model — and each user is capped per 24h via the shared
/// rateLimits/{uid} counter doc (local window in local mode):
/// 3 photo analyses, 20 text searches/advisor calls.

/// Current Gemini Flash model for new free-tier projects. One-line
/// change: if the console enables a newer Flash, update this constant.
const String kAiModel = 'gemini-3.8-flash';

/// Flash-Lite model for cheap text work (smart-search parsing) and as
/// the photo-analysis fallback: multimodal, separate much larger free
/// pool (~500 requests/day project-wide vs ~20 for Flash).
const String kAiTextModel = 'gemini-3.5-flash-lite';

const List<String> kAiConditions = ['New', 'Like New', 'Good', 'Fair', 'Poor'];

const int kAiAnalysisLimit = 3;
const int kAiSearchLimit = 20;
const Duration kAiWindow = Duration(hours: 24);

const String _kLimitMessage =
    'You have used your 3 free AI photo analyses for today — the AI fills are capped while NeighborMart is on the free AI plan. You can still fill everything in manually, or try AI again tomorrow.';

const String _kSearchLimitMessage =
    'You have used your 20 free AI searches for today — AI searches are capped while NeighborMart is on the free AI plan. Try again tomorrow, or use the normal filters.';

const String _kUnavailableMessage =
    'AI suggestions are not available right now. You can fill the details in manually — everything else works as usual.';

/// Adapted from web's APP_CHECK_MESSAGE ("Browser verification
/// failed — try turning off VPN or ad-blockers…") for the native app,
/// where App Check attestation is Play Integrity / debug tokens, not
/// browser reCAPTCHA.
const String _kAppCheckMessage =
    'App verification failed — check your connection and try again. If it keeps failing, fill the details in manually.';

const String _kQuotaMessage =
    'The free AI quota for today is finished — try again tomorrow, or use the normal filters.';

const String _kModelMessage =
    'AI search is unavailable right now — the normal filters still work.';

const String _kOverloadMessage =
    "Google's free AI is overloaded right now — please try again in a few minutes, or fill the details in manually.";

// ---------------------------------------------------------------------------
// Suggestion shape + validation — the model is never trusted
// ---------------------------------------------------------------------------

class AiListingSuggestion {
  final String title;
  final String description;
  final ListingSection section;

  /// For items: one of [kListingItemCategories]. For properties: one
  /// of the PropertyType names. For vehicles/arenas: free text.
  final String category;
  final String condition;
  final List<String> visibleDamage;

  /// Typical Lahore asking price in PKR, or null when unsure.
  final int? suggestedPricePkr;

  const AiListingSuggestion({
    required this.title,
    required this.description,
    required this.section,
    required this.category,
    required this.condition,
    required this.visibleDamage,
    required this.suggestedPricePkr,
  });

  Map<String, dynamic> toMap() => {
    'title': title,
    'description': description,
    'section': section.name,
    'category': category,
    'condition': condition,
    'visibleDamage': visibleDamage,
    'suggestedPricePkr': suggestedPricePkr,
  };
}

ListingSection? _sectionByName(Object? value) {
  if (value is! String) return null;
  for (final s in ListingSection.values) {
    if (s.name == value) return s;
  }
  return null;
}

/// Coerce an untrusted model payload into a safe, valid suggestion.
AiListingSuggestion validateAiSuggestion(Object? raw) {
  final rec = raw is Map ? raw : const <String, dynamic>{};

  final section = _sectionByName(rec['section']) ?? ListingSection.items;

  final validCategories = switch (section) {
    ListingSection.items => kListingItemCategories,
    ListingSection.properties =>
      PropertyType.values.map((t) => t.name).toList(),
    _ => const <String>[],
  };
  var category = rec['category'] is String
      ? sanitizeText(rec['category'] as String, 60)
      : '';
  if (validCategories.isNotEmpty && !validCategories.contains(category)) {
    // 'Other' is the neutral in-list fallback for items; properties
    // take the first valid type.
    category = section == ListingSection.items
        ? 'Other'
        : validCategories.first;
  }

  final conditionRaw = rec['condition'];
  final condition =
      (conditionRaw is String && kAiConditions.contains(conditionRaw))
      ? conditionRaw
      : 'Good';

  final titleRaw = rec['title'] is String
      ? sanitizeText(rec['title'] as String, 80)
      : '';
  final title = titleRaw.length >= 3 ? titleRaw : 'Untitled listing';

  var description = rec['description'] is String
      ? sanitizeMultiline(rec['description'] as String, 1000)
      : '';
  if (description.length < 10) {
    description =
        '$title — condition as shown in the photo. Message me for more details.';
  }

  final rawDamage = rec['visibleDamage'];
  final visibleDamage = rawDamage is List
      ? rawDamage
            .whereType<String>()
            .map((d) => sanitizeText(d, 80))
            .where((d) => d.isNotEmpty)
            .take(6)
            .toList()
      : <String>[];

  final priceRaw = rec['suggestedPricePkr'];
  final suggestedPricePkr =
      (priceRaw is num && priceRaw.isFinite && priceRaw > 0)
      ? math.min(priceRaw.round(), 500000000)
      : null;

  return AiListingSuggestion(
    title: title,
    description: description,
    section: section,
    category: category,
    condition: condition,
    visibleDamage: visibleDamage,
    suggestedPricePkr: suggestedPricePkr,
  );
}

/// Strip markdown code fences some models wrap JSON in, then parse.
AiListingSuggestion parseAiSuggestionText(String text) {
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
      'The AI reply could not be understood. Try again, or fill the details in manually.',
    );
  }
  return validateAiSuggestion(parsed);
}

// ---------------------------------------------------------------------------
// Error mapping — Firebase AI failures become specific, friendly messages
// ---------------------------------------------------------------------------

/// Flatten everything an SDK/network error might carry into one haystack.
String _errorText(Object error) {
  final parts = <String>[error.toString()];
  if (error is AiServiceError) parts.add(error.message);
  if (error is FirebaseException) {
    parts.add(error.code);
    final message = error.message;
    if (message != null) parts.add(message);
  }
  if (error is PlatformException) {
    parts.add(error.code);
    final message = error.message;
    if (message != null) parts.add(message);
  }
  return parts.join(' ');
}

/// Overload-class failures are worth retrying: the free Flash tier is
/// preempted by paid traffic ("Overloaded prefill queue", 503
/// UNAVAILABLE, "high demand"), and a client timeout looks the same
/// from the user's side.
bool isOverloadClassError(Object error) {
  if (error is AiServiceError && error.code == AiServiceErrorCode.overloaded) {
    return true;
  }
  final text = _errorText(error);
  return RegExp(r'\b(503|429)\b').hasMatch(text) ||
      RegExp(
        r'unavailable|internal|overload|high demand|resource[_\s-]?exhausted|preempt',
        caseSensitive: false,
      ).hasMatch(text);
}

/// Map any failure from a model call to the friendliest specific
/// [AiServiceError]. Already-mapped errors pass through untouched.
AiServiceError mapAiError(Object error) {
  if (error is AiServiceError) return error;
  final text = _errorText(error);
  // App Check rejection (bad/missing attestation token) — never
  // something retrying will fix.
  if (RegExp(r'app[-_\s]?check', caseSensitive: false).hasMatch(text) ||
      RegExp(r'\b(401|403)\b').hasMatch(text) ||
      RegExp(
        r'unauthenticated|permission-denied',
        caseSensitive: false,
      ).hasMatch(text)) {
    return const AiServiceError(AiServiceErrorCode.appCheck, _kAppCheckMessage);
  }
  if (RegExp(r'\b404\b').hasMatch(text) ||
      (RegExp(r'not[-_\s]?found', caseSensitive: false).hasMatch(text) &&
          RegExp(r'model', caseSensitive: false).hasMatch(text))) {
    return const AiServiceError(AiServiceErrorCode.unavailable, _kModelMessage);
  }
  // True quota exhaustion names itself ("Quota exceeded …"); a bare
  // 429 without it is treated as overload below.
  if (RegExp(r'quota', caseSensitive: false).hasMatch(text)) {
    return const AiServiceError(AiServiceErrorCode.rateLimited, _kQuotaMessage);
  }
  if (isOverloadClassError(error)) {
    return const AiServiceError(
      AiServiceErrorCode.overloaded,
      _kOverloadMessage,
    );
  }
  return const AiServiceError(
    AiServiceErrorCode.unavailable,
    _kUnavailableMessage,
  );
}

// ---------------------------------------------------------------------------
// Content hash + result cache
// ---------------------------------------------------------------------------

/// Cheap content hash for an image: FNV-1a over the base64 length plus
/// sampled slices (start / middle / end). Not cryptographic — it only
/// needs to recognize "the same photo again" for caching.
String hashImageContent(String base64) {
  final mid = base64.length ~/ 2;
  String slice(int start, int end) {
    final s = math.max(0, math.min(start, base64.length));
    final e = math.max(s, math.min(end, base64.length));
    return base64.substring(s, e);
  }

  final sample =
      slice(0, 4096) +
      slice(mid - 2048, mid + 2048) +
      slice(base64.length - 4096, base64.length);
  final input = '${base64.length}:$sample';
  var hash = 0x811c9dc5;
  for (var i = 0; i < input.length; i++) {
    hash ^= input.codeUnitAt(i);
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

// ---------------------------------------------------------------------------
// Prompts (web PROMPT / SEARCH_PROMPT, enum lists interpolated)
// ---------------------------------------------------------------------------

final String kPhotoPrompt = [
  'You are helping a user in Lahore, Pakistan list an item on NeighborMart, a local borrow/rent/sell marketplace.',
  'Look at the photo and reply with JSON only, matching the requested schema.',
  'Fields:',
  '- title: short marketplace title, 3-80 characters, no prices or phone numbers in it.',
  '- section: exactly one of ${ListingSection.values.map((s) => s.name).join(', ')}.',
  '- category: for section "items" exactly one of ${kListingItemCategories.join(', ')}; for section "properties" exactly one of ${PropertyType.values.map((t) => t.name).join(', ')}; for "vehicles" the make and model you see (e.g. "Toyota Corolla"); for "arenas" the sport or venue type.',
  '- condition: exactly one of ${kAiConditions.join(', ')} — judge only what is visible in the photo; this is an estimate.',
  '- visibleDamage: short phrases for any visible scratches, dents, stains, cracks or wear; empty array if none is visible.',
  '- description: 2-4 honest sentences a seller could post: what it is, notable features, and the visible condition. No invented specifications you cannot see.',
  '- suggestedPricePkr: a typical asking price in Pakistani rupees (PKR) for this item in the Lahore used market, as a plain number; use 0 if you cannot judge.',
  'Reply with the JSON object only.',
].join('\n');

final String kSearchPrompt = [
  'You are the search parser for NeighborMart, a local borrow/rent/sell marketplace in Lahore, Pakistan.',
  'Read the user request at the end and reply with JSON only, matching the requested schema. Omit any field you cannot tell from the request.',
  'Fields:',
  '- section: exactly one of ${ListingSection.values.map((s) => s.name).join(', ')} — only when the request clearly belongs to one section.',
  '- category: for section "items" exactly one of ${kListingItemCategories.join(', ')}; for section "properties" exactly one of ${PropertyType.values.map((t) => t.name).join(', ')}; for "vehicles" the make and model words (e.g. "Toyota Corolla"); for "arenas" the sport or venue type (e.g. "cricket").',
  '- dealType: "borrow" when they want it free or to borrow, "rent" for renting, "sell" when they want to buy.',
  '- maxBudgetPkr: the most they want to pay, in Pakistani rupees as a plain number ("Rs 2,000" → 2000, "2k" → 2000, "1 lakh" → 100000).',
  '- keywords: 1 to 6 short product words from the request (e.g. ["drill"]) — no prices, no place names, no deal words.',
].join('\n');

// ---------------------------------------------------------------------------
// AiService
// ---------------------------------------------------------------------------

/// One raw model attempt: returns the reply text for ONE attempt on
/// ONE model. [kind] is 'photo' | 'search' | 'advisor'. Injectable so
/// the resilience loop is unit-testable with a fake.
typedef AiRawCaller = Future<String> Function(
  String modelId,
  String prompt,
  Uint8List? imageBytes,
  String? imageMimeType,
  String kind,
);

class AiService {
  /// Optional Firestore override (tests); defaults to the singleton.
  final FirebaseFirestore? firestore;
  final AiRawCaller _rawCaller;

  AiService({this.firestore, AiRawCaller? rawCaller})
    : _rawCaller = rawCaller ?? _defaultRawCaller;

  /// Per-attempt timeout / retry delay (mutable statics = test hooks,
  /// mirroring web setAiTimingForTests).
  static Duration aiTimeout = const Duration(seconds: 45);
  static Duration aiRetryDelay = const Duration(seconds: 2);

  FirebaseFirestore get _db => firestore ?? FirebaseFirestore.instance;

  // --- Default firebase_ai caller ------------------------------------

  static final Map<String, GenerativeModel> _modelCache = {};

  static Schema _schemaFor(String kind) {
    final sectionEnum = Schema.enumString(
      enumValues: ListingSection.values.map((s) => s.name).toList(),
    );
    switch (kind) {
      case 'photo':
        return Schema.object(
          properties: {
            'title': Schema.string(),
            'description': Schema.string(),
            'section': sectionEnum,
            'category': Schema.string(),
            'condition': Schema.enumString(enumValues: kAiConditions),
            'visibleDamage': Schema.array(items: Schema.string()),
            'suggestedPricePkr': Schema.number(),
          },
          optionalProperties: ['suggestedPricePkr', 'visibleDamage'],
        );
      case 'search':
        return Schema.object(
          properties: {
            'section': sectionEnum,
            'category': Schema.string(),
            'dealType': Schema.enumString(
              enumValues: ['borrow', 'rent', 'sell'],
            ),
            'maxBudgetPkr': Schema.number(),
            'keywords': Schema.array(items: Schema.string()),
          },
          optionalProperties: [
            'section',
            'category',
            'dealType',
            'maxBudgetPkr',
            'keywords',
          ],
        );
      default: // advisor
        return Schema.object(
          properties: {
            'section': sectionEnum,
            'category': Schema.string(),
            'dealType': Schema.enumString(
              enumValues: ['borrow', 'rent', 'sell'],
            ),
            'maxBudgetPkr': Schema.number(),
            'purpose': Schema.string(),
            'mustHaves': Schema.array(items: Schema.string()),
            'preferences': Schema.array(items: Schema.string()),
            'conditionPreference': Schema.string(),
            'locationText': Schema.string(),
            'language': Schema.enumString(
              enumValues: ['ur', 'roman-ur', 'en', 'mixed'],
            ),
            'keywords': Schema.array(items: Schema.string()),
            'followUpQuestion': Schema.string(),
          },
          optionalProperties: [
            'section',
            'category',
            'dealType',
            'maxBudgetPkr',
            'purpose',
            'mustHaves',
            'preferences',
            'conditionPreference',
            'locationText',
            'language',
            'keywords',
            'followUpQuestion',
          ],
        );
    }
  }

  static Future<String> _defaultRawCaller(
    String modelId,
    String prompt,
    Uint8List? imageBytes,
    String? imageMimeType,
    String kind,
  ) async {
    final key = '$kind:$modelId';
    var model = _modelCache[key];
    if (model == null) {
      model = FirebaseAI.googleAI().generativeModel(
        model: modelId,
        generationConfig: GenerationConfig(
          responseMimeType: 'application/json',
          responseSchema: _schemaFor(kind),
        ),
      );
      _modelCache[key] = model;
    }
    final parts = <Part>[TextPart(prompt)];
    if (imageBytes != null) {
      parts.add(InlineDataPart(imageMimeType ?? 'image/jpeg', imageBytes));
    }
    final response = await model.generateContent([Content.multi(parts)]);
    return response.text ?? '';
  }

  // --- Resilience ------------------------------------------------------
  //
  // Why this exists (web live diagnosis, 2026-12-02): a real photo
  // call reached Google and passed App Check, then failed server-side
  // after ~74s with INTERNAL/UNAVAILABLE — free-tier Flash is
  // preempted by paid traffic, and with no client timeout the user
  // just watched a silent spinner. So every attempt has a hard
  // timeout, an overload-class failure retries the same model once
  // after a short wait, and a photo call then falls back to
  // Flash-Lite (separate, larger free pool). The daily cap is
  // consumed ONCE by the caller, before any attempt.

  /// Run one AI request with the resilience policy and return its
  /// text. Attempt order — photo: Flash, Flash (retry), Flash-Lite
  /// (fallback); search/advisor: Flash-Lite, Flash-Lite (retry). Only
  /// overload-class failures advance to the next attempt; anything
  /// else throws immediately through [mapAiError], as does the final
  /// failed attempt.
  Future<String> generateTextWithResilience(
    String kind,
    String prompt, {
    Uint8List? imageBytes,
    String? imageMimeType,
  }) async {
    final attempts = kind == 'photo'
        ? const [kAiModel, kAiModel, kAiTextModel]
        : const [kAiTextModel, kAiTextModel];
    Object? lastError;
    for (var i = 0; i < attempts.length; i++) {
      try {
        return await _rawCaller(
          attempts[i],
          prompt,
          imageBytes,
          imageMimeType,
          kind,
        ).timeout(
          aiTimeout,
          onTimeout: () => throw const AiServiceError(
            AiServiceErrorCode.overloaded,
            _kOverloadMessage,
          ),
        );
      } catch (error) {
        lastError = error;
        if (i >= attempts.length - 1 || !isOverloadClassError(error)) break;
        if (aiRetryDelay > Duration.zero) {
          await Future<void>.delayed(aiRetryDelay);
        }
      }
    }
    throw mapAiError(lastError ?? StateError('AI call failed'));
  }

  // --- Usage cap -------------------------------------------------------

  /// Local-mode window state (mirror of web WindowState).
  static final Map<String, ({DateTime? windowStart, int count})>
  _memoryWindows = {};

  Future<({DateTime? windowStart, int count})> _readLocalWindow(
    String key,
  ) async {
    final mem = _memoryWindows[key];
    if (mem != null) return mem;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw != null) {
        final parsed = jsonDecode(raw);
        if (parsed is Map && parsed['count'] is num) {
          return (
            windowStart: parsed['windowStartIso'] is String
                ? DateTime.tryParse(parsed['windowStartIso'] as String)
                : null,
            count: (parsed['count'] as num).toInt(),
          );
        }
      }
    } catch (_) {
      // Fall through to a fresh window.
    }
    return (windowStart: null, count: 0);
  }

  Future<void> _writeLocalWindow(
    String key,
    ({DateTime? windowStart, int count}) state,
  ) async {
    _memoryWindows[key] = state;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode({
          'windowStartIso': state.windowStart?.toIso8601String(),
          'count': state.count,
        }),
      );
    } catch (_) {
      // Memory copy still enforces the cap this session.
    }
  }

  /// Consume one AI use from the user's daily window, or throw the
  /// friendly limit error. Live mode bumps the shared
  /// rateLimits/{uid} counter (rules-bounded); local mode uses a
  /// local window. A null [uid] skips the cap entirely.
  Future<void> _consumeAiQuota(String? uid, {required bool search}) async {
    if (uid == null) return;
    final limit = search ? kAiSearchLimit : kAiAnalysisLimit;
    final limitMessage = search ? _kSearchLimitMessage : _kLimitMessage;
    final checkFailedMessage = search
        ? 'Could not check your daily AI limit — please try again in a moment, or use the normal filters.'
        : 'Could not check your daily AI limit — please try again in a moment, or fill the details in manually.';

    if (firebaseReady) {
      final countKey = search ? 'aiSearchCount' : 'aiAnalysisCount';
      final startKey = search
          ? 'aiSearchWindowStartTs'
          : 'aiAnalysisWindowStartTs';
      final ref = _db.collection('rateLimits').doc(uid);
      final RateWindowDecision decision;
      try {
        final snap = await ref.get();
        final data = snap.data() ?? const <String, dynamic>{};
        final startTs = data[startKey];
        decision = checkRateWindow(
          count: (data[countKey] as num?)?.toInt() ?? 0,
          windowStart: startTs is Timestamp ? startTs.toDate() : null,
          now: DateTime.now(),
          limit: limit,
          window: kAiWindow,
        );
        if (decision.allowed) {
          await ref.set({
            countKey: decision.count,
            startKey: Timestamp.fromDate(decision.windowStart),
          }, SetOptions(merge: true));
        }
      } catch (_) {
        throw AiServiceError(
          AiServiceErrorCode.unavailable,
          checkFailedMessage,
        );
      }
      if (!decision.allowed) {
        throw AiServiceError(AiServiceErrorCode.rateLimited, limitMessage);
      }
      return;
    }

    final key = search
        ? 'neighbormart:ai-search-window:$uid'
        : 'neighbormart:ai-window:$uid';
    final state = await _readLocalWindow(key);
    final decision = checkRateWindow(
      count: state.count,
      windowStart: state.windowStart,
      now: DateTime.now(),
      limit: limit,
      window: kAiWindow,
    );
    if (!decision.allowed) {
      throw AiServiceError(AiServiceErrorCode.rateLimited, limitMessage);
    }
    await _writeLocalWindow(key, (
      windowStart: decision.windowStart,
      count: decision.count,
    ));
  }

  String _resolvePhotoUserId(String? explicit) {
    if (explicit != null) return explicit;
    if (firebaseReady) {
      try {
        return FirebaseAuth.instance.currentUser?.uid ?? 'anonymous';
      } catch (_) {
        return 'anonymous';
      }
    }
    return 'local-user';
  }

  /// Who pays the search cap: the explicit userId, else the signed-in
  /// user in live mode. Signed-out browsing returns null — the search
  /// still runs, it just has no per-user cap to charge.
  String? _resolveSearchUserId(String? explicit) {
    if (explicit != null) return explicit;
    if (firebaseReady) {
      try {
        return FirebaseAuth.instance.currentUser?.uid;
      } catch (_) {
        return null;
      }
    }
    return null;
  }

  // --- Result cache ----------------------------------------------------

  static final Map<String, AiListingSuggestion> _memoryCache = {};
  static const String _cacheKeyPrefix = 'neighbormart:ai-suggestion:';

  Future<AiListingSuggestion?> _readCache(String hash) async {
    final hit = _memoryCache[hash];
    if (hit != null) return hit;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKeyPrefix + hash);
      if (raw == null) return null;
      final parsed = jsonDecode(raw);
      if (parsed is! Map) return null;
      final suggestion = validateAiSuggestion(parsed);
      _memoryCache[hash] = suggestion;
      return suggestion;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(String hash, AiListingSuggestion suggestion) async {
    _memoryCache[hash] = suggestion;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _cacheKeyPrefix + hash,
        jsonEncode(suggestion.toMap()),
      );
    } catch (_) {
      // Memory cache still applies this session.
    }
  }

  // --- Photo analysis ----------------------------------------------------

  /// Analyze one listing photo and return a validated suggestion.
  /// Order: cache (free, no quota) → daily cap → model call.
  /// Throws [AiServiceError] on every failure path.
  Future<AiListingSuggestion> analyzeListingPhoto({
    required Uint8List imageBytes,
    required String mimeType,
    String? userId,
  }) async {
    if (imageBytes.isEmpty) {
      throw const AiServiceError(
        AiServiceErrorCode.invalidResponse,
        'That photo could not be read — try another one.',
      );
    }
    final base64 = base64Encode(imageBytes);
    final hash = hashImageContent(base64);
    final cached = await _readCache(hash);
    if (cached != null) return cached;

    await _consumeAiQuota(_resolvePhotoUserId(userId), search: false);

    // The cap above is consumed exactly once per tap; the resilient
    // call may retry / fall back internally without re-charging it.
    final text = await generateTextWithResilience(
      'photo',
      kPhotoPrompt,
      imageBytes: imageBytes,
      imageMimeType: mimeType,
    );
    if (text.isEmpty) {
      throw const AiServiceError(
        AiServiceErrorCode.invalidResponse,
        'The AI returned nothing for that photo. Try again, or fill the details in manually.',
      );
    }
    final suggestion = parseAiSuggestionText(text);
    await _writeCache(hash, suggestion);
    return suggestion;
  }

  // --- Smart search parsing ----------------------------------------------

  /// Parse a natural-language request ("I need a drill to borrow
  /// under Rs 2,000") into validated browse filters, via Flash-Lite.
  /// Signed-in users are capped at 20/day; the cap is consumed once,
  /// before any model attempt. Throws [AiServiceError] on failure.
  Future<AiSearchFilters> parseSearchRequest(
    String text, {
    String? userId,
  }) async {
    var query = text.trim();
    if (query.length > 300) query = query.substring(0, 300);
    if (query.isEmpty) {
      throw const AiServiceError(
        AiServiceErrorCode.invalidResponse,
        'Type or say what you are looking for first — for example, "a drill to borrow under Rs 2,000".',
      );
    }
    await _consumeAiQuota(_resolveSearchUserId(userId), search: true);

    final reply = await generateTextWithResilience(
      'search',
      '$kSearchPrompt\n\nUser request: "$query"',
    );
    if (reply.isEmpty) {
      throw const AiServiceError(
        AiServiceErrorCode.invalidResponse,
        'The AI returned nothing for that search. Try again, or use the normal filters.',
      );
    }
    return parseAiSearchText(reply);
  }

  // --- Advisor model call --------------------------------------------------

  /// One advisor-parse model call. Shares the smart-search daily cap
  /// (20/day on the same aiSearchCount counter — one shared free-tier
  /// quota for text AI) and the same resilience policy. Returns the
  /// raw reply text; advisor_logic owns parsing and validation.
  Future<String> generateAdvisorModelText(
    String promptText, {
    String? userId,
  }) async {
    await _consumeAiQuota(_resolveSearchUserId(userId), search: true);
    final reply = await generateTextWithResilience('advisor', promptText);
    if (reply.isEmpty) {
      throw const AiServiceError(
        AiServiceErrorCode.invalidResponse,
        'The AI returned nothing for that request. Try again, or use the normal filters.',
      );
    }
    return reply;
  }

  /// Parse one advisor turn (first request or a follow-up) into
  /// merged, validated requirements. One Flash-Lite call, charged
  /// once against the shared smart-search cap.
  Future<AdvisorParseResult> parseAdvisorRequest(
    String text,
    AdvisorRequirements? previous, {
    String? userId,
  }) async {
    var query = text.trim();
    if (query.length > 500) query = query.substring(0, 500);
    if (query.isEmpty) {
      throw const AiServiceError(
        AiServiceErrorCode.invalidResponse,
        'Tell me what you are looking for first — for example, "Mera budget 1.3 lakh hai, mujhe bike chahiye".',
      );
    }
    // AdvisorRequirements (advisor_logic.dart) has no toMap(), so the
    // previous-requirements JSON is built field by field — language
    // uses its web code ('roman-ur', not the enum name 'romanUr').
    final previousJson = previous == null
        ? null
        : jsonEncode({
            'section': previous.section?.name,
            'category': previous.category,
            'dealType': previous.dealType?.name,
            'maxBudgetPkr': previous.maxBudgetPkr,
            'purpose': previous.purpose,
            'mustHaves': previous.mustHaves,
            'preferences': previous.preferences,
            'conditionPreference': previous.conditionPreference,
            'locationText': previous.locationText,
            'language': previous.language.code,
            'keywords': previous.keywords,
          });
    final previousBlock = previousJson != null
        ? '\n\nPrevious requirements (JSON): $previousJson'
        : '';
    final prompt = '$kAdvisorPrompt$previousBlock\n\nUser message: "$query"';
    final reply = await generateAdvisorModelText(prompt, userId: userId);
    final validated = validateAdvisorRequirements(
      parseAdvisorReplyText(reply),
      sourceText: query,
    );
    return finalizeAdvisorParse(
      query: query,
      previous: previous,
      validated: validated,
    );
  }
}
