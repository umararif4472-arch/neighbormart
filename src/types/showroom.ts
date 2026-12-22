export const SHOWROOM_TYPES = ['car','furniture','electronics','tools','property','arena','other'] as const
export type ShowroomType = (typeof SHOWROOM_TYPES)[number]
export type ShowroomStatus = 'pending' | 'verified' | 'suspended'
export interface ShowroomOffers { sell: boolean; rent: boolean; purchase: boolean; borrow: boolean }
export interface Showroom {
  id: string; ownerId: string; name: string; slug: string; brand: string
  businessType: ShowroomType; city: string; area: string
  logoUrl: string; coverUrl: string; phone: string; whatsapp: string
  hours: string; about: string; offers: ShowroomOffers; status: ShowroomStatus
  ratingAvg: number; ratingCount: number; productCount: number
  createdAt: string; updatedAt: string; sample?: boolean
}
export interface ShowroomProduct {
  id: string; showroomId: string; showroomName: string; title: string
  listingType: 'rent' | 'sell' | 'purchase'; price: number; priceUnit: string
  emoji: string; city: string; sample?: boolean
}
