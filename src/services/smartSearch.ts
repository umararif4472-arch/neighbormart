import Fuse from 'fuse.js'
import type { Listing } from '@/types'
import { formatMoney } from '@/utils/money'
import type { AiSearchFilters } from './aiService'
import { isFirebaseConfigured } from './firebase'
import { getListingsPage as mockGetListingsPage } from './listings'
import { getListingsPage as liveGetListingsPage } from './live/listings'

/**
 * Smart search execution (Feature 2). Turns the AI-parsed filters from
 * aiService.parseSearchRequest into actual listings, in three steps:
 *
 *   1. EXACT — the canonical paged query (section + deal type run
 *      server-side; category + max price are applied client-side over
 *      the fetched page, because Firestore cannot combine a price
 *      range with createdAt ordering — see services/pagination.ts).
 *   2. RELAX — while results are thin (< 3), loosen one dimension at
 *      a time in a fixed order (budget ×1.5 → drop budget → drop deal
 *      type → drop category), narrating each loosening in plain
 *      English so the user knows why results widened.
 *   3. FUZZY — if exact matching found nothing at all, Fuse.js ranks
 *      the ~100 most recent listings by how closely their title /
 *      description / category matches the keywords (typos included).
 *
 * No embeddings, no new backend, nothing paid.
 */

const getListingsPage: typeof mockGetListingsPage = isFirebaseConfigured
  ? (liveGetListingsPage as unknown as typeof mockGetListingsPage)
  : mockGetListingsPage

/** Results at or above this count stop the relaxation ladder. */
export const SMART_SEARCH_TARGET = 3
/** How many fuzzy matches the fallback returns at most. */
export const FUZZY_RESULT_LIMIT = 12
/** How many recent listings the fuzzy fallback scans. */
const FUZZY_SCAN_SIZE = 100

export interface SmartSearchResult {
  listings: Listing[]
  /** Plain-English notes for each relaxation that was applied. */
  relaxedNotes: string[]
  /** True when the listings came from the Fuse.js fallback. */
  usedFuzzy: boolean
}

// ---------------------------------------------------------------------------
// Category matching — each section stores its "category" differently
// ---------------------------------------------------------------------------

/** The searchable category text of a listing, whatever its section. */
export function listingCategoryText(listing: Listing): string {
  switch (listing.section) {
    case 'items':
      return listing.details.category
    case 'properties':
      return listing.details.propertyType
    case 'vehicles':
      return `${listing.details.make} ${listing.details.model}`
    case 'arenas':
      return listing.details.sportTypes.join(' ')
  }
}

/** Does this listing belong to the parsed category? Null = any. */
export function matchesCategory(listing: Listing, category: string | null): boolean {
  if (!category) return true
  const wanted = category.trim().toLowerCase()
  if (!wanted) return true
  switch (listing.section) {
    case 'items':
      return listing.details.category.toLowerCase() === wanted
    case 'properties':
      return listing.details.propertyType.toLowerCase() === wanted
    case 'vehicles': {
      const combined = listingCategoryText(listing).toLowerCase()
      return combined.includes(wanted) || wanted.includes(listing.details.make.toLowerCase())
    }
    case 'arenas':
      return listing.details.sportTypes.some(
        (sport) => sport.toLowerCase().includes(wanted) || wanted.includes(sport.toLowerCase()),
      )
  }
}

// ---------------------------------------------------------------------------
// Relaxation planning (pure — the order is a product decision, keep it here)
// ---------------------------------------------------------------------------

export interface RelaxationStep {
  filters: AiSearchFilters
  /** What this step loosened vs the original request; null for step 0. */
  note: string | null
}

/**
 * The ladder of filter sets to try, strictest first. A step exists
 * only when its dimension was actually set in the parsed filters:
 *   0. as parsed
 *   1. budget ×1.5          (only when a budget was given)
 *   2. budget dropped       (only when a budget was given)
 *   3. deal type dropped    (only when a deal type was given)
 *   4. category dropped     (only when a category was given)
 */
export function planRelaxation(filters: AiSearchFilters): RelaxationStep[] {
  const steps: RelaxationStep[] = [{ filters, note: null }]
  let current = filters

  if (current.maxBudgetPkr != null) {
    const raised = Math.round(current.maxBudgetPkr * 1.5)
    const original = current.maxBudgetPkr
    current = { ...current, maxBudgetPkr: raised }
    steps.push({
      filters: current,
      note: `Nothing under ${formatMoney(original, 'PKR')} — showing up to ${formatMoney(raised, 'PKR')}.`,
    })
    current = { ...current, maxBudgetPkr: null }
    steps.push({
      filters: current,
      note: 'Nothing within that budget — showing all prices.',
    })
  }

  if (current.dealType != null) {
    const dealType = current.dealType
    current = { ...current, dealType: null }
    steps.push({
      filters: current,
      note:
        dealType === 'borrow'
          ? 'Nothing free to borrow — showing rentals and items for sale too.'
          : dealType === 'rent'
            ? 'Nothing for rent matched — showing all deal types.'
            : 'Nothing for sale matched — showing all deal types.',
    })
  }

  if (current.category != null) {
    const category = current.category
    current = { ...current, category: null }
    steps.push({
      filters: current,
      note: `Nothing in ${category} — showing all categories.`,
    })
  }

  return steps
}

