import assert from 'node:assert/strict'
import { test } from 'node:test'
import { everyPage, hex, idToken, planFile, publish, start } from './harness.mjs'

const server = await start()
const { call, ok, account, db } = server
const young = () => ({ year: new Date().getUTCFullYear() - 15, month: 1 })
const edit = (person, body, options) => call('PUT', '/v1/me/profile', { token: person.token, body, ...options })
const links = [{ name: 'Instagram', url: 'https://instagram.com/someone' }]

test('a profile is read by anyone and changed by its owner', async () => {
  const person = await account()
  const handle = `h${hex(6)}`
  const body = { name: '  Asha ', handle, line: 'Lifts on weekdays', town: 'Pune', links }
  const saved = await edit(person, body)
  assert.equal(saved.status, 200)
  assert.equal(saved.json.version, 2)
  const shown = { id: person.id, handle, name: 'Asha', line: 'Lifts on weekdays', town: 'Pune', links }
  assert.deepEqual(await ok('GET', `/v1/profiles/${handle}`), shown)
  // The same again changes nothing.
  assert.equal((await edit(person, body)).json.version, 2)
  // What is left out is emptied, and the handle is free again.
  assert.equal((await edit(person, { name: 'Asha' })).json.version, 3)
  assert.equal((await call('GET', `/v1/profiles/${handle}`)).code, 'not_found')
})

test('what a profile holds is checked', async () => {
  const person = await account()
  const bad = [
    {},
    { name: ' ' },
    { name: 'a'.repeat(51) },
    { name: 'two\nlines' },
    { name: 'hidden‮letters' },
    { name: 'A', handle: 'No Spaces' },
    { name: 'A', handle: 'admin' },
    { name: 'A', links: [{ name: 'x', url: 'http://example.com' }] },
    { name: 'A', links: [{ name: 'x', url: 'javascript:alert(1)' }] },
    { name: 'A', links: [{ name: 'x', url: 'https://bank.example@evil.example' }] },
    { name: 'A', links: [{ name: '', url: 'https://example.com' }] },
    { name: 'A', links: Array(6).fill(links[0]) },
  ]
  for (const body of bad) assert.equal((await edit(person, body)).code, 'bad_request', JSON.stringify(body))
  assert.equal((await edit(person, { name: 'A', links: Array(5).fill(links[0]) })).status, 200)
})

test('a handle belongs to one account', async () => {
  const [first, second] = [await account(), await account()]
  const handle = `h${hex(6)}`
  assert.equal((await edit(first, { name: 'A', handle })).status, 200)
  const writeId = hex()
  const taken = await edit(second, { name: 'B', handle }, { writeId })
  assert.deepEqual([taken.status, taken.code], [409, 'handle_taken'])
  // The refused write was not noted as done.
  assert.equal((await edit(second, { name: 'B', handle }, { writeId })).code, 'handle_taken')
})

test('every write needs an id, sending it twice does it once, and it means one thing', async () => {
  const person = await account()
  assert.equal((await edit(person, { name: 'A' }, { writeId: null })).code, 'write_id_needed')
  assert.equal((await edit(person, { name: 'A' }, { writeId: 'short' })).code, 'write_id_needed')
  const writeId = hex()
  await ok('PUT', '/v1/me/profile', { token: person.token, writeId, body: { name: 'First' } })
  await ok('PUT', '/v1/me/profile', { token: person.token, body: { name: 'Second' } })
  // The first one again, late: nothing goes back.
  const again = await ok('PUT', '/v1/me/profile', { token: person.token, writeId, body: { name: 'First' } })
  assert.equal(again.name, 'Second')
  assert.equal((await edit(person, { name: 'Third' }, { writeId })).code, 'write_id_reused')

  const other = await account({ name: 'Other' })
  const follow = { token: person.token, writeId: hex() }
  await ok('PUT', `/v1/follows/${other.id}`, follow)
  await ok('DELETE', `/v1/follows/${other.id}`, { token: person.token })
  await ok('PUT', `/v1/follows/${other.id}`, follow)
  assert.deepEqual((await ok('GET', '/v1/me/following', { token: person.token })).items, [])
  // The same write twice at once.
  const both = { token: person.token, writeId: hex() }
  const answers = await Promise.all([call('PUT', `/v1/follows/${other.id}`, both), call('PUT', `/v1/follows/${other.id}`, both)])
  assert.deepEqual(answers.map((a) => a.status), [204, 204])
})

