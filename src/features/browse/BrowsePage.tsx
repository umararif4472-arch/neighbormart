import { useMemo, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import type { ListingSection } from '@/types'
import { searchAlertsApi } from '@/services'
import { LISTING_SECTIONS } from '@/types'
import { SECTION_META } from '@/utils/categoryMeta'
import { useApp } from '@/context/AppContext'
import { useListings } from '@/hooks/useListings'
import { useUsersByIds } from '@/hooks/useUsersByIds'
import { useFilteredListings, type SortMode } from '@/hooks/useFilteredListings'
import { useDebouncedValue } from '@/hooks/useDebouncedValue'
import { useTrustTiers } from '@/hooks/useTrustTiers'
import { usePageMeta } from '@/hooks/usePageMeta'
import { haversineKm } from '@/utils/distance'
import { EmptyState } from '@/components/ui/EmptyState'
import { Button } from '@/components/ui/Button'
import { BrowseGridSkeleton } from '@/components/ui/Skeleton'
import { ListingCard } from '@/components/listings/ListingCard'
import { ListIcon, MapPinIcon } from '@/components/icons'
import { cn } from '@/utils/cn'
import { sectionAccent } from '@/utils/sectionAccent'
import { excludeBlockedOwners } from '@/utils/blocking'
import {
  DEFAULT_BROWSE_FILTERS,
  FilterBar,
  hasActiveFilters,
  type BrowseFilterState,
} from './FilterBar'
import { SectionFilters } from './SectionFilters'
import { ListingMap } from './ListingMap'
import { SmartSearchBar, type SmartSearchOutcome } from './SmartSearchBar'
import { AdvisorPanel } from './AdvisorPanel'

/**
 * Section browse — one page serves /browse (items) and the Phase 5
 * section routes (/vehicles, /properties, /arenas) via the `routeSection`
 * prop; the legacy ?section= param still works when no prop is given.
 *
 * List and map views share ONE filter state, so toggling between them
 * preserves everything. Search is debounced; filtering runs inside
 * useFilteredListings (no inline .filter() in JSX).
 */
export function BrowsePage({ routeSection }: { routeSection?: ListingSection } = {}) {
  const { state } = useApp()
  const [searchParams] = useSearchParams()
  const sectionParam = searchParams.get('section')
  const section: ListingSection =
    routeSection ??
    (LISTING_SECTIONS.includes(sectionParam as ListingSection)
      ? (sectionParam as ListingSection)
      : 'items')
  const currentUser = state.currentUser
  const origin = currentUser?.homeLocation ?? null

  // Per-section SEO: keyword-led title/description/canonical per route.
  // Positioning is worldwide, Pakistan specially — never one city only.
  const SECTION_SEO: Record<ListingSection, { title: string; description: string; path: string }> =
    {
      items: {
        title: 'Borrow, Rent & Buy Items and Tools in Pakistan',
        description:
          'Borrow, rent, or buy tools, electronics, furniture and everyday items from people near you in Pakistan and around the world on NeighborMart.',
        path: '/items',
      },
      vehicles: {
        title: 'Rent & Borrow Vehicles in Pakistan',
        description:
          'Rent, borrow, or buy cars, bikes and other vehicles from people near you in Pakistan and around the world on NeighborMart — prices in PKR, no online payment.',
        path: '/vehicles',
      },
      properties: {
        title: 'Rent & Buy Properties in Pakistan',
        description:
          'Find homes, rooms and properties to rent or buy from people near you in Pakistan and around the world on NeighborMart.',
        path: '/properties',
      },
      arenas: {
        title: 'Book Sports Arenas & Venues in Pakistan',
        description:
          'Book cricket grounds, futsal courts, halls and other sports arenas and venues near you in Pakistan and around the world on NeighborMart.',
        path: '/arenas',
      },
    }
  const seo = SECTION_SEO[section]
  usePageMeta({
    title: seo.title,
    description: seo.description,
    path: routeSection ? seo.path : '/browse',
  })

  // The landing hero search lands here as ?q=… — seed the query filter.
  const [filters, setFilters] = useState<BrowseFilterState>(() => ({
    ...DEFAULT_BROWSE_FILTERS,
    query: searchParams.get('q') ?? '',
  }))
  const [sort, setSort] = useState<SortMode>('distance')
  const [view, setView] = useState<'list' | 'map'>('list')

  // Smart search (Feature 2): an active outcome replaces the manual
  // browse results until it is cleared — or until any manual filter is
  // touched, which hands control straight back to the filters below.
  const [smartOutcome, setSmartOutcome] = useState<SmartSearchOutcome | null>(null)
  const [alertsRefreshKey, setAlertsRefreshKey] = useState(0)
  const [saveState, setSaveState] = useState<'idle' | 'saving' | 'saved' | 'error'>('idle')

  // Paged fetch (Workstream A): section, deal type and city are the
  // canonical query's server-side filters, so changing any of them
  // starts a fresh first page. Everything else (search text, price,
  // distance, categories, section specifics) filters client-side over
  // the loaded pages — Firestore cannot combine a price range with
  // createdAt ordering. Browse is active-only by design now: owners
  // manage paused/rented listings from their dashboard, so the status
  // select below only ever matches 'active'/'all' here.
  const { listings, loading, loadingMore, error, reload, loadMore, hasMore } = useListings({
    section,
    listingType: filters.listingType,
    city: filters.city || undefined,
  })

  // Debounce the raw query — no re-filter on every keystroke.
  const debouncedQuery = useDebouncedValue(filters.query, 250)
  const searching = debouncedQuery !== filters.query

  const listingFilters = useMemo(
    () => ({
      query: debouncedQuery,
      section,
      listingType: filters.listingType,
      categories: filters.categories,
      maxDistanceKm: filters.radiusKm,
      status: filters.status,
      city: filters.city,
      area: filters.area,
      priceMin: filters.priceMin,
      priceMax: filters.priceMax,
      makes: filters.makes,
      fuelTypes: filters.fuelTypes,
      transmissions: filters.transmissions,
      yearMin: filters.yearMin,
      yearMax: filters.yearMax,
      withDriverOnly: filters.withDriverOnly,
      propertyTypes: filters.propertyTypes,
      minBedrooms: filters.minBedrooms,
      furnished: filters.furnished,
      sports: filters.sports,
      minCapacity: filters.minCapacity,
      facilities: filters.facilities,
    }),
    [debouncedQuery, filters, section],
  )

  const filteredVisible = useFilteredListings(listings, listingFilters, origin, sort)
  // Phase 8: blocked neighbors' listings never render.
  const visible = useMemo(
    () => excludeBlockedOwners(filteredVisible, currentUser?.blockedUserIds),
    [filteredVisible, currentUser?.blockedUserIds],
  )
  // `listings` is already section-scoped (server-side) — these are the
  // LOADED pages, not the whole catalog: counts grow with Load more.
  const sectionCount = listings.length
  const sectionListings = listings
  const cities = useMemo(
    () =>
      [
        ...new Set([
          ...listings.map((l) => l.location.city),
          ...(filters.city ? [filters.city] : []),
        ]),
      ].sort(),
    [listings, filters.city],
  )
  const areas = useMemo(() => [...new Set(listings.map((l) => l.location.area))].sort(), [listings])

  // What the grid/map actually renders: smart-search results while a
  // smart outcome is active, the manual browse results otherwise.
  const displayListings = smartOutcome ? smartOutcome.result.listings : visible

  // Owner profiles for exactly what's on screen (scoped, cached) —
  // never the whole users collection.
  const ownerIds = useMemo(
    () => [...new Set(displayListings.map((l) => l.ownerId))],
    [displayListings],
  )
  const { users: ownerUsers, usersById } = useUsersByIds(ownerIds)
  // Precompute owner tiers in one batch for the whole grid. Tiers are
  // computed from the reviews loaded into context so far (scoped
  // fetches); the full review history loads on the profile itself.
  const ownerTiers = useTrustTiers(ownerUsers)

  const patchFilters = (patch: Partial<BrowseFilterState>) => {
    setSmartOutcome(null)
    setFilters((prev) => ({ ...prev, ...patch }))
  }
  const resetFilters = () => {
    setSmartOutcome(null)
    setFilters(DEFAULT_BROWSE_FILTERS)
  }

  const handleSmartOutcome = (outcome: SmartSearchOutcome | null) => {
    setSmartOutcome(outcome)
    setSaveState('idle')
  }

  const wantedThing = smartOutcome?.filters.keywords[0] ?? smartOutcome?.filters.category ?? 'that'

  const saveAlert = async () => {
    if (!smartOutcome || !currentUser) return
    setSaveState('saving')
    try {
      await searchAlertsApi.createSearchAlert(
        currentUser.id,
        smartOutcome.text,
        smartOutcome.filters,
      )
      setSaveState('saved')
      setAlertsRefreshKey((k) => k + 1)
    } catch {
      setSaveState('error')
    }
  }

  return (
    <div className="flex flex-col gap-5">
      <header className="flex flex-wrap items-end justify-between gap-3">
        <div>
          <h1 className="font-display text-2xl font-extrabold text-bark sm:text-3xl">
            {section !== 'items' && (
              <span
                aria-hidden
                className={cn(
                  'mr-2 inline-flex h-10 w-10 items-center justify-center rounded-2xl align-middle text-xl',
                  sectionAccent(section).chip,
                )}
              >
                {SECTION_META[section].emoji}
              </span>
            )}
            {section === 'items' ? 'Browse nearby' : SECTION_META[section].label}
          </h1>
          <p className="mt-1 text-sm text-bark-light">
            {section === 'items'
              ? currentUser
                ? `Around ${currentUser.neighborhood} — tools, gear, and party kit from neighbors.`
                : 'Tools, gear, and party kit from neighbors.'
              : SECTION_META[section].blurb}
          </p>
        </div>

        {/* View toggle — filters carry over */}
        <div
          role="group"
          aria-label="View mode"
          className="flex rounded-full border border-bark/15 bg-surface p-1 shadow-sm"
        >
          <button
            type="button"
            onClick={() => setView('list')}
            aria-pressed={view === 'list'}
            className={cn(
              'inline-flex items-center gap-1.5 rounded-full px-4 py-1.5 text-sm font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-terracotta-600',
              view === 'list' ? 'bg-terracotta-600 text-white' : 'text-bark-light hover:text-bark',
            )}
          >
            <ListIcon className="h-4 w-4" />
            List
          </button>
          <button
            type="button"
            onClick={() => setView('map')}
            aria-pressed={view === 'map'}
            className={cn(
              'inline-flex items-center gap-1.5 rounded-full px-4 py-1.5 text-sm font-semibold transition-colors focus-visible:outline-2 focus-visible:outline-terracotta-600',
              view === 'map' ? 'bg-terracotta-600 text-white' : 'text-bark-light hover:text-bark',
            )}
          >
            <MapPinIcon className="h-4 w-4" />
            Map
          </button>
        </div>
      </header>

      <AdvisorPanel
        currentUserId={currentUser?.id ?? null}
        onAlertSaved={() => setAlertsRefreshKey((k) => k + 1)}
      />

      <SmartSearchBar
        currentUserId={currentUser?.id ?? null}
        onOutcome={handleSmartOutcome}
        alertsRefreshKey={alertsRefreshKey}
      />

      <FilterBar
        filters={filters}
        onPatch={patchFilters}
        onReset={resetFilters}
        resultCount={visible.length}
        totalCount={sectionCount}
        searching={searching}
        showCategories={section === 'items'}
        cities={cities}
        areas={areas}
      />

      <SectionFilters
        section={section}
        listings={sectionListings}
        filters={filters}
        onPatch={patchFilters}
      />

      {/* Loading / error / empty / grid */}
      {loading ? (
        view === 'list' ? (
          <BrowseGridSkeleton count={8} />
        ) : (
          <div className="aspect-[4/3] max-h-[560px] w-full animate-pulse rounded-3xl bg-bark/10 sm:aspect-[16/9]" />
        )
      ) : error ? (
        <EmptyState
          tone="error"
          emoji="📡"
          title="We couldn't load the neighborhood"
          message={error}
          action={<Button onClick={reload}>Try again</Button>}
        />
      ) : smartOutcome && smartOutcome.result.listings.length === 0 ? (
        <div className="flex flex-col gap-2">
          <EmptyState
            emoji="🔍"
            title={`No ${wantedThing} is listed nearby right now.`}
            message="Listings come and go — save this search and run it again anytime from the Smart search panel above."
            action={
              currentUser ? (
                <Button
                  variant="secondary"
                  loading={saveState === 'saving'}
                  disabled={saveState === 'saved'}
                  onClick={() => void saveAlert()}
                >
                  {saveState === 'saved' ? 'Saved alert' : 'Save this alert'}
                </Button>
              ) : (
                <Link
                  to="/signin"
                  className="inline-flex h-10 items-center justify-center rounded-full border border-bark/15 bg-surface px-4 text-sm font-semibold text-bark shadow-sm transition-colors hover:border-terracotta-300 hover:text-terracotta-700 dark:hover:text-terracotta-300"
                >
                  Sign in to save an alert
                </Link>
              )
            }
          />
          {saveState === 'error' && (
            <p
              role="alert"
              className="text-center text-sm font-medium text-red-700 dark:text-red-300"
            >
              Could not save the alert — please try again.
            </p>
          )}
        </div>
      ) : view === 'map' ? (
        <ListingMap
          listings={displayListings}
          usersById={usersById}
          origin={origin}
          radiusKm={filters.radiusKm}
          className="aspect-[4/3] max-h-[560px] w-full sm:aspect-[16/9]"
        />
      ) : sectionCount === 0 && !smartOutcome ? (
        <EmptyState
          emoji="📦"
          title="Nothing listed nearby yet"
          message="The garage is empty — be the neighbor who fills it."
          action={<Button onClick={reload}>Refresh</Button>}
        />
      ) : visible.length === 0 && !smartOutcome ? (
        <EmptyState
          emoji="🔍"
          title={
            filters.query ? `Nothing matches "${filters.query}"` : 'No items match your filters'
          }
          message="Try a wider radius, fewer categories, or a different search."
          action={
            hasActiveFilters(filters) ? (
              <Button variant="secondary" onClick={resetFilters}>
                Clear all filters
              </Button>
            ) : undefined
          }
        />
      ) : (
        <>
          <div className="flex items-center justify-between gap-2">
            <p aria-live="polite" className="text-xs font-medium text-bark-light">
              {smartOutcome
                ? `${displayListings.length} smart search result${displayListings.length === 1 ? '' : 's'}`
                : `Showing ${visible.length} of ${sectionCount} listings`}
            </p>
            <label
              htmlFor="sort-by"
              className="flex items-center gap-1.5 text-xs font-semibold text-bark-light"
            >
              Sort
              <select
                id="sort-by"
                value={sort}
                onChange={(e) => setSort(e.target.value as SortMode)}
                className="h-8 cursor-pointer rounded-full border border-bark/15 bg-surface px-3 text-xs font-medium text-bark focus-visible:outline-2 focus-visible:outline-terracotta-600"
              >
                <option value="distance">Nearest first</option>
                <option value="newest">Newest first</option>
                <option value="priceAsc">Price: low to high</option>
                <option value="priceDesc">Price: high to low</option>
              </select>
            </label>
          </div>
          <ul className="nm-stagger grid list-none grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4">
            {displayListings.map((listing) => (
              <li key={listing.id}>
                <ListingCard
                  listing={listing}
                  owner={usersById(listing.ownerId)}
                  ownerTier={ownerTiers[listing.ownerId] ?? null}
                  distanceKm={origin ? haversineKm(origin, listing.location) : null}
                />
              </li>
            ))}
          </ul>
          {hasMore && !smartOutcome && (
            <div className="flex flex-col items-center gap-2 pt-2">
              <Button variant="secondary" onClick={() => void loadMore()} loading={loadingMore}>
                Load more listings
              </Button>
              <p className="text-xs text-bark-light">
                Showing {visible.length} of {sectionCount} loaded — more are waiting behind the
                door.
              </p>
            </div>
          )}
        </>
      )}
    </div>
  )
}
