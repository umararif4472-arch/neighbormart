import type { GenerativeModel } from 'firebase/ai'
import type { ListingSection, SearchAlertFilters } from '@/types'
import { ITEM_CATEGORIES, LISTING_SECTIONS, PROPERTY_TYPES } from '@/types'
import {
  AI_ANALYSIS_RATE_LIMIT,
  AI_SEARCH_RATE_LIMIT,
  checkWindow,
  type WindowState,
} from '@/utils/rateLimit'
import { sanitizeMultiline, sanitizeText } from '@/utils/sanitize'
import {
  getFirebaseApp,
  getFirebaseAppCheck,
  getFirebaseAuth,
  isFirebaseConfigured,
} from './firebase'
import { bumpAiAnalysisQuota, bumpAiSearchQuota } from './live/rateLimit'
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

/**
 * Flash-Lite model for cheap text work (smart-search parsing) and as
 * the photo-analysis fallback: it is multimodal and draws on a
 * SEPARATE, much larger free pool (~500 requests/day project-wide vs
 * ~20 for Flash), and paid traffic does not preempt it the way it does
 * Flash. One-line change, same discipline as AI_MODEL.
 */
export const AI_TEXT_MODEL = 'gemini-3.5-flash-lite'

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

export type AiServiceErrorCode =
  'rate-limited' | 'unavailable' | 'invalid-response' | 'app-check' | 'overloaded' | 'unknown'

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

const SEARCH_LIMIT_MESSAGE =
  'You have used your 20 free AI searches for today — AI searches are capped while NeighborMart is on the free AI plan. Try again tomorrow, or use the normal filters.'

const APP_CHECK_MESSAGE =
  'Browser verification failed — try turning off VPN or ad-blockers, then try again.'

const QUOTA_MESSAGE =
  'The free AI quota for today is finished — try again tomorrow, or use the normal filters.'

const MODEL_MESSAGE = 'AI search is unavailable right now — the normal filters still work.'

const OVERLOAD_MESSAGE =
  "Google's free AI is overloaded right now — please try again in a few minutes, or fill the details in manually."

// ---------------------------------------------------------------------------
// Error mapping — Firebase AI failures become specific, friendly messages
// ---------------------------------------------------------------------------

/** Flatten everything an SDK/network error might carry into one haystack. */
function errorText(error: unknown): string {
  if (error instanceof Error) {
    const extra = error as Error & { code?: unknown; status?: unknown }
    return [error.name, error.message, String(extra.code ?? ''), String(extra.status ?? '')].join(
      ' ',
    )
  }
  return String(error ?? '')
}

/**
 * Overload-class failures are worth retrying: the free Flash tier is
 * preempted by paid traffic ("Overloaded prefill queue", 503
 * UNAVAILABLE, "high demand"), and a client timeout looks the same
 * from the user's side. Quota exhaustion also lands here for RETRY
 * purposes (a different model pool may still have room) — the final
 * message mapping below separates the two when the text allows.
 */
export function isOverloadClassError(error: unknown): boolean {
  if (isAiServiceError(error) && error.code === 'overloaded') return true
  const text = errorText(error)
  return (
    /\b(503|429)\b/.test(text) ||
    /unavailable|internal|overload|high demand|resource[_\s-]?exhausted|preempt/i.test(text)
  )
}

/**
 * Map any failure from a model call to the friendliest specific
 * AiServiceError. Already-mapped errors pass through untouched.
 */
export function mapAiError(error: unknown): AiServiceError {
  if (isAiServiceError(error)) return error
  const text = errorText(error)
  // App Check rejection (bad/missing attestation token) — in practice
  // almost always a VPN, an ad-blocker eating reCAPTCHA, or a clock
  // skew on the user's device, never something retrying will fix.
  if (
    /app[-_\s]?check/i.test(text) ||
    /\b(401|403)\b/.test(text) ||
    /unauthenticated|permission-denied/i.test(text)
  ) {
    return new AiServiceError('app-check', APP_CHECK_MESSAGE)
  }
  if (/\b404\b/.test(text) || (/not[-_\s]?found/i.test(text) && /model/i.test(text))) {
    return new AiServiceError('unavailable', MODEL_MESSAGE)
  }
  // True quota exhaustion names itself ("Quota exceeded …"); a bare
  // 429 without it is treated as overload below, per the live diagnosis.
  if (/quota/i.test(text)) {
    return new AiServiceError('rate-limited', QUOTA_MESSAGE)
  }
  if (isOverloadClassError(error)) {
    return new AiServiceError('overloaded', OVERLOAD_MESSAGE)
  }
  return new AiServiceError('unavailable', UNAVAILABLE_MESSAGE)
}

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
    imageBase64.slice(
      Math.max(0, Math.floor(imageBase64.length / 2) - 2048),
      Math.floor(imageBase64.length / 2) + 2048,
    ) +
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
const SEARCH_WINDOW_KEY_PREFIX = 'neighbormart:ai-search-window:'

