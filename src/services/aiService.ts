import type { GenerativeModel } from 'firebase/ai'
import type { ListingSection } from '@/types'
import { ITEM_CATEGORIES, LISTING_SECTIONS, PROPERTY_TYPES } from '@/types'
import { AI_ANALYSIS_RATE_LIMIT, checkWindow, type WindowState } from '@/utils/rateLimit'
import { sanitizeMultiline, sanitizeText } from '@/utils/sanitize'
import { getFirebaseApp, getFirebaseAppCheck, getFirebaseAuth, isFirebaseConfigured } from './firebase'
import { bumpAiAnalysisQuota } from './live/rateLimit'
import { isApiError } from './errors'

/**
 * AI camera prototype (Phase 1, free tier only).
 *
 * One photo from the listing wizard is sent to Gemini through Firebase
 * AI Logic (Gemini Developer API backend — no API key in the client, no
 * Cloud Functions, works on the Spark plan) and comes back as a
 * structured suggestion the wizard pre-fills. Every field is validated
 * against the app's real enums before it reaches the form, the result
 * is only ever a suggestion the user reviews and edits, and ANY failure
 * surfaces as an AiServiceError with a friendly message — the manual
 * wizard flow is never affected.
 *
 * Quota reality: the free Gemini tier is a small PROJECT-WIDE daily
 * pool (roughly 20 Flash requests/day), shared by every user. So:
 *  - results are cached by photo content hash (memory + localStorage)
 *    and a cache hit never consumes quota or calls the model;
 *  - each user is capped at AI_ANALYSIS_RATE_LIMIT (3/day) via the
 *    shared rateLimits/{uid} counter doc (local window in mock mode).
 */

/**
 * Current Gemini Flash model for new free-tier projects. One-line
 * change: if the console enables a newer Flash, update this constant.
 */
export const AI_MODEL = 'gemini-3.8-flash'

export const AI_CONDITIONS = ['New', 'Like New', 'Good', 'Fair', 'Poor'] as const
export type AiCondition = (typeof AI_CONDITIONS)[number]

export interface AiListingSuggestion {
  title: string
  description: string
  section: ListingSection
  /**
   * For 'items': one of ITEM_CATEGORIES. For 'properties': one of
   * PROPERTY_TYPES. For 'vehicles'/'arenas': free text (those sections
   * have no category enum in validation) — the wizard may ignore it.
   */
  category: string
  condition: AiCondition
  visibleDamage: string[]
  /** Typical Lahore asking price in PKR, or null when unsure. */
  suggestedPricePkr: number | null
}

export type AiServiceErrorCode = 'rate-limited' | 'unavailable' | 'invalid-response' | 'unknown'

/** The only error shape analyzeListingPhoto throws. Never crashes callers. */
export class AiServiceError extends Error {
  readonly code: AiServiceErrorCode

  constructor(code: AiServiceErrorCode, message: string) {
    super(message)
    this.name = 'AiServiceError'
    this.code = code
  }
}

export function isAiServiceError(error: unknown): error is AiServiceError {
  return error instanceof AiServiceError
}

const LIMIT_MESSAGE =
  'You have used your 3 free AI photo analyses for today — the AI fills are capped while NeighborMart is on the free AI plan. You can still fill everything in manually, or try AI again tomorrow.'

const UNAVAILABLE_MESSAGE =
  'AI suggestions are not available right now. You can fill the details in manually — everything else works as usual.'

// ---------------------------------------------------------------------------
// Content hash + result cache
// ---------------------------------------------------------------------------

/**
 * Cheap content hash for an image: FNV-1a over the base64 length plus
 * sampled slices (start / middle / end). Not cryptographic — it only
 * needs to recognize "the same photo again" for caching.
 */
export function hashImageContent(imageBase64: string): string {
  const sample =
    imageBase64.slice(0, 4096) +
    imageBase64.slice(Math.max(0, Math.floor(imageBase64.length / 2) - 2048), Math.floor(imageBase64.length / 2) + 2048) +
    imageBase64.slice(-4096)
  let hash = 0x811c9dc5
  const input = `${imageBase64.length}:${sample}`
  for (let i = 0; i < input.length; i++) {
    hash ^= input.charCodeAt(i)
    hash = Math.imul(hash, 0x01000193)
  }
  return (hash >>> 0).toString(16).padStart(8, '0')
}

