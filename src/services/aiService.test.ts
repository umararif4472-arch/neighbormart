import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

/**
 * aiService tests — firebase/ai is fully mocked, so no network or real
 * model call ever happens. The Firebase bootstrap is mocked to the
 * unconfigured (mock-mode) state, which exercises the local daily-cap
 * window; the live path shares the same checkWindow math via
 * live/rateLimit.bumpAiAnalysisQuota.
 */

const generateContent = vi.hoisted(() => vi.fn())
/** Every model id getGenerativeModel was asked for, in creation order. */
const requestedModels = vi.hoisted(() => [] as string[])

vi.mock('firebase/ai', () => ({
  getAI: vi.fn(() => ({})),
  getGenerativeModel: vi.fn((_ai: unknown, config: { model: string }) => {
    requestedModels.push(config.model)
    return { generateContent }
  }),
  GoogleAIBackend: class GoogleAIBackend {},
  Schema: {
    object: vi.fn(() => ({})),
    string: vi.fn(() => ({})),
    enumString: vi.fn(() => ({})),
    array: vi.fn(() => ({})),
    number: vi.fn(() => ({})),
  },
}))

vi.mock('./firebase', () => ({
  isFirebaseConfigured: false,
  getFirebaseApp: vi.fn(() => ({})),
  getFirebaseAppCheck: vi.fn(async () => null),
  getFirebaseAuth: vi.fn(() => ({ currentUser: null })),
  getDb: vi.fn(() => ({})),
  getFirebaseStorage: vi.fn(() => ({})),
  getFirebaseAnalytics: vi.fn(async () => null),
}))

import {
  AI_TEXT_MODEL,
  AiServiceError,
  analyzeListingPhoto,
  hashImageContent,
  mapAiError,
  parseSearchRequest,
  setAiTimingForTests,
} from './aiService'
import { getFirebaseAppCheck } from './firebase'

function modelReplies(payload: unknown) {
  const text = typeof payload === 'string' ? payload : JSON.stringify(payload)
  generateContent.mockResolvedValue({ response: { text: () => text } })
}

const VALID = {
  title: 'Cordless Drill — Bosch 12V',
  description:
    'Bosch 12V cordless drill in working order. Battery holds a full charge and the chuck is tight.',
  section: 'items',
  category: 'Tools',
  condition: 'Good',
  visibleDamage: ['Light scuff on the handle'],
  suggestedPricePkr: 6500,
}

let imageSeq = 0
/** A distinct fake image per call so the result cache never collides. */
function freshImage() {
  imageSeq += 1
  return {
    imageBase64: `fake-base64-image-${imageSeq}-${'x'.repeat(imageSeq * 977)}`,
    mimeType: 'image/jpeg',
  }
}

beforeEach(() => {
  generateContent.mockReset()
})

