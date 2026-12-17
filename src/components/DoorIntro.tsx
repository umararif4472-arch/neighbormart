import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useApp } from '@/context/AppContext'
import { APP_TAGLINE } from '@/config'

/**
 * The Open Door intro v3 — radically simple, premium, smooth.
 *
 * Umar found v1/v2 laggy/steppy (zoom-through doorway, dust motes,
 * per-letter tagline, grain, blur). All of that is gone. The whole
 * sequence is three composited transform/opacity motions on a static
 * dark backdrop, one shared easing curve cubic-bezier(0.22, 1, 0.36, 1):
 *
 *   1. a thin amber light line grows horizontally (scaleX 0 → 1)
 *   2. the kit door logo fades in, scaling 0.96 → 1.0
 *   3. wordmark + tagline fade in as one block (never per-letter)
 *   4. once hydration is ready and the hold has elapsed, the whole
 *      splash fades out over the real page (mounted underneath from
 *      the first frame, unscaled, input-blocked until the fade ends)
 *
 * Signed-out total ≈ 1.6s; signed-in is compressed to ≈ 1.05s.
 * Tap/click (or Enter/Space/Escape) skips straight to the fade.
 * Slow loads hold the settled splash (8s note); a hydration failure
 * swaps in a retry. prefers-reduced-motion: everything static, plain
 * cross-fade. Session flag `nm-door-seen`; `?nointro` bypasses.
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

export const DOOR_TIMING_SIGNED_OUT: DoorTiming = { holdMs: 1250, exitMs: 350 }
export const DOOR_TIMING_SIGNED_IN: DoorTiming = { holdMs: 750, exitMs: 300 }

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
  const speed = signedIn ? 0.62 : 1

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

      {/* The splash: static dark backdrop, three gentle motions, then
          the whole layer fades out. Transform/opacity only. */}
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
        className="fixed inset-0 z-[100] flex cursor-pointer flex-col items-center justify-center px-6"
        style={
          {
            background:
              'radial-gradient(ellipse 90% 70% at 50% 42%, #3A1C0E 0%, #241108 55%, #140905 100%)',
            opacity: exiting ? 0 : 1,
            transition: exiting ? `opacity ${runTiming.exitMs}ms ${DOOR_EASE}` : undefined,
            pointerEvents: exiting ? 'none' : undefined,
            willChange: 'opacity',
            '--nm-door-speed': speed,
          } as React.CSSProperties
        }
      >
        {/* Kit door logo — geometry and colours verbatim, static art;
            only its wrapper fades/scales. */}
        <div className={reduced ? undefined : 'nm-door-logo'} style={{ willChange: 'transform, opacity' }}>
          <svg
            viewBox="0 0 512 512"
            className="h-44 w-44 sm:h-52 sm:w-52"
            role="img"
            aria-label="NeighborMart door"
          >
            <path d="M146 372 V226 A110 110 0 0 1 366 226 V372 Z" fill="#F6EBDD" />
            <path d="M176 372 V230 A80 80 0 0 1 336 230 V372 Z" fill="#5E2815" />
            <circle cx="312" cy="316" r="9" fill="#D99A2B" />
            <rect x="126" y="372" width="260" height="22" rx="11" fill="#D99A2B" />
          </svg>
        </div>

        {/* Thin amber light line, growing horizontally. */}
        <div
          aria-hidden
          data-door-line="true"
          className={reduced ? undefined : 'nm-door-line'}
          style={{
            width: 180,
            height: 2,
            marginTop: 28,
            borderRadius: 9999,
            background: 'linear-gradient(to right, transparent, #D99A2B 22%, #FFE9C4 50%, #D99A2B 78%, transparent)',
            willChange: 'transform, opacity',
          }}
        />

        {/* Wordmark + tagline fade in as one block. */}
        <div
          className={reduced ? undefined : 'nm-door-words'}
          style={{ willChange: 'opacity' }}
        >
          <p className="font-display mt-7 text-center text-[13px] font-semibold tracking-[0.42em] text-brand-cream/90 uppercase">
            Neighbor<span className="text-brand-amber">Mart</span>
          </p>
          <p className="font-display mt-3 text-center text-base font-medium tracking-[0.18em] text-brand-cream sm:text-lg">
            {APP_TAGLINE}
          </p>
        </div>

        {failed ? (
          <div
            className="mt-8 flex flex-col items-center gap-3"
            onClick={(e) => e.stopPropagation()}
          >
            <p className="max-w-xs text-center text-sm text-brand-cream/85">
              We couldn&apos;t open the door — the neighborhood didn&apos;t load. Check your
              connection and try again.
            </p>
            <button
              type="button"
              onClick={retryHydration}
              className="rounded-full bg-brand-cream px-5 py-2.5 text-sm font-semibold text-door shadow-sm transition-transform hover:scale-[1.03] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-cream"
            >
              Try again
            </button>
          </div>
        ) : (
          slow &&
          phase === 'loading' && (
            <p className="mt-8 text-sm text-brand-cream/85">
              This is taking longer than usual…
            </p>
          )
        )}
      </div>
    </>
  )
}
