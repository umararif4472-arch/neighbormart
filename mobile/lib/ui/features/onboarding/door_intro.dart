import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/config.dart';

/// Umar's own NeighborMart cinematic intro, integrated into the
/// Flutter splash faithfully (source:
/// `NeighborMart_Cinematic_Intro.html`, his design — not a
/// redesign). A thin line of light grows on the dark stage,
/// splits open into an arched portal full of warm glow and
/// drifting dust, the camera zooms through it, then the serif
/// wordmark rises letter by letter, a gold rule draws out, the
/// tag and lede fade in, and four arched category cards rise.
///
/// Choreography is authored on the signed-out 5600 ms timeline
/// (the HTML timings in ms); signed-in compresses the same
/// fractions to 0.55x (3080 ms). Exit fade: 400 ms signed out,
/// 350 ms signed in. The real destination is mounted beneath
/// from frame 0, unscaled and input-blocked, and revealed by
/// the whole-splash fade. Tap skips straight to the fade. Slow
/// loads hold the settled end state (8 s note); a bootstrap
/// failure jumps to the end state and offers a retry. Reduced
/// motion: static end state, plain cross-fade. Cold start
/// only: this lives at the root gate and is removed the moment
/// it completes.
///
/// Performance adaptations only (visuals/text/timing kept):
/// transform/opacity/clip animation, RepaintBoundary layers,
/// no blur or grain blend (the HTML film grain and the line's
/// box-shadow glow become a painted gradient glow), and the
/// card cursor-spotlight hover is dropped (no cursor on a
/// splash). No Replay button — this is a splash, not a demo.
class DoorIntro extends StatefulWidget {
  /// Runs the app's real bootstrap. Called on mount and again if
  /// the user taps Retry after a failure.
  final Future<void> Function() bootstrap;

  /// Whether a session already exists — selects the compressed
  /// 0.55x version of the sequence.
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

// His palette, lifted verbatim from the HTML custom properties
// and inline colours.
const _bg = Color(0xFF140D0A);
const _stageTop = Color(0xFF2B1A12);
const _fg = Color(0xFFF5E9E0);
const _gold = Color(0xFFE8C48A);
const _mart = Color(0xFFE08A62);
const _ledeColor = Color(0xFFD9C3B3);
const _cardSub = Color(0xFFB49B8D);
const _serif = 'Georgia';
const _serifFallback = ['Times New Roman', 'serif'];

class _DoorIntroState extends State<DoorIntro> with TickerProviderStateMixin {
  /// His `--e` easing: cubic-bezier(.22, 1, .36, 1).
  static const _ease = Cubic(0.22, 1, 0.36, 1);

  /// Camera-zoom easing: cubic-bezier(.7, 0, .84, 0).
  static const _zoomEase = Cubic(0.7, 0, 0.84, 0);

  /// The choreography is authored on this timeline (the HTML
  /// delays/durations in ms). Signed-in runs the same fractions
  /// in 0.55x the time.
  static const _timelineMs = 5600;

  int get _holdMs => widget.signedIn ? 3080 : _timelineMs;
  int get _exitMs => widget.signedIn ? 350 : 400;

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _holdMs),
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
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

  /// Position on the authored 5600 ms timeline, whatever the
  /// wall-clock compression. Reduced motion parks the
  /// controller at 1, i.e. the static end state.
  double get _tMs => _enter.value * _timelineMs;

  /// Eased progress of one motion authored as [startMs]..[endMs]
  /// on the 5600 ms timeline.
  double _seg(double startMs, double endMs, [Curve curve = _ease]) {
    final raw = ((_tMs - startMs) / (endMs - startMs)).clamp(0.0, 1.0);
    return curve.transform(raw);
  }