describe('analyzeListingPhoto', () => {
  it('returns a validated suggestion for a well-formed JSON reply', async () => {
    modelReplies(VALID)
    const suggestion = await analyzeListingPhoto(freshImage(), 'user-valid')
    expect(suggestion).toEqual({
      title: VALID.title,
      description: VALID.description,
      section: 'items',
      category: 'Tools',
      condition: 'Good',
      visibleDamage: ['Light scuff on the handle'],
      suggestedPricePkr: 6500,
    })
    expect(generateContent).toHaveBeenCalledTimes(1)
    // App Check is initialized before the first model call (no-op here —
    // the mock returns null because no site key is configured).
    expect(getFirebaseAppCheck).toHaveBeenCalled()
  })

  it('parses JSON wrapped in markdown code fences', async () => {
    modelReplies('```json\n' + JSON.stringify(VALID) + '\n```')
    const suggestion = await analyzeListingPhoto(freshImage(), 'user-fences')
    expect(suggestion.title).toBe(VALID.title)
    expect(suggestion.category).toBe('Tools')
  })

  it('coerces invalid section, category and condition to safe defaults', async () => {
    modelReplies({
      title: 'Mystery object',
      description: 'Hard to tell what this is from the photo, but it looks intact.',
      section: 'spaceships',
      category: 'Rocket parts',
      condition: 'Minty fresh',
      visibleDamage: ['scratch', 42, null],
      suggestedPricePkr: -50,
    })
    const suggestion = await analyzeListingPhoto(freshImage(), 'user-coerce')
    expect(suggestion.section).toBe('items')
    expect(suggestion.category).toBe('Other')
    expect(suggestion.condition).toBe('Good')
    expect(suggestion.visibleDamage).toEqual(['scratch'])
    expect(suggestion.suggestedPricePkr).toBeNull()
  })

  it('keeps a valid property type for the properties section', async () => {
    modelReplies({ ...VALID, section: 'properties', category: 'apartment' })
    const suggestion = await analyzeListingPhoto(freshImage(), 'user-property')
    expect(suggestion.section).toBe('properties')
    expect(suggestion.category).toBe('apartment')
  })

  it('throws a friendly AiServiceError for malformed JSON', async () => {
    modelReplies('Sorry, I cannot see that image at all!')
    await expect(analyzeListingPhoto(freshImage(), 'user-malformed')).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'invalid-response',
    })
    await expect(analyzeListingPhoto(freshImage(), 'user-malformed')).rejects.toBeInstanceOf(
      AiServiceError,
    )
  })

  it('enforces the daily cap BEFORE any model call once exhausted', async () => {
    modelReplies(VALID)
    const user = 'user-capped'
    await analyzeListingPhoto(freshImage(), user)
    await analyzeListingPhoto(freshImage(), user)
    await analyzeListingPhoto(freshImage(), user)
    expect(generateContent).toHaveBeenCalledTimes(3)
    await expect(analyzeListingPhoto(freshImage(), user)).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'rate-limited',
    })
    await expect(analyzeListingPhoto(freshImage(), user)).rejects.toThrow(
      /3 free AI photo analyses/,
    )
    // Still exactly 3 model calls — the cap stopped the 4th and 5th.
    expect(generateContent).toHaveBeenCalledTimes(3)
  })

  it('serves a repeated photo from cache without a second model call', async () => {
    modelReplies(VALID)
    const image = freshImage()
    const first = await analyzeListingPhoto(image, 'user-cache')
    const second = await analyzeListingPhoto(image, 'user-cache')
    expect(second).toEqual(first)
    expect(generateContent).toHaveBeenCalledTimes(1)
  })

  it('wraps model failures in a friendly AiServiceError', async () => {
    // A non-overload failure: no retry, generic friendly mapping.
    // (503s are overload-class now — covered by the resilience tests.)
    generateContent.mockRejectedValue(new Error('400 invalid argument'))
    await expect(analyzeListingPhoto(freshImage(), 'user-failure')).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'unavailable',
    })
    expect(generateContent).toHaveBeenCalledTimes(1)
  })
})

