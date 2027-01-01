// What is counted of how many use the app (README.md, Counting): new accounts and who opened, by week.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { test } from 'node:test'
import { hex, root, start } from './harness.mjs'

const server = await start()
const { call, ok, account, signIn, db } = server
const born = { year: 1990, month: 5 }

// Days since 1970 of this week's Monday, by the service's clock (UTC).
const day = Math.floor(Date.now() / 86400_000)
const monday = day - ((day + 3) % 7)
const weeks = async () => (await db.prepare('SELECT week, made, opened FROM weekly ORDER BY week').all()).results
const row = async (id) => db.prepare('SELECT seen_week FROM accounts WHERE id = ?').bind(id).first()
const opened = async (token) => ok('POST', '/v1/me/opened', { token })
const reset = () => db.prepare('DELETE FROM weekly').run()

test('a new account is counted in its week, and opening again the same week counts nothing more', async () => {
  await reset()
  const person = await account()
  assert.deepEqual(await row(person.id), { seen_week: monday })
  assert.deepEqual(await weeks(), [{ week: monday, made: 1, opened: 1 }])
  assert.deepEqual(await opened(person.token), { adult: true })
  await signIn(person.sub, { born })
  assert.deepEqual(await weeks(), [{ week: monday, made: 1, opened: 1 }])
})

test('a later week counts once, by opening or by signing in, and stays after the account is deleted', async () => {
  await reset()
  const [one, two] = [await account(), await account()]
  await db.prepare('UPDATE accounts SET seen_week = seen_week - 7 WHERE id IN (?, ?)').bind(one.id, two.id).run()
  await db.prepare('DELETE FROM weekly').run()
  await opened(one.token)
  await opened(one.token)
  assert.equal((await signIn(two.sub)).status, 200)
  assert.deepEqual(await weeks(), [{ week: monday, made: 0, opened: 2 }])
  await ok('DELETE', '/v1/me', { token: one.token })
  assert.deepEqual(await weeks(), [{ week: monday, made: 0, opened: 2 }])
  // Nothing in the counts says who.
  assert.deepEqual(Object.keys((await weeks())[0]), ['week', 'made', 'opened'])
})

test('opening needs a sign-in, and keeps a session that is used from running out', async () => {
  assert.equal((await call('POST', '/v1/me/opened')).code, 'signed_out')
  assert.equal((await call('POST', '/v1/me/opened', { token: hex(32) })).code, 'signed_out')
  const person = await account()
  const ends = async () => db.prepare('SELECT expires_at AS n FROM sessions WHERE account_id = ?').bind(person.id).first('n')
  const fresh = await ends()
  await opened(person.token)
  assert.equal(await ends(), fresh, 'a new one is not written again')
  await db.prepare('UPDATE sessions SET expires_at = ? WHERE account_id = ?').bind(Date.now() + 5 * 86400_000, person.id).run()
  await opened(person.token)
  assert.ok((await ends()) > Date.now() + 89 * 86400_000)
})

test('the maintainer can print the numbers', async () => {
  await reset()
  await db.prepare('DELETE FROM accounts').run()
  await account()
  await db.prepare('INSERT INTO weekly (week, made, opened) VALUES (?, 3, 9)').bind(monday - 7).run()
  const out = execFileSync(path.join(root, 'review'), ['--persist-to', server.persist, 'numbers'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] })
  const date = (d) => new Date(d * 86400_000).toISOString().slice(0, 10)
  assert.match(out, /{"accounts_now":1,"accounts_ever_made":4}/)
  assert.match(out, new RegExp(`{"week":"${date(monday)}","made":1,"opened":1}\\s*{"week":"${date(monday - 7)}","made":3,"opened":9}`))
})

test('a gym is one address for many people: signing in allows as many a minute as asking to', () => {
  const text = fs.readFileSync(path.join(root, 'wrangler.jsonc'), 'utf8')
  const limit = (name) => Number(text.match(new RegExp(`"${name}"[^}]*"limit": (\\d+)`))[1])
  assert.ok(limit('LIMIT_SIGN_IN') >= 60)
  assert.equal(limit('LIMIT_SIGN_IN'), limit('LIMIT_NONCE'))
})
