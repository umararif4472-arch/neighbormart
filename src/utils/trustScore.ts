import type {
  ISODateString,
  Review,
  TrustHistory,
  TrustScoreResult,
  TrustTierName,
  User,
} from '@/types'
import { daysBetween } from './dates'

/**
 * Trust tiers and their thresholds. Trust is the currency of this app —
 * these definitions drive badges, colors, and copy across the UI.
 */
export interface TrustTier {
  name: TrustTierName
  minScore: number
  emoji: string
  description: string
}

export const TRUST_TIERS: readonly TrustTier[] = [
  {
    name: 'New Neighbor',
    minScore: 0,
    emoji: '🌱',
    description: 'Just joined — everyone starts here. First on-time return levels you up.',
  },
  {
    name: 'Reliable',
    minScore: 25,
    emoji: '🤝',
    description: 'Has completed borrows and shows up as promised.',
  },
  {
    name: 'Trusted',
    minScore: 50,
    emoji: '⭐',
    description: 'Consistent, on-time, and well reviewed by the block.',
  },
  {
    name: 'Community Pillar',
    minScore: 75,
    emoji: '🌳',
    description: 'The neighbor every street wishes it had. Lends early, returns on time.',
  },
]

/**
 * How the score is built — max total 100. THE ACTUAL FORMULA (the /trust
 * explainer renders these same numbers). Extended in Phase 2 so sellers
 * and renters — not just borrowers — build trust:
 *
 *   1. On-time return rate  ×  30 pts, scaled by volume
 *        rate = onTimeReturns / totalReturns (a no-return history is neutral,
 *        not zero — see onTimeRatePoints)
 *        volume = min(totalReturns, 8) / 8   (full weight at 8 returns)
 *        points = 30 × rate × volume
 *        A LATE RETURN is the only thing that can subtract: it lowers the
 *        rate AND the volume still grows — on-time vs late visibly differs.
 *   2. Reviews: 25 pts — count (cap 10) × average rating / 5.
 *   3. Completed deals: 15 pts — deals finished in ANY role (borrows
 *        returned, lends completed, sales, rentals hosted), full at 20.
 *        This is the factor that lets a seller or a car owner build a
 *        score without ever borrowing anything.
 *   4. Verified profile: 10 pts (4 phone + 3 email + 3 ID).
 *   5. Account age: 5 pts (~1 pt per 146 days, full at ~2 years).
 *   6. Responsiveness: 15 × (responses within 24h ÷ incoming requests)
 *      × confidence min(requests,10)/10. Zero history earns 0.
 *   7. Admin-confirmed reports/damage: −5 each, capped −20.
 *      Open/dismissed/unreviewed reports never deduct.
 */
export const TRUST_WEIGHTS = {
  ON_TIME_MAX: 30,
  ON_TIME_VOLUME_FULL_AT: 8, // returns needed for full volume weight
  REVIEWS_MAX: 25,
  REVIEWS_COUNTED_MAX: 10, // only the 10 most recent count
  DEALS_MAX: 15,
  DEALS_FULL_AT: 20, // completed deals (any role) for full deal points
  VERIFICATION_MAX: 10, // split across phone / email / ID below
  PHONE_POINTS: 4,
  EMAIL_POINTS: 3,
  ID_POINTS: 3,
  ACCOUNT_AGE_MAX: 5,
  ACCOUNT_AGE_DAYS_PER_POINT: 146, // full marks at ~2 years
  RESPONSIVENESS_MAX: 15,
  RESPONSE_FULL_AT: 10,
  PENALTY_PER_CONFIRMED: 5,
  PENALTY_MAX: 20,
} as const

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value))
}

/**
 * Points from on-time returns. Rate-based (not just a count): every late
 * return drags the rate down while the volume keeps climbing, so an
 * on-time return and a late return produce clearly different scores.
 * Users with zero returns yet are neutral (0) — not punished.
 */
export function onTimeRatePoints(onTimeReturns: number, totalReturns: number): number {
  if (totalReturns <= 0) return 0
  const rate = clamp(onTimeReturns / totalReturns, 0, 1)
  const volume = clamp(totalReturns / TRUST_WEIGHTS.ON_TIME_VOLUME_FULL_AT, 0, 1)
  return Math.round(TRUST_WEIGHTS.ON_TIME_MAX * rate * volume)
}

/**
 * The core business logic of the app: turn a user's history into a
 * 0–100 trust score plus tier.
 *
 * PURE — no I/O, no clocks created internally, deterministic for a given
 * input. Trivially testable and safe to call from render.
 */
