// Inside a team workout: the real Worker, real local Durable Objects, real web sockets.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { hex, lifted, routine, teamServer } from './team_harness.mjs'

const server = await teamServer()
const { mf, ok, call, db, person, follow, open, join, group, upgrade, phone, phones, count, logs } = server

test('four people train together, from the start to the end', async () => {
  const [host, anu, vishnu, meera] = [await person('Host'), await person('Anu'), await person('Vishnu'), await person('Meera')]
  const team = await open(host)
  assert.match(team.code, /^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{8}$/)
  assert.equal(team.link, `http://brawno.test/t/${team.code}`)
  const page = await mf.dispatchFetch(team.link)
  assert.match(await page.text(), new RegExp(`href="brawno://join/${team.code}"`))
  assert.match(page.headers.get('Content-Security-Policy'), /default-src 'none'/)
  // Any code of the right shape gets the same page, and anything else none.
  assert.equal((await mf.dispatchFetch('http://brawno.test/t/AAAAAAAA')).status, 200)
  for (const bad of ['AAAAAAA', 'AAAAAAA0', '%3Cscript%3E']) assert.equal((await mf.dispatchFetch(`http://brawno.test/t/${bad}`)).status, 404, bad)
  assert.equal(team.host, true)
  assert.ok(team.ends_at > Date.now() + 5.9 * 3600_000 && team.ends_at < Date.now() + 6.1 * 3600_000)

  // Two type the code, one is invited and accepts.
  const joined = await join(anu, { code: ` ${team.code.slice(0, 4).toLowerCase()}-${team.code.slice(4)} ` })
  assert.equal(joined.status, 200, JSON.stringify(joined.json))
  assert.deepEqual(joined.json, { id: team.id, host: false, ends_at: team.ends_at })
  assert.equal((await join(vishnu, { code: team.code })).status, 200)
  await follow(host, meera)
  await ok('PUT', `/v1/teams/${team.id}/invites/${meera.id}`, { token: host.token })
  const invites = await ok('GET', '/v1/me/invites', { token: meera.token })
  assert.deepEqual(invites.items.map((i) => [i.team, i.from.name]), [[team.id, 'Host']])
  // Being invited is not being in.
  assert.equal((await upgrade(meera, team.id)).status, 404)
  assert.equal((await join(meera, { team: team.id })).status, 200)
  assert.deepEqual((await ok('GET', '/v1/me/invites', { token: meera.token })).items, [])
  assert.deepEqual((await ok('GET', '/v1/me/team', { token: meera.token })).team.id, team.id)
  assert.equal((await ok('GET', '/v1/me/team', { token: host.token })).team.code, team.code)

  const [h, a, v, m] = await phones([host, anu, vishnu, meera], team.id)
  assert.equal(m.welcome.you, meera.id)
  assert.equal(m.welcome.host, host.id)
  assert.equal(m.welcome.v, 1)
  assert.ok(Math.abs(m.welcome.now - Date.now()) < 5000)
  assert.equal(m.welcome.plan.routines[0].exercises[0].id, 'bodyweight-squat')
  assert.deepEqual(m.welcome.members.map((x) => [x.name, x.here]).sort(), [['Anu', true], ['Host', true], ['Meera', true], ['Vishnu', true]])

  const rest = Date.now() + 90_000
  const state = lifted(60000, 8, { set: 1, of: 3, doing: 'other', rest_until: rest })
  h.update(1, state)
  for (const other of [a, v, m]) {
    const { member } = await other.next('member')
    assert.equal(member.id, host.id)
    assert.deepEqual(member.state.exercises, [{ slot: 0, sets: [{ set: 0, weight_g: 60000, reps: 8 }] }])
    assert.deepEqual([member.state.rest_until, member.state.of, member.state.doing], [rest, 3, 'other'])
  }
  // Own weights, and a swapped exercise.
  a.update(1, { exercises: [{ slot: 0, swapped: 'barbell-bench-press', sets: [{ set: 0, weight_g: 30000, reps: 10 }] }] })
  for (const other of [h, v, m]) assert.equal((await other.next('member')).member.state.exercises[0].swapped, 'barbell-bench-press')
  v.update(1, { finished: true })
  for (const other of [h, a, m]) assert.equal((await other.next('member')).member.state.finished, true)

  // Cheers: to one, and to all.
  h.send({ type: 'cheer', n: 1, to: anu.id, cheer: 'nice' })
  assert.deepEqual(await a.next('cheer'), { type: 'cheer', from: host.id, cheer: 'nice' })
  m.send({ type: 'cheer', n: 1, cheer: 'strong' })
  // Vishnu did not get the one meant for Anu.
  for (const other of [h, a, v]) assert.deepEqual(await other.next('cheer'), { type: 'cheer', from: meera.id, cheer: 'strong' })

  a.send('ping')
  await a.next('pong')

  await ok('DELETE', `/v1/teams/${team.id}`, { token: host.token })
  for (const each of [h, a, v, m]) {
    await each.next('ended')
    assert.equal(await each.ended, 1000)
  }
  for (const table of ['teams', 'team_members', 'team_invites', 'team_removed']) assert.equal(await count(table), 0, table)
  assert.equal((await upgrade(host, team.id)).status, 404)
  assert.equal((await join(anu, { code: team.code })).code, 'not_found')
  // Nothing is left in the object either: asked directly, it has no session.
  const object = await mf.getDurableObjectNamespace('TEAM')
  const answer = await object.get(object.idFromName(team.id)).fetch('http://team/socket', { headers: { Upgrade: 'websocket', 'X-Account': host.id } })
  assert.equal(answer.status, 404)
})

