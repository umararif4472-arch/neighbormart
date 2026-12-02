import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:neighbor_mart/core/theme/app_theme.dart';
import 'package:neighbor_mart/state/app_state.dart';
import 'package:neighbor_mart/ui/app_shell.dart';
import 'package:neighbor_mart/ui/features/explore/advisor_screen.dart';
import 'package:neighbor_mart/ui/features/explore/explore_screen.dart';
import 'package:neighbor_mart/ui/features/explore/home_highlights.dart';
import 'package:neighbor_mart/ui/features/explore/smart_search_screen.dart';
import 'package:neighbor_mart/ui/features/list_item/list_item_screen.dart';
import 'package:neighbor_mart/ui/features/services/services_screen.dart';

/// Home highlights: the AI tools + NeighborMart services block at
/// the top of the Explore (home) feed — rendering, and that every
/// tile lands on the same screen the drawer entry opens.
void main() {
  Widget harness(AppState state) {
    return ChangeNotifierProvider<AppState>.value(
      value: state,
      child: MaterialApp(
        theme: buildAppTheme(),
        darkTheme: buildDarkAppTheme(),
        home: const AppShell(),
      ),
    );
  }

  void useSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(411, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpHome(WidgetTester tester) async {
    useSize(tester);
    await tester.pumpWidget(harness(AppState()));
    await tester.pumpAndSettle();
    expect(find.byType(ExploreScreen), findsOneWidget);
    expect(find.byType(HomeHighlights), findsOneWidget);
  }

  Finder feedScrollable() => find
      .descendant(
        of: find.byType(ExploreScreen),
        matching: find.byType(Scrollable),
      )
      .first;

  testWidgets('home feed leads with the AI tools and services blocks', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.text('AI tools'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-ai-advisor')), findsOneWidget);
    expect(find.text('AI Shopping Assistant'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-smart-search')), findsOneWidget);
    expect(find.text('Smart Search'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-ai-camera')), findsOneWidget);
    expect(find.text('AI Listing Camera'), findsOneWidget);
    expect(find.text('NeighborMart services'), findsOneWidget);
    // The strip starts with Sell It For Me; drag it left to prove
    // the inspection cards are there too, with their prices.
    expect(
      find.byKey(const ValueKey('home-service-sell-it-for-me')),
      findsOneWidget,
    );
    expect(find.text('Sell It For Me'), findsOneWidget);
    final strip = find
        .descendant(
          of: find.byType(HomeHighlights),
          matching: find.byType(ListView),
        )
        .first;
    await tester.drag(strip, const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('home-service-car-inspection')),
      findsOneWidget,
    );
    expect(find.text('Car Inspection'), findsOneWidget);
    expect(find.text('Rs 3,500 flat fee'), findsOneWidget);
    await tester.drag(strip, const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('home-service-house-inspection')),
      findsOneWidget,
    );
    expect(find.text('House Inspection'), findsOneWidget);
    expect(find.text('Rs 5,000 flat fee'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('advisor banner opens the AI Shopping Assistant', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('home-ai-advisor')));
    await tester.pumpAndSettle();
    expect(find.byType(AdvisorScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('smart search tile opens Smart Search', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('home-smart-search')));
    await tester.pumpAndSettle();
    expect(find.byType(SmartSearchScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AI camera tile starts the create-listing flow', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('home-ai-camera')));
    // No pumpAndSettle: the listing form's focused field keeps a
    // cursor blink scheduled, so the tree never fully settles.
    // Pump through the page transition instead.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    expect(find.byType(ListItemScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('See all opens Services without preselecting a booking', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-services-all')),
      120,
      scrollable: feedScrollable(),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('home-services-all')));
    await tester.pumpAndSettle();
    expect(find.byType(ServicesScreen), findsOneWidget);
    expect(find.byType(BookingFormScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a service card opens Services with its booking form open', (
    tester,
  ) async {
    await pumpHome(tester);
    final card = find.byKey(const ValueKey('home-service-car-inspection'));
    await tester.scrollUntilVisible(card, 120, scrollable: feedScrollable());
    await tester.pumpAndSettle();
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    // The preselected booking form opens on top of Services, so
    // Services itself is offstage in the navigator stack.
    expect(
      find.byType(ServicesScreen, skipOffstage: false),
      findsOneWidget,
    );
    expect(find.byType(BookingFormScreen), findsOneWidget);
    expect(find.text('Car Inspection'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('highlights hide while a search query is active', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.enterText(find.byType(TextField).first, 'drill');
    await tester.pumpAndSettle();
    expect(find.byType(HomeHighlights), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
