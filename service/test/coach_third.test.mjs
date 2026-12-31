// What a third look at the trainer service found, each as a test that failed before it was put right.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { test } from 'node:test'
import { change, coachServer, day, DAY, hex, monday, week, workout } from './coach_harness.mjs'
import { root } from './harness.mjs'

const server = await coachServer()
const { ok, call, db, pair, sync, synced, relation, plan, training, logged, stored, share } = server

const items = async (who) =>
  (await db.prepare('SELECT items FROM coach_sent JOIN sign_ins USING (key) WHERE account_id = ?').bind(who.id).first('items')) ?? 0

// Every list of every coaching request: how long it may be, and one entry of it.
const LISTS = {
  Sync: {
    changes: [20, () => change('week', null)],
    workouts: [50, (i) => workout(Date.now() - 3600_000 - i * 1000)],
    removed: [50, () => ({ uid: hex(), started_ms: 1000 })],
    weights: [100, (i) => ({ at_ms: 1000 + i, grams: 70_000 })],
    unweighed: [100, (i) => 1000 + i],
    asks: [20, () => ({ key: 'week', ask: true, version: 0 })],
  },
  PlanChanges: { changes: [20, () => change('week', week())] },
}
// What the service answers with has lists too, and so have the parts of a workout.
const NOT_ASKED = ['Clients', 'Exercise', 'Log', 'MyCoaching', 'Training', 'Workout']

test('a new list in a coaching request cannot be forgotten here', () => {
  const api = fs.readFileSync(path.join(root, '../rust/api/src/coach.rs'), 'utf8')
  const found = {}
  for (const [, name, body] of api.matchAll(/pub struct (\w+) \{\n([\s\S]*?)\n\}/g)) {
    const lists = [...body.matchAll(/pub (\w+): (?:Option<)?Vec</g)].map((m) => m[1])
    if (lists.length && !NOT_ASKED.includes(name)) found[name] = lists
  }
  assert.deepEqual(found, Object.fromEntries(Object.entries(LISTS).map(([name, lists]) => [name, Object.keys(lists)])))
})

test('A: a list too long refuses the whole request and writes nothing; what is written is counted', async () => {
  const { trainer, client } = await pair({ weight: true })
  await synced(client, { weights: [{ at_ms: 1000, grams: 70_000 }] })
  for (const [request, lists] of Object.entries(LISTS)) {
    const who = request === 'Sync' ? client : trainer
    const send = (body) =>
      request === 'Sync'
        ? sync(client, body)
        : call('PUT', `/v1/clients/${client.id}/plan`, { token: trainer.token, body: { relation: relation(client), changes: [], ...body } })
    for (const [name, [most, entry]] of Object.entries(lists)) {
      const list = (length) => Array.from({ length }, (_, i) => entry(i))
      const before = [await items(who), await stored(client)]
      // Something that would be written goes along with it.
      const also = request === 'Sync' && name !== 'weights' ? { weights: [{ at_ms: 5000, grams: 1 }] } : {}
      const over = await send({ ...also, [name]: list(most + 1) })
      assert.equal(over.status, 400, `${request}.${name}: ${JSON.stringify(over.json)}`)
      assert.deepEqual([await items(who), await stored(client)], before, `${request}.${name} too long`)
      const all = await send({ [name]: list(most) })
      assert.equal(all.status, 200, `${request}.${name}: ${JSON.stringify(all.json)}`)
      assert.equal((await items(who)) - before[0], most, `${request}.${name} counted`)
    }
  }
})

test('A: a plan written as a list of its fields has its note lines counted too', async () => {
  const { client } = await pair({ notes: true })
  const p = week('My week', 'one\ntwo\nthree')
  const terse = [p.format, p.title, p.about, '', p.place, p.days, p.week, [], p.routines]
  await synced(client, { changes: [change('week', terse)] })
  assert.equal((await stored(client)).theirs.length, 3, 'it was taken, and marked')
  assert.equal(await items(client), 4)
})

const noted = (notes) => week('My week', notes)
const noteOf = (slot) => slot.value.routines[0].exercises[0].notes ?? ''

test('B: turning notes off takes the trainer’s whole line that holds the client’s, and turns no advice around', async () => {
  const { trainer, client } = await pair({ notes: true })
  const first = await synced(client, { changes: [change('week', noted('no\nSeat on 4'))] })
  const advice = 'Good, seat on 4 is right\nNo jumping, no twisting'
  await plan(trainer, client, [change('week', noted(advice), { base: first.seq })])
  assert.equal((await share(client, {})).status, 200)
  const [slot] = (await training(trainer, client)).slots
  assert.equal(noteOf(slot), 'No jumping, no twisting')
})

const shown = async (trainer, client) => (await logged(trainer, client)).items.filter((i) => i.workout)

test('C: the answer says the service’s time, and what is of a day to come is left out, not refused', async () => {
  const { trainer, client } = await pair({ weight: true })
  const ahead = Date.now() + 3 * DAY
  const today = Date.now() - 1000
  const answer = await synced(client, {
    sent_ms: ahead,
    workouts: [workout(ahead)],
    weights: [{ at_ms: ahead, grams: 70_000 }, { at_ms: today, grams: 71_000 }],
  })
  assert.ok(Math.abs(answer.now - Date.now()) < 60_000, `${answer.now}`)
  assert.deepEqual([(await shown(trainer, client)).length, answer.weights], [0, [{ at_ms: today, grams: 71_000 }]])
})

test('C: a workout deleted by a phone that was ahead comes back when restored later', async () => {
  const { trainer, client } = await pair()
  const one = workout()
  await synced(client, { sent_ms: Date.now(), workouts: [one] })
  await synced(client, { sent_ms: Date.now() + 3 * DAY, removed: [{ uid: one.uid, started_ms: one.started_ms }] })
  assert.equal((await shown(trainer, client)).length, 0)
  await new Promise((done) => setTimeout(done, 5))
  await synced(client, { sent_ms: Date.now(), workouts: [one] })
  assert.equal((await shown(trainer, client)).length, 1)
})

test('E: a request that arrives late changes no newer workout', async () => {
  const { trainer, client } = await pair()
  const old = workout()
  const newer = { ...old, name: 'Pull' }
  const names = async () => (await shown(trainer, client)).map((i) => i.workout.name)
  await synced(client, { sent_ms: 1000, workouts: [old] })
  await synced(client, { sent_ms: 3000, workouts: [newer] })
  await synced(client, { sent_ms: 2000, workouts: [old] })
  assert.deepEqual(await names(), ['Pull'])
  await synced(client, { sent_ms: 2000, removed: [{ uid: old.uid, started_ms: old.started_ms }] })
  assert.deepEqual(await names(), ['Pull'], 'nor removes it')
  // The same again, later, is as new: a change from in between does not undo it.
  await synced(client, { sent_ms: 5000, workouts: [newer] })
  await synced(client, { sent_ms: 4000, workouts: [old] })
  assert.deepEqual(await names(), ['Pull'])
})
