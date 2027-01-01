// Planned workouts: a team workout with a day. Who may ask whom, what a change does to the answers,
// and that nothing tells a person why they are not let in.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { meetServer, DAY, HOUR, hex, routine } from './meet_harness.mjs'

const server = await meetServer()
const { db, ok, call, person, friends, ask, make, inbox, look, answer, start, byId, count, daily, account, follow } = server

const notThere = async (answered, why) => {
  const { status, json } = await answered
  assert.deepEqual([status, json?.error], [404, { code: 'not_found', message: 'There is nothing here' }], why)
}
const refused = async (answered, code, why) => assert.equal((await answered).code, code, why)

/** A meet's entry for `who` in what `asker` is told. */
const entry = (meet, who) => meet.people.find((p) => p.id === who.id)

test('a host asks a friend, who sees it, opens it and answers', async () => {
  const [host, guest] = await friends('Anu', 'Vishnu')
  const starts = [[Date.now() + 2 * DAY, 330]]
  const made = await make(host, { starts, people: [guest.id] })
  assert.deepEqual(
    [made.host.id, made.starts, made.every, made.version, made.plan_version, made.title, made.code.length],
    [host.id, starts, false, 1, 1, 'Push together', 9],
  )
  assert.equal(made.plan.routines[0].name, 'Day one')
  assert.deepEqual(made.people.map((p) => [p.name, p.answer]), [['Vishnu', 'new']])

  const asked = await inbox(guest)
  assert.equal(asked.meets.length, 1)
  assert.ok(Math.abs(asked.now - Date.now()) < 60_000)
  assert.equal(asked.more, false)
  const [one] = asked.meets
  assert.deepEqual([one.host.name, one.title, one.code, one.plan], ['Anu', 'Push together', undefined, undefined])
  assert.equal(entry(one, guest).answer, 'new')

  const opened = await ok('GET', `/v1/meets/${made.id}`, { token: guest.token })
  assert.equal(entry(opened, guest).answer, 'seen')
  assert.equal(opened.plan.routines.length, 1)
  assert.equal(entry((await inbox(host)).meets[0], guest).answer, 'seen')

  const said = await answer(guest, made.id, { answer: 'yes', version: 1 })
  assert.equal(said.status, 200, JSON.stringify(said.json))
  assert.equal(entry((await inbox(host)).meets[0], guest).answer, 'yes')
  // Changed their mind.
  await answer(guest, made.id, { answer: 'no', version: 1 })
  assert.equal(entry((await inbox(host)).meets[0], guest).answer, 'no')
})

test('only friends are asked by name, both of age, and one refusal stores nothing', async () => {
  const [host, guest] = await friends()
  const stranger = await person()
  const followed = await person()
  await ok('PUT', `/v1/follows/${followed.id}`, { token: host.token })
  const before = await count('meets')
  for (const who of [stranger.id, followed.id, hex()]) {
    await notThere(ask(host, { people: [guest.id, who] }), who)
  }
  await refused(ask(host, { people: [host.id] }), 'bad_request')
  assert.equal(await count('meets'), before)
  assert.equal((await inbox(guest)).meets.length, 0)

  const child = await account({ born: { year: new Date().getFullYear() - 17, month: 1 } })
  await refused(ask(child), 'adults_only')
  await refused(look(child, 'ABCDEFGHJ'), 'adults_only')
  assert.deepEqual((await inbox(child)).meets, [])
  await refused(ask(await account()), 'name_needed')
})

test('to anyone not asked there is nothing, and nobody but the host changes it', async () => {
  const [host, guest] = await friends()
  const stranger = await person()
  const made = await make(host, { people: [guest.id] })
  const at = made.starts[0][0]
  for (const id of [made.id, hex()]) {
    await notThere(call('GET', `/v1/meets/${id}`, { token: stranger.token }))
    await notThere(answer(stranger, id, { answer: 'yes', version: 1 }))
    await notThere(answer(stranger, id, { answer: 'yes', version: 7 }))
    await notThere(start(stranger, id, at))
    await notThere(call('DELETE', `/v1/meets/${id}`, { token: stranger.token }))
  }
  await notThere(call('DELETE', `/v1/meets/${made.id}`, { token: guest.token }))
  await notThere(ask(guest, { id: made.id, version: 1 }))
  await notThere(ask(stranger, { id: made.id }))
  await notThere(answer(host, made.id, { answer: 'no', version: 1 }))
  assert.equal((await inbox(guest)).meets.length, 1)
})

