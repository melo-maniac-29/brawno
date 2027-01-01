import assert from 'node:assert/strict'
import { test } from 'node:test'
import { CLIENT, hex, idToken, makeKey, sha256, start } from './harness.mjs'

const server = await start()
const { call, ok, account, signIn, db } = server
const born = { year: 1990, month: 5 }
const now = () => Math.floor(Date.now() / 1000)
const count = async (sql, ...values) => db.prepare(sql).bind(...values).first('n')
const accountsOf = (sub) => count("SELECT count(*) AS n FROM sign_ins WHERE provider = 'google' AND subject = ?", sub)
const childsYear = () => new Date().getUTCFullYear() - 14
const teenYear = () => new Date().getUTCFullYear() - 17

test('signing in makes an account once, and keeps only a hash of the session', async () => {
  const sub = hex(8)
  const first = (await signIn(sub, { born })).json
  assert.match(first.token, /^[0-9a-f]{64}$/)
  assert.match(first.account_id, /^[0-9a-f]{32}$/)
  assert.ok(first.expires_at > Date.now() + 89 * 86400_000)
  // Again, without a birth date: the account is there.
  const again = (await signIn(sub)).json
  assert.equal(again.account_id, first.account_id)
  assert.notEqual(again.token, first.token)

  const rows = (await db.prepare('SELECT token_hash FROM sessions WHERE account_id = ?').bind(first.account_id).all()).results
  assert.deepEqual(rows.map((r) => r.token_hash).sort(), [sha256(first.token), sha256(again.token)].sort())
  const stored = JSON.stringify([
    await db.prepare('SELECT * FROM accounts WHERE id = ?').bind(first.account_id).first(),
    await db.prepare('SELECT * FROM sign_ins WHERE account_id = ?').bind(first.account_id).first(),
  ])
  assert.ok(stored.includes(sub))
  assert.ok(!stored.includes('example.invalid'), 'the email address is not stored')
})

test('a sign-in token works once, with a nonce this service made a short while ago', async () => {
  const sub = hex(8)
  const nonce = (await ok('POST', '/v1/nonces')).nonce
  const token = idToken(sub, { nonce })
  const send = (id_token, more = {}) => call('POST', '/v1/sessions', { body: { id_token, ...more } })
  // Asking for the birth date does not use it up.
  assert.equal((await send(token)).code, 'birth_date_needed')
  assert.equal((await send(token, { born })).status, 200)
  assert.equal((await send(token)).code, 'bad_token')
  assert.equal((await send(idToken(sub, { nonce }))).code, 'bad_token')
  const [expires, random, mac] = nonce.split('.')
  for (const [what, other] of [
    ['none', undefined],
    ['made up', `${expires}.${random}.${hex(32)}`],
    ['its time changed', `${Number(expires) + 60}.${random}.${mac}`],
    ['from another service', (await (await start({ serviceKey: hex(32) })).ok('POST', '/v1/nonces')).nonce],
  ]) {
    assert.equal((await send(idToken(sub, { nonce: other }))).code, 'bad_token', what)
  }
  assert.ok(Number(expires) <= now() + 600 && Number(expires) > now() + 500)
})

test('a new account needs a birth date, and under 16 gets none', async () => {
  const sub = hex(8)
  const asked = await signIn(sub)
  assert.deepEqual([asked.status, asked.code], [409, 'birth_date_needed'])
  const today = new Date()
  for (const bad of [{ year: 1800, month: 1 }, { year: 2000, month: 13 }, { year: today.getUTCFullYear() + 1, month: 1 }]) {
    assert.equal((await signIn(sub, { born: bad })).code, 'bad_request')
  }
  // The month of the 16th birthday is not yet enough: the day is not known.
  const almost = await signIn(sub, { born: { year: today.getUTCFullYear() - 16, month: today.getUTCMonth() + 1 } })
  assert.deepEqual([almost.status, almost.code], [403, 'too_young'])
  assert.equal(await accountsOf(sub), 0)
  await db.prepare('DELETE FROM barred').run()
})

