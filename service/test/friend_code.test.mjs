// Friends in one step: a code that one person shows and the other reads. The public link alone never does it.
import assert from 'node:assert/strict'
import { createHmac } from 'node:crypto'
import { test } from 'node:test'
import { hex, start } from './harness.mjs'

const serviceKey = hex(32)
const { call, ok, account } = await start({ serviceKey })
const person = (born) => account({ name: 'A', handle: `h${hex(6)}`, born })
const young = () => ({ year: new Date().getUTCFullYear() - 17, month: 1 })
const codeOf = async (who) => (await ok('POST', '/v1/me/friend-code', { token: who.token })).code
const read = (reader, owner, code, writeId) => call('PUT', `/v1/follows/${owner.id}`, { token: reader.token, body: { code }, writeId })
const counts = (me) => ok('GET', '/v1/me/counts', { token: me.token })
const friends = async (me) => (await ok('GET', '/v1/me/friends', { token: me.token })).items.map((p) => p.id)
// A code as the service makes it, for any time.
const made = (owner, expires) => `${expires}.${createHmac('sha256', serviceKey).update(`friend:${expires}.${owner.id}`).digest('hex').slice(0, 32)}`
const soon = () => Math.floor(Date.now() / 1000) + 300

test('reading the code someone shows makes both friends at once, and once', async () => {
  const [anu, dev] = [await person(), await person()]
  const answer = await ok('POST', '/v1/me/friend-code', { token: anu.token })
  const left = answer.until - Date.now()
  assert.ok(left > 9 * 60_000 && left <= 10 * 60_000, `lasts ten minutes, not ${left} ms`)
  assert.equal(answer.code, made(anu, answer.code.split('.')[0]), 'made as the test makes them')
  const writeId = hex()
  assert.equal((await read(dev, anu, answer.code, writeId)).status, 204)
  assert.equal((await read(dev, anu, answer.code, writeId)).status, 204)
  assert.deepEqual(await friends(anu), [dev.id])
  assert.deepEqual(await friends(dev), [anu.id])
  assert.deepEqual(await counts(anu), { following: 1, followers: 1, blocked: 0 })
  // Read again later, or after one of them already follows: still one tie.
  await read(dev, anu, await codeOf(anu))
  assert.deepEqual(await counts(dev), { following: 1, followers: 1, blocked: 0 })
})

test('without a good code it is the plain follow it always was', async () => {
  const [anu, dev, other] = [await person(), await person(), await person()]
  const tries = [
    undefined,
    'nonsense',
    '',
    made(anu, soon() - 301), // ran out a second ago
    await codeOf(other), // someone else's
    made(anu, soon()).replace(/.$/, (c) => (c === '0' ? '1' : '0')),
    `${soon()}.`,
  ]
  for (const code of tries) {
    assert.equal((await read(dev, anu, code)).status, 204, `${code}`)
    assert.deepEqual(await friends(anu), [], `${code}`)
  }
  assert.deepEqual(await counts(anu), { following: 0, followers: 1, blocked: 0 })
  // Something that is not the body this takes is refused, and writes nothing more.
  assert.equal((await call('PUT', `/v1/follows/${anu.id}`, { token: other.token, raw: '{"code":7}' })).code, 'bad_request')
  assert.equal((await counts(anu)).followers, 1)
})

test('a block either way wins over a good code', async () => {
  for (const blocker of ['owner', 'reader']) {
    const [anu, dev] = [await person(), await person()]
    const code = await codeOf(anu)
    const [by, whom] = blocker === 'owner' ? [anu, dev] : [dev, anu]
    await ok('PUT', `/v1/blocks/${whom.id}`, { token: by.token })
    assert.equal((await read(dev, anu, code)).code, 'not_found', blocker)
    for (const one of [anu, dev]) assert.deepEqual(await counts(one), { following: 0, followers: 0, blocked: one === by ? 1 : 0 })
  }
})

test('under 18 nobody gets a code, and reading one makes no friend', async () => {
  const [anu, child] = [await person(), await account({ born: young() })]
  const refused = await call('POST', '/v1/me/friend-code', { token: child.token })
  assert.deepEqual([refused.status, refused.code], [403, 'adults_only'])
  assert.equal((await read(child, anu, await codeOf(anu))).status, 204)
  // As any follow made under 18: kept, and shown to nobody.
  assert.deepEqual(await counts(anu), { following: 0, followers: 0, blocked: 0 })
  assert.deepEqual(await counts(child), { following: 1, followers: 0, blocked: 0 })
})

test('a code needs an account with a profile, and someone signed in', async () => {
  const unnamed = await account({})
  assert.equal((await call('POST', '/v1/me/friend-code', { token: unnamed.token })).code, 'forbidden')
  assert.equal((await call('POST', '/v1/me/friend-code')).code, 'signed_out')
  // The reader has no profile: the owner could not follow them either, so it stays a plain follow.
  const anu = await person()
  assert.equal((await read(unnamed, anu, await codeOf(anu))).status, 204)
  assert.deepEqual(await friends(anu), [])
  assert.deepEqual(await counts(anu), { following: 0, followers: 1, blocked: 0 })
})

test('a deleted account takes the tie with it', async () => {
  const [anu, dev] = [await person(), await person()]
  await read(dev, anu, await codeOf(anu))
  await ok('DELETE', '/v1/me', { token: dev.token })
  assert.deepEqual(await counts(anu), { following: 0, followers: 0, blocked: 0 })
})