test('by its code whoever holds it is let in, up to seven', async () => {
  const [host, guest] = await friends('Host')
  const made = await make(host, { people: [guest.id] })
  const code = `${made.code.slice(0, 3)} ${made.code.slice(3, 6)}-${made.code.slice(6)}`.toLowerCase()
  const comer = await person('Comer')
  const seen = await look(comer, code)
  assert.equal(seen.status, 200, JSON.stringify(seen.json))
  assert.deepEqual(
    [seen.json.id, seen.json.host.name, seen.json.version, seen.json.plan.routines.length, seen.json.people],
    [made.id, 'Host', 1, 1, undefined],
  )
  // Looking is not coming.
  assert.equal((await inbox(comer)).meets.length, 0)
  // By the id alone it is not there for them.
  await notThere(answer(comer, made.id, { answer: 'yes', version: 1 }))
  await notThere(answer(comer, made.id, { answer: 'yes', version: 1, code: 'ABCDEFGHJ' }))
  const said = await answer(comer, made.id, { answer: 'yes', version: 1, code })
  assert.equal(said.status, 200, JSON.stringify(said.json))
  assert.equal(entry(said.json, comer).answer, 'yes')
  assert.equal((await inbox(comer)).meets.length, 1)

  for (let i = 0; i < 5; i++) {
    assert.equal((await answer(await person(), made.id, { answer: 'yes', version: 1, code })).status, 200)
  }
  const late = await person()
  await notThere(look(late, code))
  await notThere(answer(late, made.id, { answer: 'yes', version: 1, code }))
  await notThere(look(late, 'ABCDEFGHJ'))
  // Who is in still looks.
  assert.equal((await look(comer, code)).status, 200)
  await refused(ask(host, { id: made.id, version: 1, people: [(await friendOf(host)).id] }), 'too_many')
})

async function friendOf(host) {
  const other = await person()
  await follow(host, other)
  return other
}

test('looking is counted with the tries at team codes', async () => {
  const guesser = await person()
  for (let i = 0; i < 40; i++) await notThere(look(guesser, 'ABCDEFGHJ'))
  await refused(look(guesser, 'ABCDEFGHJ'), 'daily_limit')
  await refused(call('POST', '/v1/teams/look', { token: guesser.token, body: { code: 'ABCDEFGH' } }), 'daily_limit')
})

test('a new day or time asks everybody again, and an old answer is refused', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { people: [guest.id] })
  await answer(guest, made.id, { answer: 'yes', version: 1 })
  const later = [[made.starts[0][0] + HOUR, 330]]
  const changed = await make(host, { id: made.id, starts: later, people: [], version: 1 })
  assert.deepEqual([changed.version, changed.starts, entry(changed, guest).answer], [2, later, 'new'])
  const old = await answer(guest, made.id, { answer: 'yes', version: 1 })
  assert.deepEqual([old.status, old.code], [409, 'changed'])
  assert.equal(entry((await inbox(host)).meets[0], guest).answer, 'new')
  assert.equal((await answer(guest, made.id, { answer: 'yes', version: 2 })).status, 200)

  // Only the workout: the answer stays.
  const other = routine({ title: 'Pull', routines: [{ name: 'Pull', exercises: [{ id: 'bodyweight-squat', sets: [{ count: 3, reps: [5, 8], rest: 90 }] }] }] })
  const renamed = await make(host, { id: made.id, starts: later, plan: other, version: 2 })
  assert.deepEqual([renamed.version, renamed.plan_version, renamed.title, entry(renamed, guest).answer], [2, 2, 'Pull', 'yes'])
  // The same again changes nothing.
  const same = await make(host, { id: made.id, starts: later, plan: other, version: 2 })
  assert.deepEqual([same.version, same.plan_version], [2, 2])
  // The host's other phone, which has not heard of the change.
  await refused(ask(host, { id: made.id, starts: made.starts, version: 1 }), 'changed')
})

