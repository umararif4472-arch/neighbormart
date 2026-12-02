import { describe, expect, it } from 'vitest'
import type { SearchAlertFilters } from '@/types'
import { searchAlertsApi } from './index'

/**
 * Saved search alerts (mock backend — the live twin implements the
 * same contract against Firestore, owner-scoped by the rules).
 */

const FILTERS: SearchAlertFilters = {
  section: 'items',
  category: 'Tools',
  dealType: 'borrow',
  maxBudgetPkr: 2000,
  keywords: ['drill'],
}

describe('searchAlertsApi (mock)', () => {
  it('saves an alert and lists it back, newest first', async () => {
    const uid = 'alert-user-basic'
    const first = await searchAlertsApi.createSearchAlert(uid, 'a drill to borrow', FILTERS)
    expect(first.uid).toBe(uid)
    expect(first.text).toBe('a drill to borrow')
    expect(first.filters).toEqual(FILTERS)
    expect(first.active).toBe(true)

    const second = await searchAlertsApi.createSearchAlert(uid, 'a ladder for the weekend', {
      ...FILTERS,
      keywords: ['ladder'],
    })
    const mine = await searchAlertsApi.getSearchAlerts(uid)
    expect(mine.map((a) => a.id)).toEqual([second.id, first.id])
  })

  it('never shows one user the alerts of another', async () => {
    await searchAlertsApi.createSearchAlert('alert-user-a', 'a drill to borrow', FILTERS)
    const forB = await searchAlertsApi.getSearchAlerts('alert-user-b')
    expect(forB.every((a) => a.uid === 'alert-user-b')).toBe(true)
    expect(forB).toHaveLength(0)
  })

  it('deletes an own alert, and refuses to delete someone else\u2019s', async () => {
    const uid = 'alert-user-delete'
    const alert = await searchAlertsApi.createSearchAlert(uid, 'a tent for camping', FILTERS)
    await expect(
      searchAlertsApi.deleteSearchAlert(alert.id, 'alert-user-intruder'),
    ).rejects.toMatchObject({ code: 'forbidden' })
    await searchAlertsApi.deleteSearchAlert(alert.id, uid)
    expect(await searchAlertsApi.getSearchAlerts(uid)).toHaveLength(0)
    await expect(searchAlertsApi.deleteSearchAlert(alert.id, uid)).rejects.toMatchObject({
      code: 'not-found',
    })
  })

  it('rejects empty text and signed-out saves', async () => {
    await expect(
      searchAlertsApi.createSearchAlert('alert-user-x', '   ', FILTERS),
    ).rejects.toMatchObject({
      code: 'invalid',
    })
    await expect(searchAlertsApi.createSearchAlert('', 'a drill', FILTERS)).rejects.toMatchObject({
      code: 'unauthenticated',
    })
  })
})
