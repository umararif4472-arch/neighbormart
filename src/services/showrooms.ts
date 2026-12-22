import type { Listing, Showroom, ShowroomProduct, ShowroomType } from '@/types'
import { getDb, isFirebaseConfigured } from './firebase'

/**
 * Stores & Showrooms (additive feature, Umar approved 2026-12-22).
 * Real showrooms live in Firestore `showrooms/{ownerUid}` (one per user,
 * admin verifies). Sample showrooms below are clearly labelled demo data so
 * the directory/profile can be presented before real businesses register —
 * they are never presented as real registrations.
 */
export function slugify(name: string): string {
  return name.toLowerCase().trim().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'showroom'
}

const now = '2026-12-22T00:00:00.000Z'
export const SAMPLE_SHOWROOMS: Showroom[] = [
  { id:'sample-rana-motors', ownerId:'sample', name:'Rana Motors', slug:'rana-motors', brand:'Toyota · Honda · Suzuki', businessType:'car', city:'Sahiwal', area:'Main Boulevard', logoUrl:'', coverUrl:'', phone:'', whatsapp:'', hours:'9 AM – 9 PM', about:'Sample car showroom: rental cars, cars for sale, and we purchase your car at a fair price.', offers:{sell:true,rent:true,purchase:true,borrow:false}, status:'verified', ratingAvg:4.8, ratingCount:126, productCount:3, createdAt:now, updatedAt:now, sample:true },
  { id:'sample-home-style', ownerId:'sample', name:'HomeStyle Furniture', slug:'homestyle-furniture', brand:'HomeStyle', businessType:'furniture', city:'Sahiwal', area:'College Road', logoUrl:'', coverUrl:'', phone:'', whatsapp:'', hours:'10 AM – 10 PM', about:'Sample furniture store: buy new furniture, rent event furniture, sell us your old furniture.', offers:{sell:true,rent:true,purchase:true,borrow:false}, status:'verified', ratingAvg:4.6, ratingCount:84, productCount:2, createdAt:now, updatedAt:now, sample:true },
  { id:'sample-tech-point', ownerId:'sample', name:'TechPoint Electronics', slug:'techpoint-electronics', brand:'Samsung · Dawlance · Haier', businessType:'electronics', city:'Lahore', area:'Hafeez Center', logoUrl:'', coverUrl:'', phone:'', whatsapp:'', hours:'11 AM – 9 PM', about:'Sample electronics store: new products for sale and purchase of used phones and laptops.', offers:{sell:true,rent:false,purchase:true,borrow:false}, status:'verified', ratingAvg:4.7, ratingCount:210, productCount:2, createdAt:now, updatedAt:now, sample:true },
]
export const SAMPLE_PRODUCTS: ShowroomProduct[] = [
  { id:'sp1', showroomId:'sample-rana-motors', showroomName:'Rana Motors', title:'Toyota Corolla — rental car with driver option', listingType:'rent', price:12000, priceUnit:'day', emoji:'🚗', city:'Sahiwal', sample:true },
  { id:'sp2', showroomId:'sample-rana-motors', showroomName:'Rana Motors', title:'Honda Civic 2022 — for sale', listingType:'sell', price:6850000, priceUnit:'fixed', emoji:'🚙', city:'Sahiwal', sample:true },
  { id:'sp3', showroomId:'sample-rana-motors', showroomName:'Rana Motors', title:'Your car — we purchase it, same-day quote', listingType:'purchase', price:0, priceUnit:'fixed', emoji:'🤝', city:'Sahiwal', sample:true },
  { id:'sp4', showroomId:'sample-home-style', showroomName:'HomeStyle Furniture', title:'7-seater sofa set — for sale', listingType:'sell', price:145000, priceUnit:'fixed', emoji:'🛋️', city:'Sahiwal', sample:true },
  { id:'sp5', showroomId:'sample-home-style', showroomName:'HomeStyle Furniture', title:'Event chairs & tables — for rent', listingType:'rent', price:150, priceUnit:'day', emoji:'🪑', city:'Sahiwal', sample:true },
  { id:'sp6', showroomId:'sample-tech-point', showroomName:'TechPoint Electronics', title:'Used phones & laptops — we purchase', listingType:'purchase', price:0, priceUnit:'fixed', emoji:'📱', city:'Lahore', sample:true },
  { id:'sp7', showroomId:'sample-tech-point', showroomName:'TechPoint Electronics', title:'55-inch 4K LED TV — for sale', listingType:'sell', price:165000, priceUnit:'fixed', emoji:'📺', city:'Lahore', sample:true },
]

