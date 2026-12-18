import { useEffect, useState, type ReactNode } from 'react'
import { useApp } from '@/context/AppContext'
import { APP_TAGLINE } from '@/config'

/**
 * NeighborMart Cinematic Intro — Umar's own design, integrated
 * faithfully from NeighborMart_Cinematic_Intro.html (uploaded
 * 2026-12-18): dark stage, a thin line of light splits open
 * into an arched doorway of warm glow and floating dust, the
 * camera zooms through, the serif wordmark reveals letter by
 * letter with the gold rule and tagline.
 *
 * Umar, 2026-12-18: the four category cards dumped AFTER the
 * door made no sense — instead they now START the story: four
 * small arched category doors rise and glow first, then
 * converge into the one main doorway, which opens and zooms
 * through to the wordmark. One integrated sequence.
 *
 * Adaptations are integration/performance only: Replay button
 * removed (this is a splash), rule animates scaleX instead of
 * width, film grain is static without mix-blend (blend repaint
 * caused the earlier lag), dust positions are deterministic,
 * and a subtle tap-to-skip hint is added. Visuals, text and
 * timing are his.
 *
 * Umar, 2026-12-18, exact choreography: "NeighborMart must
 * write under door animation and when door fade and app or
 * website open than NeighborMart also fade with that" — the
 * wordmark sits UNDER the door, letters rise from ~1.2s
 * during the door animation (fully visible by ~2.0s), the
 * door zooms gently with opacity held, then door + wordmark
 * fade together as one unit into the app. Whole sequence
 * ~3.0s signed-out (~1.76s signed-in at 0.55x). Tap/click (or Enter/Space/Escape)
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

export const DOOR_TIMING_SIGNED_OUT: DoorTiming = { holdMs: 2650, exitMs: 350 }
export const DOOR_TIMING_SIGNED_IN: DoorTiming = { holdMs: 1458, exitMs: 300 }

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
export const DOOR_HARD_CAP_MS = 3200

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


/** The four sections as small arched doors that open the story
 *  and converge into the main doorway (Umar, 2026-12-18). */
const CINE_ARCHES = [
  { emoji: '🧰', label: 'Items' },
  { emoji: '🚗', label: 'Vehicles' },
  { emoji: '🏠', label: 'Properties' },
  { emoji: '🏟️', label: 'Arenas' },
]

/** Deterministic dust motes (his JS used Math.random; fixed
 *  values keep SSR/hydration identical). */
const CINE_DUST = Array.from({ length: 16 }, (_, i) => ({
  left: 8 + ((i * 37) % 84),
  delay: ((i * 53) % 240) / 100,
  x: ((i * 29) % 50) - 25,
}))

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
  // CSS choreography speed frozen at mount (see below).
  const [speed] = useState(() => (signedIn ? 0.55 : 1))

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
    if (reduced && gateFast) {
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
      <div data-door-destination="true" aria-hidden style={{ pointerEvents: 'none' }}>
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
        <div className="nm-cine-arches" aria-hidden data-door-arches="true">
          {CINE_ARCHES.map((arch, i) => (
            <div
              key={arch.label}
              className="nm-cine-arch-slot"
              style={{ '--i': i, '--dx': `${(i - 1.5) * 84}px` } as React.CSSProperties}
            >
              <div className="nm-cine-arch">
                <div className="nm-cine-arch-glow" />
                <span className="nm-cine-arch-emoji">{arch.emoji}</span>
              </div>
              <span className="nm-cine-arch-label">{arch.label}</span>
            </div>
          ))}
        </div>

        <div className="nm-cine-portal" aria-hidden data-door-portal="true">
          <div className="nm-cine-portal-in">
            {CINE_DUST.map((d, i) => (
              <i
                key={i}
                className="nm-cine-dust"
                style={
                  {
                    left: `${d.left}%`,
                    '--t': `${d.delay}s`,
                    '--x': `${d.x}px`,
                  } as React.CSSProperties
                }
              />
            ))}
          </div>
          <div className="nm-cine-portal-outline" />
          <div className="nm-cine-line" />
        </div>

        <div className="nm-cine-content">
          <div className="nm-cine-word" aria-label="NeighborMart" data-door-wordmark="true">
            {'NeighborMart'.split('').map((c, k) => (
              <span
                key={k}
                className={k >= 8 ? 'nm-cine-word-accent' : undefined}
                style={{ '--k': k } as React.CSSProperties}
              >
                {c}
              </span>
            ))}
          </div>
          <div className="nm-cine-rule" aria-hidden data-door-rule="true" />
          <div className="nm-cine-tag">Borrow · Rent · Buy · Sell</div>
          <p className="nm-cine-lede">{APP_TAGLINE}</p>
          {failed ? (
            <div
              className="mt-8 flex flex-col items-center gap-3"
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
        </div>
        <p className="nm-cine-skip" aria-hidden>
          Tap to skip
        </p>
      </div>
    </>
  )
}