test('what comes twice or late does nothing twice', async () => {
  const [host, guest] = await friends()
  const id = hex()
  const starts = [[Date.now() + DAY, 0]]
  const writeId = hex()
  await make(host, { id, starts, people: [guest.id] }, { writeId })
  await make(host, { id, starts, people: [guest.id] }, { writeId })
  // Made again under another write: it is there already, and stays as it is.
  const again = await make(host, { id, starts: [[starts[0][0] + HOUR, 0]] })
  assert.deepEqual([again.starts, again.version, again.people.length], [starts, 1, 1])
  const said = hex()
  await answer(guest, id, { answer: 'yes', version: 1 }, said)
  await answer(guest, id, { answer: 'no', version: 1 })
  // The first, arriving once more.
  await answer(guest, id, { answer: 'yes', version: 1 }, said)
  assert.equal(entry((await inbox(host)).meets[0], guest).answer, 'no')
})

test('a weekly one gets later dates without asking again', async () => {
  const [host, guest] = await friends()
  // The first is over.
  const first = Date.now() - 7 * HOUR
  const dates = (from, n) => Array.from({ length: n }, (_, i) => [first + (from + i) * 7 * DAY, 60])
  const made = await make(host, { starts: dates(0, 4), every: true, people: [guest.id] })
  await answer(guest, made.id, { answer: 'yes', version: 1 })
  const more = await make(host, { id: made.id, starts: dates(1, 7), every: true, version: 1 })
  assert.deepEqual([more.version, more.starts.length, more.last_start, entry(more, guest).answer], [1, 7, first + 49 * DAY, 'yes'])
  // One of them at another time is a change.
  const moved = dates(1, 7)
  moved[2] = [moved[2][0] + HOUR, 60]
  const changed = await make(host, { id: made.id, starts: moved, every: true, version: 1 })
  assert.deepEqual([changed.version, entry(changed, guest).answer], [2, 'new'])
  // No longer every week: they agreed to something else.
  const once = await make(host, { id: made.id, starts: [moved[0]], every: false, version: 2 })
  assert.equal(once.version, 3)
})

test('one date of a weekly one is moved alone: nobody is asked again, and a skip goes with it', async () => {
  const [host, guest] = await friends()
  const starts = [1, 8, 15].map((d) => [Date.now() + d * DAY, 0])
  const made = await make(host, { starts, every: true, people: [guest.id] })
  await answer(guest, made.id, { answer: 'yes', version: 1 })
  await answer(guest, made.id, { answer: 'no', version: 1, start: starts[1][0] })
  const to = [starts[1][0] + DAY, 0]
  const moving = { id: made.id, starts: [starts[0], to, starts[2]], every: true, version: 1, plan_version: 1, moving: starts[1][0] }
  const writeId = hex()
  const moved = await make(host, moving, { writeId })
  assert.deepEqual([moved.version, moved.plan_version, moved.starts, moved.last_start], [1, 2, [starts[0], to, starts[2]], starts[2][0]])
  assert.deepEqual([entry(moved, guest).answer, entry(moved, guest).skipped], ['yes', [to[0]]])
  // Sent again it is done already; from a phone that has not heard of it, it is refused.
  assert.equal((await make(host, moving, { writeId })).plan_version, 2)
  await refused(ask(host, { ...moving, plan_version: 1 }), 'changed')
  // The last date is what later ones are counted from: it cannot go past it, nor be moved itself.
  const past = { id: made.id, every: true, version: 1, plan_version: 2 }
  await refused(ask(host, { ...past, starts: [starts[0], starts[2], [starts[2][0] + DAY, 0]], moving: to[0] }), 'bad_request')
  await refused(ask(host, { ...past, starts: [starts[0], to, [starts[2][0] - DAY / 24, 0]], moving: starts[2][0] }), 'bad_request')
  // Nor two at once, nor a date it does not have.
  await refused(ask(host, { ...past, starts: [[starts[0][0] + 1, 0], [to[0] + 1, 0], starts[2]], moving: to[0] }), 'bad_request')
  await refused(ask(host, { ...past, starts: [starts[0], [to[0] + 1, 0], starts[2]], moving: to[0] + 5 }), 'bad_request')
  assert.deepEqual((await inbox(host)).meets[0].starts, [starts[0], to, starts[2]])
})

