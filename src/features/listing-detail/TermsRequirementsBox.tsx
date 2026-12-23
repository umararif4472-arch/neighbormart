import type { Listing } from '@/types'
import { PLATFORM_NOT_RESPONSIBLE, effectiveRequirements, requirementLabels } from '@/utils/requirements'
import { formatMoney } from '@/utils/money'

/**
 * Borrower/renter Terms & Requirements step inside the request popup.
 * Owner's ticked requirements + borrower responsibilities + platform
 * disclaimer; agree checkbox is required before the request can be sent.
 * Documents are shown physically at pickup — never uploaded/stored.
 */
export function TermsRequirementsBox({
  listing,
  priceTotal,
  agreed,
  onAgreedChange,
  error,
}: {
  listing: Listing
  priceTotal: number | null
  agreed: boolean
  onAgreedChange: (v: boolean) => void
  error?: string
}) {
  const req = effectiveRequirements(listing)
  const isVehicle = listing.section === 'vehicles'
  return (
    <fieldset className="flex flex-col gap-3 rounded-3xl border border-terracotta-200 dark:border-terracotta-900 bg-terracotta-50/60 dark:bg-terracotta-900/30 p-4">
      <legend className="px-1 font-display text-base font-bold text-bark">
        Terms &amp; Requirements
      </legend>
      {priceTotal != null && (
        <p className="text-sm font-semibold text-bark">
          Total: {formatMoney(priceTotal, listing.currency)}
          {req.securityDeposit ? ` + security deposit ${formatMoney(req.securityDeposit, listing.currency)} (refundable)` : ''}
        </p>
      )}
      <div>
        <p className="text-sm font-bold text-bark">You must bring at pickup:</p>
        <ul className="mt-1 list-disc pl-5 text-sm text-bark-light">
          {requirementLabels(req).map((label) => (
            <li key={label}>{label}</li>
          ))}
        </ul>
        <p className="mt-1 text-xs text-bark-light">
          Owner checks documents physically before handover. NeighborMart does not upload or store
          your CNIC/licence images.
        </p>
      </div>
      <div>
        <p className="text-sm font-bold text-bark">Your responsibilities:</p>
        <ul className="mt-1 list-disc pl-5 text-sm text-bark-light">
          <li>Return on time, in the condition received; late return may be charged extra.</li>
          <li>Damage, loss{isVehicle ? ', accident' : ''} during your period is your responsibility.</li>
          {isVehicle && (
            <>
              <li>Return with the same fuel level; traffic/e-challans during rental are yours.</li>
              <li>Only the licensed renter may drive. No sub-renting or lending further.</li>
              <li>Condition photos + meter reading at pickup and return.</li>
            </>
          )}
          {!isVehicle && <li>Condition photos at pickup and return. Do not lend it further.</li>}
        </ul>
      </div>
      <p className="rounded-2xl bg-surface p-3 text-xs leading-relaxed text-bark-light">
        {PLATFORM_NOT_RESPONSIBLE}
      </p>
      <label className="flex items-start gap-2 text-sm font-semibold text-bark">
        <input
          type="checkbox"
          checked={agreed}
          onChange={(e) => onAgreedChange(e.target.checked)}
          className="mt-0.5 h-4 w-4 accent-terracotta-600"
        />
        <span>
          I agree to these terms and I will bring the required documents/security at pickup.
        </span>
      </label>
      {error && (
        <p role="alert" className="text-xs font-medium text-red-700 dark:text-red-300">
          {error}
        </p>
      )}
    </fieldset>
  )
}
