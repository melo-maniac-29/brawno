// Who may be coached, who may see and change what, and how it ends.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { change, coachServer, day, hex, tomorrow, week, workout } from './coach_harness.mjs'

const server = await coachServer()
const { ok, call, db, person, follow, invite, accept, pair, sync, synced, plan, training, logged, clients, stored } = server

const child = { born: { year: new Date().getUTCFullYear() - 15, month: 1 } }
const kept = async (client) => (await stored(client)) ?? { slots: [], workouts: [], weights: [], log: [] }

/** Every way a trainer reaches a client. */
const reaches = (who, client) => [
  call('GET', `/v1/clients/${client.id}/training`, { token: who.token }),
  call('GET', `/v1/clients/${client.id}/workouts`, { token: who.token }),
  call('PUT', `/v1/clients/${client.id}/plan`, { token: who.token, body: { changes: [change('week', week())] } }),
  call('DELETE', `/v1/clients/${client.id}`, { token: who.token }),
]

test('a code is shown with who it is from, works once, and only once accepted is anything shared', async () => {
  const [trainer, client, other] = [await person('Rahul'), await person(), await person()]
  const { code, expires_at } = await invite(trainer)
  assert.match(code, /^[2-9A-HJ-NP-Z]{10}$/)
  assert.ok(expires_at > Date.now() + 6 * 86400_000 && expires_at <= Date.now() + 7 * 86400_000)
  const seen = await ok('POST', '/v1/coach/preview', { token: client.token, body: { code: code.toLowerCase() } })
  assert.equal(seen.from.name, 'Rahul')
  assert.equal((await sync(client)).code, 'not_found', 'nothing is shared before accepting')

  const writeId = hex()
  const body = { code, from_ms: Date.now() - 3600_000 }
  const first = await ok('POST', '/v1/coach/accept', { token: client.token, body, writeId })
  assert.equal(first.trainer.person.id, trainer.id)
  assert.deepEqual(first.trainer.sharing, { history: false, weight: false, notes: false })
  assert.equal((await ok('POST', '/v1/coach/accept', { token: client.token, body, writeId })).trainer.relation, first.trainer.relation)
  assert.equal((await accept(other, code)).code, 'not_found', 'used up')
  assert.equal((await clients(trainer)).active, 1)
})

test('every code that does not work answers the same, and nobody can be their own trainer', async () => {
  const [trainer, client] = [await person(), await person()]
  const answers = []
  const own = (await invite(trainer)).code
  answers.push(await accept(trainer, own))
  const revoked = (await invite(trainer)).code
  await ok('DELETE', `/v1/coach/invites/${revoked}`, { token: trainer.token })
  answers.push(await accept(client, revoked))
  const old = (await invite(trainer)).code
  await db.prepare('UPDATE coach_invites SET expires_at = ? WHERE code = ?').bind(Date.now() - 1, old).run()
  answers.push(await accept(client, old))
  answers.push(await accept(client, 'AAAAAAAAAA'))
  const blocked = (await invite(trainer)).code
  await ok('PUT', `/v1/blocks/${trainer.id}`, { token: client.token })
  answers.push(await accept(client, blocked))
  answers.push(await call('POST', '/v1/coach/preview', { token: client.token, body: { code: blocked } }))
  for (const answer of answers) assert.deepEqual([answer.status, answer.json], [404, answers[3].json])
  assert.equal((await clients(trainer)).active, 0)
})

test('under 18 neither coaches nor is coached, and accepting needs a name', async () => {
  const [trainer, kid, nameless] = [await person(), await server.account(child), await server.account()]
  const { code } = await invite(trainer)
  assert.equal((await accept(kid, code)).code, 'adults_only')
  assert.equal((await call('POST', '/v1/coach/preview', { token: kid.token, body: { code } })).code, 'adults_only')
  assert.equal((await call('POST', '/v1/coach/invites', { token: kid.token, body: {} })).code, 'adults_only')
  assert.equal((await accept(nameless, code)).code, 'name_needed')
  assert.equal((await call('POST', '/v1/coach/invites', { token: nameless.token, body: {} })).code, 'name_needed')
  assert.equal((await accept(await person(), code)).status, 200, 'the code was not used up')
})