describe('analyzeListingPhoto resilience (overload retry + Lite fallback)', () => {
  let restoreTiming: () => void
  beforeEach(() => {
    restoreTiming = setAiTimingForTests({ retryDelayMs: 1 })
  })
  afterEach(() => {
    restoreTiming()
  })

  const overloadError = () =>
    new Error('503 Service Unavailable: This model is currently experiencing high demand.')

  it('retries once on an overload failure and returns the result, cap charged once', async () => {
    generateContent.mockImplementationOnce(() => Promise.reject(overloadError()))
    modelReplies(VALID)
    const user = 'user-retry'
    const suggestion = await analyzeListingPhoto(freshImage(), user)
    expect(suggestion.title).toBe(VALID.title)
    expect(generateContent).toHaveBeenCalledTimes(2)

    // The cap was consumed ONCE for that tap despite two model calls:
    // two more taps fit the daily 3, the fourth is refused.
    await analyzeListingPhoto(freshImage(), user)
    await analyzeListingPhoto(freshImage(), user)
    await expect(analyzeListingPhoto(freshImage(), user)).rejects.toMatchObject({
      code: 'rate-limited',
    })
  })

  it('falls back to Flash-Lite after two overload failures on Flash', async () => {
    generateContent.mockImplementationOnce(() => Promise.reject(overloadError()))
    generateContent.mockImplementationOnce(() => Promise.reject(overloadError()))
    modelReplies(VALID)
    const suggestion = await analyzeListingPhoto(freshImage(), 'user-fallback')
    expect(suggestion.title).toBe(VALID.title)
    expect(generateContent).toHaveBeenCalledTimes(3)
    // The third attempt created the Flash-Lite model.
    expect(requestedModels).toContain(AI_TEXT_MODEL)
  })

  it('does NOT retry or fall back on an App Check failure', async () => {
    generateContent.mockRejectedValue(
      Object.assign(new Error('Forbidden: App Check token invalid'), { status: 403 }),
    )
    await expect(analyzeListingPhoto(freshImage(), 'user-appcheck')).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'app-check',
    })
    await expect(analyzeListingPhoto(freshImage(), 'user-appcheck')).rejects.toThrow(
      /Browser verification failed/,
    )
    expect(generateContent).toHaveBeenCalledTimes(2) // one per tap, never retried
  })

  it('surfaces the overload message when every attempt is overloaded', async () => {
    generateContent.mockRejectedValue(overloadError())
    await expect(analyzeListingPhoto(freshImage(), 'user-overloaded')).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'overloaded',
    })
    await expect(analyzeListingPhoto(freshImage(), 'user-overloaded')).rejects.toThrow(
      /overloaded right now/,
    )
    // Flash + Flash retry + Lite fallback = 3 attempts per tap.
    expect(generateContent).toHaveBeenCalledTimes(6)
  })
})

describe('parseSearchRequest', () => {
  const SEARCH_REPLY = {
    section: 'items',
    category: 'Tools',
    dealType: 'borrow',
    maxBudgetPkr: 2000,
    keywords: ['drill', 'wall'],
  }

  it('maps a well-formed reply to validated filters', async () => {
    modelReplies(SEARCH_REPLY)
    const filters = await parseSearchRequest(
      'I need a drill to borrow under Rs 2,000',
      'search-valid',
    )
    expect(filters).toEqual({
      section: 'items',
      category: 'Tools',
      dealType: 'borrow',
      maxBudgetPkr: 2000,
      keywords: ['drill', 'wall'],
    })
    expect(generateContent).toHaveBeenCalledTimes(1)
  })

  it('coerces invalid enums and junk values to null / cleaned keywords', async () => {
    modelReplies({
      section: 'moon',
      category: 'Rocket parts',
      dealType: 'steal',
      maxBudgetPkr: -50,
      keywords: ['drill', '', 42, 'drill', 'x'.repeat(60)],
    })
    const filters = await parseSearchRequest('anything', 'search-coerce')
    expect(filters.section).toBeNull()
    expect(filters.category).toBeNull()
    expect(filters.dealType).toBeNull()
    expect(filters.maxBudgetPkr).toBeNull()
    expect(filters.keywords).toEqual(['drill', 'x'.repeat(24)])
  })

  it('drops a category that does not belong to the parsed section', async () => {
    modelReplies({ section: 'items', category: 'house', keywords: [] })
    const filters = await parseSearchRequest('a house', 'search-category')
    expect(filters.section).toBe('items')
    expect(filters.category).toBeNull()
  })

  it('throws a friendly AiServiceError for malformed JSON', async () => {
    modelReplies('I cannot parse that, sorry!')
    await expect(parseSearchRequest('a drill', 'search-malformed')).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'invalid-response',
    })
  })

  it('enforces the 20/day search cap BEFORE any model call once exhausted', async () => {
    modelReplies(SEARCH_REPLY)
    const user = 'search-capped'
    for (let i = 0; i < 20; i++) {
      await parseSearchRequest('a drill to borrow', user)
    }
    expect(generateContent).toHaveBeenCalledTimes(20)
    await expect(parseSearchRequest('a drill to borrow', user)).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'rate-limited',
    })
    await expect(parseSearchRequest('a drill to borrow', user)).rejects.toThrow(
      /20 free AI searches/,
    )
    expect(generateContent).toHaveBeenCalledTimes(20)
  })

  it('runs uncapped when signed out (no userId, mock mode)', async () => {
    modelReplies(SEARCH_REPLY)
    for (let i = 0; i < 3; i++) {
      const filters = await parseSearchRequest('a drill to borrow')
      expect(filters.dealType).toBe('borrow')
    }
    expect(generateContent).toHaveBeenCalledTimes(3)
  })

  it('maps a quota 429 to the quota message (after the Lite retry)', async () => {
    generateContent.mockRejectedValue(
      Object.assign(new Error('Quota exceeded for metric: generate_content'), { status: 429 }),
    )
    await expect(parseSearchRequest('a drill', 'search-quota')).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'rate-limited',
    })
    await expect(parseSearchRequest('a drill', 'search-quota')).rejects.toThrow(
      /free AI quota for today is finished/,
    )
  })

  it('times out a hung model call and reports overload', async () => {
    const restore = setAiTimingForTests({ timeoutMs: 30, retryDelayMs: 1 })
    try {
      generateContent.mockImplementation(() => new Promise(() => {}))
      await expect(parseSearchRequest('a drill', 'search-timeout')).rejects.toMatchObject({
        name: 'AiServiceError',
        code: 'overloaded',
      })
      // Two Lite attempts, each cut off by the timeout.
      expect(generateContent).toHaveBeenCalledTimes(2)
    } finally {
      restore()
    }
  })
})

