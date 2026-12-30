// What an ended relation leaves in the object, and when the last of it goes.
import assert from 'node:assert/strict'
import { setTimeout as wait } from 'node:timers/promises'
import { test } from 'node:test'
import { coachServer, hex, monday } from './coach_harness.mjs'
import { hooks } from './coach_hooks.mjs'

const server = await coachServer({ entry: hooks })
const { mf, stored } = server

async function object() {
  const space = await mf.getDurableObjectNamespace('COACH')
  const name = hex()
  const stub = space.get(space.idFromName(name))
  const send = async (op, n) => {
    const head = { n, rev: 1, from_ms: 0, history: false, weight: true, notes: false, trainer: false }
    const body = JSON.stringify({ relation: String(n), week_of: monday(), weights: [{ at_ms: 1, grams: 70_000 }] })
    const response = await stub.fetch(`http://coach/${op}`, { method: 'POST', headers: { 'x-head': JSON.stringify(head) }, body })
    await response.arrayBuffer()
    return response.status
  }
  return { send, held: () => stored({ id: name }) }
}

test('the alarm removes the last of an ended relation, and nothing of a new one', async () => {
  const [ended, again] = [await object(), await object()]
  for (const one of [ended, again]) {
    assert.equal(await one.send('sync', 100), 200)
    assert.equal(await one.send('end', 100), 200)
  }
  assert.equal(await again.send('sync', 101), 200)
  assert.equal((await ended.held()).meta.length, 1, 'remembered for a while')
  await wait(3500)
  assert.deepEqual((await ended.held()).meta, [])
  const kept = await again.held()
  assert.deepEqual([kept.meta[0].n, kept.weights.length], [101, 1])
})
