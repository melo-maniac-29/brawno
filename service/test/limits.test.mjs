import assert from 'node:assert/strict'
import { test } from 'node:test'
import { hex, idToken, start } from './harness.mjs'

const born = { year: 1990, month: 5 }

test('an address is limited, sign-in more tightly', async () => {
  const { call } = await start({ limits: { address: 8, signIn: 2 } })
  const from = (ip) => ({ headers: { 'CF-Connecting-IP': ip }, body: { id_token: idToken(hex(8)), born } })
  const codes = []
  for (let i = 0; i < 3; i++) codes.push((await call('POST', '/v1/sessions', from('192.0.2.1'))).status)
  assert.deepEqual(codes, [200, 200, 429])
  assert.equal((await call('POST', '/v1/sessions', from('192.0.2.2'))).status, 200)
  let last
  for (let i = 0; i < 9; i++) last = await call('GET', '/v1/plans', { headers: { 'CF-Connecting-IP': '192.0.2.3' } })
  assert.deepEqual([last.status, last.code], [429, 'rate_limited'])
})

test('text search has a limit of its own', async () => {
  const { call } = await start({ limits: { search: 2 } })
  const statuses = []
  for (let i = 0; i < 3; i++) statuses.push((await call('GET', '/v1/plans?q=legs')).status)
  assert.deepEqual(statuses, [200, 200, 429])
  assert.equal((await call('GET', '/v1/plans')).status, 200)
})

test('the writes of an account are limited, wherever they come from', async () => {
  const { call, account } = await start({ limits: { account: 3 } })
  const person = await account()
  const statuses = []
  for (let i = 0; i < 5; i++) {
    statuses.push((await call('PUT', '/v1/me/profile', { token: person.token, headers: { 'CF-Connecting-IP': `192.0.2.${i}` }, body: { name: 'A' } })).status)
  }
  assert.deepEqual(statuses, [200, 200, 200, 429, 429])
})