test('a refusal under 16 is remembered for 30 days, so no other date gets in', async () => {
  const sub = hex(8)
  assert.equal((await signIn(sub, { born: { year: childsYear(), month: 1 } })).code, 'too_young')
  assert.equal((await signIn(sub, { born })).code, 'too_young')
  assert.equal((await signIn(sub)).code, 'too_young')
  const rows = (await db.prepare('SELECT * FROM barred').all()).results
  assert.equal(rows.length, 1)
  assert.match(rows[0].key, /^[0-9a-f]{64}$/)
  assert.ok(![sha256(sub), sha256(`google:${sub}`)].includes(rows[0].key), 'the hash needs the secret')
  assert.equal(rows[0].reason, 'under_13')
  assert.ok(Math.abs(rows[0].until - (Date.now() + 30 * 86400_000)) < 60_000)
  // After that an honest mistake heals.
  await db.prepare('UPDATE barred SET until = ?').bind(Date.now() - 1).run()
  assert.equal((await signIn(sub, { born })).status, 200)
  await db.prepare('DELETE FROM barred').run()
})

test('deleting an account under 18 does not give a new age', async () => {
  const sub = hex(8)
  const first = await account({ sub, born: { year: teenYear(), month: 3 } })
  await ok('DELETE', '/v1/me', { token: first.token })
  const row = await db.prepare("SELECT * FROM barred WHERE reason = 'deleted_minor'").first()
  assert.equal(row.adult_month, (teenYear() + 18) * 12 + 3)
  assert.equal(row.until, Date.UTC(teenYear() + 18, 3, 1))
  assert.ok(!JSON.stringify(row).includes(sub) && !JSON.stringify(row).includes(first.id))
  // With an older date, or with none.
  for (const more of [{ born }, {}]) {
    const back = await signIn(sub, more)
    assert.equal(back.status, 200)
    assert.equal((await ok('GET', '/v1/me', { token: back.json.token })).adult, false)
    await ok('DELETE', '/v1/me', { token: back.json.token })
  }
  // An adult who deletes is not remembered at all.
  const grown = await account()
  await ok('DELETE', '/v1/me', { token: grown.token })
  assert.equal(await count('SELECT count(*) AS n FROM barred'), 1)
  await db.prepare('DELETE FROM barred').run()
})

test('under 18 is remembered as the month it ends, not as a birth date', async () => {
  const young = await account({ born: { year: teenYear(), month: 3 } })
  assert.equal((await ok('GET', '/v1/me', { token: young.token })).adult, false)
  const row = await db.prepare('SELECT * FROM accounts WHERE id = ?').bind(young.id).first()
  assert.equal(row.adult_month, (teenYear() + 18) * 12 + 3)
  const grown = await account()
  assert.equal((await ok('GET', '/v1/me', { token: grown.token })).adult, true)
})

test('a token that is forged, expired, for someone else or garbled is refused', async () => {
  const sub = hex(8)
  const nonce = (await ok('POST', '/v1/nonces')).nonce
  const token = (claims = {}, how) => idToken(sub, { nonce, ...claims }, how)
  const good = token()
  const [header, , signature] = good.split('.')
  const other = Buffer.from(JSON.stringify({ iss: 'https://accounts.google.com', aud: CLIENT, sub: 'somebody-else', nonce, iat: now(), exp: now() + 3600 })).toString('base64url')
  const bad = {
    'signed by another key with the same id': token({}, { key: makeKey() }),
    'signed by a key Google does not have': token({}, { key: makeKey('unknown') }),
    'another account put into a signed token': `${header}.${other}.${signature}`,
    'no signature': `${Buffer.from('{"alg":"none","kid":"test-key"}').toString('base64url')}.${other}.`,
    'another algorithm named': token({}, { header: { alg: 'HS256' } }),
    expired: token({ iat: now() - 7200, exp: now() - 3600 }),
    'from the future': token({ iat: now() + 3600, exp: now() + 7200 }),
    'for another app': token({ aud: 'someone-else.apps.googleusercontent.com' }),
    'from another issuer': token({ iss: 'https://accounts.example.com' }),
    'no account in it': token({ sub: '' }),
    'not a token': 'hello',
    'not base64': 'a.b.c',
  }
  const send = (id_token) => call('POST', '/v1/sessions', { body: { id_token, born } })
  for (const [what, forged] of Object.entries(bad)) {
    const answer = await send(forged)
    assert.deepEqual([answer.status, answer.code], [401, 'bad_token'], what)
  }
  assert.equal((await accountsOf(sub)) + (await accountsOf('somebody-else')), 0)
  assert.equal((await send(good)).status, 200)
  assert.equal((await signIn(hex(8), { born, claims: { iss: 'accounts.google.com' } })).status, 200)
})

