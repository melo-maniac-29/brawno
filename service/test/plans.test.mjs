import assert from 'node:assert/strict'
import { test } from 'node:test'
import { everyPage, hex, planFile, publish, start } from './harness.mjs'

const server = await start()
const { call, ok, account, old, db } = server
const author = (name = 'Author') => account({ name, handle: `h${hex(6)}` })
const put = (person, id, body = planFile(), options) => call('PUT', `/v1/plans/${id}`, { token: person.token, body, ...options })
const list = async (query = '') => (await everyPage(server, `/v1/plans${query}`)).map((p) => p.id)

test('a first plan waits for a person, and opens by its link meanwhile', async () => {
  const person = await author()
  const id = hex()
  const sent = await put(person, id, planFile({ title: '  Waiting room ' }))
  assert.equal(sent.status, 200)
  assert.deepEqual([sent.json.status, sent.json.title, sent.json.version, sent.json.uses], ['waiting', 'Waiting room', 1, 0])
  assert.ok(!(await list()).includes(id))
  assert.ok(!(await list('?q=waiting')).includes(id))
  const got = await ok('GET', `/v1/plans/${id}`)
  assert.equal(got.plan.title, 'Waiting room')
  assert.equal(got.summary.author.name, 'Author')
  assert.deepEqual((await ok('GET', '/v1/me/plans', { token: person.token })).items.map((p) => p.status), ['waiting'])
  // Only a few wait at once.
  await ok('PUT', `/v1/plans/${hex()}`, { token: person.token, body: planFile() })
  await ok('PUT', `/v1/plans/${hex()}`, { token: person.token, body: planFile() })
  assert.equal((await put(person, hex())).code, 'too_many')
})

test('the plan is checked as the app checks it', async () => {
  const person = await author()
  const bad = {
    'not JSON': '{',
    'a newer format': planFile({ format: 2 }),
    'no title': planFile({ title: '' }),
    'an exercise there is not': planFile({ routines: [{ name: 'A', exercises: [{ id: 'nothing', sets: [{ rest: 0 }] }] }] }),
    'reps for an exercise done for time': planFile({ routines: [{ name: 'A', exercises: [{ id: 'wall-sit', sets: [{ reps: [1, 2], rest: 0 }] }] }] }),
    'a field there is not': planFile({ titel: 'typo' }),
  }
  for (const [what, body] of Object.entries(bad)) {
    const answer = await put(person, hex(), body, typeof body === 'string' ? { raw: body, body: undefined } : undefined)
    assert.equal(answer.code, 'bad_plan', what)
  }
  assert.equal((await put(person, 'not-an-id')).code, 'bad_request')
  assert.equal((await put(person, hex(), undefined, { raw: ' '.repeat(256 * 1024 + 1) })).code, 'too_large')
  assert.equal((await call('GET', '/v1/plans/not-an-id')).code, 'not_found')
})

test("another person's plan cannot be changed or taken down", async () => {
  const [owner, other] = [await author(), await author('Other')]
  const id = await publish(server, owner, { title: 'Mine' })
  for (const answer of [await put(other, id, planFile({ title: 'Theirs' })), await call('DELETE', `/v1/plans/${id}`, { token: other.token })]) {
    assert.deepEqual([answer.status, answer.code], [404, 'not_found'])
  }
  assert.equal((await call('PUT', `/v1/plans/${id}`, { body: planFile() })).code, 'signed_out')
  assert.equal((await call('DELETE', `/v1/plans/${id}`)).code, 'signed_out')
  const still = await ok('GET', `/v1/plans/${id}`)
  assert.deepEqual([still.summary.title, still.summary.version, still.summary.author.id], ['Mine', 1, owner.id])
})

test('changing a plan makes a new version, and sending a write again does nothing', async () => {
  const person = await author()
  const writeId = hex()
  const id = hex()
  await publish(server, person, { title: 'One' }, { id })
  // Start over, so that the first publishing has a write id the test knows.
  await db.prepare('DELETE FROM plans WHERE id = ?').bind(id).run()
  await db.prepare('DELETE FROM used_plan_ids').run()
  await ok('PUT', `/v1/plans/${id}`, { token: person.token, writeId, body: planFile({ title: 'One' }) })
  const two = await ok('PUT', `/v1/plans/${id}`, { token: person.token, body: planFile({ title: 'Two' }) })
  assert.deepEqual([two.version, two.status], [2, 'listed'])
  // The same file under a new write id is no new version.
  assert.equal((await ok('PUT', `/v1/plans/${id}`, { token: person.token, body: planFile({ title: 'Two' }) })).version, 2)
  // The first one again, late: the plan does not go back.
  const late = await ok('PUT', `/v1/plans/${id}`, { token: person.token, writeId, body: planFile({ title: 'One' }) })
  assert.deepEqual([late.title, late.version], ['Two', 2])
  assert.deepEqual(await list('?q=Two'), [id])
  assert.deepEqual(await list('?q=One'), [])

  // Taking down, then the publishing sent again: it stays down.
  await ok('DELETE', `/v1/plans/${id}`, { token: person.token })
  assert.equal((await call('PUT', `/v1/plans/${id}`, { token: person.token, writeId, body: planFile({ title: 'One' }) })).code, 'not_found')
  assert.equal((await call('GET', `/v1/plans/${id}`)).code, 'not_found')
  assert.deepEqual(await list('?q=Two'), [])
  assert.equal((await call('DELETE', `/v1/plans/${id}`, { token: person.token })).code, 'not_found')
})

