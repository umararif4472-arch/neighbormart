import {
  addDoc,
  collection,
  doc,
  getDoc,
  getDocs,
  limit,
  orderBy,
  query,
  updateDoc,
  where,
} from 'firebase/firestore/lite'
import type {
  CreateServiceBookingInput,
  ServiceBooking,
  ServiceBookingStatus,
  User,
} from '@/types'
import { sanitizeText } from '@/utils/sanitize'
import { ApiError } from '../errors'
import { getDb } from '../firebase'
import { getServiceById } from '../servicesCatalog'
import {
  firstServiceBookingError,
  validateServiceBookingInput,
} from '../serviceBookingValidation'
import { COLLECTIONS, fromDoc, fromDocs } from './firestoreData'

export type { CreateServiceBookingInput, ServiceBooking, ServiceBookingStatus }

/**
 * NeighborMart Services bookings — LIVE Firestore implementation,
 * mirroring services/serviceBookings. Docs live in `serviceBookings`;
 * firestore.rules make them owner-private (create/read/cancel own)
 * with admins able to read all and move statuses. Payment stays
 * offline — nothing here charges anyone.
 */

const bookingsCol = () => collection(getDb(), COLLECTIONS.serviceBookings)

async function requireAdmin(actorId: string): Promise<User> {
  const actor = fromDoc<User>(await getDoc(doc(getDb(), COLLECTIONS.users, actorId)))
  if (!actor || actor.role !== 'admin') {
    throw new ApiError('forbidden', 'Admin access required.')
  }
  return actor
}

async function bookingOrThrow(bookingId: string): Promise<ServiceBooking> {
  const booking = fromDoc<ServiceBooking>(await getDoc(doc(bookingsCol(), bookingId)))
  if (!booking) throw new ApiError('not-found', 'That booking no longer exists.')
  return booking
}

const byNewest = (a: ServiceBooking, b: ServiceBooking) =>
  Date.parse(b.createdAt) - Date.parse(a.createdAt)

export async function createServiceBooking(
  uid: string,
  input: CreateServiceBookingInput,
): Promise<ServiceBooking> {
  if (!uid) throw new ApiError('unauthenticated', 'Sign in to book a service.')
  const problem = firstServiceBookingError(validateServiceBookingInput(input))
  if (problem) throw new ApiError('invalid', problem)
  const service = getServiceById(input.serviceId)
  if (!service) throw new ApiError('invalid', 'Pick one of the services.')

  const booking: Omit<ServiceBooking, 'id'> = {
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
  const ref = await addDoc(bookingsCol(), booking)
  return { ...booking, id: ref.id }
}

export async function getMyServiceBookings(uid: string): Promise<ServiceBooking[]> {
  if (!uid) return []
  // where(uid) only, sorted in memory — per-user counts are small and
  // this avoids needing a composite index (same pattern as alerts).
  const snap = await getDocs(query(bookingsCol(), where('uid', '==', uid)))
  return fromDocs<ServiceBooking>(snap.docs).sort(byNewest)
}

export async function cancelServiceBooking(
  bookingId: string,
  uid: string,
): Promise<ServiceBooking> {
  const booking = await bookingOrThrow(bookingId)
  if (booking.uid !== uid) {
    throw new ApiError('forbidden', 'You can only cancel your own bookings.')
  }
  if (booking.status !== 'requested') {
    throw new ApiError(
      'invalid',
      `This booking is already ${booking.status} — message the team if you need a change.`,
    )
  }
  await updateDoc(doc(bookingsCol(), bookingId), { status: 'cancelled' })
  return { ...booking, status: 'cancelled' }
}

export async function getAllServiceBookings(actorId: string): Promise<ServiceBooking[]> {
  await requireAdmin(actorId)
  // Single-field orderBy on createdAt — no composite index needed.
  const snap = await getDocs(query(bookingsCol(), orderBy('createdAt', 'desc'), limit(100)))
  return fromDocs<ServiceBooking>(snap.docs)
}

export async function setServiceBookingStatus(
  actorId: string,
  bookingId: string,
  status: Exclude<ServiceBookingStatus, 'requested'>,
): Promise<void> {
  await requireAdmin(actorId)
  await bookingOrThrow(bookingId)
  await updateDoc(doc(bookingsCol(), bookingId), { status })
}
