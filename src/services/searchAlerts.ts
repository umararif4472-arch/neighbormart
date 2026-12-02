import type { SearchAlert, SearchAlertFilters } from '@/types'
import { sanitizeText } from '@/utils/sanitize'
import { ApiError } from './errors'
import { clone, getStore, nextId, simulateLatency } from './store'

export type { SearchAlert, SearchAlertFilters }

/**
 * Saved search alerts (Feature 2). A signed-in user whose smart search
 * found nothing can save the request; the browse page lists it back so
 * they can re-run it later. HONEST SCOPE: alerts are stored, never
 * sent — there is no push/email sender in this release (no Cloud
 * Functions), and no copy anywhere may promise a notification.
 */

/** Save a smart-search request for one user. Newest alerts list first. */
export async function createSearchAlert(
  uid: string,
  text: string,
  filters: SearchAlertFilters,
): Promise<SearchAlert> {
  await simulateLatency()
  if (!uid) throw new ApiError('unauthenticated', 'Sign in to save an alert.')
  const clean = sanitizeText(text, 300).trim()
  if (!clean) {
    throw new ApiError('invalid', 'There is nothing to save yet — run a smart search first.')
  }
  const alert: SearchAlert = {
    id: nextId('alert'),
    uid,
    text: clean,
    filters: clone(filters),
    createdAt: new Date().toISOString(),
    active: true,
  }
  getStore().searchAlerts.push(alert)
  return clone(alert)
}

/** One user's saved alerts, newest first. Never returns anyone else's. */
export async function getSearchAlerts(uid: string): Promise<SearchAlert[]> {
  await simulateLatency()
  if (!uid) return []
  const mine = getStore()
    .searchAlerts.filter((alert) => alert.uid === uid)
    .sort((a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt))
  return clone(mine)
}

/** Delete one of the user's own alerts. */
export async function deleteSearchAlert(alertId: string, uid: string): Promise<void> {
  await simulateLatency(80, 200)
  const store = getStore()
  const index = store.searchAlerts.findIndex((alert) => alert.id === alertId)
  if (index === -1) throw new ApiError('not-found', 'That alert no longer exists.')
  if (store.searchAlerts[index].uid !== uid) {
    throw new ApiError('forbidden', 'You can only delete your own alerts.')
  }
  store.searchAlerts.splice(index, 1)
}