test('the id of a plan that is gone is never used again', async () => {
  const [owner, other] = [await author(), await author('Other')]
  const id = await publish(server, owner, { title: 'Here once' })
  await ok('DELETE', `/v1/plans/${id}`, { token: owner.token })
  for (const who of [owner, other]) assert.equal((await put(who, id)).code, 'not_found')
  // Also one that went with its account.
  const second = await publish(server, owner)
  await ok('DELETE', '/v1/me', { token: owner.token })
  assert.equal((await put(other, second)).code, 'not_found')
  assert.equal((await call('GET', `/v1/plans/${second}`)).code, 'not_found')
})

test('publishing answers with your own plan only', async () => {
  const [owner, other] = [await author(), await author('Other')]
  const writeId = hex()
  const id = hex()
  await ok('PUT', `/v1/plans/${id}`, { token: owner.token, writeId, body: planFile() })
  // Had the id become another's, sending the write again would not show their plan.
  await db.prepare('UPDATE plans SET owner_id = ?, title = ? WHERE id = ?').bind(other.id, 'Private to other', id).run()
  const again = await call('PUT', `/v1/plans/${id}`, { token: owner.token, writeId, body: planFile() })
  assert.deepEqual([again.status, again.code], [404, 'not_found'])
})

test('a hidden, a blocked and a missing plan answer alike', async () => {
  const [owner, reader] = [await author(), await author('Reader')]
  const hidden = await publish(server, owner)
  await db.prepare("UPDATE plans SET status = 'hidden' WHERE id = ?").bind(hidden).run()
  const blocker = await author('Blocker')
  const blocked = await publish(server, blocker)
  await ok('PUT', `/v1/blocks/${reader.id}`, { token: blocker.token })
  const gone = await publish(server, owner)
  await ok('DELETE', `/v1/plans/${gone}`, { token: owner.token })
  for (const method of ['GET', 'PUT', 'DELETE']) {
    const answers = []
    for (const id of [hidden, blocked, gone]) {
      const answer = await call(method, `/v1/plans/${id}`, { token: reader.token, body: method === 'PUT' ? planFile() : undefined })
      answers.push([answer.status, answer.json])
    }
    assert.deepEqual(answers[1], answers[0], method)
    assert.deepEqual(answers[2], answers[0], method)
    assert.equal(answers[0][0], 404, method)
  }
})

test('the author is the profile, not what the file says', async () => {
  const person = await author('Real Name')
  const id = await publish(server, person, { author: 'Somebody Famous' })
  const got = await ok('GET', `/v1/plans/${id}`)
  assert.equal(got.plan.author, undefined)
  assert.equal(got.summary.author.name, 'Real Name')
})

test('browsing by place and days, most trained with first, in pages with no gaps or doubles', async () => {
  const person = await author()
  const made = []
  for (let i = 0; i < 45; i++) {
    const place = ['gym', 'dumbbells', 'none'][i % 3]
    const days = (i % 2) + 2
    made.push({ id: await publish(server, person, { title: `Browse ${i}`, place, days }), place, days, uses: i % 4 })
    await db.prepare('UPDATE plans SET uses = ? WHERE id = ?').bind(i % 4, made[i].id).run()
  }
  // Newest first among those with as many.
  const order = (plans) => plans.map((p, at) => ({ ...p, at: made.indexOf(p) })).sort((a, b) => b.uses - a.uses || b.at - a.at).map((p) => p.id)
  const mine = new Set(made.map((p) => p.id))
  for (const [query, keep] of [
    ['', () => true],
    ['?place=none', (p) => p.place === 'none'],
    ['?days=3', (p) => p.days === 3],
    ['?place=gym&days=2', (p) => p.place === 'gym' && p.days === 2],
  ]) {
    const found = (await list(query)).filter((id) => mine.has(id))
    assert.deepEqual(found, order(made.filter(keep)), query)
  }
  assert.deepEqual((await list('?q=browse')).filter((id) => mine.has(id)), made.map((p) => p.id).reverse())
  const narrow = await list('?q=browse&place=none&days=3')
  assert.deepEqual(narrow, made.filter((p) => p.place === 'none' && p.days === 3).map((p) => p.id).reverse())
  assert.equal((await everyPage(server, `/v1/profiles/${(await ok('GET', '/v1/me', { token: person.token })).handle}/plans`)).length, 45)
  assert.equal((await everyPage(server, '/v1/me/plans', { token: person.token })).length, 45)
  for (const bad of ['?place=park', '?days=8', '?days=x', '?cursor=1', '?q=a&cursor=1.2', `?q=${'a'.repeat(101)}`]) {
    assert.equal((await call('GET', `/v1/plans${bad}`)).code, 'bad_request', bad)
  }
})

