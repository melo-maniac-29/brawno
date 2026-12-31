// What is shared, how changes from both sides meet, and what the object stores.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { change, coachServer, date, day, DAY, hex, monday, tomorrow, week, workout } from './coach_harness.mjs'
import { planFile } from './harness.mjs'

const server = await coachServer()
const { ok, call, db, mf, person, pair, share, relation, sync, synced, plan, training, logged, clients, stored } = server

/** Of the days in `mask`, those from today on, and those `done`. */
const ahead = (mask, done = 0) => mask & (~((1 << ((new Date().getUTCDay() + 6) % 7)) - 1) | done)
const title = (slot) => slot.value?.title
const slot = (answer, key) => answer.slots.find((s) => s.key === key)

test('the trainer sees the week, coming dates and workouts from the first day, and no more unless shared', async () => {
  const { trainer, client } = await pair()
  const old = workout(Date.now() - 30 * DAY)
  const fresh = workout(Date.now() - 1800_000, { notes: 'my knee', exercises: [{ id: 'bodyweight-squat', name: 'Squat', notes: 'sore', sets: [{ type: 'normal', reps: 5 }] }] })
  await synced(client, {
    changes: [change('week', week('Mine', 'private')), change(`date:${tomorrow()}`, day('Extra', 'hidden'))],
    workouts: [old, fresh],
    weights: [{ at_ms: Date.now(), grams: 70_000 }],
  })
  const seen = await training(trainer, client)
  assert.equal(title(slot(seen, 'week')), 'Mine')
  assert.equal(title(slot(seen, `date:${tomorrow()}`)), 'Extra')
  assert.deepEqual(seen.weights, [])
  const log = await logged(trainer, client)
  assert.deepEqual(log.items.map((i) => i.uid), [fresh.uid])
  const text = JSON.stringify([seen, log, await stored(client)])
  for (const secret of ['my knee', 'sore', 'private', 'hidden', '70000']) assert.ok(!text.includes(secret), secret)
})

test('each thing shared is shared, and taking it back deletes it from the store', async () => {
  const { trainer, client } = await pair({ history: true, weight: true, notes: true })
  const old = workout(Date.now() - 30 * DAY, { notes: 'long ago' })
  const fresh = workout(Date.now() - 1800_000, { notes: 'my knee', exercises: [{ id: 'x', name: 'X', notes: 'sore', sets: [] }] })
  await synced(client, {
    changes: [change('week', week('Mine', 'private'))],
    workouts: [old, fresh],
    weights: [{ at_ms: Date.now(), grams: 70_000 }],
  })
  let log = await logged(trainer, client)
  assert.equal(log.items.length, 2)
  assert.deepEqual(log.items.map((i) => i.workout.notes), ['long ago', 'my knee'])
  assert.equal(log.items[1].workout.exercises[0].notes, 'sore')
  assert.equal((await training(trainer, client)).weights[0].grams, 70_000)

  assert.equal((await share(client, {})).status, 200)
  const left = JSON.stringify(await stored(client))
  for (const secret of ['my knee', 'sore', 'private', 'long ago', '70000']) assert.ok(!left.includes(secret), secret)
  assert.deepEqual((await training(trainer, client)).weights, [])
  // The trainer's phone hears of it where it left off.
  const since = await logged(trainer, client, log.after)
  assert.deepEqual(since.items.map((i) => [i.uid, i.workout && 'there']).sort(), [[fresh.uid, 'there'], [old.uid, null]].sort())
  assert.equal(since.items.find((i) => i.uid === fresh.uid).workout.notes, undefined)
  assert.equal((await ok('GET', '/v1/coach', { token: client.token })).trainer.relation, relation(client))

  // Sent after it was taken back, it is not stored again.
  await synced(client, { workouts: [old, { ...fresh, notes: 'my knee' }], weights: [{ at_ms: Date.now(), grams: 70_000 }] })
  const after = JSON.stringify(await stored(client))
  for (const secret of ['my knee', 'long ago', '70000']) assert.ok(!after.includes(secret), secret)
})

