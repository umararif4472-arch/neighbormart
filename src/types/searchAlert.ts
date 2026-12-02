import type { ISODateString } from './common'
import type { ListingSection, ListingType } from './listing'

/**
 * Saved search alert (Feature 2 — smart search). A signed-in user can
 * save a smart-search request that found nothing, so they can re-run
 * it later from the browse page. Honest scope for this release: the
 * alert is only stored and listed back to its owner — NO notification
 * is ever sent (there is no push/email sender without Cloud
 * Functions), and the UI copy must never promise one.
 */

/** The validated filter shape an AI parse produces (aiService owns it). */
export interface SearchAlertFilters {
  section: ListingSection | null
  /** ITEM_CATEGORIES / PROPERTY_TYPES value, or free text for vehicles/arenas. */
  category: string | null
  dealType: ListingType | null
  maxBudgetPkr: number | null
  keywords: string[]
}

export interface SearchAlert {
  id: string
  /** Owner — alerts are private to their creator. */
  uid: string
  /** The original natural-language request, as typed/spoken. */
  text: string
  filters: SearchAlertFilters
  createdAt: ISODateString
  active: boolean
}
