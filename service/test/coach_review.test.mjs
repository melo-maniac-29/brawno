// What a review of the trainer service found, each as a test that failed before it was put right.
import assert from 'node:assert/strict'
import path from 'node:path'
import fs from 'node:fs'
import { DatabaseSync } from 'node:sqlite'
import { setTimeout as wait } from 'node:timers/promises'
import { test } from 'node:test'
import { change, coachServer, date, day, DAY, hex, monday, tomorrow, week, workout } from './coach_harness.mjs'

const server = await coachServer({ vars: { COACH_TEST: 'fail:7001,slow:7002', COACH_FORGET_MS: '1500' } })
const { ok, call, db, mf, person, follow, invite, accept, pair, end, share, relation, sync, synced, plan, training, logged, clients, stored } = server

const slot = (answer, key) => answer.slots.find((s) => s.key === key)
const today = () => Math.floor(Date.now() / DAY)
const used = (account) => db.prepare('UPDATE accounts SET write_day = ?, writes_today = 200 WHERE id = ?').bind(today(), account.id).run()
const spent = (account, items = 2000) =>
  db.prepare('INSERT OR REPLACE INTO coach_sent (key, day, items) SELECT key, ?2, ?3 FROM sign_ins WHERE account_id = ?1').bind(account.id, today(), items).run()
const sent = (account) => db.prepare('SELECT items FROM coach_sent JOIN sign_ins USING (key) WHERE account_id = ?').bind(account.id).first('items')
const cron = async (cron) => (await mf.getWorker()).scheduled({ cron })

/** The object of this name, spoken to as the Worker does. */
async function object(name = hex()) {
  const space = await mf.getDurableObjectNamespace('COACH')
  const stub = space.get(space.idFromName(name))
  const send = async (op, n, body) => {
    const head = { n, rev: 1, from_ms: 0, history: false, weight: true, notes: false, trainer: false }
    const sent = body ?? { relation: String(n), week_of: monday(), weights: [{ at_ms: 1, grams: 70_000 }] }
    const response = await stub.fetch(`http://coach/${op}`, { method: 'POST', headers: { 'x-head': JSON.stringify(head) }, body: JSON.stringify(sent) })
    await response.arrayBuffer()
    return response.status
  }
  return { name, send, held: () => stored({ id: name }) }
}

/** Writes to an object's own database, behind its back. */
async function behind(name, statements) {
  const space = await mf.getDurableObjectNamespace('COACH')
  const id = space.idFromName(name).toString()
  const file = fs.readdirSync(server.persist, { recursive: true }).find((f) => f.endsWith(`${id}.sqlite`))
  const sqlite = new DatabaseSync(path.join(server.persist, file))
  try {
    sqlite.exec('PRAGMA busy_timeout = 5000')
    sqlite.exec(statements)
  } finally {
    sqlite.close()
  }
}

test('1: ending, sharing less, taking back leave to keep and blocking are never stopped by the day’s limit', async () => {
  const two = await pair({ weight: true, notes: true })
  await used(two.client)
  assert.equal((await share(two.client, { weight: true })).status, 200, 'less')
  assert.equal((await share(two.client, {})).status, 200, 'nothing')
  assert.equal((await share(two.client, { notes: true })).code, 'daily_limit', 'more counts')
  assert.equal((await end(two.client, { keep: true })).status, 204)
  await ok('DELETE', `/v1/coach/kept/${two.trainer.id}`, { token: two.client.token })

  const three = await pair()
  await used(three.trainer)
  await ok('DELETE', `/v1/clients/${three.client.id}`, { token: three.trainer.token })

  const four = await pair()
  await used(four.client)
  await ok('PUT', `/v1/blocks/${four.trainer.id}`, { token: four.client.token })
  assert.equal((await clients(four.trainer)).active, 0)
})

test('2: stores that cannot be emptied do not stop the others, and they go within minutes', async () => {
  const stuck = [], others = []
  for (let i = 0; i < 5; i++) {
    stuck.push(await object())
    others.push(await object())
  }
  const note = db.prepare('INSERT INTO coach_wipe (client_id, n) VALUES (?, ?)')
  for (const one of stuck) assert.equal(await one.send('sync', 7001), 200)
  for (const one of others) assert.equal(await one.send('sync', 50), 200)
  await db.batch([...stuck.map((o) => note.bind(o.name, 7001)), ...others.map((o) => note.bind(o.name, 50))])
  await cron('*/5 * * * *')
  for (const one of others) assert.deepEqual((await one.held()).weights, [])
  assert.deepEqual((await db.prepare('SELECT DISTINCT n FROM coach_wipe').all()).results, [{ n: 7001 }], 'tried again later')
  await db.prepare('DELETE FROM coach_wipe').run()
})

