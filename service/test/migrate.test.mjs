// The real database holds 0001 already, with people's rows in it: the later migrations must apply to
// such a database and keep them. Applied by wrangler, as when deploying.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { after, test } from 'node:test'
import { root } from './harness.mjs'

const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'brawno-migrate-'))
after(() => fs.rmSync(dir, { recursive: true, force: true }))
fs.mkdirSync(path.join(dir, 'migrations'))
const config = path.join(dir, 'wrangler.json')
const database = { binding: 'DB', database_name: 'brawno', database_id: 'local', migrations_dir: 'migrations' }
fs.writeFileSync(config, JSON.stringify({ name: 'migrate', compatibility_date: '2026-12-01', send_metrics: false, d1_databases: [database] }))

const wrangler = (...args) =>
  execFileSync(path.join(root, 'node_modules/.bin/wrangler'), ['d1', ...args, '--local', '--config', config, '--persist-to', path.join(dir, 'state')], {
    encoding: 'utf8',
    stdio: 'pipe',
    env: { ...process.env, WRANGLER_SEND_METRICS: 'false', CI: 'true' },
  })
const run = (sql) => {
  const out = wrangler('execute', 'DB', '--json', '--command', sql)
  return JSON.parse(out.slice(out.indexOf('[')))[0].results
}
const add = (name) => fs.copyFileSync(path.join(root, 'migrations', name), path.join(dir, 'migrations', name))

test('later migrations apply to a database with 0001 and rows in it', () => {
  const [first, ...later] = fs.readdirSync(path.join(root, 'migrations')).sort()
  add(first)
  wrangler('migrations', 'apply', 'DB')
  const id = 'a'.repeat(32)
  run(`INSERT INTO accounts (id, adult_month, name, created_at, updated_at) VALUES ('${id}', 0, 'Old', 1, 1)`)
  run(`INSERT INTO sign_ins (provider, subject, account_id, key) VALUES ('google', 's', '${id}', 'k')`)
  run(`INSERT INTO plans (n, id, owner_id, status, title, about, place, days, file, created_at, updated_at)
       VALUES (1, '${id}', '${id}', 'listed', 'Old plan', '', 'gym', 1, '{}', 1, 1)`)
  run(`INSERT INTO blocks (account_id, other_id, n, name) VALUES ('${id}', 'gone', 1, 'Them')`)

  later.forEach(add)
  wrangler('migrations', 'apply', 'DB')

  assert.deepEqual(run('SELECT name, teams_today, joins_today, team_day, join_day FROM accounts'), [
    { name: 'Old', teams_today: 0, joins_today: 0, team_day: 0, join_day: 0 },
  ])
  assert.deepEqual(run('SELECT title FROM plans'), [{ title: 'Old plan' }])
  // No avatar yet, and nothing shown.
  assert.deepEqual(run('SELECT avatar FROM accounts'), [{ avatar: '' }])
  assert.deepEqual(run('SELECT name, avatar FROM blocks'), [{ name: 'Them', avatar: '' }])
  run(`INSERT INTO shown (account_id, n, year_for, lift_for, week_for, may_name) VALUES ('${id}', 1, 0, 0, 0, 1)`)
  // Counting starts with those made from now on; one from before is counted when they next open.
  assert.deepEqual(run('SELECT seen_week FROM accounts'), [{ seen_week: null }])
  assert.deepEqual(run('SELECT count(*) AS n FROM weekly'), [{ n: 0 }])
  run(`UPDATE accounts SET seen_week = 7 WHERE id = '${id}'`)
  assert.deepEqual(run('SELECT week, made, opened FROM weekly'), [{ week: 7, made: 0, opened: 1 }])
  // The new tables work with the old rows, and go with them.
  run(`INSERT INTO teams (id, host_id, code, ends_at) VALUES ('t', '${id}', 'c', 2)`)
  run(`INSERT INTO team_members (account_id, team_id) VALUES ('${id}', 't')`)
  run(`INSERT INTO meets (id, host_id, code, plan, starts, last_start, every) VALUES ('m', '${id}', 'code', '{}', '[]', 1, 0)`)
  run(`INSERT INTO meet_people (meet_id, account_id) VALUES ('m', '${id}')`)
  run(`INSERT INTO meet_starts (meet_id, start, team_id) VALUES ('m', 1, 't')`)
  run(`DELETE FROM accounts WHERE id = '${id}'`)
  assert.deepEqual(run('SELECT host_id FROM teams'), [{ host_id: null }])
  assert.deepEqual(run('SELECT count(*) AS n FROM team_members'), [{ n: 0 }])
  assert.deepEqual(run('SELECT count(*) AS n FROM shown'), [{ n: 0 }])
  assert.deepEqual(run('SELECT (SELECT count(*) FROM meets) + (SELECT count(*) FROM meet_people) + (SELECT count(*) FROM meet_starts) AS n'), [{ n: 0 }])
})
