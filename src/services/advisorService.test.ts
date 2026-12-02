import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { Listing } from '@/types'
import type { AdvisorRequirements } from './advisorService'

/**
 * Advisor tests — the listings fetch and the model call are mocked, so
 * the budget parser, validation, session merging, ranking and the
 * three scenarios run against fixtures. (Mock backend mode:
 * isFirebaseConfigured is false in tests.)
 */

vi.mock('./listings', () => ({ getListingsPage: vi.fn() }))
vi.mock('./aiService', async (importOriginal) => {
  const orig = await importOriginal<typeof import('./aiService')>()
  return { ...orig, generateAdvisorModelText: vi.fn() }
})

import { generateAdvisorModelText } from './aiService'
import { getListingsPage } from './listings'
import {
  EMPTY_ADVISOR_REQUIREMENTS,
  advisorMissing,
  mergeAdvisorRequirements,
  normalizeBudgetExpression,
  parseAdvisorRequest,
  rankAdvisorResults,
  runAdvisorSearch,
  validateAdvisorRequirements,
} from './advisorService'

const mockGetListingsPage = vi.mocked(getListingsPage)
const mockModel = vi.mocked(generateAdvisorModelText)

function pageOf(items: Listing[]) {
  return { items, nextCursor: null, hasMore: false }
}

function vehicleListing(
  id: string,
  overrides: {
    title?: string
    description?: string
    price?: number
    make?: string
    model?: string
    condition?: string
    listingType?: 'borrow' | 'rent' | 'sell'
    area?: string
  } = {},
): Listing {
  return {
    id,
    ownerId: 'u-x',
    section: 'vehicles',
    listingType: overrides.listingType ?? 'sell',
    title: overrides.title ?? `${overrides.make ?? 'Honda'} ${overrides.model ?? 'CD 70'}`,
    description: overrides.description ?? 'A test vehicle listing.',
    price: overrides.price ?? 125_000,
    currency: 'PKR',
    priceUnit: 'fixed',
    negotiable: false,
    photos: [],
    location: { lat: 31.5, lng: 74.3, city: 'Lahore', area: overrides.area ?? 'DHA' },
    status: 'active',
    createdAt: '2026-12-01T00:00:00.000Z',
    updatedAt: '2026-12-01T00:00:00.000Z',
    views: 0,
    details: {
      make: overrides.make ?? 'Honda',
      model: overrides.model ?? 'CD 70',
      year: 2023,
      mileageKm: 12_000,
      fuelType: 'petrol',
      transmission: 'manual',
      condition: overrides.condition ?? 'Good',
      withDriver: false,
      registrationCity: 'Lahore',
    },
  } as Listing
}

const BIKE_REQUEST: AdvisorRequirements = {
  ...EMPTY_ADVISOR_REQUIREMENTS,
  section: 'vehicles',
  category: 'Honda CD 70',
  dealType: 'sell',
  maxBudgetPkr: 130_000,
  purpose: 'daily commuting',
  mustHaves: ['fuel average'],
  language: 'roman-ur',
  keywords: ['bike'],
}

beforeEach(() => {
  mockGetListingsPage.mockReset()
  mockModel.mockReset()
})

describe('normalizeBudgetExpression', () => {
  it('parses lakh expressions, decimal and word forms', () => {
    expect(normalizeBudgetExpression('mera budget 1.3 lakh hai')).toBe(130_000)
    expect(normalizeBudgetExpression('budget 1.3 lac')).toBe(130_000)
    expect(normalizeBudgetExpression('do lakh')).toBe(200_000)
    expect(normalizeBudgetExpression('2 lakh')).toBe(200_000)
    expect(normalizeBudgetExpression('ek lakh')).toBe(100_000)
  })

  it('parses the sawa / dedh / adha idioms', () => {
    expect(normalizeBudgetExpression('sawa lakh')).toBe(125_000)
    expect(normalizeBudgetExpression('sawa do lakh')).toBe(225_000)
    expect(normalizeBudgetExpression('dedh lakh')).toBe(150_000)
    expect(normalizeBudgetExpression('adha lakh')).toBe(50_000)
    expect(normalizeBudgetExpression('ڈیڑھ لاکھ')).toBe(150_000)
  })

  it('parses crore, hazar, k-suffix and plain Rs amounts', () => {
    expect(normalizeBudgetExpression('1 crore')).toBe(10_000_000)
    expect(normalizeBudgetExpression('10 hazar aur')).toBe(10_000)
    expect(normalizeBudgetExpression('130k')).toBe(130_000)
    expect(normalizeBudgetExpression('Rs. 130,000')).toBe(130_000)
    expect(normalizeBudgetExpression('budget 130000')).toBe(130_000)
    expect(normalizeBudgetExpression('130000')).toBe(130_000)
  })

  it('returns null when no budget is stated — and never misfires on plain words', () => {
    expect(normalizeBudgetExpression('mujhe bike chahiye')).toBeNull()
    expect(normalizeBudgetExpression('black laptop chahiye')).toBeNull()
    expect(normalizeBudgetExpression('model 2020 wali bike')).toBeNull()
    expect(normalizeBudgetExpression('')).toBeNull()
  })
})

