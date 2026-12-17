import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useApp } from '@/context/AppContext'
import { APP_TAGLINE } from '@/config'

/**
 * The Open Door intro v5 — premium cinematic photograph, still smooth.
 *
 * v1/v2 read as laggy/steppy (zoom-through, dust, per-letter,
 * grain, blur); v3 was smooth but plain. v4 keeps v3's rule —
 * transform/opacity only, static gradients, one easing curve
 * cubic-bezier(0.22, 1, 0.36, 1) — and adds the luxury layer:
 *
 *   1. a large arched doorway of warm cream-to-amber light fades
 *      in, settling scale 1.04 → 1, thin gold outline, soft floor
 *      light reflection beneath
 *   2. the exact kit door logo fades + rises 12px inside the arch
 *   3. one gentle light sweep crosses the arch (translateX overlay)
 *   4. NEIGHBORMART letterspaced, thin gold rule scaleX, tagline
 *      light italic — all as whole blocks, never per-letter
 *   5. once hydration is ready and the hold has elapsed, the whole
 *      splash fades out over the real page (mounted underneath
 *      from the first frame, unscaled, input-blocked until fade)
 *
 * Signed-out total 1.8s; signed-in compressed to ≈ 1.15s.
 * Tap/click (or Enter/Space/Escape) skips straight to the fade.
 * Slow loads hold the settled splash (8s note); a hydration
 * failure swaps in a retry. prefers-reduced-motion: everything
 * static, plain cross-fade. Session flag `nm-door-seen`;
 * `?nointro` bypasses.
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

export const DOOR_TIMING_SIGNED_OUT: DoorTiming = { holdMs: 1450, exitMs: 350 }
export const DOOR_TIMING_SIGNED_IN: DoorTiming = { holdMs: 850, exitMs: 300 }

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

      {/* The splash v5: full-bleed cinematic door photograph
          (AI-generated luxury arched walnut door, warm light seam),
          slow scale 1.06 → 1 + fade, typography over dark lower
          third. Transform/opacity only. */}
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
        className="fixed inset-0 z-[100] cursor-pointer overflow-hidden"
        style={
          {
            opacity: exiting ? 0 : 1,
            transition: exiting ? `opacity ${runTiming.exitMs}ms ${DOOR_EASE}` : undefined,
            pointerEvents: exiting ? 'none' : undefined,
            background: '#140B06',
            willChange: 'opacity',
            '--nm-door-speed': speed,
          } as React.CSSProperties
        }
      >
        <img
          src="/splash-door.webp"
          alt=""
          aria-hidden
          data-door-art="true"
          draggable={false}
          className={reduced ? undefined : 'nm-door-art'}
          style={{
            position: 'absolute',
            inset: 0,
            width: '100%',
            height: '100%',
            objectFit: 'cover',
            objectPosition: 'center 38%',
            willChange: 'transform, opacity',
          }}
        />
        {/* Dark gradient for typography legibility (static). */}
        <div
          aria-hidden
          style={{
            position: 'absolute',
            inset: 0,
            background:
              'linear-gradient(180deg, rgba(20,11,6,0.25) 0%, transparent 32%, transparent 52%, rgba(20,11,6,0.72) 78%, rgba(20,11,6,0.94) 100%)',
            pointerEvents: 'none',
          }}
        />
        <div className="absolute inset-x-0 bottom-0 flex flex-col items-center px-6 pb-14">
          <div
            className={reduced ? undefined : 'nm-door-words'}
            style={{ willChange: 'transform, opacity' }}
          >
            <p className="font-display text-center text-base font-semibold tracking-[0.5em] text-brand-cream uppercase sm:text-lg">
              Neighbor<span className="text-brand-amber">Mart</span>
            </p>
            <div
              aria-hidden
              data-door-rule="true"
              className={reduced ? undefined : 'nm-door-rule'}
              style={{
                width: 120,
                height: 1,
                margin: '16px auto 0',
                background:
                  'linear-gradient(to right, transparent, #D99A2B 30%, #FFE9C4 50%, #D99A2B 70%, transparent)',
                willChange: 'transform, opacity',
              }}
            />
            <p className="font-display mt-4 text-center text-base font-light tracking-[0.14em] text-brand-cream/90 italic sm:text-lg">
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
      </div>
    </>
  )
}
