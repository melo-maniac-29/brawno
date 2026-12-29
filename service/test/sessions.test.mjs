import assert from 'node:assert/strict'
import { test } from 'node:test'
import { CLIENT, hex, idToken, makeKey, sha256, start } from './harness.mjs'

const server = await start()
const { call, ok, account, db } = server
const born = { year: 1990, month: 5 }
const signIn = (token, more = {}) => call('POST', '/v1/sessions', { body: { id_token: token, born, ...more } })
const now = () => Math.floor(Date.now() / 1000)

test('signing in makes an account once, and keeps only a hash of the session', async () => {
  const sub = hex(8)
  const first = await ok('POST', '/v1/sessions', { body: { id_token: idToken(sub), born } })
  assert.match(first.token, /^[0-9a-f]{64}$/)
  assert.match(first.account_id, /^[0-9a-f]{32}$/)
  assert.ok(first.expires_at > Date.now() + 89 * 86400_000)
  // Again, without a birth date: the account is there.
  const again = await ok('POST', '/v1/sessions', { body: { id_token: idToken(sub) } })
  assert.equal(again.account_id, first.account_id)
  assert.notEqual(again.token, first.token)

  const rows = (await db.prepare('SELECT token_hash FROM sessions WHERE account_id = ?').bind(first.account_id).all()).results
  assert.deepEqual(rows.map((r) => r.token_hash).sort(), [sha256(first.token), sha256(again.token)].sort())
  const stored = JSON.stringify((await db.prepare('SELECT * FROM accounts WHERE id = ?').bind(first.account_id).first()))
  assert.ok(stored.includes(sub))
  assert.ok(!stored.includes('example.invalid'), 'the email address is not stored')
})

test('a new account needs a birth date, and under 13 gets none', async () => {
  const sub = hex(8)
  const asked = await call('POST', '/v1/sessions', { body: { id_token: idToken(sub) } })
  assert.deepEqual([asked.status, asked.code], [409, 'birth_date_needed'])
  const child = await signIn(idToken(sub), { born: { year: new Date().getUTCFullYear() - 12, month: 1 } })
  assert.deepEqual([child.status, child.code], [403, 'too_young'])
  // The month of the 13th birthday is not yet enough: the day is not known.
  const today = new Date()
  const almost = await signIn(idToken(sub), { born: { year: today.getUTCFullYear() - 13, month: today.getUTCMonth() + 1 } })
  assert.equal(almost.code, 'too_young')
  assert.equal(await db.prepare('SELECT count(*) AS n FROM accounts WHERE google_sub = ?').bind(sub).first('n'), 0)
  for (const born of [{ year: 1800, month: 1 }, { year: 2000, month: 13 }, { year: today.getUTCFullYear() + 1, month: 1 }]) {
    assert.equal((await signIn(idToken(sub), { born })).code, 'bad_request')
  }
})

test('under 18 is remembered as the month it ends, not as a birth date', async () => {
  const year = new Date().getUTCFullYear() - 15
  const young = await account({ born: { year, month: 3 } })
  assert.equal((await ok('GET', '/v1/me', { token: young.token })).adult, false)
  const row = await db.prepare('SELECT * FROM accounts WHERE id = ?').bind(young.id).first()
  assert.equal(row.adult_month, (year + 18) * 12 + 3)
  const grown = await account()
  assert.equal((await ok('GET', '/v1/me', { token: grown.token })).adult, true)
})

test('a token that is forged, expired, for someone else or garbled is refused', async () => {
  const sub = hex(8)
  const good = idToken(sub)
  const [header, , signature] = good.split('.')
  const other = Buffer.from(JSON.stringify({ iss: 'https://accounts.google.com', aud: CLIENT, sub: 'somebody-else', iat: now(), exp: now() + 3600 })).toString('base64url')
  const bad = {
    'signed by another key with the same id': idToken(sub, {}, { key: makeKey() }),
    'signed by a key Google does not have': idToken(sub, {}, { key: makeKey('unknown') }),
    'another account put into a signed token': `${header}.${other}.${signature}`,
    'no signature': `${Buffer.from('{"alg":"none","kid":"test-key"}').toString('base64url')}.${other}.`,
    'another algorithm named': idToken(sub, {}, { header: { alg: 'HS256' } }),
    expired: idToken(sub, { iat: now() - 7200, exp: now() - 3600 }),
    'from the future': idToken(sub, { iat: now() + 3600, exp: now() + 7200 }),
    'for another app': idToken(sub, { aud: 'someone-else.apps.googleusercontent.com' }),
    'from another issuer': idToken(sub, { iss: 'https://accounts.example.com' }),
    'no account in it': idToken(sub, { sub: '' }),
    'not a token': 'hello',
    'not base64': 'a.b.c',
  }
  for (const [what, token] of Object.entries(bad)) {
    const answer = await signIn(token)
    assert.deepEqual([answer.status, answer.code], [401, 'bad_token'], what)
  }
  assert.equal(await db.prepare('SELECT count(*) AS n FROM accounts WHERE google_sub IN (?, ?)').bind(sub, 'somebody-else').first('n'), 0)
  assert.equal((await signIn(good)).status, 200)
  assert.equal((await signIn(idToken(hex(8), { iss: 'accounts.google.com' }))).status, 200)
})

