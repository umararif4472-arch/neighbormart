/**
 * DoorIntro v6 — restrained minimal premium splash.
 *
 * No jsdom / testing-library is installed in this repo and the suite
 * runs in a node environment, so coverage is at two levels:
 *  - SSR (react-dom/server): the wrapped page is present beneath the
 *    splash from the first render, unscaled; the splash renders the
 *    arched doorway, kit logo, gold rule and whole-block tagline — and none of the
 *    removed v1/v2 machinery (wall cutout, dust, per-letter spans).
 *  - Pure helpers exported from DoorIntro: the session/?nointro
 *    replay gate, signed-in/out timings, stage transitions.
 */
import { describe, expect, it } from 'vitest'
import { renderToString } from 'react-dom/server'
import { createElement } from 'react'
import { AppProvider } from '@/context/AppContext'
import {
  DoorIntro,
  doorTiming,
  doorTotalMs,
  introShouldSkip,
  stageOnReady,
  stageOnSkip,
  DOOR_TIMING_SIGNED_IN,
  DOOR_TIMING_SIGNED_OUT,
} from './DoorIntro'

describe('DoorIntro SSR — real page beneath a simple splash', () => {
  it('renders the wrapped page unscaled, with logo, line and tagline', () => {
    const html = renderToString(
      createElement(
        AppProvider,
        null,
        createElement(
          DoorIntro,
          null,
          createElement('main', null, 'REAL PAGE MARKER'),
        ),
      ),
    )
    expect(html).toContain('REAL PAGE MARKER')
    expect(html).toContain('data-door-destination="true"')
    expect(html).toContain('data-door-splash="true"')
    expect(html).toContain('data-door-logo="true"')
    expect(html).toContain('#F6EBDD')
    expect(html).not.toContain('splash-door')
    expect(html).toContain('data-door-rule="true"')
    expect(html.indexOf('data-door-destination')).toBeLessThan(html.indexOf('REAL PAGE MARKER'))
    // Tagline is one whole text node — no per-letter spans.
    expect(html).toContain('Everything behind the door')
    // v1/v2 machinery is gone: no wall cutout, dust, letters, grain.
    expect(html).not.toContain('data-door-wall')
    expect(html).not.toContain('nm-door-dust')
    expect(html).not.toContain('nm-door-letter')
    expect(html).not.toContain('nm-door-grain')
    expect(html).not.toContain('fill-rule="evenodd"')
    // Destination carries no miniaturising transform.
    const dest = html.slice(
      html.indexOf('data-door-destination'),
      html.indexOf('REAL PAGE MARKER'),
    )
    expect(dest).not.toContain('scale(')
  })
})

describe('session gate — intro plays once per session', () => {
  it('skips when the session flag is set', () => {
    expect(introShouldSkip({ search: '', seen: '1' })).toBe(true)
  })
  it('skips with ?nointro regardless of the flag', () => {
    expect(introShouldSkip({ search: '?nointro=1', seen: null })).toBe(true)
  })
  it('plays when neither gate applies', () => {
    expect(introShouldSkip({ search: '', seen: null })).toBe(false)
    expect(introShouldSkip({ search: '?other=1', seen: '0' })).toBe(false)
  })
})

describe('stage transitions', () => {
  it('ready goes straight to the whole-splash fade', () => {
    expect(stageOnReady()).toBe('exit')
  })
  it('skip fades immediately when ready', () => {
    expect(stageOnSkip('enter', true)).toBe('exit')
  })
  it('skip while still loading waits for readiness', () => {
    expect(stageOnSkip('enter', false)).toBeNull()
    expect(stageOnSkip('exit', true)).toBeNull()
  })
})

describe('timings', () => {
  it('signed-out totals 1.4 seconds', () => {
    expect(doorTotalMs(DOOR_TIMING_SIGNED_OUT)).toBe(1400)
  })
  it('signed-in is compressed to roughly 0.95 seconds', () => {
    const total = doorTotalMs(DOOR_TIMING_SIGNED_IN)
    expect(total).toBeGreaterThanOrEqual(850)
    expect(total).toBeLessThanOrEqual(1050)
  })
  it('doorTiming picks the variant by session', () => {
    expect(doorTiming(true)).toBe(DOOR_TIMING_SIGNED_IN)
    expect(doorTiming(false)).toBe(DOOR_TIMING_SIGNED_OUT)
  })
})
