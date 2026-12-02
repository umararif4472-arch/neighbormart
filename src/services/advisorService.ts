import type { Listing, ListingSection, ListingType } from '@/types'
import { formatMoney } from '@/utils/money'
import { sanitizeText } from '@/utils/sanitize'
import {
  AiServiceError,
  generateAdvisorModelText,
  validateAiSearchFilters,
  type AiSearchFilters,
} from './aiService'
import { isFirebaseConfigured } from './firebase'
import { getListingsPage as mockGetListingsPage } from './listings'
import { getListingsPage as liveGetListingsPage } from './live/listings'
import { listingCategoryText, matchesCategory } from './smartSearch'

/**
 * AI Voice Shopping Assistant — the Smart Product Advisor.
 *
 * Pipeline: natural speech/text (Urdu, Roman Urdu, English, mixed)
 *   → structured requirements (one Flash-Lite call through aiService,
 *     sharing the smart-search 20/day cap)
 *   → deterministic ranking over REAL active listings
 *   → honest scenarios: A strong matches, B closest alternatives with
 *     named compromises, C nothing suitable (with the limiting factor).
 *
 * Hard rules (Umar's brief):
 *  - the budget is a ceiling: a listing priced above maxBudgetPkr is
 *    EXCLUDED, never silently included;
 *  - recommendation reasons are built only from actual listing fields
 *    — no invented specs, prices, or availability;
 *  - budgets are cross-checked by a local deterministic parser for
 *    Pakistani expressions (sawa/dedh lakh, …) which wins on conflict.
 */

const getListingsPage: typeof mockGetListingsPage = isFirebaseConfigured
  ? (liveGetListingsPage as unknown as typeof mockGetListingsPage)
  : mockGetListingsPage

// ---------------------------------------------------------------------------
// Budget expressions — deterministic local parser
// ---------------------------------------------------------------------------

const NUMBER_WORDS: Record<string, number> = {
  ek: 1,
  aik: 1,
  one: 1,
  do: 2,
  two: 2,
  teen: 3,
  tin: 3,
  three: 3,
  char: 4,
  chaar: 4,
  four: 4,
  paanch: 5,
  panch: 5,
  five: 5,
  chhe: 6,
  che: 6,
  six: 6,
  saat: 7,
  sat: 7,
  seven: 7,
  aath: 8,
  ath: 8,
  eight: 8,
  nau: 9,
  no: 9,
  nine: 9,
  das: 10,
  ten: 10,
}

/** Urdu-Indic digits (۰۱۲۳…) → Latin, so one parser serves both scripts. */
function normalizeDigits(text: string): string {
  return text.replace(/[۰-۹]/g, (d) => String('۰۱۲۳۴۵۶۷۸۹'.indexOf(d)))
}

function numberToken(token: string | undefined): number | null {
  if (!token) return null
  const asNumber = Number(token.replace(/,/g, ''))
  if (Number.isFinite(asNumber)) return asNumber
  return NUMBER_WORDS[token] ?? null
}

function toAmount(token: string): number {
  return Number(token.replace(/,/g, ''))
}

/**
 * Extract a PKR amount from a Pakistani budget expression, or null.
 * Handles: "1.3 lakh" / "1.3 lac" → 130000, "do lakh" → 200000,
 * "sawa lakh" → 125000, "sawa do lakh" → 225000, "dedh lakh" → 150000,
 * "adha lakh" → 50000, "1 crore" → 10000000, "10 hazar" → 10000,
 * "130k" → 130000, "Rs. 130,000" → 130000, a bare "130000" → 130000,
 * and the Urdu-script equivalents (ڈیڑھ لاکھ, سوا لاکھ).
 */
