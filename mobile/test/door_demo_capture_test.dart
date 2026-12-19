import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neighbor_mart/ui/features/onboarding/door_intro.dart';

/// DEMO capture only (not CI): renders the splash at 60 fps
/// to PNG frames for Umar's approval video.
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
    await load('Noto Color Emoji', ['$noto/NotoColorEmoji.ttf']);
  });

  testWidgets(
    'capture demo frames',
    skip: !const bool.fromEnvironment('DEMO_CAPTURE'),
    (tester) async {
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      var completed = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(fontFamily: 'Roboto'),
          home: RepaintBoundary(
            key: key,
            child: DoorIntro(
              bootstrap: () async {},
              signedIn: false,
              onComplete: () => completed = true,
              // Simple home mock so the fade-into-app reads
              // clearly (no duplicate wordmark ghosting).
              child: Scaffold(
                backgroundColor: const Color(0xFFF6EBDD),
                body: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      height: 84,
                      color: const Color(0xFFA44B2D),
                      alignment: Alignment.bottomLeft,
                      padding: const EdgeInsets.all(16),
                      child: const Text(
                        'Home',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    for (var i = 0; i < 4; i++)
                      Container(
                        height: 92,
                        margin: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final dir = Directory('/tmp/v17appframes')..createSync(recursive: true);
      for (final f in dir.listSync()) {
        f.deleteSync();
      }
      const frameMs = 1000 / 60;
      var frame = 0;
      // 3.6 s at 60 fps = 216 frames (splash + fade to home).
      while (frame < 228) {
        await tester.pump(const Duration(microseconds: 16667));
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1.0);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File(
            '/tmp/v17appframes/frame_${frame.toString().padLeft(4, '0')}.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
        frame++;
        if (completed && frame > 219) break;
      }
      // ignore: avoid_print
      print(
        'CAPTURED $frame frames, completed=$completed, '
        'frameMs=$frameMs',
      );
      expect(frame, greaterThan(180));
    },
  );
}