test('a lost connection harms nothing: on return the phone gets what it missed', async () => {
  const { team, host, members } = await group(1)
  const [h, a] = await phones(members, team.id)
  h.update(1, lifted(60000, 8))
  await a.next('member')
  a.close()
  assert.equal((await h.next('member')).member.here, false)
  h.update(2, lifted(62500, 6))
  h.send('ping')
  await h.next('pong')

  const back = await phone(members[1], team.id)
  const seen = back.welcome.members.find((m) => m.id === host.id)
  assert.equal(seen.n, 2)
  assert.equal(seen.state.exercises[0].sets[0].weight_g, 62500)
  assert.equal((await h.next('member')).member.here, true)
})

test('a second connection of one account takes the place of the first', async () => {
  const { team, members } = await group(1)
  const [h, a] = await phones(members, team.id)
  const again = await phone(members[1], team.id)
  assert.equal(await a.ended, 4000)
  assert.equal(again.welcome.members.length, 2)
  // The others saw no leaving, only the return.
  assert.equal((await h.next('member')).member.here, true)
  again.update(1, { set: 3 })
  assert.equal((await h.next('member')).member.state.set, 3)
})

test('repeats and older messages do nothing; unknown ones are ignored', async () => {
  const { team, members } = await group(1)
  const [h, a] = await phones(members, team.id)
  a.update(5, { set: 5 })
  assert.equal((await h.next('member')).member.state.set, 5)
  a.update(5, { set: 1 })
  a.update(3, { set: 2 })
  a.send({ type: 'something_newer', anything: 1 })
  a.send({ type: 'cheer', n: 1, cheer: 'a_newer_cheer' })
  a.update(6, { set: 6, a_newer_field: 'text' })
  // The next thing the other hears is number 6: nothing before it came through.
  const { member } = await h.next('member')
  assert.deepEqual([member.n, member.state.set], [6, 6])
  assert.ok(!JSON.stringify(member).includes('text'))
  // And nothing was answered to the sender.
  a.send('ping')
  await a.next('pong')

  a.send({ type: 'cheer', n: 2, cheer: 'go' })
  await h.next('cheer')
  a.send({ type: 'cheer', n: 2, cheer: 'go' })
  a.update(7)
  await h.next('member')

  // A phone that returns sends what it has again, and what arrived is kept once.
  a.close()
  await h.next('member')
  const back = await phone(members[1], team.id)
  await h.next('member')
  assert.equal(back.welcome.members.find((m) => m.id === members[1].id).n, 7)
  back.update(7, { set: 7 })
  back.update(8, { set: 8 })
  assert.equal((await h.next('member')).member.n, 8)
})

test('hidden weights are never sent to anyone', async () => {
  const { team, members } = await group(1)
  const [h, a] = await phones(members, team.id)
  a.update(1, lifted(31337, 9, { hide_weights: true }))
  const heard = await h.next('member')
  assert.deepEqual(heard.member.state.exercises[0].sets, [{ set: 0, reps: 9 }])
  assert.ok(!JSON.stringify(heard).includes('31337'))
  for (const who of members) {
    const later = await phone(who, team.id)
    assert.ok(!JSON.stringify(later.welcome).includes('31337'), 'not even in the welcome')
    later.close()
  }
})

test('messages that cannot be are refused: there is no free text to chat with', async () => {
  const { team, members } = await group(1)
  const [h, a] = await phones(members, team.id)
  const bad = [
    { exercises: [{ slot: 0, swapped: 'hello there', sets: [] }] },
    lifted(-1, 8),
    lifted(1000, 100_000),
    { set: 100 },
    { exercise: 100 },
    { of: 101 },
    { doing: 'hello there' },
    { rest_until: Date.now() + 100 * 3600_000 },
    { exercises: [{ slot: 0, sets: Array.from({ length: 201 }, () => ({ set: 0 })) }] },
  ]
  let n = 0
  for (const state of bad) {
    a.update(++n, state)
    assert.equal((await a.next('error')).code, 'bad_request', JSON.stringify(state).slice(0, 80))
  }
  for (const message of ['not json', '{"type":"update"}', '[]']) {
    a.send(message)
    assert.equal((await a.next('error')).code, 'bad_request')
  }
  a.update(100, { exercises: [{ slot: 0, swapped: 'other', sets: [] }] })
  assert.equal((await h.next('member')).member.n, 100)
})

