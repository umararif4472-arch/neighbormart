import { useEffect, useMemo, useRef, useState } from 'react'
import gsap from 'gsap'
import { EmptyState } from '@/components/ui/EmptyState'
import { Spinner } from '@/components/ui/Spinner'
import { adminApi } from '@/services'
import { toErrorMessage } from '@/services/errors'
import type { AdminTimelineData } from '@/types'
import { LISTING_SECTIONS } from '@/types'
import {
  activityAt,
  cumulativeSeries,
  dailySeries,
  earliestTime,
  snapshotAt,
  type TimelineMetric,
} from '@/utils/adminTimeline'
import { sectionAccent } from '@/utils/sectionAccent'
import { cn } from '@/utils/cn'

/**
 * Glass timeline Overview — one playhead rewinds every counter, chart
 * and the activity table to the selected day. Brand glass (terracotta /
 * amber / moss over cream) with colour / dark / plain modes.
 */

type GlassMode = 'colour' | 'dark' | 'plain'
const DAY = 24 * 3600 * 1000
const SECTION_LABEL: Record<string, string> = {
  items: 'Items & Tools',
  vehicles: 'Vehicles',
  properties: 'Properties',
  arenas: 'Arenas & Venues',
}
const KIND_LABEL: Record<TimelineMetric, string> = {
  users: 'User',
  listings: 'Listing',
  requests: 'Request',
  reports: 'Report',
  bookings: 'Booking',
}
const KIND_COLOR: Record<TimelineMetric, string> = {
  users: '#a44b2d',
  listings: '#d99a2b',
  requests: '#5f8b52',
  reports: '#b3402a',
  bookings: '#8e4a8b',
}

function AnimatedNumber({ value }: { value: number }) {
  const ref = useRef<HTMLSpanElement>(null)
  const shown = useRef(value)
  useEffect(() => {
    const el = ref.current
    if (!el) return
    const obj = { v: shown.current }
    const tween = gsap.to(obj, {
      v: value,
      duration: 0.45,
      ease: 'power2.out',
      onUpdate: () => {
        el.textContent = String(Math.round(obj.v))
      },
      onComplete: () => {
        shown.current = value
      },
    })
    return () => {
      tween.kill()
      shown.current = value
    }
  }, [value])
  return <span ref={ref}>{value}</span>
}

function Sparkline({
  points,
  playheadIndex,
  color,
  label,
}: {
  points: number[]
  playheadIndex: number
  color: string
  label: string
}) {
  const w = 260
  const h = 64
  const max = Math.max(1, ...points)
  const step = points.length > 1 ? w / (points.length - 1) : w
  const path = points
    .map((p, i) => `${i === 0 ? 'M' : 'L'}${(i * step).toFixed(1)},${(h - 6 - (p / max) * (h - 14)).toFixed(1)}`)
    .join(' ')
  const px = playheadIndex * step
  const py = h - 6 - ((points[playheadIndex] ?? 0) / max) * (h - 14)
  return (
    <svg
      viewBox={`0 0 ${w} ${h}`}
      className="h-16 w-full"
      role="img"
      aria-label={`${label} growth chart`}
      preserveAspectRatio="none"
    >
      <path d={`${path} L${w},${h} L0,${h} Z`} fill={color} opacity="0.16" />
      <path d={path} fill="none" stroke={color} strokeWidth="2.5" strokeLinejoin="round" />
      <line x1={px} y1="2" x2={px} y2={h - 2} stroke={color} strokeDasharray="3 3" opacity="0.7" />
      <circle cx={px} cy={py} r="4" fill="#fffdf9" stroke={color} strokeWidth="2.5" />
    </svg>
  )
}