test('following, in pages with no gaps or doubles', async () => {
  const star = await account({ name: 'Star', handle: `h${hex(6)}` })
  const fan = await account({ name: 'Fan' })
  const followed = []
  for (let i = 0; i < 45; i++) {
    const person = await account({ name: `P${i}` })
    await ok('PUT', `/v1/follows/${person.id}`, { token: fan.token })
    await ok('PUT', `/v1/follows/${star.id}`, { token: person.token })
    followed.push(person.id)
  }
  const newest = [...followed].reverse()
  assert.deepEqual((await everyPage(server, '/v1/me/following', { token: fan.token })).map((p) => p.id), newest)
  assert.deepEqual((await everyPage(server, '/v1/me/followers', { token: star.token })).map((p) => p.id), newest)
  // Unfollowing what was already shown moves nothing on the next page.
  const first = await ok('GET', '/v1/me/following', { token: fan.token })
  await ok('DELETE', `/v1/follows/${first.items[0].id}`, { token: fan.token })
  const second = await ok('GET', `/v1/me/following?cursor=${first.next}`, { token: fan.token })
  assert.deepEqual(second.items.map((p) => p.id), newest.slice(20, 40))
  assert.equal((await call('GET', '/v1/me/following?cursor=x', { token: fan.token })).code, 'bad_request')
  assert.equal((await call('GET', '/v1/me/followers')).code, 'signed_out')
})

test('under 18 has no public profile and nobody follows them', async () => {
  const child = await account({ born: young(), name: 'Young', handle: `h${hex(6)}` })
  const adult = await account({ name: 'Adult', handle: `h${hex(6)}` })
  const handle = (await ok('GET', '/v1/me', { token: child.token })).handle
  for (const token of [undefined, adult.token]) {
    assert.equal((await call('GET', `/v1/profiles/${handle}`, { token })).code, 'not_found')
    assert.equal((await call('GET', `/v1/profiles/${handle}/plans`, { token })).code, 'not_found')
  }
  assert.equal((await ok('GET', `/v1/profiles/${handle}`, { token: child.token })).name, 'Young')
  assert.equal((await call('PUT', `/v1/follows/${child.id}`, { token: adult.token })).code, 'not_found')
  // They may follow, and the one followed is not shown who they are.
  await ok('PUT', `/v1/follows/${adult.id}`, { token: child.token })
  assert.equal((await ok('GET', '/v1/me/following', { token: child.token })).items.length, 1)
  assert.deepEqual((await ok('GET', '/v1/me/followers', { token: adult.token })).items, [])
})

test('blocking ends following both ways and hides each from the other', async () => {
  const mine = `h${hex(6)}`
  const theirs = `h${hex(6)}`
  const me = await account({ name: 'Me', handle: mine })
  const them = await account({ name: 'Them', handle: theirs })
  const plan = await publish(server, me, { title: 'Xylophone days' })
  await ok('PUT', `/v1/follows/${them.id}`, { token: me.token })
  await ok('PUT', `/v1/follows/${me.id}`, { token: them.token })
  await ok('PUT', `/v1/blocks/${them.id}`, { token: me.token })

  assert.deepEqual((await ok('GET', '/v1/me/followers', { token: me.token })).items, [])
  assert.deepEqual((await ok('GET', '/v1/me/following', { token: them.token })).items, [])
  assert.deepEqual((await ok('GET', '/v1/me/blocks', { token: me.token })).items.map((p) => p.id), [them.id])
  for (const [who, other, handle] of [[them, me, mine], [me, them, theirs]]) {
    assert.equal((await call('PUT', `/v1/follows/${other.id}`, { token: who.token })).code, 'not_found')
    assert.equal((await call('GET', `/v1/profiles/${handle}`, { token: who.token })).code, 'not_found')
  }
  const signed = { token: them.token }
  assert.equal((await call('GET', `/v1/plans/${plan}`, signed)).code, 'not_found')
  assert.equal((await call('POST', `/v1/plans/${plan}/use`, { ...signed, body: { consent: true } })).code, 'not_found')
  for (const url of ['/v1/plans', '/v1/plans?place=gym', '/v1/plans?days=2', '/v1/plans?place=gym&days=2', '/v1/plans?q=xylophone']) {
    assert.ok(!(await everyPage(server, url, signed)).some((p) => p.id === plan), url)
    assert.ok((await everyPage(server, url)).some((p) => p.id === plan), `${url} signed out`)
  }
  // Blocking the author hides their plans from the one who blocks, too.
  const reader = await account()
  await ok('PUT', `/v1/blocks/${me.id}`, { token: reader.token })
  assert.ok(!(await everyPage(server, '/v1/plans', { token: reader.token })).some((p) => p.id === plan))

  await ok('DELETE', `/v1/blocks/${them.id}`, { token: me.token })
  await ok('GET', `/v1/plans/${plan}`, signed)
  assert.equal((await call('PUT', `/v1/blocks/${me.id}`, { token: me.token })).code, 'forbidden')
  assert.equal((await call('PUT', `/v1/blocks/${hex()}`, { token: me.token })).code, 'not_found')
})

