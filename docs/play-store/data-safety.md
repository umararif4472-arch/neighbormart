# NeighborMart — Play Data Safety answers

Derived from the code (web `src/` + Flutter `mobile/lib/`), verified
2026-12-16. Enter these in Play Console → App content → Data safety.
If a feature changes what is collected, update this file and the form
together.

## Summary answers

| Question | Answer |
| --- | --- |
| Does your app collect or share any of the required user data types? | **Yes** |
| Is all user data encrypted in transit? | **Yes** — Firebase, Cloudinary and Google AI are all HTTPS/TLS |
| Do you provide a way for users to request that their data is deleted? | **Yes** — in-app: Settings → Delete my account (Flutter) / Profile → Safety & account (web). **Web deletion-request URL: still TODO** (see LAUNCH_CHECKLIST — Play requires a web link too; the privacy page must gain a contact email + deletion steps, or a dedicated `/delete-account` page) |
| Has your app undergone an independent security review? | No |
| Committed to Google Play Families Policy? | Not applicable — app does not target children |

## Data types

"Shared" below means transferred to a named third-party processor that
runs part of the service. Nothing is sold; there are no ads and no
advertising SDKs.

| Play data type | Collected | Shared with | Purpose | Required / optional |
| --- | --- | --- | --- | --- |
| Personal info → Name | Yes | Google Firebase (account/profile storage) | Account management, app functionality (public profile) | Required for an account |
| Personal info → Email address | Yes | Google Firebase Auth | Account management | Required for an account |
| Personal info → User IDs | Yes | Google Firebase | Account management, app functionality | Required |
| Personal info → Phone number | Yes | Google Firebase (Firestore) | App functionality — shown to other users **only** if the owner enables "show phone" (off by default); also used for NeighborMart Services bookings | Optional |
| Location → Approximate location | Yes | Google Firebase (Firestore) | App functionality — city/neighborhood the user types in, shown on profile/listings. **No GPS**: the app has no location permission and never reads device location | Optional (user-entered text) |
| Photos and videos → Photos | Yes | Cloudinary (listing photo storage/delivery); Google Gemini via Firebase AI Logic **only** when the user taps "Fill details with AI" (the photo is sent for analysis, results pre-fill the form) | App functionality | Optional (profile photo; listing photos) |
| Audio → Voice or sound recordings | Yes, ephemeral | Google speech recognition (device service) when the user uses voice search; NeighborMart does not store audio — only the transcript text is used, and for Smart Search that text is sent to Google Gemini to parse filters | App functionality | Optional (voice search only) |
| Messages → Other in-app messages | Yes | Google Firebase (Firestore) | App functionality (buyer/owner chat) | Optional |
| App activity → App interactions | Yes | Google Firebase Analytics (events: `sign_in`, `listing_created`, `request_created` + standard Analytics collection) | Analytics | Required (automatic) |
| App activity → Other user-generated content | Yes | Google Firebase (Firestore) | App functionality — listings, requests/bookings, reviews, reports, saved search alerts, service bookings (area, phone, date) | Optional |
| App info and performance → Crash logs | Yes | Google Firebase Crashlytics | App functionality (stability) | Required (automatic) |
| App info and performance → Diagnostics | Yes | Google Firebase Crashlytics / Analytics | App functionality, analytics | Required (automatic) |
| Device or other IDs | Yes | Google Firebase Analytics / Crashlytics (app-instance / installation IDs) | Analytics, app functionality | Required (automatic) |

## Not collected (verified in code)

- Precise location / GPS — no location permission, no geolocation API.
- Financial info — no payments in the app; no card/bank data anywhere.
- Contacts, calendar, SMS, call logs, files beyond user-picked photos.
- Health, fitness, race/ethnicity or other sensitive categories.
- Advertising ID usage for ads — there are no ads.

## Notes for whoever fills the form

- Passwords are handled by Firebase Auth (hashed by Google); the app
  never stores or sees them in plain text. Play does not ask for
  passwords as a data type.
- Account deletion removes the profile, listings and login; messages/
  reviews may remain anonymized for the other party (stated in the
  Privacy Policy §5).
- The AI photo analysis is user-triggered, capped per user per day,
  and the photo is not stored by the AI service for NeighborMart.
