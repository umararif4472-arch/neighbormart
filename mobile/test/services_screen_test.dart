import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:neighbor_mart/core/theme/app_theme.dart';
import 'package:neighbor_mart/data/models/service_booking.dart';
import 'package:neighbor_mart/data/services/service_bookings_service.dart';
import 'package:neighbor_mart/state/app_state.dart';
import 'package:neighbor_mart/ui/features/services/services_screen.dart';

class FakeBookingsService extends ServiceBookingsService {
  List<ServiceBooking> mine = const [];
  CreateServiceBookingInput? lastCreated;
  String? lastUid;

  @override
  Future<List<ServiceBooking>> getMyServiceBookings(String uid) async => mine;

  @override
  Future<ServiceBooking> createServiceBooking(
    String uid,
    CreateServiceBookingInput input,
  ) async {
    lastUid = uid;
    lastCreated = input;
    return ServiceBooking(
      id: 'b-1',
      uid: uid,
      serviceId: input.serviceId,
      serviceName: 'Car Inspection',
      pricePkr: 3500,
      listingRef: input.listingRef ?? '',
      area: input.area,
      phone: input.phone,
      preferredDate: input.preferredDate,
      timeWindow: input.timeWindow,
      notes: input.notes ?? '',
      status: ServiceBookingStatus.requested,
      createdAt: DateTime(2026, 12, 2),
    );
  }

  @override
  Future<ServiceBooking> cancelServiceBooking(
    String bookingId,
    String uid,
  ) async => throw UnimplementedError('not used in these tests');
}

void main() {
  Widget harness(ServiceBookingsService service, {String? initialServiceId}) {
    return ChangeNotifierProvider<AppState>.value(
      value: AppState(),
      child: MaterialApp(
        theme: buildAppTheme(),
        home: ServicesScreen(
          bookingsService: service,
          initialServiceId: initialServiceId,
        ),
      ),
    );
  }

  void useSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(411, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Finder servicesScrollable() => find
      .descendant(
        of: find.byType(ServicesScreen),
        matching: find.byType(Scrollable),
      )
      .first;

  testWidgets('catalog renders all three services with prices', (tester) async {
    useSize(tester);
    await tester.pumpWidget(harness(FakeBookingsService()));
    await tester.pumpAndSettle();
    expect(find.text('Sell It For Me'), findsOneWidget);
    expect(find.textContaining('5% of the final sale price'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Car Inspection'),
      200,
      scrollable: servicesScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Car Inspection'), findsOneWidget);
    expect(find.textContaining('Rs 3,500'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('House Inspection'),
      200,
      scrollable: servicesScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('House Inspection'), findsOneWidget);
    expect(find.textContaining('Rs 5,000'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping Book opens the booking form', (tester) async {
    useSize(tester);
    await tester.pumpWidget(harness(FakeBookingsService()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Book this service').first);
    await tester.pumpAndSettle();
    expect(find.byType(BookingFormScreen), findsOneWidget);
    expect(find.text('Send booking request'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('submitting an empty form shows area/phone/date errors', (
    tester,
  ) async {
    useSize(tester);
    await tester.pumpWidget(harness(FakeBookingsService()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Book this service').first);
    await tester.pumpAndSettle();
    final formScrollable = find
        .descendant(
          of: find.byType(BookingFormScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('Send booking request'),
      200,
      scrollable: formScrollable,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send booking request'));
    await tester.pumpAndSettle();
    // Errors render beside their fields (above the button now).
    await tester.scrollUntilVisible(
      find.textContaining('Tell us the area'),
      200,
      scrollable: formScrollable,
    );
    expect(find.textContaining('Tell us the area'), findsOneWidget);
    expect(
      find.text('We need a phone number to confirm your booking.'),
      findsOneWidget,
    );
    expect(find.text('Pick the day that suits you.'), findsWidgets);
    // Nothing was submitted — the form is still open.
    expect(find.byType(BookingFormScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('initialServiceId opens that service\'s booking form', (
    tester,
  ) async {
    useSize(tester);
    await tester.pumpWidget(
      harness(FakeBookingsService(), initialServiceId: 'car-inspection'),
    );
    await tester.pumpAndSettle();
    // The booking form for the preselected service is already open,
    // without anyone tapping its Book button.
    expect(find.byType(BookingFormScreen), findsOneWidget);
    expect(find.text('Car Inspection'), findsWidgets);
    expect(find.text('Send booking request'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('My bookings shows the empty state when there are none', (
    tester,
  ) async {
    useSize(tester);
    await tester.pumpWidget(harness(FakeBookingsService()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('No bookings yet.'),
      200,
      scrollable: servicesScrollable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('My service bookings'), findsWidgets);
    expect(find.text('No bookings yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
