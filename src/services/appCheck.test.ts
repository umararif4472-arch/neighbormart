import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

/**
 * App Check init tests — 'firebase/app-check' is mocked, so no network
 * or real reCAPTCHA ever runs. The firebase bootstrap module is
 * re-imported fresh per test (vi.resetModules) because it reads
 * import.meta.env at import time.
 */

const initializeAppCheck = vi.hoisted(() => vi.fn(() => ({ __appCheck: true })))
const ReCaptchaEnterpriseProvider = vi.hoisted(() => vi.fn())

vi.mock('firebase/app-check', () => ({ initializeAppCheck, ReCaptchaEnterpriseProvider }))

function stubFirebaseConfig() {
  vi.stubEnv('VITE_FIREBASE_API_KEY', 'fake-api-key')
  vi.stubEnv('VITE_FIREBASE_PROJECT_ID', 'fake-project')
  vi.stubEnv('VITE_FIREBASE_APP_ID', 'fake-app-id')
}

beforeEach(() => {
  vi.resetModules()
  initializeAppCheck.mockClear()
  ReCaptchaEnterpriseProvider.mockClear()
})

afterEach(() => {
  vi.unstubAllEnvs()
})

describe('getFirebaseAppCheck', () => {
  it('initializes App Check with the reCAPTCHA Enterprise key when configured', async () => {
    stubFirebaseConfig()
    vi.stubEnv('VITE_RECAPTCHA_SITE_KEY', 'test-site-key')

    const { getFirebaseAppCheck } = await import('./firebase')
    const appCheck = await getFirebaseAppCheck()

    expect(appCheck).toEqual({ __appCheck: true })
    expect(ReCaptchaEnterpriseProvider).toHaveBeenCalledWith('test-site-key')
    expect(initializeAppCheck).toHaveBeenCalledTimes(1)
    expect(initializeAppCheck).toHaveBeenCalledWith(
      expect.anything(),
      expect.objectContaining({ isTokenAutoRefreshEnabled: true }),
    )

    // Second call reuses the same instance — no re-initialization.
    const again = await getFirebaseAppCheck()
    expect(again).toBe(appCheck)
    expect(initializeAppCheck).toHaveBeenCalledTimes(1)
  })

  it('returns null and never initializes when the site key is absent', async () => {
    stubFirebaseConfig()

    const { getFirebaseAppCheck } = await import('./firebase')
    await expect(getFirebaseAppCheck()).resolves.toBeNull()
    expect(initializeAppCheck).not.toHaveBeenCalled()
  })

  it('returns null when Firebase itself is not configured', async () => {
    vi.stubEnv('VITE_RECAPTCHA_SITE_KEY', 'test-site-key')

    const { getFirebaseAppCheck } = await import('./firebase')
    await expect(getFirebaseAppCheck()).resolves.toBeNull()
    expect(initializeAppCheck).not.toHaveBeenCalled()
  })
})
