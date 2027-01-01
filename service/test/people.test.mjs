import assert from 'node:assert/strict'
import { test } from 'node:test'
import { everyPage, hex, planFile, publish, start } from './harness.mjs'

const server = await start()
const { call, ok, account, db } = server
const young = () => ({ year: new Date().getUTCFullYear() - 17, month: 1 })
const edit = (person, body, options) => call('PUT', '/v1/me/profile', { token: person.token, body, ...options })
const links = [{ url: 'https://instagram.com/someone' }]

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
    { name: 'A', links: [{ url: 'http://example.com' }] },
    { name: 'A', links: [{ url: 'javascript:alert(1)' }] },
    { name: 'A', links: [{ url: 'https://bank.example@evil.example' }] },
    { name: 'A', links: [{ url: 'https://xn--pple-43d.com' }] },
    { name: 'A', links: [{ url: 'https://www.XN--pple-43d.com/a' }] },
    { name: 'A', links: [{ url: 'https://%D0%B0pple.com' }] },
    { name: 'A', links: [{ url: 'https://аpple.com' }] },
    { name: 'A', links: Array(6).fill(links[0]) },
  ]
  for (const body of bad) assert.equal((await edit(person, body)).code, 'bad_request', JSON.stringify(body))
  assert.equal((await edit(person, { name: 'A', links: Array(5).fill(links[0]) })).status, 200)
})

test('a link has no name of its own, so it cannot pass for another address', async () => {
  const handle = `h${hex(6)}`
  const person = await account()
  await ok('PUT', '/v1/me/profile', { token: person.token, body: { name: 'A', handle, links: [{ name: 'paypal.com', url: 'https://evil.example' }] } })
  assert.deepEqual((await ok('GET', `/v1/profiles/${handle}`)).links, [{ url: 'https://evil.example/' }])
})

test('handles that could pass for the app or its staff are refused', async () => {
  const person = await account()
  const refused = ['brawno_app', 'the_brawno', 'br4wno', 'b_r_a_w_n_o', 'admin', 'admin_sam', 'adm1n', '4dm_in', 'moderator7', 'm0d3r4t0r', 'official', 'off1c1al_x', 'offlclal', 'support', 'supp0rt_desk', '5upport']
  for (const handle of refused) assert.equal((await edit(person, { name: 'A', handle })).code, 'bad_request', handle)
  for (const handle of [`badminton_${hex(3)}`, `unofficial_${hex(3)}`, `brawny_${hex(3)}`]) assert.equal((await edit(person, { name: 'A', handle })).status, 200, handle)
})

/** As if the account had taken its handle 8 days ago. */
const settle = (person) => db.prepare('UPDATE accounts SET handle_since = handle_since - ? WHERE id = ?').bind(8 * 86400_000, person.id).run()

test('a freed handle is held 90 days, for the one who had it', async () => {
  const [owner, other] = [await account(), await account()]
  const handle = `h${hex(6)}`
  const take = (person, name = 'A') => edit(person, { name, handle })
  await take(owner)
  await settle(owner)
  await ok('PUT', '/v1/me/profile', { token: owner.token, body: { name: 'A', handle: `h${hex(6)}` } })
  assert.equal((await take(other)).code, 'handle_taken')
  const held = await db.prepare('SELECT until FROM held_handles WHERE handle = ?').bind(handle).first('until')
  assert.ok(Math.abs(held - (Date.now() + 90 * 86400_000)) < 60_000)
  assert.equal((await take(owner)).status, 200, 'the former owner takes it back')
  await ok('PUT', '/v1/me/profile', { token: owner.token, body: { name: 'A' } })
  assert.equal((await take(other)).code, 'handle_taken')
  await db.prepare('UPDATE held_handles SET until = ?').bind(Date.now() - 1).run()
  await server.daily()
  assert.equal(await db.prepare('SELECT count(*) AS n FROM held_handles WHERE handle = ?').bind(handle).first('n'), 0)
  assert.equal((await take(other)).status, 200)
  // Deleting the account holds it too, without saying whose it was.
  await settle(other)
  await ok('DELETE', '/v1/me', { token: other.token })
  assert.equal((await take(await account())).code, 'handle_taken')
  assert.equal(await db.prepare('SELECT account_id FROM held_handles WHERE handle = ?').bind(handle).first('account_id'), null)
})

