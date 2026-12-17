import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/config.dart';
import '../../../core/theme/app_theme.dart';

/// The "Open Door" intro v3 — radically simple, premium, smooth.
///
/// Umar found v1/v2 laggy/steppy (zoom-through doorway, dust
/// motes, per-letter tagline, grain, blur). All of that is gone.
/// The whole sequence is three composited transform/opacity
/// motions on a static dark backdrop, one shared easing curve
/// cubic(0.22, 1, 0.36, 1):
///
///   1. a thin amber light line grows horizontally (scaleX 0 → 1)
///   2. the kit door logo fades in, scaling 0.96 → 1.0
///   3. wordmark + tagline fade in as one block (never per-letter)
///   4. once the bootstrap is ready and the hold has elapsed, the
///      whole splash fades out over the real destination (mounted
///      underneath from frame 0, unscaled, input-blocked until
///      the fade ends; the final frame is the plain destination)
///
/// Signed-out total ≈ 1.6 s; signed-in compressed to ≈ 1.05 s.
/// A tap skips straight to the fade. Slow loads hold the settled
/// splash (8 s note); a bootstrap failure offers a retry.
/// Reduced motion: everything static, plain cross-fade. Cold
/// start only: this lives at the root gate and is removed the
/// moment it completes.
class DoorIntro extends StatefulWidget {
  /// Runs the app's real bootstrap. Called on mount and again if
  /// the user taps Retry after a failure.
  final Future<void> Function() bootstrap;

  /// Whether a session already exists — selects the short
  /// version of the sequence. Read again when readiness lands,
  /// so a session restored mid-intro still counts.
  final bool signedIn;

  /// Called once, when the intro has fully faded out. The parent
  /// (root gate) removes the intro from the tree.
  final VoidCallback onComplete;

  /// The destination, rendered beneath the splash from the first
  /// frame and revealed by the whole-splash fade.
  final Widget child;

  const DoorIntro({
    super.key,
    required this.bootstrap,
    required this.signedIn,
    required this.onComplete,
    required this.child,
  });

  @override
  State<DoorIntro> createState() => _DoorIntroState();
}

class _DoorIntroState extends State<DoorIntro> with TickerProviderStateMixin {
  /// The one easing curve for every motion in the sequence.
  static const _ease = Cubic(0.22, 1, 0.36, 1);

