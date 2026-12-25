# NeighborMart — Production Runbook (Secure + Reliable)

Free-tier (Firebase Spark) production practices. Written 2026-12-25 from the
production-ready audit. Paid managed backups / APM / Cloud Functions are
**not** in use (free-only until Umar approves funds) — this doc is the free
equivalent: manual backups, git-based rollback, rules as the security layer.

## 1. Backup (do before risky changes, weekly otherwise)

Spark has no scheduled Firestore backup. Manual export:

```bash
node scripts/backup-firestore.mjs
# -> ~/neighbormart-backups/neighbormart-<timestamp>.json  (mode 0600)
```

- Read-only; exports all collections + `users/{uid}/private/data`.
- The file contains private data (phone/email/location, messages, reports).
  Never commit it, never share it, never put it on a public link.
- Always back up before: rules deploys, migrations, demo-data cleanup,
  bulk admin actions.
- Auth users are **not** in the export (Firebase Auth owns them; passwords
  are never exportable). A restore recreates Firestore docs for uids that
  still exist in Auth.

### Restore (manual, deliberate — no blind restore script)

1. Stop and think: restoring overwrites newer live data. Prefer restoring
   only the specific docs/collection that was damaged.
2. Write a one-off Admin SDK script that reads the backup JSON and `set()`s
   only the needed docs (convert `{__timestamp: iso}` back with
   `Timestamp.fromDate(new Date(iso))`).
3. Dry-run first: print what would change. Then run, then verify in the
   app + admin panel.
4. `usersPrivate` entries restore to `users/{uid}/private/data`.

## 2. Rollback

### Web (Firebase Hosting)
- Every deploy is a Hosting release. Fastest rollback: Firebase Console →
  Hosting → release history → **Rollback** to the previous release.
- Or from git: `git checkout <last-good-commit>`, rebuild, redeploy hosting
  with the existing deploy script, then return to `main`.
- Note the PWA service worker: users pick up the rolled-back bundle on next
  load/visibility check (update-aggressive registration in `src/main.tsx`).

### Firestore rules
- Rules live in git (`firestore.rules`). Rollback = checkout the last-good
  version of the file and redeploy: `node scripts/deploy-rules.mjs`.
- Rules propagate in about a minute. A bad rules deploy that denies real
  writes is the highest-risk change — always run the rules tests first
  (below) and back up before deploying.

### Flutter app
- APKs are private-delivery only (never public GitHub Releases, never Play
  until Umar authorizes). Rollback = send the previous version's private
  link again; keep the last two APK files saved Muse-side.
- Server-side rules changes must stay compatible with the **previous** app
  version still on phones (generous length caps, additive fields only).

### Data
- See Restore above. There is no point-in-time recovery on Spark — backup
  cadence is the recovery window.

## 3. Security layer (what protects what)

- **Firestore Security Rules are the RBAC.** Client checks are UX only.
  Owner-only writes, admin-only moderation, field shape/length validation
  on messages/notifications/reviews/reports, quota-bound rate limits
  (`rateLimits/{uid}`), suspended-user blocks, `admin-warning`
  notifications admin-only, no self-notifications.
- **API keys:** Firebase web config is public by design. Protection =
  rules + App Check. No third-party secret keys in web bundle or app.
  AI goes through Firebase AI Logic (no Gemini key in client).
- **App Check:** AI Logic enforcement is monitoring-only; Google
  auto-enforces **2027-01-21**. Android Play Integrity must be registered
  before then or AI breaks. Reminder set for 2027-01-14.
- **Privacy:** phone/email/blocked/homeLocation live in
  `users/{uid}/private/data` (owner read/write, admin read-only).
  CNIC is verified physically — no CNIC image/number is ever stored.
- **Known residual risks (free-tier):** a signed-in user can still send
  valid-shaped notifications to others (full prevention needs a server);
  listing status flip by non-owner is reversible-only risk noted in rules.
  Both close when/if Cloud Functions (Blaze) is approved.

## 4. Reliability checks before any deploy

```bash
npm run typecheck
npm test
npm run build
# Rules (needs JDK + emulator):
npx firebase emulators:exec --only firestore,auth --project demo-neighbormart \
  "npm run test:rules && node scripts/rules-test.mjs"
# Flutter (if mobile/ touched):
cd mobile && flutter analyze && flutter test
```

- Keep CI green. A permanently red rules job masks real regressions
  (the old message-quota seed bug did exactly that until 2026-12-25).
- AI calls: per-attempt timeout + model fallback + classified errors in
  `src/services/aiService.ts`. If AI "is busy" for everyone, check for
  retired Gemini models first — that masked failure happened 2026-12-19
  on PaperPilot.
- Error visibility: web has per-route `ErrorBoundary` +
  `installGlobalErrorHandlers` (`src/utils/globalErrors.ts`). No paid APM;
  check Firebase Console → Firestore usage + AI Logic quotas when users
  report slowness (Spark daily read/write quotas are the real ceiling).

## 5. Quota headroom (Spark ceilings to watch)

- Firestore: 50k reads / 20k writes / 20k deletes per day.
- Before class-testing / QR poster events, estimate: each app open ≈
  listings page + user docs reads. Pagination/limits on list queries keep
  this bounded — never add a whole-collection listener.
- AI Logic free quota is shared across all users; client rate-limit
  counters (`rateLimits` aiAnalysis/aiSearch) + App Check are the guard.