export function normalizeBudgetExpression(text: string): number | null {
  if (!text) return null
  const work = normalizeDigits(text.toLowerCase())
  const num = String.raw`(\d[\d,]*(?:\.\d+)?|[a-z]+)`
  // Latin unit words need real word boundaries ("black" contains
  // "lac"); Urdu-script units sit outside \b, ASCII-only in JS regexes.
  const croreUnit = String.raw`(?:\b(?:crore|karor|karod)\b|کروڑ)`
  const lakhUnit = String.raw`(?:\b(?:lakh|lac|lacs|lakhs)\b|لاکھ)`
  const hazarUnit = String.raw`(?:\b(?:hazar|thousand)\b|ہزار)`

  // Crore family.
  let m = work.match(new RegExp(`(?:sawa\\s+)?${num}?\\s*${croreUnit}`))
  if (m) {
    const base = numberToken(m[1]) ?? 1
    const sawa = /^\s*sawa\s/.test(m[0])
    return Math.round((base + (sawa ? 0.25 : 0)) * 10_000_000)
  }
  if (/ڈیڑھ\s*کروڑ/.test(work)) return 15_000_000

  // Dedh (1.5) lakh — a fixed idiom, checked before the generic lakh rule.
  if (new RegExp(`(?:dedh|ڈیڑھ)\\s*${lakhUnit}`).test(work)) return 150_000
  // Adha (0.5) lakh.
  if (new RegExp(`(?:adha|aadha|آدھا)\\s*${lakhUnit}`).test(work)) return 50_000

  // Lakh family, incl. sawa (n + 0.25).
  m = work.match(new RegExp(`(?:sawa\\s+)?${num}?\\s*${lakhUnit}`))
  if (m) {
    const base = numberToken(m[1]) ?? 1
    const sawa = /^\s*sawa\s/.test(m[0]) || /سوا/.test(work)
    return Math.round((base + (sawa ? 0.25 : 0)) * 100_000)
  }

  // Hazar / thousand / k suffix.
  m = work.match(new RegExp(`${num}\\s*${hazarUnit}`))
  if (m) {
    const base = numberToken(m[1])
    if (base != null) return Math.round(base * 1_000)
  }
  m = work.match(/(\d+(?:\.\d+)?)\s*k\b/)
  if (m) return Math.round(Number(m[1]) * 1_000)

  // "Rs 130,000" / "budget 5000" — an explicit money context.
  m = work.match(/(?:rs\.?|pkr|budget|rupay|rupees?)\s*(\d[\d,]{1,12})/)
  if (m) return toAmount(m[1])
  m = work.match(/(\d[\d,]{1,12})\s*(?:rs\.?|pkr|rupay|rupees?)/)
  if (m) return toAmount(m[1])

  // A bare large number is a budget; small bare numbers are usually
  // quantities or years, so they are ignored.
  m = work.match(/\b(\d{1,3}(?:,\d{3})+|\d{5,9})\b/)
  if (m) return toAmount(m[1])

  return null
}

// ---------------------------------------------------------------------------
// Language detection (heuristic fallback — the model also reports it)
// ---------------------------------------------------------------------------

export type AdvisorLanguage = 'ur' | 'roman-ur' | 'en' | 'mixed'

const ROMAN_URDU_MARKERS =
  /\b(hai|hain|mujhe|chahiye|chahye|mera|meri|mere|karo|acha|acchi|acha|lena|rozana|zyada|kam|bhi|aur|wali|wala|walay|ke\s+liye|kaafi|ghar|paise)\b/gi
const ENGLISH_MARKERS =
  /\b(the|need|want|looking|for|with|good|daily|under|please|find|something|used|new)\b/gi

export function detectAdvisorLanguage(text: string): AdvisorLanguage {
  if (/[؀-ۿ]/.test(text)) return 'ur'
  const roman = (text.match(ROMAN_URDU_MARKERS) ?? []).length
  const english = (text.match(ENGLISH_MARKERS) ?? []).length
  if (roman >= 2 && english >= 2) return 'mixed'
  if (roman >= 1) return 'roman-ur'
  return 'en'
}

// ---------------------------------------------------------------------------
// Requirements — shape, validation, session merging
// ---------------------------------------------------------------------------