test('who is in a date’s team workout is said with it, to those asked', async () => {
  const [host, guest] = await friends()
  const starts = [[Date.now() + HOUR, 0]]
  const made = await make(host, { starts, people: [guest.id] })
  assert.equal((await inbox(guest)).meets[0].started, undefined)
  assert.equal((await start(host, made.id, starts[0][0])).status, 200)
  assert.deepEqual((await inbox(guest)).meets[0].started, [[starts[0][0], host.id]])
})

test('one date is skipped, by a guest for themselves and by the host for all', async () => {
  const [host, guest] = await friends()
  const starts = [1, 8, 15].map((d) => [Date.now() + d * DAY, 0])
  const made = await make(host, { starts, every: true, people: [guest.id] })
  const second = starts[1][0]
  await answer(guest, made.id, { answer: 'yes', version: 1 })
  const skipped = await answer(guest, made.id, { answer: 'no', version: 1, start: second })
  assert.deepEqual([entry(skipped.json, guest).answer, entry(skipped.json, guest).skipped], ['yes', [second]])
  await answer(guest, made.id, { answer: 'no', version: 1, start: second })
  assert.deepEqual(entry((await inbox(host)).meets[0], guest).skipped, [second])
  const back = await answer(guest, made.id, { answer: 'yes', version: 1, start: second })
  assert.equal(entry(back.json, guest).skipped, undefined)
  await notThere(answer(guest, made.id, { answer: 'no', version: 1, start: second + 1 }))

  await ok('DELETE', `/v1/meets/${made.id}?start=${second}`, { token: host.token })
  await ok('DELETE', `/v1/meets/${made.id}?start=${second}`, { token: host.token })
  const [left] = (await inbox(guest)).meets
  assert.deepEqual([left.starts, left.version, left.last_start], [[starts[0], starts[2]], 1, starts[2][0]])

  // The one date of one that is not weekly takes it all.
  const once = await make(host, { people: [guest.id] })
  await ok('DELETE', `/v1/meets/${once.id}?start=${once.starts[0][0]}`, { token: host.token })
  assert.equal((await inbox(guest)).meets.length, 1)
})

test('a cancelled one is gone for everyone and does not come back', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { people: [guest.id] })
  await ok('DELETE', `/v1/meets/${made.id}`, { token: host.token })
  await ok('DELETE', `/v1/meets/${made.id}`, { token: host.token })
  assert.deepEqual([(await inbox(host)).meets, (await inbox(guest)).meets], [[], []])
  for (const who of [host, guest]) await notThere(call('GET', `/v1/meets/${made.id}`, { token: who.token }))
  await notThere(answer(guest, made.id, { answer: 'yes', version: 1 }))
  await notThere(look(await person(), made.code))
  await notThere(start(guest, made.id, made.starts[0][0]))
  // A change that waited on a phone.
  await notThere(ask(host, { id: made.id, version: 1 }))
  await notThere(ask(host, { id: made.id }))
  // Nothing of it is kept but that it was cancelled.
  const row = await db.prepare('SELECT plan FROM meets WHERE id = ?').bind(made.id).first()
  assert.equal(row.plan, '')
  assert.equal(await db.prepare('SELECT count(*) AS n FROM meet_people WHERE meet_id = ?').bind(made.id).first('n'), 0)
})

test('the host takes someone out, and the code they may hold stops working', async () => {
  const [host, guest] = await friends()
  const other = await friendOf(host)
  const made = await make(host, { people: [guest.id, other.id] })
  const changed = await make(host, { id: made.id, remove: [guest.id], version: 1 })
  assert.deepEqual(changed.people.map((p) => p.id), [other.id])
  assert.notEqual(changed.code, made.code)
  assert.equal(changed.version, 1)
  assert.equal((await inbox(guest)).meets.length, 0)
  await notThere(look(guest, made.code))
  // Nobody to take out: the code stays.
  const same = await make(host, { id: made.id, remove: [guest.id], version: 1 })
  assert.equal(same.code, changed.code)
})

