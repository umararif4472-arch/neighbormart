import type { Listing, ListingRequirements } from '@/types'

export const TERMS_VERSION = 1

/** Borrow/rent deals that carry compulsory Terms & Requirements (arenas excluded). */
export function requiresTerms(listing: Pick<Listing, 'section' | 'listingType'>): boolean {
  return listing.section !== 'arenas' && (listing.listingType === 'borrow' || listing.listingType === 'rent')
}

export function isSelfDriveVehicle(listing: Listing): boolean {
  return listing.section === 'vehicles' && !listing.details.withDriver
}

/**
 * Effective requirements for a listing. New listings store the owner's
 * ticks; old listings (posted before this feature) default to CNIC copy +
 * original CNIC, plus driving licence for self-drive vehicles.
 */
export function effectiveRequirements(listing: Listing): ListingRequirements {
  const stored = listing.requirements
  const itemDeposit =
    listing.section === 'items' ? listing.details.depositAmount : null
  return {
    cnicCopy: true,
    originalCnic: true,
    drivingLicence: isSelfDriveVehicle(listing) ? true : Boolean(stored?.drivingLicence),
    securityCheque: Boolean(stored?.securityCheque),
    securityDeposit: stored?.securityDeposit ?? itemDeposit ?? null,
    utilityBill: Boolean(stored?.utilityBill),
    guarantor: Boolean(stored?.guarantor),
    ownerAcknowledged: Boolean(stored?.ownerAcknowledged),
  }
}

export function requirementLabels(req: ListingRequirements): string[] {
  const labels: string[] = []
  if (req.cnicCopy) labels.push('CNIC copy (photocopy stays with owner till return)')
  if (req.originalCnic) labels.push('Original CNIC shown at pickup')
  if (req.drivingLicence) labels.push('Valid driving licence (original shown at pickup)')
  if (req.securityCheque) labels.push('Security cheque (returned on safe return)')
  if (req.securityDeposit != null && req.securityDeposit > 0)
    labels.push(`Security cash deposit Rs ${req.securityDeposit.toLocaleString('en-PK')} (refunded on safe return)`)
  if (req.utilityBill) labels.push('Utility bill / address proof')
  if (req.guarantor) labels.push('Guarantor / reference (name + mobile at pickup)')
  return labels
}

export const PLATFORM_NOT_RESPONSIBLE =
  'NeighborMart is only a platform connecting owner and borrower/renter. NeighborMart is not responsible for any loss, damage, fraud, accident, challan or dispute between users. The owner must verify the ticked documents/security physically before handover; the borrower/renter is responsible for safe, on-time return.'

import type { BorrowPeriod, TermsSnapshot } from '@/types'

/** Snapshot agreed terms from the listing itself (never trusted from client). */
export function buildTermsSnapshot(listing: Listing, period: BorrowPeriod): TermsSnapshot {
  const req = effectiveRequirements(listing)
  const days = Math.max(1, Math.round((Date.parse(period.end) - Date.parse(period.start)) / 86_400_000) + 1)
  const units =
    listing.priceUnit === 'week' ? Math.ceil(days / 7)
    : listing.priceUnit === 'month' ? Math.ceil(days / 30)
    : listing.priceUnit === 'hour' ? days * 24
    : listing.priceUnit === 'day' ? days
    : 1
  return {
    requirements: req,
    priceTotal: listing.listingType === 'borrow' ? 0 : units * listing.price,
    deposit: req.securityDeposit,
    pickupAt: period.start,
    returnBy: period.end,
  }
}