test('an invitation for a mutual follow is theirs alone, and its answer says nothing of them', async () => {
  const [trainer, friend, stranger, busy] = [await person(), await person(), await person(), await person()]
  assert.equal((await call('POST', '/v1/coach/invites', { token: trainer.token, body: { to: stranger.id } })).code, 'not_found')
  await ok('PUT', `/v1/follows/${stranger.id}`, { token: trainer.token })
  assert.equal((await call('POST', '/v1/coach/invites', { token: trainer.token, body: { to: stranger.id } })).code, 'not_found')

  await follow(trainer, friend)
  const made = await invite(trainer, { to: friend.id })
  assert.equal((await accept(stranger, made.code)).code, 'not_found')
  const mine = await ok('GET', '/v1/coach', { token: friend.token })
  assert.deepEqual(mine.invites.map((i) => [i.code, i.from.id]), [[made.code, trainer.id]])
  assert.deepEqual((await ok('GET', '/v1/coach/invites', { token: trainer.token })).map((i) => i.to), [friend.id])

  // Inviting one who has a trainer already looks the same as inviting anyone.
  await pair({}, undefined, busy)
  await follow(trainer, busy)
  assert.equal((await invite(trainer, { to: busy.id })).code.length, 10)

  // Declined by the one invited.
  await ok('DELETE', `/v1/coach/invites/${made.code}`, { token: friend.token })
  assert.equal((await accept(friend, made.code)).code, 'not_found')
})

test('only the two of them reach the training, each only in their own way', async () => {
  const { trainer, client } = await pair()
  const outsider = await person()
  const { client: theirs } = await pair({}, outsider)
  await synced(client, { changes: [change('week', week())], workouts: [workout()] })
  for (const answer of await Promise.all(reaches(outsider, client))) assert.deepEqual([answer.status, answer.code], [404, 'not_found'])
  // Nor does a trainer reach someone who is not a client, or the client their trainer.
  for (const answer of await Promise.all(reaches(client, trainer))) assert.equal(answer.code, 'not_found')
  for (const answer of await Promise.all(reaches(trainer, outsider))) assert.equal(answer.code, 'not_found')
  // The client cannot act as their own trainer.
  for (const answer of await Promise.all(reaches(client, client))) assert.ok(['forbidden', 'not_found'].includes(answer.code))
  assert.equal((await training(outsider, theirs)).slots.length, 0)
  assert.equal((await call('GET', `/v1/clients/${client.id}/training`)).code, 'signed_out')
})

test('a second trainer is refused until the first has ended', async () => {
  const { client } = await pair()
  const second = await person()
  const { code } = await invite(second)
  const refused = await accept(client, code)
  assert.equal(refused.code, 'too_many')
  await ok('POST', '/v1/coach/end', { token: client.token, body: {} })
  assert.equal((await accept(client, code)).status, 200)
})

test('ended by the client, reading stops at once, the store is emptied and the copy is erased unless kept', async () => {
  for (const keep of [false, true]) {
    const { trainer, client, relation } = await pair({ weight: true })
    await synced(client, { changes: [change('week', week())], workouts: [workout()], weights: [{ at_ms: Date.now(), grams: 70_000 }] })
    assert.equal((await kept(client)).workouts.length, 1)
    await ok('POST', '/v1/coach/end', { token: client.token, body: { keep } })
    for (const answer of await Promise.all(reaches(trainer, client))) assert.equal(answer.code, 'not_found')
    assert.equal((await sync(client)).code, 'not_found')
    const left = await kept(client)
    assert.deepEqual([left.slots, left.workouts, left.weights, left.log], [[], [], [], []])
    const list = await clients(trainer)
    assert.deepEqual([list.items, list.active, list.kept], [[], 0, keep ? [relation] : []])
    if (keep) {
      // Thought better of.
      assert.equal((await ok('GET', '/v1/coach', { token: client.token })).kept[0].person.id, trainer.id)
      await ok('DELETE', `/v1/coach/kept/${trainer.id}`, { token: client.token })
      assert.deepEqual((await clients(trainer)).kept, [])
    }
  }
})

test('ended by the trainer, the copy is erased', async () => {
  const { trainer, client } = await pair()
  await synced(client, { workouts: [workout()] })
  await ok('DELETE', `/v1/clients/${client.id}`, { token: trainer.token })
  assert.equal((await sync(client)).code, 'not_found')
  assert.deepEqual((await kept(client)).workouts, [])
  assert.deepEqual((await clients(trainer)).kept, [])
  assert.equal((await ok('GET', '/v1/coach', { token: client.token })).trainer, null)
})