test("Google's keys are fetched once and kept", async () => {
  await account()
  await account()
  // Once at first, and at most once more for the unknown key id above.
  assert.ok(server.fetched.length <= 2, server.fetched.join())
})

test('signing out ends one session, or all of them', async () => {
  const person = await account()
  const stranger = await account()
  const second = (await signIn(person.sub)).json.token
  const third = (await signIn(person.sub)).json.token
  const me = async (token) => (await call('GET', '/v1/me', { token })).status

  await ok('DELETE', '/v1/sessions/current', { token: person.token })
  assert.deepEqual([await me(person.token), await me(second), await me(third)], [401, 200, 200])
  await ok('DELETE', '/v1/sessions', { token: second })
  assert.deepEqual([await me(second), await me(third)], [401, 401])
  assert.equal(await me(stranger.token), 200, "another account's sessions stay")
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
  const answer = await closed.signIn(hex(8), { born })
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

test('logs hold no token and nothing about a person', { timeout: 60_000 }, async () => {
  const person = await account({ name: 'Nobody Logged' })
  const id = idToken(person.sub, { nonce: (await ok('POST', '/v1/nonces')).nonce })
  await call('POST', '/v1/sessions', { body: { id_token: id } })
  await db.prepare('ALTER TABLE accounts RENAME COLUMN name TO moved').run()
  const broken = await call('GET', '/v1/me', { token: person.token })
  await db.prepare('ALTER TABLE accounts RENAME COLUMN moved TO name').run()
  assert.deepEqual([broken.status, broken.code], [500, 'internal'])
  assert.ok(!broken.json.error.message.includes('column'), 'nothing of the database in the answer')
  // The Worker's words arrive on their own, some time after its answer.
  while (!server.logs.join('').includes('GET me')) await new Promise((r) => setTimeout(r, 5))
  const log = server.logs.join('')
  for (const secret of [person.token, id, person.sub, 'Nobody Logged']) assert.ok(!log.includes(secret))
})

test('a changed secret is taken up at the next sign-in, so that later bars are found', async () => {
  const sub = hex(8)
  const first = await account({ sub, born: { year: teenYear(), month: 3 } })
  const key = () => db.prepare('SELECT key FROM sign_ins WHERE account_id = ?').bind(first.id).first('key')
  const current = await key()
  // As written under the secret before.
  await db.prepare('UPDATE sign_ins SET key = ? WHERE account_id = ?').bind(hex(32), first.id).run()
  const again = (await signIn(sub)).json
  assert.equal(await key(), current)
  await ok('DELETE', '/v1/me', { token: again.token })
  assert.equal((await ok('GET', '/v1/me', { token: (await signIn(sub, { born })).json.token })).adult, false)
  await db.prepare('DELETE FROM barred').run()
})

test('a removal is not overwritten when the account deletes itself at the same moment', async () => {
  const sub = hex(8)
  const young = await account({ sub, born: { year: teenYear(), month: 3 } })
  // What the maintainer writes, as it lands while the account is still there.
  await db.prepare("INSERT INTO barred (key, reason) SELECT key, 'removed' FROM sign_ins WHERE account_id = ?").bind(young.id).run()
  await ok('DELETE', '/v1/me', { token: young.token })
  assert.equal((await signIn(sub, { born })).code, 'barred')
  await db.prepare('DELETE FROM barred').run()
})