  // Timings (ms): the enter choreography runs inside the hold;
  // total = hold + exit fade = 1600 signed out, 1050 signed in.
  int get _holdMs => widget.signedIn ? 750 : 1250;
  int get _exitMs => widget.signedIn ? 300 : 350;

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );

  bool _ready = false;
  bool _failed = false;
  bool _slow = false;
  bool _fading = false;
  bool _skipped = false;
  bool _completed = false;
  bool _reduceMotion = false;
  bool? _lastReduceMotion;
  Timer? _holdTimer;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    _enter.duration = Duration(milliseconds: _holdMs);
    _enter.addStatusListener((status) {
      if (status == AnimationStatus.completed) _maybeFade();
    });
    _fade.addStatusListener((status) {
      if (status == AnimationStatus.completed) _finish();
    });
    _runBootstrap();
    _holdTimer = Timer(Duration(milliseconds: _holdMs), _maybeFade);
    _enter.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // MediaQuery fires this again for unrelated changes (keyboard,
    // insets) — only react when the reduced-motion value flips.
    final reduce = MediaQuery.of(context).disableAnimations;
    if (_lastReduceMotion == reduce) return;
    _lastReduceMotion = reduce;
    _reduceMotion = reduce;
    if (reduce) {
      // Static version: park the choreography at its rest state.
      _enter.value = 1;
      _holdTimer?.cancel();
      _maybeFade();
    }
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _slowTimer?.cancel();
    _enter.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _runBootstrap() {
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 8), () {
      if (mounted && !_ready && !_failed) setState(() => _slow = true);
    });
    Future<void>.sync(widget.bootstrap)
        .then((_) {
          if (!mounted) return;
          setState(() {
            _ready = true;
            _slow = false;
          });
          _maybeFade();
        })
        .catchError((Object _) {
          if (!mounted) return;
          setState(() {
            _failed = true;
            _slow = false;
          });
        });
  }

  /// The splash fades when the bootstrap has landed AND the hold
  /// has elapsed — whichever finishes last. A skip or reduced
  /// motion bypasses the hold and fades as soon as ready. A slow
  /// bootstrap holds the settled splash, then fades on landing.
  void _maybeFade() {
    if (!mounted || _completed || _fading || _failed) return;
    if (!_ready) return;
    if (!_reduceMotion && !_skipped && (_holdTimer?.isActive ?? false)) {
      return;
    }
    _fading = true;
    _fade.duration = Duration(milliseconds: _reduceMotion ? 220 : _exitMs);
    _fade.forward(from: 0);
  }

  void _finish() {
    if (!mounted || _completed) return;
    _completed = true;
    widget.onComplete();
    setState(() {});
  }

  /// Tap anywhere: skip straight to the fade. If the bootstrap is
  /// still running, finish with the fade the moment it lands.
  void _skip() {
    if (_fading || _completed || _failed) return;
    setState(() => _skipped = true);
    _enter.value = 1;
    _holdTimer?.cancel();
    _holdTimer = null;
    _maybeFade();
  }

  void _retry() {
    setState(() {
      _failed = false;
      _ready = false;
      _slow = false;
    });
    _runBootstrap();
  }

  /// Eased progress of one motion inside the enter choreography.
  /// [start]/[end] are fractions of the hold. Reduced motion
  /// parks everything at rest (1).
  double _motion(double start, double end) {
    if (_reduceMotion) return 1;
    final raw = ((_enter.value - start) / (end - start)).clamp(0.0, 1.0);
    return _ease.transform(raw);
  }

  @override
  Widget build(BuildContext context) {
    if (_completed) return widget.child;
    return AnimatedBuilder(
      animation: Listenable.merge([_enter, _fade]),
      builder: (context, _) {
        // Motion windows as fractions of the 1250 ms hold:
        // line 0–700, logo 250–1050, words 650–1250. The signed-in
        // hold compresses all three proportionally.
        final lineT = _motion(0, 0.56);
        final logoT = _motion(0.2, 0.84);
        final wordsT = _motion(0.52, 1);
        final splashOpacity = (1 - _fade.value).clamp(0.0, 1.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            // The live destination, unscaled beneath the splash,
            // input-blocked until the intro fully completes.
            RepaintBoundary(
              child: AbsorbPointer(absorbing: true, child: widget.child),
            ),
            // The splash: static dark backdrop, three gentle
            // motions, then the whole layer fades out.
            Opacity(
              opacity: splashOpacity,
              child: RepaintBoundary(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _skip,
                  child: DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0, -0.16),
                        radius: 1.05,
                        colors: [
                          Color(0xFF3A1C0E),
                          Color(0xFF241108),
                          Color(0xFF140905),
                        ],
                        stops: [0, 0.55, 1],
                      ),
                    ),
                    child: SafeArea(
                      child: Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Kit door logo, fading + scaling
                              // 0.96 → 1.0. Static art, painted once.
                              Opacity(
                                opacity: logoT,
                                child: Transform.scale(
                                  scale: 0.96 + 0.04 * logoT,
                                  child: const SizedBox(
                                    width: 176,
                                    height: 176,
                                    child: CustomPaint(
                                      painter: _DoorLogoPainter(),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 28),
                              // Thin amber light line growing
                              // horizontally from the centre.
                              Opacity(
                                opacity: lineT,
                                child: Transform.scale(
                                  scaleX: lineT,
                                  child: Container(
                                    width: 180,
                                    height: 2,
                                    decoration: const BoxDecoration(
                                      borderRadius: BorderRadius.all(
                                        Radius.circular(9999),
                                      ),
                                      gradient: LinearGradient(
                                        colors: [
                                          Color(0x00D99A2B),
                                          AppColors.brandAmber,
                                          Color(0xFFFFE9C4),
                                          AppColors.brandAmber,
                                          Color(0x00D99A2B),
                                        ],
                                        stops: [0, 0.22, 0.5, 0.78, 1],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 28),
                              // Wordmark + tagline, one fade.
                              Opacity(
                                opacity: wordsT,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text(
                                      'NEIGHBORMART',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 5.2,
                                        color: AppColors.cream,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      kAppTagline,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                            letterSpacing: 2.4,
                                            color: AppColors.cream,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                              // Slow / failure slot — reserved height
                              // so notes never shift the composition.
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 72,
                                ),
                                child: _failed
                                    ? _failure(context)
                                    : _slow
                                    ? const Padding(
                                        padding: EdgeInsets.only(top: 24),
                                        child: Text(
                                          'This is taking longer than usual…',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: AppColors.cream,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _failure(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            "Something didn't load. Check your connection and try again.",
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: AppColors.cream),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _retry,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.cream,
              side: const BorderSide(color: AppColors.cream),
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// The kit door logo as static art in the 512 viewBox — cream
/// arch frame, door-dark leaf, amber knob and welcome mat.
/// Geometry and colours verbatim from the brand kit; painted
/// once (never repaints — only the wrapper fades/scales).
class _DoorLogoPainter extends CustomPainter {
  const _DoorLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 512);
    // Cream arch frame: M146 372 V226 A110 110 0 0 1 366 226 V372 Z
    final frame = Path()
      ..moveTo(146, 372)
      ..lineTo(146, 226)
      ..arcTo(
        Rect.fromCircle(center: const Offset(256, 226), radius: 110),
        math.pi,
        math.pi,
        false,
      )
      ..lineTo(366, 372)
      ..close();
    canvas.drawPath(frame, Paint()..color = AppColors.cream);
    // Door-dark leaf: M176 372 V230 A80 80 0 0 1 336 230 V372 Z
    final leaf = Path()
      ..moveTo(176, 372)
      ..lineTo(176, 230)
      ..arcTo(
        Rect.fromCircle(center: const Offset(256, 230), radius: 80),
        math.pi,
        math.pi,
        false,
      )
      ..lineTo(336, 372)
      ..close();
    canvas.drawPath(leaf, Paint()..color = AppColors.doorDark);
    // Amber knob + welcome mat.
    canvas.drawCircle(
      const Offset(312, 316),
      9,
      Paint()..color = AppColors.brandAmber,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(126, 372, 260, 22),
        const Radius.circular(11),
      ),
      Paint()..color = AppColors.brandAmber,
    );
  }

  @override
  bool shouldRepaint(_DoorLogoPainter oldDelegate) => false;
}
