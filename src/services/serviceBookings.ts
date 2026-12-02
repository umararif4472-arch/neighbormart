import type {
  CreateServiceBookingInput,
  ServiceBooking,
  ServiceBookingStatus,
  User,
} from '@/types'
import { sanitizeText } from '@/utils/sanitize'
import { ApiError } from './errors'
import { getServiceById } from './servicesCatalog'
import {
  firstServiceBookingError,
  validateServiceBookingInput,
} from './serviceBookingValidation'
import { clone, getStore, nextId, simulateLatency } from './store'

export type { CreateServiceBookingInput, ServiceBooking, ServiceBookingStatus }

/**
 * NeighborMart Services bookings (MOCK implementation) — twin of
 * services/live/serviceBookings behind the same signatures. Bookings
 * are worked offline by the team: users create and cancel their own,
 * admins work the queue. Payment is offline (cash / bank transfer when
 * the work is done) — nothing here charges anyone.
 */

type Store = ReturnType<typeof getStore>

function requireAdmin(store: Store, actorId: string): User {
  const actor = store.users.find((u) => u.id === actorId)
  if (!actor || actor.role !== 'admin') {
    throw new ApiError('forbidden', 'Admin access required.')
  }
  return actor
}

function bookingOrThrow(store: Store, bookingId: string): ServiceBooking {
  const booking = store.serviceBookings.find((b) => b.id === bookingId)
  if (!booking) throw new ApiError('not-found', 'That booking no longer exists.')
  return booking
}

const byNewest = (a: ServiceBooking, b: ServiceBooking) =>
  Date.parse(b.createdAt) - Date.parse(a.createdAt)

/**
 * Create a booking for one user. The service name and price are
 * SNAPSHOTTED from the catalog at booking time (null price = the
 * percent-priced Sell It For Me), and every booking starts 'requested'.
 */
export async function createServiceBooking(
  uid: string,
  input: CreateServiceBookingInput,
): Promise<ServiceBooking> {
  await simulateLatency()
  if (!uid) throw new ApiError('unauthenticated', 'Sign in to book a service.')
  const problem = firstServiceBookingError(validateServiceBookingInput(input))
  if (problem) throw new ApiError('invalid', problem)
  const service = getServiceById(input.serviceId)
  if (!service) throw new ApiError('invalid', 'Pick one of the services.')

  const booking: ServiceBooking = {
    id: nextId('svcbk'),
    uid,
    serviceId: service.id,
    serviceName: service.name,
    pricePkr: service.pricePkr,
    listingRef: sanitizeText(input.listingRef ?? '', 300).trim(),
    area: sanitizeText(input.area, 120).trim(),
    phone: sanitizeText(input.phone, 24).trim(),
    preferredDate: input.preferredDate,
    timeWindow: input.timeWindow,
    notes: sanitizeText(input.notes ?? '', 1000).trim(),
    status: 'requested',
    createdAt: new Date().toISOString(),
  }
  getStore().serviceBookings.push(booking)
  return clone(booking)
}

/** One user's bookings, newest first. Never returns anyone else's. */
export async function getMyServiceBookings(uid: string): Promise<ServiceBooking[]> {
  await simulateLatency()
  if (!uid) return []
  return clone(getStore().serviceBookings.filter((b) => b.uid === uid).sort(byNewest))
}

/** Owner cancel — only a still-'requested' booking can be cancelled. */
export async function cancelServiceBooking(
  bookingId: string,
  uid: string,
): Promise<ServiceBooking> {
  await simulateLatency(80, 200)
  const booking = bookingOrThrow(getStore(), bookingId)
  if (booking.uid !== uid) {
    throw new ApiError('forbidden', 'You can only cancel your own bookings.')
  }
  if (booking.status !== 'requested') {
    throw new ApiError(
      'invalid',
      `This booking is already ${booking.status} — message the team if you need a change.`,
    )
  }
  booking.status = 'cancelled'
  return clone(booking)
}

/** Admin: every booking, newest first (capped like the admin lists). */
export async function getAllServiceBookings(actorId: string): Promise<ServiceBooking[]> {
  await simulateLatency()
  const store = getStore()
  requireAdmin(store, actorId)
  return clone([...store.serviceBookings].sort(byNewest).slice(0, 100))
}

/** Admin: move a booking to confirmed / completed / cancelled. */
export async function setServiceBookingStatus(
  actorId: string,
  bookingId: string,
  status: Exclude<ServiceBookingStatus, 'requested'>,
): Promise<void> {
  await simulateLatency()
  const store = getStore()
  requireAdmin(store, actorId)
  bookingOrThrow(store, bookingId).status = status
}
