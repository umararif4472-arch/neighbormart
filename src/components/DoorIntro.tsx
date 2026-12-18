import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useApp } from '@/context/AppContext'
import { APP_TAGLINE } from '@/config'

/**
 * NeighborMart Cinematic Intro — Umar's own design, integrated
 * faithfully from NeighborMart_Cinematic_Intro.html (uploaded
 * 2026-12-18): dark stage, a thin line of light splits open
 * into an arched doorway of warm glow, the camera zooms
 * through, and the serif wordmark is written under the door
 * with the gold rule and tagline.
 *
 * Umar, 2026-12-18: the four category cards dumped AFTER the
 * door made no sense — instead they now START the story: four
 * small arched category doors rise and glow first, then
 * converge into the one main doorway, which opens and zooms
 * through to the wordmark. One integrated sequence.
 *
 * Adaptations are integration/performance only: Replay button
 * removed (this is a splash), rule animates scaleX instead of
 * width, no film grain/dust, transform/opacity animation
 * (portal clip-path matches the Flutter centre-sliver clip),
 * and a subtle tap-to-skip hint is added.
 *
 * Umar, 2026-12-18, exact choreography: "NeighborMart must
 * write under door animation and when door fade and app or
 * website open than NeighborMart also fade with that" — the
 * wordmark sits UNDER the door and is written during the
 * door animation. Splash v16 (approved on Flutter,
 * mobile/.../door_intro.dart — same authored 3000ms timeline
 * here): four small arched category doors with their names
 * under them (no dots/dust) rise and glow, labels fade,
 * doors converge visibly to centre, the light line grows,
 * the main arched portal opens with rich layered glow, then
 * the camera zooms COMPLETELY through (scale ~6.5, power
 * curve) until cream light fills the whole screen, the
 * wordmark darkening against it, and door + wordmark fade
 * together as one unit into the app. Whole sequence ~3.3s
 * signed-out (~1.95s signed-in at 0.55x + 300ms fade).
 * Tap/click (or Enter/Space/Escape)
 * skips straight to the fade. HARD CAP (Umar, 2026-12-18,
 * "It's stuck"): the fade fires at the hold deadline
 * REGARDLESS of auth/data hydration — a slow load never
 * holds the settled splash; door + wordmark fade together
 * into whatever is beneath (skeleton / error screen).
 * prefers-reduced-motion: static end state, plain cross-fade.
 * Session flag `nm-door-seen`; `?nointro` bypasses.
 */

const SEEN_KEY = 'nm-door-seen'
export const DOOR_EASE = 'cubic-bezier(0.22, 1, 0.36, 1)'

export type DoorStage = 'enter' | 'exit' | 'gone'

export interface DoorTiming {
  /** Settled hold before the splash may fade (animation runs inside). */
  holdMs: number
  /** Whole-splash fade-out duration. */
  exitMs: number
}

export const DOOR_TIMING_SIGNED_OUT: DoorTiming = { holdMs: 3000, exitMs: 450 }
export const DOOR_TIMING_SIGNED_IN: DoorTiming = { holdMs: 1650, exitMs: 450 }

export function doorTiming(signedIn: boolean): DoorTiming {
  return signedIn ? DOOR_TIMING_SIGNED_IN : DOOR_TIMING_SIGNED_OUT
}

export function doorTotalMs(timing: DoorTiming): number {
  return timing.holdMs + timing.exitMs
}

/** Stage the intro moves to once hydration is ready and the hold passed. */
export function stageOnReady(): DoorStage {
  return 'exit'
}

/** Stage a skip lands on: fade immediately, ready or not. */
export function stageOnSkip(stage: DoorStage): DoorStage | null {
  return stage === 'enter' ? 'exit' : null
}

/** Hard cap: total splash never exceeds this, load or no load. */
export const DOOR_HARD_CAP_MS = 3450

/** Session / URL gate: pure core of the replay prevention. */
export function introShouldSkip(opts: { search: string; seen: string | null }): boolean {
  if (new URLSearchParams(opts.search).has('nointro')) return true
  return opts.seen === '1'
}