test('a block takes each out of the other’s plans at once, and guests do not see each other', async () => {
  const [host, guest] = await friends('Anu', 'Vishnu')
  const theirs = await make(host, { people: [guest.id] })
  const mine = await make(guest, { people: [host.id] })
  await ok('PUT', `/v1/blocks/${guest.id}`, { token: host.token })
  assert.deepEqual([(await inbox(host)).meets.map((m) => m.people), (await inbox(guest)).meets.map((m) => m.people)], [[[]], [[]]])
  assert.equal((await inbox(guest)).meets[0].id, mine.id)
  await notThere(call('GET', `/v1/meets/${theirs.id}`, { token: guest.token }))
  await notThere(look(guest, theirs.code))
  await notThere(answer(guest, theirs.id, { answer: 'yes', version: 1, code: theirs.code }))
  await notThere(look(host, mine.code))

  const [third, one] = await friends('Third', 'One')
  const two = await friendOf(third)
  const both = await make(third, { people: [one.id, two.id] })
  await ok('PUT', `/v1/blocks/${two.id}`, { token: one.token })
  assert.deepEqual((await inbox(one)).meets[0].people.map((p) => p.id), [one.id])
  assert.deepEqual((await inbox(two)).meets[0].people.map((p) => p.id), [two.id])
  assert.equal((await ok('GET', `/v1/meets/${both.id}`, { token: third.token })).people.length, 2)
})

test('others do not learn who has looked', async () => {
  const [host, guest] = await friends()
  const other = await friendOf(host)
  const made = await make(host, { people: [guest.id, other.id] })
  await ok('GET', `/v1/meets/${made.id}`, { token: other.token })
  // Whether someone has looked is the host's alone.
  assert.equal(entry((await inbox(guest)).meets[0], other).answer, 'seen')
  const third = await friendOf(host)
  await make(host, { id: made.id, people: [third.id], version: 1 })
  assert.equal(entry((await inbox(guest)).meets[0], third).answer, 'seen')
  assert.equal(entry((await inbox(host)).meets[0], third).answer, 'new')
  assert.equal((await inbox(guest)).meets[0].people.length, 3)
})

test('whoever stops following takes each out of what the other planned, and the code is a new one', async () => {
  for (const who of [0, 1]) {
    const two = await friends()
    const [host, guest] = two
    const other = await friendOf(host)
    const theirs = await make(host, { people: [guest.id, other.id] })
    const mine = await make(guest, { people: [host.id] })
    await ok('DELETE', `/v1/follows/${two[1 - who].id}`, { token: two[who].token })
    const seen = await inbox(host)
    assert.deepEqual(seen.meets.find((m) => m.id === theirs.id).people.map((p) => p.id), [other.id])
    assert.notEqual(seen.meets.find((m) => m.id === theirs.id).code, theirs.code)
    assert.equal(seen.meets.some((m) => m.id === mine.id), false)
    assert.deepEqual((await inbox(guest)).meets.map((m) => [m.id, m.people]), [[mine.id, []]])
    await notThere(look(guest, theirs.code))
  }
})

test('blocking someone who came by code makes a new code', async () => {
  const [host, comer] = [await person(), await person()]
  const made = await make(host)
  await answer(comer, made.id, { answer: 'yes', version: 1, code: made.code })
  await ok('PUT', `/v1/blocks/${comer.id}`, { token: host.token })
  const [left] = (await inbox(host)).meets
  assert.deepEqual(left.people, [])
  assert.notEqual(left.code, made.code)
})