test('search finds the starts of words, in other scripts too, and takes nothing typed as a command', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'Überkopf press', about: 'हिन्दी व्यायाम for shoulders' })
  for (const q of ['uberk', 'PRESS shoul', 'हिन्दी', 'व्या']) assert.deepEqual(await list(`?q=${encodeURIComponent(q)}`), [id], q)
  for (const q of ['press legs', 'ress', '"', '*', 'title:press', 'press OR legs', 'NEAR(press)', "'; DROP TABLE plans; --"]) {
    assert.deepEqual(await list(`?q=${encodeURIComponent(q)}`), [], q)
  }
})

test('a use is counted once for each account, only with consent, and never the author', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'Counted' })
  const [first, second] = [await account(), await account()]
  const use = (who, consent) => ok('POST', `/v1/plans/${id}/use`, { token: who.token, body: { consent } })
  const uses = async () => (await ok('GET', `/v1/plans/${id}`)).summary.uses
  await use(first, false)
  assert.equal(await db.prepare('SELECT count(*) AS n FROM plan_uses WHERE plan_id = ?').bind(id).first('n'), 0)
  await use(first, true)
  await use(first, true)
  await use(person, true)
  assert.equal(await uses(), 1)
  await use(second, true)
  assert.equal(await uses(), 2)
  // Taking consent back removes the count, once.
  await use(first, false)
  await use(first, false)
  assert.equal(await uses(), 1)
  assert.equal((await call('POST', `/v1/plans/${id}/use`, { body: { consent: true } })).code, 'signed_out')
  assert.equal((await call('POST', `/v1/plans/${hex()}/use`, { token: first.token, body: { consent: true } })).code, 'not_found')
})

test('enough separate reports hide a plan until someone looks', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'Reported walrus' })
  const report = (who, options = {}) => call('POST', '/v1/reports', { token: who.token, body: { about: 'plan', id, reason: 'danger' }, ...options })
  const first = await old()
  const writeId = hex()
  assert.equal((await report(first, { writeId })).status, 204)
  assert.equal((await report(first, { writeId })).status, 204)
  assert.equal((await report(first)).status, 204)
  assert.equal((await report(await old())).status, 204)
  assert.deepEqual(await list('?q=walrus'), [id], 'two accounts are not enough, however often they report')
  assert.equal((await report(person)).code, 'forbidden')
  assert.equal((await report(await old())).status, 204)

  assert.deepEqual(await list('?q=walrus'), [])
  assert.ok(!(await list()).includes(id))
  assert.equal((await call('GET', `/v1/plans/${id}`)).code, 'not_found')
  assert.equal((await ok('GET', `/v1/plans/${id}`, { token: person.token })).summary.status, 'hidden')
  assert.ok(!(await everyPage(server, `/v1/profiles/${(await ok('GET', '/v1/me', { token: person.token })).handle}/plans`)).some((p) => p.id === id))
  // Changing it does not bring it back, and the next one waits for review again.
  assert.equal((await ok('PUT', `/v1/plans/${id}`, { token: person.token, body: planFile({ title: 'Renamed walrus' }) })).status, 'hidden')
  assert.equal((await ok('PUT', `/v1/plans/${hex()}`, { token: person.token, body: planFile() })).status, 'waiting')
})

test('only accounts a week old count towards hiding, and every report is kept', async () => {
  const person = await author()
  const id = await publish(server, person, { title: 'New reporters' })
  const report = async (who) => ok('POST', '/v1/reports', { token: who.token, body: { about: 'plan', id, reason: 'spam' } })
  for (let i = 0; i < 5; i++) await report(await account())
  assert.equal((await ok('GET', `/v1/plans/${id}`)).summary.status, 'listed')
  assert.equal(await db.prepare('SELECT count(*) AS n FROM reports WHERE plan_id = ? AND closed = 0').bind(id).first('n'), 5)
  for (let i = 0; i < 3; i++) await report(await old())
  assert.equal((await call('GET', `/v1/plans/${id}`)).code, 'not_found')
})

test('reports are checked and limited', async () => {
  const person = await author()
  const reporter = await account()
  const report = (body) => call('POST', '/v1/reports', { token: reporter.token, body })
  assert.equal((await report({ about: 'plan', id: hex(), reason: 'spam' })).code, 'not_found')
  assert.equal((await report({ about: 'profile', id: person.id, reason: 'boring' })).code, 'bad_request')
  assert.equal((await report({ about: 'profile', id: person.id, reason: 'other', note: 'x'.repeat(501) })).code, 'bad_request')
  for (let i = 0; i < 20; i++) {
    const other = await account({ name: `R${i}` })
    assert.equal((await report({ about: 'profile', id: other.id, reason: 'spam' })).status, 204)
  }
  assert.equal((await report({ about: 'profile', id: person.id, reason: 'spam' })).code, 'too_many')
})