export function GlassOverview({ actorId }: { actorId: string }) {
  const [data, setData] = useState<AdminTimelineData | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [mode, setMode] = useState<GlassMode>('colour')
  const [rangeDays, setRangeDays] = useState<30 | 90>(30)
  const [offset, setOffset] = useState(0) // days before today; 0 = today
  const [now] = useState(() => Date.now())

  useEffect(() => {
    let alive = true
    adminApi
      .getTimelineData(actorId)
      .then((d) => alive && setData(d))
      .catch((e: unknown) => alive && setError(toErrorMessage(e)))
    return () => {
      alive = false
    }
  }, [actorId])


  const asOf = now - offset * DAY
  const snap = useMemo(() => (data ? snapshotAt(data, asOf) : null), [data, asOf])
  const activity = useMemo(() => (data ? activityAt(data, asOf, 12) : []), [data, asOf])
  const earliest = useMemo(() => (data ? earliestTime(data) : null), [data])
  const playheadIndex = rangeDays - 1 - Math.min(offset, rangeDays - 1)

  const series = useMemo(() => {
    if (!data) return null
    const metrics: TimelineMetric[] = ['users', 'listings', 'requests', 'bookings']
    return metrics.map((m) => ({
      metric: m,
      cumulative: cumulativeSeries(data, m, rangeDays, now),
      daily: dailySeries(data, m, rangeDays, now),
    }))
  }, [data, rangeDays, now])

  if (error)
    return <EmptyState tone="error" emoji="⚠️" title="Something went wrong" message={error} />
  if (!data || !snap || !series)
    return (
      <div className="flex items-center gap-3 text-bark-light">
        <Spinner /> Loading timeline…
      </div>
    )

  const asOfLabel = new Date(asOf).toLocaleDateString(undefined, {
    weekday: 'short',
    day: 'numeric',
    month: 'short',
    year: 'numeric',
  })
  const cards = [
    { label: 'Users', value: snap.users, hint: `${snap.admins} admin${snap.admins === 1 ? '' : 's'}` },
    { label: 'Listings', value: snap.listings, hint: `${snap.activeListings} active now` },
    { label: 'Requests', value: snap.requests, hint: `${snap.activeDeals} active deals` },
    { label: 'Reports', value: snap.reports, hint: `${snap.openReports} open` },
    { label: 'Service bookings', value: snap.bookings, hint: 'Sell It For Me + inspections' },
    {
      label: 'Activity that day',
      value: activity.filter((a) => a.at > asOf - DAY).length,
      hint: 'Events in the 24h before playhead',
    },
  ]

  return (
    <div data-glass-mode={mode} className="nm-admin-glass rounded-[32px] p-3 sm:p-5">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="font-display text-xl font-bold" style={{ color: 'var(--glass-ink)' }}>
            Timeline
          </h2>
          <p className="nm-glass-soft text-sm">
            Drag the playhead — every counter, chart and row rewinds to that day.
          </p>
        </div>
        <div className="flex flex-wrap gap-2" role="group" aria-label="Dashboard appearance">
          {(
            [
              ['colour', 'Colour'],
              ['dark', 'Dark'],
              ['plain', 'Colour off'],
            ] as Array<[GlassMode, string]>
          ).map(([m, label]) => (
            <button
              key={m}
              onClick={() => setMode(m)}
              aria-pressed={mode === m}
              className={cn(
                'cursor-pointer rounded-full px-3.5 py-1.5 text-sm font-semibold transition-colors',
                mode === m ? 'bg-terracotta-600 text-white' : 'nm-glass-card',
              )}
            >
              {label}
            </button>
          ))}
        </div>
      </div>

      <section className="nm-glass-card mt-4 rounded-3xl p-4 sm:p-5" aria-label="Timeline scrubber">
        <div className="flex flex-wrap items-baseline justify-between gap-2">
          <p className="font-display text-lg font-bold">
            {offset === 0 ? 'Today' : asOfLabel}
            <span className="nm-glass-soft ml-2 text-sm font-medium">
              {offset === 0 ? asOfLabel : `${offset} day${offset === 1 ? '' : 's'} ago`}
            </span>
          </p>
          <div className="flex gap-2" role="group" aria-label="Timeline range">
            {([30, 90] as const).map((d) => (
              <button
                key={d}
                onClick={() => {
                  setRangeDays(d)
                  setOffset((o) => Math.min(o, d - 1))
                }}
                aria-pressed={rangeDays === d}
                className={cn(
                  'cursor-pointer rounded-full px-3 py-1 text-sm font-semibold',
                  rangeDays === d ? 'bg-terracotta-600 text-white' : 'nm-glass-card',
                )}
              >
                {d} days
              </button>
            ))}
            {offset > 0 && (
              <button
                onClick={() => setOffset(0)}
                className="cursor-pointer rounded-full bg-brand-amber px-3 py-1 text-sm font-bold text-door"
              >
                Back to today
              </button>
            )}
          </div>
        </div>
        <input
          type="range"
          className="nm-playhead mt-4 w-full"
          min={0}
          max={rangeDays - 1}
          step={1}
          value={rangeDays - 1 - offset}
          onChange={(e) => setOffset(rangeDays - 1 - Number(e.target.value))}
          aria-label={`Playhead date: ${asOfLabel}`}
        />
        <div className="nm-glass-soft mt-1.5 flex justify-between text-xs">
          <span>
            {new Date(now - (rangeDays - 1) * DAY).toLocaleDateString(undefined, {
              day: 'numeric',
              month: 'short',
            })}
          </span>
          <span>Today</span>
        </div>
        {earliest !== null && earliest > now - (rangeDays - 1) * DAY && (
          <p className="nm-glass-soft mt-2 text-xs">
            Earliest record is {new Date(earliest).toLocaleDateString()} — days before that are
            genuinely empty, not missing data.
          </p>
        )}
        {snap.undated > 0 && (
          <p className="nm-glass-soft mt-1 text-xs">
            {snap.undated} record{snap.undated === 1 ? '' : 's'} without a timestamp{' '}
            {snap.undated === 1 ? 'is' : 'are'} excluded from timeline counts.
          </p>
        )}
      </section>

      <div className="mt-4 grid grid-cols-2 gap-3 lg:grid-cols-3">
        {cards.map((c) => (
          <div key={c.label} className="nm-glass-card rounded-3xl p-4">
            <p className="nm-glass-soft text-xs font-semibold tracking-wide uppercase">{c.label}</p>
            <p className="mt-1 font-display text-3xl font-bold">
              <AnimatedNumber value={c.value} />
            </p>
            <p className="nm-glass-soft mt-0.5 text-xs">{c.hint}</p>
          </div>
        ))}
      </div>

      <div className="mt-4 grid gap-3 lg:grid-cols-2">
        {series.map(({ metric, cumulative }) => (
          <section key={metric} className="nm-glass-card rounded-3xl p-4">
            <div className="flex items-baseline justify-between">
              <h3 className="font-display font-bold">{KIND_LABEL[metric]}s growth</h3>
              <span className="nm-glass-soft text-sm font-semibold">
                {cumulative[playheadIndex] ?? 0} by {offset === 0 ? 'today' : asOfLabel}
              </span>
            </div>
            <Sparkline
              points={cumulative}
              playheadIndex={playheadIndex}
              color={KIND_COLOR[metric]}
              label={KIND_LABEL[metric]}
            />
          </section>
        ))}
      </div>

      <div className="mt-4 grid gap-3 lg:grid-cols-2">
        <section className="nm-glass-card rounded-3xl p-5">
          <h3 className="font-display text-lg font-bold">Listings by section</h3>
          <div className="mt-4 flex flex-col gap-3">
            {LISTING_SECTIONS.map((section) => {
              const count = snap.listingsBySection[section]
              const max = Math.max(1, ...Object.values(snap.listingsBySection))
              return (
                <div key={section} className="flex items-center gap-3">
                  <span className="nm-glass-soft w-32 shrink-0 text-sm">
                    {SECTION_LABEL[section]}
                  </span>
                  <div className="h-3 flex-1 overflow-hidden rounded-full bg-black/10">
                    <div
                      className={cn('h-full rounded-full transition-all duration-500', sectionAccent(section).solid)}
                      style={{ width: `${(count / max) * 100}%` }}
                    />
                  </div>
                  <span className="w-8 text-right text-sm font-semibold">{count}</span>
                </div>
              )
            })}
          </div>
        </section>

        <section className="nm-glass-card overflow-hidden rounded-3xl">
          <h3 className="font-display p-5 pb-2 text-lg font-bold">
            Activity up to {offset === 0 ? 'today' : asOfLabel}
          </h3>
          {activity.length === 0 ? (
            <p className="nm-glass-soft p-5 pt-1 text-sm">Nothing had happened yet by this date.</p>
          ) : (
            <table className="w-full text-sm">
              <tbody>
                {activity.map((a) => (
                  <tr key={a.id} className="border-t border-black/5">
                    <td className="py-2 pr-2 pl-5">
                      <span
                        className="inline-block rounded-full px-2 py-0.5 text-[11px] font-bold text-white"
                        style={{ background: KIND_COLOR[a.kind] }}
                      >
                        {KIND_LABEL[a.kind]}
                      </span>
                    </td>
                    <td className="max-w-44 truncate py-2 font-medium">{a.label}</td>
                    <td className="nm-glass-soft hidden py-2 capitalize sm:table-cell">{a.detail}</td>
                    <td className="nm-glass-soft py-2 pr-5 text-right whitespace-nowrap">
                      {new Date(a.at).toLocaleDateString(undefined, {
                        day: 'numeric',
                        month: 'short',
                      })}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </section>
      </div>
    </div>
  )
}