test('a host’s other phone does not undo a date taken out or a new workout', async () => {
  const [host, guest] = await friends()
  const starts = [1, 8, 15].map((d) => [Date.now() + d * DAY, 0])
  const made = await make(host, { starts, every: true, people: [guest.id] })
  await ok('DELETE', `/v1/meets/${made.id}?start=${starts[1][0]}`, { token: host.token })
  const old = { id: made.id, starts, every: true, version: 1, plan_version: 1 }
  await refused(ask(host, old), 'changed')
  const [left] = (await inbox(host)).meets
  assert.deepEqual([left.starts, left.plan_version, left.version], [[starts[0], starts[2]], 2, 1])

  const newer = routine({ title: 'Legs' })
  await make(host, { id: made.id, plan: newer, every: true, version: 1 })
  await refused(ask(host, { ...old, starts: left.starts, plan_version: 2 }), 'changed')
  assert.equal((await inbox(host)).meets[0].title, 'Legs')
  await refused(ask(host, { id: made.id, starts: left.starts, every: true, version: 1, plan_version: undefined }), 'bad_request')
})

test('a weekly one whose only date is taken out stays, without a date', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { every: true, people: [guest.id] })
  await ok('DELETE', `/v1/meets/${made.id}?start=${made.starts[0][0]}`, { token: host.token })
  assert.deepEqual((await inbox(guest)).meets[0].starts, [])
  const next = [[made.starts[0][0] + 7 * DAY, 0]]
  const added = await make(host, { id: made.id, starts: next, every: true, version: 1 })
  assert.deepEqual([added.starts, added.version], [next, 1])
})

test('a phone whose clock is fast does not take a date out just before it', async () => {
  const [host, guest] = await friends()
  const starts = [5 * 60_000, 7 * DAY].map((d) => [Date.now() + d, 0])
  const made = await make(host, { starts, every: true, people: [guest.id] })
  await answer(guest, made.id, { answer: 'yes', version: 1 })
  const added = [starts[1], [starts[1][0] + 7 * DAY, 0]]
  const changed = await make(host, { id: made.id, starts: added, every: true, version: 1 })
  assert.deepEqual([changed.version, changed.starts, entry(changed, guest).answer], [1, [starts[0], ...added], 'yes'])
  // Another time for it is still a change.
  const moved = await make(host, { id: made.id, starts: [[starts[0][0] + HOUR, 0], added[0]], every: true, version: 1 })
  assert.deepEqual([moved.version, moved.starts.length], [2, 2])
})

test('a first no by the code adds nobody and shows nobody', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { people: [guest.id] })
  const comer = await person()
  const writeId = hex()
  for (let i = 0; i < 2; i++) {
    const said = await answer(comer, made.id, { answer: 'no', version: 1, code: made.code }, writeId)
    assert.deepEqual([said.status, said.json], [204, null])
  }
  assert.equal((await inbox(comer)).meets.length, 0)
  assert.equal((await inbox(host)).meets[0].people.length, 1)
  await refused(answer(comer, made.id, { answer: 'no', version: 2, code: made.code }), 'changed')
  await notThere(answer(comer, made.id, { answer: 'no', version: 1, code: 'ABCDEFGHJ' }))
})

test('a one-off that has started keeps its session when the time changes', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { starts: [[Date.now(), 0]], people: [guest.id] })
  const first = await start(guest, made.id, made.starts[0][0])
  const later = [[made.starts[0][0] + HOUR, 0]]
  await make(host, { id: made.id, starts: later, version: 1 })
  const second = await start(host, made.id, later[0][0])
  assert.deepEqual([second.status, second.json.id], [200, first.json.id])
})

test('a block reaches into a session of the planned workout that the blocker is not in', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { starts: [[Date.now(), 0]], people: [guest.id] })
  await start(guest, made.id, made.starts[0][0])
  await ok('PUT', `/v1/blocks/${guest.id}`, { token: host.token })
  assert.equal((await ok('GET', '/v1/me/team', { token: guest.token })).team, null)

  const [other, third] = await friends()
  const theirs = await make(other, { starts: [[Date.now(), 0]], people: [third.id] })
  const running = (await start(other, theirs.id, theirs.starts[0][0])).json
  await start(third, theirs.id, theirs.starts[0][0])
  await ok('DELETE', `/v1/teams/${running.id}/members/${other.id}`, { token: other.token })
  await ok('PUT', `/v1/blocks/${other.id}`, { token: third.token })
  assert.equal((await ok('GET', '/v1/me/team', { token: third.token })).team, null)
})