export interface AdvisorRequirements {
  section: ListingSection | null
  category: string | null
  dealType: ListingType | null
  maxBudgetPkr: number | null
  /** What the product is FOR, in the user's words ("daily university commute"). */
  purpose: string
  /** Non-negotiables the user stated. */
  mustHaves: string[]
  /** Nice-to-haves — relaxed first, never treated as strict filters. */
  preferences: string[]
  /** e.g. "New", "Good", "used ok" — free text, matched against seller notes. */
  conditionPreference: string | null
  locationText: string | null
  language: AdvisorLanguage
  keywords: string[]
}

export const EMPTY_ADVISOR_REQUIREMENTS: AdvisorRequirements = {
  section: null,
  category: null,
  dealType: null,
  maxBudgetPkr: null,
  purpose: '',
  mustHaves: [],
  preferences: [],
  conditionPreference: null,
  locationText: null,
  language: 'en',
  keywords: [],
}

const ADVISOR_LANGUAGES: readonly string[] = ['ur', 'roman-ur', 'en', 'mixed']

function cleanStringList(value: unknown, maxItems: number, maxLength: number): string[] {
  if (!Array.isArray(value)) return []
  return [
    ...new Set(
      value
        .filter((v): v is string => typeof v === 'string')
        .map((v) => sanitizeText(v, maxLength).trim())
        .filter(Boolean),
    ),
  ].slice(0, maxItems)
}

/**
 * Coerce an untrusted advisor model payload into safe requirements.
 * Section/category/dealType/budget/keywords reuse the smart-search
 * validator (same enums, same budget clamp); the advisor-only fields
 * are sanitized here. `sourceText` feeds the language heuristic when
 * the model's language claim is missing or implausible.
 */
export function validateAdvisorRequirements(
  raw: unknown,
  sourceText = '',
): AdvisorRequirements & { followUpQuestion: string | null } {
  const rec = (typeof raw === 'object' && raw !== null ? raw : {}) as Record<string, unknown>
  const base = validateAiSearchFilters(rec)

  const detected = detectAdvisorLanguage(sourceText)
  const claimed =
    typeof rec.language === 'string' && ADVISOR_LANGUAGES.includes(rec.language)
      ? (rec.language as AdvisorLanguage)
      : null
  // Urdu script is unambiguous; otherwise trust the model, else heuristic.
  const language = detected === 'ur' ? 'ur' : (claimed ?? detected)

  const conditionRaw =
    typeof rec.conditionPreference === 'string'
      ? sanitizeText(rec.conditionPreference, 30).trim()
      : ''
  const locationRaw =
    typeof rec.locationText === 'string' ? sanitizeText(rec.locationText, 60).trim() : ''

  return {
    section: base.section,
    category: base.category,
    dealType: base.dealType,
    maxBudgetPkr: base.maxBudgetPkr,
    purpose: typeof rec.purpose === 'string' ? sanitizeText(rec.purpose, 120).trim() : '',
    mustHaves: cleanStringList(rec.mustHaves, 6, 40),
    preferences: cleanStringList(rec.preferences, 6, 40),
    conditionPreference: conditionRaw || null,
    locationText: locationRaw || null,
    language,
    keywords: base.keywords,
    followUpQuestion:
      typeof rec.followUpQuestion === 'string'
        ? sanitizeText(rec.followUpQuestion, 200).trim() || null
        : null,
  }
}

/**
 * Session merge: a follow-up turn usually changes ONE thing ("used bhi
 * chalegi", "10 hazar aur barha doon") — fields the new parse leaves
 * empty keep their previous values.
 */
export function mergeAdvisorRequirements(
  previous: AdvisorRequirements | null,
  next: AdvisorRequirements,
): AdvisorRequirements {
  if (!previous) return next
  return {
    section: next.section ?? previous.section,
    category: next.category ?? previous.category,
    dealType: next.dealType ?? previous.dealType,
    maxBudgetPkr: next.maxBudgetPkr ?? previous.maxBudgetPkr,
    purpose: next.purpose || previous.purpose,
    mustHaves: next.mustHaves.length > 0 ? next.mustHaves : previous.mustHaves,
    preferences: next.preferences.length > 0 ? next.preferences : previous.preferences,
    conditionPreference: next.conditionPreference ?? previous.conditionPreference,
    locationText: next.locationText ?? previous.locationText,
    language: next.language,
    keywords: next.keywords.length > 0 ? next.keywords : previous.keywords,
  }
}

