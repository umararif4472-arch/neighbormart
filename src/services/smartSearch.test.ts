import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { Listing } from '@/types'
import type { AiSearchFilters } from './aiService'

/**
 * smartSearch tests — the listings page fetch is mocked, so the
 * relaxation ladder and the Fuse fallback run against fixtures.
 * (Mock backend mode: isFirebaseConfigured is false in tests, so
 * smartSearch reads through the mock listings module mocked here.)
 */

vi.mock('./listings', () => ({ getListingsPage: vi.fn() }))

import { getListingsPage } from './listings'
import { fuzzyMatchListings, matchesCategory, planRelaxation, runSmartSearch } from './smartSearch'

const mockGetListingsPage = vi.mocked(getListingsPage)

function itemListing(
  id: string,
  overrides: {
    title?: string
    description?: string
    listingType?: 'borrow' | 'rent' | 'sell'
    price?: number
    category?: string
  } = {},
): Listing {
  return {
    id,
    ownerId: 'u-x',
    section: 'items',
    listingType: overrides.listingType ?? 'borrow',
    title: overrides.title ?? `Listing ${id}`,
    description: overrides.description ?? 'A test listing.',
    price: overrides.price ?? 0,
    currency: 'PKR',
    priceUnit: 'fixed',
    negotiable: false,
    photos: [],
    location: { lat: 31.5, lng: 74.3, city: 'Lahore', area: 'DHA' },
    status: 'active',
    createdAt: '2026-12-01T00:00:00.000Z',
    updatedAt: '2026-12-01T00:00:00.000Z',
    views: 0,
    details: {
      category: overrides.category ?? 'Tools',
      condition: 'Good',
      depositAmount: null,
      maxDurationDays: 7,
      pickupPreference: 'either',
      pickupInstructions: 'Porch pickup.',
    },
  } as Listing
}

function pageOf(items: Listing[]) {
  return { items, nextCursor: null, hasMore: false }
}

const NO_FILTERS: AiSearchFilters = {
  section: null,
  category: null,
  dealType: null,
  maxBudgetPkr: null,
  keywords: [],
}

beforeEach(() => {
  mockGetListingsPage.mockReset()
})

describe('planRelaxation', () => {
  it('builds the full ladder in order: ×1.5 budget, drop budget, drop deal, drop category', () => {
    const steps = planRelaxation({
      section: 'items',
      category: 'Tools',
      dealType: 'borrow',
      maxBudgetPkr: 2000,
      keywords: ['drill'],
    })
    expect(steps).toHaveLength(5)
    expect(steps[0].note).toBeNull()
    expect(steps[0].filters.maxBudgetPkr).toBe(2000)
    expect(steps[1].filters.maxBudgetPkr).toBe(3000)
    expect(steps[1].note).toMatch(/Rs 2,000/)
    expect(steps[1].note).toMatch(/Rs 3,000/)
    expect(steps[2].filters.maxBudgetPkr).toBeNull()
    expect(steps[2].note).toMatch(/all prices/)
    expect(steps[3].filters.dealType).toBeNull()
    expect(steps[3].note).toMatch(/Nothing free to borrow/)
    expect(steps[4].filters.category).toBeNull()
    expect(steps[4].note).toMatch(/all categories/)
    // Section and keywords are never relaxed away.
    expect(steps[4].filters.section).toBe('items')
    expect(steps[4].filters.keywords).toEqual(['drill'])
  })

  it('only includes steps for dimensions that were set', () => {
    expect(planRelaxation(NO_FILTERS)).toHaveLength(1)
    expect(planRelaxation({ ...NO_FILTERS, maxBudgetPkr: 500 })).toHaveLength(3)
    expect(planRelaxation({ ...NO_FILTERS, dealType: 'rent' })).toHaveLength(2)
    expect(planRelaxation({ ...NO_FILTERS, category: 'Tools' })).toHaveLength(2)
  })
})

describe('matchesCategory', () => {
  it('matches items categories case-insensitively and treats null as any', () => {
    const drill = itemListing('a', { category: 'Tools' })
    expect(matchesCategory(drill, 'Tools')).toBe(true)
    expect(matchesCategory(drill, 'tools')).toBe(true)
    expect(matchesCategory(drill, 'Kitchen')).toBe(false)
    expect(matchesCategory(drill, null)).toBe(true)
  })
})

