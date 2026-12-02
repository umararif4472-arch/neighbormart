import { CameraIcon, CarIcon, ClipboardCheckIcon } from '@/components/icons'
import type { ServiceIconName } from '@/services'

/** Maps the catalog's icon keys to the house stroke icons. */
export function ServiceIcon({
  icon,
  className,
}: {
  icon: ServiceIconName
  className?: string
}) {
  switch (icon) {
    case 'camera':
      return <CameraIcon className={className} />
    case 'car':
      return <CarIcon className={className} />
    case 'clipboard-check':
      return <ClipboardCheckIcon className={className} />
  }
}
