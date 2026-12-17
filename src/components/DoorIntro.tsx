import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useApp } from '@/context/AppContext'
import { APP_TAGLINE } from '@/config'
import logoSymbol from '@/assets/brand/logo-symbol.svg'

/**
 * The Open Door intro v6 — restrained minimal premium.
 *
 * Umar rejected the v5 AI door artwork as fake/cheap/over, so
 * v6 removes artwork and effects entirely: cream #F6EBDD field,
 * the exact Open Door kit logo small and centered,
 * NEIGHBORMART letterspaced in ink, one thin amber rule, small
 * tagline. Single motion: fade + scale 0.98 → 1, then the whole
 * splash fades over the real page (mounted underneath from the
 * first frame, unscaled, input-blocked until fade).
 * Transform/opacity only, one easing curve.
 *
 * Signed-out total 1.4s; signed-in compressed to ≈ 0.95s.
 * Tap/click (or Enter/Space/Escape) skips straight to the fade.
 * Slow loads hold the settled splash (8s note); a hydration
 * failure swaps in a retry. prefers-reduced-motion: static,
 * plain cross-fade. Session flag `nm-door-seen`; `?nointro`
 * bypasses.
 */

const SEEN_KEY = 'nm-door-seen'
const SLOW_MS = 8000
export const DOOR_EASE = 'cubic-bezier(0.22, 1, 0.36, 1)'

export type DoorStage = 'enter' | 'exit' | 'gone'

export interface DoorTiming {
  /** Settled hold before the splash may fade (animation runs inside). */
  holdMs: number
  /** Whole-splash fade-out duration. */
  exitMs: number
}

export const DOOR_TIMING_SIGNED_OUT: DoorTiming = { holdMs: 1100, exitMs: 300 }
export const DOOR_TIMING_SIGNED_IN: DoorTiming = { holdMs: 650, exitMs: 300 }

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

/** Stage a skip lands on (null = record the skip, wait for readiness). */
export function stageOnSkip(stage: DoorStage, ready: boolean): DoorStage | null {
  if (stage === 'enter') return ready ? 'exit' : null
  return null
}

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

export function DoorIntro({ children }: { children: ReactNode }) {
  const { state, retryHydration } = useApp()
  const phase = state.hydration.phase
  const signedIn = state.currentUser != null
  const timing = doorTiming(signedIn)

  const [disabled] = useState(introDisabled)
  const [reduced] = useState(prefersReducedMotion)
  const [stage, setStage] = useState<DoorStage>('enter')
  const [slow, setSlow] = useState(false)
  const [gateFast, setGateFast] = useState(false)
  const [gateFull, setGateFull] = useState(false)
  const skipRef = useRef(false)
  // Timing captured when the fade starts, so a session flag flipping
  // mid-run cannot change the running duration.
  const [runTiming, setRunTiming] = useState<DoorTiming>(timing)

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

  // Slow-load note: appears only while genuinely still loading.
  useEffect(() => {
    if (disabled || phase !== 'loading') {
      setSlow(false)
      return
    }
    const t = window.setTimeout(() => setSlow(true), SLOW_MS)
    return () => window.clearTimeout(t)
  }, [disabled, phase])

  // Readiness + hold drive the fade — no extra artificial delay.
  // A recorded skip or reduced motion fades as soon as ready.
  useEffect(() => {
    if (disabled || stage !== 'enter' || phase !== 'ready') return
    if (!reduced && !skipRef.current && (signedIn ? !gateFast : !gateFull)) return
    setRunTiming(timing)
    setStage(stageOnReady())
  }, [disabled, stage, phase, reduced, signedIn, gateFast, gateFull, timing])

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
  // Compressed variant shortens the CSS choreography via one variable.
  const speed = signedIn ? 0.59 : 1

  const skip = () => {
    skipRef.current = true
    const next = stageOnSkip(stage, phase === 'ready')
    if (next) {
      setRunTiming(timing)
      setStage(next)
    }
  }

  return (
    <>
      {/* The real page, underneath from the first frame, unscaled.
          Input is disabled until the intro completes. */}
      <div data-door-destination="true" aria-hidden style={{ pointerEvents: 'none' }}>
        {children}
      </div>

      {/* The splash v6: cream field, exact kit logo small and
          centered, letterspaced ink wordmark, thin amber rule,
          small tagline. No artwork, no glow, no effects. */}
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
        className="fixed inset-0 z-[100] flex cursor-pointer items-center justify-center overflow-hidden"
        style={
          {
            opacity: exiting ? 0 : 1,
            transition: exiting ? `opacity ${runTiming.exitMs}ms ${DOOR_EASE}` : undefined,
            pointerEvents: exiting ? 'none' : undefined,
            background: '#F6EBDD',
            willChange: 'opacity',
            '--nm-door-speed': speed,
          } as React.CSSProperties
        }
      >
        <div
          className={`flex flex-col items-center px-6 ${reduced ? '' : 'nm-door-minimal'}`}
          style={{ willChange: 'transform, opacity' }}
        >
          <img
            src={logoSymbol}
            alt=""
            aria-hidden
            data-door-logo="true"
            draggable={false}
            width={72}
            height={72}
          />
          <p
            className="font-display mt-7 text-center text-sm font-semibold tracking-[0.42em] uppercase sm:text-base"
            style={{ color: '#3A2218', textIndent: '0.42em' }}
          >
            NeighborMart
          </p>
          <div
            aria-hidden
            data-door-rule="true"
            style={{ width: 48, height: 1, marginTop: 18, background: '#D99A2B' }}
          />
          <p
            className="font-display mt-4 text-center text-sm font-light tracking-[0.08em]"
            style={{ color: 'rgba(58, 34, 24, 0.72)' }}
          >
            {APP_TAGLINE}
          </p>
          {failed ? (
            <div
              className="mt-8 flex flex-col items-center gap-3"
              onClick={(e) => e.stopPropagation()}
            >
              <p
                className="max-w-xs text-center text-sm"
                style={{ color: 'rgba(58, 34, 24, 0.85)' }}
              >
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
          ) : (
            slow &&
            phase === 'loading' && (
              <p className="mt-8 text-sm" style={{ color: 'rgba(58, 34, 24, 0.85)' }}>
                This is taking longer than usual…
              </p>
            )
          )}
        </div>
      </div>
    </>
  )
}