test('nothing is taken or given before hello', async () => {
  const { team, members } = await group(1)
  const h = await phone(members[0], team.id)
  const a = await phone(members[1], team.id, { hello: false })
  a.update(1, { set: 9 })
  assert.equal((await a.next('error')).code, 'bad_request')
  // Nor does it hear what others do.
  h.update(1, { set: 1 })
  a.send('ping')
  await a.next('pong')
  a.send({ type: 'hello', v: 7 })
  const welcome = await a.next('welcome')
  assert.equal(welcome.v, 1)
  assert.equal(welcome.members.find((m) => m.id === members[1].id).n, 0)
})

test('size, kind and rate of messages are limited for each socket', async () => {
  const { team, members } = await group(1)
  for (const [send, code] of [
    [(ws) => ws.send('x'.repeat(16 * 1024 + 1)), 1009],
    [(ws) => ws.send(new Uint8Array([1, 2, 3])), 1003],
    [(ws) => Array.from({ length: 61 }, (_, n) => ws.send(JSON.stringify({ type: 'something', n }))), 1008],
  ]) {
    const a = await phone(members[1], team.id, { hello: false })
    send(a.ws)
    assert.equal(await a.ended, code)
  }
  const a = await phone(members[1], team.id)
  a.ws.send(' '.repeat(16 * 1024))
  assert.equal((await a.next('error')).code, 'bad_request')
})

test('each member has a fixed number of updates and cheers in a session', async () => {
  const { team, members } = await group(1)
  const h = await phone(members[0], team.id)
  let a = await phone(members[1], team.id)
  await h.next('member')
  let n = 0
  // Ten sockets of 59 messages and the hello each, then the rest: under the limit for each socket.
  const fill = async (phone, count) => {
    for (let i = 0; i < count; i++) phone.update(++n)
    phone.send('ping')
    await phone.next('pong')
  }
  for (let i = 0; i < 10; i++) {
    await fill(a, 59)
    a = await phone(members[1], team.id)
  }
  await fill(a, 10)
  a.update(++n)
  assert.equal((await a.next('error')).code, 'too_many')
  for (let i = 1; i <= 20; i++) a.send({ type: 'cheer', n: i, cheer: 'go' })
  a.send({ type: 'cheer', n: 21, cheer: 'go' })
  assert.equal((await a.next('error')).code, 'too_many')
  h.inbox.length = 0
})

test('the session survives the object going to sleep', async () => {
  const { team, members } = await group(1)
  const [h, a] = await phones(members, team.id)
  h.update(1, { set: 2 })
  await a.next('member')
  // Out of memory, sockets left open, as after ten quiet seconds.
  await mf.unsafeEvictDurableObject('', 'Team', { name: team.id, webSockets: 'hibernate' })
  a.send('ping')
  await a.next('pong')
  h.update(1, { set: 9 })
  h.update(2, { set: 3 })
  const { member } = await a.next('member')
  assert.deepEqual([member.n, member.state.set, member.here], [2, 3, true])
  await mf.unsafeEvictDurableObject('', 'Team', { name: team.id, webSockets: 'hibernate' })
  h.close()
  assert.equal((await a.next('member')).member.here, false)
})

test('the logs name nobody and hold nothing of a workout', async () => {
  const { team, members } = await group(1)
  const [h, a] = await phones(members, team.id)
  h.update(1, lifted(54321, 7))
  await a.next('member')
  await ok('DELETE', `/v1/teams/${team.id}`, { token: members[0].token })
  const said = logs.join('\n')
  for (const secret of [team.id, team.code, '54321', ...members.flatMap((m) => [m.id, m.token])]) assert.ok(!said.includes(secret), secret)
})

test('each member comes with the time they were last heard from, which leaving the view does not change', async () => {
  const { team, host, members } = await group(1)
  const [h, g] = await phones([host, members[1]], team.id)
  const before = Date.now()
  g.update(1, lifted())
  let member
  do ({ member } = await h.next('member'))
  while (member.n !== 1)
  assert.ok(member.at >= before && member.at <= Date.now(), `${member.at}`)
  g.close()
  const gone = (await h.next('member')).member
  assert.deepEqual([gone.here, gone.at], [false, member.at])
  // Someone who only joined was heard from then.
  const quiet = await person()
  assert.equal((await join(quiet, { code: team.code })).status, 200)
  do ({ member } = await h.next('member'))
  while (member.id !== quiet.id)
  assert.ok(member.at >= before, `${member.at}`)
})