export function calculateTrustScore(history: TrustHistory): TrustScoreResult {
  // 1. On-time return rate — the backbone of trust.
  const onTimeReturns = onTimeRatePoints(history.onTimeReturns, history.totalReturns)

  // 2. Reviews — count (capped) scaled by average rating.
  const reviewsReceived = history.reviewsReceived
  const reviewCount = Math.min(reviewsReceived.length, TRUST_WEIGHTS.REVIEWS_COUNTED_MAX)
  const rawAvg = reviewsReceived.length
    ? reviewsReceived.reduce((sum, r) => sum + clamp(r.rating, 1, 5), 0) / reviewsReceived.length
    : 0
  const avgRating = clamp(rawAvg, 0, 5)
  const reviews = Math.round(
    (reviewCount / TRUST_WEIGHTS.REVIEWS_COUNTED_MAX) * (avgRating / 5) * TRUST_WEIGHTS.REVIEWS_MAX,
  )

  // 3. Completed deals in any role — the seller/renter on-ramp to trust.
  const completedDeals = Math.round(
    clamp(history.completedDeals / TRUST_WEIGHTS.DEALS_FULL_AT, 0, 1) * TRUST_WEIGHTS.DEALS_MAX,
  )

  // 4. Verified profile info (ID is the strongest single signal).
  const verification =
    (history.phoneVerified ? TRUST_WEIGHTS.PHONE_POINTS : 0) +
    (history.emailVerified ? TRUST_WEIGHTS.EMAIL_POINTS : 0) +
    (history.idVerified ? TRUST_WEIGHTS.ID_POINTS : 0)

  // 5. Account age — slowly earned, slowly maxed.
  const accountAge = Math.min(
    Math.round(history.accountAgeDays / TRUST_WEIGHTS.ACCOUNT_AGE_DAYS_PER_POINT),
    TRUST_WEIGHTS.ACCOUNT_AGE_MAX,
  )

  // 6. Responsiveness — real incoming-request behaviour, confidence-scaled
  // so no history (or one lucky reply) cannot earn the full 15.
  const opportunities = Math.max(0, Math.floor(history.responseOpportunities || 0))
  const within24h = clamp(Math.floor(history.responsesWithin24h || 0), 0, opportunities)
  const responsiveness =
    opportunities <= 0
      ? 0
      : Math.round(
          TRUST_WEIGHTS.RESPONSIVENESS_MAX *
            (within24h / opportunities) *
            clamp(opportunities / TRUST_WEIGHTS.RESPONSE_FULL_AT, 0, 1),
        )

  // 7. Only admin-confirmed reports/damage deduct, capped.
  const confirmedPenalty = clamp(
    Math.round(history.confirmedPenaltyPoints || 0),
    0,
    TRUST_WEIGHTS.PENALTY_MAX,
  )

  const total = clamp(
    onTimeReturns + reviews + completedDeals + verification + accountAge + responsiveness - confirmedPenalty,
    0,
    100,
  )

  return {
    total,
    tierName: tierForScore(total).name,
    breakdown: {
      onTimeReturns,
      reviews,
      completedDeals,
      verification,
      accountAge,
      responsiveness,
      confirmedPenalty,
    },
  }
}

/** Resolve the tier a score lands in (scores are clamped to 0–100). */
export function tierForScore(score: number): TrustTier {
  const clamped = clamp(score, 0, 100)
  let tier = TRUST_TIERS[0]
  for (const candidate of TRUST_TIERS) {
    if (clamped >= candidate.minScore) tier = candidate
  }
  return tier
}

/** Look up a full tier definition by name. */
export function tierByName(name: TrustTierName): TrustTier {
  return TRUST_TIERS.find((t) => t.name === name) ?? TRUST_TIERS[0]
}

/**
 * Assemble a TrustHistory from app data. `now` is a parameter (with a
 * default) so callers and tests stay deterministic.
 */
export function buildTrustHistory(
  user: User,
  reviewsReceived: readonly Review[],
  now: ISODateString = new Date().toISOString(),
): TrustHistory {
  return {
    onTimeReturns: user.stats.onTimeReturns,
    totalReturns: user.stats.onTimeReturns + user.stats.lateReturns,
    reviewsReceived: reviewsReceived.map((r) => ({ rating: r.rating })),
    phoneVerified: user.phoneVerified,
    emailVerified: user.emailVerified,
    idVerified: user.idVerified,
    completedDeals:
      user.stats.successfulLends +
      user.stats.successfulBorrows +
      user.stats.salesCompleted +
      user.stats.rentalsHosted,
    accountAgeDays: Math.max(0, daysBetween(user.joinedAt, now)),
    responseOpportunities: user.trustSignals?.responseOpportunities ?? 0,
    responsesWithin24h: user.trustSignals?.responsesWithin24h ?? 0,
    confirmedPenaltyPoints: user.trustSignals?.confirmedPenaltyPoints ?? 0,
  }
}
