import { describe, expect, it } from 'vitest'
import type { AdminTimelineData } from '@/types'
import { activityAt, cumulativeSeries, dailySeries, snapshotAt } from './adminTimeline'

const DAY = 24 * 3600 * 1000
const NOW = new Date('2026-12-17T12:00:00Z').getTime()
const iso = (daysAgo: number) => new Date(NOW - daysAgo * DAY).toISOString()

const data: AdminTimelineData = {
  users: [
    { id: 'u1', name: 'Admin', role: 'admin', joinedAt: iso(40) },
    { id: 'u2', name: 'Maya', role: 'member', joinedAt: iso(5) },
    { id: 'u3', name: 'Undated', role: 'member' },
  ],
  listings: [
    { id: 'l1', title: 'Drill', section: 'items', status: 'active', createdAt: iso(10) },
    { id: 'l2', title: 'Car', section: 'vehicles', status: 'paused', createdAt: iso(1) },
  ],
  requests: [{ id: 'r1', status: 'approved', createdAt: iso(3) }],
  reports: [{ id: 'rep1', status: 'open', reason: 'spam', createdAt: iso(2) }],
  bookings: [{ id: 'b1', serviceName: 'Car Inspection', status: 'requested', createdAt: iso(0) }],
}

describe('adminTimeline snapshotAt', () => {
  it('rewinds counters to the selected date', () => {
    const past = snapshotAt(data, NOW - 7 * DAY)
    expect(past.users).toBe(1)
    expect(past.listings).toBe(1)
    expect(past.requests).toBe(0)
    expect(past.bookings).toBe(0)
    const now = snapshotAt(data, NOW)
    expect(now.users).toBe(2)
    expect(now.listings).toBe(2)
    expect(now.activeListings).toBe(1)
    expect(now.activeDeals).toBe(1)
    expect(now.openReports).toBe(1)
    expect(now.admins).toBe(1)
    expect(now.listingsBySection.items).toBe(1)
  })

  it('counts undated records instead of guessing', () => {
    expect(snapshotAt(data, NOW).undated).toBe(1)
  })
})

describe('adminTimeline series + activity', () => {
  it('daily and cumulative series agree', () => {
    const daily = dailySeries(data, 'listings', 30, NOW)
    expect(daily.reduce((a, b) => a + b, 0)).toBe(2)
    const cumulative = cumulativeSeries(data, 'users', 30, NOW)
    expect(cumulative[cumulative.length - 1]).toBe(2)
    expect(cumulative[0]).toBe(1) // admin joined before the window
  })

  it('activity is newest-first and respects the playhead', () => {
    const rows = activityAt(data, NOW - 4 * DAY)
    expect(rows[0].label).toBe('Maya')
    expect(rows.some((r) => r.label === 'Car Inspection')).toBe(false)
  })
})
