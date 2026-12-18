/**
 * DoorIntro — Umar's cinematic intro, integrated faithfully.
 *
 * No jsdom / testing-library is installed in this repo and the suite
 * runs in a node environment, so coverage is at two levels:
 *  - SSR (react-dom/server): the wrapped page is present beneath the
 *    splash from the first render, unscaled; the splash renders his
 *    four category arches that start the story and converge
 *    into the portal, serif wordmark letters, gold rule and
 *    tagline (Umar, 2026-12-18).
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
  DOOR_HARD_CAP_MS,
} from './DoorIntro'

describe('DoorIntro SSR — real page beneath a simple splash', () => {
  it('renders the wrapped page unscaled, with his cinematic intro', () => {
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
    expect(html).toContain('data-door-portal="true"')
    expect(html).toContain('data-door-wordmark="true"')
    expect(html).toContain('nm-cine-stage')
    expect(html).not.toContain('splash-door')
    expect(html).toContain('data-door-rule="true"')
    expect(html).toContain('Borrow · Rent · Buy · Sell')
    expect(html).toContain('data-door-arches="true"')
    expect(html).toContain('VEHICLES')
    expect(html).toContain('ARENAS')
    expect(html).toContain('ITEMS')
    expect(html).toContain('PROPERTIES')
    expect(html).toContain('data-door-lightfill="true"')
    expect(html).not.toContain('nm-cine-card')
    expect(html.indexOf('data-door-destination')).toBeLessThan(html.indexOf('REAL PAGE MARKER'))
    expect(html).toContain('Everything behind the door')
    // v16: no dots/dust anywhere in the intro.
    expect(html).not.toContain('nm-cine-dust')
    expect(html).not.toContain('data-door-wall')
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
  it('skip fades immediately, ready or still loading (hard cap)', () => {
    expect(stageOnSkip('enter')).toBe('exit')
    expect(stageOnSkip('exit')).toBeNull()
    expect(stageOnSkip('gone')).toBeNull()
  })
})

describe('timings', () => {
  it("signed-out totals ~3.45 seconds (v17 complete zoom-through + smooth joint fade)", () => {
    expect(doorTotalMs(DOOR_TIMING_SIGNED_OUT)).toBe(3450)
  })
  it('signed-in is compressed to 0.55x', () => {
    const total = doorTotalMs(DOOR_TIMING_SIGNED_IN)
    expect(total).toBe(2100)
  })
  it('both variants finish inside the hard cap', () => {
    expect(doorTotalMs(DOOR_TIMING_SIGNED_OUT)).toBeLessThanOrEqual(DOOR_HARD_CAP_MS)
    expect(doorTotalMs(DOOR_TIMING_SIGNED_IN)).toBeLessThanOrEqual(DOOR_HARD_CAP_MS)
  })
  it('doorTiming picks the variant by session', () => {
    expect(doorTiming(true)).toBe(DOOR_TIMING_SIGNED_IN)
    expect(doorTiming(false)).toBe(DOOR_TIMING_SIGNED_OUT)
  })
})