test('the inbox leaves out who is blocked, gives 40 at most', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { people: [guest.id] })
  // As if the invitation had crossed the block.
  await db.prepare("INSERT INTO blocks (account_id, other_id, n, name, avatar) VALUES (?, ?, 1, '', '')").bind(guest.id, host.id).run()
  assert.deepEqual((await inbox(guest)).meets, [])
  await db.prepare('DELETE FROM blocks WHERE account_id = ?').bind(guest.id).run()
  const hosts = [host, await person(), await person()]
  for (const [i, one] of hosts.entries()) {
    for (let n = 0; n < 14; n++) {
      const id = hex()
      await db
        .prepare('INSERT INTO meets (id, host_id, code, plan, starts, last_start, every) VALUES (?, ?, ?, ?, ?, ?, 0)')
        .bind(id, one.id, `X${i}${n}${id.slice(0, 5)}`, JSON.stringify(routine()), JSON.stringify([[Date.now() + DAY, 0]]), Date.now() + DAY)
        .run()
      await db.prepare('INSERT INTO meet_people (meet_id, account_id) VALUES (?, ?)').bind(id, guest.id).run()
    }
  }
  const full = await inbox(guest)
  assert.deepEqual([full.meets.length, full.more], [40, true])
})

test('the first to start makes the session, and the others get into it', async () => {
  const [host, guest] = await friends('Anu', 'Vishnu')
  const other = await friendOf(host)
  const made = await make(host, { starts: [[Date.now() + HOUR, 0]], people: [guest.id, other.id] })
  const at = made.starts[0][0]
  const first = await start(guest, made.id, at)
  assert.equal(first.status, 200, JSON.stringify(first.json))
  // The host is the planned workout's, also when a guest starts it.
  assert.deepEqual([first.json.host, first.json.code], [false, undefined])
  const second = await start(host, made.id, at)
  assert.deepEqual([second.status, second.json.id, second.json.host], [200, first.json.id, true])
  // Again, and by another route: the same one.
  assert.equal((await start(guest, made.id, at)).json.id, first.json.id)
  assert.equal((await ok('GET', '/v1/me/team', { token: host.token })).team.id, first.json.id)
  // The host can take someone out, and they stay out.
  await start(other, made.id, at)
  await ok('DELETE', `/v1/teams/${first.json.id}/members/${other.id}`, { token: host.token })
  await notThere(start(other, made.id, at))
})

test('two who start at the same moment end in one session', async () => {
  for (let round = 0; round < 5; round++) {
    const [host, guest] = await friends()
    const made = await make(host, { starts: [[Date.now(), 0]], people: [guest.id] })
    const answers = await Promise.all([host, guest].map((who) => start(who, made.id, made.starts[0][0])))
    assert.deepEqual(answers.map((a) => a.status), [200, 200], JSON.stringify(answers.map((a) => a.json)))
    assert.equal(answers[0].json.id, answers[1].json.id)
    assert.equal(await db.prepare('SELECT count(*) AS n FROM team_members WHERE team_id = ?').bind(answers[0].json.id).first('n'), 2)
    assert.equal(await db.prepare('SELECT count(*) AS n FROM teams WHERE host_id = ?').bind(host.id).first('n'), 1)
  }
})

test('it starts from a day before until six hours after, and only on a date it has', async () => {
  const [host, guest] = await friends()
  const soon = await make(host, { starts: [[Date.now() + 25 * HOUR, 0]], people: [guest.id] })
  await notThere(start(guest, soon.id, soon.starts[0][0]))
  await notThere(start(guest, soon.id, Date.now()))
  const at = Date.now() - 7 * HOUR
  await db.prepare('UPDATE meets SET starts = ?2, last_start = ?3 WHERE id = ?1').bind(soon.id, JSON.stringify([[at, 0]]), at).run()
  await notThere(start(guest, soon.id, at))
  assert.equal((await inbox(guest)).meets.length, 0, 'over')
  await notThere(call('GET', `/v1/meets/${soon.id}`, { token: guest.token }))
})

test('who is in another session leaves it first', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { starts: [[Date.now(), 0]], people: [guest.id] })
  await ok('POST', '/v1/teams', { token: guest.token, body: routine() })
  await refused(start(guest, made.id, made.starts[0][0]), 'too_many')
})

