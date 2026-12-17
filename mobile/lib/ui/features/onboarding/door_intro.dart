import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/config.dart';
import '../../../core/theme/app_theme.dart';

/// The "Open Door" intro v4 — premium cinematic arch, smooth.
///
/// v1/v2 read as laggy/steppy (zoom-through, dust motes,
/// per-letter tagline, grain, blur); v3 was smooth but plain.
/// v4 keeps the transform/opacity-only rule and static
/// gradients, one easing curve cubic(0.22, 1, 0.36, 1), and
/// adds the luxury layer: a large arched doorway of warm
/// cream-to-amber light with a thin gold outline and soft
/// floor reflection, the exact kit logo fading + rising inside
/// it, one gentle light sweep across the arch, letterspaced
/// NEIGHBORMART, a thin gold rule, light italic tagline — then
/// the whole splash fades out over the real destination
/// (mounted underneath from frame 0, unscaled, input-blocked
/// until the fade ends).
///
/// Signed-out total 1.8 s; signed-in compressed to ≈ 1.15 s.
/// A tap skips straight to the fade. Slow loads hold the
/// settled splash (8 s note); a bootstrap failure offers a
/// retry. Reduced motion: everything static, plain cross-fade.
/// Cold start only: this lives at the root gate and is removed
/// the moment it completes.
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
  // total = hold + exit fade = 1800 signed out, 1150 signed in.
  int get _holdMs => widget.signedIn ? 850 : 1450;
  int get _exitMs => widget.signedIn ? 300 : 350;

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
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
        // Motion windows as fractions of the 1450 ms hold:
        // arch 0–900, logo 250–1050, sweep 500–1400, floor
        // 300–1100, rule 700–1300, words 750–1450. The signed-in
        // hold compresses all of them proportionally.
        final archT = _motion(0, 0.62);
        final logoT = _motion(0.17, 0.72);
        final sweepT = _motion(0.34, 0.97);
        final floorT = _motion(0.21, 0.76);
        final ruleT = _motion(0.48, 0.9);
        final wordsT = _motion(0.52, 1);
        final splashOpacity = (1 - _fade.value).clamp(0.0, 1.0);
        final archWidth = math.min(
          320.0,
          MediaQuery.of(context).size.width - 48,
        );
        // Cap by viewport height too (web uses 52vh) so the
        // wordmark and any retry button stay on screen.
        final archHeight = math.min(
          archWidth * 430 / 320,
          MediaQuery.of(context).size.height * 0.52,
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            // The live destination, unscaled beneath the splash,
            // input-blocked until the intro fully completes.
            RepaintBoundary(
              child: AbsorbPointer(absorbing: true, child: widget.child),
            ),
            // The splash: deep vignette, cinematic arch, then
            // the whole layer fades out.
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
                          Color(0xFF33200F),
                          Color(0xFF211208),
                          Color(0xFF1A0F0A),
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
                              // The arched doorway: static warm
                              // light, thin gold outline, kit logo
                              // centred inside, one light sweep.
                              // Only transform/opacity move.
                              Opacity(
                                opacity: archT,
                                child: Transform.scale(
                                  scale: 1.04 - 0.04 * archT,
                                  child: Container(
                                    width: archWidth,
                                    height: archHeight,
                                    decoration: BoxDecoration(
                                      borderRadius: const BorderRadius.only(
                                        topLeft: Radius.circular(999),
                                        topRight: Radius.circular(999),
                                        bottomLeft: Radius.circular(20),
                                        bottomRight: Radius.circular(20),
                                      ),
                                      border: Border.all(
                                        color: AppColors.brandAmber.withValues(
                                          alpha: 0.65,
                                        ),
                                      ),
                                      gradient: const LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Color(0xFFFFF6E3),
                                          AppColors.cream,
                                          Color(0xFFEFC27E),
                                          AppColors.brandAmber,
                                        ],
                                        stops: [0, 0.34, 0.72, 1],
                                      ),
                                      boxShadow: const [
                                        BoxShadow(
                                          color: Color(0x73000000),
                                          blurRadius: 80,
                                          offset: Offset(0, 30),
                                        ),
                                      ],
                                    ),
                                    child: ClipRRect(
                                      borderRadius: const BorderRadius.only(
                                        topLeft: Radius.circular(999),
                                        topRight: Radius.circular(999),
                                        bottomLeft: Radius.circular(20),
                                        bottomRight: Radius.circular(20),
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          // Inner gold hairline arch.
                                          Positioned.fill(
                                            child: Padding(
                                              padding: const EdgeInsets.all(12),
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  borderRadius:
                                                      const BorderRadius.only(
                                                        topLeft:
                                                            Radius.circular(
                                                              999,
                                                            ),
                                                        topRight:
                                                            Radius.circular(
                                                              999,
                                                            ),
                                                        bottomLeft:
                                                            Radius.circular(14),
                                                        bottomRight:
                                                            Radius.circular(14),
                                                      ),
                                                  border: Border.all(
                                                    color: AppColors
                                                        .terracottaDark
                                                        .withValues(
                                                          alpha: 0.35,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          // Kit logo fading + rising.
                                          Center(
                                            child: Opacity(
                                              opacity: logoT,
                                              child: Transform.translate(
                                                offset: Offset(
                                                  0,
                                                  12 * (1 - logoT),
                                                ),
                                                child: const SizedBox(
                                                  width: 220,
                                                  height: 220,
                                                  child: CustomPaint(
                                                    painter: _DoorLogoPainter(),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                          // Light sweep across arch.
                                          if (!_reduceMotion)
                                            Positioned(
                                              top: 0,
                                              bottom: 0,
                                              left: 0,
                                              width: 144,
                                              child: Opacity(
                                                opacity:
                                                    (sweepT <= 0 || sweepT >= 1)
                                                    ? 0
                                                    : 0.5 *
                                                          math.sin(
                                                            math.pi * sweepT,
                                                          ),
                                                child: Transform.translate(
                                                  offset: Offset(
                                                    -230 + 690 * sweepT,
                                                    0,
                                                  ),
                                                  child: Transform(
                                                    transform: Matrix4.skewX(
                                                      -0.32,
                                                    ),
                                                    child: const DecoratedBox(
                                                      decoration: BoxDecoration(
                                                        gradient:
                                                            LinearGradient(
                                                              colors: [
                                                                Color(
                                                                  0x00FFFFFF,
                                                                ),
                                                                Color(
                                                                  0x8CFFFFFF,
                                                                ),
                                                                Color(
                                                                  0x00FFFFFF,
                                                                ),
                                                              ],
                                                            ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              // Soft floor light reflection.
                              Opacity(
                                opacity: floorT,
                                child: Transform.scale(
                                  scaleX: 0.7 + 0.3 * floorT,
                                  child: Container(
                                    width: 260,
                                    height: 26,
                                    decoration: const BoxDecoration(
                                      borderRadius: BorderRadius.all(
                                        Radius.elliptical(130, 13),
                                      ),
                                      gradient: RadialGradient(
                                        colors: [
                                          Color(0x73D99A2B),
                                          Color(0x1FD99A2B),
                                          Color(0x00D99A2B),
                                        ],
                                        stops: [0, 0.55, 0.75],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 24),
                              // Wordmark, gold rule, tagline —
                              // whole blocks, one fade + rise.
                              Opacity(
                                opacity: wordsT,
                                child: Transform.translate(
                                  offset: Offset(0, 8 * (1 - wordsT)),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text(
                                        'NEIGHBORMART',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          letterSpacing: 7,
                                          color: AppColors.cream,
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      Opacity(
                                        opacity: ruleT,
                                        child: Transform.scale(
                                          scaleX: ruleT,
                                          child: Container(
                                            width: 120,
                                            height: 1,
                                            decoration: const BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: [
                                                  Color(0x00D99A2B),
                                                  AppColors.brandAmber,
                                                  Color(0xFFFFE9C4),
                                                  AppColors.brandAmber,
                                                  Color(0x00D99A2B),
                                                ],
                                                stops: [0, 0.3, 0.5, 0.7, 1],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 16),
                                      Text(
                                        kAppTagline,
                                        textAlign: TextAlign.center,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w300,
                                              fontStyle: FontStyle.italic,
                                              letterSpacing: 2.2,
                                              color: AppColors.cream,
                                            ),
                                      ),
                                    ],
                                  ),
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
