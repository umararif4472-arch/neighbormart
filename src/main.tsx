import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter } from 'react-router-dom'
import { AppProvider } from '@/context/AppContext'
import { ToastProvider } from '@/context/ToastContext'
import App from './App'
import './index.css'
import { installGlobalErrorHandlers } from '@/utils/globalErrors'

installGlobalErrorHandlers()

// PWA: register the service worker in production builds only —
// in dev it would fight Vite's HMR. Update-aggressive: check for a
// new SW on load and whenever the tab becomes visible again, and
// reload once when a new SW takes control so users never sit on a
// previous deploy's bundle (the 2026-12-17 stale-splash bug).
if (import.meta.env.PROD && 'serviceWorker' in navigator) {
  let reloading = false
  navigator.serviceWorker.addEventListener('controllerchange', () => {
    if (reloading) return
    reloading = true
    window.location.reload()
  })
  window.addEventListener('load', () => {
    navigator.serviceWorker
      .register('/sw.js', { updateViaCache: 'none' })
      .then((registration) => {
        registration.update().catch(() => {})
        document.addEventListener('visibilitychange', () => {
          if (document.visibilityState === 'visible') {
            registration.update().catch(() => {})
          }
        })
      })
      .catch(() => {
        // Offline support is a progressive enhancement; never break boot.
      })
  })
}

// AppProvider (global state, hydration) + ToastProvider (ephemeral UI
// moments like tier-ups) wrap the router and the app shell.
createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <ToastProvider>
      <AppProvider>
        <BrowserRouter>
          <App />
        </BrowserRouter>
      </AppProvider>
    </ToastProvider>
  </StrictMode>,
)
