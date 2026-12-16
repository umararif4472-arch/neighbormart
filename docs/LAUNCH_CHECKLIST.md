# NeighborMart — Launch Checklist

Everything left between "the code is done" and "real users". Items are
grouped by who does them. The app itself shipped in Phase 8, and
Phase 9 added the dark-mode contrast pass (with an automated guard in
CI), the /admin panel, account suspension, and the grant-admin script:

- **Live web app:** https://neighbormart-7eff0.web.app
  (also https://neighbormart-7eff0.firebaseapp.com)
- **Public legal pages** (needed by Google OAuth + Play Store):
  - Terms: https://neighbormart-7eff0.web.app/terms
  - Privacy: https://neighbormart-7eff0.web.app/privacy
  - Safety: https://neighbormart-7eff0.web.app/safety

---

## 1. Before real users (do these first)

### 1a. Remove the demo data from live Firebase

The live project still contains the 9 demo accounts
(`firstname.lastname@example.com`) and their seed listings/requests.
Dry run on 2026-11-08 (Phase 9): **9 auth accounts, 35 listings, 118
Firestore docs** would be deleted. Remove them when you're ready for
real users — **there is no undo**:

```bash
node scripts/remove-demo-data.mjs            # dry run — prints everything it would delete
node scripts/remove-demo-data.mjs --confirm  # actually delete (Firestore docs + Auth users)
```

After cleanup:

- `scripts/smoke-live.mjs` needs a real account: run it with
  `SMOKE_EMAIL` / `SMOKE_PASSWORD` env vars.
- The seed script no longer has a built-in password. It only runs with
  `ALLOW_DEMO_SEED=1 DEMO_SEED_PASSWORD=<throwaway> npm run seed` and is
  for dev/demo projects only — never against production.
- The Flutter app's built-in demo login (`borrow123`) only unlocks the
  app's local mock data on the device — after the cleanup it no longer
  signs in to anything real.

### 1b. Make yourself the first admin

1. Sign in to the live app once with the Google account that should be
   admin (so the profile doc exists).
2. Run: `node scripts/grant-admin.mjs --email you@example.com`
   (`--list` shows current admins; `--remove` revokes, and removing the
   last admin is refused.)
3. The **Admin** and **Moderation** links appear in the navbar. The
   panel lives at https://neighbormart-7eff0.web.app/admin — overview
   stats, reports, listing manager (pause/remove/restore/feature),
   user manager (warn/suspend/delete), admin management, audit log.
   Later admins can be added by an existing admin from that panel.
   (Security rules prevent anyone from promoting themselves — the role
   can only be set by the Admin SDK or by an existing admin.)

### 1c. Have the legal pages reviewed

`/terms` and `/privacy` are templates written for how the app actually
behaves (no payment processing, Firebase + Cloudinary as processors).
Have a lawyer review them before commercial launch, and put a real
contact email in the Privacy Policy.

---

## 2. Google OAuth consent screen → production ✅ DONE (Phase 9, 2026-11-08)

The consent screen was already **In production**; Phase 9 completed
the branding so real users see a proper sign-in screen:

- App name: `NeighborMart` (was the raw project id string)
- User support + developer contact email: the owner's Gmail
- Home page: https://neighbormart-7eff0.web.app
- Privacy Policy: https://neighbormart-7eff0.web.app/privacy
- Terms: https://neighbormart-7eff0.web.app/terms
- Authorized domains: `neighbormart-7eff0.web.app` +
  `neighbormart-7eff0.firebaseapp.com`
- Scopes: only the default basic ones (`openid`, `email`, `profile`)
  ⇒ no Google verification review needed.
- No logo uploaded — a logo would trigger branding verification,
  which is optional and does not affect the production status.

---

## 3. Google Play (Android)

Status 2026-12-16: **prepared, NOT deployed.** Everything that can be
done in the repo is done; the remaining steps are manual (Console,
account, testers). Nothing has been uploaded to Play.

### 3a. Upload keystore ✅ DONE

Created outside the repo (`~/.config/neighbormart/`), alias `upload`,
SHA-1 fingerprint:
`47:40:3A:4C:F2:80:65:39:2F:CF:47:56:08:56:43:D5:A0:84:D5:50`.
The keystore + passwords are in GitHub repo secrets
(`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
`ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`) for CI signing. Never
commit the keystore or `key.properties` — both are git-ignored
(verified). Back them up in a password manager; losing them means
asking Google to reset the upload key.

### 3b. Release signing + AAB build ✅ DONE (code), build is manual

- `mobile/android/app/build.gradle.kts` has a `release` signing
  config reading `mobile/android/key.properties` when present;
  without it, release builds keep signing with the fixed debug
  keystore, so private test APKs work exactly as before.
- `.github/workflows/build-aab.yml` is **manual-trigger only**
  (`workflow_dispatch` — never runs on push/PR). It decodes the
  keystore secret, writes `key.properties`, runs analyze + tests,
  builds `flutter build appbundle --release`, and uploads the AAB as
  a workflow **artifact** (never a GitHub Release). Run it from
  GitHub → Actions only on Umar's explicit go-ahead.
- Version bumped to **1.0.0+8** (first store candidate).
- Manifest: `INTERNET` + `ACCESS_NETWORK_STATE` are now explicit
  (previously only via plugin merger); `RECORD_AUDIO` for voice
  search. Label `NeighborMart`, launcher icon from the brand kit.
  `allowBackup` is unset (Android default: true) — consider setting
  it to `false` before launch; cleartext traffic is off by default
  at this targetSdk.
- **targetSdk = 36** (Flutter 3.47.9 default), which meets Play's
  requirement that new apps target Android 16 (API 36) or higher
  (in force since 31 Aug 2026).

### 3c. Store listing pack ✅ DONE — `docs/play-store/`

- `listing.md` — title (12/30), short description (68/80), full
  description (2129/4000), category/contact fields. Global
  positioning, Pakistan specially.
- `data-safety.md` — Data Safety answers derived from the code
  (Firebase, Cloudinary, Gemini AI photo/search, speech recognition,
  Analytics, Crashlytics; no GPS, no payments, no ads).
- `content-rating.md` — IARC answers (UGC + chat ⇒ expect
  Teen/PEGI 12); target audience 18+.
- `app-access.md` — reviewer instructions with placeholders; the
  reviewer password goes **only** into Play Console, never the repo.
- `assets/icon-512.png` (exact brand-kit file) and
  `assets/feature-graphic-1024x500.png` (flat cream, exact logo,
  Poppins wordmark + tagline).
- `screenshots/` — see its README for the capture list/sizes.

### 3d. Account deletion ⚠️ PARTIAL — one blocker

- ✅ In-app deletion exists: Flutter Settings → Delete my account;
  web Profile → Safety & account → Delete my account. Removes
  profile, listings and the login.
- ❌ **BLOCKER:** Play also requires a **web URL** where users can
  request account deletion without the app. There is no dedicated
  page today, and the Privacy Policy's contact section has no email.
  Smallest fix: add a static `/delete-account` page (reuse the legal
  page shell) with the deletion steps + a real contact email, deploy
  the web app, and put that URL in Play Console. (Also fixes the
  missing contact email in Privacy §8.)

### 3e. Remaining manual steps (in order)

1. **Play Console developer account** — https://play.google.com/console,
   $25 one-time, identity verification (can take days). New personal
   accounts must run a **closed test with 20 testers for 14 days**
   before production access.
2. **Add the upload-key SHA-1 to Firebase** (Console → Project
   settings → Android app `com.neighbormart.app` → Add fingerprint):
   `47:40:3A:4C:F2:80:65:39:2F:CF:47:56:08:56:43:D5:A0:84:D5:50`.
   Without this, **Google Sign-In fails in the store build** (the
   debug SHA-1 stays registered for test builds). After Play App
   Signing is enabled, also add the Play app-signing SHA-1 from
   Play Console → Setup → App integrity.
3. **Android App Check registration** (Play Integrity) before Google
   re-enforces AI Logic App Check on **21 Jan 2027** — otherwise the
   AI features stop in the Android app.
4. **Legal pages review** (§1c) + real contact email; ship the
   `/delete-account` page (3d) and redeploy web.
5. **Demo-data cleanup decision** (§1a) — remove demo accounts/
   listings before real users, or keep seed listings so the store
   build doesn't look empty; decide deliberately, there is no undo.
6. **Create the reviewer account** (see `docs/play-store/app-access.md`)
   and enter its credentials in Play Console only.
7. **Create the app in Play Console** (name `NeighborMart`, English,
   app not game, free), paste the listing pack, upload icon/feature
   graphic/screenshots, complete Data safety, content rating, target
   audience (18+), ads declaration (no ads), app access.
8. **Build the AAB**: run the manual `build-aab.yml` workflow on
   Umar's go-ahead, download the artifact, upload it to the closed
   test track first — production only after the 20-tester/14-day
   requirement and Umar's explicit approval.

---

## 4. Optional upgrades (post-launch)

- **Sentry:** the hook point is marked in `src/utils/globalErrors.ts`
  (`TODO: forward to Sentry`). Add the DSN as a `VITE_SENTRY_DSN` env
  var when you create the Sentry project.
- **Harder rate limits:** current limits (10 listings/24h, 30
  messages/min) are enforced by Firestore rules + per-user counter
  docs. Bulletproof server-side limiting needs Cloud Functions, which
  requires the Blaze plan (a card on file; free tier is generous).
- **Listing-level SEO:** the sitemap covers public routes. Per-listing
  pages are client-rendered; for rich link previews per listing, add a
  small prerender/OG function later.
- **Custom domain:** Firebase Console → Hosting → Add custom domain,
  then add it to Firebase Auth authorized domains too.
- **Firestore backups:** scheduled exports need a storage bucket
  (Blaze). Until then, the seed data can be recreated with the seed
  script in a dev project.

---

## 5. The service-account key — when you can delete it

`~/.config/neighbormart/service-account.json` is only used by the
local scripts (deploy-hosting, remove-demo-data, grant-admin, rules
deploys). The live app never touches it. You can safely delete the
file once ALL of these are done:

- demo cleanup has been run (1a),
- your admin is granted (1b),
- you don't plan another scripted deploy (use the Firebase Console
  for Hosting rollbacks instead, or create a fresh key when needed:
  Firebase Console → Project settings → Service accounts → Generate
  new private key).

For full hygiene, also delete the key in Google Cloud Console → IAM →
Service accounts after removing the local file. **Tell Muse when you
have deleted it** so the scripts' status stays accurate. Until then it
stays where it is — Muse never reads, prints or commits it.

---

## 6. Redeploying the web app

```bash
npm run lint && npm run typecheck && npm test && npm run build
node scripts/deploy-hosting.mjs   # prints the live URL when done
```

CI (`.github/workflows/ci.yml`) runs lint/typecheck/test/build for web
and analyze/test for Flutter on every pull request automatically.
