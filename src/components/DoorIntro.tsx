import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useApp } from '@/context/AppContext'
import { APP_TAGLINE } from '@/config'

/**
 * NeighborMart Cinematic Intro — Umar's own design, integrated
 * faithfully from NeighborMart_Cinematic_Intro.html (uploaded
 * 2026-12-18): dark stage, a thin line of light splits open
 * into an arched doorway of warm glow and floating dust, the
 * camera zooms through, the serif wordmark reveals letter by
 * letter, then four arched section cards rise in.
 *
 * Adaptations are integration/performance only: Replay button
 * removed (this is a splash), rule animates scaleX instead of
 * width, film grain is static without mix-blend (blend repaint
 * caused the earlier lag), dust positions are deterministic,
 * and a subtle tap-to-skip hint is added. Visuals, text and
 * timing are his.
 *
 * Signed-out total 6.0s (his full sequence); signed-in
 * compressed to 0.55x. Tap/click (or Enter/Space/Escape)
 * skips straight to the fade. Slow loads hold the settled
 * splash (8s note); a hydration failure swaps in a retry.
 * prefers-reduced-motion: static end state, plain cross-fade.
 * Session flag `nm-door-seen`; `?nointro` bypasses.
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

export const DOOR_TIMING_SIGNED_OUT: DoorTiming = { holdMs: 5600, exitMs: 400 }
export const DOOR_TIMING_SIGNED_IN: DoorTiming = { holdMs: 3080, exitMs: 350 }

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

const CINE_CARDS = [
  { n: '01', emoji: '🧰', title: 'Items & Tools', sub: 'Borrow, rent, buy' },
  { n: '02', emoji: '🚗', title: 'Vehicles', sub: 'Cars and bikes' },
  { n: '03', emoji: '🏠', title: 'Properties', sub: 'Rent or buy homes' },
  { n: '04', emoji: '🏟️', title: 'Arenas', sub: 'Grounds and halls' },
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
  const speed = signedIn ? 0.55 : 1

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
          <div className="nm-cine-grid">
            {CINE_CARDS.map((card, i) => (
              <div
                key={card.n}
                className="nm-cine-card"
                style={{ '--i': i } as React.CSSProperties}
                onPointerMove={(e) => {
                  const r = e.currentTarget.getBoundingClientRect()
                  e.currentTarget.style.setProperty('--mx', `${e.clientX - r.left}px`)
                  e.currentTarget.style.setProperty('--my', `${e.clientY - r.top}px`)
                }}
              >
                <small>{card.n}</small>
                <span className="nm-cine-card-emoji" aria-hidden>
                  {card.emoji}
                </span>
                <b>{card.title}</b>
                <i>{card.sub}</i>
              </div>
            ))}
          </div>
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
          ) : (
            slow &&
            phase === 'loading' && (
              <p className="nm-cine-note mt-8 text-sm">
                This is taking longer than usual…
              </p>
            )
          )}
        </div>
        <p className="nm-cine-skip" aria-hidden>
          Tap to skip
        </p>
      </div>
    </>
  )
}