const CACHE_KEY_PREFIX = 'neighbormart:ai-suggestion:'
const memoryCache = new Map<string, AiListingSuggestion>()

function readCache(hash: string): AiListingSuggestion | null {
  const hit = memoryCache.get(hash)
  if (hit) return hit
  try {
    if (typeof localStorage === 'undefined') return null
    const raw = localStorage.getItem(CACHE_KEY_PREFIX + hash)
    if (!raw) return null
    const parsed: unknown = JSON.parse(raw)
    if (typeof parsed !== 'object' || parsed === null) return null
    const suggestion = validateAiSuggestion(parsed)
    memoryCache.set(hash, suggestion)
    return suggestion
  } catch {
    return null
  }
}

function writeCache(hash: string, suggestion: AiListingSuggestion): void {
  memoryCache.set(hash, suggestion)
  try {
    if (typeof localStorage === 'undefined') return
    localStorage.setItem(CACHE_KEY_PREFIX + hash, JSON.stringify(suggestion))
  } catch {
    // Private browsing / quota: memory cache still applies this session.
  }
}

// ---------------------------------------------------------------------------
// Usage cap
// ---------------------------------------------------------------------------

/** Mock-mode window store (no Firestore in local dev/tests). */
const memoryWindows = new Map<string, WindowState>()
const WINDOW_KEY_PREFIX = 'neighbormart:ai-window:'

function readLocalWindow(uid: string): WindowState {
  const mem = memoryWindows.get(uid)
  if (mem) return mem
  try {
    if (typeof localStorage !== 'undefined') {
      const raw = localStorage.getItem(WINDOW_KEY_PREFIX + uid)
      if (raw) {
        const parsed = JSON.parse(raw) as WindowState
        if (typeof parsed.count === 'number') return parsed
      }
    }
  } catch {
    // Fall through to a fresh window.
  }
  return { windowStart: null, count: 0 }
}

function writeLocalWindow(uid: string, state: WindowState): void {
  memoryWindows.set(uid, state)
  try {
    if (typeof localStorage !== 'undefined') {
      localStorage.setItem(WINDOW_KEY_PREFIX + uid, JSON.stringify(state))
    }
  } catch {
    // Memory copy still enforces the cap this session.
  }
}

/**
 * Consume one AI analysis from the user's daily window, or throw the
 * friendly limit error. Live mode bumps the shared rateLimits/{uid}
 * counter (rules-bounded); mock mode uses a local window.
 */
async function consumeAiQuota(uid: string): Promise<void> {
  if (isFirebaseConfigured) {
    try {
      await bumpAiAnalysisQuota(uid)
    } catch (error) {
      if (isApiError(error) && error.code === 'rate-limited') {
        throw new AiServiceError('rate-limited', LIMIT_MESSAGE)
      }
      throw new AiServiceError(
        'unavailable',
        'Could not check your daily AI limit — please try again in a moment, or fill the details in manually.',
      )
    }
    return
  }
  const decision = checkWindow(
    readLocalWindow(uid),
    new Date().toISOString(),
    AI_ANALYSIS_RATE_LIMIT.limit,
    AI_ANALYSIS_RATE_LIMIT.windowMs,
  )
  if (!decision.allowed) {
    throw new AiServiceError('rate-limited', LIMIT_MESSAGE)
  }
  writeLocalWindow(uid, { windowStart: decision.windowStart, count: decision.count })
}

function resolveUserId(explicit?: string): string {
  if (explicit) return explicit
  if (isFirebaseConfigured) {
    try {
      return getFirebaseAuth().currentUser?.uid ?? 'anonymous'
    } catch {
      return 'anonymous'
    }
  }
  return 'local-user'
}

// ---------------------------------------------------------------------------
// Response validation — the model is never trusted
// ---------------------------------------------------------------------------

function validCategoriesFor(section: ListingSection): readonly string[] {
  if (section === 'items') return ITEM_CATEGORIES
  if (section === 'properties') return PROPERTY_TYPES
  return []
}

