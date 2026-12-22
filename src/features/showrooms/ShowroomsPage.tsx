import { useEffect, useState, type FormEvent } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import type { Showroom, ShowroomProduct, ShowroomType } from '@/types'
import { SHOWROOM_TYPES } from '@/types'
import { useApp } from '@/context/AppContext'
import {
  SAMPLE_PRODUCTS, fetchShowroom, fetchShowroomProducts, fetchShowrooms,
  filterProducts, filterShowrooms, registerShowroom,
} from '@/services/showrooms'
import { formatMoney } from '@/utils/money'
import { cn } from '@/utils/cn'
import { Button } from '@/components/ui/Button'
import { SelectField, TextAreaField, TextField } from '@/components/ui/Field'
import { EmptyState } from '@/components/ui/EmptyState'

const TYPE_LABEL: Record<ShowroomType, string> = { car:'🚗 Car showrooms', furniture:'🛋️ Furniture stores', electronics:'📱 Electronics', tools:'🛠️ Tools', property:'🏠 Property', arena:'🏟️ Arenas', other:'🏬 Other stores' }
const DEALS = [['all','All'],['rent','Rent'],['sell','Sell'],['purchase','Purchase']] as const

function Chips<T extends string>({ value, options, onChange, label }: { value:T; options:ReadonlyArray<readonly [T,string]>; onChange:(v:T)=>void; label:string }) {
  return <div className="flex gap-2 overflow-x-auto no-scrollbar" role="group" aria-label={label}>
    {options.map(([v,l]) => <button key={v} type="button" aria-pressed={value===v} onClick={()=>onChange(v)}
      className={cn('shrink-0 rounded-full border px-3.5 py-1.5 text-xs font-semibold', value===v ? 'border-terracotta-600 bg-terracotta-600 text-white' : 'border-bark/15 bg-surface text-bark-light')}>{l}</button>)}
  </div>
}
function ProductCard({ p }: { p: ShowroomProduct }) {
  const price = p.listingType==='purchase' ? (p.price>0?`We pay up to ${formatMoney(p.price,'PKR')}`:'We purchase — get a quote')
    : `${formatMoney(p.price,'PKR')}${p.listingType==='rent'?`/${p.priceUnit}`:''}`
  return <article className="nm-card overflow-hidden rounded-3xl border border-bark/10 bg-surface shadow-sm">
    <div className="flex aspect-[4/3] items-center justify-center bg-gradient-to-br from-amber-100 to-terracotta-100 text-6xl dark:from-amber-900/40 dark:to-terracotta-900/40" aria-hidden>{p.emoji}</div>
    <div className="flex flex-col gap-2 p-4">
      <span className="w-fit rounded-full bg-amber-100 px-2.5 py-1 text-[11px] font-bold text-amber-900 dark:bg-amber-900/50 dark:text-amber-100">🏬 {p.showroomName}</span>
      <h3 className="font-display text-base font-semibold text-bark">{p.title}</h3>
      <p className="text-xs font-semibold capitalize text-bark-light">{p.listingType} · {p.city}{p.sample?' · Sample':''}</p>
      <p className="text-sm font-bold text-moss-700 dark:text-moss-300">{price}</p>
    </div></article>
}
function ShowroomCard({ s }: { s: Showroom }) {
  return <Link to={`/showrooms/${s.slug}`} className="nm-card block overflow-hidden rounded-3xl border border-bark/10 bg-surface shadow-sm">
    <div className="flex h-28 items-center justify-center bg-gradient-to-br from-terracotta-600 to-amber-500 font-display text-4xl font-extrabold text-white">{s.name.slice(0,1)}</div>
    <div className="flex flex-col gap-1.5 p-4">
      <h3 className="font-display text-lg font-bold text-bark">{s.name} {s.status==='verified' && <span title="Verified">✅</span>}</h3>
      <p className="text-xs font-semibold text-bark-light">{s.brand} · {s.city}{s.sample?' · Sample showroom':''}</p>
      <p className="text-sm text-bark-light">{s.about}</p>
      <p className="text-xs font-bold text-moss-700 dark:text-moss-300">⭐ {s.ratingAvg} ({s.ratingCount}) · {s.productCount} products · {[s.offers.sell&&'Sell',s.offers.rent&&'Rent',s.offers.purchase&&'Purchase'].filter(Boolean).join(' / ')}</p>
    </div></Link>
}

