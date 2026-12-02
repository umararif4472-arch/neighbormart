import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { Badge } from '@/components/ui/Badge'
import { Button } from '@/components/ui/Button'
import { EmptyState } from '@/components/ui/EmptyState'
import { serviceBookingsApi, toErrorMessage } from '@/services'
import type { ServiceBooking, ServiceBookingStatus } from '@/types'
import { SERVICE_TIME_WINDOWS } from '@/types'
import { formatMoney } from '@/utils/money'

/**
 * "My service bookings" — the signed-in user's NeighborMart Services
 * bookings (Sell It For Me, inspections), loaded live from the service
 * (dashboard data in context doesn't carry them). Owners can cancel a
 * booking while it is still 'requested'; the team moves it from there.
 */

const STATUS_TONE: Record<ServiceBookingStatus, 'warning' | 'terracotta' | 'success' | 'neutral'> = {
  requested: 'warning',
  confirmed: 'terracotta',
  completed: 'success',
  cancelled: 'neutral',
}

const STATUS_LABEL: Record<ServiceBookingStatus, string> = {
  requested: 'Requested',
  confirmed: 'Confirmed',
  completed: 'Completed',
  cancelled: 'Cancelled',
}

const windowLabel = (value: ServiceBooking['timeWindow']) =>
  SERVICE_TIME_WINDOWS.find((w) => w.value === value)?.label ?? value

export function ServiceBookingsSection({ userId }: { userId: string }) {
  const [bookings, setBookings] = useState<ServiceBooking[] | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [busyId, setBusyId] = useState<string | null>(null)

  const load = useCallback(() => {
    serviceBookingsApi
      .getMyServiceBookings(userId)
      .then((rows) => {
        setBookings(rows)
        setError(null)
      })
      .catch((e: unknown) => setError(toErrorMessage(e)))
  }, [userId])

  useEffect(() => {
    load()
  }, [load])

  const cancel = async (booking: ServiceBooking) => {
    setBusyId(booking.id)
    setError(null)
    try {
      const updated = await serviceBookingsApi.cancelServiceBooking(booking.id, userId)
      setBookings((rows) => rows?.map((b) => (b.id === updated.id ? updated : b)) ?? rows)
    } catch (e) {
      setError(toErrorMessage(e))
    } finally {
      setBusyId(null)
    }
  }

  return (
    <section aria-labelledby="my-service-bookings" className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2
          id="my-service-bookings"
          className="font-display text-xl font-extrabold text-bark sm:text-2xl"
        >
          My service bookings
        </h2>
        <Link
          to="/services"
          className="text-sm font-semibold text-terracotta-700 underline-offset-2 hover:underline dark:text-terracotta-300"
        >
          Book a service →
        </Link>
      </div>

      {error && (
        <p role="alert" className="text-sm font-medium text-red-700 dark:text-red-300">
          {error}
        </p>
      )}

      {bookings === null && !error && (
        <p className="text-sm text-bark-light">Loading your bookings…</p>
      )}

      {bookings !== null && bookings.length === 0 && (
        <EmptyState
          emoji="🧰"
          title="No service bookings yet"
          message="Book Sell It For Me or an inspection and it will show up here — our team confirms every request by phone."
          action={
            <Link
              to="/services"
              className="font-semibold text-terracotta-600 dark:text-terracotta-400"
            >
              See the services
            </Link>
          }
        />
      )}

      {bookings !== null && bookings.length > 0 && (
        <ul className="flex list-none flex-col gap-2">
          {bookings.map((booking) => (
            <li
              key={booking.id}
              className="flex flex-wrap items-center gap-3 rounded-3xl border border-bark/10 bg-surface p-4"
            >
              <div className="min-w-0 flex-1">
                <p className="font-semibold text-bark">{booking.serviceName}</p>
                <p className="text-xs text-bark-light">
                  {booking.preferredDate} · {windowLabel(booking.timeWindow)} · {booking.area} ·{' '}
                  {booking.pricePkr !== null
                    ? formatMoney(booking.pricePkr, 'PKR')
                    : '5% of the sale price, only if it sells'}
                </p>
              </div>
              <Badge tone={STATUS_TONE[booking.status]} dot>
                {STATUS_LABEL[booking.status]}
              </Badge>
              {booking.status === 'requested' && (
                <Button
                  size="sm"
                  variant="ghost"
                  className="text-red-700 hover:bg-red-50 dark:text-red-300 dark:hover:bg-red-950/60"
                  loading={busyId === booking.id}
                  onClick={() => void cancel(booking)}
                >
                  Cancel
                </Button>
              )}
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}