test('a workout sent again, changed and removed', async () => {
  const { trainer, client } = await pair()
  const one = workout()
  await synced(client, { workouts: [one] })
  const first = await logged(trainer, client)
  await synced(client, { workouts: [one] })
  assert.deepEqual((await logged(trainer, client, first.after)).items, [], 'nothing new')
  await synced(client, { workouts: [{ ...one, name: 'Renamed' }] })
  const renamed = await logged(trainer, client, first.after)
  assert.deepEqual(renamed.items.map((i) => i.workout.name), ['Renamed'])
  await synced(client, { removed: [{ uid: one.uid, started_ms: one.started_ms }] })
  assert.deepEqual((await logged(trainer, client, renamed.after)).items.map((i) => [i.uid, i.workout]), [[one.uid, null]])
})

test('offline on both sides, the trainer’s plan wins and the client’s log stands', async () => {
  const { trainer, client } = await pair()
  const key = `date:${tomorrow()}`
  const start = await synced(client, { changes: [change(key, day('Legs'))] })
  const base = slot(start, key).version

  // The trainer changes it; the client, not having seen that, changes it too and trains.
  await plan(trainer, client, [change(key, day('Push'), { base })])
  const mine = change(key, day('Run'), { base })
  const did = workout()
  const answer = await synced(client, { since: base, changes: [mine], workouts: [did] })
  assert.deepEqual(answer.lost, [mine.id])
  assert.equal(title(slot(answer, key)), 'Push')
  assert.equal(slot(answer, key).author, 'trainer')
  assert.equal(title({ value: slot(answer, key).was }), 'Legs', 'old and new')
  assert.equal((await logged(trainer, client)).items[0].uid, did.uid)

  // The other way round: the client's change arrives first, the trainer's offline one later, made
  // without having seen it. It still wins, and the client's is what was before.
  const seen = slot(answer, key).version
  await synced(client, { changes: [change(key, day('Swim'), { base: seen })] })
  const late = await plan(trainer, client, [change(key, day('Pull'), { base: seen })])
  assert.equal(title(slot(late, key)), 'Pull')
  assert.equal(title({ value: slot(late, key).was }), 'Swim')

  // Having seen the trainer's, the client may change their own plan.
  const now = slot(late, key).version
  const back = await synced(client, { changes: [change(key, day('Legs'), { base: now })] })
  assert.deepEqual([back.lost, title(slot(back, key)), slot(back, key).author, slot(back, key).was], [[], 'Legs', 'client', null])
  assert.equal((await logged(trainer, client)).items.length, 1, 'no change of plan touched what was done')
})

test('a change sent again does nothing, also after others since', async () => {
  const { trainer, client } = await pair()
  const first = change('week', week('A'))
  await plan(trainer, client, [first])
  const answer = await plan(trainer, client, [change('week', week('B'))])
  const again = await plan(trainer, client, [first])
  assert.deepEqual([title(slot(again, 'week')), again.seq], ['B', answer.seq])
  const mine = change('week', week('C'), { base: answer.seq })
  const done = await synced(client, { changes: [mine] })
  await plan(trainer, client, [change('week', week('D'))])
  const repeated = await synced(client, { changes: [mine], since: done.seq })
  assert.deepEqual([title(slot(repeated, 'week')), repeated.lost], ['D', []])
})

test('a value sent unchanged is no change', async () => {
  const { trainer, client } = await pair()
  await synced(client, { changes: [change('week', week('Mine'))] })
  const given = await plan(trainer, client, [change('week', week('Theirs'))])
  // The client's phone sends what it shows, seen or not.
  for (const base of [given.seq, 0]) {
    const answer = await synced(client, { changes: [change('week', week('Theirs'), { base })] })
    assert.deepEqual([answer.seq, answer.lost, slot(answer, 'week').author, slot(answer, 'week').was.title], [given.seq, [], 'trainer', 'Mine'])
  }
  assert.equal((await plan(trainer, client, [change('week', week('Theirs'))])).seq, given.seq)
})

