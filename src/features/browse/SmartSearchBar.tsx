import { useEffect, useMemo, useRef, useState } from 'react'
import type { SearchAlert } from '@/types'
import {
  parseSearchRequest,
  runSmartSearch,
  searchAlertsApi,
  toErrorMessage,
  type AiSearchFilters,
  type SmartSearchResult,
} from '@/services'
import { formatMoney } from '@/utils/money'
import { SECTION_META } from '@/utils/categoryMeta'
import { cn } from '@/utils/cn'
import { Button } from '@/components/ui/Button'
import { MicIcon, SearchIcon, XIcon } from '@/components/icons'

/** One completed smart search, as rendered by BrowsePage's grid. */
export interface SmartSearchOutcome {
  /** The request as typed/spoken (or the saved alert's text). */
  text: string
  filters: AiSearchFilters
  result: SmartSearchResult
}

interface SmartSearchBarProps {
  /** Null when browsing signed-out (search still works; no cap, no alerts). */
  currentUserId: string | null
  onOutcome: (outcome: SmartSearchOutcome | null) => void
  /** Bump after saving an alert elsewhere so the list below reloads. */
  alertsRefreshKey: number
}

// --- Web Speech API (minimal structural types — not in the TS DOM lib) ------

interface SpeechRecognitionResultLike {
  0: { transcript: string }
}
interface SpeechRecognitionEventLike {
  results: ArrayLike<SpeechRecognitionResultLike>
}
interface SpeechRecognitionLike {
  lang: string
  interimResults: boolean
  maxAlternatives: number
  onresult: ((event: SpeechRecognitionEventLike) => void) | null
  onerror: (() => void) | null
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

const DEAL_LABELS: Record<NonNullable<AiSearchFilters['dealType']>, string> = {
  borrow: 'Borrow (free)',
  rent: 'Rent',
  sell: 'Buy',
  purchase: 'Showroom purchase',
}

/**
 * Smart Search (Feature 2): describe what you need in plain words (or
 * by voice) — Gemini Flash-Lite parses it into filters, then the
 * relaxation + fuzzy pipeline in services/smartSearch finds matches.
 * Interpreted filters render as removable chips; removing one re-runs
 * the search WITHOUT another AI call. Saved alerts (signed-in) are
 * listed below — stored only, no notifications are sent.
 */
export function SmartSearchBar({
  currentUserId,
  onOutcome,
  alertsRefreshKey,
}: SmartSearchBarProps) {
  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const [listening, setListening] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [outcome, setOutcome] = useState<SmartSearchOutcome | null>(null)
  const [alerts, setAlerts] = useState<SearchAlert[]>([])
  const recognitionRef = useRef<SpeechRecognitionLike | null>(null)
  const voiceSupported = useMemo(() => speechRecognitionCtor() !== null, [])

  // Saved alerts belong to the signed-in user; reload on sign-in/out
  // and whenever the parent says a new one was saved.
  useEffect(() => {
    let alive = true
    if (!currentUserId) {
      setAlerts([])
      return
    }
    searchAlertsApi
      .getSearchAlerts(currentUserId)
      .then((mine) => {
        if (alive) setAlerts(mine)
      })
      .catch(() => {
        if (alive) setAlerts([])
      })
    return () => {
      alive = false
    }
  }, [currentUserId, alertsRefreshKey])

  const applyOutcome = (next: SmartSearchOutcome | null) => {
    setOutcome(next)
    onOutcome(next)
  }

  /** Full pipeline: AI parse (capped for signed-in users) + execution. */
  const runSmart = async (rawText: string) => {
    setBusy(true)
    setError(null)
    try {
      const filters = await parseSearchRequest(rawText, currentUserId ?? undefined)
      const result = await runSmartSearch(filters)
      applyOutcome({ text: rawText.trim(), filters, result })
    } catch (e) {
      setError(toErrorMessage(e))
    } finally {
      setBusy(false)
    }
  }

  /** Execution only — chip removal and saved-alert re-runs skip the AI. */
  const runWithFilters = async (nextText: string, filters: AiSearchFilters) => {
    setBusy(true)
    setError(null)
    try {
      const result = await runSmartSearch(filters)
      applyOutcome({ text: nextText, filters, result })
    } catch (e) {
      setError(toErrorMessage(e))
    } finally {
      setBusy(false)
    }
  }

  const clearSmart = () => {
    setError(null)
    applyOutcome(null)
  }

  const startVoice = () => {
    const Ctor = speechRecognitionCtor()
    if (!Ctor || listening) return
    const recognition = new Ctor()
    recognition.lang = 'en-PK'
    recognition.interimResults = false
    recognition.maxAlternatives = 1
    recognition.onresult = (event) => {
      const transcript = event.results[0]?.[0]?.transcript ?? ''
      if (transcript) {
        setText(transcript)
        void runSmart(transcript)
      }
    }
    recognition.onerror = () => setListening(false)
    recognition.onend = () => setListening(false)
    recognitionRef.current = recognition
    setListening(true)
    recognition.start()
  }

  const removeFilter = (patch: Partial<AiSearchFilters>) => {
    if (!outcome) return
    void runWithFilters(outcome.text, { ...outcome.filters, ...patch })
  }

  const deleteAlert = async (alertId: string) => {
    if (!currentUserId) return
    try {
      await searchAlertsApi.deleteSearchAlert(alertId, currentUserId)
      setAlerts((prev) => prev.filter((a) => a.id !== alertId))
    } catch (e) {
      setError(toErrorMessage(e))
    }
  }

  const filters = outcome?.filters

  return (
    <section
      aria-label="Smart search"
      className="flex flex-col gap-3 rounded-3xl border border-terracotta-200 dark:border-terracotta-800 bg-terracotta-50 dark:bg-terracotta-900/50 px-4 py-4"
    >
      <div className="flex flex-wrap items-center gap-2">
        <h2 className="font-display text-base font-bold text-bark">Smart search</h2>
        <span className="rounded-full bg-terracotta-600/10 px-2.5 py-0.5 text-[11px] font-semibold text-terracotta-700 dark:text-terracotta-300">
          AI
        </span>
        <p className="w-full text-xs text-bark-light sm:w-auto">
          Describe what you need — we will work out the filters.
        </p>
      </div>

      <form
        className="flex flex-col gap-2 sm:flex-row"
        onSubmit={(e) => {
          e.preventDefault()
          void runSmart(text)
        }}
      >
        <div className="relative flex-1">
          <label htmlFor="smart-search-input" className="sr-only">
            Describe what you are looking for
          </label>
          <SearchIcon className="pointer-events-none absolute left-4 top-1/2 h-5 w-5 -translate-y-1/2 text-bark-light" />
          <input
            id="smart-search-input"
            type="text"
            value={text}
            onChange={(e) => setText(e.target.value)}
            placeholder="Try: I need a drill to borrow under Rs 2,000"
            className="w-full rounded-full border border-bark/15 bg-surface py-3 pl-12 pr-11 text-sm text-bark shadow-sm transition-colors placeholder:text-bark-light/60 focus-visible:outline-2 focus-visible:outline-terracotta-600"
          />
          {text && (
            <button
              type="button"
              onClick={() => setText('')}
              aria-label="Clear smart search text"
              className="absolute right-3 top-1/2 -translate-y-1/2 rounded-full p-1.5 text-bark-light transition-colors hover:bg-bark/5 hover:text-bark"
            >
              <XIcon className="h-4 w-4" />
            </button>
          )}
        </div>
        <div className="flex gap-2">
          {voiceSupported && (
            <button
              type="button"
              onClick={startVoice}
              disabled={busy}
              title={
                listening
                  ? 'Listening… speak now'
                  : 'Search by voice (English / Urdu mix works best in Chrome)'
              }
              aria-label={listening ? 'Listening — speak now' : 'Search by voice'}
              aria-pressed={listening}
              className={cn(
                'inline-flex h-[46px] w-[46px] shrink-0 items-center justify-center rounded-full border shadow-sm transition-colors focus-visible:outline-2 focus-visible:outline-terracotta-600 disabled:cursor-not-allowed disabled:opacity-55',
                listening
                  ? 'border-red-300 bg-red-50 text-red-600 dark:bg-red-900/40'
                  : 'border-bark/15 bg-surface text-bark-light hover:border-terracotta-300 hover:text-terracotta-700 dark:hover:text-terracotta-300',
              )}
            >
              <MicIcon className="h-5 w-5" />
            </button>
          )}
          <Button type="submit" loading={busy} className="h-[46px] px-6">
            {busy ? 'Searching…' : 'Search'}
          </Button>
        </div>
      </form>

      {listening && (
        <p role="status" className="text-xs font-medium text-red-600 dark:text-red-300">
          Listening… say what you are looking for.
        </p>
      )}
      {error && (
        <p role="alert" className="text-sm font-medium text-red-700 dark:text-red-300">
          {error}
        </p>
      )}

      {outcome && filters && (
        <div className="flex flex-col gap-2">
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-xs font-semibold text-bark-light">Showing:</span>
            {filters.section && (
              <FilterChip
                label={SECTION_META[filters.section].label}
                onRemove={() => removeFilter({ section: null, category: null })}
              />
            )}
            {filters.category && (
              <FilterChip
                label={filters.category}
                onRemove={() => removeFilter({ category: null })}
              />
            )}
            {filters.dealType && (
              <FilterChip
                label={DEAL_LABELS[filters.dealType]}
                onRemove={() => removeFilter({ dealType: null })}
              />
            )}
            {filters.maxBudgetPkr != null && (
              <FilterChip
                label={`Under ${formatMoney(filters.maxBudgetPkr, 'PKR')}`}
                onRemove={() => removeFilter({ maxBudgetPkr: null })}
              />
            )}
            {filters.keywords.length > 0 && (
              <FilterChip
                label={filters.keywords.join(' ')}
                onRemove={() => removeFilter({ keywords: [] })}
              />
            )}
            {!filters.section &&
              !filters.category &&
              !filters.dealType &&
              filters.maxBudgetPkr == null &&
              filters.keywords.length === 0 && (
                <span className="text-xs text-bark-light">
                  “{outcome.text}” — no specific filters, showing closest matches.
                </span>
              )}
            <button
              type="button"
              onClick={clearSmart}
              className="rounded-full px-3 py-1.5 text-xs font-semibold text-terracotta-700 dark:text-terracotta-300 transition-colors hover:bg-terracotta-100 dark:hover:bg-terracotta-900"
            >
              Clear smart search
            </button>
          </div>

          {outcome.result.relaxedNotes.map((note) => (
            <p key={note} role="status" className="text-xs font-medium text-bark-light">
              {note}
            </p>
          ))}
          {outcome.result.usedFuzzy && (
            <p role="status" className="text-xs font-medium text-bark-light">
              No exact matches — showing closest matches instead.
            </p>
          )}
          <p aria-live="polite" className="text-xs font-medium text-bark-light">
            {outcome.result.listings.length === 0
              ? 'Nothing matched this search.'
              : `${outcome.result.listings.length} result${outcome.result.listings.length === 1 ? '' : 's'} for “${outcome.text}”`}
          </p>
        </div>
      )}

      {currentUserId && alerts.length > 0 && (
        <div className="flex flex-col gap-1.5 border-t border-terracotta-200/70 dark:border-terracotta-800/70 pt-3">
          <h3 className="text-xs font-bold uppercase tracking-wide text-bark-light">
            Your saved alerts
          </h3>
          <ul className="flex flex-col gap-1.5">
            {alerts.map((alert) => (
              <li
                key={alert.id}
                className="flex flex-wrap items-center gap-2 rounded-2xl bg-surface px-3 py-2 shadow-sm"
              >
                <span className="min-w-0 flex-1 truncate text-sm text-bark" title={alert.text}>
                  {alert.text}
                </span>
                <button
                  type="button"
                  onClick={() => void runWithFilters(alert.text, alert.filters)}
                  disabled={busy}
                  className="rounded-full px-3 py-1 text-xs font-semibold text-terracotta-700 dark:text-terracotta-300 transition-colors hover:bg-terracotta-50 dark:hover:bg-terracotta-900/50 disabled:opacity-55"
                >
                  Search again
                </button>
                <button
                  type="button"
                  onClick={() => void deleteAlert(alert.id)}
                  aria-label={`Delete saved alert "${alert.text}"`}
                  className="rounded-full p-1.5 text-bark-light transition-colors hover:bg-bark/5 hover:text-bark"
                >
                  <XIcon className="h-4 w-4" />
                </button>
              </li>
            ))}
          </ul>
          <p className="text-[11px] text-bark-light">
            Saved alerts are kept here so you can search again later — we do not send notifications
            for them.
          </p>
        </div>
      )}
    </section>
  )
}

function FilterChip({ label, onRemove }: { label: string; onRemove: () => void }) {
  return (
    <span className="inline-flex shrink-0 items-center gap-1 rounded-full border border-terracotta-600 bg-terracotta-600 py-1.5 pl-3.5 pr-2 text-xs font-semibold text-white">
      {label}
      <button
        type="button"
        onClick={onRemove}
        aria-label={`Remove filter ${label}`}
        className="rounded-full p-0.5 transition-colors hover:bg-terracotta-500"
      >
        <XIcon className="h-3.5 w-3.5" />
      </button>
    </span>
  )
}