export function ShowroomsPage() {
  const [list,setList]=useState<Showroom[]>([]); const [type,setType]=useState<ShowroomType|'all'>('all')
  const [deal,setDeal]=useState<string>('all'); const [q,setQ]=useState('')
  useEffect(()=>{ void fetchShowrooms().then(setList) },[])
  const shown=filterShowrooms(list,type,q); const products=filterProducts(SAMPLE_PRODUCTS,deal)
  return <div className="flex flex-col gap-6 rounded-3xl bg-cream p-4 sm:p-6">
    <header className="flex flex-wrap items-end justify-between gap-3">
      <div><h1 className="font-display text-2xl font-extrabold text-bark sm:text-3xl">Stores &amp; Showrooms 🏬</h1>
      <p className="mt-1 text-sm text-bark-light">Full stores and showrooms register with their name and brand — sell, rent out, and purchase from customers. Individual neighbors keep posting exactly as before.</p></div>
      <Link to="/showrooms/register"><Button>Register your store</Button></Link>
    </header>
    <input value={q} onChange={e=>setQ(e.target.value)} placeholder="Search showroom, brand or city…" aria-label="Search showrooms" className="w-full rounded-full border border-bark/15 bg-surface px-5 py-3 text-sm text-bark shadow-sm focus-visible:outline-2 focus-visible:outline-terracotta-600"/>
    <Chips value={type} onChange={setType} label="Showroom type" options={[['all','All stores'],...SHOWROOM_TYPES.map(t=>[t,TYPE_LABEL[t]] as const)]} />
    {shown.length ? <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">{shown.map(s=><ShowroomCard key={s.id} s={s}/>)}</div>
      : <EmptyState emoji="🏬" title="No showrooms found" message="Try another type or search."/>}
    <section className="flex flex-col gap-3">
      <h2 className="font-display text-xl font-bold text-bark">Products from showrooms</h2>
      <Chips value={deal} onChange={setDeal} label="Deal type" options={DEALS}/>
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">{products.map(p=><ProductCard key={p.id} p={p}/>)}</div>
    </section>
  </div>
}

export function ShowroomProfilePage() {
  const { slug='' } = useParams(); const [s,setS]=useState<Showroom|null>(null)
  const [products,setProducts]=useState<ShowroomProduct[]>([]); const [deal,setDeal]=useState('all'); const [loaded,setLoaded]=useState(false)
  useEffect(()=>{ void (async()=>{ const found=await fetchShowroom(slug); setS(found); if(found) setProducts(await fetchShowroomProducts(found)); setLoaded(true) })() },[slug])
  if (!loaded) return <p className="text-sm text-bark-light">Loading showroom…</p>
  if (!s) return <EmptyState emoji="🏬" title="Showroom not found" message="It may still be waiting for admin verification."/>
  return <div className="flex flex-col gap-6 rounded-3xl bg-cream p-4 sm:p-6">
    <header className="overflow-hidden rounded-3xl border border-bark/10 bg-surface shadow-sm">
      <div className="flex h-36 items-center justify-center bg-gradient-to-br from-terracotta-600 to-amber-500 font-display text-6xl font-extrabold text-white">{s.name.slice(0,1)}</div>
      <div className="flex flex-col gap-2 p-5">
        <h1 className="font-display text-2xl font-extrabold text-bark">{s.name} {s.status==='verified'?'✅':''}</h1>
        <p className="text-sm font-semibold text-bark-light">{s.brand} · {TYPE_LABEL[s.businessType]} · {s.area}, {s.city}{s.sample?' · Sample showroom':''}</p>
        <p className="text-sm text-bark-light">{s.about}</p>
        <p className="text-sm font-bold text-moss-700 dark:text-moss-300">⭐ {s.ratingAvg} ({s.ratingCount} reviews) · 🕘 {s.hours}</p>
        <div className="flex flex-wrap gap-2">{s.whatsapp && <a href={`https://wa.me/${s.whatsapp.replace(/\D/g,'')}`} target="_blank" rel="noreferrer"><Button>WhatsApp showroom</Button></a>}
        <Link to="/browse"><Button variant="secondary">Browse all NeighborMart</Button></Link></div>
      </div></header>
    <Chips value={deal} onChange={setDeal} label="Deal type" options={DEALS}/>
    {filterProducts(products,deal).length ? <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">{filterProducts(products,deal).map(p=><ProductCard key={p.id} p={p}/>)}</div>
      : <EmptyState emoji="📦" title="No products in this deal type" message="This showroom has not posted products here yet."/>}
  </div>
}