test('the client asks for what was before, and the trainer gives it back or says no', async () => {
  const { trainer, client } = await pair()
  await synced(client, { changes: [change('week', week('Mine'))] })
  await plan(trainer, client, [change('week', week('One'))])
  await plan(trainer, client, [change('week', week('Two'))])
  const askBack = async () => {
    const { version } = slot(await training(trainer, client), 'week')
    return synced(client, { asks: [{ key: 'week', ask: true, version }] })
  }
  let asked = await askBack()
  assert.equal(slot(asked, 'week').asked, true)
  assert.equal(title({ value: slot(asked, 'week').was }), 'Mine', 'what the client had, not the trainer’s own step between')
  // No.
  let answer = await plan(trainer, client, [change('week', week('Two'))])
  assert.deepEqual([slot(answer, 'week').asked, title(slot(answer, 'week'))], [false, 'Two'])
  await askBack()
  answer = await plan(trainer, client, [change('week', week('Mine'))])
  // Given back: what was and what is are the same, which the phone shows as no change.
  assert.deepEqual([slot(answer, 'week').asked, title(slot(answer, 'week')), slot(answer, 'week').was.title], [false, 'Mine', 'Mine'])
  assert.ok(answer.log.length >= 4)
})

test('a date as the week says, rest, and dates that have passed', async () => {
  const { trainer, client } = await pair()
  const key = `date:${tomorrow()}`
  let answer = await plan(trainer, client, [change(key, null)])
  assert.deepEqual([slot(answer, key).value, slot(answer, key).as_week, slot(answer, key).was_as_week], [null, false, true])
  answer = await plan(trainer, client, [change(key, null, { as_week: true })])
  assert.equal(slot(answer, key).as_week, true)
  for (const past of [`date:${date(Date.now() - 3 * DAY)}`, `date:${date(Date.now() + 120 * DAY)}`]) {
    const passed = change(past, day())
    answer = await plan(trainer, client, [passed])
    assert.equal(slot(answer, past), undefined, past)
    assert.deepEqual(answer.lost, [passed.id])
  }
})

test('the summary follows the client’s week and both sides’ changes', async () => {
  const { trainer, client } = await pair({ history: true })
  const mon = monday()
  const at = (n, hour = 12) => Date.parse(`${mon}T00:00:00Z`) + n * DAY + hour * 3600_000
  const summary = async () => (await clients(trainer)).items[0].summary
  const first = await synced(client, { changes: [change('week', week())] })
  assert.equal(first.relation, (await clients(trainer)).items[0].relation)
  assert.deepEqual(await summary(), { last_trained: null, week_of: mon, planned: ahead(0b0001001), done: 0, asks: 0 })
  // Monday's, and one of last week.
  const monday_ = workout(at(0), { ended_ms: at(0) + 1000 })
  await synced(client, { workouts: [workout(at(-7)), monday_] })
  assert.deepEqual(await summary(), { last_trained: at(0) + 1000, week_of: mon, planned: ahead(0b0001001, 1), done: 0b0000001, asks: 0 })
  await synced(client, { removed: [{ uid: monday_.uid, started_ms: monday_.started_ms }] })
  assert.equal((await summary()).done, 0)
  // Next week, the phone says so.
  const next = date(Date.parse(mon) + 7 * DAY)
  await synced(client, { week_of: next })
  const then = await summary()
  assert.deepEqual([then.week_of, then.done], [next, 0])
})

const everyDay = () =>
  planFile({
    title: 'Every day',
    days: 7,
    week: [0, 0, 0, 0, 0, 0, 0],
    routines: [{ name: 'All', exercises: [{ id: 'bodyweight-squat', sets: [{ count: 3, reps: [8, 12], rest: 90 }] }] }],
  })

test('a day is not planned if the plan was changed after it, unless it was done', async () => {
  const { trainer, client } = await pair({ history: true })
  const summary = async () => (await clients(trainer)).items[0].summary
  const last = date(Date.parse(monday()) - 7 * DAY)
  const done = workout(Date.parse(`${last}T12:00:00Z`))
  await synced(client, { week_of: last, changes: [change('week', everyDay())], workouts: [done] })
  assert.deepEqual([(await summary()).planned, (await summary()).done], [1, 1], 'all of last week was before')
  await synced(client, { week_of: date(Date.parse(monday()) + 7 * DAY) })
  assert.equal((await summary()).planned, 0x7f)
})

