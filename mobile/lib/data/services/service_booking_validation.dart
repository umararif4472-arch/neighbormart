import '../models/service_booking.dart';
import 'services_catalog.dart';

/// Pure validation for the service booking form — port of web
/// `src/services/serviceBookingValidation.ts`. Shared by the booking
/// UI (per-field errors) and the service backend (which refuses
/// invalid input with a typed error). Returns a field → message map,
/// empty when the input is good.

String _todayInputValue(DateTime now) {
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${now.year}-${pad(now.month)}-${pad(now.day)}';
}

Map<String, String> validateServiceBookingInput(
  CreateServiceBookingInput input, {
  DateTime? today,
}) {
  final errors = <String, String>{};

  if (serviceById(input.serviceId) == null) {
    errors['serviceId'] = 'Pick one of the services.';
  }

  final area = input.area.trim();
  if (area.isEmpty) {
    errors['area'] =
        'Tell us the area — e.g. DHA Phase 5, Johar Town, Gulberg.';
  } else if (area.length < 3) {
    errors['area'] = 'That area looks too short — add a little more detail.';
  }

  // Basic PK phone check, in the spirit of the onboarding check (which
  // counts digits): a full mobile is 11 digits (0300…) or 12 with the
  // 92 country code; accept 10–13 digits to allow landline-style input.
  final phoneRaw = input.phone.trim();
  final phoneDigits = phoneRaw.replaceAll(RegExp(r'\D'), '');
  if (phoneRaw.isEmpty) {
    errors['phone'] = 'We need a phone number to confirm your booking.';
  } else if (phoneDigits.length < 10 || phoneDigits.length > 13) {
    errors['phone'] = 'That phone number looks incomplete — enter your full number, e.g. 0300 1234567.';
  }

  final date = input.preferredDate.trim();
  if (date.isEmpty) {
    errors['preferredDate'] = 'Pick the day that suits you.';
  } else if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
      DateTime.tryParse(date) == null) {
    errors['preferredDate'] =
        'That date does not look right — pick a day from the calendar.';
  } else if (date.compareTo(_todayInputValue(today ?? DateTime.now())) < 0) {
    errors['preferredDate'] =
        'That day has already passed — pick a day from today onwards.';
  }

  // The enum makes this unreachable in practice; the check stays so
  // the port keeps the web validator's field set and message.
  if (!ServiceTimeWindow.values
      .map((w) => w.name)
      .contains(input.timeWindow.name)) {
    errors['timeWindow'] = 'Pick morning, afternoon or evening.';
  }

  return errors;
}

/// First error message in field order — what the services throw.
String? firstServiceBookingError(Map<String, String> errors) {
  for (final field in [
    'serviceId',
    'area',
    'phone',
    'preferredDate',
    'timeWindow',
  ]) {
    final message = errors[field];
    if (message != null) return message;
  }
  return null;
}
