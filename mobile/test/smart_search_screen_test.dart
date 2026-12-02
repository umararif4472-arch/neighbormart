import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:neighbor_mart/core/theme/app_theme.dart';
import 'package:neighbor_mart/data/models/listing.dart';
import 'package:neighbor_mart/data/models/search_alert.dart';
import 'package:neighbor_mart/data/services/ai/ai_filters.dart';
import 'package:neighbor_mart/data/services/ai/ai_service.dart';
import 'package:neighbor_mart/data/services/ai/listing_query_service.dart';
import 'package:neighbor_mart/data/services/search_alerts_service.dart';
import 'package:neighbor_mart/state/app_state.dart';
import 'package:neighbor_mart/ui/features/explore/smart_search_screen.dart';

class FakeAiService extends AiService {
  AiSearchFilters filters = const AiSearchFilters(keywords: ['drill']);
  Object? errorToThrow;

  @override
  Future<AiSearchFilters> parseSearchRequest(
    String text, {
    String? userId,
  }) async {
    final error = errorToThrow;
    if (error != null) throw error;
    return filters;
  }
}

class FakeQueryService extends ListingQueryService {
  List<Listing> page = const [];

  @override
  Future<List<Listing>> fetchPage({
    ListingSection? section,
    ListingType? dealType,
    required int pageSize,
    List<Listing> localFallback = const [],
  }) async => page;
}

class FakeAlertsService extends SearchAlertsService {
  List<SearchAlert> alerts = const [];

  @override
  Future<List<SearchAlert>> getSearchAlerts(String uid) async => alerts;

  @override
  Future<SearchAlert> createSearchAlert(
    String uid,
    String text,
    AiSearchFilters filters,
  ) async {
    final alert = SearchAlert(
      id: 'a-1',
      uid: uid,
      text: text,
      filters: filters,
      createdAt: DateTime(2026, 12, 2),
      active: true,
    );
    alerts = [...alerts, alert];
    return alert;
  }

  @override
  Future<void> deleteSearchAlert(String alertId, String uid) async {
    alerts = alerts.where((a) => a.id != alertId).toList();
  }
}

void main() {
  Widget harness({
    AiService? ai,
    ListingQueryService? queries,
    SearchAlertsService? alerts,
  }) {
    return ChangeNotifierProvider<AppState>.value(
      value: AppState(),
      child: MaterialApp(
        theme: buildAppTheme(),
        home: SmartSearchScreen(
          aiService: ai,
          queryService: queries,
          alertsService: alerts,
        ),
      ),
    );
  }

  void useSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(411, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('renders the input, language chips and Search button', (
    tester,
  ) async {
    useSize(tester);
    await tester.pumpWidget(
      harness(
        ai: FakeAiService(),
        queries: FakeQueryService(),
        alerts: FakeAlertsService(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Smart Search'), findsOneWidget);
    expect(
      find.text('Describe what you need — we will work out the filters.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a parse failure shows the friendly error, never crashes', (
    tester,
  ) async {
    useSize(tester);
    final ai = FakeAiService()..errorToThrow = Exception('boom');
    await tester.pumpWidget(
      harness(ai: ai, queries: FakeQueryService(), alerts: FakeAlertsService()),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'a drill please');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(
      find.text('Something went wrong — please try again.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a successful parse renders result listings', (tester) async {
    useSize(tester);
    final seed = AppState().listings.first;
    final queries = FakeQueryService()..page = [seed];
    final ai = FakeAiService()
      ..filters = const AiSearchFilters(); // no filters → pool passes through
    await tester.pumpWidget(
      harness(ai: ai, queries: queries, alerts: FakeAlertsService()),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'anything nearby');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.textContaining(seed.title), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