test('4: a change sent again after it was forgotten does not overwrite what is newer', async () => {
  const { trainer, client } = await pair()
  const start = await synced(client, { changes: [change('week', week('Mine'))] })
  const mine = change('week', week('Old'), { base: start.seq })
  await synced(client, { changes: [mine] })
  const theirs = change('week', week('Theirs'), { base: 0 })
  await plan(trainer, client, [theirs])
  // As a phone does: each change says which state of the slot it saw.
  let base = slot(await training(trainer, client), 'week').version
  for (let i = 0; i < 6; i++) {
    for (let j = 0; j < 20; j++) base = slot(await plan(trainer, client, [change('week', week(`W${i}-${j}`), { base })]), 'week').version
  }
  const again = await synced(client, { changes: [mine] })
  assert.deepEqual([again.lost, slot(again, 'week').value.title], [[mine.id], 'W5-19'])
  const late = await plan(trainer, client, [theirs])
  assert.deepEqual([late.lost, slot(late, 'week').value.title], [[theirs.id], 'W5-19'])
})

test('4: asking again and again does not push changes out of what is remembered', async () => {
  const { trainer, client } = await pair()
  const first = change('week', week('One'))
  let answer = await plan(trainer, client, [first])
  await plan(trainer, client, [change('week', week('Two'))])
  answer = await training(trainer, client)
  for (let i = 0; i < 110; i++) {
    answer = await synced(client, { asks: [{ key: 'week', ask: i % 2 === 0, version: slot(answer, 'week').version }] })
  }
  const again = await plan(trainer, client, [first])
  assert.deepEqual([again.lost, slot(again, 'week').value.title], [[], 'Two'])
  assert.ok((await stored(client)).log.length <= 3)
})

test('5: what is meant for another relation is refused', async () => {
  const { trainer, client } = await pair({ weight: true })
  const old = relation(client)
  await end(client)
  const again = await accept(client, (await invite(trainer)).code, { weight: true })
  assert.equal(again.status, 200)
  assert.equal((await sync(client, { relation: old, changes: [change('week', week())] })).code, 'not_found')
  assert.equal((await call('PUT', `/v1/clients/${client.id}/plan`, { token: trainer.token, body: { relation: old, changes: [change('week', week())] } })).code, 'not_found')
  assert.equal((await end(client, { relation: old })).code, 'not_found')
  assert.equal((await share(client, { relation: old })).code, 'not_found')
  const mine = await ok('GET', '/v1/coach', { token: client.token })
  assert.deepEqual([mine.trainer.relation, mine.trainer.sharing.weight], [relation(client), true])
  assert.deepEqual((await training(trainer, client)).slots, [])
})

test('6: every item counts towards one day’s 2,000, the trainer’s changes too', async () => {
  const { trainer, client } = await pair({ weight: true })
  await synced(client, {
    changes: [change('week', week())],
    workouts: [workout()],
    removed: [{ uid: hex(), started_ms: Date.now() - 1000 }],
    weights: [{ at_ms: Date.now(), grams: 70_000 }, { at_ms: Date.now() - 1000, grams: 70_000 }],
    asks: [{ key: 'week', ask: true, version: 1 }],
  })
  assert.equal(await sent(client), 6)
  await plan(trainer, client, [change('week', week('A')), change(`date:${tomorrow()}`, day())])
  assert.equal(await sent(trainer), 2)
  await spent(client)
  for (const body of [{ changes: [change('week', null)] }, { removed: [{ uid: hex(), started_ms: 1000 }] }, { weights: [{ at_ms: 1000, grams: 1 }] }, { asks: [{ key: 'week', ask: false, version: 9 }] }]) {
    assert.equal((await sync(client, body)).code, 'daily_limit', JSON.stringify(body))
  }
  await synced(client, {})
  await spent(trainer)
  assert.equal((await call('PUT', `/v1/clients/${client.id}/plan`, { token: trainer.token, body: { relation: relation(client), changes: [change('week', null)] } })).code, 'daily_limit')
})

