// The maintainer's command, run as they run it, on the database the Worker is using.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import path from 'node:path'
import { test } from 'node:test'
import { hex, planFile, publish, root, start } from './harness.mjs'

const server = await start()
const { call, ok, account, old, db } = server
const review = (...args) =>
  execFileSync(path.join(root, 'review'), ['--persist-to', server.persist, ...args], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })
const author = () => account({ name: 'Author', handle: `h${hex(6)}` })
const listed = async () => (await ok('GET', '/v1/plans')).items.map((p) => p.id)

test('approving a first plan lists it and trusts its author', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'First of mine' }, { listed: false })
  assert.match(review('list'), new RegExp(`${id}[^]*First of mine`))
  assert.match(review('show', id), /bodyweight-squat/)
  // Changed since the maintainer looked: not listed unseen.
  await ok('PUT', `/v1/plans/${id}`, { token: person.token, body: planFile({ title: 'Swapped' }) })
  assert.throws(() => review('approve', id, '1'), /nothing was changed/i)
  assert.deepEqual(await listed(), [])
  review('approve', id, '2')
  assert.deepEqual(await listed(), [id])
  assert.deepEqual((await ok('GET', '/v1/plans?q=swapped')).items.map((p) => p.id), [id])
  assert.equal((await ok('PUT', `/v1/plans/${hex()}`, { token: person.token, body: planFile() })).status, 'listed')
})

test('a rejected plan is gone for others and stays so when changed', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'Rejected one' }, { listed: false })
  review('reject', id)
  assert.equal((await call('GET', `/v1/plans/${id}`)).code, 'not_found')
  assert.equal((await ok('PUT', `/v1/plans/${id}`, { token: person.token, body: planFile({ title: 'Again' }) })).status, 'rejected')
})

test('reports are listed, dismissed or acted on', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'Disliked' })
  for (let i = 0; i < 3; i++) {
    await ok('POST', '/v1/reports', { token: (await old()).token, body: { about: 'plan', id, reason: 'spam' } })
  }
  assert.match(review('list'), /Disliked/)
  review('approve', id, '1')
  assert.ok((await listed()).includes(id))
  assert.equal(await db.prepare('SELECT count(*) AS n FROM reports WHERE plan_id = ? AND closed = 0').bind(id).first('n'), 0)

  const reporter = await account()
  await ok('POST', '/v1/reports', { token: reporter.token, body: { about: 'profile', id: person.id, reason: 'abuse', note: 'rude\nname' } })
  assert.match(review('list'), /rude\\nname/)
  const seen = String((await ok('GET', '/v1/me', { token: person.token })).version)
  assert.match(review('list'), new RegExp(`"account_version":${seen}[,}]`))
  assert.throws(() => review('dismiss', person.id, '999'), /nothing was changed/i)
  review('dismiss', person.id, seen)
  assert.equal(await db.prepare('SELECT count(*) AS n FROM reports WHERE closed = 0').first('n'), 0)

  const blocker = await account()
  await ok('PUT', `/v1/blocks/${person.id}`, { token: blocker.token })
  const offensive = (await ok('GET', '/v1/me', { token: person.token })).handle
  // What the profile shows goes too, and the report names the days of the week.
  await ok('PUT', '/v1/me/profile', { token: person.token, body: { name: 'Author', handle: offensive, avatar: 'a1bfkaaacbdaa' } })
  const days = [{ name: 'A rude name', done: 1 }, null, null, { name: 'Another', done: 0 }, null, null, null]
  const of = new Date(Date.now() - ((new Date().getUTCDay() + 6) % 7) * 86_400_000).toISOString().slice(0, 10)
  await ok('PUT', '/v1/me/shown', { token: person.token, body: { n: 1, week: { for: 'friends', data: { of, days } } } })
  const viewer = await old()
  await ok('POST', '/v1/reports', { token: viewer.token, body: { about: 'profile', id: person.id, reason: 'spam' } })
  assert.match(review('list'), /A rude name.*Another/)
  await db.prepare("INSERT INTO blocks (account_id, other_id, n, name, avatar) VALUES (?, ?, 1, 'x', 'a1bfkaaacbdaa')").bind(viewer.id, person.id).run()
  review('clear-profile', person.id)
  assert.equal(await db.prepare('SELECT avatar FROM accounts WHERE id = ?').bind(person.id).first('avatar'), '')
  assert.deepEqual((await ok('GET', '/v1/me/blocks', { token: viewer.token })).items, [{ id: person.id, handle: null, name: '' }])
  assert.equal((await ok('GET', '/v1/me', { token: person.token })).name, '')
  // The copy in another's block list goes too, and the handle cannot be taken back.
  assert.deepEqual((await ok('GET', '/v1/me/blocks', { token: blocker.token })).items, [{ id: person.id, handle: null, name: '' }])
  assert.equal((await call('PUT', '/v1/me/profile', { token: person.token, body: { name: 'Author', handle: offensive } })).code, 'handle_taken')
  // A handle taken just before is held too.
  const last = `h${hex(6)}`
  await ok('PUT', '/v1/me/profile', { token: person.token, body: { name: 'Author', handle: last } })
  review('remove-account', person.id)
  assert.equal((await call('PUT', '/v1/me/profile', { token: (await account()).token, body: { name: 'A', handle: last } })).code, 'handle_taken')
  assert.equal((await call('GET', '/v1/me', { token: person.token })).code, 'signed_out')
  assert.equal((await call('GET', `/v1/plans/${id}`)).code, 'not_found')
  // The same Google account cannot start again, and the daily job does not forget it.
  await server.daily()
  const back = await server.signIn(person.sub, { born: { year: 1990, month: 1 } })
  assert.deepEqual([back.status, back.code], [403, 'barred'])
})

