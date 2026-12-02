import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/data/models/listing.dart';
import 'package:neighbor_mart/data/services/ai/ai_errors.dart';
import 'package:neighbor_mart/data/services/ai/ai_service.dart';
import 'package:neighbor_mart/data/services/live_sync.dart';

void main() {
  group('validateAiSuggestion', () {
    test('bad section falls back to items', () {
      final s = validateAiSuggestion({
        'section': 'spaceships',
        'category': 'Tools',
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
        'condition': 'Good',
      });
      expect(s.section, ListingSection.items);
    });

    test('items with a bad category falls back to Other', () {
      final s = validateAiSuggestion({
        'section': 'items',
        'category': 'Not A Category',
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
      });
      expect(s.category, 'Other');
    });

    test('items with a valid category keeps it', () {
      final s = validateAiSuggestion({
        'section': 'items',
        'category': 'Electronics',
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
      });
      expect(s.category, 'Electronics');
    });

    test('properties with a bad category falls back to house', () {
      final s = validateAiSuggestion({
        'section': 'properties',
        'category': 'castle',
        'title': 'Nice House',
        'description': 'A lovely house in a quiet street.',
      });
      expect(s.category, 'house');
    });

    test('vehicles keep free-text category, sanitized to 60', () {
      final s = validateAiSuggestion({
        'section': 'vehicles',
        'category': 'Toyota Corolla',
        'title': 'Corolla 2019',
        'description': 'A well kept sedan, driven carefully.',
      });
      expect(s.category, 'Toyota Corolla');
    });

    test('short title falls back to Untitled listing', () {
      final s = validateAiSuggestion({
        'title': 'ab',
        'description': 'A sturdy power drill in fine shape.',
      });
      expect(s.title, 'Untitled listing');
    });

    test('short description falls back to the generated sentence', () {
      final s = validateAiSuggestion({
        'title': 'Power Drill',
        'description': 'short',
      });
      expect(
        s.description,
        'Power Drill — condition as shown in the photo. Message me for more details.',
      );
    });

    test('bad condition falls back to Good', () {
      final s = validateAiSuggestion({
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
        'condition': 'Minty',
      });
      expect(s.condition, 'Good');
    });

    test('visibleDamage is capped at 6 and blanks dropped', () {
      final s = validateAiSuggestion({
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
        'visibleDamage': [
          'scratch',
          '',
          'dent',
          'stain',
          'crack',
          'wear',
          'chip',
          'rust',
        ],
      });
      expect(s.visibleDamage, hasLength(6));
      expect(s.visibleDamage.first, 'scratch');
    });

    test('price is rounded and clamped; non-positive becomes null', () {
      final clamped = validateAiSuggestion({
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
        'suggestedPricePkr': 900000000.4,
      });
      expect(clamped.suggestedPricePkr, 500000000);

      final rounded = validateAiSuggestion({
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
        'suggestedPricePkr': 1500.6,
      });
      expect(rounded.suggestedPricePkr, 1501);

      final zero = validateAiSuggestion({
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
        'suggestedPricePkr': 0,
      });
      expect(zero.suggestedPricePkr, isNull);

      final missing = validateAiSuggestion({
        'title': 'Power Drill',
        'description': 'A sturdy power drill in fine shape.',
      });
      expect(missing.suggestedPricePkr, isNull);
    });

    test('non-map input yields safe defaults', () {
      final s = validateAiSuggestion('garbage');
      expect(s.section, ListingSection.items);
      expect(s.title, 'Untitled listing');
      expect(s.condition, 'Good');
    });
  });

  group('parseAiSuggestionText', () {
    test('strips markdown fences and parses', () {
      final s = parseAiSuggestionText(
        '```json\n{"title":"Power Drill","description":"A sturdy power drill in fine shape.","section":"items","category":"Tools","condition":"Fair"}\n```',
      );
      expect(s.title, 'Power Drill');
      expect(s.condition, 'Fair');
    });

    test('bad JSON throws invalidResponse', () {
      expect(
        () => parseAiSuggestionText('not json at all'),
        throwsA(
          isA<AiServiceError>().having(
            (e) => e.code,
            'code',
            AiServiceErrorCode.invalidResponse,
          ),
        ),
      );
    });
  });

  group('hashImageContent', () {
    test('is stable for the same content', () {
      expect(
        hashImageContent('aGVsbG8gd29ybGQ='),
        hashImageContent('aGVsbG8gd29ybGQ='),
      );
    });

    test('differs by content and is 8 lowercase hex chars', () {
      final a = hashImageContent('aGVsbG8=');
      final b = hashImageContent('aGVsbG9=');
      expect(a, isNot(b));
      expect(a, matches(RegExp(r'^[0-9a-f]{8}$')));
    });

    test('long inputs hash by sampled slices', () {
      final base = 'A' * 20000;
      expect(hashImageContent(base), hashImageContent(base));
      final changedTail = '${'A' * 19999}B';
      expect(hashImageContent(base), isNot(hashImageContent(changedTail)));
    });
  });

  group('mapAiError', () {
    test('403 text maps to appCheck with the adapted app message', () {
      final e = mapAiError(Exception('HTTP 403 forbidden'));
      expect(e.code, AiServiceErrorCode.appCheck);
      expect(
        e.message,
        'App verification failed — check your connection and try again. If it keeps failing, fill the details in manually.',
      );
    });

    test('app-check text maps to appCheck', () {
      final e = mapAiError(Exception('App Check token invalid'));
      expect(e.code, AiServiceErrorCode.appCheck);
    });

    test('quota text maps to rateLimited', () {
      final e = mapAiError(Exception('Quota exceeded for this project'));
      expect(e.code, AiServiceErrorCode.rateLimited);
    });

    test('503 maps to overloaded', () {
      final e = mapAiError(Exception('503 UNAVAILABLE'));
      expect(e.code, AiServiceErrorCode.overloaded);
    });

    test('model 404 maps to unavailable with the model message', () {
      final e = mapAiError(Exception('404 model not found'));
      expect(e.code, AiServiceErrorCode.unavailable);
      expect(
        e.message,
        'AI search is unavailable right now — the normal filters still work.',
      );
    });

    test('unknown error maps to unavailable with the generic message', () {
      final e = mapAiError(Exception('something odd happened'));
      expect(e.code, AiServiceErrorCode.unavailable);
      expect(
        e.message,
        'AI suggestions are not available right now. You can fill the details in manually — everything else works as usual.',
      );
    });

    test('already-mapped errors pass through untouched', () {
      const original = AiServiceError(AiServiceErrorCode.rateLimited, 'custom');
      expect(mapAiError(original), same(original));
    });
  });

  group('isOverloadClassError', () {
    test('recognizes overload signals', () {
      expect(isOverloadClassError(Exception('503')), isTrue);
      expect(isOverloadClassError(Exception('429')), isTrue);
      expect(isOverloadClassError(Exception('UNAVAILABLE')), isTrue);
      expect(isOverloadClassError(Exception('resource_exhausted')), isTrue);
      expect(
        isOverloadClassError(
          const AiServiceError(AiServiceErrorCode.overloaded, 'x'),
        ),
        isTrue,
      );
    });

    test('rejects non-overload errors', () {
      expect(isOverloadClassError(Exception('404 model')), isFalse);
      expect(isOverloadClassError(Exception('bad request')), isFalse);
    });
  });

  group('checkRateWindow (live_sync port of web checkWindow)', () {
    final now = DateTime(2026, 12, 2, 12);

    test('expired window resets to count 1', () {
      final d = checkRateWindow(
        count: 3,
        windowStart: now.subtract(const Duration(hours: 25)),
        now: now,
        limit: 3,
        window: const Duration(hours: 24),
      );
      expect(d.allowed, isTrue);
      expect(d.count, 1);
      expect(d.windowStart, now);
    });

    test('fresh window starts at count 1', () {
      final d = checkRateWindow(
        count: 0,
        windowStart: null,
        now: now,
        limit: 3,
        window: const Duration(hours: 24),
      );
      expect(d.allowed, isTrue);
      expect(d.count, 1);
    });

    test('at the limit is denied and state is unchanged', () {
      final start = now.subtract(const Duration(hours: 1));
      final d = checkRateWindow(
        count: 3,
        windowStart: start,
        now: now,
        limit: 3,
        window: const Duration(hours: 24),
      );
      expect(d.allowed, isFalse);
      expect(d.count, 3);
      expect(d.windowStart, start);
    });

    test('below the limit increments', () {
      final start = now.subtract(const Duration(hours: 1));
      final d = checkRateWindow(
        count: 1,
        windowStart: start,
        now: now,
        limit: 3,
        window: const Duration(hours: 24),
      );
      expect(d.allowed, isTrue);
      expect(d.count, 2);
      expect(d.windowStart, start);
    });
  });

  group('AiService resilience (fake rawCaller)', () {
    setUp(() {
      AiService.aiRetryDelay = Duration.zero;
      AiService.aiTimeout = const Duration(seconds: 45);
    });

    test('photo attempts order is [flash, flash, lite] on overload failures', () async {
      final models = <String>[];
      var calls = 0;
      final service = AiService(
        rawCaller: (modelId, prompt, imageBytes, mime, kind) async {
          models.add(modelId);
          calls++;
          if (calls < 3) throw Exception('503 UNAVAILABLE');
          return '{"title":"Power Drill","description":"A sturdy power drill in fine shape.","section":"items","category":"Tools","condition":"Good"}';
        },
      );
      final suggestion = await service.analyzeListingPhoto(
        imageBytes: Uint8List.fromList([1, 2, 3, 4]),
        mimeType: 'image/jpeg',
        userId: 'test-user-photo-retry',
      );
      expect(models, [kAiModel, kAiModel, kAiTextModel]);
      expect(suggestion.title, 'Power Drill');
    });

    test('non-overload error throws immediately after 1 call', () async {
      var calls = 0;
      final service = AiService(
        rawCaller: (modelId, prompt, imageBytes, mime, kind) async {
          calls++;
          throw Exception('totally unexpected failure');
        },
      );
      await expectLater(
        service.generateTextWithResilience('search', 'prompt'),
        throwsA(
          isA<AiServiceError>().having(
            (e) => e.code,
            'code',
            AiServiceErrorCode.unavailable,
          ),
        ),
      );
      expect(calls, 1);
    });

    test('search attempts are [lite, lite] then map the final error', () async {
      final models = <String>[];
      final service = AiService(
        rawCaller: (modelId, prompt, imageBytes, mime, kind) async {
          models.add(modelId);
          throw Exception('503 UNAVAILABLE');
        },
      );
      await expectLater(
        service.generateTextWithResilience('search', 'prompt'),
        throwsA(
          isA<AiServiceError>().having(
            (e) => e.code,
            'code',
            AiServiceErrorCode.overloaded,
          ),
        ),
      );
      expect(models, [kAiTextModel, kAiTextModel]);
    });

    test('empty photo bytes throw invalidResponse before any call', () async {
      var calls = 0;
      final service = AiService(
        rawCaller: (modelId, prompt, imageBytes, mime, kind) async {
          calls++;
          return '{}';
        },
      );
      await expectLater(
        service.analyzeListingPhoto(
          imageBytes: Uint8List(0),
          mimeType: 'image/jpeg',
        ),
        throwsA(
          isA<AiServiceError>().having(
            (e) => e.code,
            'code',
            AiServiceErrorCode.invalidResponse,
          ),
        ),
      );
      expect(calls, 0);
    });
  });
}
