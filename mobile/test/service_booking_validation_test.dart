import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/data/models/service_booking.dart';
import 'package:neighbor_mart/data/services/service_booking_validation.dart';

CreateServiceBookingInput validInput({String preferredDate = '2026-12-10'}) {
  return CreateServiceBookingInput(
    serviceId: 'car-inspection',
    area: 'DHA Phase 5',
    phone: '0300 1234567',
    preferredDate: preferredDate,
    timeWindow: ServiceTimeWindow.morning,
  );
}

void main() {
  final today = DateTime(2026, 12, 2);

  group('validateServiceBookingInput', () {
    test('valid input produces no errors', () {
      expect(validateServiceBookingInput(validInput(), today: today), isEmpty);
    });

    test('unknown service id is an error', () {
      final errors = validateServiceBookingInput(
        const CreateServiceBookingInput(
          serviceId: 'nope',
          area: 'DHA Phase 5',
          phone: '03001234567',
          preferredDate: '2026-12-10',
          timeWindow: ServiceTimeWindow.morning,
        ),
        today: today,
      );
      expect(errors['serviceId'], 'Pick one of the services.');
    });

    test('empty area and too-short area errors', () {
      final empty = validateServiceBookingInput(
        const CreateServiceBookingInput(
          serviceId: 'car-inspection',
          area: '   ',
          phone: '03001234567',
          preferredDate: '2026-12-10',
          timeWindow: ServiceTimeWindow.morning,
        ),
        today: today,
      );
      expect(
        empty['area'],
        'Tell us the area — e.g. DHA Phase 5, Johar Town, Gulberg.',
      );

      final short = validateServiceBookingInput(
        const CreateServiceBookingInput(
          serviceId: 'car-inspection',
          area: 'ab',
          phone: '03001234567',
          preferredDate: '2026-12-10',
          timeWindow: ServiceTimeWindow.morning,
        ),
        today: today,
      );
      expect(
        short['area'],
        'That area looks too short — add a little more detail.',
      );
    });

    test('phone errors: empty and wrong digit count', () {
      final empty = validateServiceBookingInput(
        const CreateServiceBookingInput(
          serviceId: 'car-inspection',
          area: 'DHA Phase 5',
          phone: '',
          preferredDate: '2026-12-10',
          timeWindow: ServiceTimeWindow.morning,
        ),
        today: today,
      );
      expect(empty['phone'], 'We need a phone number to confirm your booking.');

      final short = validateServiceBookingInput(
        const CreateServiceBookingInput(
          serviceId: 'car-inspection',
          area: 'DHA Phase 5',
          phone: '0300 123',
          preferredDate: '2026-12-10',
          timeWindow: ServiceTimeWindow.morning,
        ),
        today: today,
      );
      expect(
        short['phone'],
        'That phone number looks incomplete — enter your full number, e.g. 0300 1234567.',
      );
    });

    test('country-code phone (12 digits) is accepted', () {
      final errors = validateServiceBookingInput(
        const CreateServiceBookingInput(
          serviceId: 'car-inspection',
          area: 'DHA Phase 5',
          phone: '+92 300 1234567',
          preferredDate: '2026-12-10',
          timeWindow: ServiceTimeWindow.evening,
        ),
        today: today,
      );
      expect(errors, isEmpty);
    });

    test('date errors: empty, malformed, and past', () {
      final empty = validateServiceBookingInput(
        validInput(preferredDate: ''),
        today: today,
      );
      expect(empty['preferredDate'], 'Pick the day that suits you.');

      final malformed = validateServiceBookingInput(
        validInput(preferredDate: '10/12/2026'),
        today: today,
      );
      expect(
        malformed['preferredDate'],
        'That date does not look right — pick a day from the calendar.',
      );

      final past = validateServiceBookingInput(
        validInput(preferredDate: '2026-12-01'),
        today: today,
      );
      expect(
        past['preferredDate'],
        'That day has already passed — pick a day from today onwards.',
      );
    });

    test('today itself is allowed', () {
      expect(
        validateServiceBookingInput(
          validInput(preferredDate: '2026-12-02'),
          today: today,
        ),
        isEmpty,
      );
    });
  });

  group('firstServiceBookingError ordering', () {
    test('serviceId beats area beats phone beats date', () {
      final allBad = validateServiceBookingInput(
        const CreateServiceBookingInput(
          serviceId: 'nope',
          area: '',
          phone: '',
          preferredDate: '',
          timeWindow: ServiceTimeWindow.morning,
        ),
        today: today,
      );
      expect(firstServiceBookingError(allBad), 'Pick one of the services.');

      final noServiceProblem = validateServiceBookingInput(
        const CreateServiceBookingInput(
          serviceId: 'car-inspection',
          area: '',
          phone: '',
          preferredDate: '',
          timeWindow: ServiceTimeWindow.morning,
        ),
        today: today,
      );
      expect(
        firstServiceBookingError(noServiceProblem),
        'Tell us the area — e.g. DHA Phase 5, Johar Town, Gulberg.',
      );
    });

    test('empty map returns null', () {
      expect(firstServiceBookingError(const {}), isNull);
    });
  });
}
