import { beforeEach, describe, expect, it, vi } from 'vitest'

/**
 * aiService tests — firebase/ai is fully mocked, so no network or real
 * model call ever happens. The Firebase bootstrap is mocked to the
 * unconfigured (mock-mode) state, which exercises the local daily-cap
 * window; the live path shares the same checkWindow math via
 * live/rateLimit.bumpAiAnalysisQuota.
 */

const generateContent = vi.hoisted(() => vi.fn())

vi.mock('firebase/ai', () => ({
  getAI: vi.fn(() => ({})),
  getGenerativeModel: vi.fn(() => ({ generateContent })),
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

import { AiServiceError, analyzeListingPhoto, hashImageContent } from './aiService'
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
  return { imageBase64: `fake-base64-image-${imageSeq}-${'x'.repeat(imageSeq * 977)}`, mimeType: 'image/jpeg' }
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
    generateContent.mockRejectedValue(new Error('503 upstream exploded'))
    await expect(analyzeListingPhoto(freshImage(), 'user-failure')).rejects.toMatchObject({
      name: 'AiServiceError',
      code: 'unavailable',
    })
  })
})

describe('hashImageContent', () => {
  it('is stable for identical content and differs for different content', () => {
    expect(hashImageContent('abc123')).toBe(hashImageContent('abc123'))
    expect(hashImageContent('abc123')).not.toBe(hashImageContent('abc124'))
    expect(hashImageContent('abc123')).not.toBe(hashImageContent('abc1234'))
  })
})
