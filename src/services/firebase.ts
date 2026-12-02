import { initializeApp, type FirebaseApp } from 'firebase/app'
import type { AppCheck } from 'firebase/app-check'
import { getAnalytics, isSupported, type Analytics } from 'firebase/analytics'
import { getAuth, type Auth } from 'firebase/auth'
import { getFirestore, type Firestore } from 'firebase/firestore/lite'
import { getStorage, type FirebaseStorage } from 'firebase/storage'
import { ApiError } from './errors'

/**
 * Firebase bootstrap (Phase 3). The web config comes from VITE_FIREBASE_*
 * env vars (see .env.example) — these values are public by design; real
 * protection lives in firestore.rules / storage.rules.
 *
 * When the config is absent (local dev, unit tests, CI), the app runs on
 * the in-memory mock service layer instead — `isFirebaseConfigured` is
 * the single switch the services barrel reads.
 */
const firebaseConfig = {
  apiKey: import.meta.env.VITE_FIREBASE_API_KEY as string | undefined,
  authDomain: import.meta.env.VITE_FIREBASE_AUTH_DOMAIN as string | undefined,
  projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID as string | undefined,
  storageBucket: import.meta.env.VITE_FIREBASE_STORAGE_BUCKET as string | undefined,
  messagingSenderId: import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID as string | undefined,
  appId: import.meta.env.VITE_FIREBASE_APP_ID as string | undefined,
  measurementId: import.meta.env.VITE_FIREBASE_MEASUREMENT_ID as string | undefined,
  recaptchaSiteKey: import.meta.env.VITE_RECAPTCHA_SITE_KEY as string | undefined,
}

export const isFirebaseConfigured = Boolean(
  firebaseConfig.apiKey && firebaseConfig.projectId && firebaseConfig.appId,
)

let app: FirebaseApp | null = null
let auth: Auth | null = null
let db: Firestore | null = null
let storage: FirebaseStorage | null = null
let analytics: Analytics | null = null
let analyticsInit: Promise<Analytics | null> | null = null

function requireApp(): FirebaseApp {
  if (!isFirebaseConfigured) {
    throw new ApiError(
      'unknown',
      'Firebase is not configured — copy .env.example to .env.local and fill in VITE_FIREBASE_* values.',
    )
  }
  app ??= initializeApp(firebaseConfig)
  return app
}

/** The initialized app instance (Firebase AI Logic needs it directly). */
export function getFirebaseApp(): FirebaseApp {
  return requireApp()
}

export function getFirebaseAuth(): Auth {
  auth ??= getAuth(requireApp())
  return auth
}

export function getDb(): Firestore {
  db ??= getFirestore(requireApp())
  return db
}

export function getFirebaseStorage(): FirebaseStorage {
  storage ??= getStorage(requireApp())
  return storage
}

let appCheck: AppCheck | null = null
let appCheckInit: Promise<AppCheck | null> | null = null

/**
 * App Check (AI Logic prerequisite — Phase 1). Lazily initialized on
 * first use and ONLY when a reCAPTCHA site key is configured
 * (`VITE_RECAPTCHA_SITE_KEY` — public by design, from Firebase
 * Console → App Check; the web app is registered with the Fraud
 * Defense / reCAPTCHA Enterprise provider, after Google deprecated
 * classic reCAPTCHA v3 registration). The module is loaded dynamically, so the
 * App Check SDK never weighs down the main bundle. Resolves to null in
 * mock mode and everywhere App Check cannot run, so callers simply
 * no-op. Never throws. Leave App Check enforcement OFF in the console
 * until this key is set, or live AI calls will be rejected.
 */
export function getFirebaseAppCheck(): Promise<AppCheck | null> {
  if (!isFirebaseConfigured || !firebaseConfig.recaptchaSiteKey) {
    return Promise.resolve(null)
  }
  if (appCheck) return Promise.resolve(appCheck)
  appCheckInit ??= (async () => {
    try {
      const { initializeAppCheck, ReCaptchaEnterpriseProvider } = await import('firebase/app-check')
      appCheck = initializeAppCheck(requireApp(), {
        provider: new ReCaptchaEnterpriseProvider(firebaseConfig.recaptchaSiteKey as string),
        isTokenAutoRefreshEnabled: true,
      })
      return appCheck
    } catch {
      return null
    }
  })()
  return appCheckInit
}

/**
 * Analytics (Wave 2, Workstream F — free tier). Lazily initialized on
 * first use and ONLY when a measurement id is configured AND the
 * browser supports it (`isSupported()` is false in some privacy
 * browsers / SSR-like contexts). Resolves to null in mock mode and
 * everywhere Analytics cannot run, so callers simply no-op. Never
 * throws.
 */
export function getFirebaseAnalytics(): Promise<Analytics | null> {
  if (!isFirebaseConfigured || !firebaseConfig.measurementId) {
    return Promise.resolve(null)
  }
  if (analytics) return Promise.resolve(analytics)
  analyticsInit ??= isSupported()
    .then((supported) => {
      if (!supported) return null
      analytics = getAnalytics(requireApp())
      return analytics
    })
    .catch(() => null)
  return analyticsInit
}