/** As if what was just changed of the week had been changed `at`. */
const movedTo = async (client, at) => {
  await server.behind(client, `UPDATE slots SET at = ${Date.parse(at)} WHERE key = 'week'`)
  // Those written by the clock of this run: the earlier ones were moved already.
  await server.behind(client, `UPDATE changed SET at = ${Date.parse(at)} WHERE at > ${Date.parse('2026-02-01')}`)
}

/** A client of a phone whose midnight began `from`, who did nothing in the week of 5 January 2026. */
async function then(from) {
  const { trainer, client } = await pair()
  const week_of = '2026-01-05'
  await db.prepare('UPDATE coaching SET from_ms = ? WHERE client_id = ?').bind(Date.parse(from), client.id).run()
  await synced(client, { week_of, changes: [change('week', everyDay())] })
  return {
    trainer,
    client,
    week_of,
    /** The planned days, as if the plan had last been changed `at`. */
    planned: async (at) => {
      await movedTo(client, at)
      await synced(client, { week_of })
      return (await clients(trainer)).items[0].summary.planned
    },
  }
}

test('the day of a change is the day on the client’s phone', async () => {
  // Days before the one of the change were not planned: Monday is bit 0.
  const auckland = await then('2026-01-01T00:00:00+13:00')
  assert.equal(await auckland.planned('2026-01-07T08:00:00+13:00'), 0x7c, 'Wednesday morning')
  const angeles = await then('2026-01-01T00:00:00-08:00')
  assert.equal(await angeles.planned('2026-01-06T17:00:00-08:00'), 0x7e, 'Tuesday afternoon')
  const india = await then('2026-01-01T00:00:00+05:30')
  assert.equal(await india.planned('2026-01-07T02:00:00+05:30'), 0x7c, 'Wednesday night')
  // Sharing began before the clocks were changed.
  const winter = await then('2025-07-01T00:00:00+12:00')
  assert.equal(await winter.planned('2026-01-06T22:30:00+13:00'), 0x7e)
  assert.equal(await winter.planned('2026-01-07T01:30:00+13:00'), 0x7c)
  const summer = await then('2026-01-01T00:00:00+13:00')
  assert.equal(await summer.planned('2026-01-06T22:30:00+12:00'), 0x7e)
  assert.equal(await summer.planned('2026-01-07T01:30:00+12:00'), 0x7c)
})

const otherFriday = () =>
  planFile({
    title: 'Every day',
    days: 7,
    week: [0, 0, 0, 0, 1, 0, 0],
    routines: ['All', 'Friday'].map((name) => ({ name, exercises: [{ id: 'bodyweight-squat', sets: [{ count: 3, reps: [8, 12], rest: 90 }] }] })),
  })

test('a change of one day of the week leaves the other days planned', async () => {
  for (const who of ['trainer', 'client']) {
    const one = await then('2026-01-01T00:00:00Z')
    await one.planned('2026-01-01T00:00:00Z')
    const changes = [change('week', otherFriday())]
    if (who === 'trainer') await plan(one.trainer, one.client, changes)
    else await synced(one.client, { week_of: one.week_of, changes })
    assert.equal(await one.planned('2026-01-07T08:00:00Z'), 0x7f, `${who}, on Wednesday`)
    assert.equal(await one.planned('2026-01-10T08:00:00Z'), 0x6f, `${who}, on Saturday`)
  }
})

test('a day added after it had passed is still not planned after a later change', async () => {
  const { trainer, client } = await pair()
  const week_of = '2026-01-05'
  await db.prepare('UPDATE coaching SET from_ms = ? WHERE client_id = ?').bind(Date.parse('2026-01-01T00:00:00Z'), client.id).run()
  /** A week that trains on `days` alone, Monday being 0, as changed `at`. */
  const change_to = async (days, at) => {
    const plan = planFile({
      title: 'Some days',
      days: days.length,
      week: [0, 1, 2, 3, 4, 5, 6].map((day) => (days.includes(day) ? 0 : null)),
      routines: [{ name: 'All', exercises: [{ id: 'bodyweight-squat', sets: [{ count: 3, reps: [8, 12], rest: 90 }] }] }],
    })
    await synced(client, { week_of, changes: [change('week', plan)] })
    await movedTo(client, at)
  }
  await change_to([4], '2026-01-01T00:00:00Z')
  await change_to([0, 4], '2026-01-07T08:00:00Z')
  await change_to([0, 4, 5], '2026-01-07T08:01:00Z')
  await synced(client, { week_of })
  assert.equal((await clients(trainer)).items[0].summary.planned, 0b0110000, 'Friday and Saturday')
})

