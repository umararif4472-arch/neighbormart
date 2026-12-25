/**
 * Firestore rules verification over the emulator's REST API (Phase 3).
 *
 * Why REST instead of @firebase/rules-unit-testing: that library uploads
 * rules over HTTP/2, which this sandbox's network intercepts and breaks;
 * the emulator itself serves HTTP/1.1 fine. The emulator evaluates the
 * rules loaded at startup (the repo's firestore.rules) against unsigned
 * emulator JWTs — the same evaluation a real client gets.
 *
 * Prerequisites: JDK 21+ on PATH, then
 *   firebase emulators:start --only firestore --project demo-neighbormart
 * Run:
 *   node scripts/rules-rest-test.mjs
 */
const BASE = 'http://127.0.0.1:8080/v1/projects/demo-neighbormart/databases/(default)/documents'

const b64 = (obj) => Buffer.from(JSON.stringify(obj)).toString('base64url')
function tokenFor(uid) {
  if (!uid) return null
  return `${b64({ alg: 'none', typ: 'JWT' })}.${b64({
    sub: uid,
    uid,
    iat: 0,
    exp: 9999999999,
    aud: 'demo-neighbormart',
    iss: 'https://securetoken.google.com/demo-neighbormart',
  })}.`
}

const S = (v) => ({ stringValue: v })
const I = (v) => ({ integerValue: String(v) })
const B = (v) => ({ booleanValue: v })
const TS = (d = new Date()) => ({ timestampValue: d.toISOString() })
const NOW = '2026-12-25T00:00:00.000Z'

async function call(method, path, { uid, fields, mask, createOnly } = {}) {
  const params = new URLSearchParams()
  if (mask) for (const f of mask) params.append('updateMask.fieldPaths', f)
  if (createOnly) params.set('currentDocument.exists', 'false')
  const url = `${BASE}/${path}${params.toString() ? `?${params}` : ''}`
  const headers = { 'Content-Type': 'application/json' }
  if (uid === 'owner') headers.Authorization = 'Bearer owner'
  else if (uid) headers.Authorization = `Bearer ${tokenFor(uid)}`
  const res = await fetch(url, {
    method,
    headers,
    body: fields ? JSON.stringify({ fields }) : undefined,
  })
  return res.status
}

let failures = 0
async function check(name, statusPromise, shouldPass) {
  const status = await statusPromise
  const ok = shouldPass ? status >= 200 && status < 300 : status >= 400
  if (ok) console.log(`  ok  ${name} (${status})`)
  else {
    failures += 1
    console.error(`FAIL  ${name} — got ${status}, expected ${shouldPass ? 'ALLOW' : 'DENY'}`)
  }
}

// --- Seed with the owner bypass -------------------------------------------
await call('PATCH', 'listings/l1', {
  uid: 'owner',
  fields: {
    ownerId: S('u-maya'),
    section: S('items'),
    listingType: S('borrow'),
    title: S('Test drill'),
    status: S('active'),
  },
})
await call('PATCH', 'requests/r1', {
  uid: 'owner',
  fields: {
    listingId: S('l1'),
    borrowerId: S('u-tom'),
    ownerId: S('u-maya'),
    status: S('pending'),
  },
})
await call('PATCH', 'requests/r3', {
  uid: 'owner',
  fields: {
    listingId: S('l1'),
    borrowerId: S('u-tom'),
    ownerId: S('u-maya'),
    status: S('pending'),
  },
})
await call('PATCH', 'notifications/n1', {
  uid: 'owner',
  fields: { userId: S('u-maya'), title: S('Hi'), read: B(false) },
})

