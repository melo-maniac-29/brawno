// What a second look at the trainer service found, each as a test that failed before it was put right.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { change, coachServer, date, day, DAY, hex, monday, week, workout } from './coach_harness.mjs'

const server = await coachServer()
const { ok, call, db, person, pair, end, share, synced, sync, plan, training, logged, clients, stored } = server

const slot = (answer, key) => answer.slots.find((s) => s.key === key)
const listed = async (trainer, client) => (await clients(trainer)).items.find((c) => c.person.id === client.id)
const bit = (ms) => 1 << ((new Date(ms).getUTCDay() + 6) % 7)

const exercise = (part, sets = 1) => ({
  id: 'bodyweight-squat',
  name: 'Squat',
  ...(part && { part }),
  sets: Array.from({ length: sets }, () => ({ type: 'normal', reps: 10 })),
})

test('a warm-up alone is kept as one and does not do the day; stretches alone do', async () => {
  const { trainer, client } = await pair()
  const at = Date.now() - 3600_000
  await synced(client, { workouts: [workout(at, { exercises: [exercise('warm-up'), exercise(null, 0)] })] })
  assert.equal((await listed(trainer, client)).summary.done, 0)
  const [item] = (await logged(trainer, client)).items
  assert.deepEqual(item.workout.exercises.map((e) => e.part ?? 'workout'), ['warm-up', 'workout'])
  await synced(client, { workouts: [workout(at + 1000, { exercises: [exercise('stretch')] })] })
  assert.equal((await listed(trainer, client)).summary.done, bit(at))
})

test('with the day used up, a trainer invitation is still taken back, and taking back nothing writes nothing', async () => {
  const trainer = await person()
  const { code } = await ok('POST', '/v1/coach/invites', { token: trainer.token, body: {} })
  await db.prepare('UPDATE accounts SET write_day = ?, writes_today = 200 WHERE id = ?').bind(Math.floor(Date.now() / DAY), trainer.id).run()
  await ok('DELETE', `/v1/coach/invites/${code}`, { token: trainer.token })
  const written = () => db.prepare('SELECT count(*) AS n FROM writes').first('n')
  const before = await written()
  for (let i = 0; i < 3; i++) await ok('DELETE', `/v1/coach/invites/${code}`, { token: trainer.token })
  assert.equal(await written(), before)
})

const noted = (notes, title = 'My week') => week(title, notes)
const noteOf = (slot, which = 'value') => slot?.[which]?.routines[0].exercises[0].notes ?? ''

test('1: notes are counted as items, and only so many are kept from one request and for one client', async () => {
  const { trainer, client } = await pair({ notes: true })
  const many = (from, routine) => Array.from({ length: 30 }, (_, i) => ({ id: 'bodyweight-squat', notes: Array.from({ length: 10 }, (_, j) => `line ${from} ${routine} ${i} ${j}`).join('\n'), sets: [{ count: 1, reps: [8, 8], rest: 0 }] }))
  const plan_ = (from) => ({ ...week(), week: [0, null, null, 1, null, null, null], routines: ['One', 'Two'].map((name, r) => ({ name, exercises: many(from, r) })) })
  const items = () => db.prepare('SELECT items FROM coach_sent JOIN sign_ins USING (key) WHERE account_id = ?').bind(client.id).first('items')

  await synced(client, { changes: [change('week', plan_(0))] })
  assert.equal(await items(), 301, 'one change and the 300 lines a request may keep')
  assert.equal((await stored(client)).theirs.length, 300)
  const kept = slot(await training(trainer, client), 'week').value.routines.flatMap((r) => r.exercises).flatMap((e) => (e.notes ? e.notes.split('\n') : []))
  assert.equal(kept.length, 300, 'what is not marked is not kept')

  // Ten days of the same: the client's store takes 2,000 marks and no more.
  for (let day = 1; day <= 8; day++) {
    await db.prepare('DELETE FROM coach_sent').run()
    const seq = (await training(trainer, client)).seq
    await synced(client, { changes: [change('week', plan_(day), { base: seq })] })
  }
  assert.equal((await stored(client)).theirs.length, 2000)
})

test('2: turning notes off takes the client’s words out of the trainer’s, and leaves the trainer’s own', async () => {
  const { trainer, client } = await pair({ notes: true })
  let answer = await synced(client, { changes: [change('week', noted('Seat on 4'))] })
  // The trainer writes around the client's words.
  answer = await plan(trainer, client, [change('week', noted('Good: seat on 4, then go slow'), { base: answer.seq })])
  assert.equal((await share(client, {})).status, 200)
  const after = slot(await training(trainer, client), 'week')
  assert.equal(noteOf(after), '', 'the whole line')
  assert.equal(noteOf(after, 'was'), '')
})