describe('fuzzyMatchListings', () => {
  const fixtures = [
    itemListing('drill', {
      title: 'Cordless Drill — Bosch 12V',
      description: 'Strong drill for walls.',
    }),
    itemListing('ladder', { title: 'Aluminium Ladder 8ft', description: 'Sturdy ladder.' }),
    itemListing('tent', {
      title: 'Camping Tent for 4',
      description: 'Family tent, used twice.',
      category: 'Outdoor & Camping',
    }),
  ]

  it('finds the drill from a typo keyword, best match first', () => {
    const hits = fuzzyMatchListings(fixtures, ['dril'])
    expect(hits.length).toBeGreaterThan(0)
    expect(hits[0].id).toBe('drill')
  })

  it('returns nothing for unrelated keywords or no keywords', () => {
    expect(fuzzyMatchListings(fixtures, ['xylophone'])).toEqual([])
    expect(fuzzyMatchListings(fixtures, [])).toEqual([])
  })
})

describe('runSmartSearch', () => {
  it('returns exact matches without relaxing when there are enough', async () => {
    const listings = [
      itemListing('d1', { title: 'Drill A' }),
      itemListing('d2', { title: 'Drill B' }),
      itemListing('d3', { title: 'Drill C' }),
      itemListing('d4', { title: 'Drill D' }),
    ]
    mockGetListingsPage.mockResolvedValue(pageOf(listings))
    const result = await runSmartSearch({
      section: 'items',
      category: 'Tools',
      dealType: 'borrow',
      maxBudgetPkr: null,
      keywords: ['drill'],
    })
    expect(result.listings).toHaveLength(4)
    expect(result.relaxedNotes).toEqual([])
    expect(result.usedFuzzy).toBe(false)
    expect(mockGetListingsPage).toHaveBeenCalledTimes(1)
  })

  it('relaxes the budget ×1.5 and narrates it when the exact price finds nothing', async () => {
    const listings = [
      itemListing('r1', { title: 'Drill X', listingType: 'rent', price: 2500 }),
      itemListing('r2', { title: 'Drill Y', listingType: 'rent', price: 2500 }),
      itemListing('r3', { title: 'Drill Z', listingType: 'rent', price: 2800 }),
    ]
    mockGetListingsPage.mockResolvedValue(pageOf(listings))
    const result = await runSmartSearch({
      section: 'items',
      category: 'Tools',
      dealType: 'rent',
      maxBudgetPkr: 2000,
      keywords: ['drill'],
    })
    expect(result.listings).toHaveLength(3)
    expect(result.usedFuzzy).toBe(false)
    expect(result.relaxedNotes).toHaveLength(1)
    expect(result.relaxedNotes[0]).toMatch(/Rs 3,000/)
  })

  it('keeps the best thin result and its notes instead of falling to fuzzy', async () => {
    const forSale = itemListing('s1', { title: 'Drill for sale', listingType: 'sell', price: 9000 })
    // Behave like the real service: section/deal type filter in the query.
    mockGetListingsPage.mockImplementation((query) =>
      Promise.resolve(
        pageOf(
          [forSale].filter(
            (l) =>
              (query?.listingType == null ||
                query.listingType === 'all' ||
                l.listingType === query.listingType) &&
              (query?.section == null || query.section === 'all' || l.section === query.section),
          ),
        ),
      ),
    )
    const result = await runSmartSearch({
      section: 'items',
      category: 'Tools',
      dealType: 'borrow',
      maxBudgetPkr: null,
      keywords: ['drill'],
    })
    expect(result.listings).toHaveLength(1)
    expect(result.listings[0].id).toBe('s1')
    expect(result.usedFuzzy).toBe(false)
    expect(result.relaxedNotes.some((n) => /Nothing free to borrow/.test(n))).toBe(true)
  })

  it('falls back to fuzzy matching when exact matching finds nothing at all', async () => {
    const fixtures = [
      itemListing('drill', { title: 'Cordless Drill — Bosch 12V', description: 'Strong drill.' }),
      itemListing('ladder', { title: 'Aluminium Ladder 8ft', description: 'Sturdy ladder.' }),
    ]
    mockGetListingsPage.mockImplementation((query) =>
      Promise.resolve(pageOf(query?.pageSize === 100 ? fixtures : [])),
    )
    const result = await runSmartSearch({
      section: 'items',
      category: 'Tools',
      dealType: null,
      maxBudgetPkr: null,
      keywords: ['dril'],
    })
    expect(result.usedFuzzy).toBe(true)
    expect(result.listings.length).toBeGreaterThan(0)
    expect(result.listings[0].id).toBe('drill')
  })

  it('returns an honest empty result when nothing matches anywhere', async () => {
    mockGetListingsPage.mockResolvedValue(pageOf([]))
    const result = await runSmartSearch({
      section: 'items',
      category: null,
      dealType: null,
      maxBudgetPkr: null,
      keywords: ['hoverboard'],
    })
    expect(result.listings).toEqual([])
    expect(result.usedFuzzy).toBe(false)
  })
})
