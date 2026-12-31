// The People page: who of my friends trains today, how many follow, and removing a follower.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { hex, start } from './harness.mjs'

const server = await start()
const { call, ok, account, db } = server
const person = (born) => account({ name: 'A', handle: `h${hex(6)}`, born })
const follow = (from, to) => ok('PUT', `/v1/follows/${to.id}`, { token: from.token })
const friends = async (me) => (await ok('GET', '/v1/me/friends', { token: me.token })).items
const counts = (me) => ok('GET', '/v1/me/counts', { token: me.token })
const monday = (weeksBack = 0) => {
  const now = new Date()
  const day = Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())
  return new Date(day - (((now.getUTCDay() + 6) % 7) + 7 * weeksBack) * 86400_000).toISOString().slice(0, 10)
}
const week = { of: monday(), days: [{ name: 'Legs', done: 1 }, null, null, null, null, null, null] }
const show = (who, audience) =>
  ok('PUT', '/v1/me/shown', { token: who.token, body: { n: 1, week: audience === 'nobody' ? { for: audience } : { for: audience, data: week } } })

test('a friend carries the week they show to friends, and nothing else does', async () => {
  const [me, shows, hides] = [await person(), await person(), await person()]
  for (const other of [shows, hides]) {
    await follow(me, other)
    await follow(other, me)
  }
  await show(shows, 'friends')
  await show(hides, 'nobody')
  const byId = Object.fromEntries((await friends(me)).map((p) => [p.id, p]))
  assert.deepEqual(byId[shows.id].week, week)
  assert.ok(!('week' in byId[hides.id]))
  // The list of those I follow says nothing of weeks.
  const following = (await ok('GET', '/v1/me/following', { token: me.token })).items
  assert.ok(following.every((p) => !('week' in p)))
  // One that is long over is not read out.
  await db.prepare('UPDATE shown SET week_of = ? WHERE account_id = ?').bind(monday(2), shows.id).run()
  assert.ok((await friends(me)).every((p) => !('week' in p)))
})

test('how many I follow, follow me and are blocked', async () => {
  const [me, a, b, c] = [await person(), await person(), await person(), await person()]
  assert.deepEqual(await counts(me), { following: 0, followers: 0, blocked: 0 })
  await follow(me, a)
  await follow(a, me)
  await follow(b, me)
  await ok('PUT', `/v1/blocks/${c.id}`, { token: me.token })
  assert.deepEqual(await counts(me), { following: 1, followers: 2, blocked: 1 })
  // A follow made under 18 is in no count of followers, as in the list.
  const young = await account({ born: { year: new Date().getUTCFullYear() - 15, month: 1 } })
  await follow(young, me)
  assert.equal((await counts(me)).followers, 2)
  assert.equal((await call('GET', '/v1/me/counts')).code, 'signed_out')
})

test('followers are counted to 1,001 and no further', async () => {
  const me = await person()
  await db.prepare(`WITH RECURSIVE i(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM i WHERE x < 1100)
    INSERT INTO accounts (id, adult_month, name, created_at, updated_at) SELECT printf('f%031x', x), 0, 'F', 0, 0 FROM i`).run()
  await db.prepare(`WITH RECURSIVE i(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM i WHERE x < 1100)
    INSERT INTO follows (account_id, other_id, n, shown) SELECT printf('f%031x', x), ?, x + 100000, 1 FROM i`).bind(me.id).run()
  assert.equal((await counts(me)).followers, 1001)
})

test('removing a follower ends their following and nothing else', async () => {
  const [me, other] = [await person(), await person()]
  await follow(me, other)
  await follow(other, me)
  const writeId = hex()
  await ok('DELETE', `/v1/followers/${other.id}`, { token: me.token, writeId })
  await ok('DELETE', `/v1/followers/${other.id}`, { token: me.token, writeId })
  assert.deepEqual(await counts(me), { following: 1, followers: 0, blocked: 0 })
  assert.deepEqual(await counts(other), { following: 0, followers: 1, blocked: 0 })
  assert.deepEqual(await friends(me), [])
  // They can follow again: blocking is what stops that.
  await follow(other, me)
  assert.equal((await counts(me)).followers, 1)
  // Nobody there, or one who never followed, is answered the same.
  await ok('DELETE', `/v1/followers/${hex()}`, { token: me.token })
  assert.equal((await call('DELETE', `/v1/followers/${other.id}`)).code, 'signed_out')
})