function readLocalWindow(keyPrefix: string, uid: string): WindowState {
  const mem = memoryWindows.get(keyPrefix + uid)
  if (mem) return mem
  try {
    if (typeof localStorage !== 'undefined') {
      const raw = localStorage.getItem(keyPrefix + uid)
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

function writeLocalWindow(keyPrefix: string, uid: string, state: WindowState): void {
  memoryWindows.set(keyPrefix + uid, state)
  try {
    if (typeof localStorage !== 'undefined') {
      localStorage.setItem(keyPrefix + uid, JSON.stringify(state))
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
    readLocalWindow(WINDOW_KEY_PREFIX, uid),
    new Date().toISOString(),
    AI_ANALYSIS_RATE_LIMIT.limit,
    AI_ANALYSIS_RATE_LIMIT.windowMs,
  )
  if (!decision.allowed) {
    throw new AiServiceError('rate-limited', LIMIT_MESSAGE)
  }
  writeLocalWindow(WINDOW_KEY_PREFIX, uid, {
    windowStart: decision.windowStart,
    count: decision.count,
  })
}

/**
 * Consume one AI search from the user's daily window (20/day), or
 * throw the friendly limit error. Same live/local split as the photo
 * cap, on its own counter fields (aiSearchCount / aiSearchWindowStartTs).
 */
async function consumeAiSearchQuota(uid: string): Promise<void> {
  if (isFirebaseConfigured) {
    try {
      await bumpAiSearchQuota(uid)
    } catch (error) {
      if (isApiError(error) && error.code === 'rate-limited') {
        throw new AiServiceError('rate-limited', SEARCH_LIMIT_MESSAGE)
      }
      throw new AiServiceError(
        'unavailable',
        'Could not check your daily AI limit — please try again in a moment, or use the normal filters.',
      )
    }
    return
  }
  const decision = checkWindow(
    readLocalWindow(SEARCH_WINDOW_KEY_PREFIX, uid),
    new Date().toISOString(),
    AI_SEARCH_RATE_LIMIT.limit,
    AI_SEARCH_RATE_LIMIT.windowMs,
  )
  if (!decision.allowed) {
    throw new AiServiceError('rate-limited', SEARCH_LIMIT_MESSAGE)
  }
  writeLocalWindow(SEARCH_WINDOW_KEY_PREFIX, uid, {
    windowStart: decision.windowStart,
    count: decision.count,
  })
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
    typeof rec.section === 'string' && (LISTING_SECTIONS as readonly string[]).includes(rec.section)
      ? (rec.section as ListingSection)
      : 'items'

  const validCategories = validCategoriesFor(section)
  let category = typeof rec.category === 'string' ? sanitizeText(rec.category, 60) : ''
  if (validCategories.length > 0 && !validCategories.includes(category)) {
    // 'Other' is the neutral in-list fallback for items; properties take
    // the first valid type. Either way the value passes validation and
    // the user can change it in the wizard.
    category = section === 'items' ? 'Other' : (validCategories[0] ?? '')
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
    Number.isFinite(priceRaw) && priceRaw > 0 ? Math.min(Math.round(priceRaw), 500_000_000) : null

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

type AiCallKind = 'photo' | 'search' | 'advisor'

const modelCache = new Map<string, Promise<GenerativeModel>>()

/**
 * The firebase/ai module is loaded dynamically on first use, so the
 * AI SDK never weighs down the main bundle — it downloads only when a
 * user actually uses an AI feature. Models are cached per (kind,
 * model id) so the Flash-Lite fallback reuses its instance.
 */
function loadModel(kind: AiCallKind, modelId: string): Promise<GenerativeModel> {
  const key = `${kind}:${modelId}`
  let promise = modelCache.get(key)
  if (!promise) {
    promise = (async () => {
      const { getAI, getGenerativeModel, GoogleAIBackend, Schema } = await import('firebase/ai')
      // App Check first (no-op when no site key is configured): if the
      // console enforces App Check for AI Logic, the token must be ready
      // before the first model call or it will be rejected.
      await getFirebaseAppCheck()
      const ai = getAI(getFirebaseApp(), { backend: new GoogleAIBackend() })
      const responseSchema =
        kind === 'photo'
          ? Schema.object({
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
            })
          : kind === 'search'
            ? Schema.object({
                properties: {
                  section: Schema.enumString({ enum: [...LISTING_SECTIONS] }),
                  category: Schema.string(),
                  dealType: Schema.enumString({ enum: ['borrow', 'rent', 'sell'] }),
                  maxBudgetPkr: Schema.number(),
                  keywords: Schema.array({ items: Schema.string() }),
                },
                optionalProperties: [
                  'section',
                  'category',
                  'dealType',
                  'maxBudgetPkr',
                  'keywords',
                ],
              })
            : Schema.object({
                properties: {
                  section: Schema.enumString({ enum: [...LISTING_SECTIONS] }),
                  category: Schema.string(),
                  dealType: Schema.enumString({ enum: ['borrow', 'rent', 'sell'] }),
                  maxBudgetPkr: Schema.number(),
                  purpose: Schema.string(),
                  mustHaves: Schema.array({ items: Schema.string() }),
                  preferences: Schema.array({ items: Schema.string() }),
                  conditionPreference: Schema.string(),
                  locationText: Schema.string(),
                  language: Schema.enumString({ enum: ['ur', 'roman-ur', 'en', 'mixed'] }),
                  keywords: Schema.array({ items: Schema.string() }),
                  followUpQuestion: Schema.string(),
                },
                optionalProperties: [
                  'section',
                  'category',
                  'dealType',
                  'maxBudgetPkr',
                  'purpose',
                  'mustHaves',
                  'preferences',
                  'conditionPreference',
                  'locationText',
                  'language',
                  'keywords',
                  'followUpQuestion',
                ],
              })
      return getGenerativeModel(ai, {
        model: modelId,
        generationConfig: { responseMimeType: 'application/json', responseSchema },
      })
    })()
    modelCache.set(key, promise)
  }
  return promise
}

// ---------------------------------------------------------------------------
// Resilient model calls — per-attempt timeout, one retry, Lite fallback
// ---------------------------------------------------------------------------

/**
 * Why this exists (live diagnosis, 2026-12-02): a real photo call DID
 * reach Google and passed App Check, then failed server-side after
 * ~74s with INTERNAL/UNAVAILABLE — "Overloaded prefill queue,
 * preempted by higher priority". Free-tier Flash is preempted by paid
 * traffic, and with no client timeout the user just watched a silent
 * spinner. So every attempt now has a hard timeout, an overload-class
 * failure retries the same model once after a short wait, and a photo
 * call then falls back to Flash-Lite (separate, larger free pool).
 * The daily cap is consumed ONCE by the caller, before any attempt.
 */
export const AI_CALL_TIMEOUT_MS = 45_000
export const AI_RETRY_DELAY_MS = 2_000

const aiTiming = { timeoutMs: AI_CALL_TIMEOUT_MS, retryDelayMs: AI_RETRY_DELAY_MS }

/** Test hook: shrink the timeout/retry delay; returns a restore fn. */
export function setAiTimingForTests(timing: Partial<typeof aiTiming>): () => void {
  const previous = { ...aiTiming }
  Object.assign(aiTiming, timing)
  return () => Object.assign(aiTiming, previous)
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms))
}

/** Race a promise against the per-attempt timeout (overload-class). */
function withTimeout<T>(promise: Promise<T>, ms: number): Promise<T> {
  return new Promise<T>((resolve, reject) => {
    const timer = setTimeout(() => {
      reject(new AiServiceError('overloaded', OVERLOAD_MESSAGE))
    }, ms)
    promise.then(
      (value) => {
        clearTimeout(timer)
        resolve(value)
      },
      (error: unknown) => {
        clearTimeout(timer)
        reject(error instanceof Error ? error : new Error(String(error)))
      },
    )
  })
}

type ContentParts = Parameters<GenerativeModel['generateContent']>[0]

/**
 * Run one AI request with the resilience policy and return its text.
 * Attempt order — photo: Flash, Flash (retry), Flash-Lite (fallback);
 * search: Flash-Lite, Flash-Lite (retry). Only overload-class
 * failures advance to the next attempt; anything else (App Check,
 * model-not-found, …) throws immediately through mapAiError, as does
 * the final failed attempt.
 */
async function generateTextWithResilience(kind: AiCallKind, parts: ContentParts): Promise<string> {
  const attempts =
    kind === 'photo' ? [AI_MODEL, AI_MODEL, AI_TEXT_MODEL] : [AI_TEXT_MODEL, AI_TEXT_MODEL]
  let lastError: unknown
  for (let i = 0; i < attempts.length; i++) {
    try {
      const model = await loadModel(kind, attempts[i])
      const result = await withTimeout(model.generateContent(parts), aiTiming.timeoutMs)
      return result.response.text()
    } catch (error) {
      lastError = error
      if (i >= attempts.length - 1 || !isOverloadClassError(error)) break
      await sleep(aiTiming.retryDelayMs)
    }
  }
  throw mapAiError(lastError)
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

  // The cap above is consumed exactly once per tap; the resilient
  // call may retry / fall back internally without re-charging it.
  const text = await generateTextWithResilience('photo', [
    PROMPT,
    { type: 'inlineData', inlineData: { data: input.imageBase64, mimeType: input.mimeType } },
  ])
  if (!text) {
    throw new AiServiceError(
      'invalid-response',
      'The AI returned nothing for that photo. Try again, or fill the details in manually.',
    )
  }
  const suggestion = parseAiSuggestionText(text)
  writeCache(hash, suggestion)
  return suggestion
}

// ---------------------------------------------------------------------------
// Smart search parsing (Feature 2) — natural language → validated filters
// ---------------------------------------------------------------------------

/**
 * The validated filter shape a smart-search parse produces. Identical
 * to SearchAlertFilters (the persisted shape) — one source of truth in
 * @/types, aliased here where the AI boundary lives.
 */
export type AiSearchFilters = SearchAlertFilters

export const EMPTY_AI_SEARCH_FILTERS: AiSearchFilters = {
  section: null,
  category: null,
  dealType: null,
  maxBudgetPkr: null,
  keywords: [],
}

const DEAL_TYPES = ['borrow', 'rent', 'sell'] as const

/** Coerce an untrusted model payload into safe, valid search filters. */
export function validateAiSearchFilters(raw: unknown): AiSearchFilters {
  const rec = (typeof raw === 'object' && raw !== null ? raw : {}) as Record<string, unknown>

  const section: ListingSection | null =
    typeof rec.section === 'string' && (LISTING_SECTIONS as readonly string[]).includes(rec.section)
      ? (rec.section as ListingSection)
      : null

  const dealType =
    typeof rec.dealType === 'string' && (DEAL_TYPES as readonly string[]).includes(rec.dealType)
      ? (rec.dealType as AiSearchFilters['dealType'])
      : null

  // Category must belong to the section's real enum where one exists;
  // vehicles/arenas have no enum, so their free text is kept (trimmed).
  const rawCategory = typeof rec.category === 'string' ? sanitizeText(rec.category, 40) : ''
  let category: string | null = null
  if (rawCategory) {
    if (section === 'items') {
      category = (ITEM_CATEGORIES as readonly string[]).includes(rawCategory) ? rawCategory : null
    } else if (section === 'properties') {
      category = (PROPERTY_TYPES as readonly string[]).includes(rawCategory) ? rawCategory : null
    } else if (section === 'vehicles' || section === 'arenas') {
      category = rawCategory
    } else {
      category =
        (ITEM_CATEGORIES as readonly string[]).includes(rawCategory) ||
        (PROPERTY_TYPES as readonly string[]).includes(rawCategory)
          ? rawCategory
          : null
    }
  }

  const budgetRaw = typeof rec.maxBudgetPkr === 'number' ? rec.maxBudgetPkr : NaN
  const maxBudgetPkr =
    Number.isFinite(budgetRaw) && budgetRaw > 0
      ? Math.min(Math.round(budgetRaw), 500_000_000)
      : null

  const keywords = Array.isArray(rec.keywords)
    ? [
        ...new Set(
          rec.keywords
            .filter((k): k is string => typeof k === 'string')
            .map((k) => sanitizeText(k, 24).trim())
            .filter(Boolean),
        ),
      ].slice(0, 6)
    : []

  return { section, category, dealType, maxBudgetPkr, keywords }
}

/** Strip markdown code fences some models wrap JSON in, then parse. */
export function parseAiSearchText(text: string): AiSearchFilters {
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
      'The AI reply could not be understood. Try again, or use the normal filters.',
    )
  }
  return validateAiSearchFilters(parsed)
}

const SEARCH_PROMPT = [
  'You are the search parser for NeighborMart, a local borrow/rent/sell marketplace in Lahore, Pakistan.',
  'Read the user request at the end and reply with JSON only, matching the requested schema. Omit any field you cannot tell from the request.',
  'Fields:',
  `- section: exactly one of ${LISTING_SECTIONS.join(', ')} — only when the request clearly belongs to one section.`,
  `- category: for section "items" exactly one of ${ITEM_CATEGORIES.join(', ')}; for section "properties" exactly one of ${PROPERTY_TYPES.join(', ')}; for "vehicles" the make and model words (e.g. "Toyota Corolla"); for "arenas" the sport or venue type (e.g. "cricket").`,
  '- dealType: "borrow" when they want it free or to borrow, "rent" for renting, "sell" when they want to buy.',
  '- maxBudgetPkr: the most they want to pay, in Pakistani rupees as a plain number ("Rs 2,000" → 2000, "2k" → 2000, "1 lakh" → 100000).',
  '- keywords: 1 to 6 short product words from the request (e.g. ["drill"]) — no prices, no place names, no deal words.',
].join('\n')

/**
 * Who pays the search cap for this call: the explicit userId, else the
 * signed-in user in live mode. Signed-out browsing returns null — the
 * search still runs (App Check still initializes with the model), it
 * just has no per-user Firestore cap to charge.
 */
function resolveSearchUserId(explicit?: string): string | null {
  if (explicit) return explicit
  if (isFirebaseConfigured) {
    try {
      return getFirebaseAuth().currentUser?.uid ?? null
    } catch {
      return null
    }
  }
  return null
}

/**
 * Parse a natural-language request ("I need a drill to borrow under
 * Rs 2,000") into validated browse filters, via Flash-Lite on the
 * free tier. Signed-in users are capped at AI_SEARCH_RATE_LIMIT
 * (20/day); the cap is consumed once, before any model attempt.
 * Throws AiServiceError on every failure path.
 */
export async function parseSearchRequest(text: string, userId?: string): Promise<AiSearchFilters> {
  const query = text.trim().slice(0, 300)
  if (!query) {
    throw new AiServiceError(
      'invalid-response',
      'Type or say what you are looking for first — for example, "a drill to borrow under Rs 2,000".',
    )
  }
  const uid = resolveSearchUserId(userId)
  if (uid) await consumeAiSearchQuota(uid)

  const reply = await generateTextWithResilience('search', [
    `${SEARCH_PROMPT}\n\nUser request: "${query}"`,
  ])
  if (!reply) {
    throw new AiServiceError(
      'invalid-response',
      'The AI returned nothing for that search. Try again, or use the normal filters.',
    )
  }
  return parseAiSearchText(reply)
}

/**
 * One advisor-parse model call for services/advisorService. Shares the
 * smart-search daily cap (AI_SEARCH_RATE_LIMIT, 20/day on the same
 * aiSearchCount counter — Umar's rule: one shared free-tier quota for
 * text AI) and the same resilience policy (Flash-Lite, one retry,
 * 45s timeouts). Returns the raw reply text; the advisor service owns
 * parsing and validation of its richer requirement shape.
 */
export async function generateAdvisorModelText(
  promptText: string,
  userId?: string,
): Promise<string> {
  const uid = resolveSearchUserId(userId)
  if (uid) await consumeAiSearchQuota(uid)
  const reply = await generateTextWithResilience('advisor', [promptText])
  if (!reply) {
    throw new AiServiceError(
      'invalid-response',
      'The AI returned nothing for that request. Try again, or use the normal filters.',
    )
  }
  return reply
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
export async function photoUrlToInlineImage(url: string): Promise<AnalyzeListingPhotoInput> {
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
