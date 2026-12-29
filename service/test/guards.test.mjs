// Checks that only matter when something else has gone wrong or happens at the same moment. Each test
// fails when the check it names is taken out.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { KEYS_URL, everyPage, hex, makeKey, planFile, publish, sha256, start } from './harness.mjs'

const server = await start()
const { call, ok, account, db } = server

/** Runs a statement inside the next write, after the permission checks and before what it guards. */
async function meanwhile(sql, run) {
  await db.prepare(`CREATE TRIGGER meanwhile AFTER INSERT ON writes BEGIN ${sql}; END`).run()
  try {
    return await run()
  } finally {
    await db.prepare('DROP TRIGGER meanwhile').run()
  }
}

test('a block arriving while following is heeded', async () => {
  const [me, other] = [await account({ name: 'Me', handle: `h${hex(6)}` }), await account({ name: 'Other', handle: `h${hex(6)}` })]
  for (const [from, to] of [[me, other], [other, me]]) {
    await meanwhile(`INSERT INTO blocks (account_id, other_id, n, name) VALUES ('${from.id}', '${to.id}', ${Date.now()}, '')`, () =>
      ok('PUT', `/v1/follows/${other.id}`, { token: me.token }),
    )
    assert.equal(await db.prepare('SELECT count(*) AS n FROM follows WHERE account_id = ?').bind(me.id).first('n'), 0)
    await db.prepare('DELETE FROM blocks').run()
  }
})

test('publishing and taking down touch only a plan that is still your own', async () => {
  const [me, other] = [await account({ name: 'Me' }), await account({ name: 'Other' })]
  const id = await publish(server, me, { title: 'Before' })
  const theirs = () => db.prepare('SELECT owner_id, title, version FROM plans WHERE id = ?').bind(id).first()
  const change = `UPDATE plans SET owner_id = '${other.id}' WHERE id = '${id}'`
  await meanwhile(change, () => call('PUT', `/v1/plans/${id}`, { token: me.token, body: planFile({ title: 'After' }) }))
  assert.deepEqual(await theirs(), { owner_id: other.id, title: 'Before', version: 1 })

  await db.prepare('UPDATE plans SET owner_id = ? WHERE id = ?').bind(me.id, id).run()
  await meanwhile(change, () => call('DELETE', `/v1/plans/${id}`, { token: me.token }))
  assert.deepEqual(await theirs(), { owner_id: other.id, title: 'Before', version: 1 })
})

test('a block keeps plans out of every list and search, both ways', async () => {
  const [author, reader] = [await account({ name: 'Author', handle: `h${hex(6)}` }), await account({ name: 'Reader', handle: `h${hex(6)}` })]
  const id = await publish(server, author, { title: 'Blockable ibex' })
  const lists = ['', '?place=gym', '?days=2', '?place=gym&days=2', '?q=ibex']
  const has = async (who, query) => (await everyPage(server, `/v1/plans${query}`, { token: who.token })).some((p) => p.id === id)
  for (const query of lists) assert.ok(await has(reader, query), query)
  for (const [from, to] of [[reader, author], [author, reader]]) {
    await ok('PUT', `/v1/blocks/${to.id}`, { token: from.token })
    for (const query of lists) assert.ok(!(await has(reader, query)), query)
    const handle = (await ok('GET', '/v1/me', { token: author.token })).handle
    assert.equal((await call('GET', `/v1/profiles/${handle}/plans`, { token: reader.token })).code, 'not_found')
    await ok('DELETE', `/v1/blocks/${to.id}`, { token: from.token })
  }
})

test('a hidden or rejected plan is in no list of the profile', async () => {
  const author = await account({ name: 'Author', handle: `h${hex(6)}` })
  const { handle } = await ok('GET', '/v1/me', { token: author.token })
  const id = await publish(server, author)
  const listed = async () => (await ok('GET', `/v1/profiles/${handle}/plans`)).items.map((p) => p.id)
  assert.deepEqual(await listed(), [id])
  for (const status of ['hidden', 'rejected']) {
    await db.prepare('UPDATE plans SET status = ? WHERE id = ?').bind(status, id).run()
    assert.deepEqual(await listed(), [], status)
  }
})

test('an id used while publishing is not taken over', async () => {
  const me = await account({ name: 'Me' })
  const id = hex()
  await meanwhile(`INSERT INTO used_plan_ids (hash) VALUES ('${sha256(id)}')`, async () => {
    assert.equal((await call('PUT', `/v1/plans/${id}`, { token: me.token, body: planFile() })).code, 'not_found')
  })
  assert.equal(await db.prepare('SELECT count(*) AS n FROM plans WHERE id = ?').bind(id).first('n'), 0)
})

const keyFetches = (server) => server.fetched.filter((url) => url === KEYS_URL).length

test('an unknown key id makes us ask Google again only once a minute', async () => {
  const fresh = await start()
  const born = { year: 1990, month: 5 }
  assert.equal((await fresh.signIn(hex(8), { born })).status, 200)
  for (let i = 0; i < 3; i++) assert.equal((await fresh.signIn(hex(8), { born, how: { key: makeKey(`unknown-${i}`) } })).code, 'bad_token')
  assert.equal(keyFetches(fresh), 1)
})
