// The daily job removes what has run out, and only that.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { hex, start } from './harness.mjs'

const server = await start()
const { ok, account, db, daily, logs } = server

test('old sessions, writes, bars and nonces go; current ones stay', async () => {
  const [old, current] = [await account({ name: 'Old' }), await account({ name: 'Current' })]
  const now = Date.now()
  const day = 86_400_000
  await db.prepare('UPDATE sessions SET expires_at = ? WHERE account_id = ?').bind(now - 1000, old.id).run()
  await db.prepare('UPDATE writes SET at = ? WHERE account_id = ?').bind(now - 31 * day, old.id).run()
  await db.prepare('UPDATE writes SET at = ? WHERE account_id = ?').bind(now - 29 * day, current.id).run()
  for (const [reason, until] of [['under_13', now - 1000], ['under_13', now + day], ['removed', null]]) {
    await db.prepare('INSERT INTO barred (key, reason, until) VALUES (?, ?, ?)').bind(hex(32), reason, until).run()
  }
  await db.prepare('INSERT INTO used_nonces (hash, expires_at) VALUES (?, ?)').bind(hex(32), now - 1000).run()
  const nonces = () => db.prepare('SELECT count(*) AS n FROM used_nonces').first('n')
  assert.equal(await nonces(), 3)

  await daily()

  const of = (table, person) => db.prepare(`SELECT count(*) AS n FROM ${table} WHERE account_id = ?`).bind(person.id).first('n')
  assert.deepEqual([await of('sessions', old), await of('sessions', current)], [0, 1])
  assert.deepEqual([await of('writes', old), await of('writes', current)], [0, 1])
  const bars = (await db.prepare('SELECT reason, until FROM barred ORDER BY reason').all()).results
  assert.deepEqual(bars.map((b) => b.reason), ['removed', 'under_13'])
  assert.equal(await nonces(), 2)
  await ok('GET', '/v1/me', { token: current.token })
})

test('one removal failing does not stop the others, and is logged without personal data', async () => {
  const person = await account({ name: 'Quokka' })
  const past = Date.now() - 31 * 86400_000
  await db.prepare('UPDATE sessions SET expires_at = ? WHERE account_id = ?').bind(past, person.id).run()
  await db.prepare('UPDATE writes SET at = ? WHERE account_id = ?').bind(past, person.id).run()
  await db.prepare('CREATE TRIGGER broken BEFORE DELETE ON sessions BEGIN SELECT RAISE(ABORT, \'broken "Quokka"\'); END').run()
  logs.length = 0
  await daily()
  await db.prepare('DROP TRIGGER broken').run()
  assert.equal(await db.prepare('SELECT count(*) AS n FROM writes WHERE account_id = ?').bind(person.id).first('n'), 0)
  const said = logs.join('\n')
  assert.match(said, /daily job: expired_sessions/)
  assert.ok(!said.includes('Quokka') && !said.includes(person.id), said)
})
