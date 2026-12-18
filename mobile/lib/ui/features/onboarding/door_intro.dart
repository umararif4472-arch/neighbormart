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
/// wordmark rises letter by letter, a gold rule draws out, and
/// the tag and lede fade in.
///
/// Umar, 2026-12-18: the four category cards dumped AFTER the
/// door made no sense — instead they now START the story: four
/// small arched category doors rise and glow first, then
/// converge into the one main doorway, which opens and zooms
/// through to the wordmark. One integrated sequence.
///
/// Umar, 2026-12-18, exact choreography: "NeighborMart must
/// write under door animation and when door fade and app or
/// website open than NeighborMart also fade with that" — the
/// wordmark sits UNDER the door, letters rise from ~1.2 s
/// during the door animation (fully visible by ~2.0 s), the
/// door zooms gently with opacity held, then door + wordmark
/// fade together as one unit into the app.
/// Choreography is authored on the signed-out 2650 ms timeline;
/// signed-in compresses the same fractions to 0.55x (1458 ms).
/// Exit fade: 350 ms signed out, 300 ms signed in (~3.0 s /
/// ~1.76 s totals). The real destination is mounted beneath
/// from frame 0, unscaled and input-blocked, and revealed by
/// the whole-splash fade. Tap skips straight to the fade.
/// HARD CAP (Umar, 2026-12-18, "It's stuck"): the fade fires
/// at the hold deadline REGARDLESS of bootstrap/auth/data —
/// a slow load never holds the settled splash; door +
/// wordmark fade together into the destination beneath. A
/// bootstrap failure shows retry until the cap, then fades.
/// Reduced
/// motion: static end state, plain cross-fade. Cold start
/// only: this lives at the root gate and is removed the moment
/// it completes.
///
/// Performance adaptations only (visuals/text/timing kept):
/// transform/opacity/clip animation, RepaintBoundary layers,
/// no blur or grain blend (the HTML film grain and the line's
/// box-shadow glow become a painted gradient glow), and the
/// No Replay button — this is a splash, not a demo.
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
  static const _timelineMs = 2650;

  int get _holdMs => widget.signedIn ? 1458 : _timelineMs;
  int get _exitMs => widget.signedIn ? 300 : 350;

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _holdMs),
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );

  bool _failed = false;
  bool _fading = false;
  bool _skipped = false;
  bool _completed = false;
  bool _reduceMotion = false;
  bool? _lastReduceMotion;
  Timer? _holdTimer;

  /// Position on the authored 2650 ms timeline, whatever the
  /// wall-clock compression. Reduced motion parks the
  /// controller at 1, i.e. the static end state.
  double get _tMs => _enter.value * _timelineMs;

  /// Eased progress of one motion authored as [startMs]..[endMs]
  /// on the 2650 ms timeline.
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
    // Start the timeline only once the first frame is actually
    // presented. Starting in initState let engine warm-up /
    // shader compile / destination build eat the whole
    // four-arches opening on device (Umar v12 video,
    // 2026-12-18: arches never seen, splash opened on the
    // light line). Bootstrap likewise waits for frame 1 so it
    // cannot jank the arches' rise.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _completed) return;
      _runBootstrap();
      if (_reduceMotion) {
        _enter.value = 1;
        _maybeFade();
        return;
      }
      _holdTimer = Timer(Duration(milliseconds: _holdMs), _maybeFade);
      _enter.forward();
    });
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
    _enter.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _runBootstrap() {
    Future<void>.sync(widget.bootstrap)
        .then((_) {
          // Readiness no longer gates the fade (hard cap);
          // nothing to do — the cap timer owns the exit.
        })
        .catchError((Object _) {
          if (!mounted || _completed || _fading) return;
          setState(() => _failed = true);
          // Show the settled composition behind the retry, not a
          // half-open portal frozen mid-choreography. The cap
          // timer still fades on schedule if retry isn't tapped.
          _enter.value = 1;
        });
  }

  /// HARD CAP: the splash fades when the hold deadline passes
  /// — bootstrap ready, still loading, or failed, it never
  /// waits. A skip or reduced motion fades immediately.
  void _maybeFade() {
    if (!mounted || _completed || _fading) return;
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
  /// frame, bootstrap running or not.
  void _skip() {
    if (_fading || _completed) return;
    setState(() => _skipped = true);
    _holdTimer?.cancel();
    _holdTimer = null;
    _maybeFade();
  }

  void _retry() {
    setState(() => _failed = false);
    // Fresh hard cap from the retry tap: success fades at the
    // cap, a second failure fades at the cap too — never stuck.
    _holdTimer?.cancel();
    _holdTimer = Timer(Duration(milliseconds: _holdMs), _maybeFade);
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
                          // Door above, wordmark UNDER it
                          // (Umar, 2026-12-18). The whole stage
                          // is one Opacity unit, so door +
                          // wordmark fade together into the app.
                          Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 340,
                                    height: 290,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [_arches(), _portal()],
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  _content(context),
                                ],
                              ),
                            ),
                          ),
                          if (_failed) _statusOverlay(context),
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

  /// Wordmark, rule, tag and lede — written UNDER the door
  /// (Umar, 2026-12-18), max-width 420, centred in the column
  /// beneath the portal. The parent FittedBox scales the
  /// whole door+wordmark unit down on small screens.
  Widget _content(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _wordmark(),
            const SizedBox(height: 6),
            _rule(),
            const SizedBox(height: 14),
            _tag(),
            const SizedBox(height: 14),
            _lede(),
          ],
        ),
      ),
    );
  }

  /// `.word`: Georgia 42px, letters rise from translateY(115%)
  /// inside an overflow-hidden mask, staggered 30 ms from
  /// 1.2 s — WHILE the arches converge / light line grows,
  /// fully visible by ~2.0 s, before the portal zoom
  /// (Umar, 2026-12-18). "Mart" in #e08a62.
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
                        1.0 * (1 - _seg(1200 + k * 20, 1580 + k * 20)),
                      ),
                      child: Text(
                        word[k],
                        style: TextStyle(
                          fontFamily: _serif,
                          fontFamilyFallback: _serifFallback,
                          fontSize: 42,
                          height: 1.1,
                          fontWeight: FontWeight.w400,
                          letterSpacing: 0.4,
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
  /// 1.75 s, as the portal opens (scaleX — transform only).
  Widget _rule() {
    return Transform.scale(
      scaleX: _seg(1750, 2150),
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
  /// 1.9 s.
  Widget _tag() {
    return Opacity(
      opacity: _seg(1900, 2200, Curves.ease),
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
  /// 2.0 s.
  Widget _lede() {
    final t = _seg(2000, 2300);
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

  /// The four sections as small arched doors that START the
  /// story (Umar, 2026-12-18): they rise and glow in a row
  /// (0.05–1.05 s), then converge into the centre doorway
  /// (1.05–1.6 s) WHILE the wordmark letters rise over them,
  /// fading as the main portal's line of light takes over.
  /// Transform/opacity only.
  Widget _arches() {
    if (_tMs >= 1600) return const SizedBox.shrink();
    const cats = [
      ('🧰', 'ITEMS'),
      ('🚗', 'VEHICLES'),
      ('🏠', 'PROPERTIES'),
      ('🏟️', 'ARENAS'),
    ];
    final converge = _seg(1050, 1600);
    // Labels/emoji fade out BEFORE the arches move, and the
    // arches shrink + fade as they merge — no overlapping text
    // pile-up at the centre (Umar phone video, 2026-12-18).
    final labelFade = 1 - _seg(950, 1150, Curves.ease);
    final convergeFade = 1 - _seg(1200, 1550, Curves.ease);
    return IgnorePointer(
      child: Center(
        child: SizedBox(
          width: 340,
          height: 172,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < cats.length; i++)
                Positioned(
                  left: 170 - 38 + (i - 1.5) * 84 * (1 - converge),
                  top: 0,
                  child: Opacity(
                    opacity: (_seg(50 + i * 120, 600 + i * 120) * convergeFade)
                        .clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(
                        0,
                        38 * (1 - _seg(50 + i * 120, 600 + i * 120)),
                      ),
                      child: Transform.scale(
                        scale: 1 - 0.5 * converge,
                        child: SizedBox(
                          width: 76,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 76,
                                height: 116,
                                decoration: BoxDecoration(
                                  border: Border.all(
                                    color: _gold.withValues(alpha: 0.55),
                                  ),
                                  borderRadius: const BorderRadius.only(
                                    topLeft: Radius.circular(38),
                                    topRight: Radius.circular(38),
                                    bottomLeft: Radius.circular(6),
                                    bottomRight: Radius.circular(6),
                                  ),
                                  gradient: RadialGradient(
                                    center: const Alignment(0, 0.85),
                                    radius: 1.15,
                                    colors: [
                                      const Color(0xFFFFF1D6).withValues(
                                        alpha: _seg(
                                          350 + i * 120,
                                          950 + i * 120,
                                          Curves.ease,
                                        ),
                                      ),
                                      const Color(0xFFF2A257).withValues(
                                        alpha:
                                            0.9 *
                                            _seg(
                                              350 + i * 120,
                                              950 + i * 120,
                                              Curves.ease,
                                            ),
                                      ),
                                      const Color(0xFF7D3820).withValues(
                                        alpha:
                                            0.85 *
                                            _seg(
                                              350 + i * 120,
                                              950 + i * 120,
                                              Curves.ease,
                                            ),
                                      ),
                                    ],
                                    stops: const [0, 0.48, 0.92],
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Opacity(
                                  opacity: labelFade.clamp(0.0, 1.0),
                                  child: Text(
                                    cats[i].$1,
                                    style: const TextStyle(
                                      fontSize: 28,
                                      fontFamilyFallback: ['Noto Color Emoji'],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 10),
                              Opacity(
                                opacity:
                                    (_seg(
                                              300 + i * 120,
                                              750 + i * 120,
                                              Curves.ease,
                                            ) *
                                            labelFade)
                                        .clamp(0.0, 1.0),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    cats[i].$2,
                                    maxLines: 1,
                                    style: const TextStyle(
                                      fontSize: 9,
                                      letterSpacing: 1.44,
                                      color: _gold,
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
            ],
          ),
        ),
      ),
    );
  }

  /// `.portal`: 200x290 centred arch. The line of light grows
  /// (1.35–1.75 s, as the category arches converge and the
  /// wordmark rises), the arch clip opens from a centre sliver
  /// (1.55–2.15 s) over the warm radial glow with 16 dust
  /// motes drifting up, the gold outline fades in
  /// (1.85–2.25 s), then the door zooms gently scale 1→1.35
  /// (2.1–2.65 s) with opacity HELD — it never fades away
  /// alone; door + wordmark under it fade together as one
  /// unit in the whole-splash exit fade into the app.
  Widget _portal() {
    // Hidden while the category arches open the story; the
    // line of light appears as they converge (1.35 s).
    // No end cutoff: the door stays through the exit fade so
    // it fades together with the wordmark under it.
    if (_tMs < 1350) return const SizedBox.shrink();
    final zoomRaw = ((_tMs - 2100) / 550).clamp(0.0, 1.0);
    final zoom = _zoomEase.transform(zoomRaw);
    // Opacity held at 1 through the zoom: door + wordmark
    // fade together in the exit fade, never separately.
    const portalOpacity = 1.0;
    final open = _seg(1550, 2150);
    // clip-path inset(0 49.6% 0 49.6%) -> inset(0 0 0 0)
    final halfWidth = 0.004 + 0.496 * open;
    final lineGrow = _seg(1350, 1750);
    final lineOpacity = 1 - _seg(1900, 2150, Curves.ease);
    final outlineOpacity = _seg(1850, 2250, Curves.ease);

    return IgnorePointer(
      child: Center(
        child: Opacity(
          opacity: portalOpacity,
          child: Transform.scale(
            // Grow upward from the door's base so the zoom
            // never covers the wordmark written under it.
            alignment: Alignment.bottomCenter,
            scale: 1 + 0.35 * zoom,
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
                                    center: Alignment(0, 0.72),
                                    radius: 1.3,
                                    colors: [
                                      Color(0xFFFFF6E0),
                                      Color(0xFFF7C489),
                                      Color(0xFFE07F45),
                                      Color(0xFF6E3018),
                                    ],
                                    stops: [0, 0.32, 0.68, 1],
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
                                  width: 56,
                                  height: 290,
                                  child: CustomPaint(
                                    painter: _LineGlowPainter(),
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

  /// Bootstrap failure, light on the dark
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
          child: Column(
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
          ),
        ),
      ),
    );
  }
}

/// Soft glow around the 2px light line — the web
/// box-shadow (0 0 26px 7px rgba(255,190,110,.75)) painted
/// with radial falloff so it never reads as a hard-edged
/// orange pillar (Umar v12 video, 2026-12-18).
class _LineGlowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          const Color(0xFFFFBE6E).withValues(alpha: 0.55),
          const Color(0xFFFFBE6E).withValues(alpha: 0.18),
          const Color(0xFFFFBE6E).withValues(alpha: 0),
        ],
        stops: const [0, 0.45, 1],
      ).createShader(rect);
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(0.16, 1);
    canvas.translate(-size.width / 2, -size.height / 2);
    canvas.drawRect(
      Rect.fromLTWH(
        size.width / 2 - size.height / 2,
        0,
        size.height,
        size.height,
      ),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LineGlowPainter old) => false;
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
