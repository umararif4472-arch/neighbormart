import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/ui/features/onboarding/door_intro.dart';

/// Frame-sequence proof for the cinematic splash (Umar,
/// 2026-12-18: arches missing on device, orange pillar,
/// colliding letters, door stopping half-open). Goldens at
/// 0.5/1.0/1.5/2.0/2.5 s must show continuous progression:
/// four arches -> converge + light line -> portal opening ->
/// wordmark under door -> complete zoom-through, light
/// filling the screen (demo v16). Skipped in CI
/// (no font files there), verified locally where made.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Future<void> load(String family, List<String> paths) async {
      final loader = FontLoader(family);
      for (final path in paths) {
        final file = File(path);
        if (!file.existsSync()) return;
        final bytes = await file.readAsBytes();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
      await loader.load();
    }

    const noto = '/usr/share/fonts/truetype/noto';
    // Georgia is not on Android either — the device falls
    // back to its serif; Noto Serif is that stand-in here.
    await load('Georgia', [
      '$noto/NotoSerif-Regular.ttf',
      '$noto/NotoSerif-Italic.ttf',
    ]);
    await load('Roboto', [
      '$noto/NotoSans-Regular.ttf',
      '$noto/NotoSans-SemiBold.ttf',
      '$noto/NotoSans-Bold.ttf',
    ]);
    await load('Poppins', [
      'assets/fonts/Poppins-SemiBold.ttf',
      'assets/fonts/Poppins-Bold.ttf',
    ]);
    await load('MaterialIcons', [
      '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
  });

  testWidgets(
    'splash frame sequence progresses continuously',
    skip: const bool.fromEnvironment('SKIP_GOLDENS'),
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      var completed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          builder: (context, child) => DefaultTextStyle(
            style: const TextStyle(fontFamily: 'Roboto'),
            child: child!,
          ),
          home: DoorIntro(
            bootstrap: () async {},
            signedIn: false,
            onComplete: () => completed = true,
            child: const Scaffold(
              backgroundColor: Color(0xFFF6EBDD),
              body: Center(child: Text('DESTINATION')),
            ),
          ),
        ),
      );
      // Timeline starts on the first presented frame.
      await tester.pump();
      const steps = [900, 500, 500, 300, 300, 500, 400];
      var t = 0;
      for (final step in steps) {
        await tester.pump(Duration(milliseconds: step));
        t += step;
        await expectLater(
          find.byType(DoorIntro),
          matchesGoldenFile(
            'goldens/door_frame_${t.toString().padLeft(4, '0')}.png',
          ),
        );
      }
      expect(completed, isFalse);
      // …and it completes: full open/zoom, fade together, gone.
      var elapsed = 0;
      while (!completed && elapsed < 4000) {
        await tester.pump(const Duration(milliseconds: 50));
        elapsed += 50;
      }
      expect(completed, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