function introDisabled(): boolean {
  try {
    return introShouldSkip({
      search: window.location.search,
      seen: window.sessionStorage.getItem(SEEN_KEY),
    })
  } catch {
    return false
  }
}

function prefersReducedMotion(): boolean {
  return (
    typeof window !== 'undefined' &&
    typeof window.matchMedia === 'function' &&
    window.matchMedia('(prefers-reduced-motion: reduce)').matches
  )
}

function markSeen() {
  try {
    window.sessionStorage.setItem(SEEN_KEY, '1')
  } catch {
    // Private mode — the intro simply replays next launch.
  }
}



/* --- v17 web timeline (Umar phone video flaws, 2026-12-18) ---
 * CSS keyframes failed on his phone: clip-path portal stayed a
 * narrow pillar, zoom never ran. The timeline is now driven by
 * requestAnimationFrame writing transform/opacity only (portal
 * opens by scaleX to a WIDE arch, zoom scales to 6.5 complete),
 * time-based so a janked frame jumps to the correct state. */
const clamp01 = (v: number) => Math.min(1, Math.max(0, v))
const seg = (t: number, a: number, b: number) => clamp01((t - a) / (b - a))
const easeOut = (v: number) => 1 - Math.pow(1 - v, 3)
const easeInOut = (v: number) => (v < 0.5 ? 4 * v * v * v : 1 - Math.pow(-2 * v + 2, 3) / 2)
function lerpColor(a: [number, number, number], b: [number, number, number], v: number) {
  return `rgb(${a.map((c, i) => Math.round(c + (b[i] - c) * v)).join(',')})`
}

interface CineRefs {
  lightfill: HTMLDivElement | null
  floorglow: HTMLDivElement | null
  slots: (HTMLDivElement | null)[]
  archBodies: (HTMLDivElement | null)[]
  archGlows: (HTMLDivElement | null)[]
  archEmojis: (HTMLSpanElement | null)[]
  archLabels: (HTMLSpanElement | null)[]
  portal: HTMLDivElement | null
  portalIn: HTMLDivElement | null
  portalCream: HTMLDivElement | null
  outline: HTMLDivElement | null
  line: HTMLDivElement | null
  content: HTMLDivElement | null
  word: HTMLDivElement | null
  accents: (HTMLSpanElement | null)[]
  rule: HTMLDivElement | null
  tag: HTMLDivElement | null
  lede: HTMLParagraphElement | null
  skip: HTMLParagraphElement | null
}