describe('validateAdvisorRequirements', () => {
  it('keeps valid fields and coerces the rest to safe values', () => {
    const out = validateAdvisorRequirements(
      {
        section: 'vehicles',
        category: 'Honda CD 70',
        dealType: 'sell',
        maxBudgetPkr: 130_000,
        purpose: 'daily commuting',
        mustHaves: ['fuel average'],
        preferences: ['low maintenance'],
        conditionPreference: 'Good',
        locationText: 'DHA',
        language: 'roman-ur',
        keywords: ['bike'],
        followUpQuestion: null,
      },
      'mera budget 1.3 lakh hai',
    )
    expect(out.section).toBe('vehicles')
    expect(out.category).toBe('Honda CD 70')
    expect(out.maxBudgetPkr).toBe(130_000)
    expect(out.mustHaves).toEqual(['fuel average'])
    expect(out.language).toBe('roman-ur')
  })

  it('drops an invalid section/dealType and detects Urdu script', () => {
    const out = validateAdvisorRequirements(
      { section: 'spaceships', dealType: 'steal', maxBudgetPkr: -5 },
      'میرا بجٹ ڈیڑھ لاکھ ہے',
    )
    expect(out.section).toBeNull()
    expect(out.dealType).toBeNull()
    expect(out.maxBudgetPkr).toBeNull()
    expect(out.language).toBe('ur')
  })
})

describe('advisorMissing + session merging', () => {
  it('flags a missing category first, then a missing budget', () => {
    expect(advisorMissing(EMPTY_ADVISOR_REQUIREMENTS)).toBe('category')
    expect(advisorMissing({ ...EMPTY_ADVISOR_REQUIREMENTS, keywords: ['bike'] })).toBe('budget')
    expect(advisorMissing(BIKE_REQUEST)).toBeNull()
  })

  it('a follow-up that changes one field keeps everything else', () => {
    const merged = mergeAdvisorRequirements(BIKE_REQUEST, {
      ...EMPTY_ADVISOR_REQUIREMENTS,
      conditionPreference: 'Like New',
    })
    expect(merged.maxBudgetPkr).toBe(130_000)
    expect(merged.category).toBe('Honda CD 70')
    expect(merged.conditionPreference).toBe('Like New')
  })
})

describe('parseAdvisorRequest', () => {
  it('returns validated requirements and no follow-up when complete', async () => {
    mockModel.mockResolvedValue(
      JSON.stringify({
        section: 'vehicles',
        category: 'Honda CD 70',
        dealType: 'sell',
        maxBudgetPkr: 130_000,
        purpose: 'daily commuting',
        mustHaves: ['fuel average'],
        language: 'roman-ur',
        keywords: ['bike'],
      }),
    )
    const result = await parseAdvisorRequest(
      'Mera budget 1.3 lakh hai, mujhe achi average wali bike chahiye',
      null,
    )
    expect(result.missing).toBeNull()
    expect(result.followUpQuestion).toBeNull()
    expect(result.requirements.maxBudgetPkr).toBe(130_000)
    expect(result.requirements.language).toBe('roman-ur')
  })

  it('lets the local budget parser win over a wrong model number', async () => {
    mockModel.mockResolvedValue(
      JSON.stringify({ section: 'vehicles', keywords: ['bike'], maxBudgetPkr: 999_999 }),
    )
    const result = await parseAdvisorRequest('mera budget sawa lakh hai, bike chahiye', null)
    expect(result.requirements.maxBudgetPkr).toBe(125_000)
  })

  it('asks a follow-up when the category is missing', async () => {
    mockModel.mockResolvedValue(JSON.stringify({}))
    const result = await parseAdvisorRequest('mujhe kuch acha sa chahiye', null)
    expect(result.missing).toBe('category')
    expect(result.followUpQuestion).toBeTruthy()
  })

  it('asks a follow-up when only the budget is missing', async () => {
    mockModel.mockResolvedValue(
      JSON.stringify({ section: 'vehicles', category: 'Honda CD 70', keywords: ['bike'] }),
    )
    const result = await parseAdvisorRequest('mujhe Honda CD 70 chahiye', null)
    expect(result.missing).toBe('budget')
    expect(result.followUpQuestion).toBeTruthy()
  })

  it('treats "10 hazar aur barha doon" as a budget raise, not a new budget', async () => {
    mockModel.mockResolvedValue(JSON.stringify({}))
    const result = await parseAdvisorRequest('agar 10 hazar aur barha doon to?', BIKE_REQUEST)
    expect(result.requirements.maxBudgetPkr).toBe(140_000)
    expect(result.requirements.category).toBe('Honda CD 70')
  })

  it('clears the condition preference on "used bhi chalegi"', async () => {
    mockModel.mockResolvedValue(JSON.stringify({}))
    const previous: AdvisorRequirements = { ...BIKE_REQUEST, conditionPreference: 'New' }
    const result = await parseAdvisorRequest('used bhi chalegi, bas condition achi ho', previous)
    expect(result.requirements.conditionPreference).toBeNull()
    expect(result.requirements.maxBudgetPkr).toBe(130_000)
  })
})

