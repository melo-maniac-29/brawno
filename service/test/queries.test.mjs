// Every list query uses an index, and browsing stays cheap with 100,000 plans. The queries are the
// files the Worker is built with, so what is checked here is what runs.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { test } from 'node:test'
import { root, start } from './harness.mjs'

const server = await start()
const { db, ok } = server
const dir = path.join(root, 'src/queries')
const query = (name) => fs.readFileSync(path.join(dir, `${name}.sql`), 'utf8')

const PLANS = 100_000
const TOP = 9_000_000_000_000_000
const run = (sql) => db.prepare(sql).run()
// More plans an author than anyone may publish, so the limit is lifted for this.
await run('DROP TRIGGER plans_limit')
// 1,000 authors, 100 plans each; places, days and uses spread over them, so that there are many ties.
await run(`WITH RECURSIVE i(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM i WHERE x < 999)
  INSERT INTO accounts (id, adult_month, handle, name, created_at, updated_at)
  SELECT printf('%032x', x), 0, 'author' || x, 'Author ' || x, 0, 0 FROM i`)
await run(`WITH RECURSIVE i(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM i WHERE x < ${PLANS - 1})
  INSERT INTO plans (n, id, owner_id, status, title, about, place, days, file, uses, created_at, updated_at)
  SELECT x + 1, printf('%032x', x), printf('%032x', x % 1000), CASE WHEN x % 1000 = 999 THEN 'waiting' ELSE 'listed' END,
    CASE WHEN x % 5000 = 0 THEN 'Rare kettlebell ' || x ELSE 'Plan ' || x END, 'For anyone',
    CASE x % 3 WHEN 0 THEN 'gym' WHEN 1 THEN 'dumbbells' ELSE 'none' END, x % 7 + 1, '{}', x % 50, 0, 0 FROM i`)
await run(`WITH RECURSIVE i(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM i WHERE x < 999)
  INSERT INTO follows (account_id, other_id, n, shown) SELECT printf('%032x', 0), printf('%032x', x), x + 1, 1 FROM i`)

const viewer = '0'.repeat(32)
const values = {
  browse: [TOP, TOP, viewer],
  browse_place: [TOP, TOP, viewer, 'gym'],
  browse_days: [TOP, TOP, viewer, 3],
  browse_place_days: [TOP, TOP, viewer, 'none', 7],
  search: ['{title about} : ("plan"*) AND tags : "pgym" AND tags : "d3"', TOP, viewer],
  my_plans: [viewer, TOP],
  their_plans: [viewer, TOP],
  following: [viewer, TOP],
  followers: [viewer, TOP],
  blocked: [viewer, TOP],
  counts: [viewer],
  profile: ['author1', viewer, 0],
  shown_mine: [viewer],
  shown_put: [viewer, 1, 0, null, null, 0, null, 0, null, null, 0, 1],
  expired_sessions: [0],
  expired_writes: [0],
  expired_bars: [0],
  expired_nonces: [0],
  expired_handles: [0],
  expired_spent_writes: [0],
  expired_teams: [0],
  expired_shown: [0],
  expired_meet_plans: [0],
  expired_meets: [0],
  expired_push: [0],
  push_count: ['[]', 0, ',asked,', viewer],
  push_to: ['[]', ',asked,'],
  my_meets: [viewer, 0],
  meet_people: ['[]', viewer],
  my_invites: [viewer, 0],
  friends: [viewer, TOP],
  to_review: [],
  coach_clients: [viewer, 0],
  coach_invites: [viewer, 0],
  coach_invited: [viewer, 0],
  coach_expired: [0],
  coach_sent_old: [0],
  reported: [],
}

test('every list query is checked here', () => {
  assert.deepEqual(fs.readdirSync(dir).map((f) => f.replace('.sql', '')).sort(), Object.keys(values).sort())
})

for (const [name, bound] of Object.entries(values)) {
  test(`${name} uses an index`, async () => {
    const steps = (await db.prepare(`EXPLAIN QUERY PLAN ${query(name)}`).bind(...bound).all()).results.map((r) => r.detail)
    for (const step of steps) {
      // The search index is a virtual table: its "scan" is the lookup of the words.
      if (/^SCAN \w+ VIRTUAL TABLE INDEX/.test(step)) continue
      // Reading what a LIMITed subquery gave: how it got that is another step, checked like any.
      if (name === 'counts' && step.startsWith('SCAN (subquery')) continue
      // Once a day, over every row: each has to be looked at, and there is no index to keep up for it.
      if (name === 'expired_shown' || name === 'expired_meet_plans') continue
      assert.ok(!/^SCAN/.test(step) || /USING (COVERING )?INDEX/.test(step), `reads a whole table: ${steps.join(' | ')}`)
      assert.ok(!step.includes('TEMP B-TREE FOR ORDER BY'), `sorts everything first: ${steps.join(' | ')}`)
      assert.ok(!step.includes('AUTOMATIC'), `builds an index each time: ${steps.join(' | ')}`)
    }
  })
}

test(`a page of ${PLANS} plans is found without reading them all`, async (t) => {
  const page = async (name, bound) => {
    const { results, meta } = await db.prepare(query(name)).bind(...bound).all()
    t.diagnostic(`${name} ${JSON.stringify(bound.slice(0, 2))}: ${results.length} rows, ${meta.rows_read} read, ${meta.duration} ms`)
    assert.equal(results.length, 21, name)
    assert.ok(meta.rows_read < 500, `${name} read ${meta.rows_read} rows`)
    return results
  }
  for (const name of ['browse', 'browse_place', 'browse_days', 'browse_place_days']) {
    const first = await page(name, values[name])
    const last = first[19]
    await page(name, [last.uses, last.n, ...values[name].slice(2)])
    // Deep in the list costs the same.
    await page(name, [1, 50_000, ...values[name].slice(2)])
  }
  // Text search, at the start of its list and deep in it.
  for (const bound of [['{title about} : ("plan"*)', TOP, viewer], values.search]) {
    const first = await page('search', bound)
    await page('search', [bound[0], first[19].n, viewer])
    await page('search', [bound[0], 5_000, viewer])
  }
})

test('walking through ties gives every plan once', async () => {
  const seen = new Set()
  let cursor = null
  for (let i = 0; i < 100; i++) {
    const answer = await ok('GET', `/v1/plans?place=gym&days=1${cursor ? `&cursor=${cursor}` : ''}`)
    for (const item of answer.items) {
      assert.ok(!seen.has(item.id), 'a plan twice')
      seen.add(item.id)
    }
    cursor = answer.next
    if (!cursor) break
  }
  const count = await db.prepare("SELECT count(*) AS n FROM plans WHERE status = 'listed' AND place = 'gym' AND days = 1").first('n')
  assert.equal(seen.size, Math.min(count, 2000))
})

test('a search for something rare finds it among them all', async () => {
  const found = await ok('GET', '/v1/plans?q=kettle')
  assert.equal(found.items.length, 20)
  assert.equal(found.next, null)
})