test('the list says which days a client asks to have back', async () => {
  const { trainer, client } = await pair()
  const asks = async () => (await clients(trainer)).items[0].summary.asks
  const first = await synced(client, { changes: [change('week', week())] })
  assert.equal(await asks(), 0)
  // Monday and Thursday had the workout: the trainer takes it from Monday.
  const without = week()
  without.week = [null, null, null, 0, null, null, null]
  without.days = 1
  const changed = await plan(trainer, client, [change('week', without, { base: slot(first, 'week').version })])
  await synced(client, { asks: [{ key: 'week', ask: true, version: slot(changed, 'week').version }] })
  assert.equal(await asks(), 0x80 | 1)
  assert.ok((await clients(trainer)).items[0].summary.planned < 0x80)
  // The trainer keeps the change.
  await plan(trainer, client, [change('week', without)])
  assert.equal(await asks(), 0)
  const key = `date:${tomorrow()}`
  const dated = await plan(trainer, client, [change(key, day())])
  await synced(client, { asks: [{ key, ask: true, version: slot(dated, key).version }] })
  assert.equal(await asks(), 0x80 | (1 << ((new Date(Date.now() + DAY).getUTCDay() + 6) % 7)))
})

test('an ask for a day before yesterday is over', async () => {
  const { trainer, client } = await pair()
  const asks = async () => (await clients(trainer)).items[0].summary.asks
  const key = `date:${tomorrow()}`
  const dated = await plan(trainer, client, [change(key, day())])
  await synced(client, { asks: [{ key, ask: true, version: slot(dated, key).version }] })
  // As it stands days later, once the trainer has opened the client: the list is from then.
  const moved = async (days) => {
    await server.behind(client, `UPDATE slots SET key = 'date:${date(Date.now() - days * DAY)}' WHERE key >= 'date:'`)
    await training(trainer, client)
  }
  await moved(1)
  assert.ok((await asks()) > 0, 'yesterday can still be changed back')
  await moved(2)
  assert.equal(await asks(), 0)
})

test('body weight from before the first day is neither kept nor given', async () => {
  const { trainer, client } = await pair({ weight: true })
  const now = { at_ms: Date.now(), grams: 70_000 }
  await synced(client, { weights: [{ at_ms: Date.now() - 30 * DAY, grams: 90_000 }, now] })
  assert.deepEqual((await training(trainer, client)).weights, [now])
  assert.deepEqual((await stored(client)).weights.map((w) => ({ ...w })), [now])
  // What an older service kept goes with the next sending, whatever it holds.
  await server.behind(client, 'INSERT INTO weights (at_ms, grams) VALUES (5, 90000)')
  assert.deepEqual((await training(trainer, client)).weights, [now])
  assert.deepEqual((await stored(client)).weights.map((w) => ({ ...w })), [now], 'gone with the reading')
  await synced(client, {})
  assert.deepEqual((await stored(client)).weights.map((w) => ({ ...w })), [now])
})

test('a trainer’s change shows in the list’s planned days', async () => {
  const { trainer, client } = await pair()
  await synced(client, { changes: [change('week', week())] })
  const last = date(Date.parse(monday()) + 6 * DAY)
  await plan(trainer, client, [change(`date:${last}`, day())])
  assert.equal((await clients(trainer)).items[0].summary.planned, ahead(0b1001001))
})

test('30 clients are listed in two pages, with what each has done', async () => {
  const trainer = await person('Busy')
  const all = []
  for (let i = 0; i < 30; i++) {
    const two = await pair({}, trainer, await person(`Client ${i}`))
    await synced(two.client, { changes: [change('week', week())], workouts: i % 2 ? [workout()] : [] })
    all.push(two.client.id)
  }
  const first = await clients(trainer)
  const second = await clients(trainer, first.next)
  assert.deepEqual([first.items.length, second.items.length, second.next, first.active], [20, 10, null, 30])
  assert.deepEqual([...first.items, ...second.items].map((c) => c.person.id), all)
  assert.equal([...first.items, ...second.items].filter((c) => c.summary.last_trained).length, 15)
})