test('a handle is held only when it was used for 7 days, so nobody can lock many', async () => {
  const [owner, other] = [await account(), await account()]
  const [short, kept, gone] = [`h${hex(6)}`, `h${hex(6)}`, `h${hex(6)}`]
  const take = (person, handle) => edit(person, { name: 'A', handle })
  await take(owner, short)
  // Saving the profile again does not start the 7 days over, nor does it shorten them.
  await db.prepare('UPDATE accounts SET handle_since = ? WHERE id = ?').bind(Date.now() - 6 * 86400_000, owner.id).run()
  await ok('PUT', '/v1/me/profile', { token: owner.token, body: { name: 'B', handle: short } })
  await take(owner, kept)
  assert.equal((await take(other, short)).status, 200, 'free at once')
  await settle(owner)
  await ok('PUT', '/v1/me/profile', { token: owner.token, body: { name: 'A' } })
  assert.equal((await take(other, kept)).code, 'handle_taken')
  // Taken back and given up again at once, it stays held: it was used long enough before.
  assert.equal((await take(owner, kept)).status, 200)
  await ok('PUT', '/v1/me/profile', { token: owner.token, body: { name: 'A' } })
  assert.equal((await take(other, kept)).code, 'handle_taken')
  // The same when the account goes.
  const leaver = await account()
  await take(leaver, gone)
  await ok('DELETE', '/v1/me', { token: leaver.token })
  assert.equal((await take(other, gone)).status, 200)
})

