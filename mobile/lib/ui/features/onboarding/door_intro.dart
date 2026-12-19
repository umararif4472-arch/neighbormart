import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/config.dart';

/// Umar's own NeighborMart cinematic intro, integrated into the
/// Flutter splash faithfully (source:
/// `NeighborMart_Cinematic_Intro.html`, his design — not a
/// redesign). A thin line of light grows on the dark stage,
/// splits open into an arched portal full of warm glow and
/// the camera zooms through it, then the serif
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
/// during the door animation (fully visible by ~2.0 s).
/// Umar, 2026-12-18 (demo v15 verdict): the final door
/// zoom-in + fade must go COMPLETE — the camera zooms fully
/// through the doorway until the light fills the whole
/// screen (never stopping part-way), the wordmark darkens
/// against the filling light so it stays readable under the
/// door, then door + wordmark fade together as one unit
/// into the app.
/// Choreography is authored on the signed-out 3000 ms timeline;
/// signed-in compresses the same fractions to 0.55x (1650 ms).
/// Exit fade: 450 ms (~3.45 s / ~2.1 s totals, web v17). The real destination is mounted beneath
/// from frame 0, unscaled, input-blocked and HIDDEN while the
/// splash plays (no skeleton/ghost sheet sliding under it),
/// crossfading in as door + wordmark fade together. Tap skips straight to the fade.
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

  /// The choreography is authored on this timeline (the HTML
  /// delays/durations in ms). Signed-in runs the same fractions
  /// in 0.55x the time.
  static const _timelineMs = 3000;

  int get _holdMs => widget.signedIn ? 1650 : _timelineMs;
  int get _exitMs => 450;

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

  /// Position on the authored 3000 ms timeline, whatever the
  /// wall-clock compression. Reduced motion parks the
  /// controller at 1, i.e. the static end state.
  double get _tMs => _enter.value * _timelineMs;

  /// Eased progress of one motion authored as [startMs]..[endMs]
  /// on the 3000 ms timeline.
  double _seg(double startMs, double endMs, [Curve curve = _ease]) {
    final raw = ((_tMs - startMs) / (endMs - startMs)).clamp(0.0, 1.0);
    return curve.transform(raw);
  }

  /// Complete zoom-through progress (2.3–3.0 s): the camera
  /// pushes through the doorway until the light fills the
  /// screen. Suppressed for reduced motion and behind the
  /// retry overlay, where the settled door is shown instead.
  double get _zoomRaw {
    if (_reduceMotion || _failed) return 0;
    return ((_tMs - 2350) / 650).clamp(0.0, 1.0);
  }

  /// Power-curve zoom: fills the screen well before the end
  /// (no bottom edge band mid-zoom), still accelerating
  /// through the doorway to the complete fill.
  double get _zoomScale => 1 + 5.5 * math.pow(_zoomRaw, 2.2);

  /// How far the doorway light has filled the screen — drives
  /// the cream bloom, the wordmark darkening against it, and
  /// the outline/floor-glow handing over to the fill.
  // Keyed to raw zoom time, not eased progress: the portal
  // already covers the screen mid-zoom, so the light fill
  // and wordmark darkening must keep pace with it.
  double get _lightFill => ((_zoomRaw - 0.1) / 0.65).clamp(0.0, 1.0);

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
            // Hidden until exit (web v17): destination animations
            // finish unseen, no ghost sheet; crossfades in synced
            // with the door + wordmark fade.
            Opacity(
              opacity: _fade.value.clamp(0.0, 1.0),
              child: RepaintBoundary(
                child: AbsorbPointer(absorbing: true, child: widget.child),
              ),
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
                          _lightFillOverlay(),
                          // Door above, wordmark UNDER it
                          // (Umar, 2026-12-18). The whole stage
                          // is one Opacity unit, so door +
                          // wordmark fade together into the app.
                          Align(
                            alignment: const Alignment(0, 0.16),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 360,
                                    height: 396,
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        _floorGlow(),
                                        _arches(),
                                        _portal(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 26),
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

  /// Cream bloom that completes the zoom-through: as the
  /// portal scales past the screen edges this fills the
  /// corners, so the final frame is doorway light edge to
  /// edge before door + wordmark fade together into the app.
  Widget _lightFillOverlay() {
    final t = _lightFill;
    if (t <= 0) return const SizedBox.shrink();
    return Positioned.fill(
      child: IgnorePointer(
        child: Opacity(
          opacity: math.min(1.0, math.pow(t, 1.5) * 1.15),
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -0.1),
                radius: 1.15,
                colors: [
                  Color(0xFFFFF8E6),
                  Color(0xFFFFF3D6),
                  Color(0xFFFFE9C4),
                ],
                stops: [0, 0.55, 1],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Wordmark, rule, tag and lede — written UNDER the door
  /// (Umar, 2026-12-18), max-width 420, centred in the column
  /// beneath the portal. The parent FittedBox scales the
  /// whole door+wordmark unit down on small screens.
  Widget _content(BuildContext context) {
    // Completely hidden until the reveal starts — no letter
    // fragments/dashes peeking under the arches (v13 flaw).
    // Layout space is reserved so nothing jumps.
    return Opacity(
      opacity: _tMs < 1350 ? 0 : 1,
      child: ConstrainedBox(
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
      ),
    );
  }

  /// Warm light spilling onto the floor under the door —
  /// fills the lower composition and grounds the portal
  /// (v13 flaw: empty lower half).
  Widget _floorGlow() {
    final t = _seg(1650, 2300, Curves.ease);
    if (t <= 0) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      bottom: -34,
      child: IgnorePointer(
        child: Opacity(
          opacity: t * (1 - _lightFill),
          child: SizedBox(
            height: 120,
            child: CustomPaint(painter: _FloorGlowPainter()),
          ),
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
    // Whole-unit fade + gentle rise under the door — no
    // clipped letter fragments mid-reveal (v13/v14 flaw).
    final t = _seg(1450, 1950);
    return Semantics(
      label: kAppName,
      child: ExcludeSemantics(
        child: Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 16 * (1 - t)),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var k = 0; k < word.length; k++)
                    Text(
                      word[k],
                      style: TextStyle(
                        fontFamily: _serif,
                        fontFamilyFallback: _serifFallback,
                        fontSize: 48,
                        height: 1.1,
                        fontWeight: FontWeight.w400,
                        letterSpacing: 0.4,
                        // Darken against the filling doorway
                        // light so the name stays readable
                        // under the door until the joint fade.
                        color: Color.lerp(
                          k >= 8 ? _mart : _fg,
                          k >= 8
                              ? const Color(0xFFA44B2D)
                              : const Color(0xFF3A2218),
                          _lightFill,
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
      scaleX: _seg(1950, 2300),
      child: Container(
        width: 220,
        height: 1,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Colors.transparent,
              Color.lerp(_gold, const Color(0xFFA44B2D), _lightFill)!,
              Colors.transparent,
            ],
          ),
        ),
      ),
    );
  }

  /// `.tag`: 11px, letter-spacing .34em, gold, fades in from
  /// 1.9 s.
  Widget _tag() {
    return Opacity(
      opacity: _seg(2100, 2350, Curves.ease),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          'BORROW · RENT · BUY · SELL',
          maxLines: 1,
          style: TextStyle(
            fontFamily: 'Poppins',
            fontWeight: FontWeight.w600,
            fontSize: 11,
            letterSpacing: 11 * 0.34,
            color: Color.lerp(_gold, const Color(0xFF8A5A1E), _lightFill),
          ),
        ),
      ),
    );
  }

  /// `.lede`: italic Georgia 19px #d9c3b3, rises 10px from
  /// 2.0 s.
  Widget _lede() {
    final t = _seg(2200, 2500);
    return Opacity(
      opacity: t,
      child: Transform.translate(
        offset: Offset(0, 10 * (1 - t)),
        child: Text(
          kAppTagline,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: _serif,
            fontFamilyFallback: _serifFallback,
            fontStyle: FontStyle.italic,
            fontSize: 19,
            color: Color.lerp(_ledeColor, const Color(0xFF5E3A22), _lightFill),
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
    if (_tMs >= 1950) return const SizedBox.shrink();
    const cats = [
      ('🧰', 'ITEMS'),
      ('🚗', 'VEHICLES'),
      ('🏠', 'PROPERTIES'),
      ('🏟️', 'ARENAS'),
    ];
    final converge = _seg(1150, 1900, Curves.easeInOutCubic);
    // Labels/emoji fade out BEFORE the arches move, and the
    // arches shrink + fade as they merge — no overlapping text
    // pile-up at the centre (Umar phone video, 2026-12-18).
    final labelFade = 1 - _seg(1050, 1250, Curves.ease);
    final convergeFade = 1 - _seg(1550, 1850, Curves.ease);
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0, 0.35),
        child: SizedBox(
          width: 360,
          height: 190,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (var i = 0; i < cats.length; i++)
                Positioned(
                  left:
                      180 -
                      38 +
                      (i - 1.5) * 88 * (1 - 0.94 * converge * converge),
                  top: 0,
                  child: Opacity(
                    opacity: (_seg(50 + i * 120, 650 + i * 120) * convergeFade)
                        .clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset(
                        0,
                        38 * (1 - _seg(50 + i * 120, 650 + i * 120)) -
                            26 * math.sin(converge * math.pi),
                      ),
                      child: Transform.scale(
                        scale: 1 - 0.62 * converge,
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
                                  // Even vertical glow — no radial
                                  // hotspot/dot under the icon
                                  // (Umar v14 flaw, 2026-12-18).
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      const Color(0xFF7D3820).withValues(
                                        alpha:
                                            0.85 *
                                            _seg(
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
                                      const Color(0xFFFFE3B0).withValues(
                                        alpha: _seg(
                                          350 + i * 120,
                                          950 + i * 120,
                                          Curves.ease,
                                        ),
                                      ),
                                    ],
                                    stops: const [0, 0.55, 1],
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Opacity(
                                  opacity: labelFade.clamp(0.0, 1.0),
                                  child: SizedBox(
                                    width: 40,
                                    height: 40,
                                    child: Center(
                                      child: Text(
                                        cats[i].$1,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontSize: 26,
                                          height: 1,
                                          fontFamilyFallback: [
                                            'Noto Color Emoji',
                                          ],
                                        ),
                                      ),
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
                                child: SizedBox(
                                  height: 14,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      cats[i].$2,
                                      maxLines: 1,
                                      style: const TextStyle(
                                        fontFamily: 'Poppins',
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 1.2,
                                        color: _gold,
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
  /// (1.55–2.15 s) over the warm radial glow,
  /// the gold outline fades in
  /// (1.85–2.25 s), then the camera zooms COMPLETELY through
  /// the doorway (2.35–3.0 s, scale 1→6.5, accelerating) until
  /// the light fills the screen — never stopping part-way
  /// (Umar, demo v15 verdict). Opacity is HELD through the
  /// zoom; door + wordmark under it fade together as one
  /// unit in the whole-splash exit fade into the app.
  Widget _portal() {
    // Hidden while the category arches open the story; the
    // line of light appears as they converge (1.35 s).
    // No end cutoff: the door stays through the exit fade so
    // it fades together with the wordmark under it.
    if (_tMs < 1600) return const SizedBox.shrink();
    final zoomScale = _zoomScale;
    // Opacity held at 1 through the zoom: door + wordmark
    // fade together in the exit fade, never separately.
    const portalOpacity = 1.0;
    // Web v17: portal opens by scaleX (transform only) to a
    // WIDE arch — clip sliver could stall as a narrow pillar.
    final open = 0.02 + 0.98 * _seg(1650, 2150);
    final lineGrow = _seg(1650, 2000);
    final lineOpacity = 1 - _seg(1880, 2040, Curves.ease);
    final outlineOpacity =
        _seg(1950, 2300, Curves.ease) * (1 - _seg(2415, 2665, Curves.ease));

    return IgnorePointer(
      child: Center(
        child: Opacity(
          opacity: portalOpacity,
          child: Transform.scale(
            // Camera through the doorway, complete: anchored
            // at the door's base so it grows upward past
            // every screen edge while the wordmark under it
            // stays clear, darkening against the light fill
            // (bloom overlay) until the joint fade.
            alignment: Alignment.bottomCenter,
            scale: zoomScale,
            child: RepaintBoundary(
              child: SizedBox(
                width: 232,
                height: 380,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // `.in`: the glowing arch interior, clipped
                    // open from the centre line.
                    Positioned.fill(
                      child: Transform.scale(
                        scaleX: open,
                        child: ClipRRect(
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(112),
                            topRight: Radius.circular(112),
                            bottomLeft: Radius.circular(4),
                            bottomRight: Radius.circular(4),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              // Layered interior: cream core,
                              // amber mid, dark rim, inner arch
                              // shadow — not a flat orange fill
                              // (v13 flaw).
                              CustomPaint(
                                painter: _PortalInteriorPainter(_lightFill),
                              ),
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
                      child: Transform.scale(
                        scaleX: open,
                        child: Opacity(
                          opacity: outlineOpacity,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(color: _gold),
                              borderRadius: const BorderRadius.only(
                                topLeft: Radius.circular(119),
                                topRight: Radius.circular(119),
                                bottomLeft: Radius.circular(8),
                                bottomRight: Radius.circular(8),
                              ),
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
                                  height: 380,
                                  child: CustomPaint(
                                    painter: _LineGlowPainter(),
                                  ),
                                ),
                                Container(
                                  width: 2,
                                  height: 380,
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

/// Rich portal interior painted in layers: deep rim,
/// amber mid-tones, bright cream core low in the doorway,
/// soft vertical light rays and an inner arch shadow so
/// the open door reads as depth, not a flat orange shape.
class _PortalInteriorPainter extends CustomPainter {
  /// 0 = settled doorway, 1 = zoomed fully through: the
  /// interior brightens to cream light filling the screen.
  final double lightFill;

  const _PortalInteriorPainter(this.lightFill);

  Color _lit(Color c, Color cream) => Color.lerp(c, cream, lightFill)!;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // Base: dark rim -> amber -> warm mid, brightening to
    // cream as the camera passes through.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.55),
          radius: 1.25,
          colors: [
            _lit(const Color(0xFFF2A257), const Color(0xFFFFF3D6)),
            _lit(const Color(0xFFC96A34), const Color(0xFFFFE3B0)),
            _lit(const Color(0xFF7D3820), const Color(0xFFF7C489)),
            _lit(const Color(0xFF3A1C0E), const Color(0xFFF2A257)),
          ],
          stops: const [0, 0.45, 0.78, 1],
        ).createShader(rect),
    );
    // Cream core, low and centred — the light source.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.82),
          radius: 0.85,
          colors: [
            const Color(0xFFFFF8E6),
            const Color(0xFFFFE3B0).withValues(alpha: 0.85),
            const Color(0xFFF7C489).withValues(alpha: 0),
          ],
          stops: const [0, 0.38, 1],
        ).createShader(rect),
    );
    // Soft vertical rays fanning from the core.
    final rayPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          const Color(0xFFFFE9C4).withValues(alpha: 0.10),
          const Color(0xFFFFE9C4).withValues(alpha: 0),
        ],
      ).createShader(rect);
    for (final fx in [0.30, 0.44, 0.56, 0.70]) {
      final x = size.width * fx;
      final path = Path()
        ..moveTo(size.width / 2, size.height)
        ..lineTo(x - 13, 0)
        ..lineTo(x + 13, 0)
        ..close();
      canvas.drawPath(path, rayPaint);
    }
    // Inner arch shadow: dark strokes just inside the rim.
    for (final (inset, alpha, width) in [
      (2.0, 0.20, 5.0),
      (7.0, 0.14, 7.0),
      (13.0, 0.09, 9.0),
      (21.0, 0.05, 12.0),
      (31.0, 0.025, 16.0),
    ]) {
      final r = Rect.fromLTWH(
        inset,
        inset,
        size.width - inset * 2,
        size.height - inset,
      );
      final path = Path()
        ..moveTo(r.left, r.bottom)
        ..lineTo(r.left, r.top + r.width / 2)
        ..arcTo(
          Rect.fromLTWH(r.left, r.top, r.width, r.width),
          math.pi,
          math.pi,
          false,
        )
        ..lineTo(r.right, r.bottom);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = const Color(0xFF2A1208)
              .withValues(alpha: alpha * (1 - lightFill)),
      );
    }
    // Soft threshold glow — radial ellipse, no hard band.
    final threshold = Rect.fromLTWH(
      -size.width * 0.2,
      size.height * 0.72,
      size.width * 1.4,
      size.height * 0.42,
    );
    canvas.drawOval(
      threshold,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFFF6E0).withValues(alpha: 0.75),
            const Color(0xFFFFE3B0).withValues(alpha: 0.25),
            const Color(0xFFFFE3B0).withValues(alpha: 0),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(threshold),
    );
    // Gentle glow high in the arch so the top is not flat.
    final topGlow = Rect.fromLTWH(
      size.width * 0.08,
      -size.height * 0.18,
      size.width * 0.84,
      size.height * 0.55,
    );
    canvas.drawOval(
      topGlow,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFFFD9A0).withValues(alpha: 0.35),
            const Color(0xFFFFD9A0).withValues(alpha: 0),
          ],
        ).createShader(topGlow),
    );
  }

  @override
  bool shouldRepaint(_PortalInteriorPainter old) => old.lightFill != lightFill;
}

/// Elliptical warm spill on the floor beneath the door.
class _FloorGlowPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawOval(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFFF2A257).withValues(alpha: 0.50),
            const Color(0xFFF2A257).withValues(alpha: 0.18),
            const Color(0xFFF2A257).withValues(alpha: 0),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_FloorGlowPainter old) => false;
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
