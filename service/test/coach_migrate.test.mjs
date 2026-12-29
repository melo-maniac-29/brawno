// 0003 on a database as it is deployed, with the team workouts' 0002, and with rows already in it.
// The other tests run it on 0001 alone, which is all this branch has until the two are merged.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { DatabaseSync } from 'node:sqlite'
import { test } from 'node:test'
import { root } from './harness.mjs'

const migration = (name) => fs.readFileSync(path.join(root, 'migrations', name), 'utf8')

function teams() {
  if (fs.existsSync(path.join(root, 'migrations/0002_teams.sql'))) return migration('0002_teams.sql')
  return execFileSync('git', ['show', 'feat/team:service/migrations/0002_teams.sql'], { cwd: root, encoding: 'utf8' })
}

test('0003 applies over 0001 and 0002, with accounts in them', () => {
  const db = new DatabaseSync(':memory:')
  db.exec('PRAGMA foreign_keys = ON')
  db.exec(migration('0001_first.sql'))
  db.exec(teams())
  const add = db.prepare('INSERT INTO accounts (id, adult_month, created_at, updated_at) VALUES (?, 0, 0, 0)')
  add.run('a')
  add.run('b')
  db.exec(migration('0003_coaching.sql'))
  db.exec("INSERT INTO coaching (client_id, trainer_id, n, from_ms, history, weight, notes) VALUES ('a', 'b', 1, 0, 0, 0, 0)")
  assert.equal(db.prepare("SELECT clients FROM accounts WHERE id = 'b'").get().clients, 1)
  // Deleting either one notes the store to be emptied.
  db.exec("DELETE FROM accounts WHERE id = 'b'")
  assert.deepEqual({ ...db.prepare('SELECT * FROM coach_wipe').get() }, { client_id: 'a', n: 1 })
  assert.equal(db.prepare('SELECT count(*) AS n FROM coaching').get().n, 0)
})