test('ten years of workouts are shared, and read back page by page', async (t) => {
  const { trainer, client } = await pair({ history: true })
  const sets = Array.from({ length: 4 }, () => ({ type: 'normal', reps: 8, weight_g: 80_000 }))
  const exercises = Array.from({ length: 6 }, (_, i) => ({ id: `exercise-number-${i}`, name: `Exercise number ${i}`, sets }))
  const all = Array.from({ length: 2080 }, (_, i) => workout(Date.now() - (2080 - i) * 1.75 * DAY, { exercises }))
  let requests = 0
  for (let i = 0; i < all.length; i += 50) {
    const answer = await sync(client, { workouts: all.slice(i, i + 50) })
    if (answer.code === 'daily_limit') {
      // The phone goes on the next day.
      assert.equal(i, 2000)
      await db.prepare('UPDATE coach_sent SET day = day - 1').run()
      i -= 50
      continue
    }
    assert.equal(answer.status, 200)
    requests++
  }
  let after = 0
  const seen = new Set()
  for (;;) {
    const page = await logged(trainer, client, after)
    page.items.forEach((item) => seen.add(item.uid))
    after = page.after
    if (!page.more) break
  }
  assert.equal(seen.size, 2080)
  assert.equal(requests, 42)
  const size = (await stored(client)).workouts.reduce((n, row) => n + row.body.length, 0)
  t.diagnostic(`10 years: ${requests} requests, ${Math.round(size / 1024)} KiB of workouts`)
})

test('what cannot be is refused, whole', async () => {
  const { trainer, client } = await pair()
  const bad = async (body) => assert.equal((await sync(client, body)).code, 'bad_request', JSON.stringify(body).slice(0, 120))
  const good = workout()
  await bad({ week_of: 'today' })
  await bad({ week_of: '2026-12-31' })
  await bad({ v: 2 })
  await bad({ workouts: [good, { ...workout(), uid: 'x' }] })
  await bad({ workouts: [{ ...workout(), date: date(Date.now() - 9 * DAY) }] })
  await bad({ workouts: [{ ...workout(), name: 'n'.repeat(101) }] })
  await bad({ workouts: [{ ...workout(), exercises: Array(41).fill({ id: 'a', name: 'a', sets: [] }) }] })
  await bad({ workouts: Array(51).fill(good) })
  await bad({ weights: [{ at_ms: 1, grams: -1 }] })
  await bad({ changes: Array(21).fill(change('week', null)) })
  await bad({ changes: [change('month', week())] })
  await bad({ changes: [change('date:2026-13-01', day())] })
  await bad({ changes: [{ ...change('week', week()), id: 'short' }] })
  assert.equal((await sync(client, { changes: [change('week', { title: 'no' })] })).code, 'bad_plan')
  const two = { ...day(), routines: [day().routines[0], day('Other').routines[0]] }
  assert.equal((await sync(client, { changes: [change(`date:${tomorrow()}`, two)] })).code, 'bad_plan', 'a date takes one routine')
  assert.equal((await call('POST', '/v1/coach/sync', { token: client.token, raw: 'x'.repeat(300_000) })).code, 'too_large')
  assert.equal((await call('PUT', `/v1/clients/${client.id}/plan`, { token: trainer.token, raw: '{}' })).code, 'bad_request')
  await bad({ changes: [change('week', week())], workouts: [{ ...good, uid: 'x' }] })
  await bad({ changes: [change('week', week())], weights: [{ at_ms: 1, grams: -1 }] })
  assert.deepEqual((await logged(trainer, client)).items, [], 'nothing of a refused request is stored')
  assert.deepEqual((await training(trainer, client)).slots, [])
  // Unknown fields are ignored.
  await synced(client, { extra: 1, workouts: [{ ...good, mood: 'fine' }] })
})

