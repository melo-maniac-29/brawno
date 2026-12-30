// The limit per minute on the writes that send training.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { change, coachServer, week } from './coach_harness.mjs'

const server = await coachServer({ limits: { account: 6 } })
const { call, pair, sync, relation } = server

test('sync and plan are limited per minute', async () => {
  const { trainer, client } = await pair()
  const codes = async (send) => {
    const found = []
    for (let i = 0; i < 8; i++) found.push((await send()).code)
    return found
  }
  assert.ok((await codes(() => sync(client))).includes('rate_limited'))
  const plan = () => call('PUT', `/v1/clients/${client.id}/plan`, { token: trainer.token, body: { relation: relation(client), changes: [change('week', week())] } })
  assert.ok((await codes(plan)).includes('rate_limited'))
})