console.log('listings')
await check('guest can read a listing', call('GET', 'listings/l1', {}), true)
await check(
  'non-owner cannot edit a listing title',
  call('PATCH', 'listings/l1', { uid: 'u-leo', fields: { title: S('Hijacked') }, mask: ['title'] }),
  false,
)
await check(
  'owner can edit own listing title',
  call('PATCH', 'listings/l1', {
    uid: 'u-maya',
    fields: { title: S('Better drill') },
    mask: ['title'],
  }),
  true,
)
await check(
  'owner cannot set a bogus status',
  call('PATCH', 'listings/l1', { uid: 'u-maya', fields: { status: S('bogus') }, mask: ['status'] }),
  false,
)
await check(
  'participant can flip active -> rented (pickup)',
  call('PATCH', 'listings/l1', {
    uid: 'u-tom',
    fields: { status: S('rented'), updatedAt: S('2026-11-08T00:00:00.000Z') },
    mask: ['status', 'updatedAt'],
  }),
  true,
)
await check(
  'participant cannot flip status AND edit content together',
  call('PATCH', 'listings/l1', {
    uid: 'u-tom',
    fields: { status: S('active'), title: S('sneaky') },
    mask: ['status', 'title'],
  }),
  false,
)

console.log('requests')
await check(
  'self-booking is rejected',
  call('PATCH', 'requests/r2', {
    uid: 'u-maya',
    createOnly: true,
    fields: {
      listingId: S('l1'),
      borrowerId: S('u-maya'),
      ownerId: S('u-maya'),
      status: S('pending'),
    },
  }),
  false,
)
await check('stranger cannot read a request', call('GET', 'requests/r1', { uid: 'u-leo' }), false)
await check(
  'owner can approve (pending -> approved)',
  call('PATCH', 'requests/r1', {
    uid: 'u-maya',
    fields: { status: S('approved') },
    mask: ['status'],
  }),
  true,
)
await check(
  'borrower cannot approve their own request',
  call('PATCH', 'requests/r3', {
    uid: 'u-tom',
    fields: { status: S('approved') },
    mask: ['status'],
  }),
  false,
)
await check(
  'owner cannot cancel (borrower-only)',
  call('PATCH', 'requests/r3', {
    uid: 'u-maya',
    fields: { status: S('cancelled') },
    mask: ['status'],
  }),
  false,
)
await check(
  'borrower can cancel their pending request',
  call('PATCH', 'requests/r3', {
    uid: 'u-tom',
    fields: { status: S('cancelled') },
    mask: ['status'],
  }),
  true,
)

await check(
  'participant cannot rewrite price on a live (approved) request',
  call('PATCH', 'requests/r1', {
    uid: 'u-tom',
    fields: { offerAmount: I(1) },
    mask: ['offerAmount'],
  }),
  false,
)
await check(
  'participant can record an issue on the request (same status)',
  call('PATCH', 'requests/r1', {
    uid: 'u-tom',
    fields: {
      issue: {
        mapValue: {
          fields: {
            reportedBy: S('u-tom'),
            reason: S('damage'),
            note: S('Scratch on return'),
            reportedAt: S(NOW),
          },
        },
      },
    },
    mask: ['issue'],
  }),
  true,
)

console.log('reviews')
const reviewFields = (reviewer, reviewee, rating) => ({
  requestId: S('r1'),
  listingId: S('l1'),
  reviewerId: S(reviewer),
  revieweeId: S(reviewee),
  reviewerRole: S('borrower'),
  rating: I(rating),
  comment: S('Solid'),
  createdAt: S(NOW),
})
await check(
  'reviewer can create their one review',
  call('PATCH', 'reviews/r1_u-tom', {
    uid: 'u-tom',
    createOnly: true,
    fields: reviewFields('u-tom', 'u-maya', 5),
  }),
  true,
)
await check(
  'the same review cannot be created twice',
  call('PATCH', 'reviews/r1_u-tom', {
    uid: 'u-tom',
    createOnly: true,
    fields: reviewFields('u-tom', 'u-maya', 1),
  }),
  false,
)
await check(
  'a review cannot be edited afterwards',
  call('PATCH', 'reviews/r1_u-tom', { uid: 'u-tom', fields: { rating: I(1) }, mask: ['rating'] }),
  false,
)
await check(
  'rating outside 1-5 is rejected',
  call('PATCH', 'reviews/r1_u-maya', {
    uid: 'u-maya',
    createOnly: true,
    fields: reviewFields('u-maya', 'u-tom', 9),
  }),
  false,
)