test('what a hidden profile showed is not brought back by a phone that has not heard of it', async () => {
  const [person, friend] = [await author(), await author()]
  await ok('PUT', `/v1/follows/${friend.id}`, { token: person.token })
  await ok('PUT', `/v1/follows/${person.id}`, { token: friend.token })
  const of = new Date(Date.now() - ((new Date().getUTCDay() + 6) % 7) * 86_400_000).toISOString().slice(0, 10)
  const days = [{ name: 'Legs', done: 1 }, null, null, null, null, null, null]
  const week = { for: 'friends', data: { of, days } }
  await ok('PUT', '/v1/me/shown', { token: person.token, body: { n: 1, week, may_name: true } })
  review('clear-profile', person.id)
  const handle = `h${hex(6)}`
  await ok('PUT', '/v1/me/profile', { token: person.token, body: { name: 'Again', handle } })
  // The phone holds the answer with n 1, and sends its week without asking first.
  const answer = await ok('PUT', '/v1/me/shown', { token: person.token, body: { n: 2, week, may_name: true } })
  const nobody = { for: 'nobody' }
  assert.deepEqual(answer, { n: 2, year: nobody, lift: nobody, week: nobody, may_name: false })
  assert.ok(!('week' in (await ok('GET', `/v1/profiles/${handle}`, { token: friend.token }))))
})

test('an approved version stays up, also against reporters who delete and come back', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'Looked at' })
  const subs = [hex(8), hex(8), hex(8)]
  let reporters = []
  for (const sub of subs) reporters.push(await old({ sub }))
  const report = async () => {
    for (const who of reporters) await ok('POST', '/v1/reports', { token: who.token, body: { about: 'plan', id, reason: 'spam' } })
    return (await call('GET', `/v1/plans/${id}`)).status
  }
  assert.equal(await report(), 404)
  review('approve', id, '1')
  assert.equal(await report(), 200)
  assert.doesNotMatch(review('list'), /Looked at/)
  for (const who of reporters) await ok('DELETE', '/v1/me', { token: who.token })
  reporters = []
  for (const sub of subs) reporters.push(await old({ sub }))
  assert.equal(await report(), 200)
  // The maintainer still hears of it.
  assert.match(review('list'), /Looked at/)
  // A later version is judged anew.
  await ok('PUT', `/v1/plans/${id}`, { token: person.token, body: planFile({ title: 'Something else now' }) })
  assert.equal((await call('GET', `/v1/plans/${id}`)).status, 200, 'reports about the version before do not count')
  for (const who of reporters) await ok('DELETE', '/v1/me', { token: who.token })
  reporters = [await old(), await old(), await old()]
  assert.equal(await report(), 404)
})

