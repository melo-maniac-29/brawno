// Messages through Google: whose phones are kept, who is told what, and that nothing else changes.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { change, coachServer, week } from './coach_harness.mjs'
import { DAY, HOUR, hex, routine } from './meet_harness.mjs'
import { account as serviceAccount, fcmStandIn, pushServer } from './push_harness.mjs'

test('a phone’s address is kept, five at most for each account, and can be taken back', async () => {
  const { register, stored, call, person, address, db } = await pushServer()
  const anu = await person()
  await register(anu)
  assert.deepEqual((await stored()).map((r) => [r.account_id, r.kinds]), [[anu.id, 'asked,answered,changed,cancelled,started,trainer']])
  // Another account on the same phone takes the address over.
  const vishnu = await person()
  await register(vishnu, anu.fid)
  assert.deepEqual((await stored()).map((r) => r.account_id), [vishnu.id])
  // Older ones make room for the newest.
  for (let i = 0; i < 7; i++) {
    await db.prepare('UPDATE push_tokens SET seen_day = seen_day - 1 WHERE account_id = ?').bind(vishnu.id).run()
    await register(vishnu)
  }
  const rows = await stored()
  assert.equal(rows.length, 5)
  assert.ok(rows.some((r) => r.token === vishnu.fid))
  await call('DELETE', `/v1/me/push/${vishnu.fid}`, { token: vishnu.token })
  assert.equal((await stored()).length, 4)
  // Not another's.
  await call('DELETE', `/v1/me/push/${(await stored())[0].token}`, { token: anu.token })
  assert.equal((await stored()).length, 4)
  for (const bad of ['short', `${'a'.repeat(513)}`, 'with%20space_in_the_address']) {
    assert.equal((await call('PUT', `/v1/me/push/${bad}`, { token: anu.token, body: {} })).status, 400, bad)
  }
  assert.equal((await call('PUT', `/v1/me/push/${address()}`, { token: anu.token, body: { kinds: ['news'] } })).status, 400)
  assert.equal((await call('PUT', `/v1/me/push/${address()}`, { body: {} })).status, 401)
})

test('under 18 nothing is kept', async () => {
  const { register, stored, account } = await pushServer()
  // No name: under 18 no profile is kept.
  await register(await account({ born: { year: new Date().getFullYear() - 15, month: 1 } }))
  assert.deepEqual(await stored(), [])
})

test('signing out, out everywhere, deleting the account and 60 quiet days take the address away', async () => {
  const { register, stored, ok, person, signIn, db, daily } = await pushServer()
  const sub = hex(8)
  const anu = await person('Anu', { sub })
  await register(anu)
  const other = { ...anu, token: (await signIn(sub)).json.token }
  const second = await register(other)
  await ok('DELETE', '/v1/sessions/current', { token: anu.token })
  assert.deepEqual((await stored()).map((r) => r.token), [second], 'signing out takes that phone’s')
  await ok('DELETE', '/v1/sessions', { token: other.token })
  assert.deepEqual(await stored(), [])

  const vishnu = await person('Vishnu')
  await register(vishnu)
  await ok('DELETE', '/v1/me', { token: vishnu.token })
  assert.deepEqual(await stored(), [])

  const tomas = await person('Tomas')
  await register(tomas)
  await db.prepare('UPDATE push_tokens SET seen_day = seen_day - 60').run()
  await daily()
  assert.equal((await stored()).length, 1, '60 days are still fine')
  await db.prepare('UPDATE push_tokens SET seen_day = seen_day - 1').run()
  await daily()
  assert.deepEqual(await stored(), [])
})

test('without the key the service works as before, keeps no address and sends nothing', async () => {
  const { register, stored, make, person, follow, fetched } = await pushServer({ secret: false })
  const [host, guest] = [await person(), await person()]
  await follow(host, guest)
  await register(guest)
  await make(host, { people: [guest.id] })
  await new Promise((done) => setTimeout(done, 300))
  assert.deepEqual(await stored(), [])
  assert.deepEqual(fetched.filter((url) => !url.endsWith('/certs')), [])
})

