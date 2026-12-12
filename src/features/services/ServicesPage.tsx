import { useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { Button } from '@/components/ui/Button'
import { SelectField, TextAreaField, TextField } from '@/components/ui/Field'
import { Modal } from '@/components/ui/Modal'
import { useApp } from '@/context/AppContext'
import { usePageMeta } from '@/hooks/usePageMeta'
import {
  SERVICES_CATALOG,
  getServiceById,
  serviceBookingsApi,
  toErrorMessage,
  validateServiceBookingInput,
  type ServiceBookingErrors,
  type ServiceCatalogEntry,
} from '@/services'
import type { CreateServiceBookingInput, ServiceBooking, ServiceTimeWindow } from '@/types'
import { SERVICE_TIME_WINDOWS } from '@/types'
import { formatMoney } from '@/utils/money'
import { ServiceIcon } from './serviceIcons'

/**
 * /services — NeighborMart's own services (the provider is the
 * NeighborMart team, not a user). Cards come straight from the service
 * catalog; booking is a signed-in modal form that creates a
 * serviceBookings doc the team works offline. Payment copy is honest:
 * no online payment exists in this release — flat fees are paid when
 * the work is done, and Sell It For Me charges 5% only if it sells.
 */

const PAYMENT_NOTE = 'Pay when the service is done — cash or bank transfer. No online payment.'

export function ServicesPage() {
  usePageMeta({
    title: 'NeighborMart Services — Sell It For Me, Car & House Inspection',
    description:
      'NeighborMart services in Pakistan: Sell It For Me (5% only if it sells), car inspection and house inspection. Book in a minute, pay when the work is done — no online payment.',
    path: '/services',
  })
  const { state } = useApp()
  const currentUser = state.currentUser
  const [bookingServiceId, setBookingServiceId] = useState<string | null>(null)

  return (
    <div className="flex flex-col gap-8">
      <header className="flex flex-col gap-2">
        <h1 className="font-display text-3xl font-extrabold text-bark sm:text-4xl">
          NeighborMart services
        </h1>
        <p className="max-w-2xl text-sm leading-relaxed text-bark-light sm:text-base">
          Some jobs are easier with a team behind you. These services are provided by
          NeighborMart itself, here in Lahore — book in a minute, and pay only when the work
          is done. No online payment, no advance.
        </p>
      </header>

      <ul className="grid list-none gap-4 lg:grid-cols-3">
        {SERVICES_CATALOG.map((service) => (
          <li key={service.id}>
            <ServiceCard
              service={service}
              signedIn={Boolean(currentUser)}
              onBook={() => setBookingServiceId(service.id)}
            />
          </li>
        ))}
      </ul>

      {bookingServiceId && currentUser && (
        <BookingModal
          key={bookingServiceId}
          initialServiceId={bookingServiceId}
          userId={currentUser.id}
          onClose={() => setBookingServiceId(null)}
        />
      )}
    </div>
  )
}

function ServiceCard({
  service,
  signedIn,
  onBook,
}: {
  service: ServiceCatalogEntry
  signedIn: boolean
  onBook: () => void
}) {
  return (
    <article className="flex h-full flex-col gap-4 rounded-3xl border border-bark/10 bg-surface p-6 shadow-sm">
      <span
        aria-hidden
        className="flex h-12 w-12 items-center justify-center rounded-2xl bg-terracotta-50 text-terracotta-700 dark:bg-terracotta-900/50 dark:text-terracotta-200"
      >
        <ServiceIcon icon={service.icon} className="h-6 w-6" />
      </span>
      <div>
        <h2 className="font-display text-xl font-bold text-bark">{service.name}</h2>
        <p className="mt-0.5 text-sm font-semibold text-terracotta-700 dark:text-terracotta-300">
          {service.tagline}
        </p>
      </div>
      <p className="text-sm leading-relaxed text-bark-light">{service.description}</p>

      <div>
        <h3 className="text-xs font-semibold tracking-wide text-bark-light uppercase">
          How it works
        </h3>
        <ol className="mt-2 flex list-none flex-col gap-1.5">
          {service.howItWorks.map((step, index) => (
            <li key={step} className="flex gap-2 text-sm leading-relaxed text-bark-light">
              <span
                aria-hidden
                className="font-display text-sm font-extrabold text-terracotta-300 dark:text-terracotta-600"
              >
                {index + 1}
              </span>
              <span>{step}</span>
            </li>
          ))}
        </ol>
      </div>

      <div className="mt-auto flex flex-col gap-3 pt-2">
        <div>
          <p className="font-display text-lg font-bold text-bark">
            {service.pricePkr !== null ? formatMoney(service.pricePkr, 'PKR') : '5% of the sale price'}
          </p>
          <p className="text-xs leading-relaxed text-bark-light">{service.priceNote}</p>
        </div>
        {signedIn ? (
          <Button onClick={onBook}>Book this service</Button>
        ) : (
          <Link
            to="/signin"
            className="inline-flex h-10 items-center justify-center whitespace-nowrap rounded-full bg-terracotta-600 px-4 text-sm font-semibold text-white shadow-sm transition-colors hover:bg-terracotta-700 focus-visible:outline-2 focus-visible:outline-terracotta-600"
          >
            Sign in to book
          </Link>
        )}
      </div>
    </article>
  )
}

interface BookingDraft {
  serviceId: string
  listingRef: string
  area: string
  phone: string
  preferredDate: string
  timeWindow: ServiceTimeWindow
  notes: string
}

function BookingModal({
  initialServiceId,
  userId,
  onClose,
}: {
  initialServiceId: string
  userId: string
  onClose: () => void
}) {
  const [draft, setDraft] = useState<BookingDraft>({
    serviceId: initialServiceId,
    listingRef: '',
    area: '',
    phone: '',
    preferredDate: '',
    timeWindow: 'morning',
    notes: '',
  })
  const [errors, setErrors] = useState<ServiceBookingErrors>({})
  const [formError, setFormError] = useState<string | null>(null)
  const [submitting, setSubmitting] = useState(false)
  const [done, setDone] = useState<ServiceBooking | null>(null)

  const service = getServiceById(draft.serviceId)
  const today = useMemo(() => {
    const now = new Date()
    const pad = (n: number) => String(n).padStart(2, '0')
    return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`
  }, [])

  const set = <K extends keyof BookingDraft>(key: K, value: BookingDraft[K]) => {
    setDraft((d) => ({ ...d, [key]: value }))
    setErrors((e) => ({ ...e, [key]: undefined }))
  }

  const submit = async () => {
    const input: CreateServiceBookingInput = {
      serviceId: draft.serviceId,
      listingRef: draft.listingRef,
      area: draft.area,
      phone: draft.phone,
      preferredDate: draft.preferredDate,
      timeWindow: draft.timeWindow,
      notes: draft.notes,
    }
    const found = validateServiceBookingInput(input)
    setErrors(found)
    if (Object.values(found).some(Boolean)) return
    setSubmitting(true)
    setFormError(null)
    try {
      setDone(await serviceBookingsApi.createServiceBooking(userId, input))
    } catch (error) {
      setFormError(toErrorMessage(error))
    } finally {
      setSubmitting(false)
    }
  }

  return (
    <Modal open onClose={onClose} title={done ? 'Request received' : 'Book a service'}>
      {done ? (
        <div className="flex flex-col gap-4">
          <p className="text-sm leading-relaxed text-bark-light">
            Your <span className="font-semibold text-bark">{done.serviceName}</span> request is
            with our team. We will call{' '}
            <span className="font-semibold text-bark">{done.phone}</span> to confirm your{' '}
            {done.preferredDate} ({done.timeWindow}) booking in {done.area}.
          </p>
          <p className="rounded-2xl border border-bark/10 bg-cream/60 px-4 py-3 text-sm leading-relaxed text-bark-light dark:bg-bark/10">
            {done.pricePkr !== null
              ? `${PAYMENT_NOTE} Your fee: ${formatMoney(done.pricePkr, 'PKR')}.`
              : 'You pay 5% only if your item sells — no sale, no fee.'}
          </p>
          <div className="flex flex-wrap gap-2">
            <Link
              to="/dashboard"
              className="inline-flex h-10 items-center justify-center whitespace-nowrap rounded-full bg-terracotta-600 px-4 text-sm font-semibold text-white shadow-sm transition-colors hover:bg-terracotta-700 focus-visible:outline-2 focus-visible:outline-terracotta-600"
            >
              See my bookings
            </Link>
            <Button variant="secondary" onClick={onClose}>
              Done
            </Button>
          </div>
        </div>
      ) : (
        <form
          className="flex flex-col gap-4"
          onSubmit={(e) => {
            e.preventDefault()
            void submit()
          }}
        >
          <SelectField
            label="Service"
            value={draft.serviceId}
            onChange={(e) => set('serviceId', e.target.value)}
            error={errors.serviceId}
            required
          >
            {SERVICES_CATALOG.map((s) => (
              <option key={s.id} value={s.id}>
                {s.name}
                {s.pricePkr !== null ? ` — ${formatMoney(s.pricePkr, 'PKR')}` : ' — 5% if it sells'}
              </option>
            ))}
          </SelectField>

          {service && (
            <p className="rounded-2xl border border-bark/10 bg-cream/60 px-4 py-3 text-xs leading-relaxed text-bark-light dark:bg-bark/10">
              {service.pricePkr !== null ? PAYMENT_NOTE : 'You pay 5% only if your item sells.'}{' '}
              {service.priceNote}
            </p>
          )}

          <TextField
            label="Link to the listing (optional)"
            placeholder="Paste a listing link, or just name the item"
            value={draft.listingRef}
            onChange={(e) => set('listingRef', e.target.value)}
          />
          <TextField
            label="Area"
            placeholder="e.g. DHA Phase 5, Johar Town, Gulberg"
            value={draft.area}
            onChange={(e) => set('area', e.target.value)}
            error={errors.area}
            required
          />
          <TextField
            label="Phone number"
            type="tel"
            placeholder="0300 1234567"
            value={draft.phone}
            onChange={(e) => set('phone', e.target.value)}
            error={errors.phone}
            required
          />
          <div className="grid gap-4 sm:grid-cols-2">
            <TextField
              label="Preferred date"
              type="date"
              min={today}
              value={draft.preferredDate}
              onChange={(e) => set('preferredDate', e.target.value)}
              error={errors.preferredDate}
              required
            />
            <SelectField
              label="Preferred time"
              value={draft.timeWindow}
              onChange={(e) => set('timeWindow', e.target.value as ServiceTimeWindow)}
              error={errors.timeWindow}
              required
            >
              {SERVICE_TIME_WINDOWS.map((w) => (
                <option key={w.value} value={w.value}>
                  {w.label}
                </option>
              ))}
            </SelectField>
          </div>
          <TextAreaField
            label="Notes (optional)"
            placeholder="Anything the team should know — the car's model, the house size, access details…"
            rows={3}
            value={draft.notes}
            onChange={(e) => set('notes', e.target.value)}
          />

          {formError && (
            <p role="alert" className="text-sm font-medium text-red-700 dark:text-red-300">
              {formError}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <Button type="submit" loading={submitting}>
              Send booking request
            </Button>
            <Button type="button" variant="ghost" onClick={onClose}>
              Cancel
            </Button>
          </div>
        </form>
      )}
    </Modal>
  )
}
