/**
 * Manual Firestore backup export (free-tier pattern).
 *
 * Firebase Spark has no scheduled/managed Firestore backups, so this
 * script exports every top-level collection (plus each user's
 * private/data doc) to ONE JSON file using the Admin SDK. Run it
 * before risky changes (rules deploys, migrations, demo cleanup)
 * and on a regular cadence you can sustain (weekly is fine pre-launch).
 *
 * Safety:
 *   - Read-only against Firestore. It never writes or deletes.
 *   - The export contains PRIVATE data (phone/email/homeLocation in
 *     users/{uid}/private/data, messages, reports). The output file is
 *     written with owner-only permissions (0600) OUTSIDE the repo by
 *     default. Never commit it, never share it, never upload it to a
 *     public link.
 *   - Uses the service-account key at
 *     ~/.config/neighbormart/service-account.json (never committed),
 *     same as the other admin scripts.
 *
 * Usage:
 *   node scripts/backup-firestore.mjs              # ~/neighbormart-backups/<date>.json
 *   node scripts/backup-firestore.mjs --out /path/to/backup.json
 *
 * Restore is deliberately NOT automated here (a blind restore can
 * overwrite newer live data). See docs/PRODUCTION.md for the manual
 * restore procedure.
 */
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { homedir } from 'node:os'
import { dirname, join } from 'node:path'
import { initializeApp, cert } from 'firebase-admin/app'
import { getFirestore } from 'firebase-admin/firestore'

const COLLECTIONS = [
  'users',
  'listings',
  'requests',
  'reviews',
  'messages',
  'notifications',
  'reports',
  'showrooms',
  'serviceBookings',
  'searchAlerts',
  'rateLimits',
  'auditLog',
]

const outArg = process.argv.indexOf('--out')
const stamp = new Date().toISOString().replace(/[:.]/g, '-')
const outPath =
  outArg >= 0 && process.argv[outArg + 1]
    ? process.argv[outArg + 1]
    : join(homedir(), 'neighbormart-backups', `neighbormart-${stamp}.json`)

const sa = JSON.parse(
  readFileSync(join(homedir(), '.config/neighbormart/service-account.json'), 'utf8'),
)
initializeApp({ credential: cert(sa) })
const db = getFirestore()

// Firestore Timestamps / GeoPoints -> plain JSON-safe values.
function plain(value) {
  if (value === null || value === undefined) return value ?? null
  if (typeof value?.toDate === 'function') return { __timestamp: value.toDate().toISOString() }
  if (Array.isArray(value)) return value.map(plain)
  if (typeof value === 'object') {
    const out = {}
    for (const [k, v] of Object.entries(value)) out[k] = plain(v)
    return out
  }
  return value
}

const backup = {
  exportedAt: new Date().toISOString(),
  project: sa.project_id,
  collections: {},
}

for (const name of COLLECTIONS) {
  const snap = await db.collection(name).get()
  backup.collections[name] = {}
  for (const docSnap of snap.docs) {
    backup.collections[name][docSnap.id] = plain(docSnap.data())
  }
  console.log(`${name}: ${snap.size} docs`)
}

// Private profile subcollection: users/{uid}/private/data
backup.collections['usersPrivate'] = {}
for (const uid of Object.keys(backup.collections.users)) {
  const priv = await db.doc(`users/${uid}/private/data`).get()
  if (priv.exists) backup.collections.usersPrivate[uid] = plain(priv.data())
}
console.log(`usersPrivate: ${Object.keys(backup.collections.usersPrivate).length} docs`)

mkdirSync(dirname(outPath), { recursive: true })
writeFileSync(outPath, JSON.stringify(backup, null, 2), { mode: 0o600 })
console.log(`\nBackup written: ${outPath}`)
console.log('Contains private data — keep it private, never commit or share it.')
