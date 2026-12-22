import { describe, expect, it } from 'vitest'
import { SAMPLE_PRODUCTS, SAMPLE_SHOWROOMS, filterProducts, filterShowrooms, slugify } from './showrooms'
import { validateCreateListingInput } from './listingValidation'

describe('showrooms', () => {
  it('slugifies names', () => { expect(slugify('Rana Motors!')).toBe('rana-motors') })
  it('filters by type and search', () => {
    expect(filterShowrooms(SAMPLE_SHOWROOMS, 'car')).toHaveLength(1)
    expect(filterShowrooms(SAMPLE_SHOWROOMS, 'all', 'sahiwal').length).toBeGreaterThan(0)
  })
  it('filters products rent/sell/purchase', () => {
    expect(filterProducts(SAMPLE_PRODUCTS, 'purchase').every(p => p.listingType === 'purchase')).toBe(true)
    expect(filterProducts(SAMPLE_PRODUCTS, 'rent').length).toBeGreaterThan(0)
  })
  it('purchase listing requires a showroom; individual sell still valid shape', () => {
    const base = { ownerId:'u1', section:'vehicles' as const, title:'Car wanted', description:'We purchase your car today', price:100000, priceUnit:'fixed' as const, negotiable:true, photos:[], details:{make:'Toyota',model:'Corolla',year:2020,mileageKm:1,fuelType:'petrol' as const,transmission:'manual' as const,condition:'Good',withDriver:false,registrationCity:'Sahiwal'} }
    expect(validateCreateListingInput({ ...base, listingType:'purchase' }).listingType).toBeTruthy()
    expect(validateCreateListingInput({ ...base, listingType:'purchase', showroomId:'s1', showroomName:'Rana Motors' }).listingType).toBeUndefined()
  })
})
