import { describe, expect, it } from 'vitest'
import { SERVICES_CATALOG, getServiceById } from './servicesCatalog'

/**
 * Services catalog integrity — the catalog is the single source for
 * names/prices across the cards, the booking form and booking
 * snapshots, so a bad entry (duplicate id, nonsense price) must fail
 * loudly here instead of in production.
 */

describe('SERVICES_CATALOG', () => {
  it('has the three launch services with unique ids', () => {
    const ids = SERVICES_CATALOG.map((s) => s.id)
    expect(ids).toEqual(['sell-it-for-me', 'car-inspection', 'house-inspection'])
    expect(new Set(ids).size).toBe(ids.length)
    for (const id of ids) expect(getServiceById(id)?.id).toBe(id)
    expect(getServiceById('nope')).toBeUndefined()
  })

  it('every entry is complete: copy, three steps, an honest price note', () => {
    for (const service of SERVICES_CATALOG) {
      expect(service.name.length).toBeGreaterThan(0)
      expect(service.tagline.length).toBeGreaterThan(0)
      expect(service.description.length).toBeGreaterThan(40)
      expect(service.howItWorks).toHaveLength(3)
      expect(service.priceNote.length).toBeGreaterThan(0)
    }
  })

  it('flat-fee inspections carry sane prices; Sell It For Me is percent-only', () => {
    const car = getServiceById('car-inspection')
    const house = getServiceById('house-inspection')
    const sell = getServiceById('sell-it-for-me')
    expect(car?.pricePkr).toBe(3500)
    expect(house?.pricePkr).toBe(5000)
    for (const flat of [car, house]) {
      expect(flat?.pricePkr).toBeGreaterThan(0)
      expect(flat?.priceNote).toMatch(/No online payment/)
    }
    expect(sell?.pricePkr).toBeNull()
    expect(sell?.priceNote).toMatch(/5%/)
    expect(sell?.priceNote).toMatch(/only if it sells/i)
  })
})
