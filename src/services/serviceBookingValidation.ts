import type { CreateServiceBookingInput, ServiceTimeWindow } from '@/types'
import { SERVICE_TIME_WINDOWS } from '@/types'
import { getServiceById } from './servicesCatalog'

/**
 * Pure validation for the service booking form — shared by the booking
 * UI (per-field errors) and both service backends (which refuse invalid
 * input with a typed error). Mirrors the listingValidation style:
 * a field → message map, empty when the input is good.
 */

export type ServiceBookingErrors = Partial<
  Record<'serviceId' | 'area' | 'phone' | 'preferredDate' | 'timeWindow', string>
>

const TIME_WINDOW_VALUES = SERVICE_TIME_WINDOWS.map((w) => w.value) as string[]

/** Today's date as a local 'yyyy-mm-dd' string (matches <input type="date">). */
function todayInputValue(): string {
  const now = new Date()
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`
}

export function validateServiceBookingInput(
  input: CreateServiceBookingInput,
): ServiceBookingErrors {
  const errors: ServiceBookingErrors = {}

  if (!getServiceById(input.serviceId)) {
    errors.serviceId = 'Pick one of the services.'
  }

  const area = (input.area ?? '').trim()
  if (!area) {
    errors.area = 'Tell us the area — e.g. DHA Phase 5, Johar Town, Gulberg.'
  } else if (area.length < 3) {
    errors.area = 'That area looks too short — add a little more detail.'
  }

  // Basic PK phone check, in the spirit of the onboarding check (which
  // counts digits): a full mobile is 11 digits (0300…) or 12 with the
  // 92 country code; accept 10–13 digits to allow landline-style input.
  const phoneRaw = (input.phone ?? '').trim()
  const phoneDigits = phoneRaw.replace(/\D/g, '')
  if (!phoneRaw) {
    errors.phone = 'We need a phone number to confirm your booking.'
  } else if (phoneDigits.length < 10 || phoneDigits.length > 13) {
    errors.phone = 'That phone number looks incomplete — enter your full number, e.g. 0300 1234567.'
  }

  const date = (input.preferredDate ?? '').trim()
  if (!date) {
    errors.preferredDate = 'Pick the day that suits you.'
  } else if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || Number.isNaN(Date.parse(date))) {
    errors.preferredDate = 'That date does not look right — pick a day from the calendar.'
  } else if (date < todayInputValue()) {
    errors.preferredDate = 'That day has already passed — pick a day from today onwards.'
  }

  if (!TIME_WINDOW_VALUES.includes(input.timeWindow as ServiceTimeWindow)) {
    errors.timeWindow = 'Pick morning, afternoon or evening.'
  }

  return errors
}

/** First error message in field order — what the services throw. */
export function firstServiceBookingError(errors: ServiceBookingErrors): string | null {
  return (
    errors.serviceId ??
    errors.area ??
    errors.phone ??
    errors.preferredDate ??
    errors.timeWindow ??
    null
  )
}
