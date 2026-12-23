import { describe, expect, it } from 'vitest'
import type { Listing } from '@/types'
import { effectiveRequirements, requirementLabels, requiresTerms } from './requirements'

const base = {
  id: 'l1', ownerId: 'o1', title: 'Drill', description: 'x', price: 0, currency: 'PKR',
  priceUnit: 'fixed', negotiable: false, photos: [], location: { lat: 0, lng: 0, city: 'Sahiwal', area: '' },
  status: 'active', createdAt: '', updatedAt: '', views: 0,
} as const

describe('requirements', () => {
  it('old item listing defaults to CNIC copy + original', () => {
    const listing = { ...base, section: 'items', listingType: 'borrow', details: { category: 'Tools', condition: 'good', depositAmount: 5000, maxDurationDays: 7, pickupPreference: 'either', pickupInstructions: 'porch' } } as unknown as Listing
    const req = effectiveRequirements(listing)
    expect(req.cnicCopy).toBe(true)
    expect(req.originalCnic).toBe(true)
    expect(req.securityDeposit).toBe(5000)
    expect(requirementLabels(req).join(' ')).toContain('CNIC copy')
  })
  it('self-drive vehicle forces licence; sell/arena excluded', () => {
    const car = { ...base, section: 'vehicles', listingType: 'rent', price: 12000, priceUnit: 'day', details: { make: 'Toyota', model: 'Corolla', year: 2021, mileageKm: 1, fuelType: 'petrol', transmission: 'automatic', condition: 'good', withDriver: false, registrationCity: 'Lahore' } } as unknown as Listing
    expect(effectiveRequirements(car).drivingLicence).toBe(true)
    expect(requiresTerms(car)).toBe(true)
    expect(requiresTerms({ section: 'vehicles', listingType: 'sell' })).toBe(false)
    expect(requiresTerms({ section: 'arenas', listingType: 'rent' })).toBe(false)
  })
})