test('deleting an account leaves nothing of it behind', async () => {
  const handle = `h${hex(6)}`
  const gone = await account({ name: 'Zebedee Gone', handle })
  const stays = await account({ name: 'Stays', handle: `h${hex(6)}` })
  const mine = await publish(server, gone, { title: 'Quokka plan' })
  const theirs = await publish(server, stays, { title: 'Stays' })
  await ok('PUT', '/v1/me/profile', { token: gone.token, body: { name: 'Zebedee Gone', handle, line: 'Quokka', links } })
  await ok('PUT', `/v1/follows/${stays.id}`, { token: gone.token })
  await ok('PUT', `/v1/follows/${gone.id}`, { token: stays.token })
  const other = await account()
  await ok('PUT', `/v1/blocks/${other.id}`, { token: gone.token })
  await ok('PUT', `/v1/blocks/${gone.id}`, { token: other.token })
  await ok('POST', `/v1/plans/${theirs}/use`, { token: gone.token, body: { consent: true } })
  await ok('POST', `/v1/plans/${mine}/use`, { token: stays.token, body: { consent: true } })
  await ok('POST', '/v1/reports', { token: gone.token, body: { about: 'plan', id: theirs, reason: 'spam' } })
  await ok('POST', '/v1/reports', { token: stays.token, body: { about: 'plan', id: mine, reason: 'spam' } })
  await ok('POST', '/v1/reports', { token: stays.token, body: { about: 'profile', id: gone.id, reason: 'abuse', note: 'note' } })

  await ok('DELETE', '/v1/me', { token: gone.token })

  assert.equal((await call('GET', '/v1/me', { token: gone.token })).code, 'signed_out')
  assert.equal((await call('GET', `/v1/profiles/${handle}`)).code, 'not_found')
  assert.equal((await call('GET', `/v1/plans/${mine}`)).code, 'not_found')
  assert.equal((await ok('GET', `/v1/plans/${theirs}`)).summary.uses, 0)
  const tables = (await db.prepare("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE '\\_cf%' ESCAPE '\\' AND name NOT LIKE 'sqlite%' AND name <> 'd1_migrations'").all()).results.map((r) => r.name)
  assert.ok(tables.includes('accounts') && tables.includes('plan_search_content'), tables.join())
  const traces = [gone.id, gone.sub, handle, mine, 'Zebedee', 'Quokka', 'quokka']
  for (const table of tables) {
    const rows = (await db.prepare(`SELECT * FROM "${table}"`).all()).results
    const held = JSON.stringify(rows, (_, v) => (Array.isArray(v) && v.every(Number.isInteger) ? Buffer.from(v).toString('latin1') : v))
    for (const trace of traces) assert.ok(!held.includes(trace), `${table} still holds ${trace}`)
  }
  assert.equal((await db.prepare('SELECT count(*) AS n FROM plan_search WHERE plan_search MATCH ?').bind('quokka').first()).n, 0)
  // The same Google account starts again from nothing.
  const back = await ok('POST', '/v1/sessions', { body: { id_token: idToken(gone.sub), born: { year: 1990, month: 1 } } })
  assert.notEqual(back.account_id, gone.id)
})

test('nothing is published for someone without a name, or under 18', async () => {
  const nameless = await account()
  const child = await account({ born: young(), name: 'Young' })
  const put = (person) => call('PUT', `/v1/plans/${hex()}`, { token: person.token, body: planFile() })
  assert.equal((await put(nameless)).code, 'name_needed')
  assert.equal((await put(child)).code, 'adults_only')
})