// ---------------------------------------------------------------------------
// Exact matching over the canonical paged query
// ---------------------------------------------------------------------------

async function fetchExact(stepFilters: AiSearchFilters): Promise<Listing[]> {
  const page = await getListingsPage({
    section: stepFilters.section ?? 'all',
    listingType: stepFilters.dealType ?? 'all',
    pageSize: 24,
  })
  return page.items.filter(
    (listing) =>
      matchesCategory(listing, stepFilters.category) &&
      (stepFilters.maxBudgetPkr == null || listing.price <= stepFilters.maxBudgetPkr),
  )
}

/** Listings that mention a keyword float first (stable partition). */
function rankByKeywords(listings: Listing[], keywords: string[]): Listing[] {
  if (keywords.length === 0) return listings
  const needles = keywords.map((k) => k.toLowerCase())
  const mentions = (listing: Listing) => {
    const haystack =
      `${listing.title} ${listing.description} ${listingCategoryText(listing)}`.toLowerCase()
    return needles.some((needle) => haystack.includes(needle))
  }
  return [...listings.filter(mentions), ...listings.filter((l) => !mentions(l))]
}

// ---------------------------------------------------------------------------
// Fuzzy fallback (Fuse.js over the most recent listings)
// ---------------------------------------------------------------------------

interface FuzzyRecord {
  listing: Listing
  title: string
  description: string
  categoryText: string
}

/**
 * Rank listings by fuzzy closeness to the keywords. Pure and exported
 * for tests: Fuse score 0 is a perfect match; the 0.45 threshold
 * keeps typo-level closeness ("dril" → "drill") and drops the rest.
 */
export function fuzzyMatchListings(
  listings: Listing[],
  keywords: string[],
  limit: number = FUZZY_RESULT_LIMIT,
): Listing[] {
  const query = keywords.join(' ').trim()
  if (!query) return []
  const records: FuzzyRecord[] = listings.map((listing) => ({
    listing,
    title: listing.title,
    description: listing.description,
    categoryText: listingCategoryText(listing),
  }))
  const fuse = new Fuse(records, {
    keys: [
      { name: 'title', weight: 0.5 },
      { name: 'categoryText', weight: 0.3 },
      { name: 'description', weight: 0.2 },
    ],
    threshold: 0.45,
    ignoreLocation: true,
    minMatchCharLength: 2,
    includeScore: true,
  })
  return fuse
    .search(query)
    .filter((hit) => (hit.score ?? 1) <= 0.45)
    .slice(0, limit)
    .map((hit) => hit.item.listing)
}

// ---------------------------------------------------------------------------
// The pipeline
// ---------------------------------------------------------------------------

export async function runSmartSearch(filters: AiSearchFilters): Promise<SmartSearchResult> {
  const steps = planRelaxation(filters)
  const notesSoFar: string[] = []
  let best: { listings: Listing[]; notes: string[] } = { listings: [], notes: [] }

  for (const step of steps) {
    if (step.note) notesSoFar.push(step.note)
    const results = await fetchExact(step.filters)
    if (results.length > best.listings.length) {
      best = { listings: results, notes: [...notesSoFar] }
    }
    if (results.length >= SMART_SEARCH_TARGET) {
      return {
        listings: rankByKeywords(results, filters.keywords),
        relaxedNotes: notesSoFar,
        usedFuzzy: false,
      }
    }
  }

  if (best.listings.length > 0) {
    return {
      listings: rankByKeywords(best.listings, filters.keywords),
      relaxedNotes: best.notes,
      usedFuzzy: false,
    }
  }

  // Nothing exact at any looseness — fuzzy over the recent catalog.
  if (filters.keywords.length > 0) {
    const recent = await getListingsPage({
      section: filters.section ?? 'all',
      pageSize: FUZZY_SCAN_SIZE,
    })
    const fuzzy = fuzzyMatchListings(recent.items, filters.keywords)
    if (fuzzy.length > 0) {
      return { listings: fuzzy, relaxedNotes: notesSoFar, usedFuzzy: true }
    }
  }

  return { listings: [], relaxedNotes: notesSoFar, usedFuzzy: false }
}