test('dismissing the reports is a judgement too', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'Dismissed' })
  const report = async () => ok('POST', '/v1/reports', { token: (await old()).token, body: { about: 'plan', id, reason: 'spam' } })
  await report()
  // Changed since the maintainer looked: not judged unseen.
  await ok('PUT', `/v1/plans/${id}`, { token: person.token, body: planFile({ title: 'Swapped since' }) })
  assert.throws(() => review('dismiss', id, '1'), /nothing was changed/i)
  assert.equal(await db.prepare('SELECT judged FROM plans WHERE id = ?').bind(id).first('judged'), 0)
  assert.equal(await db.prepare('SELECT count(*) AS n FROM reports WHERE plan_id = ? AND closed = 0').bind(id).first('n'), 1)
  review('dismiss', id, '2')
  for (let i = 0; i < 3; i++) await report()
  assert.equal((await call('GET', `/v1/plans/${id}`)).status, 200)
})

test('only an id and a number ever reach the database', () => {
  for (const args of [['approve', "x' OR '1'='1", '1'], ['approve', hex(), '1; DROP TABLE plans'], ['reject', '1'], ['dismiss', hex()], ['dismiss', hex(), "1' OR '1"], ['remove-account'], ['drop']]) {
    assert.throws(() => review(...args), /usage/i)
  }
})

test('what someone wrote into a planned workout can be seen and taken away', async () => {
  const host = await author()
  const guest = await old()
  const id = hex()
  const plan = planFile({ title: 'A rude workout', days: 1 })
  await ok('PUT', `/v1/meets/${id}`, { token: host.token, body: { plan, starts: [[Date.now() + 3_600_000, 0]] } })
  const code = (await ok('GET', `/v1/meets/${id}`, { token: host.token })).code
  await ok('PUT', `/v1/meets/${id}/answer`, { token: (await author()).token, body: { answer: 'yes', version: 1, code } })
  await ok('POST', '/v1/reports', { token: guest.token, body: { about: 'profile', id: host.id, reason: 'abuse' } })
  assert.match(review('list'), /A rude workout/)
  assert.match(review('meets', host.id), /A rude workout[^]*bodyweight-squat|bodyweight-squat[^]*A rude workout/)
  review('clear-profile', host.id)
  assert.doesNotMatch(review('meets', host.id), /rude/)
  assert.equal(await db.prepare('SELECT plan FROM meets WHERE id = ?').bind(id).first('plan'), '')
  assert.equal(await db.prepare('SELECT count(*) AS n FROM meet_people WHERE meet_id = ?').bind(id).first('n'), 0)
})

test('a host who cancels does not wipe what a report is about, for 30 days at most', async () => {
  const [host, other] = [await author(), await author()]
  const guest = await old()
  const made = async (who) => {
    const id = hex()
    const plan = planFile({ title: 'Plain', days: 1, routines: [{ name: 'A rude name', exercises: [{ id: 'bodyweight-squat', sets: [{ count: 3, reps: [5, 8], rest: 90 }] }] }] })
    await ok('PUT', `/v1/meets/${id}`, { token: who.token, body: { plan, starts: [[Date.now() + 3_600_000, 0]] } })
    return id
  }
  const ids = [await made(host), await made(other)]
  for (const who of [host, other]) {
    await ok('POST', '/v1/reports', { token: guest.token, body: { about: 'profile', id: who.id, reason: 'abuse' } })
  }
  await ok('DELETE', `/v1/meets/${ids[0]}`, { token: host.token })
  await ok('DELETE', `/v1/meets/${ids[1]}`, { token: other.token })
  const kept = async (id) => (await db.prepare('SELECT plan FROM meets WHERE id = ?').bind(id).first('plan')) ?? 'gone'
  const past = (id, days) => db.prepare('UPDATE meets SET cancelled_at = ?2, last_start = ?2 WHERE id = ?1').bind(id, Date.now() - days * 86_400_000).run()
  await past(ids[0], 29)
  await server.daily()
  assert.match(await kept(ids[0]), /A rude name/)
  assert.match(review('list'), /A rude name/)
  assert.match(review('meets', host.id), /A rude name/)
  await past(ids[0], 31)
  await server.daily()
  assert.equal(await kept(ids[0]), 'gone')
  // Closed: nothing is left to keep it for.
  assert.match(await kept(ids[1]), /A rude name/)
  const version = await db.prepare('SELECT version FROM accounts WHERE id = ?').bind(other.id).first('version')
  review('dismiss', other.id, String(version))
  await server.daily()
  assert.equal(await kept(ids[1]), '')
})
