import { beforeAll, describe, expect, it } from 'vitest'
import type { CreateServiceBookingInput } from '@/types'
import { serviceBookingsApi } from './index'
import { validateServiceBookingInput } from './serviceBookingValidation'
import { getStore } from './store'

/**
 * NeighborMart Services bookings (mock backend — the live twin
 * implements the same contract against Firestore, owner/admin-scoped
 * by the rules). Covers the pure form validator, price snapshots,
 * owner isolation, the cancel transition, and the admin queue.
 */

const ADMIN = 'u-maya'

beforeAll(() => {
  // Same test-only admin grant as admin.test.ts.
  const maya = getStore().users.find((u) => u.id === ADMIN)
  if (maya) maya.role = 'admin'
})

function futureDate(daysAhead = 7): string {
  const d = new Date(Date.now() + daysAhead * 24 * 3600 * 1000)
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
}

const GOOD_INPUT: CreateServiceBookingInput = {
  serviceId: 'car-inspection',
  area: 'DHA Phase 5',
  phone: '0300 1234567',
  preferredDate: futureDate(),
  timeWindow: 'morning',
}

describe('validateServiceBookingInput', () => {
  it('accepts a complete booking', () => {
    expect(validateServiceBookingInput(GOOD_INPUT)).toEqual({})
    expect(
      validateServiceBookingInput({ ...GOOD_INPUT, phone: '+92 300 1234567' }),
    ).toEqual({})
  })

  it('requires area, phone and date', () => {
    const errors = validateServiceBookingInput({
      ...GOOD_INPUT,
      area: '  ',
      phone: '',
      preferredDate: '',
    })
    expect(errors.area).toBeTruthy()
    expect(errors.phone).toBeTruthy()
    expect(errors.preferredDate).toBeTruthy()
  })

  it('rejects too-short and too-long phone numbers', () => {
    expect(validateServiceBookingInput({ ...GOOD_INPUT, phone: '12345' }).phone).toBeTruthy()
    expect(
      validateServiceBookingInput({ ...GOOD_INPUT, phone: '0300 1234567 8901' }).phone,
    ).toBeTruthy()
  })

  it('rejects past dates, malformed dates, unknown services and windows', () => {
    expect(
      validateServiceBookingInput({ ...GOOD_INPUT, preferredDate: '2020-01-01' }).preferredDate,
    ).toBeTruthy()
    expect(
      validateServiceBookingInput({ ...GOOD_INPUT, preferredDate: 'next Friday' }).preferredDate,
    ).toBeTruthy()
    expect(
      validateServiceBookingInput({ ...GOOD_INPUT, serviceId: 'rocket-rental' }).serviceId,
    ).toBeTruthy()
    expect(
      validateServiceBookingInput({
        ...GOOD_INPUT,
        timeWindow: 'midnight' as CreateServiceBookingInput['timeWindow'],
      }).timeWindow,
    ).toBeTruthy()
  })
})

