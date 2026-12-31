// 0003 on a database as it is deployed, with the team workouts' 0002, and with rows already in it.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import path from 'node:path'
import { DatabaseSync } from 'node:sqlite'
import { test } from 'node:test'
import { root } from './harness.mjs'

const migration = (name) => fs.readFileSync(path.join(root, 'migrations', name), 'utf8')

test('0003 applies over 0001 and 0002, with accounts in them', () => {
  const db = new DatabaseSync(':memory:')
  db.exec('PRAGMA foreign_keys = ON')
  db.exec(migration('0001_first.sql'))
  db.exec(migration('0002_teams.sql'))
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

// The Worker that is live (3d68db2) goes on working on the table after 0004, and so does a rollback to it.
test('the live Worker’s statements read and write coaching rows after 0004, asks and all', () => {
  const db = new DatabaseSync(':memory:')
  db.exec('PRAGMA foreign_keys = ON')
  for (const name of ['0001_first.sql', '0002_teams.sql', '0003_coaching.sql', '0004_profile.sql']) db.exec(migration(name))
  const add = db.prepare("INSERT INTO accounts (id, adult_month, name, created_at, updated_at) VALUES (?, 0, 'N', 0, 0)")
  add.run('c')
  add.run('t')
  db.exec("INSERT INTO coach_invites (code, trainer_id, expires_at) VALUES ('code', 't', 9)")
  db.prepare(`INSERT INTO coaching (client_id, trainer_id, n, from_ms, history, weight, notes)
                     SELECT ?1, i.trainer_id, ?2, ?3, ?4, ?5, ?6 FROM coach_invites i
                     WHERE i.code = ?7 AND i.expires_at > ?8 AND i.trainer_id <> ?1
                     AND (i.client_id IS NULL OR i.client_id = ?1)`).run('c', 1, 0, 0, 0, 0, 'code', 1)
  const asks = () => db.prepare('SELECT asks FROM coaching').get().asks
  assert.equal(asks(), 0)
  const relation = db.prepare(`SELECT client_id, trainer_id, n, rev, from_ms, history, weight, notes
                 FROM coaching WHERE client_id = ?1`).get('c')
  assert.deepEqual([relation.trainer_id, relation.n], ['t', 1])
  assert.throws(() => db.exec('UPDATE coaching SET asks = 256'), /CHECK/)
  // As this Worker left it, before going back.
  db.exec('UPDATE coaching SET asks = 129')
  db.prepare(`UPDATE coaching SET last_ms = ?3, week_of = ?4, planned = ?5, done = ?6
                 WHERE client_id = ?1 AND n = ?2
                 AND (last_ms IS NOT ?3 OR week_of IS NOT ?4 OR planned <> ?5 OR done <> ?6)`).run('c', 1, 5, '2026-12-28', 127, 1)
  db.prepare(`UPDATE coaching SET history = ?3, weight = ?4, notes = ?5, rev = rev + 1
                         WHERE client_id = ?1 AND n = ?2 AND (history <> ?3 OR weight <> ?4 OR notes <> ?5)`).run('c', 1, 1, 0, 0)
  const listed = db
    .prepare(`SELECT c.n, c.client_id, a.handle, a.name, c.from_ms, c.history, c.weight, c.notes,
  c.last_ms, c.week_of, c.planned, c.done
FROM coaching c JOIN accounts a ON a.id = c.client_id
WHERE c.trainer_id = ?1 AND c.n > ?2
ORDER BY c.n LIMIT 21`)
    .get('t', 0)
  assert.deepEqual([listed.history, listed.last_ms, listed.planned, listed.done], [1, 5, 127, 1])
  assert.equal(asks(), 129)
  db.prepare('DELETE FROM coaching WHERE client_id = ?1 AND n = ?2').run('c', 1)
  assert.equal(db.prepare('SELECT count(*) AS n FROM coaching').get().n, 0)
})