/** Coerce an untrusted model payload into a safe, valid suggestion. */
export function validateAiSuggestion(raw: unknown): AiListingSuggestion {
  const rec = (typeof raw === 'object' && raw !== null ? raw : {}) as Record<string, unknown>

  const section: ListingSection =
    typeof rec.section === 'string' &&
    (LISTING_SECTIONS as readonly string[]).includes(rec.section)
      ? (rec.section as ListingSection)
      : 'items'

  const validCategories = validCategoriesFor(section)
  let category = typeof rec.category === 'string' ? sanitizeText(rec.category, 60) : ''
  if (validCategories.length > 0 && !validCategories.includes(category)) {
    // 'Other' is the neutral in-list fallback for items; properties take
    // the first valid type. Either way the value passes validation and
    // the user can change it in the wizard.
    category =
      section === 'items'
        ? 'Other'
        : (validCategories[0] ?? '')
  }

  const condition: AiCondition =
    typeof rec.condition === 'string' &&
    (AI_CONDITIONS as readonly string[]).includes(rec.condition)
      ? (rec.condition as AiCondition)
      : 'Good'

  const titleRaw = typeof rec.title === 'string' ? sanitizeText(rec.title, 80) : ''
  const title = titleRaw.length >= 3 ? titleRaw : 'Untitled listing'

  let description =
    typeof rec.description === 'string' ? sanitizeMultiline(rec.description, 1000) : ''
  if (description.length < 10) {
    description = `${title} — condition as shown in the photo. Message me for more details.`
  }

  const visibleDamage = Array.isArray(rec.visibleDamage)
    ? rec.visibleDamage
        .filter((d): d is string => typeof d === 'string')
        .map((d) => sanitizeText(d, 80))
        .filter(Boolean)
        .slice(0, 6)
    : []

  const priceRaw = typeof rec.suggestedPricePkr === 'number' ? rec.suggestedPricePkr : NaN
  const suggestedPricePkr =
    Number.isFinite(priceRaw) && priceRaw > 0
      ? Math.min(Math.round(priceRaw), 500_000_000)
      : null

  return { title, description, section, category, condition, visibleDamage, suggestedPricePkr }
}

/** Strip markdown code fences some models wrap JSON in, then parse. */
export function parseAiSuggestionText(text: string): AiListingSuggestion {
  const cleaned = text
    .trim()
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/, '')
    .trim()
  let parsed: unknown
  try {
    parsed = JSON.parse(cleaned)
  } catch {
    throw new AiServiceError(
      'invalid-response',
      'The AI reply could not be understood. Try again, or fill the details in manually.',
    )
  }
  return validateAiSuggestion(parsed)
}

// ---------------------------------------------------------------------------
// Model call
// ---------------------------------------------------------------------------

let modelPromise: Promise<GenerativeModel> | null = null

/**
 * The firebase/ai module is loaded dynamically on first use, so the
 * AI SDK never weighs down the main bundle — it downloads only when a
 * user actually taps "Fill details with AI".
 */
function getModel(): Promise<GenerativeModel> {
  modelPromise ??= (async () => {
    const { getAI, getGenerativeModel, GoogleAIBackend, Schema } = await import('firebase/ai')
    // App Check first (no-op when no site key is configured): if the
    // console enforces App Check for AI Logic, the token must be ready
    // before the first model call or it will be rejected.
    await getFirebaseAppCheck()
    const ai = getAI(getFirebaseApp(), { backend: new GoogleAIBackend() })
    return getGenerativeModel(ai, {
      model: AI_MODEL,
      generationConfig: {
        responseMimeType: 'application/json',
        responseSchema: Schema.object({
          properties: {
            title: Schema.string(),
            description: Schema.string(),
            section: Schema.enumString({ enum: [...LISTING_SECTIONS] }),
            category: Schema.string(),
            condition: Schema.enumString({ enum: [...AI_CONDITIONS] }),
            visibleDamage: Schema.array({ items: Schema.string() }),
            suggestedPricePkr: Schema.number(),
          },
          optionalProperties: ['suggestedPricePkr', 'visibleDamage'],
        }),
      },
    })
  })()
  return modelPromise
}

const PROMPT = [
  'You are helping a user in Lahore, Pakistan list an item on NeighborMart, a local borrow/rent/sell marketplace.',
  'Look at the photo and reply with JSON only, matching the requested schema.',
  'Fields:',
  '- title: short marketplace title, 3-80 characters, no prices or phone numbers in it.',
  `- section: exactly one of ${LISTING_SECTIONS.join(', ')}.`,
  `- category: for section "items" exactly one of ${ITEM_CATEGORIES.join(', ')}; for section "properties" exactly one of ${PROPERTY_TYPES.join(', ')}; for "vehicles" the make and model you see (e.g. "Toyota Corolla"); for "arenas" the sport or venue type.`,
  `- condition: exactly one of ${AI_CONDITIONS.join(', ')} — judge only what is visible in the photo; this is an estimate.`,
  '- visibleDamage: short phrases for any visible scratches, dents, stains, cracks or wear; empty array if none is visible.',
  '- description: 2-4 honest sentences a seller could post: what it is, notable features, and the visible condition. No invented specifications you cannot see.',
  '- suggestedPricePkr: a typical asking price in Pakistani rupees (PKR) for this item in the Lahore used market, as a plain number; use 0 if you cannot judge.',
  'Reply with the JSON object only.',
].join('\n')