console.log('messages + notifications')
// Production clients bump rateLimits/{uid} before sending, binding the
// counter to the new message id (messageQuotaOk). Seed that quota doc
// the same way — without it the rules correctly deny (the old stale
// test failure). Re-seed before each message attempt below.
async function seedMessageQuota(uid, messageId) {
  await call('PATCH', `rateLimits/${uid}`, {
    uid: 'owner',
    fields: {
      messagesCount: I(1),
      messagesWindowStartTs: TS(),
      lastMessageId: S(messageId),
    },
  })
}
const msgFields = (body, extra = {}) => ({
  requestId: S('r1'),
  senderId: S('u-tom'),
  body: S(body),
  createdAt: S(NOW),
  ...extra,
})
await seedMessageQuota('u-tom', 'm1')
await check(
  'participant can post in the request thread',
  call('PATCH', 'messages/m1', {
    uid: 'u-tom',
    createOnly: true,
    fields: msgFields('See you at 6!'),
  }),
  true,
)
await check(
  'stranger cannot post in the thread',
  call('PATCH', 'messages/m2', {
    uid: 'u-leo',
    createOnly: true,
    fields: { requestId: S('r1'), senderId: S('u-leo'), body: S('me too'), createdAt: S(NOW) },
  }),
  false,
)
await seedMessageQuota('u-tom', 'm-big')
await check(
  'oversized message body is rejected',
  call('PATCH', 'messages/m-big', {
    uid: 'u-tom',
    createOnly: true,
    fields: msgFields('x'.repeat(10001)),
  }),
  false,
)
await seedMessageQuota('u-tom', 'm-junk')
await check(
  'message with junk extra field is rejected',
  call('PATCH', 'messages/m-junk', {
    uid: 'u-tom',
    createOnly: true,
    fields: msgFields('hi', { admin: B(true) }),
  }),
  false,
)
await check(
  'participant without quota bump cannot post',
  call('PATCH', 'messages/m-noquota', {
    uid: 'u-tom',
    createOnly: true,
    fields: msgFields('no quota'),
  }),
  false,
)

console.log('notification shape / spam limits')
const notifFields = (over = {}) => ({
  userId: S('u-maya'),
  type: S('message-received'),
  title: S('New message from Tom'),
  body: S('See you at 6!'),
  requestId: S('r1'),
  listingId: S('l1'),
  read: B(false),
  createdAt: S(NOW),
  ...over,
})
await check(
  'valid deal notification can be created for the other party',
  call('PATCH', 'notifications/n2', { uid: 'u-tom', createOnly: true, fields: notifFields() }),
  true,
)
await check(
  'non-admin cannot fake an admin-warning',
  call('PATCH', 'notifications/n3', {
    uid: 'u-tom',
    createOnly: true,
    fields: notifFields({ type: S('admin-warning'), title: S('Warning from the team') }),
  }),
  false,
)
await check(
  'self-notification is rejected',
  call('PATCH', 'notifications/n4', {
    uid: 'u-tom',
    createOnly: true,
    fields: notifFields({ userId: S('u-tom') }),
  }),
  false,
)
await check(
  'unknown notification type is rejected',
  call('PATCH', 'notifications/n5', {
    uid: 'u-tom',
    createOnly: true,
    fields: notifFields({ type: S('free-money') }),
  }),
  false,
)
await check(
  'oversized notification title is rejected',
  call('PATCH', 'notifications/n6', {
    uid: 'u-tom',
    createOnly: true,
    fields: notifFields({ title: S('x'.repeat(301)) }),
  }),
  false,
)