/** Authored 3000ms timeline, identical choreography to Flutter v16. */
export function applyDoorFrame(r: CineRefs, t: number, archGap: number) {
  const dark = seg(t, 2415, 2840)
  const fill = seg(t, 2415, 2840)
  if (r.lightfill) r.lightfill.style.opacity = String(fill)
  if (r.floorglow)
    r.floorglow.style.opacity = String(seg(t, 1650, 2300) * (1 - seg(t, 2415, 2840)))
  // Four small doors: rise+glow, names under them, then converge
  // WITHOUT overlap — spacing shrinks late (quadratic), doors
  // shrink faster and fade before they can collide.
  const conv = easeInOut(seg(t, 1150, 1900))
  const dxFactor = 1 - 0.94 * conv * conv
  const archScale = 1 - 0.62 * conv
  const lift = -26 * Math.sin(Math.PI * conv)
  const archFade = 1 - seg(t, 1550, 1850)
  r.slots.forEach((slot, i) => {
    if (!slot) return
    const dx = (i - 1.5) * archGap * dxFactor
    slot.style.transform = `translate(${dx}px, ${lift}px) scale(${archScale})`
    slot.style.opacity = String(archFade)
  })
  r.archBodies.forEach((el, i) => {
    if (!el) return
    const rise = easeOut(seg(t, 50 + i * 120, 650 + i * 120))
    el.style.opacity = String(rise)
    el.style.transform = `translateY(${38 * (1 - rise)}px)`
  })
  r.archGlows.forEach((el, i) => {
    if (el) el.style.opacity = String(seg(t, 350 + i * 120, 950 + i * 120))
  })
  const labelOff = 1 - seg(t, 1050, 1250)
  r.archEmojis.forEach((el) => {
    if (el) el.style.opacity = String(labelOff)
  })
  r.archLabels.forEach((el, i) => {
    if (el) el.style.opacity = String(seg(t, 300 + i * 120, 750 + i * 120) * labelOff)
  })
  // Portal: light line, then WIDE arch opens by scaleX, then the
  // complete zoom-through (power curve to 6.5) fills the screen.
  const zoomT = seg(t, 2350, 3000)
  const zoom = 1 + 5.5 * Math.pow(zoomT, 2.2)
  if (r.portal) {
    r.portal.style.opacity = String(seg(t, 1600, 1650))
    r.portal.style.transform = `scale(${zoom})`
  }
  const open = 0.02 + 0.98 * easeOut(seg(t, 1650, 2150))
  if (r.portalIn) r.portalIn.style.transform = `scaleX(${open})`
  if (r.portalCream) r.portalCream.style.opacity = String(fill)
  if (r.outline) {
    r.outline.style.transform = `scaleX(${open})`
    r.outline.style.opacity = String(seg(t, 1950, 2300) * (1 - seg(t, 2415, 2665)))
  }
  if (r.line) {
    r.line.style.transform = `scaleY(${easeOut(seg(t, 1650, 2000))})`
    r.line.style.opacity = String(1 - seg(t, 1880, 2040))
  }
  // Wordmark written UNDER the door during the animation.
  if (r.content) r.content.style.opacity = String(seg(t, 1350, 1400))
  const wordRise = easeOut(seg(t, 1450, 1950))
  if (r.word) {
    r.word.style.opacity = String(wordRise)
    r.word.style.transform = `translateY(${16 * (1 - wordRise)}px)`
    r.word.style.color = lerpColor([245, 233, 224], [58, 34, 24], dark)
  }
  r.accents.forEach((el) => {
    if (el) el.style.color = lerpColor([224, 138, 98], [164, 75, 45], dark)
  })
  if (r.rule) {
    r.rule.style.transform = `scaleX(${easeOut(seg(t, 1950, 2300))})`
    r.rule.style.color = lerpColor([232, 196, 138], [164, 75, 45], dark)
  }
  if (r.tag) {
    r.tag.style.opacity = String(seg(t, 2100, 2350))
    r.tag.style.color = lerpColor([232, 196, 138], [138, 90, 30], dark)
  }
  const ledeRise = easeOut(seg(t, 2200, 2500))
  if (r.lede) {
    r.lede.style.opacity = String(ledeRise)
    r.lede.style.transform = `translateY(${10 * (1 - ledeRise)}px)`
    r.lede.style.color = lerpColor([217, 195, 179], [94, 58, 34], dark)
  }
  if (r.skip)
    r.skip.style.opacity = String(0.9 * seg(t, 1000, 1800) * (1 - seg(t, 2200, 2500)))
}

/** The four sections as small arched doors that open the story
 *  and converge into the main doorway (Umar, 2026-12-18). */
const CINE_ARCHES = [
  { emoji: '🧰', label: 'ITEMS' },
  { emoji: '🚗', label: 'VEHICLES' },
  { emoji: '🏠', label: 'PROPERTIES' },
  { emoji: '🏟️', label: 'ARENAS' },
]

