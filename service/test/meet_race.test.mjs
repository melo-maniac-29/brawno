// Two who tap "Start" at the same moment. Locally they hardly ever overlap, so the first one's new
// session is held before anything of it is written, until the second has made its own.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { setTimeout as sleep } from 'node:timers/promises'
import { meetServer } from './meet_harness.mjs'

const held = `
import Worker, { Team as Real } from './index.js'
let step = 'free'
export default class extends Worker {
  async fetch(request) {
    const { pathname } = new URL(request.url)
    if (!pathname.startsWith('/step')) return super.fetch(request)
    if (pathname === '/step/hold') step = 'waiting'
    if (pathname === '/step/free') step = 'free'
    return new Response(step)
  }
}
export class Team extends Real {
  async fetch(request) {
    if (step === 'waiting' && new URL(request.url).pathname === '/start') {
      step = 'held'
      while (step === 'held') await new Promise((resolve) => setTimeout(resolve, 5))
    }
    return super.fetch(request)
  }
}
`

const server = await meetServer({ entry: held })
const { mf, db, friends, make, start } = server
const step = async (name = '') => (await mf.dispatchFetch(`http://brawno.test/step${name}`)).text()

test('the one who loses the race gets into the other’s session, and theirs is gone', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { starts: [[Date.now(), 0]], people: [guest.id] })
  const at = made.starts[0][0]
  await step('/hold')
  const first = start(guest, made.id, at)
  while ((await step()) !== 'held') await sleep(5)
  const second = await start(host, made.id, at)
  assert.equal(second.status, 200, JSON.stringify(second.json))
  await step('/free')
  const lost = await first
  assert.equal(lost.status, 200, JSON.stringify(lost.json))
  assert.equal(lost.json.id, second.json.id)
  assert.equal(await db.prepare('SELECT count(*) AS n FROM teams').first('n'), 1)
  assert.equal(await db.prepare('SELECT count(*) AS n FROM team_members').first('n'), 2)
})