test('asked, answered, changed and cancelled: each to who it concerns, holding only a kind', async () => {
  const { phones, make, answer, arrived, got, ok, google, logs } = await pushServer()
  const [host, guest] = await phones()
  const id = hex()
  await make(host, { id, people: [guest.id] })
  const [asked] = await arrived()
  assert.deepEqual(asked, { fid: guest.fid, data: { kind: 'asked' }, android: { priority: 'HIGH', ttl: '86400s' } })

  assert.equal((await answer(guest, id, { answer: 'yes', version: 1 })).status, 200)
  assert.deepEqual(await got(host, guest), [[0, 'answered']])
  await make(host, { id, version: 1, starts: [[Date.now() + DAY, 0]] })
  assert.deepEqual(await got(host, guest), [[1, 'changed']])
  await make(host, { id, version: 2, plan: routine({ title: 'Pull together' }) })
  assert.deepEqual(await got(host, guest), [[1, 'changed']])
  // Nothing about it differs: nothing to tell.
  await make(host, { id, version: 2, plan: routine({ title: 'Pull together' }) })
  assert.deepEqual(await got(host, guest), [])
  await ok('DELETE', `/v1/meets/${id}`, { token: host.token })
  assert.deepEqual(await got(host, guest), [[1, 'cancelled']])
  assert.equal(google.tokens, 1, 'one token for all of them')
  const said = logs.join('\n')
  for (const secret of [guest.fid, host.fid, 'access-1', JSON.parse(serviceAccount).private_key.slice(40, 80)]) {
    assert.ok(!said.includes(secret), 'nothing of a phone or of the key is logged')
  }
})

test('one date skipped tells the host, one date taken out tells who was coming', async () => {
  const { phones, make, answer, got, ok } = await pushServer()
  const [host, guest] = await phones()
  const [first, second] = [Date.now() + DAY, Date.now() + 8 * DAY]
  const meet = await make(host, { people: [guest.id], every: true, starts: [[first, 0], [second, 0]] })
  await got(host, guest)
  await answer(guest, meet.id, { answer: 'no', version: 1, start: first })
  assert.deepEqual(await got(host, guest), [[0, 'answered']])
  await answer(guest, meet.id, { answer: 'no', version: 1, start: first })
  assert.deepEqual(await got(host, guest), [], 'skipped already')
  await ok('DELETE', `/v1/meets/${meet.id}?start=${first}`, { token: host.token })
  assert.deepEqual(await got(host, guest), [], 'they were not coming')
  await ok('DELETE', `/v1/meets/${meet.id}?start=${second}`, { token: host.token })
  assert.deepEqual(await got(host, guest), [[1, 'cancelled']])
})

test('one date moved alone tells who comes, and not who said no', async () => {
  const { phones, make, answer, got } = await pushServer()
  const [host, guest] = await phones()
  const [first, second, last] = [1, 8, 15].map((d) => [Date.now() + d * DAY, 0])
  const [to, later] = [1, 2].map((h) => [second[0] + h * HOUR, 0])
  const meet = await make(host, { people: [guest.id], every: true, starts: [first, second, last] })
  await answer(guest, meet.id, { answer: 'yes', version: 1 })
  await got(host, guest)
  const change = { id: meet.id, every: true, version: 1 }
  await make(host, { ...change, starts: [first, to, last], plan_version: 1, moving: second[0] })
  assert.deepEqual(await got(host, guest), [[1, 'changed']])
  await answer(guest, meet.id, { answer: 'no', version: 1 })
  await got(host, guest)
  await make(host, { ...change, starts: [first, later, last], plan_version: 2, moving: to[0] })
  assert.deepEqual(await got(host, guest), [])
})

test('a request sent again, and an answer that says the same, tell nobody twice', async () => {
  const { phones, ask, answer, got, ok } = await pushServer()
  const [host, guest] = await phones()
  const [id, writeId, again] = [hex(), hex(), hex()]
  const body = { id, people: [guest.id] }
  await ask(host, body, { writeId })
  await ask(host, body, { writeId })
  await ask(host, body)
  assert.deepEqual(await got(host, guest), [[1, 'asked']])
  await answer(guest, id, { answer: 'no', version: 1 }, again)
  await answer(guest, id, { answer: 'no', version: 1 }, again)
  await answer(guest, id, { answer: 'no', version: 1 })
  assert.deepEqual(await got(host, guest), [[0, 'answered']])
  await ok('DELETE', `/v1/meets/${id}`, { token: host.token })
  assert.deepEqual(await got(host, guest), [], 'who said no is not told of the end')
})

test('nobody who blocked, stopped following or was taken out gets anything', async () => {
  const { phones, make, got, ok, person, follow, register } = await pushServer()
  const [host, guest] = await phones()
  const [blocks, leaves, out] = [guest, await person(), await person()]
  for (const one of [leaves, out]) {
    await follow(host, one)
    await register(one)
  }
  const meet = await make(host, { people: [blocks.id, leaves.id, out.id] })
  await got()
  await ok('PUT', `/v1/blocks/${host.id}`, { token: blocks.token })
  await ok('DELETE', `/v1/follows/${host.id}`, { token: leaves.token })
  await make(host, { id: meet.id, version: 1, remove: [out.id] })
  await make(host, { id: meet.id, version: 1, starts: [[Date.now() + DAY, 0]] })
  await ok('DELETE', `/v1/meets/${meet.id}`, { token: host.token })
  assert.deepEqual(await got(host, blocks, leaves, out), [])
})

