// What each thing a person does costs, on a local database of 10,000 accounts and 100,000 plans:
// `node test/bench/cost.mjs`, after service/check or a build. Rows as D1 counts them. Prints each
// request's rows, then every query that was run with how SQLite finds its rows.
import fs from 'node:fs'
import { meetServer, hex, routine } from '../meet_harness.mjs'
import { planFile } from '../harness.mjs'

const counting = `
import Worker from './index.js'
export * from './index.js'
let read = 0, written = 0, requests = 0
const seen = new Set()
const add = (result) => { read += result.meta.rows_read; written += result.meta.rows_written; return result }
const counted = (statement, sql) => ({
  statement,
  bind: (...values) => counted(statement.bind(...values), sql),
  first: async (column) => {
    const row = add(await statement.all()).results[0] ?? null
    return column && row ? row[column] : row
  },
  all: async () => add(await statement.all()),
  run: async () => add(await statement.run()),
})
export default class extends Worker {
  hook() {
    if (this.env.DB.counted) return
    const prepare = this.env.DB.prepare.bind(this.env.DB)
    const batch = this.env.DB.batch.bind(this.env.DB)
    this.env.DB.counted = true
    this.env.DB.prepare = (sql) => (seen.add(sql), counted(prepare(sql), sql))
    this.env.DB.batch = async (list) => (await batch(list.map((s) => s.statement))).map(add)
  }
  async fetch(request) {
    this.hook()
    const path = new URL(request.url).pathname
    if (path === '/cost') {
      const spent = [requests, read, written]
      requests = read = written = 0
      return Response.json(spent)
    }
    if (path === '/queries') return Response.json([...seen])
    requests++
    return super.fetch(request)
  }
  async scheduled(event) {
    this.hook()
    requests++
    return super.scheduled(event)
  }
}
`

const server = await meetServer({ entry: counting })
const { mf, db, ok, person, follow, account, signIn, daily } = server
const run = (sql) => db.prepare(sql).run()
const series = (n) => `WITH RECURSIVE i(x) AS (SELECT 0 UNION ALL SELECT x + 1 FROM i WHERE x < ${n - 1})`
const id = (x) => `printf('%032x', ${x})`
const now = Date.now()

console.error('filling')
await run(`${series(10000)} INSERT INTO accounts (id, adult_month, handle, name, created_at, updated_at)
  SELECT ${id('x')}, 0, 'crowd' || x, 'Crowd ' || x, 0, 0 FROM i`)
await run(`${series(10000)} INSERT INTO sign_ins (provider, subject, account_id, key) SELECT 'google', 's' || x, ${id('x')}, 'k' || x FROM i`)
await run(`${series(10000)} INSERT INTO sessions (token_hash, account_id, expires_at) SELECT 't' || x, ${id('x')}, ${now + 8e9} FROM i`)
await run(`${series(100000)} INSERT INTO writes (account_id, id, request, at) SELECT ${id('x % 10000')}, ${id('x')}, 'r', ${now} - x FROM i`)
await run(`${series(100000)} INSERT INTO plans (n, id, owner_id, status, title, about, place, days, file, uses, created_at, updated_at)
  SELECT x + 1, ${id('x + 500000')}, ${id('x % 10000')}, 'listed', 'Plan ' || x, 'For anyone',
  CASE x % 3 WHEN 0 THEN 'gym' WHEN 1 THEN 'dumbbells' ELSE 'none' END, x % 7 + 1, '{}', x % 50, 0, 0 FROM i`)
await run(`${series(100000)} INSERT OR IGNORE INTO follows (account_id, other_id, n, shown)
  SELECT ${id('x % 10000')}, ${id('(x % 10000 + 1 + x / 10000 * 7) % 10000')}, x + 1, 1 FROM i`)