  @override
  void initState() {
    super.initState();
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
      // Static version: park the choreography at its end state.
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
          // Show the settled composition behind the retry, not a
          // half-open portal frozen mid-choreography.
          _enter.value = 1;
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

  /// Tap anywhere: skip straight to the fade from the current
  /// frame. If the bootstrap is still running, the choreography
  /// settles to its end state and the fade fires the moment the
  /// bootstrap lands.
  void _skip() {
    if (_fading || _completed || _failed) return;
    setState(() => _skipped = true);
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
    // The composition is already at its end state; don't make
    // the user sit out the rest of the hold after a retry.
    _holdTimer?.cancel();
    _holdTimer = null;
    _runBootstrap();
  }

  @override
  Widget build(BuildContext context) {
    if (_completed) return widget.child;
    return AnimatedBuilder(
      animation: Listenable.merge([_enter, _fade]),
      builder: (context, _) {
        final splashOpacity = (1 - _fade.value).clamp(0.0, 1.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            // The live destination, unscaled beneath the splash,
            // input-blocked until the intro fully completes.
            RepaintBoundary(
              child: AbsorbPointer(absorbing: true, child: widget.child),
            ),
            Opacity(
              opacity: splashOpacity,
              child: RepaintBoundary(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _skip,
                  child: DecoratedBox(
                    // radial-gradient(ellipse at 50% 0%, #2b1a12,
                    // #140d0a 70%)
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0, -1),
                        radius: 1.4,
                        colors: [_stageTop, _bg],
                        stops: [0, 0.7],
                      ),
                    ),
                    child: DefaultTextStyle.merge(
                      style: const TextStyle(decoration: TextDecoration.none),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _content(context),
                          _portal(),
                          if (_failed || _slow) _statusOverlay(context),
                        ],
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

  /// Wordmark, rule, tag, lede and the four arched cards —
  /// `.content` (max-width 420) centred on the stage, scrollable
  /// so small screens and large text never overflow.
  Widget _content(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 680;
          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: compact ? 24 : 40,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _wordmark(),
                        SizedBox(height: compact ? 4 : 6),
                        _rule(),
                        const SizedBox(height: 14),
                        _tag(),
                        const SizedBox(height: 14),
                        _lede(),
                        SizedBox(height: compact ? 20 : 30),
                        _cardGrid(compact),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// `.word`: Georgia 42px, letters rise from translateY(115%)
  /// inside an overflow-hidden mask, staggered 50 ms from
  /// 3.1 s; "Mart" in #e08a62.
  Widget _wordmark() {
    const word = 'NeighborMart';
    return Semantics(
      label: kAppName,
      child: ExcludeSemantics(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: ClipRect(
            child: Padding(
              // .word padding: 2px 0 8px — room for the "g"
              // descender inside the mask.
              padding: const EdgeInsets.only(top: 2, bottom: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var k = 0; k < word.length; k++)
                    FractionalTranslation(
                      translation: Offset(
                        0,
                        1.15 * (1 - _seg(3100 + k * 50, 4100 + k * 50)),
                      ),
                      child: Text(
                        word[k],
                        style: TextStyle(
                          fontFamily: _serif,
                          fontFamilyFallback: _serifFallback,
                          fontSize: 42,
                          height: 1.1,
                          color: k >= 8 ? _mart : _fg,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// `.rule`: 1px gold gradient line drawing out to 220px from
  /// 3.7 s (scaleX instead of width — transform only).
  Widget _rule() {
    return Transform.scale(
      scaleX: _seg(3700, 5000),
      child: Container(
        width: 220,
        height: 1,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Colors.transparent, _gold, Colors.transparent],
          ),
        ),
      ),
    );
  }

  /// `.tag`: 11px, letter-spacing .34em, gold, fades in from
  /// 3.9 s.
  Widget _tag() {
    return Opacity(
      opacity: _seg(3900, 4900, Curves.ease),
      child: const FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          'BORROW · RENT · BUY · SELL',
          maxLines: 1,
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 11 * 0.34,
            color: _gold,
          ),
        ),
      ),
    );
  }

  /// `.lede`: italic Georgia 19px #d9c3b3, rises 10px from
  /// 4.1 s.
  Widget _lede() {
    final t = _seg(4100, 5100);
    return Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, 10 * (1 - t)),
        child: const Text(
          kAppTagline,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: _serif,
            fontFamilyFallback: _serifFallback,
            fontStyle: FontStyle.italic,
            fontSize: 19,
            color: _ledeColor,
          ),
        ),
      ),
    );
  }

  /// `.grid`: two columns, 14px gap, cards rising 46px
  /// staggered 140 ms from 4.2 s.
  Widget _cardGrid(bool compact) {
    const cards = [
      ('01', '🧰', 'Items & Tools', 'Borrow, rent, buy'),
      ('02', '🚗', 'Vehicles', 'Cars and bikes'),
      ('03', '🏠', 'Properties', 'Rent or buy homes'),
      ('04', '🏟️', 'Arenas', 'Grounds and halls'),
    ];
    Widget cell(int i) {
      final t = _seg(4200 + i * 140, 5200 + i * 140);
      return Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 46 * (1 - t)),
          child: _card(cards[i], compact),
        ),
      );
    }

    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cell(0)),
            const SizedBox(width: 14),
            Expanded(child: cell(1)),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cell(2)),
            const SizedBox(width: 14),
            Expanded(child: cell(3)),
          ],
        ),
      ],
    );
  }

  /// `.card`: arched (radius 96 top / 14 bottom), gold border
  /// rgba(232,196,138,.28), faint white gradient wash.
  Widget _card((String, String, String, String) card, bool compact) {
    final (number, emoji, title, sub) = card;
    return Container(
      padding: EdgeInsets.fromLTRB(
        10,
        compact ? 26 : 38,
        10,
        compact ? 16 : 20,
      ),
      decoration: BoxDecoration(
        border: Border.all(color: _gold.withValues(alpha: 0.28)),
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(96),
          topRight: Radius.circular(96),
          bottomLeft: Radius.circular(14),
          bottomRight: Radius.circular(14),
        ),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.07),
            Colors.white.withValues(alpha: 0.015),
          ],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            number,
            style: const TextStyle(
              fontSize: 10,
              letterSpacing: 10 * 0.3,
              color: _gold,
            ),
          ),
          const SizedBox(height: 8),
          Text(emoji, style: const TextStyle(fontSize: 30, height: 1.2)),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              title,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: _serif,
                fontFamilyFallback: _serifFallback,
                fontSize: 17,
                color: _fg,
              ),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              sub,
              maxLines: 1,
              style: const TextStyle(fontSize: 11, color: _cardSub),
            ),
          ),
        ],
      ),
    );
  }

  /// `.portal`: 200x290 centred arch. The line of light grows
  /// (0.1–1.0 s), the arch clip opens from a centre sliver
  /// (0.9–2.2 s) over the warm radial glow with 16 dust motes
  /// drifting up, the gold outline fades in (1.4–2.2 s), then
  /// the camera zooms scale 1→10 fading out (2.3–3.5 s).
  Widget _portal() {
    if (_tMs >= 3500) return const SizedBox.shrink();
    final zoomRaw = ((_tMs - 2300) / 1200).clamp(0.0, 1.0);
    final zoom = _zoomEase.transform(zoomRaw);
    // zoom keyframes: opacity holds to 75%, then fades to 0.
    final portalOpacity = zoomRaw <= 0.75 ? 1.0 : 1 - (zoomRaw - 0.75) / 0.25;
    final open = _seg(900, 2200);
    // clip-path inset(0 49.6% 0 49.6%) -> inset(0 0 0 0)
    final halfWidth = 0.004 + 0.496 * open;
    final lineGrow = _seg(100, 1000);
    final lineOpacity = 1 - _seg(1300, 1700, Curves.ease);
    final outlineOpacity = _seg(1400, 2200, Curves.ease);

    return IgnorePointer(
      child: Center(
        child: Opacity(
          opacity: portalOpacity,
          child: Transform.scale(
            scale: 1 + 9 * zoom,
            child: RepaintBoundary(
              child: SizedBox(
                width: 200,
                height: 290,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // `.in`: the glowing arch interior, clipped
                    // open from the centre line.
                    Positioned.fill(
                      child: ClipRect(
                        clipper: _CentreSliverClipper(halfWidth),
                        child: ClipRRect(
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(100),
                            topRight: Radius.circular(100),
                            bottomLeft: Radius.circular(4),
                            bottomRight: Radius.circular(4),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              const DecoratedBox(
                                decoration: BoxDecoration(
                                  // radial-gradient(ellipse at 50%
                                  // 90%, #fff1d6, #f2a257 45%,
                                  // #7d3820 90%)
                                  gradient: RadialGradient(
                                    center: Alignment(0, 0.8),
                                    radius: 0.95,
                                    colors: [
                                      Color(0xFFFFF1D6),
                                      Color(0xFFF2A257),
                                      Color(0xFF7D3820),
                                    ],
                                    stops: [0, 0.45, 0.9],
                                  ),
                                ),
                              ),
                              for (final mote in _motes) _dustMote(mote),
                            ],
                          ),
                        ),
                      ),
                    ),
                    // `.ol`: gold outline 7px outside the arch.
                    Positioned(
                      left: -7,
                      top: -7,
                      right: -7,
                      bottom: -7,
                      child: Opacity(
                        opacity: outlineOpacity,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: _gold),
                            borderRadius: const BorderRadius.only(
                              topLeft: Radius.circular(107),
                              topRight: Radius.circular(107),
                              bottomLeft: Radius.circular(8),
                              bottomRight: Radius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // `.line`: 2px #ffe9c4 core with a painted
                    // glow (the HTML box-shadow, minus the blur).
                    if (lineOpacity > 0)
                      Positioned.fill(
                        child: Opacity(
                          opacity: lineOpacity,
                          child: Transform.scale(
                            scaleY: lineGrow,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                SizedBox(
                                  width: 44,
                                  height: 290,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [
                                          const Color(0xFFFFBE6E)
                                              .withValues(alpha: 0),
                                          const Color(0xFFFFBE6E)
                                              .withValues(alpha: 0.5),
                                          const Color(0xFFFFBE6E)
                                              .withValues(alpha: 0),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Container(
                                  width: 2,
                                  height: 290,
                                  color: const Color(0xFFFFE9C4),
                                ),
                              ],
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
      ),
    );
  }

  /// One `.d` dust mote: 3px #fff3d6 dot drifting up 240px
  /// over 2.6 s, opacity peaking at 20%, looping with its own
  /// delay and sideways drift (deterministic stand-ins for the
  /// HTML's Math.random values).
  Widget _dustMote(_Mote mote) {
    final local = _tMs - mote.delayMs;
    if (local < 0) return const SizedBox.shrink();
    final phase = (local % 2600) / 2600;
    final opacity = phase < 0.2 ? 0.9 * (phase / 0.2) : 0.9 * (1 - phase) / 0.8;
    return Positioned(
      left: mote.leftFraction * 200,
      bottom: -6,
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(mote.driftX * phase, -240 * phase),
          child: Container(
            width: 3,
            height: 3,
            decoration: const BoxDecoration(
              color: Color(0xFFFFF3D6),
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
    );
  }

  /// Slow-load note / bootstrap failure, light on the dark
  /// stage, overlaid at the bottom so the composition never
  /// shifts. The retry button keeps his pill outline style.
  Widget _statusOverlay(BuildContext context) {
    return Positioned(
      left: 24,
      right: 24,
      bottom: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 28),
          child: _failed
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      "Something didn't load. Check your connection and try again.",
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: _fg),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: _retry,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _gold,
                        side: BorderSide(color: _gold.withValues(alpha: 0.5)),
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 26,
                          vertical: 11,
                        ),
                        textStyle: const TextStyle(
                          fontSize: 12,
                          letterSpacing: 12 * 0.24,
                        ),
                      ),
                      child: const Text('Retry'),
                    ),
                  ],
                )
              : const Text(
                  'This is taking longer than usual…',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: _ledeColor),
                ),
        ),
      ),
    );
  }
}

/// Clips to a centre vertical sliver of half-width [halfWidth]
/// (fraction of the full width) — the arch opening.
class _CentreSliverClipper extends CustomClipper<Rect> {
  final double halfWidth;

  const _CentreSliverClipper(this.halfWidth);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(
    size.width * (0.5 - halfWidth),
    0,
    size.width * halfWidth * 2,
    size.height,
  );

  @override
  bool shouldReclip(_CentreSliverClipper old) => old.halfWidth != halfWidth;
}

class _Mote {
  final double leftFraction;
  final double delayMs;
  final double driftX;

  const _Mote(this.leftFraction, this.delayMs, this.driftX);
}

/// The 16 dust motes: left 8–92%, delay 0–2.4 s, drift ±25px,
/// seeded once so every launch matches the same sky.
final _motes = () {
  final random = math.Random(42);
  return List.generate(
    16,
    (_) => _Mote(
      0.08 + random.nextDouble() * 0.84,
      random.nextDouble() * 2400,
      random.nextDouble() * 50 - 25,
    ),
  );
}();
