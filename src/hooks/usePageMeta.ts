import { useEffect } from 'react'
import { useLocation } from 'react-router-dom'

interface PageMeta {
  /** Page title — "NeighborMart" is appended unless already present. */
  title: string
  description?: string
  /** Absolute or root-relative image URL for Open Graph. */
  image?: string
  /** Canonical path (e.g. "/vehicles"). Defaults to the current pathname. */
  path?: string
  /** Set true for pages that must stay out of search indexes (404, admin…). */
  noindex?: boolean
}

export const SITE_ORIGIN = 'https://neighbormart-7eff0.web.app'

const DEFAULT_DESCRIPTION =
  'NeighborMart is your local marketplace: borrow, rent, buy, or sell items, vehicles, properties, and sports arenas near you.'

function setMeta(selector: string, value: string, create: () => HTMLMetaElement) {
  let el = document.head.querySelector<HTMLMetaElement>(selector)
  if (!el) {
    el = create()
    document.head.appendChild(el)
  }
  el.setAttribute('content', value)
}

function metaByName(name: string) {
  return () => {
    const el = document.createElement('meta')
    el.setAttribute('name', name)
    return el
  }
}

function metaByProperty(property: string) {
  return () => {
    const el = document.createElement('meta')
    el.setAttribute('property', property)
    return el
  }
}

/**
 * Per-page SEO: sets document.title, description, canonical, robots and
 * OG/Twitter tags for the current route. Static defaults live in
 * index.html (home); every public route overrides them here so each
 * page presents its own title/description/canonical to crawlers that
 * render JS, and shared links preview with the right text.
 */
export function usePageMeta({ title, description, image, path, noindex }: PageMeta) {
  const { pathname } = useLocation()
  useEffect(() => {
    const fullTitle = title.includes('NeighborMart') ? title : `${title} — NeighborMart`
    const desc = description ?? DEFAULT_DESCRIPTION
    const canonicalPath = path ?? pathname
    const canonicalUrl = `${SITE_ORIGIN}${canonicalPath === '/' ? '/' : canonicalPath}`

    document.title = fullTitle
    setMeta('meta[name="description"]', desc, metaByName('description'))
    setMeta(
      'meta[name="robots"]',
      noindex ? 'noindex, follow' : 'index, follow',
      metaByName('robots'),
    )
    setMeta('meta[property="og:title"]', fullTitle, metaByProperty('og:title'))
    setMeta('meta[property="og:description"]', desc, metaByProperty('og:description'))
    setMeta('meta[property="og:url"]', canonicalUrl, metaByProperty('og:url'))
    setMeta('meta[name="twitter:title"]', fullTitle, metaByName('twitter:title'))
    setMeta('meta[name="twitter:description"]', desc, metaByName('twitter:description'))
    if (image) {
      const absolute = image.startsWith('http') ? image : `${SITE_ORIGIN}${image}`
      setMeta('meta[property="og:image"]', absolute, metaByProperty('og:image'))
      setMeta('meta[name="twitter:image"]', absolute, metaByName('twitter:image'))
    }

    let canonical = document.head.querySelector<HTMLLinkElement>('link[rel="canonical"]')
    if (!canonical) {
      canonical = document.createElement('link')
      canonical.setAttribute('rel', 'canonical')
      document.head.appendChild(canonical)
    }
    canonical.setAttribute('href', canonicalUrl)
  }, [title, description, image, path, noindex, pathname])
}
