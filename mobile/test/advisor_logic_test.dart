import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/data/models/listing.dart';
import 'package:neighbor_mart/data/services/ai/advisor_logic.dart';

/// Advisor tests — the budget parser, validation, session merging,
/// ranking and the three scenarios run against fixtures (port of web
/// advisorService.test.ts). The model call is another layer, so
/// parseAdvisorRequest cases are exercised through finalizeAdvisorParse
/// with fabricated AdvisorValidation values.

VehicleListing vehicleListing(
  String id, {
  String? title,
  String? description,
  int price = 125000,
  String make = 'Honda',
  String model = 'CD 70',
  String condition = 'Good',
  ListingType listingType = ListingType.sell,
  String area = 'DHA',
}) {
  final now = DateTime.parse('2026-12-01T00:00:00.000Z');
  return VehicleListing(
    id: id,
    ownerId: 'u-x',
    listingType: listingType,
    title: title ?? '$make $model',
    description: description ?? 'A test vehicle listing.',
    price: price,
    currency: 'PKR',
    priceUnit: PriceUnit.fixed,
    location: ListingLocation(lat: 31.5, lng: 74.3, city: 'Lahore', area: area),
    createdAt: now,
    updatedAt: now,
    details: VehicleDetails(
      make: make,
      model: model,
      year: 2023,
      mileageKm: 12000,
      fuelType: VehicleFuelType.petrol,
      transmission: VehicleTransmission.manual,
      condition: condition,
      withDriver: false,
      registrationCity: 'Lahore',
    ),
  );
}

AdvisorRequirements bikeRequest() => AdvisorRequirements(
  section: ListingSection.vehicles,
  category: 'Honda CD 70',
  dealType: ListingType.sell,
  maxBudgetPkr: 130000,
  purpose: 'daily commuting',
  mustHaves: ['fuel average'],
  language: AdvisorLanguage.romanUr,
  keywords: ['bike'],
);