test('blocking ends coaching, from either side, and leaves no copy', async () => {
  for (const from of ['client', 'trainer']) {
    const two = await pair()
    await synced(two.client, { workouts: [workout()] })
    const [blocker, other] = from === 'client' ? [two.client, two.trainer] : [two.trainer, two.client]
    await ok('PUT', `/v1/blocks/${other.id}`, { token: blocker.token })
    assert.equal((await sync(two.client)).code, 'not_found')
    assert.equal((await clients(two.trainer)).active, 0)
    assert.deepEqual((await kept(two.client)).workouts, [])
  }
  // A block also takes back what was let be kept, and invitations.
  const { trainer, client } = await pair()
  await ok('POST', '/v1/coach/end', { token: client.token, body: { keep: true } })
  await follow(trainer, client)
  const { code } = await invite(trainer, { to: client.id })
  await ok('PUT', `/v1/blocks/${trainer.id}`, { token: client.token })
  assert.deepEqual((await clients(trainer)).kept, [])
  assert.equal((await db.prepare('SELECT count(*) AS n FROM coach_invites WHERE code = ?').bind(code).first()).n, 0)
})

test('deleting the client removes their store, their relation and the trainer’s leave to keep a copy', async () => {
  const { trainer, client } = await pair()
  await synced(client, { changes: [change('week', week())], workouts: [workout()] })
  await ok('POST', '/v1/coach/end', { token: client.token, body: { keep: true } })
  const again = await accept(client, (await invite(trainer)).code)
  assert.equal(again.status, 200)
  assert.deepEqual((await clients(trainer)).kept, [], 'the old leave is over')
  await synced(client, { workouts: [workout()] })
  await ok('DELETE', '/v1/me', { token: client.token })
  const list = await clients(trainer)
  assert.deepEqual([list.items, list.kept, list.active], [[], [], 0])
  assert.deepEqual((await kept(client)).workouts, [])
  assert.equal((await db.prepare('SELECT count(*) AS n FROM coach_wipe').first()).n, 0)
  assert.equal((await reaches(trainer, client)[0]).code, 'not_found')
})

test('deleting the trainer removes their access to every client, whose plans are the phone’s', async () => {
  const trainer = await person()
  const two = [await pair({}, trainer), await pair({}, trainer)]
  for (const { client } of two) await synced(client, { workouts: [workout()] })
  await plan(trainer, two[0].client, [change('week', week('From Rahul'))])
  await ok('DELETE', '/v1/me', { token: trainer.token })
  for (const { client } of two) {
    assert.equal((await ok('GET', '/v1/coach', { token: client.token })).trainer, null)
    assert.equal((await sync(client)).code, 'not_found')
    assert.deepEqual((await kept(client)).slots, [])
  }
  assert.equal((await db.prepare('SELECT count(*) AS n FROM coach_wipe').first()).n, 0)
})

test('the most open invitations is 20 and the most clients 200, however they are asked for', async () => {
  const trainer = await person()
  const asked = await Promise.all(Array.from({ length: 24 }, () => call('POST', '/v1/coach/invites', { token: trainer.token, body: {} })))
  assert.deepEqual([asked.filter((a) => a.status === 200).length, asked.filter((a) => a.code === 'too_many').length], [20, 4])
  await db.prepare('UPDATE accounts SET clients = 200 WHERE id = ?').bind(trainer.id).run()
  const client = await person()
  const [{ code }] = [asked.find((a) => a.status === 200).json]
  assert.equal((await accept(client, code)).code, 'too_many')
  assert.equal((await call('POST', '/v1/coach/invites', { token: trainer.token, body: {} })).code, 'too_many')
  assert.equal((await db.prepare('SELECT count(*) AS n FROM coaching WHERE trainer_id = ?').bind(trainer.id).first()).n, 0)
})

test('sending the same invitation again gives the same code', async () => {
  const trainer = await person()
  const writeId = hex()
  const one = await ok('POST', '/v1/coach/invites', { token: trainer.token, body: {}, writeId })
  const two = await ok('POST', '/v1/coach/invites', { token: trainer.token, body: {}, writeId })
  assert.equal(two.code, one.code)
})

