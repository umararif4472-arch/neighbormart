import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/config.dart';

import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/theme/app_theme.dart';

/// The "Open Door" intro v6 — restrained minimal premium.
///
/// Umar rejected the v5 AI door artwork as fake/cheap/over, so
/// v6 removes artwork and effects entirely: cream #F6EBDD
/// field, the exact Open Door kit logo small and centered,
/// NEIGHBORMART letterspaced in ink, one thin amber rule,
/// small tagline. Single motion: fade + scale 0.98 -> 1, then
/// the whole splash fades over the real destination (mounted
/// underneath from frame 0, unscaled, input-blocked until the
/// fade ends). Transform/opacity only, one easing curve
/// cubic(0.22, 1, 0.36, 1).
///
/// Signed-out total 1.4 s; signed-in compressed to ≈ 0.95 s.
/// A tap skips straight to the fade. Slow loads hold the
/// settled splash (8 s note); a bootstrap failure offers a
/// retry. Reduced motion: static, plain cross-fade. Cold
/// start only: this lives at the root gate and is removed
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

  // Timings (ms): the enter motion runs inside the hold;
  // total = hold + exit fade = 1400 signed out, 950 signed in.
  int get _holdMs => widget.signedIn ? 650 : 1100;
  int get _exitMs => 300;

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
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
        // Single motion inside the hold: fade + scale
        // 0.98 -> 1 over the first ~64% (700 ms of 1100 ms),
        // then rest. Signed-in compresses proportionally.
        final enterT = _motion(0, 0.64);
        final splashOpacity = (1 - _fade.value).clamp(0.0, 1.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            // The live destination, unscaled beneath the splash,
            // input-blocked until the intro fully completes.
            RepaintBoundary(
              child: AbsorbPointer(absorbing: true, child: widget.child),
            ),
            // The splash v6: cream field, exact kit logo small
            // and centered, letterspaced ink wordmark, thin
            // amber rule, small tagline. No artwork or effects.
            Opacity(
              opacity: splashOpacity,
              child: RepaintBoundary(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _skip,
                  child: ColoredBox(
                    color: AppColors.cream,
                    child: SafeArea(
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Opacity(
                            opacity: enterT,
                            child: Transform.scale(
                              scale: 0.98 + 0.02 * enterT,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SvgPicture.asset(
                                    kBrandSymbolAsset,
                                    width: 72,
                                    height: 72,
                                    semanticsLabel: kAppName,
                                  ),
                                  const SizedBox(height: 28),
                                  const Text(
                                    'NEIGHBORMART',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 6.3,
                                      color: AppColors.bark,
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  Container(
                                    width: 48,
                                    height: 1,
                                    color: AppColors.brandAmber,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    kAppTagline,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w300,
                                      letterSpacing: 1.1,
                                      color: AppColors.bark.withValues(
                                        alpha: 0.72,
                                      ),
                                    ),
                                  ),
                                  ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minHeight: 72,
                                    ),
                                    child: _failed
                                        ? _failure(context)
                                        : _slow
                                        ? Padding(
                                            padding: const EdgeInsets.only(
                                              top: 24,
                                            ),
                                            child: Text(
                                              'This is taking longer than usual…',
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 14,
                                                color: AppColors.bark
                                                    .withValues(alpha: 0.85),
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
                ?.copyWith(color: AppColors.bark),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _retry,
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.bark,
              side: const BorderSide(color: AppColors.bark),
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}