describe('rankAdvisorResults', () => {
  it('EXCLUDES an over-budget listing even when it is otherwise perfect', () => {
    const perfectButPricey = vehicleListing('pricey', {
      price: 185_000,
      description: 'Perfect bike, fuel average excellent, daily commuting dream.',
    })
    const within = vehicleListing('within', { price: 125_000 })
    const ranked = rankAdvisorResults([perfectButPricey, within], BIKE_REQUEST)
    expect(ranked.map((r) => r.listing.id)).toEqual(['within'])
  })

  it('puts the best match first and builds reasons from real fields', () => {
    const strong = vehicleListing('strong', {
      price: 125_000,
      description: 'Great fuel average, ideal for daily commuting.',
    })
    const weak = vehicleListing('weak', {
      make: 'Yamaha',
      model: 'YBR 125',
      price: 129_000,
      description: 'Sporty bike.',
    })
    const ranked = rankAdvisorResults([weak, strong], BIKE_REQUEST)
    expect(ranked[0].listing.id).toBe('strong')
    expect(ranked[0].score).toBeGreaterThan(ranked[1].score)
    expect(ranked[0].reasons.join(' ')).toMatch(/Rs 125,000/)
    expect(ranked[0].reasons.join(' ')).toMatch(/130,000/)
  })
})

describe('runAdvisorSearch scenarios', () => {
  it('Scenario A: a strong in-budget match leads', async () => {
    mockGetListingsPage.mockResolvedValue(
      pageOf([
        vehicleListing('strong', {
          price: 125_000,
          description: 'Great fuel average, ideal for daily commuting.',
        }),
      ]),
    )
    const outcome = await runAdvisorSearch(BIKE_REQUEST)
    expect(outcome.scenario).toBe('A')
    expect(outcome.recommendations[0].listing.id).toBe('strong')
    expect(outcome.compromises).toEqual([])
  })

  it('Scenario B: only weak matches → alternatives with compromises named', async () => {
    mockGetListingsPage.mockResolvedValue(
      pageOf([
        vehicleListing('weak', {
          make: 'Yamaha',
          model: 'YBR 125',
          price: 120_000,
          description: 'Sporty bike, recently serviced.',
        }),
      ]),
    )
    const outcome = await runAdvisorSearch(BIKE_REQUEST)
    expect(outcome.scenario).toBe('B')
    expect(outcome.recommendations).toHaveLength(1)
    expect(outcome.compromises.length).toBeGreaterThan(0)
    expect(outcome.compromises.join(' ')).toMatch(/Honda CD 70/)
  })

  it('Scenario C (budget): the category exists but everything is over budget', async () => {
    mockGetListingsPage.mockResolvedValue(
      pageOf([vehicleListing('pricey', { price: 185_000 })]),
    )
    const outcome = await runAdvisorSearch(BIKE_REQUEST)
    expect(outcome.scenario).toBe('C')
    expect(outcome.recommendations).toEqual([])
    expect(outcome.limitingFactor).toBe('budget')
  })

  it('Scenario C (category): nothing in the category is listed at all', async () => {
    mockGetListingsPage.mockResolvedValue(pageOf([]))
    const outcome = await runAdvisorSearch(BIKE_REQUEST)
    expect(outcome.scenario).toBe('C')
    expect(outcome.limitingFactor).toBe('category')
  })
})