export function DoorIntro({ children }: { children: ReactNode }) {
  const { state, retryHydration } = useApp()
  const phase = state.hydration.phase
  const signedIn = state.currentUser != null
  const timing = doorTiming(signedIn)

  const [disabled] = useState(introDisabled)
  const [reduced] = useState(prefersReducedMotion)
  const [stage, setStage] = useState<DoorStage>('enter')
  const [gateFast, setGateFast] = useState(false)
  const [gateFull, setGateFull] = useState(false)
  // Timing captured when the fade starts, so a session flag flipping
  // mid-run cannot change the running duration.
  const [runTiming, setRunTiming] = useState<DoorTiming>(timing)
  // Choreography speed frozen at mount.
  const [speed] = useState(() => (signedIn ? 0.55 : 1))
  const refs = useRef<CineRefs>({
    lightfill: null, floorglow: null, slots: [], archBodies: [], archGlows: [],
    archEmojis: [], archLabels: [], portal: null, portalIn: null, portalCream: null,
    outline: null, line: null, content: null, word: null, accents: [], rule: null,
    tag: null, lede: null, skip: null,
  })

  // rAF timeline: transform/opacity only, time-based (see above).
  useEffect(() => {
    if (disabled || reduced || stage !== 'enter') return
    const archGap = window.innerWidth <= 400 ? 76 : 88
    let raf = 0
    const start = performance.now()
    const tick = (now: number) => {
      const t = (now - start) / speed
      applyDoorFrame(refs.current, Math.min(t, 3000), archGap)
      if (t < 3000) raf = requestAnimationFrame(tick)
    }
    raf = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(raf)
  }, [disabled, reduced, stage, speed])

  // Hold gates: the splash may not fade before these elapse (the
  // signed-in hold is the short one; which applies is chosen at ready).
  useEffect(() => {
    if (disabled) return
    const a = window.setTimeout(() => setGateFast(true), DOOR_TIMING_SIGNED_IN.holdMs)
    const b = window.setTimeout(() => setGateFull(true), DOOR_TIMING_SIGNED_OUT.holdMs)
    return () => {
      window.clearTimeout(a)
      window.clearTimeout(b)
    }
  }, [disabled])

  // HARD CAP: fade at the hold deadline no matter what —
  // auth/data still loading, errored, anything. The skeleton
  // (or error screen) beneath takes over. Readiness can only
  // make it earlier (signed-in short gate), never later.
  useEffect(() => {
    if (disabled || stage !== 'enter') return
    if (reduced) {
      setRunTiming({ holdMs: 0, exitMs: 220 })
      setStage(stageOnReady())
      return
    }
    if (phase === 'ready' && signedIn && gateFast) {
      setRunTiming(DOOR_TIMING_SIGNED_IN)
      setStage(stageOnReady())
      return
    }
    if (gateFull) {
      setRunTiming(DOOR_TIMING_SIGNED_OUT)
      setStage(stageOnReady())
    }
  }, [disabled, stage, phase, reduced, signedIn, gateFast, gateFull])

  useEffect(() => {
    if (stage !== 'exit') return
    const t = window.setTimeout(() => {
      markSeen()
      setStage('gone')
    }, runTiming.exitMs)
    return () => window.clearTimeout(t)
  }, [stage, runTiming])

  if (disabled || stage === 'gone') return <>{children}</>

  const exiting = stage === 'exit'
  const failed = phase === 'error'

  const skip = () => {
    const next = stageOnSkip(stage)
    if (next) setStage(next)
  }

  return (
    <>
      {/* The real page, underneath from the first frame, unscaled.
          Input is disabled until the intro completes. */}
      <div
        data-door-destination="true"
        aria-hidden
        style={{
          pointerEvents: 'none',
          // Hidden while the splash plays (no skeleton/ghost sheet
          // sliding under it), crossfades in as door+wordmark fade.
          opacity: exiting ? 1 : 0,
          transition: exiting ? `opacity ${runTiming.exitMs}ms ${DOOR_EASE}` : undefined,
        }}
      >
        {children}
      </div>

      {/* Umar's cinematic intro, faithfully integrated. */}
      <div
        role="button"
        tabIndex={0}
        aria-label="Skip intro"
        data-door-splash="true"
        onClick={skip}
        onKeyDown={(e) => {
          if (e.key === 'Enter' || e.key === ' ' || e.key === 'Escape') {
            e.preventDefault()
            skip()
          }
        }}
        className={`nm-cine-stage fixed inset-0 z-[100] cursor-pointer overflow-hidden ${
          reduced ? 'nm-cine-static' : ''
        }`}
        style={
          {
            opacity: exiting ? 0 : 1,
            transition: exiting ? `opacity ${runTiming.exitMs}ms ${DOOR_EASE}` : undefined,
            pointerEvents: exiting ? 'none' : undefined,
            willChange: 'opacity',
            '--nm-door-speed': speed,
          } as React.CSSProperties
        }
      >
        <div ref={(el) => { refs.current.lightfill = el }} className="nm-cine-lightfill" aria-hidden data-door-lightfill="true" />
        <div className="nm-cine-doorbox">
          <div ref={(el) => { refs.current.floorglow = el }} className="nm-cine-floorglow" aria-hidden />
          <div className="nm-cine-arches" aria-hidden data-door-arches="true">
            {CINE_ARCHES.map((arch, i) => (
              <div
                key={arch.label}
                ref={(el) => { refs.current.slots[i] = el }}
                className="nm-cine-arch-slot"
                style={{ '--i': i } as React.CSSProperties}
              >
                <div ref={(el) => { refs.current.archBodies[i] = el }} className="nm-cine-arch">
                  <div ref={(el) => { refs.current.archGlows[i] = el }} className="nm-cine-arch-glow" />
                  <span ref={(el) => { refs.current.archEmojis[i] = el }} className="nm-cine-arch-emoji">{arch.emoji}</span>
                </div>
                <span ref={(el) => { refs.current.archLabels[i] = el }} className="nm-cine-arch-label">{arch.label}</span>
              </div>
            ))}
          </div>

          <div ref={(el) => { refs.current.portal = el }} className="nm-cine-portal" aria-hidden data-door-portal="true">
            <div ref={(el) => { refs.current.portalIn = el }} className="nm-cine-portal-in">
              <div ref={(el) => { refs.current.portalCream = el }} className="nm-cine-portal-cream" />
            </div>
            <div ref={(el) => { refs.current.outline = el }} className="nm-cine-portal-outline" />
            <div ref={(el) => { refs.current.line = el }} className="nm-cine-line" />
          </div>
        </div>

        <div ref={(el) => { refs.current.content = el }} className="nm-cine-content">
          <div ref={(el) => { refs.current.word = el }} className="nm-cine-word" aria-label="NeighborMart" data-door-wordmark="true">
            {'NeighborMart'.split('').map((c, k) => (
              <span
                key={k}
                ref={k >= 8 ? (el) => { refs.current.accents[k - 8] = el } : undefined}
                className={k >= 8 ? 'nm-cine-word-accent' : undefined}
              >
                {c}
              </span>
            ))}
          </div>
          <div ref={(el) => { refs.current.rule = el }} className="nm-cine-rule" aria-hidden data-door-rule="true" />
          <div ref={(el) => { refs.current.tag = el }} className="nm-cine-tag">Borrow · Rent · Buy · Sell</div>
          <p ref={(el) => { refs.current.lede = el }} className="nm-cine-lede">{APP_TAGLINE}</p>
        </div>
        {failed ? (
          <div
            className="absolute inset-x-6 bottom-10 z-[6] flex flex-col items-center gap-3"
            onClick={(e) => e.stopPropagation()}
          >
            <p className="nm-cine-note max-w-xs text-center text-sm">
              We couldn&apos;t open the door — the neighborhood didn&apos;t load. Check your
              connection and try again.
            </p>
            <button
              type="button"
              onClick={retryHydration}
              className="rounded-full px-5 py-2.5 text-sm font-semibold text-brand-cream transition-transform hover:scale-[1.03] focus-visible:outline-2 focus-visible:outline-offset-2"
              style={{ background: '#A44B2D' }}
            >
              Try again
            </button>
          </div>
        ) : null}
        <p ref={(el) => { refs.current.skip = el }} className="nm-cine-skip" aria-hidden>
          Tap to skip
        </p>
      </div>
    </>
  )
}