describe('serviceBookingsApi (mock)', () => {
  it('creates a booking with the catalog price snapshotted, starting at requested', async () => {
    const uid = 'svc-user-create'
    const booking = await serviceBookingsApi.createServiceBooking(uid, GOOD_INPUT)
    expect(booking.uid).toBe(uid)
    expect(booking.serviceId).toBe('car-inspection')
    expect(booking.serviceName).toBe('Car Inspection')
    expect(booking.pricePkr).toBe(3500)
    expect(booking.status).toBe('requested')
    expect(booking.area).toBe('DHA Phase 5')
  })

  it('snapshots a null price for the percent-priced Sell It For Me', async () => {
    const booking = await serviceBookingsApi.createServiceBooking('svc-user-percent', {
      ...GOOD_INPUT,
      serviceId: 'sell-it-for-me',
    })
    expect(booking.serviceName).toBe('Sell It For Me')
    expect(booking.pricePkr).toBeNull()
  })

  it('refuses invalid input and signed-out creates', async () => {
    await expect(
      serviceBookingsApi.createServiceBooking('svc-user-bad', { ...GOOD_INPUT, phone: '' }),
    ).rejects.toMatchObject({ code: 'invalid' })
    await expect(
      serviceBookingsApi.createServiceBooking('svc-user-bad', { ...GOOD_INPUT, area: '' }),
    ).rejects.toMatchObject({ code: 'invalid' })
    await expect(
      serviceBookingsApi.createServiceBooking('svc-user-bad', {
        ...GOOD_INPUT,
        preferredDate: '',
      }),
    ).rejects.toMatchObject({ code: 'invalid' })
    await expect(serviceBookingsApi.createServiceBooking('', GOOD_INPUT)).rejects.toMatchObject({
      code: 'unauthenticated',
    })
  })

  it("lists only the owner's bookings, newest first", async () => {
    const uid = 'svc-user-list'
    const first = await serviceBookingsApi.createServiceBooking(uid, GOOD_INPUT)
    const second = await serviceBookingsApi.createServiceBooking(uid, {
      ...GOOD_INPUT,
      serviceId: 'house-inspection',
    })
    await serviceBookingsApi.createServiceBooking('svc-user-other', GOOD_INPUT)
    const mine = await serviceBookingsApi.getMyServiceBookings(uid)
    expect(mine.map((b) => b.id)).toEqual([second.id, first.id])
    expect(mine.every((b) => b.uid === uid)).toBe(true)
    expect(await serviceBookingsApi.getMyServiceBookings('svc-user-none')).toEqual([])
  })

  it('owner can cancel a requested booking — and only their own, only once', async () => {
    const uid = 'svc-user-cancel'
    const booking = await serviceBookingsApi.createServiceBooking(uid, GOOD_INPUT)
    await expect(
      serviceBookingsApi.cancelServiceBooking(booking.id, 'svc-user-intruder'),
    ).rejects.toMatchObject({ code: 'forbidden' })
    const cancelled = await serviceBookingsApi.cancelServiceBooking(booking.id, uid)
    expect(cancelled.status).toBe('cancelled')
    // No longer 'requested' — a second cancel is refused.
    await expect(serviceBookingsApi.cancelServiceBooking(booking.id, uid)).rejects.toMatchObject({
      code: 'invalid',
    })
  })

  it('admins see every booking and can move statuses; members cannot', async () => {
    const booking = await serviceBookingsApi.createServiceBooking('svc-user-admin-view', {
      ...GOOD_INPUT,
      serviceId: 'house-inspection',
    })
    await expect(serviceBookingsApi.getAllServiceBookings('u-leo')).rejects.toMatchObject({
      code: 'forbidden',
    })
    const all = await serviceBookingsApi.getAllServiceBookings(ADMIN)
    expect(all.some((b) => b.id === booking.id)).toBe(true)
    expect(all.length).toBeLessThanOrEqual(100)

    await expect(
      serviceBookingsApi.setServiceBookingStatus('u-leo', booking.id, 'confirmed'),
    ).rejects.toMatchObject({ code: 'forbidden' })
    await serviceBookingsApi.setServiceBookingStatus(ADMIN, booking.id, 'confirmed')
    const [mine] = await serviceBookingsApi.getMyServiceBookings('svc-user-admin-view')
    expect(mine.status).toBe('confirmed')
    // A confirmed booking can no longer be cancelled by its owner.
    await expect(
      serviceBookingsApi.cancelServiceBooking(booking.id, 'svc-user-admin-view'),
    ).rejects.toMatchObject({ code: 'invalid' })
    await serviceBookingsApi.setServiceBookingStatus(ADMIN, booking.id, 'completed')
    const [after] = await serviceBookingsApi.getMyServiceBookings('svc-user-admin-view')
    expect(after.status).toBe('completed')
  })
})