export type AdvisorMissing = 'category' | 'budget' | null

/** What still blocks a good answer: nothing to search for, or no budget. */
export function advisorMissing(req: AdvisorRequirements): AdvisorMissing {
  if (!req.section && !req.category && req.keywords.length === 0) return 'category'
  if (req.maxBudgetPkr == null) return 'budget'
  return null
}

const FOLLOW_UP_TEMPLATES: Record<AdvisorMissing & string, Record<AdvisorLanguage, string>> = {
  category: {
    en: 'What are you looking for — for example a bike, a laptop, or a phone?',
    'roman-ur': 'Aap kya dhoondh rahe hain — bike, laptop ya phone?',
    mixed: 'Aap kya dhoondh rahe hain — bike, laptop ya phone?',
    ur: 'آپ کیا تلاش کر رہے ہیں — بائیک، لیپ ٹاپ یا فون؟',
  },
  budget: {
    en: 'What is the most you want to spend?',
    'roman-ur': 'Aap zyada se zyada kitne paise kharch karna chahte hain?',
    mixed: 'Aap ka maximum budget kitna hai?',
    ur: 'آپ زیادہ سے زیادہ کتنی رقم خرچ کرنا چاہتے ہیں؟',
  },
}

const RELATIVE_BUDGET_RE = /barha|badha|increase|zyada kar|aur daal|add kar/i
const USED_OK_RE = /used bhi|used ok|used chalega|used chalegi|second ?hand bhi/i

const ADVISOR_PROMPT = [
  'You are the Smart Product Advisor for NeighborMart, a local borrow/rent/sell marketplace in Lahore, Pakistan.',
  'A user explains what they need in Urdu, Roman Urdu, English, or a mix. Reply with JSON only, matching the requested schema. Omit fields you cannot tell.',
  'The message is often a SPEECH transcript: expect noisy Roman Urdu spelling ("chahye", "bajet", "gadi", "motar cycle"), Urdu-English mixing, and missing punctuation — interpret generously and normalize the meaning, not the spelling.',
  'Fields:',
  '- section: exactly one of items, vehicles, properties, arenas — only when clear.',
  '- category: for "items" a product word or an items category; for "vehicles" the make/model words (e.g. "Honda CD 70"); for "properties" the property type; for "arenas" the sport.',
  '- dealType: "sell" when they want to BUY something, "rent" for renting, "borrow" when they want it free.',
  '- maxBudgetPkr: their maximum budget in PKR as a plain number. Pakistani expressions: "1 lakh" = 100000, "sawa lakh" = 125000, "dedh lakh" = 150000, "1.3 lakh" = 130000, "do lakh" = 200000, "adha lakh" = 50000, "1 crore" = 10000000, "10 hazar" = 10000.',
  '- purpose: what they will use it for, in their own words, kept short.',
  '- mustHaves: things they clearly require (non-negotiable). preferences: things they would like but could compromise on. Do not put the same thing in both.',
  '- conditionPreference: e.g. "New", "Good", or "used ok" — only when they mention new/used/condition.',
  '- locationText: area or city they mention, if any.',
  '- language: "ur" for Urdu script, "roman-ur" for Urdu in Latin letters, "en" for English, "mixed" for a real mix.',
  '- keywords: 1 to 6 short product words.',
  '- followUpQuestion: ONLY when the product/category or the budget is genuinely missing — one short question, written in the SAME language the user used. Otherwise omit it.',
  'If previous requirements are given, treat the new message as an update: keep everything the user did not change, and return the FULL updated requirements.',
  'Never mention or invent specific listings, prices, or availability — you only extract requirements.',
].join('\n')

export interface AdvisorParseResult {
  requirements: AdvisorRequirements
  missing: AdvisorMissing
  followUpQuestion: string | null
}