test('2: a trainer’s note sent back by the client’s phone stays the trainer’s', async () => {
  const { trainer, client } = await pair({ notes: true })
  let answer = await synced(client, { changes: [change('week', noted('Seat on 4'))] })
  answer = await plan(trainer, client, [change('week', noted('Elbows in'), { base: answer.seq })])
  // The phone keeps its own note and puts the trainer's under it.
  answer = await synced(client, { changes: [change('week', noted('Seat on 4\nElbows in'), { base: answer.seq })] })
  assert.equal((await share(client, {})).status, 200)
  assert.equal(noteOf(slot(await training(trainer, client), 'week')), 'Elbows in')
  // Nor does the trainer's phone put the client's words back.
  answer = await plan(trainer, client, [change('week', noted('seat on 4\nElbows in', 'Next'))])
  assert.equal(noteOf(slot(answer, 'week')), 'Elbows in')
  assert.doesNotMatch(JSON.stringify((await stored(client)).theirs), /seat/i, 'only marks are kept')
})

const shown = async (trainer, client) => (await logged(trainer, client)).items.filter((i) => i.workout)

test('3: a workout whose start is changed stays one workout, also changed back', async () => {
  const { trainer, client } = await pair()
  const first = workout()
  const moved = { ...first, started_ms: first.started_ms - 60_000 }
  for (const [sent, start] of [[first, first], [moved, moved], [first, first]]) {
    await synced(client, { sent_ms: Date.now(), workouts: [sent] })
    assert.deepEqual((await shown(trainer, client)).map((i) => i.workout.started_ms), [start.started_ms])
  }
})

test('3: a removed workout may come back with a later sync, and removals are taken first', async () => {
  const { trainer, client } = await pair()
  const one = workout()
  const removed = [{ uid: one.uid, started_ms: one.started_ms }]
  await synced(client, { sent_ms: 1000, workouts: [one] })
  await synced(client, { sent_ms: 2000, removed })
  await synced(client, { sent_ms: 1500, workouts: [one] })
  assert.equal((await shown(trainer, client)).length, 0, 'a late sync from before the removal')
  await synced(client, { sent_ms: 3000, workouts: [one] })
  assert.equal((await shown(trainer, client)).length, 1)
  await synced(client, { sent_ms: 4000, removed, workouts: [one] })
  assert.equal((await shown(trainer, client)).length, 1)
})

test('4: a workout of a day to come or with too many sets is left out, and the rest is taken', async () => {
  const { trainer, client } = await pair({ weight: true })
  const good = workout()
  const early = workout(Date.now() + 3 * DAY)
  const huge = workout(Date.now() - 7200_000, { exercises: [{ id: 'bodyweight-squat', name: 'Squat', sets: Array(201).fill({ type: 'normal' }) }] })
  await synced(client, { workouts: [early, huge, good], weights: [{ at_ms: 5, grams: 70_000 }] })
  assert.deepEqual((await shown(trainer, client)).map((i) => i.uid), [good.uid])
})

test('a body weight the client deleted goes from the trainer’s view too', async () => {
  const { trainer, client } = await pair({ weight: true })
  const [first, second] = [Date.now() - 2000, Date.now() - 1000]
  await synced(client, { weights: [{ at_ms: first, grams: 70_000 }, { at_ms: second, grams: 71_000 }] })
  await synced(client, { unweighed: [second] })
  assert.deepEqual((await training(trainer, client)).weights, [{ at_ms: first, grams: 70_000 }])
})

test('ending leaves the trainer nothing, whatever an app asks for', async () => {
  const { trainer, client } = await pair()
  await synced(client, { workouts: [workout()] })
  assert.equal((await end(client, { keep: true })).status, 204)
  const list = await clients(trainer)
  assert.deepEqual([list.items, list.kept], [[], undefined])
  assert.equal((await ok('GET', '/v1/coach', { token: client.token })).kept, undefined)
  assert.equal((await call('DELETE', `/v1/coach/kept/${trainer.id}`, { token: client.token })).code, 'not_found')
  assert.equal(await db.prepare("SELECT count(*) AS n FROM sqlite_master WHERE name = 'coach_kept'").first('n'), 0)
})
