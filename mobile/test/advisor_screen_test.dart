import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:neighbor_mart/core/theme/app_theme.dart';
import 'package:neighbor_mart/data/services/ai/advisor_logic.dart';
import 'package:neighbor_mart/data/services/ai/ai_service.dart';
import 'package:neighbor_mart/data/services/ai/listing_query_service.dart';
import 'package:neighbor_mart/data/services/search_alerts_service.dart';
import 'package:neighbor_mart/state/app_state.dart';
import 'package:neighbor_mart/ui/features/explore/advisor_screen.dart';

class FakeAiService extends AiService {
  AdvisorParseResult? nextParse;

  @override
  Future<AdvisorParseResult> parseAdvisorRequest(
    String text,
    AdvisorRequirements? previous, {
    String? userId,
  }) async => nextParse!;
}

void main() {
  Widget harness({AiService? ai}) {
    return ChangeNotifierProvider<AppState>.value(
      value: AppState(),
      child: MaterialApp(
        theme: buildAppTheme(),
        home: AdvisorScreen(
          aiService: ai,
          alertsService: SearchAlertsService(),
          queryService: ListingQueryService(),
        ),
      ),
    );
  }

  void useSize(WidgetTester tester) {
    tester.view.physicalSize = const Size(411, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('renders header, mic button and text field', (tester) async {
    useSize(tester);
    await tester.pumpWidget(harness());
    await tester.pumpAndSettle();
    expect(find.text('AI Shopping Assistant'), findsOneWidget);
    expect(find.text('Advisor'), findsOneWidget);
    expect(
      find.textContaining('Tell me your budget and what you need'),
      findsOneWidget,
    );
    expect(find.text('Ask AI to Find Something'), findsOneWidget);
    expect(find.text('Find for me'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a missing-category parse shows the follow-up card', (
    tester,
  ) async {
    useSize(tester);
    final ai = FakeAiService()
      ..nextParse = AdvisorParseResult(
        requirements: AdvisorRequirements(language: AdvisorLanguage.en),
        missing: AdvisorMissing.category,
        followUpQuestion:
            'What are you looking for — a vehicle, an item, or a place?',
      );
    await tester.pumpWidget(harness(ai: ai));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'I have 50 hazar');
    await tester.tap(find.text('Find for me'));
    await tester.pumpAndSettle();
    expect(find.textContaining('What are you looking for'), findsOneWidget);
    expect(
      find.textContaining('I remember everything you already told me'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