describe('mapAiError', () => {
  it('maps App Check / 403 failures to the browser-verification message', () => {
    const mapped = mapAiError(
      Object.assign(new Error('Forbidden'), { status: 403, code: 'app-check' }),
    )
    expect(mapped.code).toBe('app-check')
    expect(mapped.message).toMatch(/Browser verification failed/)
  })

  it('maps quota exhaustion to the quota message', () => {
    const mapped = mapAiError(new Error('429 RESOURCE_EXHAUSTED: Quota exceeded'))
    expect(mapped.code).toBe('rate-limited')
    expect(mapped.message).toMatch(/free AI quota for today is finished/)
  })

  it('maps overload / 503 to the overload message', () => {
    const mapped = mapAiError(new Error('503 UNAVAILABLE: high demand, overloaded prefill queue'))
    expect(mapped.code).toBe('overloaded')
    expect(mapped.message).toMatch(/overloaded right now/)
  })

  it('maps a missing model to the unavailable message', () => {
    const mapped = mapAiError(new Error('404 Not Found: model gemini-nope was not found'))
    expect(mapped.code).toBe('unavailable')
    expect(mapped.message).toMatch(/AI search is unavailable right now/)
  })

  it('falls back to the generic friendly message for anything else', () => {
    const mapped = mapAiError(new Error('something unexpected exploded'))
    expect(mapped.code).toBe('unavailable')
    expect(mapped.message).toMatch(/not available right now/)
  })

  it('passes AiServiceErrors through untouched', () => {
    const original = new AiServiceError('invalid-response', 'keep me')
    expect(mapAiError(original)).toBe(original)
  })
})

describe('hashImageContent', () => {
  it('is stable for identical content and differs for different content', () => {
    expect(hashImageContent('abc123')).toBe(hashImageContent('abc123'))
    expect(hashImageContent('abc123')).not.toBe(hashImageContent('abc124'))
    expect(hashImageContent('abc123')).not.toBe(hashImageContent('abc1234'))
  })
})