export function filterShowrooms(list: Showroom[], type: ShowroomType | 'all', query = ''): Showroom[] {
  const q = query.trim().toLowerCase()
  return list.filter(s => (type === 'all' || s.businessType === type) &&
    (!q || `${s.name} ${s.brand} ${s.city} ${s.area}`.toLowerCase().includes(q)))
}
export function filterProducts<T extends { listingType: string }>(list: T[], deal: string): T[] {
  return deal === 'all' ? list : list.filter(p => p.listingType === deal)
}
export function listingToProduct(l: Listing): ShowroomProduct {
  return { id:l.id, showroomId:l.showroomId ?? '', showroomName:l.showroomName ?? '', title:l.title,
    listingType:(l.listingType === 'borrow' ? 'rent' : l.listingType), price:l.price,
    priceUnit:l.priceUnit, emoji:'🏬', city:l.location.city }
}

async function fs() { return import('firebase/firestore/lite') }

export async function fetchShowrooms(): Promise<Showroom[]> {
  if (!isFirebaseConfigured) return SAMPLE_SHOWROOMS
  try {
    const { collection, getDocs, query, where } = await fs()
    const snap = await getDocs(query(collection(getDb(), 'showrooms'), where('status', '==', 'verified')))
    const real = snap.docs.map(d => ({ id: d.id, ...(d.data() as Omit<Showroom,'id'>) }))
    return [...real, ...SAMPLE_SHOWROOMS]
  } catch { return SAMPLE_SHOWROOMS }
}

export async function fetchShowroom(slugOrId: string): Promise<Showroom | null> {
  const sample = SAMPLE_SHOWROOMS.find(s => s.slug === slugOrId || s.id === slugOrId)
  if (sample) return sample
  if (!isFirebaseConfigured) return null
  try {
    const { collection, doc, getDoc, getDocs, query, where } = await fs()
    const byId = await getDoc(doc(getDb(), 'showrooms', slugOrId))
    if (byId.exists()) return { id: byId.id, ...(byId.data() as Omit<Showroom,'id'>) }
    const snap = await getDocs(query(collection(getDb(), 'showrooms'), where('slug', '==', slugOrId), where('status', '==', 'verified')))
    const d = snap.docs[0]
    return d ? { id: d.id, ...(d.data() as Omit<Showroom,'id'>) } : null
  } catch { return null }
}

export async function fetchOwnShowroom(ownerId: string): Promise<Showroom | null> {
  if (!isFirebaseConfigured) return null
  try {
    const { doc, getDoc } = await fs()
    const snap = await getDoc(doc(getDb(), 'showrooms', ownerId))
    return snap.exists() ? { id: snap.id, ...(snap.data() as Omit<Showroom,'id'>) } : null
  } catch { return null }
}

export async function fetchShowroomProducts(showroom: Showroom): Promise<ShowroomProduct[]> {
  if (showroom.sample) return SAMPLE_PRODUCTS.filter(p => p.showroomId === showroom.id)
  if (!isFirebaseConfigured) return []
  try {
    const { collection, getDocs, query, where } = await fs()
    const snap = await getDocs(query(collection(getDb(), 'listings'), where('showroomId', '==', showroom.id), where('status', '==', 'active')))
    return snap.docs.map(d => listingToProduct({ id: d.id, ...(d.data() as Omit<Listing,'id'>) } as Listing))
  } catch { return [] }
}

export interface RegisterShowroomInput {
  ownerId: string; name: string; brand: string; businessType: ShowroomType
  city: string; area: string; phone: string; whatsapp: string; hours: string
  about: string; offers: Showroom['offers']
}
export async function registerShowroom(input: RegisterShowroomInput): Promise<Showroom> {
  const ts = new Date().toISOString()
  const showroom: Showroom = { id: input.ownerId, slug: slugify(input.name), logoUrl:'', coverUrl:'',
    status:'pending', ratingAvg:0, ratingCount:0, productCount:0, createdAt:ts, updatedAt:ts, ...input }
  if (isFirebaseConfigured) {
    const { doc, setDoc } = await fs()
    const { id: _id, sample: _s, ...data } = showroom
    await setDoc(doc(getDb(), 'showrooms', input.ownerId), data)
  }
  return showroom
}

/** Admin queue (additive): pending showrooms + verify/suspend. */
export async function fetchPendingShowrooms(): Promise<Showroom[]> {
  if (!isFirebaseConfigured) return []
  const { collection, getDocs, query, where } = await fs()
  const snap = await getDocs(query(collection(getDb(), 'showrooms'), where('status', '==', 'pending')))
  return snap.docs.map(d => ({ id: d.id, ...(d.data() as Omit<Showroom,'id'>) }))
}
export async function setShowroomStatus(id: string, status: 'verified' | 'suspended'): Promise<void> {
  if (!isFirebaseConfigured) return
  const { doc, updateDoc } = await fs()
  await updateDoc(doc(getDb(), 'showrooms', id), { status, updatedAt: new Date().toISOString() })
}
