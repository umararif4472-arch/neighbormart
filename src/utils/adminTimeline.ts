import type { AdminTimelineData, ListingSection } from '@/types'

/**
 * Pure as-of computation for the admin Overview timeline scrubber.
 * Every counter is recomputed from record timestamps at the selected
 * moment, so dragging the playhead rewinds the whole dashboard.
 * Records with missing/invalid timestamps are excluded from as-of
 * counts and reported via `undated` so the UI can say so honestly.
 */

export type TimelineMetric = 'users' | 'listings' | 'requests' | 'reports' | 'bookings'

export interface TimelineSnapshot {
  users: number
  listings: number
  activeListings: number
  requests: number
  activeDeals: number
  reports: number
  openReports: number
  bookings: number
  admins: number
  listingsBySection: Record<ListingSection, number>
  undated: number
}

export interface TimelineActivity {
  id: string
  kind: TimelineMetric
  label: string
  detail: string
  at: number
}

const DAY = 24 * 3600 * 1000

export function parseTime(value: string | undefined): number | null {
  if (!value) return null
  const t = new Date(value).getTime()
  return Number.isFinite(t) ? t : null
}

function atOrBefore<T extends { createdAt?: string }>(rows: T[], asOf: number): T[] {
  return rows.filter((r) => {
    const t = parseTime(r.createdAt)
    return t !== null && t <= asOf
  })
}

export function snapshotAt(data: AdminTimelineData, asOf: number): TimelineSnapshot {
  const users = data.users.filter((u) => {
    const t = parseTime(u.joinedAt)
    return t !== null && t <= asOf
  })
  const listings = atOrBefore(data.listings, asOf)
  const requests = atOrBefore(data.requests, asOf)
  const reports = atOrBefore(data.reports, asOf)
  const bookings = atOrBefore(data.bookings, asOf)
  const bySection: Record<ListingSection, number> = {
    items: 0,
    vehicles: 0,
    properties: 0,
    arenas: 0,
  }
  for (const l of listings) if (l.section in bySection) bySection[l.section] += 1
  const undated =
    data.users.filter((u) => parseTime(u.joinedAt) === null).length +
    data.listings.filter((l) => parseTime(l.createdAt) === null).length +
    data.requests.filter((r) => parseTime(r.createdAt) === null).length +
    data.reports.filter((r) => parseTime(r.createdAt) === null).length +
    data.bookings.filter((b) => parseTime(b.createdAt) === null).length
  return {
    users: users.length,
    listings: listings.length,
    activeListings: listings.filter((l) => l.status === 'active').length,
    requests: requests.length,
    activeDeals: requests.filter((r) => r.status === 'approved' || r.status === 'active').length,
    reports: reports.length,
    openReports: reports.filter((r) => r.status === 'open').length,
    bookings: bookings.length,
    admins: users.filter((u) => u.role === 'admin').length,
    listingsBySection: bySection,
    undated,
  }
}

/** Daily counts (new records per day) ending at `end`, oldest first. */
export function dailySeries(
  data: AdminTimelineData,
  metric: TimelineMetric,
  days: number,
  end: number,
): number[] {
  const stamps: Array<number | null> =
    metric === 'users'
      ? data.users.map((u) => parseTime(u.joinedAt))
      : data[metric].map((r) => parseTime(r.createdAt))
  const endDay = new Date(end)
  endDay.setHours(0, 0, 0, 0)
  return Array.from({ length: days }, (_, i) => {
    const start = endDay.getTime() - (days - 1 - i) * DAY
    return stamps.filter((t) => t !== null && t >= start && t < start + DAY).length
  })
}

/** Cumulative total per day — the growth curve behind the playhead. */
export function cumulativeSeries(
  data: AdminTimelineData,
  metric: TimelineMetric,
  days: number,
  end: number,
): number[] {
  const daily = dailySeries(data, metric, days, end)
  const endDay = new Date(end)
  endDay.setHours(0, 0, 0, 0)
  const windowStart = endDay.getTime() - (days - 1) * DAY
  const stamps: Array<number | null> =
    metric === 'users'
      ? data.users.map((u) => parseTime(u.joinedAt))
      : data[metric].map((r) => parseTime(r.createdAt))
  let running = stamps.filter((t) => t !== null && t < windowStart).length
  return daily.map((d) => (running += d))
}

/** Most recent activity at or before `asOf`, newest first. */
export function activityAt(
  data: AdminTimelineData,
  asOf: number,
  limit = 12,
): TimelineActivity[] {
  const rows: TimelineActivity[] = []
  for (const u of data.users) {
    const at = parseTime(u.joinedAt)
    if (at !== null && at <= asOf)
      rows.push({ id: `u-${u.id}`, kind: 'users', label: u.name, detail: 'Joined NeighborMart', at })
  }
  for (const l of data.listings) {
    const at = parseTime(l.createdAt)
    if (at !== null && at <= asOf)
      rows.push({
        id: `l-${l.id}`,
        kind: 'listings',
        label: l.title,
        detail: `Listing · ${l.status}`,
        at,
      })
  }
  for (const r of data.requests) {
    const at = parseTime(r.createdAt)
    if (at !== null && at <= asOf)
      rows.push({ id: `r-${r.id}`, kind: 'requests', label: 'Deal request', detail: r.status, at })
  }
  for (const r of data.reports) {
    const at = parseTime(r.createdAt)
    if (at !== null && at <= asOf)
      rows.push({
        id: `rep-${r.id}`,
        kind: 'reports',
        label: 'Report filed',
        detail: `${r.reason ?? 'report'} · ${r.status}`,
        at,
      })
  }
  for (const b of data.bookings) {
    const at = parseTime(b.createdAt)
    if (at !== null && at <= asOf)
      rows.push({
        id: `b-${b.id}`,
        kind: 'bookings',
        label: b.serviceName ?? 'Service booking',
        detail: b.status,
        at,
      })
  }
  return rows.sort((a, b) => b.at - a.at).slice(0, limit)
}

/** Earliest dated record, or null when nothing is dated. */
export function earliestTime(data: AdminTimelineData): number | null {
  const all = [
    ...data.users.map((u) => parseTime(u.joinedAt)),
    ...data.listings.map((l) => parseTime(l.createdAt)),
    ...data.requests.map((r) => parseTime(r.createdAt)),
    ...data.reports.map((r) => parseTime(r.createdAt)),
    ...data.bookings.map((b) => parseTime(b.createdAt)),
  ].filter((t): t is number => t !== null)
  return all.length ? Math.min(...all) : null
}