/** Strip markdown code fences some models wrap JSON in, then parse. */
export function parseAdvisorReplyText(text: string): Record<string, unknown> {
  const cleaned = text
    .trim()
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/, '')
    .trim()
  try {
    const parsed: unknown = JSON.parse(cleaned)
    if (typeof parsed !== 'object' || parsed === null) throw new Error('not an object')
    return parsed as Record<string, unknown>
  } catch {
    throw new AiServiceError(
      'invalid-response',
      'The AI reply could not be understood. Try again, or use the normal filters.',
    )
  }
}

/**
 * Parse one advisor turn (first request or a follow-up) into merged,
 * validated requirements. One Flash-Lite call, charged once against
 * the shared smart-search cap inside aiService. The local budget
 * parser cross-checks the model: an explicit lakh/crore expression in
 * the user's own words always wins over the model's number.
 */
export async function parseAdvisorRequest(
  text: string,
  previous: AdvisorRequirements | null,
  userId?: string,
): Promise<AdvisorParseResult> {
  const query = text.trim().slice(0, 500)
  if (!query) {
    throw new AiServiceError(
      'invalid-response',
      'Tell me what you are looking for first — for example, "Mera budget 1.3 lakh hai, mujhe bike chahiye".',
    )
  }

  const previousBlock = previous
    ? `\n\nPrevious requirements (JSON): ${JSON.stringify(previous)}`
    : ''
  const reply = await generateAdvisorModelText(
    `${ADVISOR_PROMPT}${previousBlock}\n\nUser message: "${query}"`,
    userId,
  )
  const { followUpQuestion: modelQuestion, ...validated } = validateAdvisorRequirements(
    parseAdvisorReplyText(reply),
    query,
  )
  const merged = mergeAdvisorRequirements(previous, validated)

  // Deterministic local fixes on top of the model output.
  if (USED_OK_RE.test(query)) merged.conditionPreference = null
  const localBudget = normalizeBudgetExpression(query)
  if (localBudget != null) {
    if (
      previous?.maxBudgetPkr != null &&
      localBudget < previous.maxBudgetPkr &&
      RELATIVE_BUDGET_RE.test(query)
    ) {
      // "Agar 10 hazar aur barha doon to?" — a raise, not a new budget.
      merged.maxBudgetPkr = previous.maxBudgetPkr + localBudget
    } else {
      merged.maxBudgetPkr = localBudget
    }
  }

  const missing = advisorMissing(merged)
  const followUpQuestion = missing
    ? (modelQuestion ?? FOLLOW_UP_TEMPLATES[missing][merged.language])
    : null
  return { requirements: merged, missing, followUpQuestion }
}

/** The requirement shape as a saveable search alert (existing collection). */
export function advisorFiltersFromRequirements(req: AdvisorRequirements): AiSearchFilters {
  return {
    section: req.section,
    category: req.category,
    dealType: req.dealType,
    maxBudgetPkr: req.maxBudgetPkr,
    keywords: req.keywords,
  }
}

// ---------------------------------------------------------------------------
// Ranking — deterministic, field-derived reasons only
// ---------------------------------------------------------------------------

export interface AdvisorRecommendation {
  listing: Listing
  /** 0–100 deterministic score (not a probability). */
  score: number
  matchPercent: number
  matchLabel: string
  /** Factual notes built ONLY from this listing's own fields. */
  reasons: string[]
}

/** A recommendation counts as a strong (Scenario A) match at this score. */
export const ADVISOR_STRONG_SCORE = 55
export const ADVISOR_RESULT_LIMIT = 6

/** Seller-stated condition text, where the section carries one. */
function conditionTextOf(listing: Listing): string | null {
  switch (listing.section) {
    case 'items':
    case 'vehicles':
      return listing.details.condition.trim() || null
    case 'properties':
      return listing.details.furnished ? 'Furnished' : 'Unfurnished'
    case 'arenas':
      return listing.details.surface.trim() || null
  }
}

function requirementTerms(req: AdvisorRequirements): string[] {
  const raw = [
    ...req.keywords,
    ...req.mustHaves,
    ...req.preferences,
    ...(req.category ? [req.category] : []),
    ...req.purpose.split(/\s+/),
  ]
  return [
    ...new Set(
      raw
        .map((t) => t.toLowerCase().trim())
        .filter((t) => t.length >= 3 && !/^\d+$/.test(t)),
    ),
  ].slice(0, 14)
}