console.log('report shape limits')
const reportFields = (over = {}) => ({
  kind: S('listing'),
  targetId: S('l1'),
  targetOwnerId: S('u-maya'),
  reportedBy: S('u-tom'),
  reason: S('spam'),
  details: S('Looks fake'),
  status: S('open'),
  createdAt: S(NOW),
  ...over,
})
await check(
  'valid report can be filed',
  call('PATCH', 'reports/rep1', { uid: 'u-tom', createOnly: true, fields: reportFields() }),
  true,
)
await check(
  'report with junk extra field is rejected',
  call('PATCH', 'reports/rep2', {
    uid: 'u-tom',
    createOnly: true,
    fields: reportFields({ penaltyPoints: I(99) }),
  }),
  false,
)
await check(
  'recipient can read their notification',
  call('GET', 'notifications/n1', { uid: 'u-maya' }),
  true,
)
await check('another user cannot read it', call('GET', 'notifications/n1', { uid: 'u-tom' }), false)

console.log('profile privilege escalation (production audit P0)')
await check(
  'new profile cannot self-create as admin',
  call('PATCH', 'users/u-evil', {
    uid: 'u-evil',
    createOnly: true,
    fields: { name: S('Evil'), role: S('admin') },
  }),
  false,
)
await check(
  'new profile cannot start with inflated stats',
  call('PATCH', 'users/u-evil2', {
    uid: 'u-evil2',
    createOnly: true,
    fields: {
      name: S('Evil2'),
      stats: { mapValue: { fields: { successfulLends: I(99) } } },
    },
  }),
  false,
)
await check(
  'normal new profile can be created',
  call('PATCH', 'users/u-new', {
    uid: 'u-new',
    createOnly: true,
    fields: { name: S('New Neighbor'), joinedAt: S(NOW), badges: { arrayValue: { values: [] } } },
  }),
  true,
)
await call('PATCH', 'users/u-susp', {
  uid: 'owner',
  fields: { name: S('Suspended'), suspended: B(true), warnings: I(2) },
})
await check(
  'suspended owner cannot unsuspend themselves',
  call('PATCH', 'users/u-susp', {
    uid: 'u-susp',
    fields: { suspended: B(false) },
    mask: ['suspended'],
  }),
  false,
)
await check(
  'owner cannot wipe their warnings',
  call('PATCH', 'users/u-susp', {
    uid: 'u-susp',
    fields: { warnings: I(0) },
    mask: ['warnings'],
  }),
  false,
)

console.log('rate-limit bypass attempts (production audit P0)')
const rlStart = TS()
await check(
  'rate-limit doc cannot be created already at max',
  call('PATCH', 'rateLimits/u-rl', {
    uid: 'u-rl',
    createOnly: true,
    fields: { messagesCount: I(30), messagesWindowStartTs: rlStart, lastMessageId: S('x') },
  }),
  false,
)
await check(
  'first legit quota bump creates the counter',
  call('PATCH', 'rateLimits/u-rl', {
    uid: 'u-rl',
    createOnly: true,
    fields: { messagesCount: I(1), messagesWindowStartTs: rlStart, lastMessageId: S('m-a') },
  }),
  true,
)
await check(
  'rebinding lastMessageId without incrementing is rejected',
  call('PATCH', 'rateLimits/u-rl', {
    uid: 'u-rl',
    fields: { messagesCount: I(1), messagesWindowStartTs: rlStart, lastMessageId: S('m-b') },
  }),
  false,
)
await check(
  'legit increment with rebind in same window is allowed',
  call('PATCH', 'rateLimits/u-rl', {
    uid: 'u-rl',
    fields: { messagesCount: I(2), messagesWindowStartTs: rlStart, lastMessageId: S('m-b') },
  }),
  true,
)
await check(
  'early reset to 1 inside the window is rejected',
  call('PATCH', 'rateLimits/u-rl', {
    uid: 'u-rl',
    fields: { messagesCount: I(1), messagesWindowStartTs: TS(), lastMessageId: S('m-c') },
  }),
  false,
)

console.log(failures === 0 ? '\nALL RULES CHECKS PASSED' : `\n${failures} FAILURES`)
process.exit(failures === 0 ? 0 : 1)
