import {
  addDoc,
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  where,
} from 'firebase/firestore/lite'
import type { SearchAlert, SearchAlertFilters } from '@/types'
import { sanitizeText } from '@/utils/sanitize'
import { ApiError } from '../errors'
import { getDb } from '../firebase'
import { COLLECTIONS, fromDoc, fromDocs } from './firestoreData'

export type { SearchAlert, SearchAlertFilters }

/**
 * Live saved search alerts (Firestore) — twin of services/searchAlerts
 * behind the same signatures. Docs live in `searchAlerts` with the
 * owner's uid on them; firestore.rules makes them owner-private
 * (create/read/delete own, no updates). Stored only — no notification
 * is ever sent in this release.
 */

export async function createSearchAlert(
  uid: string,
  text: string,
  filters: SearchAlertFilters,
): Promise<SearchAlert> {
  if (!uid) throw new ApiError('unauthenticated', 'Sign in to save an alert.')
  const clean = sanitizeText(text, 300).trim()
  if (!clean) {
    throw new ApiError('invalid', 'There is nothing to save yet — run a smart search first.')
  }
  const alert: Omit<SearchAlert, 'id'> = {
    uid,
    text: clean,
    filters,
    createdAt: new Date().toISOString(),
    active: true,
  }
  const ref = await addDoc(collection(getDb(), COLLECTIONS.searchAlerts), alert)
  return { ...alert, id: ref.id }
}

export async function getSearchAlerts(uid: string): Promise<SearchAlert[]> {
  if (!uid) return []
  // where(uid) only, sorted in memory: alert counts per user are tiny,
  // and this avoids needing a composite index for the collection.
  const snap = await getDocs(
    query(collection(getDb(), COLLECTIONS.searchAlerts), where('uid', '==', uid)),
  )
  return fromDocs<SearchAlert>(snap.docs).sort(
    (a, b) => Date.parse(b.createdAt) - Date.parse(a.createdAt),
  )
}

export async function deleteSearchAlert(alertId: string, uid: string): Promise<void> {
  const ref = doc(getDb(), COLLECTIONS.searchAlerts, alertId)
  const existing = fromDoc<SearchAlert>(await getDoc(ref))
  if (!existing) throw new ApiError('not-found', 'That alert no longer exists.')
  if (existing.uid !== uid) {
    throw new ApiError('forbidden', 'You can only delete your own alerts.')
  }
  await deleteDoc(ref)
}