function locationMatches(listing: Listing, locationText: string | null): boolean {
  if (!locationText) return false
  const haystack = `${listing.location.area} ${listing.location.city}`.toLowerCase()
  return locationText
    .toLowerCase()
    .split(/[\s,]+/)
    .filter((t) => t.length >= 3)
    .some((token) => haystack.includes(token))
}

function conditionMatchesPref(conditionText: string, pref: string): boolean {
  const cond = conditionText.toLowerCase()
  const wanted = pref.toLowerCase()
  if (/used|second/.test(wanted)) return cond.length > 0
  return wanted
    .split(/[\s,]+/)
    .filter((t) => t.length >= 3)
    .some((token) => cond.includes(token))
}

/** Score one listing, or return null when a HARD rule excludes it. */
export function scoreAdvisorListing(
  listing: Listing,
  req: AdvisorRequirements,
): AdvisorRecommendation | null {
  // Hard rules: wrong section, or priced above the budget ceiling.
  if (req.section && listing.section !== req.section) return null
  if (req.maxBudgetPkr != null && listing.price > req.maxBudgetPkr) return null
  if (listing.status !== 'active') return null

  let score = 15 // in the pool and within budget
  const reasons: string[] = []

  // Price / budget fit.
  if (req.maxBudgetPkr != null) {
    if (listing.price === 0) {
      score += 8
      reasons.push('Free — nothing to pay')
    } else {
      score += Math.round((1 - listing.price / req.maxBudgetPkr) * 8)
      reasons.push(
        `Priced at ${formatMoney(listing.price, 'PKR')} — within your ${formatMoney(req.maxBudgetPkr, 'PKR')} budget`,
      )
    }
  } else {
    reasons.push(
      listing.price === 0
        ? 'Free — nothing to pay'
        : `Priced at ${formatMoney(listing.price, 'PKR')}`,
    )
  }

  // Category.
  if (req.category) {
    if (matchesCategory(listing, req.category)) {
      score += 30
      reasons.push(`Matches what you asked for: ${listingCategoryText(listing)}`)
    }
  } else if (req.section) {
    score += 10
  }

  // Purpose / must-have / preference relevance from the listing's own text.
  const haystack =
    `${listing.title} ${listing.description} ${listingCategoryText(listing)}`.toLowerCase()
  const matchedTerms = requirementTerms(req).filter((term) => haystack.includes(term))
  if (matchedTerms.length > 0) {
    score += Math.min(25, matchedTerms.length * 9)
    reasons.push(`Listing mentions: ${matchedTerms.slice(0, 3).join(', ')}`)
  }

  // Condition preference vs the seller's own condition note.
  const conditionText = conditionTextOf(listing)
  if (req.conditionPreference && conditionText) {
    if (conditionMatchesPref(conditionText, req.conditionPreference)) {
      score += 12
      reasons.push(`Seller describes the condition as: ${conditionText}`)
    }
  } else if (conditionText) {
    reasons.push(`Seller describes the condition as: ${conditionText}`)
  }

  // Location.
  if (locationMatches(listing, req.locationText)) {
    score += 10
    reasons.push(
      `Located in ${listing.location.area}, ${listing.location.city} — the area you mentioned`,
    )
  } else {
    reasons.push(`Located in ${listing.location.area}, ${listing.location.city}`)
  }

  // Deal type the user asked for.
  if (req.dealType && listing.listingType === req.dealType) score += 5

  const finalScore = Math.max(5, Math.min(100, Math.round(score)))
  return {
    listing,
    score: finalScore,
    matchPercent: Math.min(97, finalScore),
    matchLabel:
      finalScore >= 70
        ? 'Strong match'
        : finalScore >= ADVISOR_STRONG_SCORE
          ? 'Good match'
          : finalScore >= 35
            ? 'Close match'
            : 'Possible match',
    reasons: reasons.slice(0, 4),
  }
}