export interface AnalyzeListingPhotoInput {
  /** Base64-encoded image bytes (no data: prefix). */
  imageBase64: string
  mimeType: string
}

/**
 * Analyze one listing photo and return a validated suggestion.
 * Order: cache (free, no quota) → daily cap → model call.
 * Throws AiServiceError on every failure path.
 */
export async function analyzeListingPhoto(
  input: AnalyzeListingPhotoInput,
  userId?: string,
): Promise<AiListingSuggestion> {
  if (!input.imageBase64) {
    throw new AiServiceError('invalid-response', 'That photo could not be read — try another one.')
  }
  const hash = hashImageContent(input.imageBase64)
  const cached = readCache(hash)
  if (cached) return cached

  await consumeAiQuota(resolveUserId(userId))

  let text: string
  try {
    const generativeModel = await getModel()
    const result = await generativeModel.generateContent([
      PROMPT,
      { type: 'inlineData', inlineData: { data: input.imageBase64, mimeType: input.mimeType } },
    ])
    text = result.response.text()
  } catch (error) {
    if (isAiServiceError(error)) throw error
    throw new AiServiceError('unavailable', UNAVAILABLE_MESSAGE)
  }
  if (!text) {
    throw new AiServiceError('invalid-response', 'The AI returned nothing for that photo. Try again, or fill the details in manually.')
  }
  const suggestion = parseAiSuggestionText(text)
  writeCache(hash, suggestion)
  return suggestion
}

// ---------------------------------------------------------------------------
// Photo conversion for the wizard (draft photos are finished upload URLs)
// ---------------------------------------------------------------------------

function arrayBufferToBase64(buffer: ArrayBuffer): string {
  const bytes = new Uint8Array(buffer)
  let binary = ''
  const CHUNK = 0x8000
  for (let i = 0; i < bytes.length; i += CHUNK) {
    binary += String.fromCharCode(...bytes.subarray(i, i + CHUNK))
  }
  return btoa(binary)
}

/**
 * Fetch a photo URL and return it as inline image data, downscaled to
 * at most ~1024px on the longest side (JPEG) via canvas when the
 * browser supports it — keeps the AI request small and fast.
 */
export async function photoUrlToInlineImage(
  url: string,
): Promise<AnalyzeListingPhotoInput> {
  let blob: Blob
  try {
    const response = await fetch(url)
    if (!response.ok) throw new Error(`HTTP ${response.status}`)
    blob = await response.blob()
  } catch {
    throw new AiServiceError(
      'unavailable',
      'That photo could not be loaded for AI analysis. Check your connection, or fill the details in manually.',
    )
  }
  try {
    const bitmap = await createImageBitmap(blob)
    const scale = Math.min(1, 1024 / Math.max(bitmap.width, bitmap.height))
    const width = Math.max(1, Math.round(bitmap.width * scale))
    const height = Math.max(1, Math.round(bitmap.height * scale))
    const canvas = document.createElement('canvas')
    canvas.width = width
    canvas.height = height
    const ctx = canvas.getContext('2d')
    if (!ctx) throw new Error('no 2d context')
    ctx.drawImage(bitmap, 0, 0, width, height)
    bitmap.close()
    const out = await new Promise<Blob | null>((resolve) =>
      canvas.toBlob(resolve, 'image/jpeg', 0.85),
    )
    if (!out) throw new Error('canvas encode failed')
    return { imageBase64: arrayBufferToBase64(await out.arrayBuffer()), mimeType: 'image/jpeg' }
  } catch {
    // Canvas path unavailable (old browser / non-image blob): send the
    // original bytes as-is.
    return {
      imageBase64: arrayBufferToBase64(await blob.arrayBuffer()),
      mimeType: blob.type || 'image/jpeg',
    }
  }
}