test('8: a trainer’s own notes stay when the client shares none, and the client’s are taken out', async () => {
  const { trainer, client } = await pair()
  await synced(client, { changes: [change('week', week('Mine', 'client secret'))] })
  const given = await plan(trainer, client, [change('week', week('Mine', 'go slowly'))])
  const notes = (s) => s.value.routines[0].exercises[0].notes
  assert.equal(notes(slot(given, 'week')), 'go slowly')
  assert.equal(notes(slot(await synced(client, {}), 'week')), 'go slowly')

  // Shared, changed by the trainer with the client's note kept, and then taken back.
  const two = await pair({ notes: true })
  await synced(two.client, { changes: [change('week', week('Mine', 'client secret'))] })
  const both = week('Mine', 'client secret')
  both.routines[0].exercises.push({ id: 'push-up', notes: 'elbows in', sets: [{ reps: [8, 8], rest: 90 }] })
  await plan(two.trainer, two.client, [change('week', both, { base: 1 })])
  await share(two.client, {})
  const after = await training(two.trainer, two.client)
  assert.deepEqual(slot(after, 'week').value.routines[0].exercises.map((e) => e.notes), [undefined, 'elbows in'])
  assert.ok(!JSON.stringify(await stored(two.client)).includes('client secret'))
})

test('9: a removed workout is told by its uid alone, and sharing less updates the list', async () => {
  const { trainer, client } = await pair({ history: true })
  const old = workout(Date.now() - 30 * DAY)
  await synced(client, { workouts: [old] })
  assert.ok((await clients(trainer)).items[0].summary.last_trained)
  const first = await logged(trainer, client)
  await share(client, {})
  assert.deepEqual((await logged(trainer, client, first.after)).items, [{ uid: old.uid, workout: null }])
  assert.equal((await clients(trainer)).items[0].summary.last_trained, null)
})

test('10: an ask about an older state is ignored', async () => {
  const { trainer, client } = await pair()
  const one = await plan(trainer, client, [change('week', week('One'))])
  await plan(trainer, client, [change('week', week('Two'))])
  const answer = await synced(client, { asks: [{ key: 'week', ask: true, version: slot(one, 'week').version }] })
  assert.equal(slot(answer, 'week').asked, false)
})

test('11: what the client removed is not filled again by a late sync; what sharing removed is', async () => {
  const { trainer, client } = await pair({ history: true })
  const gone = workout()
  const old = workout(Date.now() - 30 * DAY)
  await synced(client, { workouts: [gone, old] })
  await synced(client, { removed: [{ uid: gone.uid, started_ms: gone.started_ms }] })
  await synced(client, { workouts: [gone] })
  // Removed before it ever arrived.
  const never = workout(Date.now() - 7200_000)
  await synced(client, { removed: [{ uid: never.uid, started_ms: never.started_ms }] })
  await synced(client, { workouts: [never] })
  const there = async () => (await logged(trainer, client)).items.filter((i) => i.workout).map((i) => i.uid)
  assert.deepEqual(await there(), [old.uid])
  await share(client, {})
  await share(client, { history: true })
  await synced(client, { workouts: [old, gone] })
  assert.deepEqual(await there(), [old.uid])
})

test('12: a body weight of a day to come is refused, and no extreme value breaks the service', async () => {
  const { trainer, client } = await pair({ weight: true })
  assert.equal((await sync(client, { weights: [{ at_ms: Date.now() + 3 * DAY, grams: 70_000 }] })).code, 'bad_request')
  const huge = 9_200_000_000_000_000_000
  const answers = [
    await sync(client, { weights: [{ at_ms: huge, grams: 70_000 }] }),
    await sync(client, { weights: [{ at_ms: 1, grams: huge }] }),
    await sync(client, { removed: [{ uid: hex(), started_ms: huge }] }),
    await sync(client, { changes: [change('week', week(), { base: huge })] }),
    await sync(client, { changes: [change('week', week(), { base: -huge })] }),
    await sync(client, { since: huge }),
    await sync(client, { asks: [{ key: 'week', ask: true, version: huge }] }),
    await sync(client, { workouts: [workout(1, { started_ms: huge, ended_ms: huge })] }),
    await call('GET', `/v1/clients/${client.id}/training?since=${huge}`, { token: trainer.token }),
    await call('GET', `/v1/clients/${client.id}/workouts?after=${huge}`, { token: trainer.token }),
    await call('GET', `/v1/clients?cursor=${huge}`, { token: trainer.token }),
    await accept(await person(), (await invite(trainer)).code, { from_ms: huge }),
  ]
  for (const [i, answer] of answers.entries()) assert.ok(answer.status < 500, `${i}: ${answer.status} ${JSON.stringify(answer.json)}`)
})

