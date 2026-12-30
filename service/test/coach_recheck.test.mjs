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