test('a handle can be changed 3 times a month', async () => {
  const person = await account()
  const take = async (handle) => (await edit(person, { name: 'A', handle })).code ?? 'ok'
  const mine = `h${hex(6)}`
  assert.deepEqual([await take(`h${hex(6)}`), await take(`h${hex(6)}`), await take(mine), await take(`h${hex(6)}`)], ['ok', 'ok', 'ok', 'too_many'])
  // Everything else can still be changed, and the handle given up.
  assert.equal(await take(mine), 'ok')
  assert.equal((await edit(person, { name: 'Other', handle: mine })).status, 200)
  assert.equal((await edit(person, { name: 'A' })).status, 200)
  assert.equal(await take(`h${hex(6)}`), 'too_many')
  await db.prepare('UPDATE accounts SET handle_month = handle_month - 1 WHERE id = ?').bind(person.id).run()
  assert.equal(await take(`h${hex(6)}`), 'ok')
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

test('under 18 stores no profile, so a handle or a name cannot give a child away', async () => {
  const child = await account({ born: young() })
  const adult = await account()
  const handle = `h${hex(6)}`
  for (const body of [{ name: 'Young' }, { name: 'Young', handle }, { name: 'Young', links }, { name: 'Young', line: 'x', town: 'y' }]) {
    const answer = await edit(child, body)
    assert.deepEqual([answer.status, answer.code], [403, 'adults_only'])
  }
  const row = await db.prepare('SELECT handle, name, line, town, links FROM accounts WHERE id = ?').bind(child.id).first()
  assert.deepEqual(row, { handle: null, name: '', line: '', town: '', links: '[]' })
  assert.equal((await edit(adult, { name: 'Adult', handle })).status, 200)
})

test('under 18, and an account that has not chosen a profile, cannot be followed or reported', async () => {
  const child = await account({ born: young() })
  const quiet = await account()
  const adult = await account({ name: 'Adult', handle: `h${hex(6)}` })
  for (const id of [child.id, quiet.id, hex()]) {
    assert.equal((await call('PUT', `/v1/follows/${id}`, { token: adult.token })).code, 'not_found')
    assert.equal((await call('POST', '/v1/reports', { token: adult.token, body: { about: 'profile', id, reason: 'spam' } })).code, 'not_found')
  }
})

test('nothing becomes public by turning 18: it takes a choice', async () => {
  const child = await account({ born: young() })
  const adult = await account({ name: 'Adult', handle: `h${hex(6)}` })
  const followers = async () => (await ok('GET', '/v1/me/followers', { token: adult.token })).items.map((p) => p.id)
  await ok('PUT', `/v1/follows/${adult.id}`, { token: child.token })
  assert.equal((await ok('GET', '/v1/me/following', { token: child.token })).items.length, 1)
  assert.deepEqual(await followers(), [])
  // The eighteenth birthday passes.
  await db.prepare('UPDATE accounts SET adult_month = 0 WHERE id = ?').bind(child.id).run()
  assert.equal((await ok('GET', '/v1/me', { token: child.token })).adult, true)
  assert.deepEqual(await followers(), [])
  assert.equal((await call('PUT', `/v1/follows/${child.id}`, { token: adult.token })).code, 'not_found')
  // Saving a profile is the choice to have one; following again is the choice to be seen there.
  await ok('PUT', '/v1/me/profile', { token: child.token, body: { name: 'Grown' } })
  await ok('PUT', `/v1/follows/${child.id}`, { token: adult.token })
  assert.deepEqual(await followers(), [])
  await ok('PUT', `/v1/follows/${adult.id}`, { token: child.token })
  assert.deepEqual(await followers(), [child.id])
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
})

test('the block list shows only what was visible when blocking, and tells nothing about an id', async () => {
  const theirs = `h${hex(6)}`
  const a = await account({ name: 'Before', handle: `h${hex(6)}` })
  const b = await account({ name: 'Bee', handle: theirs })
  const c = await account({ name: 'Cee', handle: `h${hex(6)}` })
  const child = await account({ born: young() })
  const blocks = async (who) => (await ok('GET', '/v1/me/blocks', { token: who.token })).items
  const block = async (who, id) => (await call('PUT', `/v1/blocks/${id}`, { token: who.token })).status

  await ok('PUT', `/v1/blocks/${b.id}`, { token: a.token })
  // Blocking back shows nothing of the one who blocked first, whatever they are called now.
  await ok('PUT', '/v1/me/profile', { token: a.token, body: { name: 'After', handle: `h${hex(6)}` } })
  await ok('PUT', `/v1/blocks/${a.id}`, { token: b.token })
  assert.deepEqual(await blocks(b), [{ id: a.id, handle: null, name: '' }])
  // What was visible is kept as it was then.
  await ok('PUT', '/v1/me/profile', { token: b.token, body: { name: 'Renamed', handle: `h${hex(6)}` } })
  assert.deepEqual(await blocks(a), [{ id: b.id, handle: theirs, name: 'Bee' }])

  // An id of nobody, of a child and of someone hidden all answer alike and list alike.
  const nobody = hex()
  await ok('PUT', `/v1/blocks/${nobody}`, { token: c.token })
  assert.deepEqual([await block(c, child.id), await block(c, nobody), await block(c, 'x')], [204, 204, 404])
  assert.deepEqual(await blocks(c), [
    { id: child.id, handle: null, name: '' },
    { id: nobody, handle: null, name: '' },
  ])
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

  await settle(gone)
  await ok('DELETE', '/v1/me', { token: gone.token })

  assert.equal((await call('GET', '/v1/me', { token: gone.token })).code, 'signed_out')
  assert.equal((await call('GET', `/v1/profiles/${handle}`)).code, 'not_found')
  assert.equal((await call('GET', `/v1/plans/${mine}`)).code, 'not_found')
  assert.equal((await ok('GET', `/v1/plans/${theirs}`)).summary.uses, 0)
  const tables = (await db.prepare("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE '\\_cf%' ESCAPE '\\' AND name NOT LIKE 'sqlite%' AND name <> 'd1_migrations'").all()).results.map((r) => r.name)
  assert.ok(tables.includes('accounts') && tables.includes('plan_search_content'), tables.join())
  // The handle itself stays held for 90 days, with no word of whose it was (held_handles).
  const traces = [gone.id, gone.sub, mine, 'Zebedee', 'Quokka', 'quokka']
  assert.ok(tables.includes('sign_ins'))
  for (const table of tables) {
    if (table !== 'held_handles') assert.ok(!JSON.stringify((await db.prepare(`SELECT * FROM "${table}"`).all()).results).includes(handle), `${table} still holds the handle`)
    const rows = (await db.prepare(`SELECT * FROM "${table}"`).all()).results
    const held = JSON.stringify(rows, (_, v) => (Array.isArray(v) && v.every(Number.isInteger) ? Buffer.from(v).toString('latin1') : v))
    for (const trace of traces) assert.ok(!held.includes(trace), `${table} still holds ${trace}`)
  }
  assert.equal((await db.prepare('SELECT count(*) AS n FROM plan_search WHERE plan_search MATCH ?').bind('quokka').first()).n, 0)
  // The same Google account starts again from nothing.
  const back = (await server.signIn(gone.sub, { born: { year: 1990, month: 1 } })).json
  assert.notEqual(back.account_id, gone.id)
})

test('nothing is published for someone without a name, or under 18', async () => {
  const nameless = await account()
  const child = await account({ born: young() })
  const put = (person) => call('PUT', `/v1/plans/${hex()}`, { token: person.token, body: planFile() })
  assert.equal((await put(nameless)).code, 'name_needed')
  assert.equal((await put(child)).code, 'adults_only')
})

test('a report still arrives from the one who blocked, and never from the one who was blocked', async () => {
  const author = await account({ name: 'Author', handle: `h${hex(6)}` })
  const [blocker, blocked, both] = [await account(), await account(), await account()]
  const id = await publish(server, author, {})
  await ok('PUT', `/v1/blocks/${author.id}`, { token: blocker.token })
  await ok('PUT', `/v1/blocks/${blocked.id}`, { token: author.token })
  await ok('PUT', `/v1/blocks/${both.id}`, { token: author.token })
  await ok('PUT', `/v1/blocks/${author.id}`, { token: both.token })
  const absent = await call('POST', '/v1/reports', { token: blocker.token, body: { about: 'profile', id: hex(), reason: 'spam' } })
  for (const body of [{ about: 'profile', id: author.id, reason: 'spam' }, { about: 'plan', id, reason: 'spam' }]) {
    assert.equal((await call('POST', '/v1/reports', { token: blocker.token, body })).status, 204, body.about)
    for (const token of [blocked.token, both.token]) {
      const refused = await call('POST', '/v1/reports', { token, body })
      assert.deepEqual([refused.status, refused.json], [absent.status, absent.json], body.about)
    }
  }
  // Nothing else opens to the one who blocked.
  assert.equal((await call('GET', `/v1/plans/${id}`, { token: blocker.token })).code, 'not_found')
  assert.equal((await call('PUT', `/v1/follows/${author.id}`, { token: blocker.token })).code, 'not_found')
})