await run(`${series(2000)} INSERT OR IGNORE INTO blocks (account_id, other_id, n, name) SELECT ${id('x')}, ${id('x + 5000')}, x + 1, '' FROM i`)
await run(`${series(5000)} INSERT INTO shown (account_id, n, year_for, lift_for, week_for, may_name) SELECT ${id('x')}, 1, 1, 0, 0, 0 FROM i`)
await run(`${series(2000)} INSERT INTO meets (id, host_id, code, plan, starts, last_start, every)
  SELECT 'c' || substr(${id('x')}, 2), ${id('x')}, 'c' || substr(${id('x')}, 20), '{"title":"x"}', '[[9000000000000,0]]', 9000000000000, 0 FROM i`)
await run(`${series(5000)} INSERT OR IGNORE INTO meet_people (meet_id, account_id)
  SELECT 'c' || substr(${id('x % 2000')}, 2), ${id('(x % 2000 + 1 + x / 2000) % 10000')} FROM i`)

const spent = async () => (await mf.dispatchFetch('http://brawno.test/cost')).json()
const table = []
const step = async (name, work) => {
  await spent()
  const out = await work()
  const [requests, read, written] = await spent()
  table.push([name, requests, read, written])
  return out
}

// A person with 100 friends and followers, 20 plans of their own.
const me = await person('Meera', { handle: 'meera' })
const mate = await person('Ravi', { handle: 'ravi' })
await follow(me, mate)
await run(`${series(100)} INSERT INTO follows (account_id, other_id, n, shown) SELECT '${me.id}', ${id('x')}, 5000000 + x, 1 FROM i`)
await run(`${series(100)} INSERT INTO follows (account_id, other_id, n, shown) SELECT ${id('x')}, '${me.id}', 6000000 + x, 1 FROM i`)
await run('UPDATE accounts SET trusted = 1 WHERE id = \'' + me.id + '\'')
const get = (url, who = me) => ok('GET', url, { token: who.token })

await step('sign in', () => signIn(me.sub))
await step('GET /v1/me', () => get('/v1/me'))
await step('GET /v1/me/inbox', () => get('/v1/me/inbox'))
await step('GET /v1/me/shown', () => get('/v1/me/shown'))
await step('PUT /v1/me/shown', () => ok('PUT', '/v1/me/shown', { token: me.token, body: { n: 1, week: { for: 'friends' } } }))
await step('unfollow', () => ok('DELETE', `/v1/follows/${mate.id}`, { token: me.token }))
await step('follow', () => ok('PUT', `/v1/follows/${mate.id}`, { token: me.token }))
await step('People: counts', () => get('/v1/me/counts'))
await step('People: friends', () => get('/v1/me/friends'))
await step('People: followers', () => get('/v1/me/followers'))
await step('People: inbox', () => get('/v1/me/inbox'))
await step('People: invites', () => get('/v1/me/invites'))
await step('profile', () => get('/v1/profiles/ravi'))
await step('profile: their plans', () => get('/v1/profiles/crowd5/plans'))
const planId = hex()
await step('publish a plan', () => ok('PUT', `/v1/plans/${planId}`, { token: me.token, body: planFile() }))
await step('my plans', () => get('/v1/me/plans'))
await step('browse, signed in', () => get('/v1/plans'))
await step('browse, signed out', () => ok('GET', '/v1/plans'))
await step('browse gym, 3 days', () => get('/v1/plans?place=gym&days=3'))
await step('search', () => get('/v1/plans?q=plan'))
await step('open a plan', () => get(`/v1/plans/${planId}`))
await step('block', () => ok('PUT', `/v1/blocks/${'f'.repeat(32)}`, { token: me.token }))
const team = await step('start a team', () => ok('POST', '/v1/teams', { token: me.token, body: routine() }))
await step('join a team', () => ok('POST', '/v1/teams/join', { token: mate.token, body: { code: team.code } }))
await step('my team', () => get('/v1/me/team'))