test("Google's keys are fetched once and kept", async () => {
  await account()
  await account()
  // Once at first, and at most once more for the unknown key id above.
  assert.ok(server.fetched.length <= 2, server.fetched.join())
})

test('signing out ends one session, or all of them', async () => {
  const person = await account()
  const second = (await ok('POST', '/v1/sessions', { body: { id_token: idToken(person.sub) } })).token
  const third = (await ok('POST', '/v1/sessions', { body: { id_token: idToken(person.sub) } })).token
  const me = async (token) => (await call('GET', '/v1/me', { token })).status

  await ok('DELETE', '/v1/sessions/current', { token: person.token })
  assert.deepEqual([await me(person.token), await me(second), await me(third)], [401, 200, 200])
  await ok('DELETE', '/v1/sessions', { token: second })
  assert.deepEqual([await me(second), await me(third)], [401, 401])
})

test('a session that has ended, or never was, is signed out', async () => {
  const person = await account()
  await db.prepare('UPDATE sessions SET expires_at = ? WHERE account_id = ?').bind(Date.now() - 1000, person.id).run()
  for (const token of [person.token, hex(32), undefined]) {
    const answer = await call('GET', '/v1/me', { token })
    assert.deepEqual([answer.status, answer.code], [401, 'signed_out'])
  }
  // Also where no account is needed: the phone should learn that its session ended.
  assert.equal((await call('GET', '/v1/plans', { token: person.token })).code, 'signed_out')
})

test('no client ids set means no sign-in', async () => {
  const closed = await start({ clients: '' })
  const answer = await closed.call('POST', '/v1/sessions', { body: { id_token: idToken(hex(8)), born } })
  assert.equal(answer.code, 'bad_token')
})

test('errors are one shape, and unknown addresses and large bodies are refused', async () => {
  const missing = await call('GET', '/v1/nothing')
  assert.deepEqual([missing.status, Object.keys(missing.json), Object.keys(missing.json.error)], [404, ['error'], ['code', 'message']])
  assert.equal((await call('GET', '/')).code, 'not_found')
  assert.equal((await call('POST', '/v1/sessions', { raw: '{not json' })).code, 'bad_request')
  const large = await call('POST', '/v1/sessions', { raw: JSON.stringify({ id_token: 'x'.repeat(20_000) }) })
  assert.deepEqual([large.status, large.code], [413, 'too_large'])
  // Sent in pieces, without saying how long it is.
  const streamed = await server.mf.dispatchFetch('http://brawno.test/v1/sessions', {
    method: 'POST',
    duplex: 'half',
    body: new ReadableStream({
      start(c) {
        for (let i = 0; i < 20; i++) c.enqueue(new TextEncoder().encode('x'.repeat(1000)))
        c.close()
      },
    }),
  })
  assert.equal(streamed.status, 413)
})

test('logs hold no token and nothing about a person', async () => {
  const person = await account({ name: 'Nobody Logged' })
  const id = idToken(person.sub)
  await call('POST', '/v1/sessions', { body: { id_token: id } })
  await db.prepare('ALTER TABLE accounts RENAME COLUMN name TO moved').run()
  const broken = await call('GET', '/v1/me', { token: person.token })
  await db.prepare('ALTER TABLE accounts RENAME COLUMN moved TO name').run()
  assert.deepEqual([broken.status, broken.code], [500, 'internal'])
  assert.ok(!broken.json.error.message.includes('column'), 'nothing of the database in the answer')
  await new Promise((r) => setTimeout(r, 200))
  const log = server.logs.join('')
  assert.match(log, /GET me/)
  for (const secret of [person.token, id, person.sub, 'Nobody Logged']) assert.ok(!log.includes(secret))
})