export function RegisterShowroomPage() {
  const { state } = useApp(); const navigate=useNavigate(); const owner=state.currentUser
  const [form,setForm]=useState({name:'',brand:'',businessType:'car' as ShowroomType,city:'',area:'',phone:'',whatsapp:'',hours:'9 AM – 9 PM',about:''})
  const [offers,setOffers]=useState({sell:true,rent:true,purchase:true,borrow:false})
  const [msg,setMsg]=useState<string|null>(null); const [busy,setBusy]=useState(false)
  if (!owner) return <EmptyState emoji="🏬" title="Sign in to register your store" message="Your showroom is linked to your NeighborMart account."/>
  const set=(k:string,v:string)=>setForm(f=>({...f,[k]:v}))
  async function submit(e:FormEvent){ e.preventDefault(); setBusy(true); setMsg(null)
    try { await registerShowroom({ownerId:owner!.id,...form,offers}); setMsg('✅ Registration received. Admin will verify your showroom, then it goes live and you can post products under your showroom name.') }
    catch { setMsg('Could not register right now — check your connection and try again.') } finally { setBusy(false) } }
  return <div className="mx-auto flex max-w-2xl flex-col gap-5 rounded-3xl bg-cream p-4 sm:p-6">
    <header><h1 className="font-display text-2xl font-extrabold text-bark">Register your store / showroom</h1>
    <p className="mt-1 text-sm text-bark-light">Show products with your showroom name and brand. Sell, rent out, and purchase from customers. Individual posting stays as before.</p></header>
    <form onSubmit={submit} className="flex flex-col gap-4 rounded-3xl border border-bark/10 bg-surface p-5 shadow-sm">
      <TextField label="Showroom / store name" required value={form.name} onChange={e=>set('name',e.target.value)} placeholder="e.g. Rana Motors"/>
      <TextField label="Brand(s)" required value={form.brand} onChange={e=>set('brand',e.target.value)} placeholder="e.g. Toyota · Honda · Suzuki"/>
      <SelectField label="Business type" value={form.businessType} onChange={e=>set('businessType',e.target.value)}>
        {SHOWROOM_TYPES.map(t=><option key={t} value={t}>{TYPE_LABEL[t]}</option>)}</SelectField>
      <div className="grid gap-4 sm:grid-cols-2">
        <TextField label="City" required value={form.city} onChange={e=>set('city',e.target.value)} placeholder="Sahiwal"/>
        <TextField label="Area" value={form.area} onChange={e=>set('area',e.target.value)} placeholder="Main Boulevard"/>
        <TextField label="Phone" value={form.phone} onChange={e=>set('phone',e.target.value)} placeholder="03xx xxxxxxx"/>
        <TextField label="WhatsApp" value={form.whatsapp} onChange={e=>set('whatsapp',e.target.value)} placeholder="923xx xxxxxxx"/>
      </div>
      <TextField label="Opening hours" value={form.hours} onChange={e=>set('hours',e.target.value)}/>
      <TextAreaField label="About your showroom" required value={form.about} rows={4} onChange={e=>set('about',e.target.value)} placeholder="What do you sell, rent out, and purchase?"/>
      <fieldset className="flex flex-wrap gap-4"><legend className="mb-2 text-sm font-semibold text-bark">We offer</legend>
        {(['sell','rent','purchase','borrow'] as const).map(k=><label key={k} className="flex items-center gap-2 text-sm capitalize text-bark">
          <input type="checkbox" checked={offers[k]} onChange={e=>setOffers(o=>({...o,[k]:e.target.checked}))} className="h-4 w-4 accent-terracotta-600"/>{k==='rent'?'Rent out':k}</label>)}
      </fieldset>
      {msg && <p role="status" className="rounded-2xl bg-moss-50 px-4 py-3 text-sm font-medium text-moss-900 dark:bg-moss-900/50 dark:text-moss-100">{msg}</p>}
      <div className="flex gap-2"><Button type="submit" loading={busy}>Submit for verification</Button>
      <Button type="button" variant="secondary" onClick={()=>navigate('/showrooms')}>View showrooms</Button></div>
    </form></div>
}