test('a deleted account takes what it planned, and leaves what others did', async () => {
  const [host, guest] = await friends()
  const other = await friendOf(host)
  const made = await make(host, { people: [guest.id, other.id] })
  await ok('DELETE', '/v1/me', { token: other.token })
  assert.deepEqual((await inbox(host)).meets[0].people.map((p) => p.id), [guest.id])
  await ok('DELETE', '/v1/me', { token: host.token })
  assert.deepEqual((await inbox(guest)).meets, [])
  await notThere(call('GET', `/v1/meets/${made.id}`, { token: guest.token }))
})

test('what is sent is checked', async () => {
  const host = await person()
  const at = Date.now() + DAY
  for (const [why, changes] of [
    ['no date', { starts: [] }],
    ['nine dates', { starts: Array.from({ length: 9 }, (_, i) => [at + i * 7 * DAY, 0]), every: true }],
    ['two dates of one that is not weekly', { starts: [[at, 0], [at + DAY, 0]] }],
    ['out of order', { starts: [[at + DAY, 0], [at, 0]], every: true }],
    ['over', { starts: [[Date.now() - 7 * HOUR, 0]] }],
    ['years ahead', { starts: [[at + 400 * DAY, 0]] }],
    ['no such time zone', { starts: [[at, 15 * 60]] }],
    ['eight to ask', { people: Array.from({ length: 8 }, () => hex()) }],
    ['an id of another shape', { id: 'mine' }],
  ]) {
    await refused(ask(host, changes), 'bad_request', why)
  }
  const two = routine({ days: 2, routines: [routine().routines[0], { ...routine().routines[0], name: 'Two' }] })
  await refused(ask(host, { plan: two }), 'bad_plan')
  await refused(ask(host, { plan: { format: 1 } }), 'bad_plan')
  await refused(ask(host, { plan: routine({ about: 'x'.repeat(20_000) }) }), 'too_large')
  // Who wrote the file is not passed on.
  const made = await make(host, { plan: routine({ author: 'Someone Else' }) })
  assert.equal(made.plan.author, undefined)
})

test('twenty open ones at a time', async () => {
  const host = await person()
  let last
  for (let i = 0; i < 20; i++) last = await make(host)
  await refused(ask(host), 'too_many')
  // One that exists still changes.
  await make(host, { id: last.id, every: true, version: 1 })
  await ok('DELETE', `/v1/meets/${last.id}`, { token: host.token })
  await make(host)
})

test('the day after its last date it is deleted', async () => {
  const [host, guest] = await friends()
  const [gone, kept] = [await make(host, { people: [guest.id] }), await make(host, { people: [guest.id] })]
  await start(guest, gone.id, gone.starts[0][0]).then(() => {})
  await db.prepare('UPDATE meets SET last_start = ?2 WHERE id = ?1').bind(gone.id, Date.now() - 25 * HOUR).run()
  await db.prepare('UPDATE meets SET last_start = ?2 WHERE id = ?1').bind(kept.id, Date.now() - 23 * HOUR).run()
  await daily()
  assert.deepEqual(await byId('meets', 'id', [gone.id, kept.id]), [kept.id])
  assert.deepEqual(await byId('meet_people', 'meet_id', [gone.id, kept.id]), [kept.id])
})

test('removing a follower takes each out of what the other planned, as unfollowing does', async () => {
  for (const who of [0, 1]) {
    const two = await friends()
    const [host, guest] = two
    const theirs = await make(host, { people: [guest.id] })
    const mine = await make(guest, { people: [host.id] })
    await ok('DELETE', `/v1/followers/${two[1 - who].id}`, { token: two[who].token })
    const seen = await inbox(host)
    assert.deepEqual(seen.meets.map((m) => [m.id, m.people]), [[theirs.id, []]])
    assert.notEqual(seen.meets[0].code, theirs.code)
    assert.deepEqual((await inbox(guest)).meets.map((m) => [m.id, m.people]), [[mine.id, []]])
    await notThere(look(guest, theirs.code))
  }
})
