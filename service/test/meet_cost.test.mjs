// What planned workouts cost the database: each request as the Worker makes it, with every row read
// and written counted, triggers and indexes too. The bounds are what README.md says.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { meetServer } from './meet_harness.mjs'

const counting = `
import Worker from './index.js'
export * from './index.js'
let read = 0, written = 0
const add = (result) => {
  read += result.meta.rows_read
  written += result.meta.rows_written
  return result
}
const counted = (statement) => ({
  statement,
  bind: (...values) => counted(statement.bind(...values)),
  first: async (column) => {
    const row = add(await statement.all()).results[0] ?? null
    return column && row ? row[column] : row
  },
  all: async () => add(await statement.all()),
  run: async () => add(await statement.run()),
})
export default class extends Worker {
  async fetch(request) {
    if (!this.env.DB.counted) {
      const prepare = this.env.DB.prepare.bind(this.env.DB)
      const batch = this.env.DB.batch.bind(this.env.DB)
      this.env.DB.counted = true
      this.env.DB.prepare = (sql) => counted(prepare(sql))
      this.env.DB.batch = async (list) => (await batch(list.map((s) => s.statement))).map(add)
    }
    if (new URL(request.url).pathname === '/cost') {
      const spent = [read, written]
      read = written = 0
      return Response.json(spent)
    }
    return super.fetch(request)
  }
}
`

const server = await meetServer({ entry: counting })
const { mf, db, friends, person, follow, make, inbox, look, answer, start, ok, daily } = server
const spent = async () => (await mf.dispatchFetch('http://brawno.test/cost')).json()

// Among others, so that a scan would show.
await db.prepare(`WITH RECURSIVE i(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM i WHERE x < 999)
  INSERT INTO accounts (id, adult_month, handle, name, created_at, updated_at)
  SELECT printf('%032x', x), 0, 'crowd' || x, 'Crowd ' || x, 0, 0 FROM i`).run()
await db.prepare(`INSERT INTO meets (id, host_id, code, plan, starts, last_start, every)
  SELECT 'c' || substr(id, 2), id, 'c' || substr(id, 20), '{"title":"x"}', '[[9000000000000,0]]', 9000000000000, 0
  FROM accounts`).run()

test('a day of a planned workout of three reads and writes this much', async (t) => {
  const [host, guest] = await friends('Host', 'Guest')
  const other = await person()
  await follow(host, other)
  const comer = await person()
  const total = [0, 0]
  const step = async (name, run, most) => {
    await spent()
    await run()
    const [read, written] = await spent()
    t.diagnostic(`${name}: ${read} read, ${written} written`)
    assert.ok(read <= most[0] && written <= most[1], `${name}: ${read} read, ${written} written`)
    total[0] += read
    total[1] += written
  }
  let made
  await step('ask two friends', async () => (made = await make(host, { starts: [[Date.now() + 3_600_000, 0]], people: [guest.id, other.id] })), [60, 25])
  await step('inbox, one of three', () => inbox(guest), [30, 0])
  await step('inbox, nothing', () => inbox(comer), [8, 0])
  await step('open', () => ok('GET', `/v1/meets/${made.id}`, { token: guest.token }), [25, 2])
  await step('answer', () => answer(guest, made.id, { answer: 'yes', version: 1 }), [40, 10])
  await step('look by code', () => look(comer, made.code), [20, 3])
  await step('start', () => start(host, made.id, made.starts[0][0]), [30, 30])
  await step('join', () => start(guest, made.id, made.starts[0][0]), [40, 20])
  await step('change the time', () => make(host, { id: made.id, starts: [[Date.now() + 7_200_000, 0]], version: 1 }), [60, 20])
  await step('cancel', () => ok('DELETE', `/v1/meets/${made.id}`, { token: host.token }), [30, 25])
  // One that ran its course, with both asked and a session started.
  const over = await make(host, { starts: [[Date.now(), 0]], people: [guest.id, other.id] })
  await start(guest, over.id, over.starts[0][0])
  await db.prepare('UPDATE meets SET last_start = 0 WHERE id IN (?1, ?2)').bind(made.id, over.id).run()
  await spent()
  await daily()
  const [read, written] = await spent()
  // With the other daily jobs, on what this test left: that one, and the cancelled one.
  t.diagnostic(`the daily job: ${read} read, ${written} written`)
  t.diagnostic(`in all: ${total[0]} read, ${total[1]} written`)
})
