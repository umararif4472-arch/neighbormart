import type { ISODateString } from './common'

/**
 * NeighborMart Services — first-class offerings where the provider is
 * NeighborMart itself, not a user listing (Sell It For Me, car and house
 * inspections). A booking is a request the team works offline: in this
 * release there is NO online payment — the customer pays when the
 * service is done (cash or bank transfer), and UI copy must say so.
 */

export type ServiceBookingStatus = 'requested' | 'confirmed' | 'completed' | 'cancelled'

export type ServiceTimeWindow = 'morning' | 'afternoon' | 'evening'

export const SERVICE_TIME_WINDOWS: Array<{ value: ServiceTimeWindow; label: string }> = [
  { value: 'morning', label: 'Morning' },
  { value: 'afternoon', label: 'Afternoon' },
  { value: 'evening', label: 'Evening' },
]

export interface ServiceBooking {
  id: string
  /** Owner — bookings are private to their creator (and admins). */
  uid: string
  /** Catalog id, e.g. 'car-inspection' (see services/servicesCatalog). */
  serviceId: string
  /** Service name snapshot at booking time. */
  serviceName: string
  /**
   * Price snapshot at booking time. Null for the percent-priced service
   * (Sell It For Me — 5% of the final sale price, only if it sells).
   */
  pricePkr: number | null
  /** Optional free-text link/id of the related listing. */
  listingRef: string
  /** Area of Lahore where the service happens. */
  area: string
  phone: string
  /** Preferred day, as picked in the form: 'yyyy-mm-dd'. */
  preferredDate: string
  timeWindow: ServiceTimeWindow
  notes: string
  status: ServiceBookingStatus
  createdAt: ISODateString
}

/** What the booking form submits; the service adds uid/status/snapshots. */
export interface CreateServiceBookingInput {
  serviceId: string
  listingRef?: string
  area: string
  phone: string
  preferredDate: string
  timeWindow: ServiceTimeWindow
  notes?: string
}