void main() {
  group('normalizeBudgetExpression', () {
    test('parses lakh expressions, decimal and word forms', () {
      expect(normalizeBudgetExpression('mera budget 1.3 lakh hai'), 130000);
      expect(normalizeBudgetExpression('budget 1.3 lac'), 130000);
      expect(normalizeBudgetExpression('do lakh'), 200000);
      expect(normalizeBudgetExpression('2 lakh'), 200000);
      expect(normalizeBudgetExpression('ek lakh'), 100000);
    });

    test('parses the sawa / dedh / adha idioms', () {
      expect(normalizeBudgetExpression('sawa lakh'), 125000);
      expect(normalizeBudgetExpression('sawa do lakh'), 225000);
      expect(normalizeBudgetExpression('dedh lakh'), 150000);
      expect(normalizeBudgetExpression('adha lakh'), 50000);
      expect(normalizeBudgetExpression('ڈیڑھ لاکھ'), 150000);
    });

    test('parses crore, hazar, k-suffix and plain Rs amounts', () {
      expect(normalizeBudgetExpression('1 crore'), 10000000);
      expect(normalizeBudgetExpression('10 hazar aur'), 10000);
      expect(normalizeBudgetExpression('130k'), 130000);
      expect(normalizeBudgetExpression('Rs. 130,000'), 130000);
      expect(normalizeBudgetExpression('budget 130000'), 130000);
      expect(normalizeBudgetExpression('130000'), 130000);
    });

    test('returns null when no budget is stated — and never misfires on plain words', () {
      expect(normalizeBudgetExpression('mujhe bike chahiye'), isNull);
      expect(normalizeBudgetExpression('black laptop chahiye'), isNull);
      expect(normalizeBudgetExpression('model 2020 wali bike'), isNull);
      expect(normalizeBudgetExpression(''), isNull);
    });
  });

  group('validateAdvisorRequirements', () {
    test('keeps valid fields and coerces the rest to safe values', () {
      final out = validateAdvisorRequirements({
        'section': 'vehicles',
        'category': 'Honda CD 70',
        'dealType': 'sell',
        'maxBudgetPkr': 130000,
        'purpose': 'daily commuting',
        'mustHaves': ['fuel average'],
        'preferences': ['low maintenance'],
        'conditionPreference': 'Good',
        'locationText': 'DHA',
        'language': 'roman-ur',
        'keywords': ['bike'],
        'followUpQuestion': null,
      }, sourceText: 'mera budget 1.3 lakh hai');
      expect(out.requirements.section, ListingSection.vehicles);
      expect(out.requirements.category, 'Honda CD 70');
      expect(out.requirements.maxBudgetPkr, 130000);
      expect(out.requirements.mustHaves, ['fuel average']);
      expect(out.requirements.language, AdvisorLanguage.romanUr);
    });

    test('drops an invalid section/dealType and detects Urdu script', () {
      final out = validateAdvisorRequirements({
        'section': 'spaceships',
        'dealType': 'steal',
        'maxBudgetPkr': -5,
      }, sourceText: 'میرا بجٹ ڈیڑھ لاکھ ہے');
      expect(out.requirements.section, isNull);
      expect(out.requirements.dealType, isNull);
      expect(out.requirements.maxBudgetPkr, isNull);
      expect(out.requirements.language, AdvisorLanguage.ur);
    });
  });

  group('advisorMissing + session merging', () {
    test('flags a missing category first, then a missing budget', () {
      expect(
        advisorMissing(AdvisorRequirements.empty),
        AdvisorMissing.category,
      );
      expect(
        advisorMissing(AdvisorRequirements(keywords: ['bike'])),
        AdvisorMissing.budget,
      );
      expect(advisorMissing(bikeRequest()), isNull);
    });

    test('a follow-up that changes one field keeps everything else', () {
      final merged = mergeAdvisorRequirements(
        bikeRequest(),
        AdvisorRequirements(conditionPreference: 'Like New'),
      );
      expect(merged.maxBudgetPkr, 130000);
      expect(merged.category, 'Honda CD 70');
      expect(merged.conditionPreference, 'Like New');
    });
  });

  group('finalizeAdvisorParse', () {
    test('returns validated requirements and no follow-up when complete', () {
      const query =
          'Mera budget 1.3 lakh hai, mujhe achi average wali bike chahiye';
      final validated = validateAdvisorRequirements({
        'section': 'vehicles',
        'category': 'Honda CD 70',
        'dealType': 'sell',
        'maxBudgetPkr': 130000,
        'purpose': 'daily commuting',
        'mustHaves': ['fuel average'],
        'language': 'roman-ur',
        'keywords': ['bike'],
      }, sourceText: query);
      final result = finalizeAdvisorParse(
        query: query,
        previous: null,
        validated: validated,
      );
      expect(result.missing, isNull);
      expect(result.followUpQuestion, isNull);
      expect(result.requirements.maxBudgetPkr, 130000);
      expect(result.requirements.language, AdvisorLanguage.romanUr);
    });

    test('lets the local budget parser win over a wrong model number', () {
      const query = 'mera budget sawa lakh hai, bike chahiye';
      final validated = validateAdvisorRequirements({
        'section': 'vehicles',
        'keywords': ['bike'],
        'maxBudgetPkr': 999999,
      }, sourceText: query);
      final result = finalizeAdvisorParse(
        query: query,
        previous: null,
        validated: validated,
      );
      expect(result.requirements.maxBudgetPkr, 125000);
    });

    test('asks a follow-up when the category is missing', () {
      const query = 'mujhe kuch acha sa chahiye';
      final validated = validateAdvisorRequirements(
        const {},
        sourceText: query,
      );
      final result = finalizeAdvisorParse(
        query: query,
        previous: null,
        validated: validated,
      );
      expect(result.missing, AdvisorMissing.category);
      expect(result.followUpQuestion, isNotNull);
      expect(result.followUpQuestion, isNotEmpty);
    });

    test('asks a follow-up when only the budget is missing', () {
      const query = 'mujhe Honda CD 70 chahiye';
      final validated = validateAdvisorRequirements({
        'section': 'vehicles',
        'category': 'Honda CD 70',
        'keywords': ['bike'],
      }, sourceText: query);
      final result = finalizeAdvisorParse(
        query: query,
        previous: null,
        validated: validated,
      );
      expect(result.missing, AdvisorMissing.budget);
      expect(result.followUpQuestion, isNotNull);
      expect(result.followUpQuestion, isNotEmpty);
    });

    test(
      'treats "10 hazar aur barha doon" as a budget raise, not a new budget',
      () {
        const query = 'agar 10 hazar aur barha doon to?';
        final validated = validateAdvisorRequirements(
          const {},
          sourceText: query,
        );
        final result = finalizeAdvisorParse(
          query: query,
          previous: bikeRequest(),
          validated: validated,
        );
        expect(result.requirements.maxBudgetPkr, 140000);
        expect(result.requirements.category, 'Honda CD 70');
      },
    );

    test('clears the condition preference on "used bhi chalegi"', () {
      const query = 'used bhi chalegi, bas condition achi ho';
      final previous = bikeRequest()..conditionPreference = 'New';
      final validated = validateAdvisorRequirements(
        const {},
        sourceText: query,
      );
      final result = finalizeAdvisorParse(
        query: query,
        previous: previous,
        validated: validated,
      );
      expect(result.requirements.conditionPreference, isNull);
      expect(result.requirements.maxBudgetPkr, 130000);
    });
  });

  group('rankAdvisorResults', () {
    test(
      'EXCLUDES an over-budget listing even when it is otherwise perfect',
      () {
        final perfectButPricey = vehicleListing(
          'pricey',
          price: 185000,
          description:
              'Perfect bike, fuel average excellent, daily commuting dream.',
        );
        final within = vehicleListing('within', price: 125000);
        final ranked = rankAdvisorResults([
          perfectButPricey,
          within,
        ], bikeRequest());
        expect(ranked.map((r) => r.listing.id).toList(), ['within']);
      },
    );

    test('puts the best match first and builds reasons from real fields', () {
      final strong = vehicleListing(
        'strong',
        price: 125000,
        description: 'Great fuel average, ideal for daily commuting.',
      );
      final weak = vehicleListing(
        'weak',
        make: 'Yamaha',
        model: 'YBR 125',
        price: 129000,
        description: 'Sporty bike.',
      );
      final ranked = rankAdvisorResults([weak, strong], bikeRequest());
      expect(ranked[0].listing.id, 'strong');
      expect(ranked[0].score, greaterThan(ranked[1].score));
      expect(ranked[0].reasons.join(' '), contains('Rs 125,000'));
      expect(ranked[0].reasons.join(' '), contains('Rs 130,000'));
    });
  });

  group('advisorOutcomeForPool scenarios', () {
    test('Scenario A: a strong in-budget match leads', () {
      final outcome = advisorOutcomeForPool([
        vehicleListing(
          'strong',
          price: 125000,
          description: 'Great fuel average, ideal for daily commuting.',
        ),
      ], bikeRequest());
      expect(outcome.scenario, AdvisorScenario.a);
      expect(outcome.recommendations[0].listing.id, 'strong');
      expect(outcome.compromises, isEmpty);
    });

    test(
      'Scenario B: only weak matches → alternatives with compromises named',
      () {
        final outcome = advisorOutcomeForPool([
          vehicleListing(
            'weak',
            make: 'Yamaha',
            model: 'YBR 125',
            price: 120000,
            description: 'Sporty bike, recently serviced.',
          ),
        ], bikeRequest());
        expect(outcome.scenario, AdvisorScenario.b);
        expect(outcome.recommendations, hasLength(1));
        expect(outcome.compromises.length, greaterThan(0));
        expect(outcome.compromises.join(' '), contains('Honda CD 70'));
      },
    );

    test(
      'Scenario C (budget): the category exists but everything is over budget',
      () {
        final outcome = advisorOutcomeForPool([
          vehicleListing('pricey', price: 185000),
        ], bikeRequest());
        expect(outcome.scenario, AdvisorScenario.c);
        expect(outcome.recommendations, isEmpty);
        expect(outcome.limitingFactor, AdvisorLimitingFactor.budget);
      },
    );

    test('Scenario C (category): nothing in the category is listed at all', () {
      final outcome = advisorOutcomeForPool(const [], bikeRequest());
      expect(outcome.scenario, AdvisorScenario.c);
      expect(outcome.limitingFactor, AdvisorLimitingFactor.category);
    });
  });
}