test('the daily limit holds for the sync writes, and a new account does not get another day', async () => {
  const two = { born: { year: 1990, month: 5 } }
  const trainer = await person()
  const client = await person('Again', two)
  await pair({}, trainer, client)
  await db.prepare('UPDATE accounts SET write_day = ?, writes_today = 199 WHERE id = ?').bind(Math.floor(Date.now() / 86400_000), client.id).run()
  assert.equal((await sync(client)).status, 200)
  assert.equal((await sync(client)).code, 'daily_limit')
  await ok('DELETE', '/v1/me', { token: client.token })
  const back = await server.account({ sub: client.sub })
  assert.equal(back.id === client.id, false)
  assert.equal((await call('POST', '/v1/coach/invites', { token: back.token, body: {} })).code, 'daily_limit')
})

test('nobody else takes back an invitation or a leave to keep', async () => {
  const { trainer, client, relation } = await pair()
  const other = await person()
  const { code } = await invite(trainer)
  await ok('DELETE', `/v1/coach/invites/${code}`, { token: other.token })
  assert.equal((await ok('GET', '/v1/coach/invites', { token: trainer.token })).length, 1)
  await ok('POST', '/v1/coach/end', { token: client.token, body: { keep: true } })
  await ok('DELETE', `/v1/coach/kept/${trainer.id}`, { token: other.token })
  assert.deepEqual((await clients(trainer)).kept, [relation])
})

test('a change of sharing sent again, and ending sent again', async () => {
  const { trainer, client } = await pair({ weight: true })
  const off = { history: false, weight: false, notes: false }
  const writeId = hex()
  for (let i = 0; i < 2; i++) await ok('PUT', '/v1/coach/sharing', { token: client.token, body: off, writeId })
  assert.equal(await db.prepare('SELECT rev FROM coaching WHERE client_id = ?').bind(client.id).first('rev'), 2)
  const end = hex()
  for (let i = 0; i < 2; i++) await ok('POST', '/v1/coach/end', { token: client.token, body: {}, writeId: end })
  await ok('POST', '/v1/coach/end', { token: client.token, body: {} })
  const drop = hex()
  const two = await pair()
  for (let i = 0; i < 2; i++) await ok('DELETE', `/v1/clients/${two.client.id}`, { token: two.trainer.token, writeId: drop })
})

test('a full list of clients stops invitations, and a trainer no longer adult takes nobody', async () => {
  const [full, young, client] = [await person(), await person(), await person()]
  await db.prepare('UPDATE accounts SET clients = 200 WHERE id = ?').bind(full.id).run()
  assert.equal((await call('POST', '/v1/coach/invites', { token: full.token, body: {} })).code, 'too_many')
  const { code } = await invite(young)
  // As after a correction of their age.
  await db.prepare('UPDATE accounts SET adult_month = 1000000 WHERE id = ?').bind(young.id).run()
  assert.equal((await accept(client, code)).code, 'not_found')
})

test('2,000 workouts a day can be sent, also by a new account, and the rest the next day', async () => {
  const trainer = await person()
  const client = await person('Many')
  await pair({}, trainer, client)
  const many = (n) => Array.from({ length: n }, () => workout())
  for (let i = 0; i < 39; i++) await synced(client, { workouts: many(50) })
  await synced(client, { workouts: many(49) })
  const over = await sync(client, { workouts: many(2) })
  assert.equal(over.code, 'daily_limit')
  assert.ok(over.json.error.retry_at > Date.now())
  assert.equal((await kept(client)).workouts.length, 1999, 'nothing of a refused request is stored')
  await synced(client, { workouts: many(1) })
  assert.equal((await sync(client, { workouts: many(1) })).code, 'daily_limit')
  // What is not a workout still gets through.
  await synced(client, { changes: [change('week', week())] })

  // Deleting and coming back gives no new day.
  await ok('DELETE', '/v1/me', { token: client.token })
  const back = await server.account({ sub: client.sub, name: 'Many' })
  await pair({}, trainer, back)
  assert.equal((await sync(back, { workouts: many(1) })).code, 'daily_limit')
  await db.prepare('UPDATE coach_sent SET day = day - 1').run()
  await synced(back, { workouts: many(1) })

  // The count goes the day after.
  await db.prepare('UPDATE coach_sent SET day = day - 1').run()
  await server.daily()
  assert.equal(await db.prepare('SELECT count(*) AS n FROM coach_sent').first('n'), 0)
})
