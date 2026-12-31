// What the tests of planned workouts share: friends, and the requests a phone makes.
import assert from 'node:assert/strict'
import { hex } from './harness.mjs'
import { routine, teamServer } from './team_harness.mjs'

export { hex, routine }
export const HOUR = 3_600_000
export const DAY = 24 * HOUR

export async function meetServer(options) {
  const server = await teamServer(options)
  const { call, ok, db, person, follow } = server

  /** Two who follow each other. */
  async function friends(a, b) {
    const two = [await person(a), await person(b)]
    await follow(...two)
    return two
  }

  /** Making or changing one: everything a phone sends, with what `changes` says instead. */
  const ask = (host, { id = hex(), ...changes } = {}, { writeId } = {}) =>
    call('PUT', `/v1/meets/${id}`, {
      token: host.token,
      writeId,
      body: {
        plan: routine(),
        starts: [[Date.now() + DAY / 2, 0]],
        every: false,
        people: [],
        ...(changes.version === undefined ? {} : { plan_version: 1 }),
        ...changes,
      },
    })

  /** The same, expected to work. A change sends the dates it has unless it says others. */
  async function make(host, changes = {}, how) {
    const sent = { ...changes }
    if (sent.id && sent.version !== undefined) {
      const now = await ok('GET', `/v1/meets/${sent.id}`, { token: host.token })
      sent.starts ??= now.starts
      sent.plan_version ??= now.plan_version
    }
    const answer = await ask(host, sent, how)
    assert.equal(answer.status, 200, JSON.stringify(answer.json))
    return answer.json
  }

  const inbox = (who) => ok('GET', '/v1/me/inbox', { token: who.token })
  const look = (who, code) => call('POST', '/v1/meets/look', { token: who.token, body: { code } })
  const answer = (who, id, body, writeId) => call('PUT', `/v1/meets/${id}/answer`, { token: who.token, body, writeId })
  const start = (who, id, at) => call('POST', `/v1/meets/${id}/start`, { token: who.token, body: { start: at } })

  /** Which of `ids` still have rows. */
  const byId = async (table, column, ids) => {
    const query = `SELECT DISTINCT ${column} AS id FROM ${table} WHERE ${column} IN (${ids.map(() => '?')})`
    return (await db.prepare(query).bind(...ids).all()).results.map((r) => r.id)
  }

  return { ...server, friends, ask, make, inbox, look, answer, start, byId }
}
