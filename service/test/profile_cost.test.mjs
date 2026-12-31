// What the profile costs the database: opening one, and the weekly send. The statements are those the
// Worker is built with, run as it runs them, among enough other accounts that a scan would show.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { test } from 'node:test'
import { root, sha256, start } from './harness.mjs'

const server = await start()
const { account, ok, db } = server
const query = (name) => fs.readFileSync(path.join(root, `src/queries/${name}.sql`), 'utf8')

await db.prepare(`WITH RECURSIVE i(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM i WHERE x < 999)
  INSERT INTO accounts (id, adult_month, handle, name, created_at, updated_at)
  SELECT printf('%032x', x), 0, 'crowd' || x, 'Crowd ' || x, 0, 0 FROM i`).run()
await db.prepare(`INSERT INTO shown (account_id, n, year_for, lift_for, week_for, may_name)
  SELECT id, 1, 0, 0, 0, 0 FROM accounts`).run()

const [me, friend] = [await account({ name: 'Me', handle: 'me_here' }), await account({ name: 'Friend', handle: 'friend_here' })]
await ok('PUT', `/v1/follows/${me.id}`, { token: friend.token })
await ok('PUT', `/v1/follows/${friend.id}`, { token: me.token })

const state = (n, weeks) => ({
  n,
  year: { for: 'friends', data: { weeks: weeks.padStart(52, '-'), to: '2026-12-21' } },
  lift: { for: 'anyone' },
  week: { for: 'friends' },
})
await ok('PUT', '/v1/me/shown', { token: me.token, body: state(1, '1') })

async function cost(sql, ...bound) {
  const { meta } = await db.prepare(sql).bind(...bound).run()
  return [meta.rows_read, meta.rows_written]
}
const session = (who) =>
  cost(`SELECT a.id, a.adult_month, a.trusted FROM sessions s JOIN accounts a ON a.id = s.account_id
        WHERE s.token_hash = ?1 AND s.expires_at > ?2`, sha256(who.token), Date.now())
const sum = (...costs) => costs.reduce(([r, w], [read, written]) => [r + read, w + written], [0, 0])

test('opening a friend’s profile reads a handful of rows and writes none', async (t) => {
  const steps = [await session(friend), await cost(query('profile'), 'me_here', friend.id, Math.floor(Date.now() / 1000))]
  const [read, written] = sum(...steps)
  t.diagnostic(`session ${steps[0]}, profile ${steps[1]}: ${read} read, ${written} written`)
  assert.ok(read <= 10 && written === 0, `${read} read, ${written} written`)
})

test('the weekly send reads a few rows and writes two', async (t) => {
  const today = Math.floor(Date.now() / 86_400_000)
  const count = `UPDATE accounts SET writes_today = CASE WHEN write_day = ?2 THEN writes_today + 1 ELSE 1 END,
    write_day = ?2 WHERE id = ?1 AND (write_day <> ?2 OR writes_today < ?3) RETURNING writes_today AS n`
  const steps = [
    await session(me),
    await cost(query('shown_mine'), me.id),
    await cost(count, me.id, today, 200),
    await cost(query('shown_put'), me.id, 2, 1, '1'.padStart(52, '-'), '2026-12-28', 2, null, 1, null, null, 0, 1),
  ]
  const [read, written] = sum(...steps)
  t.diagnostic(`session ${steps[0]}, stored ${steps[1]}, count ${steps[2]}, put ${steps[3]}: ${read} read, ${written} written`)
  assert.ok(read <= 12 && written <= 2, `${read} read, ${written} written`)
})

test('the daily job reads each row once, and writes those out of date', async (t) => {
  const rows = await db.prepare('SELECT count(*) AS n FROM shown').first('n')
  await db.prepare("UPDATE shown SET year_for = 1, year = 'x', year_to = '2000-01-03' WHERE account_id IN (SELECT account_id FROM shown LIMIT 10)").run()
  const [read, written] = await cost(query('expired_shown'), Date.now())
  t.diagnostic(`${rows} rows, 10 out of date: ${read} read, ${written} written`)
  assert.ok(read <= rows && written === 10, `${read} read, ${written} written`)
})