test('the object refuses a relation that has ended or been replaced, and sharing that was changed', async () => {
  const space = await mf.getDurableObjectNamespace('COACH')
  const name = hex()
  const object = space.get(space.idFromName(name))
  const head = (more) => ({ n: 100, rev: 1, from_ms: 0, history: false, weight: true, notes: false, trainer: false, ...more })
  const body = JSON.stringify({ relation: '100', week_of: monday(), weights: [{ at_ms: 1, grams: 70_000 }] })
  const held = async () => (await stored({ id: name })).weights.length
  const send = async (op, more, sent) => {
    const response = await object.fetch(`http://coach/${op}`, { method: 'POST', headers: { 'x-head': JSON.stringify(head(more)) }, body: sent })
    await response.arrayBuffer()
    return response.status
  }
  assert.equal(await send('sync', {}, body), 200)
  assert.equal(await send('sync', { n: 99 }, body), 410, 'an older relation')
  assert.equal(await send('read', { rev: 2, weight: false }), 200)
  assert.equal(await send('sync', {}, body), 409, 'sharing from before the change')
  assert.equal(await send('end', { rev: 2 }), 200)
  assert.equal(await send('sync', { rev: 2 }, body), 410, 'a write that waited while it ended')
  assert.equal(await send('read', { rev: 2 }), 410)
  assert.equal(await send('sync', { n: 101 }, body), 200, 'a new relation')
  assert.equal(await send('end', { n: 100 }), 200)
  assert.equal(await held(), 1, 'a late end of the old one leaves the new one')
  assert.equal(await send('read', { n: 102 }), 200)
  assert.equal(await held(), 0, 'nothing passes to the next relation, also when the last was never ended here')
})

test('a finished workout writes one row in D1 for the limit, one for the summary and two in the object', async (t) => {
  const { trainer, client } = await pair()
  const notes = () => db.prepare('SELECT count(*) AS n FROM writes WHERE account_id = ?').bind(client.id).first('n')
  const before = await notes()
  await synced(client, { changes: [change('week', week())], workouts: [workout(Date.now() - 2000_000)] })
  const space = await mf.getDurableObjectNamespace('COACH')
  const object = space.get(space.idFromName(client.id))
  const row = await db.prepare('SELECT * FROM coaching WHERE client_id = ?').bind(client.id).first()
  const head = { n: row.n, rev: row.rev, from_ms: row.from_ms, history: false, weight: false, notes: false, trainer: false }
  const one = workout()
  const send = async (workouts) => {
    const response = await object.fetch('http://coach/sync', {
      method: 'POST',
      headers: { 'x-head': JSON.stringify(head) },
      body: JSON.stringify({ relation: String(row.n), week_of: monday(), since: 1e9, workouts }),
    })
    const rows = { written: Number(response.headers.get('x-written')), read: Number(response.headers.get('x-read')) }
    const summary = JSON.parse(response.headers.get('x-summary'))
    await response.arrayBuffer()
    return { rows, summary }
  }
  // Once after each change of the plan, that the phone has it is noted.
  await send([])
  const first = await send([one])
  assert.equal(first.rows.written, 2)
  assert.equal((await send([one])).rows.written, 0, 'sent again')
  t.diagnostic(`object: ${JSON.stringify(first.rows)}`)
  const written = await db.prepare('UPDATE coaching SET last_ms = 1, week_of = ?, planned = 1, done = 1 WHERE client_id = ?').bind(monday(), client.id).run()
  assert.equal(written.meta.rows_written, 1)
  assert.equal(await notes(), before, 'a sync notes nothing')
})

