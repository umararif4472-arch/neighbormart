import type { ISODateString, LatLng } from './common'

/** Trust tier names, ordered from lowest to highest reputation. */
export type TrustTierName = 'New Neighbor' | 'Reliable' | 'Trusted' | 'Community Pillar'

/** Point contributions per trust factor; they sum to the 0–100 total. */
export interface TrustBreakdown {
  onTimeReturns: number
  reviews: number
  completedDeals: number
  verification: number
  accountAge: number
  responsiveness: number
  /** Deduction from admin-confirmed reports/damage (0–20). */
  confirmedPenalty: number
}

/** Result of running the trust score calculation over a user's history. */
export interface TrustScoreResult {
  total: number // 0–100
  tierName: TrustTierName
  breakdown: TrustBreakdown
}

/**
 * The inputs the (pure) trust score calculation needs — deliberately
 * decoupled from the User model so `calculateTrustScore` can be unit
 * tested without building user objects.
 */
export interface TrustHistory {
  /** Returns the user completed on time (as a borrower). */
  onTimeReturns: number
  /** ALL completed returns, on-time + late — the denominator of the rate. */
  totalReturns: number
  /** Ratings (1–5) other people left about this user, in either role. */
  reviewsReceived: ReadonlyArray<{ rating: number }>
  phoneVerified: boolean
  emailVerified: boolean
  /** Government/CNIC-style ID check — the strongest verification signal. */
  idVerified: boolean
  /**
   * Deals the user completed in ANY role: borrows returned, lends
   * completed, items sold, rentals hosted. Sellers and renters build
   * trust through deals, not only through returns.
   */
  completedDeals: number
  /** Days since the user joined. */
  accountAgeDays: number
  /** Incoming requests that gave the user a chance to respond. */
  responseOpportunities: number
  /** Of those, owner approve/decline responses within 24 hours. */
  responsesWithin24h: number
  /** Admin-confirmed report/damage deduction, capped at 20. */
  confirmedPenaltyPoints: number
}

export type IdVerificationStatus = 'none' | 'pending' | 'approved' | 'rejected'

/**
 * Public, additive trust signals. No CNIC image or number is ever
 * stored — ID verification is only a request/review status + times;
 * an admin checks the physical CNIC outside the app before approval.
 */
export interface TrustSignals {
  responseOpportunities: number
  responsesWithin24h: number
  confirmedPenaltyPoints: number
  confirmedReportCount: number
  idVerificationStatus: IdVerificationStatus
  idVerificationRequestedAt?: ISODateString | null
  idVerificationReviewedAt?: ISODateString | null
  /** Anti-spam binding: last request counted as an opportunity. */
  lastOpportunityRequestId?: string | null
  /** Anti-spam binding: last request counted as a timely response. */
  lastTimelyResponseRequestId?: string | null
}

export const EMPTY_TRUST_SIGNALS: TrustSignals = {
  responseOpportunities: 0,
  responsesWithin24h: 0,
  confirmedPenaltyPoints: 0,
  confirmedReportCount: 0,
  idVerificationStatus: 'none',
  idVerificationRequestedAt: null,
  idVerificationReviewedAt: null,
  lastOpportunityRequestId: null,
  lastTimelyResponseRequestId: null,
}

/** Milestone achievements shown on the profile. */
export interface UserBadge {
  id: string
  label: string
  description: string
  emoji: string
  earnedAt: ISODateString
}

/** Deal counters kept up to date by the service layer. */
export interface UserStats {
  successfulLends: number
  successfulBorrows: number
  /** Deals completed as the seller. */
  salesCompleted: number
  /** Deals completed as the owner of a rented listing (car, room, arena…). */
  rentalsHosted: number
  onTimeReturns: number
  lateReturns: number
}

export interface User {
  id: string
  name: string
  avatarUrl: string
  bio: string
  /** City the user is based in (listings inherit it on publish). */
  city: string
  neighborhood: string
  homeLocation: LatLng
  joinedAt: ISODateString
  /** Contact number in international format (e.g. +92 300 1234567). */
  phone: string
  /**
   * Owner-controlled contact visibility (Phase 5): when true, listing
   * pages show call / WhatsApp buttons for this user. Default false —
   * in-app chat is the always-on channel.
   */
  showPhone: boolean
  phoneVerified: boolean
  emailVerified: boolean
  idVerified: boolean
  /**
   * Phase 6 onboarding: false/absent on a brand-new profile means the
   * 3-step setup (confirm details → city/area → interests) still needs
   * doing. Seed/demo profiles predate the flag and count as done when
   * they already carry a city + area — see utils/onboarding.
   */
  onboardingCompleted?: boolean
  /** Marketplace interests picked during onboarding (chip labels). */
  interests?: string[]
  /**
   * Phase 8 safety: users this account has blocked. Their listings are
   * hidden from browse/landing and they cannot be dealt with.
   */
  blockedUserIds?: string[]
  /** Contact email (admin lookups + account notices). */
  email?: string
  /**
   * Phase 9: a suspended account cannot post listings, send messages
   * or make requests — enforced in the services AND the Firestore
   * rules. Set only by admins.
   */
  suspended?: boolean
  /** How many admin warnings this account has received. */
  warnings?: number
  /**
   * Phase 8 moderation: only 'admin' accounts can read the reports
   * queue and resolve reports. Set manually in Firestore — never by
   * the client (rules prevent self-promotion).
   */
  role?: 'admin' | 'member'
  /** Legacy display field; trust now uses trustSignals counters. */
  responseRate: number
  trustSignals?: TrustSignals
  /** Average response time in minutes ("typically replies in ~45 min"). */
  avgResponseMinutes: number
  stats: UserStats
  badges: UserBadge[]
}
