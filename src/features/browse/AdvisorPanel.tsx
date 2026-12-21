import { useMemo, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import type { Listing, TrustTierName, User } from '@/types'
import {
  parseAdvisorRequest,
  runAdvisorSearch,
  advisorFiltersFromRequirements,
  searchAlertsApi,
  toErrorMessage,
  type AdvisorLanguage,
  type AdvisorOutcome,
  type AdvisorRecommendation,
  type AdvisorRequirements,
} from '@/services'
import { formatMoney } from '@/utils/money'
import { haversineKm } from '@/utils/distance'
import { cn } from '@/utils/cn'
import { useApp } from '@/context/AppContext'
import { useUsersByIds } from '@/hooks/useUsersByIds'
import { useTrustTiers } from '@/hooks/useTrustTiers'
import { Button } from '@/components/ui/Button'
import { ListingCard } from '@/components/listings/ListingCard'
import { MicIcon, XIcon } from '@/components/icons'

// --- Web Speech API (minimal structural types — not in the TS DOM lib) ------

interface SpeechRecognitionResultLike {
  0: { transcript: string }
  isFinal: boolean
}
interface SpeechRecognitionEventLike {
  resultIndex: number
  results: ArrayLike<SpeechRecognitionResultLike>
}
interface SpeechRecognitionErrorLike {
  error: string
}
interface SpeechRecognitionLike {
  lang: string
  interimResults: boolean
  maxAlternatives: number
  onresult: ((event: SpeechRecognitionEventLike) => void) | null
  onerror: ((event: SpeechRecognitionErrorLike) => void) | null
  onend: (() => void) | null
  start: () => void
  stop: () => void
}
type SpeechRecognitionCtor = new () => SpeechRecognitionLike

function speechRecognitionCtor(): SpeechRecognitionCtor | null {
  if (typeof window === 'undefined') return null
  const w = window as unknown as {
    SpeechRecognition?: SpeechRecognitionCtor
    webkitSpeechRecognition?: SpeechRecognitionCtor
  }
  return w.SpeechRecognition ?? w.webkitSpeechRecognition ?? null
}

// --- Copy, in the user's language -------------------------------------------

const COPY: Record<
  AdvisorLanguage,
  {
    foundStrong: string
    foundClose: string
    noneTitle: string
    noneBudget: string
    noneCategory: string
    noneAvailability: string
    saveAlert: string
    savedAlert: string
    refineHint: string
  }
> = {
  en: {
    foundStrong: 'Here is what I found for you on NeighborMart:',
    foundClose:
      'I could not find an exact match for everything, but these are the closest options within your budget:',
    noneTitle: 'I searched NeighborMart, but nothing suitable is listed right now.',
    noneBudget:
      'Listings like this exist, but they are priced above the budget you gave. Increasing the budget may help.',
    noneCategory: 'Nothing in this category is listed at the moment — listings come and go.',
    noneAvailability: 'The marketplace is quiet for this right now — listings come and go.',
    saveAlert: 'Save this search as an alert',
    savedAlert: 'Alert saved',
    refineHint: 'Want to change something? Just say it — for example, "10 hazar aur barha doon" or "used bhi chalegi".',
  },
  'roman-ur': {
    foundStrong: 'NeighborMart par aap ke liye ye options mile hain:',
    foundClose:
      'Har cheez ka exact match nahi mila, lekin aap ke budget ke andar ye sab se qareebi options hain:',
    noneTitle: 'Maine NeighborMart par dhoondha, lekin filhal koi munasib cheez listed nahi hai.',
    noneBudget:
      'Is qisam ki listings maujood hain, lekin un ki qeemat aap ke budget se zyada hai. Budget barhane se madad mil sakti hai.',
    noneCategory: 'Is category mein filhal kuch listed nahi hai — listings aati jaati rehti hain.',
    noneAvailability: 'Filhal is ke liye marketplace khamosh hai — listings aati jaati rehti hain.',
    saveAlert: 'Ye search alert ke tor par save kar dein',
    savedAlert: 'Alert save ho gaya',
    refineHint: 'Kuch badalna hai? Bas keh dein — masalan, "10 hazar aur barha doon" ya "used bhi chalegi".',
  },
  mixed: {
    foundStrong: 'NeighborMart par aap ke liye ye options mile hain:',
    foundClose:
      'Exact match nahi mila, lekin budget ke andar ye closest options hain:',
    noneTitle: 'Maine NeighborMart search kiya, lekin filhal koi suitable cheez listed nahi hai.',
    noneBudget:
      'Aisi listings maujood hain, lekin price aap ke budget se zyada hai. Budget barhane se help ho sakti hai.',
    noneCategory: 'Is category mein filhal kuch listed nahi hai — listings aati jaati rehti hain.',
    noneAvailability: 'Filhal marketplace is ke liye quiet hai — listings aati jaati rehti hain.',
    saveAlert: 'Ye search alert save kar dein',
    savedAlert: 'Alert save ho gaya',
    refineHint: 'Kuch change karna hai? Bas keh dein — "10 hazar aur barha doon" ya "used bhi chalegi".',
  },
  ur: {
    foundStrong: 'نیبرمارٹ پر آپ کے لیے یہ آپشنز ملے ہیں:',
    foundClose: 'ہر چیز کا مکمل میچ نہیں ملا، لیکن آپ کے بجٹ کے اندر یہ قریب ترین آپشنز ہیں:',
    noneTitle: 'میں نے نیبرمارٹ پر تلاش کیا، لیکن فی الحال کوئی مناسب چیز لسٹ نہیں ہے۔',
    noneBudget: 'اس قسم کی لسٹنگز موجود ہیں، لیکن ان کی قیمت آپ کے بجٹ سے زیادہ ہے۔ بجٹ بڑھانے سے مدد مل سکتی ہے۔',
    noneCategory: 'اس کیٹیگری میں فی الحال کچھ لسٹ نہیں ہے — لسٹنگز آتی جاتی رہتی ہیں۔',
    noneAvailability: 'فی الحال اس کے لیے مارکیٹ خاموش ہے — لسٹنگز آتی جاتی رہتی ہیں۔',
    saveAlert: 'یہ تلاش الرٹ کے طور پر محفوظ کریں',
    savedAlert: 'الرٹ محفوظ ہو گیا',
    refineHint: 'کچھ بدلنا ہے؟ بس کہہ دیں — مثلاً "دس ہزار اور بڑھا دوں" یا "یوزڈ بھی چلے گی"۔',
  },
}

interface AdvisorPanelProps {
  /** Null when browsing signed-out (advisor still works; no cap, no alerts). */
  currentUserId: string | null
  /** Bump after saving an alert so SmartSearchBar's alert list reloads. */
  onAlertSaved?: () => void
}

/**
 * AI Voice Shopping Assistant (Smart Product Advisor). The user speaks
 * or types what they need — Urdu, Roman Urdu, English, or mixed — the
 * AI extracts requirements (one capped Flash-Lite call), and real
 * listings are ranked deterministically with field-derived reasons.
 * Session requirements live in state, so follow-ups ("used bhi
 * chalegi", "10 hazar aur barha doon") update the same search.
 * Voice audio is never stored; only the transcript text is used.
 */
export function AdvisorPanel({ currentUserId, onAlertSaved }: AdvisorPanelProps) {
  const { state } = useApp()
  const origin = state.currentUser?.homeLocation ?? null

  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const [listening, setListening] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [speechNote, setSpeechNote] = useState<string | null>(null)
  const [requirements, setRequirements] = useState<AdvisorRequirements | null>(null)
  const [followUp, setFollowUp] = useState<string | null>(null)
  const [outcome, setOutcome] = useState<AdvisorOutcome | null>(null)
  const [lastText, setLastText] = useState('')
  const [alertState, setAlertState] = useState<'idle' | 'saving' | 'saved' | 'error'>('idle')
  const recognitionRef = useRef<SpeechRecognitionLike | null>(null)
  const voiceSupported = useMemo(() => speechRecognitionCtor() !== null, [])

  const language: AdvisorLanguage = requirements?.language ?? 'en'
  const copy = COPY[language]

  const recommendations = useMemo(() => outcome?.recommendations ?? [], [outcome])
  const ownerIds = useMemo(
    () => [...new Set(recommendations.map((r) => r.listing.ownerId))],
    [recommendations],
  )
  const { users: ownerUsers, usersById } = useUsersByIds(ownerIds)
  const ownerTiers = useTrustTiers(ownerUsers)

  /** Full turn: AI parse (capped) → deterministic search over real listings. */
  const ask = async (rawText: string) => {
    const query = rawText.trim()
    if (!query || busy) return
    setBusy(true)
    setError(null)
    setAlertState('idle')
    try {
      const parsed = await parseAdvisorRequest(query, requirements, currentUserId ?? undefined)
      setRequirements(parsed.requirements)
      setFollowUp(parsed.followUpQuestion)
      setLastText(query)
      if (parsed.missing === 'category') {
        setOutcome(null)
      } else {
        setOutcome(await runAdvisorSearch(parsed.requirements))
      }
    } catch (e) {
      setError(toErrorMessage(e))
    } finally {
      setBusy(false)
    }
  }

  /** Re-run the search with edited requirements — no AI call, no quota. */
  const research = async (next: AdvisorRequirements) => {
    setRequirements(next)
    setBusy(true)
    setError(null)
    try {
      setOutcome(await runAdvisorSearch(next))
    } catch (e) {
      setError(toErrorMessage(e))
    } finally {
      setBusy(false)
    }
  }

  const startVoice = () => {
    const Ctor = speechRecognitionCtor()
    if (!Ctor || listening) return
    const recognition = new Ctor()
    // Browser speech recognition runs in ONE language per session;
    // ur-PK handles Urdu script and much Roman Urdu speech in Chrome.
    // The AI parser handles whatever text comes back — Urdu, Roman
    // Urdu, English, or mixed.
    recognition.lang = 'ur-PK'
    recognition.interimResults = true
    recognition.maxAlternatives = 1
    recognition.onresult = (event) => {
      let transcript = ''
      for (let i = 0; i < event.results.length; i++) {
        transcript += event.results[i][0]?.transcript ?? ''
      }
      if (transcript) setText(transcript)
    }
    recognition.onerror = (event) => {
      setListening(false)
      if (event.error === 'not-allowed' || event.error === 'service-not-allowed') {
        setSpeechNote(
          'Microphone permission was denied. You can allow it in your browser settings — or just type what you need below.',
        )
      } else if (event.error === 'no-speech') {
        setSpeechNote("I didn't catch that — please try again, or type what you need.")
      } else if (event.error !== 'aborted') {
        setSpeechNote('Voice input ran into a problem — typing works just as well.')
      }
    }
    recognition.onend = () => setListening(false)
    recognitionRef.current = recognition
    setSpeechNote(null)
    setListening(true)
    try {
      recognition.start()
    } catch {
      setListening(false)
    }
  }

  const saveAlert = async () => {
    if (!currentUserId || !requirements) return
    setAlertState('saving')
    try {
      await searchAlertsApi.createSearchAlert(
        currentUserId,
        lastText || requirements.keywords.join(' ') || 'Advisor search',
        advisorFiltersFromRequirements(requirements),
      )
      setAlertState('saved')
      onAlertSaved?.()
    } catch {
      setAlertState('error')
    }
  }

  const clearChip = (patch: Partial<AdvisorRequirements>) => {
    if (!requirements) return
    void research({ ...requirements, ...patch })
  }

  return (
    <section
      aria-label="AI shopping assistant"
      className="nm-advisor flex flex-col gap-3 rounded-3xl border-2 border-terracotta-600/30 bg-cream px-4 py-4 shadow-sm dark:border-terracotta-800 dark:bg-terracotta-900/40"
    >
      <div className="flex flex-wrap items-center gap-2">
        <h2 className="font-display text-base font-bold text-bark">AI Shopping Assistant</h2>
        <span className="rounded-full bg-terracotta-600 px-2.5 py-0.5 text-[11px] font-semibold text-white">
          Advisor
        </span>
        <p className="w-full text-xs text-bark-light sm:w-auto">
          Tell me your budget and what you need — in Urdu, Roman Urdu, or English — and I will find
          the best matches on NeighborMart.
        </p>
      </div>

      <form
        className="flex flex-col gap-2"
        onSubmit={(e) => {
          e.preventDefault()
          void ask(text)
        }}
      >
        <label htmlFor="advisor-input" className="sr-only">
          Tell the advisor what you are looking for
        </label>
        <textarea
          id="advisor-input"
          dir="auto"
          value={text}
          onChange={(e) => setText(e.target.value)}
          rows={2}
          placeholder="Try: Mera budget 1.3 lakh hai, mujhe rozana chalane ke liye achi average wali bike chahiye"
          className="w-full resize-none rounded-2xl border border-bark/15 bg-surface px-4 py-3 text-sm text-bark shadow-sm transition-colors placeholder:text-bark-light/60 focus-visible:outline-2 focus-visible:outline-terracotta-600"
        />
        <div className="flex flex-wrap items-center gap-2">
          {voiceSupported && (
            <button
              type="button"
              onClick={startVoice}
              disabled={busy}
              aria-pressed={listening}
              className={cn(
                'inline-flex h-[46px] items-center gap-2 rounded-full px-5 text-sm font-semibold shadow-sm transition-colors focus-visible:outline-2 focus-visible:outline-terracotta-600 disabled:cursor-not-allowed disabled:opacity-55',
                listening
                  ? 'bg-red-600 text-white'
                  : 'bg-terracotta-600 text-white hover:bg-terracotta-500',
              )}
            >
              <MicIcon className={cn('h-5 w-5', listening && 'animate-pulse')} />
              {listening ? 'Listening… tap again to stop' : 'Ask AI to Find Something'}
            </button>
          )}
          <Button type="submit" loading={busy} className="h-[46px] px-6">
            {busy ? 'Thinking…' : 'Find for me'}
          </Button>
          {listening && (
            <span role="status" className="inline-flex items-center gap-2 text-xs font-medium text-red-600 dark:text-red-300">
              <span className="h-2.5 w-2.5 animate-ping rounded-full bg-red-500" />
              Recording… speak now. Your words appear above — check them, then tap “Find for me”.
            </span>
          )}
        </div>
      </form>

      {speechNote && (
        <p role="status" className="text-xs font-medium text-bark-light">
          {speechNote}
        </p>
      )}
      {error && (
        <p role="alert" className="text-sm font-medium text-red-700 dark:text-red-300">
          {error}
        </p>
      )}
      {busy && (
        <p role="status" className="flex items-center gap-2 text-xs font-medium text-bark-light">
          The advisor is thinking and checking real listings
          <span aria-hidden className="flex gap-1">
            <span className="nm-think-dot" />
            <span className="nm-think-dot" />
            <span className="nm-think-dot" />
          </span>
        </p>
      )}

      {followUp && !busy && (
        <div
          role="status"
          dir={language === 'ur' ? 'rtl' : undefined}
          className="rounded-2xl border border-terracotta-600/30 bg-surface px-4 py-3 text-sm font-medium text-bark"
        >
          {followUp}
          <span className="mt-1 block text-xs font-normal text-bark-light">
            Answer in the box above — I remember everything you already told me.
          </span>
        </div>
      )}

      {requirements && (requirements.category || requirements.maxBudgetPkr != null || requirements.purpose) && (
        <div className="flex flex-wrap items-center gap-2" aria-label="What the advisor understood">
          <span className="text-xs font-semibold text-bark-light">Understood:</span>
          {requirements.category && (
            <RequirementChip
              label={requirements.category}
              onRemove={() => clearChip({ category: null })}
            />
          )}
          {requirements.maxBudgetPkr != null && (
            <RequirementChip
              label={`Budget up to ${formatMoney(requirements.maxBudgetPkr, 'PKR')}`}
              onRemove={() => clearChip({ maxBudgetPkr: null })}
            />
          )}
          {requirements.conditionPreference && (
            <RequirementChip
              label={`Condition: ${requirements.conditionPreference}`}
              onRemove={() => clearChip({ conditionPreference: null })}
            />
          )}
          {requirements.locationText && (
            <RequirementChip
              label={requirements.locationText}
              onRemove={() => clearChip({ locationText: null })}
            />
          )}
          {requirements.purpose && (
            <span className="inline-flex shrink-0 items-center rounded-full bg-terracotta-600/10 px-3 py-1.5 text-xs font-medium text-terracotta-700 dark:text-terracotta-300">
              For: {requirements.purpose}
            </span>
          )}
        </div>
      )}

      {outcome && !busy && (
        <div className="flex flex-col gap-3">
          {outcome.scenario === 'C' ? (
            <div
              dir={language === 'ur' ? 'rtl' : undefined}
              className="flex flex-col items-start gap-2 rounded-2xl bg-surface px-4 py-4 shadow-sm"
            >
              <p className="text-sm font-semibold text-bark">{copy.noneTitle}</p>
              <p className="text-sm text-bark-light">
                {outcome.limitingFactor === 'budget'
                  ? copy.noneBudget
                  : outcome.limitingFactor === 'category'
                    ? copy.noneCategory
                    : copy.noneAvailability}
              </p>
              <p className="text-xs text-bark-light">
                I will not recommend something unsuitable just to give an answer.
              </p>
              {currentUserId ? (
                <Button
                  variant="secondary"
                  loading={alertState === 'saving'}
                  disabled={alertState === 'saved'}
                  onClick={() => void saveAlert()}
                >
                  {alertState === 'saved' ? copy.savedAlert : copy.saveAlert}
                </Button>
              ) : (
                <Link
                  to="/signin"
                  className="inline-flex h-10 items-center justify-center rounded-full border border-bark/15 bg-surface px-4 text-sm font-semibold text-bark shadow-sm transition-colors hover:border-terracotta-300 hover:text-terracotta-700 dark:hover:text-terracotta-300"
                >
                  Sign in to save an alert
                </Link>
              )}
              {alertState === 'error' && (
                <p role="alert" className="text-xs font-medium text-red-700 dark:text-red-300">
                  Could not save the alert — please try again.
                </p>
              )}
            </div>
          ) : (
            <>
              <p
                role="status"
                dir={language === 'ur' ? 'rtl' : undefined}
                className="text-sm font-medium text-bark"
              >
                {outcome.scenario === 'A' ? copy.foundStrong : copy.foundClose}
              </p>
              {outcome.scenario === 'B' && outcome.compromises.length > 0 && (
                <ul
                  dir={language === 'ur' ? 'rtl' : undefined}
                  className="flex list-none flex-col gap-1 rounded-2xl bg-surface px-4 py-3 text-xs text-bark-light shadow-sm"
                >
                  {outcome.compromises.map((note) => (
                    <li key={note}>• {note}</li>
                  ))}
                </ul>
              )}
              <ul className="nm-stagger grid list-none grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
                {recommendations.map((rec, index) => (
                  <li key={rec.listing.id}>
                    <AdvisorCard
                      rec={rec}
                      isBest={index === 0}
                      owner={usersById(rec.listing.ownerId)}
                      ownerTier={ownerTiers[rec.listing.ownerId] ?? null}
                      distanceKm={origin ? haversineKm(origin, rec.listing.location) : null}
                    />
                  </li>
                ))}
              </ul>
              <p dir={language === 'ur' ? 'rtl' : undefined} className="text-xs text-bark-light">
                {copy.refineHint}
              </p>
            </>
          )}
        </div>
      )}
    </section>
  )
}

function RequirementChip({ label, onRemove }: { label: string; onRemove: () => void }) {
  return (
    <span className="inline-flex shrink-0 items-center gap-1 rounded-full border border-terracotta-600 bg-terracotta-600 py-1.5 pl-3.5 pr-2 text-xs font-semibold text-white">
      {label}
      <button
        type="button"
        onClick={onRemove}
        aria-label={`Remove ${label}`}
        className="rounded-full p-0.5 transition-colors hover:bg-terracotta-500"
      >
        <XIcon className="h-3.5 w-3.5" />
      </button>
    </span>
  )
}

function AdvisorCard({
  rec,
  isBest,
  owner,
  ownerTier,
  distanceKm,
}: {
  rec: AdvisorRecommendation
  isBest: boolean
  owner: User | undefined
  ownerTier: TrustTierName | null
  distanceKm: number | null
}) {
  const listing: Listing = rec.listing
  return (
    <div
      className={cn(
        'flex h-full flex-col gap-2',
        isBest && 'rounded-3xl ring-2 ring-terracotta-600 ring-offset-2 ring-offset-cream',
      )}
    >
      <div className="flex items-center gap-2 px-1">
        {isBest && (
          <span className="rounded-full bg-terracotta-600 px-2.5 py-0.5 text-[11px] font-bold text-white">
            Best match
          </span>
        )}
        <span className="rounded-full bg-bark/5 px-2.5 py-0.5 text-[11px] font-semibold text-bark">
          {rec.matchLabel} · {rec.matchPercent}%
        </span>
      </div>
      <ListingCard
        listing={listing}
        owner={owner}
        ownerTier={ownerTier}
        distanceKm={distanceKm}
        className="flex-1"
      />
      <ul className="flex list-none flex-col gap-0.5 px-1 text-xs text-bark-light">
        {rec.reasons.map((reason) => (
          <li key={reason}>• {reason}</li>
        ))}
      </ul>
      <Link
        to={`/listing/${listing.id}`}
        className="mx-1 inline-flex h-9 items-center justify-center rounded-full border border-terracotta-600 px-4 text-xs font-semibold text-terracotta-700 transition-colors hover:bg-terracotta-600 hover:text-white dark:text-terracotta-300"
      >
        View Listing
      </Link>
    </div>
  )
}