/** Rank a pool of listings; over-budget listings never appear. */
export function rankAdvisorResults(
  listings: Listing[],
  req: AdvisorRequirements,
  limit: number = ADVISOR_RESULT_LIMIT,
): AdvisorRecommendation[] {
  return listings
    .map((listing) => scoreAdvisorListing(listing, req))
    .filter((r): r is AdvisorRecommendation => r !== null)
    .sort(
      (a, b) =>
        b.score - a.score || b.listing.createdAt.localeCompare(a.listing.createdAt),
    )
    .slice(0, limit)
}

// ---------------------------------------------------------------------------
// Scenarios — A strong / B closest alternatives / C honest empty
// ---------------------------------------------------------------------------

export type AdvisorScenario = 'A' | 'B' | 'C'
export type AdvisorLimitingFactor = 'budget' | 'category' | 'availability' | null

export interface AdvisorOutcome {
  scenario: AdvisorScenario
  recommendations: AdvisorRecommendation[]
  /** For Scenario B: exactly what the top results do NOT fully satisfy. */
  compromises: string[]
  /** For Scenario C: which requirement is blocking the search. */
  limitingFactor: AdvisorLimitingFactor
}

function compromisesFor(top: AdvisorRecommendation, req: AdvisorRequirements): string[] {
  const notes: string[] = []
  const listing = top.listing
  if (req.category && !matchesCategory(listing, req.category)) {
    notes.push(`Not exactly "${req.category}" — this is ${listingCategoryText(listing)}`)
  }
  if (req.conditionPreference) {
    const conditionText = conditionTextOf(listing)
    if (!conditionText || !conditionMatchesPref(conditionText, req.conditionPreference)) {
      notes.push(
        conditionText
          ? `Condition differs from what you asked: seller says "${conditionText}"`
          : 'The seller has not stated a condition for this one',
      )
    }
  }
  const haystack =
    `${listing.title} ${listing.description} ${listingCategoryText(listing)}`.toLowerCase()
  for (const pref of [...req.preferences, ...req.mustHaves]) {
    const token = pref.toLowerCase().trim()
    if (token.length >= 3 && !haystack.includes(token)) {
      notes.push(`Does not mention "${pref}" in its listing`)
      if (notes.length >= 3) break
    }
  }
  if (req.locationText && !locationMatches(listing, req.locationText)) {
    notes.push(`Not in ${req.locationText} — it is in ${listing.location.area}, ${listing.location.city}`)
  }
  if (notes.length === 0) {
    notes.push('Within your budget, but it only partly matches your preferences')
  }
  return notes.slice(0, 3)
}

/**
 * Fetch the recent catalog for the requirements' section and produce
 * the scenario outcome. Budget stays HARD at every step — relaxation
 * here means accepting weaker preference matches (Scenario B), never
 * a higher price.
 */
export async function runAdvisorSearch(req: AdvisorRequirements): Promise<AdvisorOutcome> {
  const page = await getListingsPage({
    section: req.section ?? 'all',
    pageSize: 100,
  })
  const pool = page.items
  const ranked = rankAdvisorResults(pool, req, ADVISOR_RESULT_LIMIT)

  if (ranked.some((r) => r.score >= ADVISOR_STRONG_SCORE)) {
    return { scenario: 'A', recommendations: ranked, compromises: [], limitingFactor: null }
  }
  if (ranked.length > 0) {
    return {
      scenario: 'B',
      recommendations: ranked,
      compromises: compromisesFor(ranked[0], req),
      limitingFactor: null,
    }
  }

  // Scenario C — name the limiting requirement honestly.
  const inCategory = pool.filter(
    (l) =>
      l.status === 'active' &&
      (!req.section || l.section === req.section) &&
      matchesCategory(l, req.category),
  )
  const limitingFactor: AdvisorLimitingFactor =
    req.maxBudgetPkr != null && inCategory.length > 0
      ? 'budget'
      : req.category || req.keywords.length > 0
        ? 'category'
        : 'availability'
  return { scenario: 'C', recommendations: [], compromises: [], limitingFactor }
}
