import assert from 'node:assert/strict'
import { test } from 'node:test'
import { hex, planFile, start } from './harness.mjs'

// The rate limiter counts in minutes of the clock: a test that crosses into the next one starts
// again from nothing. So near the end of a minute, wait for the next.
const sameMinute = async () => {
  const left = 60_000 - (Date.now() % 60_000)
  if (left < 5000) await new Promise((done) => setTimeout(done, left + 50))
}

test('an address is limited, sign-in more tightly', async () => {
  const { call } = await start({ limits: { address: 8, signIn: 2 } })
  await sameMinute()
  const from = (ip) => ({ headers: { 'CF-Connecting-IP': ip } })
  const codes = []
  for (let i = 0; i < 3; i++) codes.push((await call('POST', '/v1/nonces', from('192.0.2.1'))).status)
  assert.deepEqual(codes, [200, 200, 429])
  assert.equal((await call('POST', '/v1/sessions', { ...from('192.0.2.1'), body: { id_token: 'a.b.c' } })).code, 'rate_limited')
  assert.equal((await call('POST', '/v1/nonces', from('192.0.2.2'))).status, 200)
  let last
  for (let i = 0; i < 9; i++) last = await call('GET', '/v1/plans', from('192.0.2.3'))
  assert.deepEqual([last.status, last.code], [429, 'rate_limited'])
})

test('text search has a limit of its own', async () => {
  const { call } = await start({ limits: { search: 2 } })
  await sameMinute()
  const statuses = []
  for (let i = 0; i < 3; i++) statuses.push((await call('GET', '/v1/plans?q=legs')).status)
  assert.deepEqual(statuses, [200, 200, 429])
  assert.equal((await call('GET', '/v1/plans')).status, 200)
})

test('the writes of an account are limited, wherever they come from', async () => {
  const { call, account } = await start({ limits: { account: 3 } })
  await sameMinute()
  const person = await account()
  const statuses = []
  for (let i = 0; i < 5; i++) {
    statuses.push((await call('PUT', '/v1/me/profile', { token: person.token, headers: { 'CF-Connecting-IP': `192.0.2.${i}` }, body: { name: 'A' } })).status)
  }
  assert.deepEqual(statuses, [200, 200, 200, 429, 429])
})

test('an IPv6 network of 64 bits shares one limit', async () => {
  const { call } = await start({ limits: { signIn: 2 } })
  await sameMinute()
  const ask = async (ip) => (await call('POST', '/v1/nonces', { headers: { 'CF-Connecting-IP': ip } })).status
  assert.deepEqual([await ask('2001:db8:1:2::1'), await ask('2001:db8:1:2:ffff:ffff:ffff:ffff'), await ask('2001:0DB8:0001:0002::7')], [200, 200, 429])
  assert.equal(await ask('2001:db8:1:3::1'), 200)
  assert.deepEqual([await ask('::ffff:192.0.2.1'), await ask('::ffff:192.0.2.1'), await ask('::ffff:192.0.2.2')], [200, 200, 200])
})

test('an account writes so often a day, signing in included', async () => {
  const { call, account, signIn, db } = await start()
  const person = await account()
  const today = Math.floor(Date.now() / 86400_000)
  const set = (day, n) => db.prepare('UPDATE accounts SET write_day = ?, writes_today = ? WHERE id = ?').bind(day, n, person.id).run()
  const write = async () => (await call('PUT', '/v1/me/profile', { token: person.token, body: { name: 'A' } })).status
  await set(today, 199)
  assert.deepEqual([await write(), await write()], [200, 429])
  assert.equal((await signIn(person.sub)).status, 429)
  // Reading, signing out and leaving stay possible.
  assert.equal((await call('GET', '/v1/me', { token: person.token })).status, 200)
  await set(today - 1, 200)
  assert.equal(await write(), 200)
  assert.equal(await db.prepare('SELECT writes_today AS n FROM accounts WHERE id = ?').bind(person.id).first('n'), 1)
  await set(today, 200)
  assert.equal((await call('DELETE', '/v1/me', { token: person.token })).status, 204)
})

const followable = async (db, account, n) => {
  const people = []
  for (let i = 0; i < n; i++) people.push(await account({ name: `P${i}`, handle: `h${hex(6)}` }))
  return people
}

test('2,000 follows and blocks at most, also when asked at once', async () => {
  const { call, ok, account, db } = await start()
  const me = await account()
  const others = await followable(db, account, 5)
  for (const [path, table, column] of [['follows', 'follows', 'following'], ['blocks', 'blocks', 'blocking']]) {
    await db.prepare(`UPDATE accounts SET ${column} = 1999 WHERE id = ?`).bind(me.id).run()
    const answers = await Promise.all(others.map((o) => call('PUT', `/v1/${path}/${o.id}`, { token: me.token })))
    assert.deepEqual(answers.map((a) => a.status).sort(), [204, 409, 409, 409, 409], path)
    assert.equal(answers.find((a) => a.status === 409).code, 'too_many')
    assert.equal(await db.prepare(`SELECT count(*) AS n FROM ${table} WHERE account_id = ?`).bind(me.id).first('n'), 1)
    // What is already there can be asked for again.
    const there = others[answers.findIndex((a) => a.status === 204)]
    await ok('PUT', `/v1/${path}/${there.id}`, { token: me.token })
    await ok('DELETE', `/v1/${path}/${there.id}`, { token: me.token })
    assert.equal(await db.prepare(`SELECT ${column} AS n FROM accounts WHERE id = ?`).bind(me.id).first('n'), 1999)
  }
})

