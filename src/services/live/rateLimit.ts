import { doc, getDoc, setDoc, Timestamp } from 'firebase/firestore/lite'
import { getDb } from '../firebase'
import { ApiError } from '../errors'
import {
  AI_ANALYSIS_RATE_LIMIT,
  AI_SEARCH_RATE_LIMIT,
  checkWindow,
  LISTING_RATE_LIMIT,
  MESSAGE_RATE_LIMIT,
  type WindowState,
} from '@/utils/rateLimit'

/**
 * Live rate limiting (Phase 8). Each user has a counter document at
 * rateLimits/{uid}. Before creating a listing/message, the client
 * bumps the counter and binds it to the new document's id
 * (lastListingId / lastMessageId); Firestore rules then only allow
 * the create when the counter names that exact id and the window
 * count is within the limit — so the quota can't be skipped by a
 * hand-crafted create, and resets when the window expires.
 */

interface CounterDoc {
  listingsCount?: number
  listingsWindowStartTs?: Timestamp
  lastListingId?: string
  messagesCount?: number
  messagesWindowStartTs?: Timestamp
  lastMessageId?: string
  aiAnalysisCount?: number
  aiAnalysisWindowStartTs?: Timestamp
  aiSearchCount?: number
  aiSearchWindowStartTs?: Timestamp
}

function toWindowState(count?: number, start?: Timestamp): WindowState {
  return { count: count ?? 0, windowStart: start ? start.toDate().toISOString() : null }
}

async function bump(uid: string, kind: 'listings' | 'messages', targetId: string): Promise<void> {
  const db = getDb()
  const ref = doc(db, 'rateLimits', uid)
  const snap = await getDoc(ref)
  const data = (snap.exists() ? snap.data() : {}) as CounterDoc
  const nowIso = new Date().toISOString()

  if (kind === 'listings') {
    const decision = checkWindow(
      toWindowState(data.listingsCount, data.listingsWindowStartTs),
      nowIso,
      LISTING_RATE_LIMIT.limit,
      LISTING_RATE_LIMIT.windowMs,
    )
    if (!decision.allowed) {
      throw new ApiError(
        'rate-limited',
        'You can publish at most 10 listings in 24 hours — try again later.',
      )
    }
    await setDoc(
      ref,
      {
        listingsCount: decision.count,
        listingsWindowStartTs: Timestamp.fromDate(new Date(decision.windowStart!)),
        lastListingId: targetId,
      },
      { merge: true },
    )
    return
  }

  const decision = checkWindow(
    toWindowState(data.messagesCount, data.messagesWindowStartTs),
    nowIso,
    MESSAGE_RATE_LIMIT.limit,
    MESSAGE_RATE_LIMIT.windowMs,
  )
  if (!decision.allowed) {
    throw new ApiError('rate-limited', 'You are sending messages too fast — wait a minute.')
  }
  await setDoc(
    ref,
    {
      messagesCount: decision.count,
      messagesWindowStartTs: Timestamp.fromDate(new Date(decision.windowStart!)),
      lastMessageId: targetId,
    },
    { merge: true },
  )
}

/**
 * AI photo analysis quota (Phase 1 prototype). Unlike listings and
 * messages there is no created document to bind the counter to — the
 * Gemini free tier is a shared project-wide pool (~20 Flash calls a
 * day), so this is a plain per-user daily cap enforced client-side and
 * bounded by the rateLimits rules (counts may only rise by 1 or reset).
 * Throws ApiError('rate-limited') when the window is exhausted.
 */
export async function bumpAiAnalysisQuota(uid: string): Promise<void> {
  const db = getDb()
  const ref = doc(db, 'rateLimits', uid)
  const snap = await getDoc(ref)
  const data = (snap.exists() ? snap.data() : {}) as CounterDoc
  const nowIso = new Date().toISOString()
  const decision = checkWindow(
    toWindowState(data.aiAnalysisCount, data.aiAnalysisWindowStartTs),
    nowIso,
    AI_ANALYSIS_RATE_LIMIT.limit,
    AI_ANALYSIS_RATE_LIMIT.windowMs,
  )
  if (!decision.allowed) {
    throw new ApiError(
      'rate-limited',
      'You have used your 3 free AI photo analyses for today — the AI fills are capped while NeighborMart is on the free AI plan. You can still fill everything in manually, or try AI again tomorrow.',
    )
  }
  await setDoc(
    ref,
    {
      aiAnalysisCount: decision.count,
      aiAnalysisWindowStartTs: Timestamp.fromDate(new Date(decision.windowStart!)),
    },
    { merge: true },
  )
}

/**
 * AI smart-search quota (Feature 2). Same shape as the photo-analysis
 * cap: a plain per-user daily counter on the shared rateLimits/{uid}
 * doc, bounded by the rules (rise by 1 or reset only). Parsing runs on
 * Flash-Lite (~500 free calls/day project-wide), hence the higher cap.
 * Throws ApiError('rate-limited') when the window is exhausted.
 */
export async function bumpAiSearchQuota(uid: string): Promise<void> {
  const db = getDb()
  const ref = doc(db, 'rateLimits', uid)
  const snap = await getDoc(ref)
  const data = (snap.exists() ? snap.data() : {}) as CounterDoc
  const nowIso = new Date().toISOString()
  const decision = checkWindow(
    toWindowState(data.aiSearchCount, data.aiSearchWindowStartTs),
    nowIso,
    AI_SEARCH_RATE_LIMIT.limit,
    AI_SEARCH_RATE_LIMIT.windowMs,
  )
  if (!decision.allowed) {
    throw new ApiError(
      'rate-limited',
      'You have used your 20 free AI searches for today — try again tomorrow, or use the normal filters.',
    )
  }
  await setDoc(
    ref,
    {
      aiSearchCount: decision.count,
      aiSearchWindowStartTs: Timestamp.fromDate(new Date(decision.windowStart!)),
    },
    { merge: true },
  )
}

export function bumpListingQuota(uid: string, listingId: string) {
  return bump(uid, 'listings', listingId)
}

export function bumpMessageQuota(uid: string, messageId: string) {
  return bump(uid, 'messages', messageId)
}