test('13: an alarm that cannot read its state removes nothing', async () => {
  const one = await object()
  assert.equal(await one.send('sync', 100), 200)
  assert.equal(await one.send('end', 100), 200)
  await behind(one.name, 'ALTER TABLE meta RENAME COLUMN ended TO broken; INSERT INTO weights (at_ms, grams) VALUES (5, 5)')
  await wait(2500)
  assert.equal((await one.held()).weights.length, 1)
})

test('14: many kept copies are told in pages', async () => {
  const trainer = await person()
  const add = db.prepare('INSERT INTO accounts (id, adult_month, created_at, updated_at) VALUES (?, 0, 0, 0)')
  const keep = db.prepare('INSERT INTO coach_kept (client_id, trainer_id, n) VALUES (?, ?, ?)')
  const ids = Array.from({ length: 250 }, () => hex())
  await db.batch(ids.map((id) => add.bind(id)))
  await db.batch(ids.map((id, i) => keep.bind(id, trainer.id, i + 1)))
  const two = await pair({}, trainer)
  const seen = []
  const items = []
  let cursor = null
  do {
    const page = await clients(trainer, cursor)
    assert.ok(page.kept.length <= 100)
    seen.push(...page.kept)
    items.push(...page.items)
    cursor = page.next
  } while (cursor)
  assert.deepEqual([new Set(seen).size, seen.length], [250, 250])
  assert.deepEqual(items.map((c) => c.person.id), [two.client.id])
})

test('15: an invitation is renewed at the limit, and a code is withdrawn however it is typed', async () => {
  const [trainer, friend] = [await person(), await person()]
  await follow(trainer, friend)
  await invite(trainer, { to: friend.id })
  const open = []
  for (let i = 0; i < 19; i++) open.push((await invite(trainer)).code)
  assert.equal((await call('POST', '/v1/coach/invites', { token: trainer.token, body: {} })).code, 'too_many')
  assert.equal((await call('POST', '/v1/coach/invites', { token: trainer.token, body: { to: friend.id } })).status, 200)
  await ok('DELETE', `/v1/coach/invites/${open[0].toLowerCase()}`, { token: trainer.token })
  assert.equal((await ok('GET', '/v1/coach/invites', { token: trainer.token })).length, 19)
})

test('18: a block that arrives while accepting stops it', async () => {
  for (const by of ['client', 'trainer']) {
    const [trainer, client] = [await person(), await person()]
    const { code } = await invite(trainer)
    const [who, whom] = by === 'client' ? [client, trainer] : [trainer, client]
    // In the same transaction, before the relation is written.
    await db.prepare(`CREATE TRIGGER late AFTER INSERT ON writes WHEN new.account_id = '${client.id}' BEGIN
      INSERT OR IGNORE INTO blocks (account_id, other_id, n, name) VALUES ('${who.id}', '${whom.id}', abs(random()), ''); END`).run()
    const answer = await accept(client, code)
    await db.prepare('DROP TRIGGER late').run()
    assert.equal(answer.code, 'not_found', by)
    assert.equal(await db.prepare('SELECT count(*) AS n FROM coaching WHERE client_id = ?').bind(client.id).first('n'), 0)
  }
})

test('18: the trainer’s plan writes and previews count as writes', async () => {
  const { trainer, client } = await pair()
  const writes = () => db.prepare('SELECT writes_today FROM accounts WHERE id = ?').bind(trainer.id).first('writes_today')
  const before = await writes()
  await plan(trainer, client, [change('week', week())])
  assert.equal(await writes(), before + 1)
  const asker = await person()
  const counted = () => db.prepare('SELECT writes_today FROM accounts WHERE id = ?').bind(asker.id).first('writes_today')
  const first = await counted()
  for (let i = 0; i < 3; i++) assert.equal((await call('POST', '/v1/coach/preview', { token: asker.token, body: { code: 'AAAAAAAAAA' } })).code, 'not_found')
  assert.equal(await counted(), first + 3)
  await used(asker)
  assert.equal((await call('POST', '/v1/coach/preview', { token: asker.token, body: { code: 'AAAAAAAAAA' } })).code, 'daily_limit', 'no more tries')
})

