// What the trainer tests share: adults with names, a relation, and what a phone would send.
import assert from 'node:assert/strict'
import { DatabaseSync } from 'node:sqlite'
import fs from 'node:fs'
import path from 'node:path'
import { hex, planFile, start } from './harness.mjs'

export { hex }

export const DAY = 86_400_000
// The start of today, as a phone sends it. Any later and, after 11:00 UTC, the first day counted would be tomorrow.
export const today = () => Date.now() - (Date.now() % DAY)
export const date = (ms) => new Date(ms).toISOString().slice(0, 10)
export const monday = (ms = Date.now()) => date(ms - ((new Date(ms).getUTCDay() + 6) % 7) * DAY)
export const tomorrow = () => date(Date.now() + DAY)

export const week = (title = 'My week', notes) =>
  planFile({
    title,
    days: 2,
    week: [0, null, null, 0, null, null, null],
    routines: [{ name: title, exercises: [{ id: 'bodyweight-squat', ...(notes && { notes }), sets: [{ count: 3, reps: [8, 12], rest: 90 }] }] }],
  })
export const day = (title = 'One day', notes) => {
  const { week: _, ...plan } = week(title, notes)
  return { ...plan, days: 1 }
}

export const change = (key, value, more = {}) => ({ id: hex(), key, value, ...more })

export const workout = (at = Date.now() - 3600_000, more = {}) => ({
  uid: hex(),
  started_ms: at,
  ended_ms: at + 2400_000,
  date: date(at),
  name: 'Push',
  exercises: [{ id: 'bodyweight-squat', name: 'Squat', sets: [{ type: 'normal', reps: 10, weight_g: 60_000 }] }],
  ...more,
})

export async function coachServer(options) {
  const server = await start(options)
  const { ok, call, db, mf } = server

  const person = (name = `P${hex(3)}`, options = {}) => server.account({ name, handle: `h${hex(6)}`, ...options })

  async function follow(a, b) {
    await ok('PUT', `/v1/follows/${b.id}`, { token: a.token })
    await ok('PUT', `/v1/follows/${a.id}`, { token: b.token })
  }

  // The relation each client has, as their phone and the trainer's would keep it.
  const relations = new Map()
  const relation = (client) => relations.get(client.id)

  const invite = (trainer, body = {}) => ok('POST', '/v1/coach/invites', { token: trainer.token, body })
  const accept = async (client, code, more = {}) => {
    const answer = await call('POST', '/v1/coach/accept', { token: client.token, body: { code, from_ms: today(), ...more } })
    if (answer.status === 200) relations.set(client.id, answer.json.trainer.relation)
    return answer
  }
  const end = (client, body = {}, more = {}) =>
    call('POST', '/v1/coach/end', { token: client.token, body: { relation: relation(client), ...body }, ...more })
  const share = (client, sharing, more = {}) =>
    call('PUT', '/v1/coach/sharing', { token: client.token, body: { relation: relation(client), history: false, weight: false, notes: false, ...sharing }, ...more })

  /** A trainer and a client who accepted. */
  async function pair(sharing = {}, trainer, client) {
    trainer ??= await person()
    client ??= await person()
    const { code } = await invite(trainer)
    const answer = await accept(client, code, sharing)
    assert.equal(answer.status, 200, JSON.stringify(answer.json))
    return { trainer, client, relation: answer.json.trainer.relation }
  }

  const sync = (client, body = {}) =>
    call('POST', '/v1/coach/sync', { token: client.token, body: { relation: relation(client), week_of: monday(), ...body } })
  const synced = async (client, body) => {
    const answer = await sync(client, body)
    assert.equal(answer.status, 200, JSON.stringify(answer.json))
    return answer.json
  }
  const plan = (trainer, client, changes, more = {}) =>
    ok('PUT', `/v1/clients/${client.id}/plan`, { token: trainer.token, body: { relation: relation(client), changes, ...more } })
  const training = (trainer, client, since = 0) =>
    ok('GET', `/v1/clients/${client.id}/training?since=${since}`, { token: trainer.token })
  const logged = (trainer, client, after = 0) =>
    ok('GET', `/v1/clients/${client.id}/workouts?after=${after}`, { token: trainer.token })
  const clients = (trainer, cursor) => ok('GET', `/v1/clients${cursor ? `?cursor=${cursor}` : ''}`, { token: trainer.token })

  /** The object's own database, read from disk: what is really still stored for a client. */
  async function stored(client) {
    const space = await mf.getDurableObjectNamespace('COACH')
    const id = space.idFromName(client.id).toString()
    const file = fs.readdirSync(server.persist, { recursive: true }).find((f) => f.endsWith(`${id}.sqlite`))
    if (!file) return null
    const sqlite = new DatabaseSync(path.join(server.persist, file), { readOnly: true })
    try {
      const rows = (table) => {
        const there = sqlite.prepare("SELECT 1 FROM sqlite_master WHERE name = ?").get(table)
        return there ? sqlite.prepare(`SELECT * FROM ${table}`).all() : []
      }
      return Object.fromEntries(['meta', 'slots', 'log', 'workouts', 'weights', 'theirs', 'ours'].map((t) => [t, rows(t)]))
    } finally {
      sqlite.close()
    }
  }

  /** Writes to an object's own database, behind its back. */
  async function behind(client, statements) {
    const space = await mf.getDurableObjectNamespace('COACH')
    const id = space.idFromName(client.id).toString()
    const file = fs.readdirSync(server.persist, { recursive: true }).find((f) => f.endsWith(`${id}.sqlite`))
    const sqlite = new DatabaseSync(path.join(server.persist, file))
    try {
      sqlite.exec('PRAGMA busy_timeout = 5000')
      sqlite.exec(statements)
    } finally {
      sqlite.close()
    }
  }

  return { ...server, behind, person, follow, invite, accept, pair, end, share, relation, sync, synced, plan, training, logged, clients, stored }
}