test('starting tells the host and who said they come, once', async () => {
  const { phones, make, answer, start, got, person, follow, register, ok } = await pushServer()
  const [host, guest] = await phones()
  const [quiet, third] = [await person(), await person()]
  for (const one of [quiet, third]) {
    await follow(host, one)
    await register(one)
  }
  const at = Date.now() + HOUR
  const meet = await make(host, { starts: [[at, 0]], people: [guest.id, quiet.id, third.id] })
  for (const one of [guest, third]) await answer(one, meet.id, { answer: 'yes', version: 1 })
  // Blocked between two guests: the one does not hear of the other.
  await ok('PUT', `/v1/blocks/${guest.id}`, { token: third.token })
  await got()
  assert.equal((await start(guest, meet.id, at)).status, 200)
  assert.deepEqual(await got(host, guest, quiet, third), [[0, 'started']])
  assert.equal((await start(host, meet.id, at)).status, 200)
  assert.deepEqual(await got(host, guest, quiet, third), [], 'joining says nothing')
})

test('each kind can be switched off', async () => {
  const { phones, make, register, got, ok } = await pushServer()
  const [host, guest] = await phones()
  await register(guest, guest.fid, { kinds: ['cancelled'] })
  const meet = await make(host, { people: [guest.id] })
  await ok('DELETE', `/v1/meets/${meet.id}`, { token: host.token })
  assert.deepEqual(await got(host, guest), [[1, 'cancelled']])
})

test('one person gets 20 a day and no more', async () => {
  const { phones, make, got, db } = await pushServer()
  const [host, guest] = await phones()
  await db.prepare('UPDATE accounts SET push_day = ?, push_today = 19 WHERE id = ?').bind(Math.floor(Date.now() / DAY), guest.id).run()
  await make(host, { people: [guest.id] })
  await make(host, { people: [guest.id] })
  assert.deepEqual(await got(host, guest), [[1, 'asked']])
})

test('an address Google no longer knows is forgotten, and a Google that is down breaks nothing', async () => {
  const { phones, make, got, stored, google, register } = await pushServer()
  const [host, guest] = await phones()
  google.down = 500
  await make(host, { people: [guest.id] })
  assert.deepEqual(await got(host, guest), [])
  google.down = 0
  google.gone.add(guest.fid)
  await register(host, host.fid)
  await make(host, { people: [guest.id] })
  await got()
  assert.deepEqual((await stored()).map((r) => r.account_id), [host.id])
})

test('a trainer’s changes to the plan tell the client once in ten minutes', async () => {
  const fcm = fcmStandIn()
  const server = await coachServer({ outbound: fcm.outbound, vars: { FCM_SERVICE_ACCOUNT: serviceAccount } })
  const { person, follow, pair, plan, ok, fetched, db } = server
  const [trainer, client] = [await person(), await person()]
  await follow(trainer, client)
  await ok('PUT', `/v1/me/push/fid_of_the_client_0001`, { token: client.token, body: {} })
  await pair({}, trainer, client)
  const edit = () => plan(trainer, client, [change('week', week())])
  const settle = async () => {
    let before = -1
    while (before !== fetched.length) {
      before = fetched.length
      await new Promise((done) => setTimeout(done, 250))
    }
    return fcm.sent.splice(0).map((m) => m.data)
  }
  await settle()
  await edit()
  await edit()
  assert.deepEqual(await settle(), [{ kind: 'trainer' }])
  await db.prepare('UPDATE coaching SET told_ms = told_ms - 600000').run()
  await edit()
  assert.deepEqual(await settle(), [{ kind: 'trainer' }])
})

test('the most one request can send stays under the free plan’s outside requests', async () => {
  const { make, arrived, person, follow, register } = await pushServer()
  const host = await person()
  const guests = []
  for (let i = 0; i < 7; i++) {
    const one = await person()
    await follow(host, one)
    for (let phone = 0; phone < 6; phone++) await register(one)
    guests.push(one)
  }
  await make(host, { people: guests.map((g) => g.id) })
  // Five phones each, the sixth having made the first one go: 35 and one for the token.
  assert.equal((await arrived()).length, 35)
})