test('18: an invitation to a follower needs both follows to be ones the other sees', async () => {
  for (const hidden of ['trainer', 'other']) {
    const [trainer, other] = [await person(), await person()]
    await follow(trainer, other)
    await db.prepare('UPDATE follows SET shown = 0 WHERE account_id = ?').bind((hidden === 'trainer' ? trainer : other).id).run()
    assert.equal((await call('POST', '/v1/coach/invites', { token: trainer.token, body: { to: other.id } })).code, 'not_found', hidden)
  }
})

test('18: a summary of a relation that was replaced on the way is not written to the new one', async () => {
  const { client } = await pair()
  await db.prepare(`CREATE TRIGGER swap AFTER UPDATE ON accounts WHEN new.id = '${client.id}' BEGIN
    UPDATE coaching SET n = n + 1 WHERE client_id = '${client.id}'; END`).run()
  await sync(client, { changes: [change('week', week())] })
  await db.prepare('DROP TRIGGER swap').run()
  assert.equal(await db.prepare('SELECT planned FROM coaching WHERE client_id = ?').bind(client.id).first('planned'), 0)
})

test('18: emptying a store does not forget a later end noted meanwhile', async () => {
  const one = await object()
  assert.equal(await one.send('sync', 7002), 200)
  await db.prepare('INSERT INTO coach_wipe (client_id, n) VALUES (?, 7002)').bind(one.name).run()
  const running = cron('*/5 * * * *')
  await wait(500)
  await db.prepare('UPDATE coach_wipe SET n = 7003 WHERE client_id = ?').bind(one.name).run()
  await running
  await wait(500)
  assert.equal(await db.prepare('SELECT n FROM coach_wipe WHERE client_id = ?').bind(one.name).first('n'), 7003)
  await db.prepare('DELETE FROM coach_wipe').run()
})

test('18: changed dates of long ago are removed', async () => {
  const { trainer, client } = await pair()
  await plan(trainer, client, [change(`date:${tomorrow()}`, day())])
  await behind(client.id, `INSERT INTO slots (key, n, trainer, at, value, was, asked) VALUES ('date:${date(Date.now() - 30 * DAY)}', 1, 0, 1, 'null', NULL, 0)`)
  await plan(trainer, client, [change('week', week())])
  assert.deepEqual((await stored(client)).slots.map((s) => s.key).sort(), [`date:${tomorrow()}`, 'week'])
})

test('18: what a set cannot be is refused', async () => {
  const { client } = await pair()
  for (const set of [{ weight_g: 2_000_001 }, { reps: 10_001 }, { seconds: 86_401 }, { metres: 1_000_001 }, { reps: -1 }]) {
    const bad = workout(undefined, { exercises: [{ id: 'a', name: 'a', sets: [{ type: 'normal', ...set }] }] })
    assert.equal((await sync(client, { workouts: [bad] })).code, 'bad_request', JSON.stringify(set))
  }
})

test('18: only a trainer’s change can be asked back', async () => {
  const { client } = await pair()
  const start = await synced(client, { changes: [change('week', week())] })
  const answer = await synced(client, { asks: [{ key: 'week', ask: true, version: start.seq }] })
  assert.deepEqual([slot(answer, 'week').asked, answer.seq], [false, start.seq])
})

test('what was there is what the client’s phone last had, not what it had before coaching', async () => {
  const { trainer, client } = await pair()
  await synced(client, { changes: [change('week', week('Mine'))] })
  let answer = await plan(trainer, client, [change('week', week('Given'))])
  answer = await synced(client, {})
  // The phone says it has it.
  await synced(client, { since: answer.seq })
  answer = await plan(trainer, client, [change('week', week('Next'))])
  assert.equal(slot(answer, 'week').was.title, 'Given')
  // Two changes before the phone hears of either: still what it has.
  answer = await plan(trainer, client, [change('week', week('Later'))])
  assert.equal(slot(answer, 'week').was.title, 'Given')
  await ok('GET', `/v1/coach/training?since=${answer.seq}`, { token: client.token })
  answer = await plan(trainer, client, [change('week', week('Last'))])
  assert.equal(slot(answer, 'week').was.title, 'Later')
})
