import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/data/services/services_catalog.dart';

void main() {
  group('kServicesCatalog', () {
    test('has exactly 3 entries in web order', () {
      expect(kServicesCatalog, hasLength(3));
      expect(kServicesCatalog.map((s) => s.id).toList(), [
        'sell-it-for-me',
        'car-inspection',
        'house-inspection',
      ]);
    });

    test('prices are null / 3500 / 5000', () {
      expect(kServicesCatalog[0].pricePkr, isNull);
      expect(kServicesCatalog[1].pricePkr, 3500);
      expect(kServicesCatalog[2].pricePkr, 5000);
    });

    test('each entry has three how-it-works steps and an icon key', () {
      for (final entry in kServicesCatalog) {
        expect(entry.howItWorks, hasLength(3), reason: entry.id);
      }
      expect(kServicesCatalog.map((s) => s.icon).toList(), [
        'camera',
        'car',
        'clipboard-check',
      ]);
    });
  });

  group('serviceById', () {
    test('finds entries by id', () {
      expect(serviceById('sell-it-for-me')?.name, 'Sell It For Me');
      expect(serviceById('car-inspection')?.name, 'Car Inspection');
      expect(serviceById('house-inspection')?.name, 'House Inspection');
    });

    test('returns null for unknown ids', () {
      expect(serviceById('nope'), isNull);
      expect(serviceById(''), isNull);
    });
  });
}