// A trainer with 20 clients.
const trainer = await person('Tara')
const client = await person('Cy')
await run(`${series(20)} INSERT INTO coaching (client_id, trainer_id, n, from_ms, history, weight, notes)
  SELECT ${id('x + 3000')}, '${trainer.id}', x + 1, 0, 0, 0, 0 FROM i`)
const invite = await ok('POST', '/v1/coach/invites', { token: trainer.token, body: {} })
const accepted = await ok('POST', '/v1/coach/accept', { token: client.token, body: { code: invite.code, from_ms: Date.now() - 3600_000 } })
const relation = accepted.trainer.relation
const at = Date.now() - 3600_000
const date = new Date(at).toISOString().slice(0, 10)
const monday = new Date(at - ((new Date(at).getUTCDay() + 6) % 7) * 86400_000).toISOString().slice(0, 10)
const workout = { uid: hex(), started_ms: at, ended_ms: at + 2400_000, date, name: 'Push', exercises: [{ id: 'bodyweight-squat', name: 'Squat', sets: [{ type: 'normal', reps: 10, weight_g: 60000 }] }] }
await step('client: sync a finished workout', () => ok('POST', '/v1/coach/sync', { token: client.token, body: { relation, week_of: monday, workouts: [workout] } }))
await step('client: GET /v1/coach', () => get('/v1/coach', client))
await step('client: GET /v1/coach/training', () => get('/v1/coach/training?since=0', client))
await step('trainer: GET /v1/clients', () => get('/v1/clients', trainer))
await step('trainer: GET /v1/coach/invites', () => get('/v1/coach/invites', trainer))
await step('trainer: a client\'s training', () => get(`/v1/clients/${client.id}/training?since=0`, trainer))
await step('daily cron', daily)
await step('5-minute cron', async () => (await mf.getWorker()).scheduled({ cron: '*/5 * * * *' }))

console.log('| what | requests | rows read | rows written |\n|---|---|---|---|')
for (const row of table) console.log(`| ${row.join(' | ')} |`)

// Also those written in the code that the steps above did not reach. The objects' own database
// (coach_store.rs) is another, and those built with format! are named below.
const written = fs.readdirSync('src').filter((f) => f.endsWith('.rs') && f !== 'coach_store.rs').flatMap((f) =>
  [...fs.readFileSync(`src/${f}`, 'utf8').matchAll(/"((?:SELECT|INSERT|UPDATE|DELETE)\b(?:[^"\\]|\\[\s\S])*)"/g)].map((m) => m[1]).filter((q) => /\b(FROM|INTO|SET)\b/.test(q)))
const run_ = await (await mf.dispatchFetch('http://brawno.test/queries')).json()
const all = [...new Set([...run_, ...written, ...fs.readdirSync('src/queries').map((f) => fs.readFileSync(`src/queries/${f}`, 'utf8'))])]
const skipped = []
console.log(`\n${all.length} queries, and how SQLite finds their rows (only those with a SCAN or a sort are named):`)
for (const sql of all) {
  if (/\{\w*\}/.test(sql)) { skipped.push(sql); continue }
  const binds = Math.max(0, ...[...sql.matchAll(/\?(\d+)/g)].map((m) => Number(m[1])))
  const steps = (await db.prepare(`EXPLAIN QUERY PLAN ${sql}`).bind(...Array(binds).fill(null)).all()).results.map((r) => r.detail)
  const bad = steps.filter((s) => (/^SCAN/.test(s) && !s.includes('VIRTUAL TABLE')) || s.includes('TEMP B-TREE') || s.includes('AUTOMATIC'))
  if (bad.length) console.log(`- ${sql.replace(/\s+/g, ' ').slice(0, 110)}\n    ${bad.join(' | ')}`)
}
for (const sql of skipped) console.log(`- not explained (built in code): ${sql.replace(/\s+/g, ' ').slice(0, 90)}`)
await mf.dispose()
process.exit(0)
