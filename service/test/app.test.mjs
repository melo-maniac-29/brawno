// What the app needs beside the rest: enough of a plan to draw it in a list, whether you follow
// someone, and a page for a shared link.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { hex, publish, start } from './harness.mjs'

const server = await start()
const { call, ok, account, db, mf } = server

const routine = (name, exercises) => ({ name, exercises })

test('a plan in a list says which days, and each exercise with its seconds of work and rest', async () => {
  const author = await account({ name: 'Asha', handle: `h${hex(6)}` })
  const id = await publish(server, author, {
    title: 'Card',
    days: 2,
    week: [null, 0, null, 1, null, null, null],
    exercises: [{ id: `own:${'a'.repeat(32)}`, name: 'Towel press', kind: 'weight-reps', muscle: 'Chest' }],
    routines: [
      routine('One', [{ id: 'bodyweight-squat', notes: 'private', sets: [{ count: 3, reps: [8, 11], rest: 90 }, { reps: [5, 5], rest: 60 }] }]),
      routine('Two', [{ id: `own:${'a'.repeat(32)}`, sets: [{ count: 2, rest: 30 }] }]),
    ],
  })
  const [found] = (await ok('GET', '/v1/plans?q=Card')).items
  assert.deepEqual(found.card, {
    week: [null, 0, null, 1, null, null, null],
    // 3 × 29 (28.5 rounded) + 15; 3 × 90 + 60. Then 2 × 30 and 2 × 30.
    routines: [[['bodyweight-squat', 102, 330]], [[`own:${'a'.repeat(32)}`, 60, 60]]],
    own: { [`own:${'a'.repeat(32)}`]: 'Chest' },
  })
  assert.deepEqual((await ok('GET', `/v1/plans/${id}`)).summary.card, found.card)
  assert.ok(!JSON.stringify(found).includes('private'))
  // Without a week in the file, the days are spread as the app spreads them.
  await publish(server, author, { title: 'Spread', days: 2 })
  assert.deepEqual((await ok('GET', '/v1/plans?q=Spread')).items[0].card.week, [0, null, null, 0, null, null, null])
})

test('a profile says whether you follow it', async () => {
  const star = await account({ name: 'Star', handle: `h${hex(6)}` })
  const fan = await account()
  const { handle } = await ok('GET', '/v1/me', { token: star.token })
  const follows = async (token) => (await ok('GET', `/v1/profiles/${handle}`, { token })).follows ?? false
  assert.deepEqual([await follows(), await follows(fan.token)], [false, false])
  await ok('PUT', `/v1/follows/${star.id}`, { token: fan.token })
  assert.deepEqual([await follows(), await follows(fan.token), await follows(star.token)], [false, true, false])
})

test('a shared link is a page that opens the app, and shows nothing that is hidden', async () => {
  const author = await account({ name: 'Ann <b>', handle: `h${hex(6)}` })
  const id = await publish(server, author, { title: '<script>alert(1)</script> & "friends"' })
  const page = async (plan) => {
    const answer = await mf.dispatchFetch(`http://brawno.test/p/${plan}`)
    return { status: answer.status, type: answer.headers.get('content-type'), policy: answer.headers.get('content-security-policy'), text: await answer.text() }
  }
  const shown = await page(id)
  assert.deepEqual([shown.status, shown.type], [200, 'text/html; charset=utf-8'])
  assert.match(shown.policy, /default-src 'none'/)
  assert.ok(shown.text.includes(`href="brawno://plan/${id}"`))
  assert.ok(shown.text.includes('&lt;script&gt;alert(1)&lt;/script&gt; &amp; &quot;friends&quot;'))
  assert.ok(!shown.text.includes('<script') && !shown.text.includes('Ann <b>'))
  await db.prepare("UPDATE plans SET status = 'hidden' WHERE id = ?").bind(id).run()
  for (const plan of [id, hex(), 'nonsense']) {
    const gone = await page(plan)
    assert.equal(gone.status, 404)
    assert.ok(!gone.text.includes('friends') && !gone.text.includes('brawno://'))
  }
})