test('the counts of follows and blocks stay right however rows go', async () => {
  const { ok, account, db } = await start()
  const [me, a, b] = await followable(db, account, 3)
  const counts = async (who) => db.prepare('SELECT following, blocking FROM accounts WHERE id = ?').bind(who.id).first()
  await ok('PUT', `/v1/follows/${a.id}`, { token: me.token })
  await ok('PUT', `/v1/follows/${b.id}`, { token: me.token })
  await ok('PUT', `/v1/follows/${me.id}`, { token: b.token })
  await ok('DELETE', '/v1/me', { token: a.token })
  assert.deepEqual(await counts(me), { following: 1, blocking: 0 })
  await ok('PUT', `/v1/blocks/${me.id}`, { token: b.token })
  assert.deepEqual([await counts(me), await counts(b)], [{ following: 0, blocking: 0 }, { following: 0, blocking: 1 }])
  await ok('DELETE', '/v1/me', { token: me.token })
  assert.deepEqual(await counts(b), { following: 0, blocking: 0 })
})

test('50 plans at most, and 3 waiting, also when asked at once', async () => {
  const { call, account, db } = await start()
  const publishAtOnce = async (person) => {
    const answers = await Promise.all([1, 2, 3, 4, 5].map(() => call('PUT', `/v1/plans/${hex()}`, { token: person.token, body: planFile() })))
    return answers.map((a) => (a.status === 200 ? 'ok' : a.code)).sort()
  }
  const fresh = await account({ name: 'New' })
  assert.deepEqual(await publishAtOnce(fresh), ['ok', 'ok', 'ok', 'too_many', 'too_many'])

  const prolific = await account({ name: 'Trusted' })
  await db.prepare('UPDATE accounts SET trusted = 1 WHERE id = ?').bind(prolific.id).run()
  await db.prepare(`WITH RECURSIVE i(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM i WHERE x < 47)
    INSERT INTO plans (n, id, owner_id, status, title, about, place, days, file, created_at, updated_at)
    SELECT x + 1, printf('%032x', x), ?, 'listed', 'Old', '', 'gym', 1, '{}', 0, 0 FROM i`).bind(prolific.id).run()
  assert.deepEqual(await publishAtOnce(prolific), ['ok', 'ok', 'too_many', 'too_many', 'too_many'])
  // A full account can still change what it has.
  const changed = await call('PUT', `/v1/plans/${'0'.repeat(32)}`, { token: prolific.token, body: planFile({ title: 'Newer' }) })
  assert.equal(changed.status, 200, JSON.stringify(changed.json))
})

test('20 reports a day at most, also when asked at once', async () => {
  const { call, account, db } = await start()
  const me = await account()
  const others = await followable(db, account, 4)
  await db.prepare(`WITH RECURSIVE i(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM i WHERE x < 17)
    INSERT INTO accounts (id, adult_month, created_at, updated_at) SELECT printf('%032x', x), 0, 0, 0 FROM i`).run()
  await db.prepare(`INSERT INTO reports (reporter_id, account_id, reason, note, version, created_at)
    SELECT ?1, id, 'spam', '', 0, ?2 FROM accounts WHERE created_at = 0`).bind(me.id, Date.now()).run()
  const report = (other) => call('POST', '/v1/reports', { token: me.token, body: { about: 'profile', id: other.id, reason: 'spam' } })
  const answers = await Promise.all(others.map(report))
  assert.deepEqual(answers.map((a) => a.status).sort(), [204, 204, 409, 409])
})

test('deleting an account and starting again does not give new writes for the day', async () => {
  const { call, ok, account, signIn, daily, db } = await start()
  const person = await account()
  const today = Math.floor(Date.now() / 86400_000)
  await db.prepare('UPDATE accounts SET write_day = ?, writes_today = 200 WHERE id = ?').bind(today, person.id).run()
  await ok('DELETE', '/v1/me', { token: person.token })
  await daily()
  const born = { year: 1990, month: 5 }
  assert.equal((await signIn(person.sub, { born })).status, 429)
  // The next day it is forgotten, and nothing is kept of it.
  await db.prepare('UPDATE spent_writes SET day = ?').bind(today - 1).run()
  await db.prepare('UPDATE accounts SET write_day = ?').bind(today - 1).run()
  await daily()
  assert.equal(await db.prepare('SELECT count(*) AS n FROM spent_writes').first('n'), 0)
  const back = await signIn(person.sub, { born })
  assert.equal(back.status, 200)
  assert.equal((await call('PUT', '/v1/me/profile', { token: back.json.token, body: { name: 'A' } })).status, 200)
})