test('the history, the weights and the store are bounded', async () => {
  const { trainer, client } = await pair({ weight: true })
  for (let i = 0; i < 6; i++) await synced(client, { changes: Array.from({ length: 20 }, () => change('week', week(hex(4)))) })
  const since = Date.now() - 1000_000
  for (let i = 0; i < 6; i++) await synced(client, { weights: Array.from({ length: 100 }, (_, j) => ({ at_ms: since + i * 100 + j, grams: 70_000 })) })
  const held = await stored(client)
  assert.deepEqual([held.log.length, held.weights.length, held.slots.length], [100, 500, 1])
  assert.equal(Math.min(...held.weights.map((w) => w.at_ms)), since + 100, 'the latest are kept')
  const seen = await training(trainer, client)
  assert.deepEqual([seen.log.length, seen.weights.length], [100, 100])

  // 40 MB, filled as fast as requests can.
  const set = { type: 'normal', reps: 10_000, weight_g: 2_000_000, seconds: 86_400, metres: 1_000_000 }
  const heavy = () => workout(Date.now() - 3000_000, { exercises: Array.from({ length: 25 }, () => ({ id: 'e'.repeat(80), name: '\u0939'.repeat(100), sets: [set, set, set, set, set] })) })
  let answer
  let requests = 0
  do {
    await server.db.prepare('UPDATE accounts SET writes_today = 0 WHERE id = ?').bind(client.id).run()
    await server.db.prepare('DELETE FROM coach_sent').run()
    answer = await sync(client, { workouts: Array.from({ length: 10 }, heavy) })
    requests++
  } while (answer.status === 200 && requests < 400)
  assert.equal(answer.code, 'too_many', `after ${requests} requests`)
  assert.ok(requests > 100, `${requests}`)
})

test('the daily job empties a store that could not be emptied, and removes invitations that ran out', async () => {
  const { trainer, client } = await pair()
  await synced(client, { workouts: [workout()] })
  // As if the call to the object had failed after the database was written.
  await db.prepare('DELETE FROM coaching WHERE client_id = ?').bind(client.id).run()
  assert.equal((await stored(client)).workouts.length, 1)
  const { code } = await ok('POST', '/v1/coach/invites', { token: trainer.token, body: {} })
  await db.prepare('UPDATE coach_invites SET expires_at = 1 WHERE code = ?').bind(code).run()
  await server.daily()
  assert.deepEqual((await stored(client)).workouts, [])
  assert.equal(await db.prepare('SELECT count(*) AS n FROM coach_wipe').first('n'), 0)
  assert.equal(await db.prepare('SELECT count(*) AS n FROM coach_invites WHERE code = ?').bind(code).first('n'), 0)
})

test('the day accepted on is the phone’s today', async () => {
  const [trainer, client] = [await person(), await person()]
  const { code } = await server.invite(trainer)
  for (const from_ms of [Date.now() - 3 * DAY, Date.now() + DAY, 0]) {
    assert.equal((await server.accept(client, code, { from_ms })).code, 'bad_request', `${from_ms}`)
  }
})

test('the largest workout there can be fits one request', async () => {
  const { trainer, client } = await pair({ notes: true })
  const long = (n) => '\u{1F4AA}'.repeat(n)
  const set = { type: 'failure', reps: 10_000, weight_g: 2_000_000, seconds: 86_400, metres: 1_000_000 }
  const most = workout(Date.now() - 3000_000, {
    name: long(100),
    notes: long(1000),
    exercises: Array.from({ length: 40 }, () => ({ id: 'e'.repeat(80), name: long(100), notes: long(1000), sets: Array(5).fill(set) })),
  })
  await synced(client, { workouts: [most] })
  assert.equal((await logged(trainer, client)).items[0].workout.exercises[39].notes, long(1000))
})

test('turning notes on during a week does not unplan its earlier days', async () => {
  const { trainer, client } = await pair()
  const week_of = '2026-01-05'
  await db.prepare('UPDATE coaching SET from_ms = ? WHERE client_id = ?').bind(Date.parse('2026-01-01T00:00:00Z'), client.id).run()
  const plan = (notes) =>
    planFile({
      title: 'Two days',
      days: 2,
      week: [0, null, null, null, 0, null, null],
      routines: [{ name: 'All', exercises: [{ id: 'bodyweight-squat', ...notes, sets: [{ count: 3, reps: [8, 12], rest: 90 }] }] }],
    })
  await synced(client, { week_of, changes: [change('week', plan({}))] })
  await movedTo(client, '2026-01-01T00:00:00Z')
  await server.share(client, { notes: true })
  await synced(client, { week_of, changes: [change('week', plan({ notes: 'slow' }))] })
  await movedTo(client, '2026-01-07T08:00:00Z')
  await synced(client, { week_of })
  assert.equal((await clients(trainer)).items[0].summary.planned, 0b0010001, 'Monday and Friday')
})
