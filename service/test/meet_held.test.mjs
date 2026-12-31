// Two requests at once. Locally they hardly ever overlap, so one is held just before it writes, after it
// has read what is there, until the other side has had its turn.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { setTimeout as sleep } from 'node:timers/promises'
import { meetServer, DAY, HOUR, hex } from './meet_harness.mjs'

const held = `
import Worker, { Team } from './index.js'
export { Team }
let step = 'free'
export default class extends Worker {
  async fetch(request) {
    const { pathname } = new URL(request.url)
    if (pathname.startsWith('/step')) {
      if (pathname === '/step/hold') step = 'waiting'
      if (pathname === '/step/free') step = 'free'
      return new Response(step)
    }
    const db = this.env.DB
    if (!db.holds) {
      const batch = db.batch.bind(db)
      db.batch = async (statements) => {
        if (step === 'waiting') {
          step = 'held'
          while (step === 'held') await new Promise((resolve) => setTimeout(resolve, 5))
        }
        return batch(statements)
      }
      db.holds = true
    }
    return super.fetch(request)
  }
}
`

const server = await meetServer({ entry: held })
const { mf, ok, person, friends, follow, make, ask, inbox, answer } = server
const step = async (name = '') => (await mf.dispatchFetch(`http://brawno.test/step${name}`)).text()

/** Sends `first`, holds it before it writes, does `meanwhile`, then lets it write. */
async function between(first, meanwhile) {
  await step('/hold')
  const sent = first()
  while ((await step()) !== 'held') await sleep(5)
  await meanwhile()
  await step('/free')
  return sent
}

const entry = (meet, who) => meet.people.find((p) => p.id === who.id)

test('of two changes at once the second does nothing at all, also when sent again', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { people: [guest.id] })
  const [mine, theirs] = [HOUR, 2 * HOUR].map((d) => [[made.starts[0][0] + d, 0]])
  const writeId = hex()
  const change = () => ask(host, { id: made.id, starts: mine, remove: [guest.id], version: 1 }, { writeId })
  const late = await between(change, async () => {
    await make(host, { id: made.id, starts: theirs, version: 1 })
    await answer(guest, made.id, { answer: 'yes', version: 2 })
  })
  assert.deepEqual([late.status, late.code], [409, 'changed'])
  const [now] = (await inbox(host)).meets
  assert.deepEqual([now.starts, now.version, now.code, entry(now, guest)?.answer], [theirs, 2, made.code, 'yes'])
  assert.deepEqual([(await change()).code, (await inbox(host)).meets[0].code], ['changed', made.code])
})

test('a change does not bring an old code back', async () => {
  const [host, guest] = await friends()
  const made = await make(host, { people: [guest.id] })
  let code
  const late = await between(
    () => ask(host, { id: made.id, starts: made.starts, version: 1 }),
    async () => (code = (await make(host, { id: made.id, remove: [guest.id], version: 1 })).code),
  )
  assert.equal(late.status, 200, JSON.stringify(late.json))
  assert.deepEqual([(await inbox(host)).meets[0].code, late.json.people], [code, []])
})

test('an answer overtaken by a new time is refused, from who is asked and from who came by code', async () => {
  const [host, guest] = await friends()
  const comer = await person()
  const made = await make(host, { people: [guest.id] })
  let at = made.starts[0][0]
  const move = () => make(host, { id: made.id, starts: [[(at += HOUR), 0]], version: (at - made.starts[0][0]) / HOUR })
  for (const [who, body] of [[guest, {}], [comer, { code: made.code }]]) {
    const version = (await inbox(host)).meets[0].version
    const writeId = hex()
    const say = () => answer(who, made.id, { answer: 'yes', version, ...body }, writeId)
    const late = await between(say, move)
    assert.deepEqual([late.status, late.code], [409, 'changed'])
    assert.equal((await say()).code, 'changed')
  }
  const [now] = (await inbox(host)).meets
  assert.deepEqual(now.people.map((p) => [p.id, p.answer]), [[guest.id, 'new']])
})

test('an invitation that crosses a block adds nobody', async () => {
  const [host, guest] = await friends()
  const other = await person()
  await follow(host, other)
  const made = await make(host, { people: [guest.id] })
  const late = await between(
    () => ask(host, { id: made.id, starts: made.starts, people: [other.id], version: 1 }),
    () => ok('PUT', `/v1/blocks/${host.id}`, { token: other.token }),
  )
  assert.equal(late.status, 200, JSON.stringify(late.json))
  assert.deepEqual(late.json.people.map((p) => p.id), [guest.id])
})
