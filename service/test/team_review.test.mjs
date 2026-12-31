// What a review of team workouts found: leaving for good, cleaning up after failures, and limits.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { setTimeout as sleep } from 'node:timers/promises'
import { hex, lifted, routine, teamServer } from './team_harness.mjs'

const server = await teamServer({ vars: { TEAM_CHECK_SECONDS: '1' } })
const { mf, ok, call, db, person, follow, open, join, group, upgrade, phone, phones, count, daily } = server

const memberIds = async (team) =>
  (await db.prepare('SELECT account_id FROM team_members WHERE team_id = ? ORDER BY account_id').bind(team).all()).results.map((r) => r.account_id)
const leave = (who, team, writeId) => call('DELETE', `/v1/teams/${team}/members/${who.id}`, { token: who.token, writeId })

/** Until the object has read all that was sent. */
async function read(socket) {
  socket.send('ping')
  while ((await socket.next()).type !== 'pong') {}
}

/** A socket that only notes what it was told last. */
async function raw(who, team) {
  const response = await upgrade(who, team)
  if (response.status !== 101) return null
  const ws = response.webSocket
  const socket = { heard: '' }
  ws.addEventListener('message', (event) => (socket.heard += event.data))
  ws.accept()
  ws.send(JSON.stringify({ type: 'hello', v: 1 }))
  return socket
}

test('1. nobody who signed out everywhere stays connected, however hard they were connecting', async () => {
  const { team, host } = await group(0)
  const watching = await phone(host, team.id)
  let ghosts = 0
  for (let round = 0; round < 30; round++) {
    const guest = await person()
    assert.equal((await join(guest, { code: team.code })).status, 200)
    const opened = []
    let done = false
    const loops = Array.from({ length: 6 }, async () => {
      while (!done) {
        const socket = await raw(guest, team.id)
        if (socket) opened.push(socket)
      }
    })
    await sleep(15)
    await ok('DELETE', '/v1/sessions', { token: guest.token })
    done = true
    await Promise.all(loops)
    await sleep(30)
    // Whoever still hears what the host does was not let go of.
    watching.update(round + 1, { set: 7, of: round + 1 })
    await sleep(40)
    ghosts += opened.some((socket) => socket.heard.includes(`"of":${round + 1},`)) ? 1 : 0
  }
  assert.equal(ghosts, 0)
  const h = await phone(host, team.id)
  assert.deepEqual(h.welcome.members.map((m) => m.id), [host.id])
})

test('1. a leave said again still reaches the object', async () => {
  // Its own, without the frequent check, which would do the object's part for it.
  const { db, group, join, phones, call } = await teamServer()
  const leave = (who, team, writeId) => call('DELETE', `/v1/teams/${team}/members/${who.id}`, { token: who.token, writeId })
  const { team, host, members } = await group(1)
  const guest = members[1]
  const [h, g] = await phones([host, guest], team.id)
  // As if the object had not been told: the database has let go, the socket is still open.
  await db.prepare('DELETE FROM team_members WHERE account_id = ?').bind(guest.id).run()
  assert.equal((await leave(guest, team.id)).status, 204)
  assert.equal(await Promise.race([g.ended, sleep(3000, 'still open')]), 4001)
  assert.equal((await h.next('gone')).id, guest.id)
  // And under the same write id, once it was done.
  assert.equal((await join(guest, { code: team.code })).status, 200)
  const writeId = hex()
  assert.equal((await leave(guest, team.id, writeId)).status, 204)
  assert.equal((await leave(guest, team.id, writeId)).status, 204)
  // Said again after coming back, it takes nobody out.
  assert.equal((await join(guest, { code: team.code })).status, 200)
  assert.equal((await leave(guest, team.id, writeId)).status, 204)
  assert.equal((await db.prepare('SELECT count(*) AS n FROM team_members WHERE team_id = ?').bind(team.id).first('n')), 2)
})

test('2. a session over ends its object even if the database fails just then, and the daily job finishes', async () => {
  const short = await teamServer({ vars: { TEAM_SECONDS: '3' } })
  const host = await short.person()
  const team = await short.open(host)
  const h = await short.phone(host, team.id)
  h.update(1, lifted())
  await short.db.exec("CREATE TRIGGER stuck BEFORE DELETE ON teams BEGIN SELECT RAISE(ABORT, 'stuck'); END")
  await h.next('ended')
  await short.db.exec('DROP TRIGGER stuck')
  assert.equal(await short.count('teams'), 1)
  await short.daily()
  assert.equal(await short.count('teams'), 0)
})

test('2. the daily job tells the object of an ended session to delete itself', async () => {
  const { team, host } = await group(0)
  const h = await phone(host, team.id)
  await db.prepare('UPDATE teams SET ends_at = ? WHERE id = ?').bind(Date.now() - 1000, team.id).run()
  await daily()
  await h.next('ended')
  assert.equal(await db.prepare('SELECT count(*) AS n FROM teams WHERE id = ?').bind(team.id).first('n'), 0)
})

test('3. whoever the database no longer has is taken out within minutes, and an empty session ends', async () => {
  const { team, host, members } = await group(1)
  const [h, g] = await phones([host, members[1]], team.id)
  await db.prepare('DELETE FROM team_members WHERE account_id = ?').bind(members[1].id).run()
  assert.equal((await h.next('gone')).id, members[1].id)
  assert.equal(await g.ended, 4001)
  await db.prepare('DELETE FROM team_members WHERE account_id = ?').bind(host.id).run()
  await h.next('ended')
  assert.equal(await db.prepare('SELECT count(*) AS n FROM teams WHERE id = ?').bind(team.id).first('n'), 0)
})

test('4. a second hello on a socket is not answered', async () => {
  const { team, host } = await group(0)
  const h = await phone(host, team.id)
  h.send({ type: 'hello', v: 1 })
  h.send('ping')
  assert.equal((await h.next()).type, 'pong')
})

test('4. looking and joining, by code or invitation, count together', async () => {
  const { team, host } = await group(0)
  const guest = await person()
  await follow(host, guest)
  await ok('PUT', `/v1/teams/${team.id}/invites/${guest.id}`, { token: host.token })
  for (let i = 0; i < 20; i++) {
    assert.equal((await join(guest, { team: team.id })).status, i === 0 ? 200 : 200, `${i}`)
    await leave(guest, team.id)
    await ok('PUT', `/v1/teams/${team.id}/invites/${guest.id}`, { token: host.token })
  }
  for (let i = 0; i < 20; i++) assert.equal((await call('POST', '/v1/teams/look', { token: guest.token, body: { team: team.id } })).status, 200)
  assert.equal((await join(guest, { team: team.id })).code, 'daily_limit')
  assert.equal((await join(guest, { code: team.code })).code, 'daily_limit')
})

test('4. leaving and coming back does not refill the updates', async () => {
  const { team, members } = await group(1)
  const guest = members[1]
  let g = await phone(guest, team.id)
  let n = 0
  const send = async (times) => {
    for (let i = 0; i < times; i++) {
      // A socket takes 60 messages in ten seconds.
      if (i && i % 50 === 0) {
        await read(g)
        g = await phone(guest, team.id)
      }
      g.update(++n, { set: i % 3 })
    }
    await read(g)
  }
  await send(600)
  await leave(guest, team.id)
  assert.equal((await join(guest, { code: team.code })).status, 200)
  g = await phone(guest, team.id)
  g.update(++n, {})
  assert.equal((await g.next('error')).code, 'too_many')
})

test('4. deleting the account and coming back does not give a new day of sessions or joins', async () => {
  const host = await person()
  for (let i = 0; i < 10; i++) {
    const team = await open(host)
    await ok('DELETE', `/v1/teams/${team.id}`, { token: host.token })
  }
  const guest = await person()
  for (let i = 0; i < 40; i++) await join(guest, { code: 'AAAAAAAA' })
  const again = async (old) => {
    await ok('DELETE', '/v1/me', { token: old.token })
    return server.account({ sub: old.sub, name: 'Again', handle: `h${hex(6)}` })
  }
  // Twice: the second time, what was noted the first is written over.
  const newHost = await again(await again(host))
  assert.equal((await call('POST', '/v1/teams', { token: newHost.token, body: routine() })).code, 'daily_limit')
  assert.equal((await join(await again(await again(guest)), { code: 'AAAAAAAA' })).code, 'daily_limit')
})

test('5. hiding weights works after the last update, and takes back what was shown', async () => {
  const { team, host, members } = await group(1)
  let h = await phone(host, team.id)
  const g = await phone(members[1], team.id)
  await h.next('member')
  for (let n = 1; n <= 600; n++) {
    if (n % 50 === 0) {
      await read(h)
      h = await phone(host, team.id)
    }
    h.update(n, lifted(60000 + n))
  }
  await read(h)
  h = await phone(host, team.id)
  h.update(601, lifted(70000, 8, { hide_weights: true }))
  assert.equal((await h.next('error')).code, 'too_many')
  let last
  do last = await g.next('member')
  while (!last.member.state.hide_weights)
  assert.deepEqual(last.member.state.exercises[0].sets, [{ set: 0, reps: 8 }])
  const again = await phone(members[1], team.id)
  assert.equal(JSON.stringify(again.welcome).includes('weight_g'), false)
})

test('6. someone in a session learns nothing of a blocker from trying another', async () => {
  const { team, host } = await group(0)
  const busy = await person()
  await open(busy)
  await ok('PUT', `/v1/blocks/${busy.id}`, { token: host.token })
  assert.equal((await join(busy, { code: team.code })).code, 'too_many')
})

test('7. someone who joined and never connected is seen, and the host can remove them', async () => {
  const { team, host } = await group(0)
  const h = await phone(host, team.id)
  const quiet = await person('Quiet')
  assert.equal((await join(quiet, { code: team.code })).status, 200)
  const { member } = await h.next('member')
  assert.deepEqual([member.id, member.name, member.here, member.n], [quiet.id, 'Quiet', false, 0])
  await ok('DELETE', `/v1/teams/${team.id}/members/${quiet.id}`, { token: host.token })
  assert.equal((await h.next('gone')).why, 'removed')
})

test('8. the last two leaving together leave nothing', async () => {
  for (let i = 0; i < 5; i++) {
    const { team, members } = await group(1)
    await Promise.all(members.map((who) => leave(who, team.id)))
    assert.equal(await db.prepare('SELECT count(*) AS n FROM teams WHERE id = ?').bind(team.id).first('n'), 0, `${i}`)
  }
})

test('9. someone closed for sending too fast is seen to be away', async () => {
  const { team, host, members } = await group(1)
  const [h, g] = await phones([host, members[1]], team.id)
  for (let i = 0; i < 62; i++) g.send({ type: 'nothing' })
  assert.equal(await g.ended, 1008)
  const { member } = await h.next('member')
  assert.deepEqual([member.id, member.here], [members[1].id, false])
})

test('10. a number no phone can count to is refused', async () => {
  const { team, host } = await group(0)
  const h = await phone(host, team.id)
  h.send({ type: 'update', n: 2 ** 53 + 2, state: {} })
  assert.equal((await h.next('error')).code, 'bad_request')
  h.update(1, lifted())
  h.send('ping')
  assert.equal((await h.next()).type, 'pong')
})

test('a membership of a session that has run out is cleared on the way into the next', async () => {
  const run_out = async (who) => {
    const old = await open(who)
    await db.prepare('UPDATE teams SET ends_at = ? WHERE id = ?').bind(Date.now() - 1000, old.id).run()
  }
  const starts = await person()
  await run_out(starts)
  await open(starts)
  const joins = await person()
  await run_out(joins)
  const { team } = await group(0)
  assert.equal((await join(joins, { code: team.code })).status, 200)
  assert.equal((await memberIds(team.id)).includes(joins.id), true)
})

test('a block said again parts the two again', async () => {
  const { team, host, members } = await group(1)
  const guest = members[1]
  // As a phone says it again: the same write, under the same id.
  const writeId = hex()
  const block = () => ok('PUT', `/v1/blocks/${guest.id}`, { token: host.token, writeId })
  await block()
  assert.deepEqual(await memberIds(team.id), [host.id])
  // As if the first had failed half-way.
  await db.prepare('DELETE FROM team_removed').run()
  await db.prepare('INSERT INTO team_members (account_id, team_id) VALUES (?, ?)').bind(guest.id, team.id).run()
  await block()
  assert.deepEqual(await memberIds(team.id), [host.id])
})

test('the author of the plan is not passed on', async () => {
  const host = await person()
  const team = await open(host, routine({ author: 'someone@example.com' }))
  const h = await phone(host, team.id)
  assert.equal(JSON.stringify(h.welcome).includes('example.com'), false)
})

test('opening sockets is limited for each account', async () => {
  const tight = await teamServer({ limits: { account: 5 } })
  const host = await tight.person()
  const team = await tight.open(host)
  const statuses = []
  for (let i = 0; i < 8; i++) statuses.push((await tight.upgrade(host, team.id)).status)
  assert.equal(statuses.includes(429), true, `${statuses}`)
})

test('a name changed is shown on reconnecting', async () => {
  const { team, host, members } = await group(1)
  const [h, g] = await phones([host, members[1]], team.id)
  await ok('PUT', '/v1/me/profile', { token: members[1].token, body: { name: 'Renamed', handle: null } })
  g.close()
  await h.next('member')
  await phone(members[1], team.id)
  let member
  do ({ member } = await h.next('member'))
  while (member.name !== 'Renamed')
})

test('cheers never reach a socket that has not said hello', async () => {
  const { team, host, members } = await group(2)
  const [h, other] = await phones([host, members[1]], team.id)
  const silent = await phone(members[2], team.id, { hello: false })
  h.send({ type: 'cheer', n: 1, cheer: 'go' })
  // Once one who said hello has it, it has been sent to all who get it.
  await other.next('cheer')
  silent.send('ping')
  assert.equal((await silent.next()).type, 'pong')
})

test('removal takes the invitation with it, and no more than 40 exercises are taken', async () => {
  const { team, host } = await group(0)
  const guest = await person()
  await follow(host, guest)
  assert.equal((await join(guest, { code: team.code })).status, 200)
  await db.prepare('INSERT INTO team_invites (account_id, team_id) VALUES (?, ?)').bind(guest.id, team.id).run()
  await ok('DELETE', `/v1/teams/${team.id}/members/${guest.id}`, { token: host.token })
  assert.equal(await db.prepare('SELECT count(*) AS n FROM team_invites WHERE team_id = ?').bind(team.id).first('n'), 0)
  const h = await phone(host, team.id)
  h.update(1, { exercises: Array.from({ length: 41 }, (_, slot) => ({ slot, sets: [] })) })
  assert.equal((await h.next('error')).code, 'bad_request')
})

test('looking tells nothing of a block by someone who is not the host; joining still refuses', async () => {
  const { team, host, members } = await group(1)
  const member = members[1]
  const look = (who) => call('POST', '/v1/teams/look', { token: who.token, body: { code: team.code } })
  const barred = await person()
  await ok('PUT', `/v1/blocks/${barred.id}`, { token: member.token })
  assert.equal((await look(barred)).status, 200)
  assert.equal((await join(barred, { code: team.code })).code, 'not_found')
  // The host's block is told by looking too, and so is one's own of anyone there.
  const byHost = await person()
  await ok('PUT', `/v1/blocks/${byHost.id}`, { token: host.token })
  assert.equal((await look(byHost)).code, 'not_found')
  const blocker = await person()
  await ok('PUT', `/v1/blocks/${member.id}`, { token: blocker.token })
  assert.equal((await look(blocker)).code, 'not_found')
})

test('with the day’s writes used up one can still leave, remove, end, take back and sign out', async () => {
  const used = (...people) =>
    Promise.all(
      people.map((who) =>
        db
          .prepare('UPDATE accounts SET write_day = ?, writes_today = 200 WHERE id = ?')
          .bind(Math.floor(Date.now() / 86400_000), who.id)
          .run(),
      ),
    )
  const { team, host, members } = await group(3)
  const [, leaver, removed, stays] = members
  const asked = await person()
  await follow(host, asked)
  await ok('PUT', `/v1/teams/${team.id}/invites/${asked.id}`, { token: host.token })
  const plan = hex()
  await ok('PUT', `/v1/plans/${plan}`, { token: stays.token, body: routine() })
  await used(host, leaver, removed, stays, asked)
  // Anything added is refused.
  assert.equal((await call('PUT', `/v1/follows/${leaver.id}`, { token: host.token })).code, 'daily_limit')
  const written = () => db.prepare('SELECT count(*) AS n FROM writes').first('n')
  const gone = async (method, url, who) => assert.equal((await call(method, url, { token: who.token })).status, 204, url)

  await gone('DELETE', `/v1/me/invites/${team.id}`, asked)
  await gone('DELETE', `/v1/follows/${asked.id}`, host)
  await gone('DELETE', `/v1/plans/${plan}`, stays)
  await gone('DELETE', `/v1/teams/${team.id}/members/${leaver.id}`, leaver)
  await gone('DELETE', `/v1/teams/${team.id}/members/${removed.id}`, host)
  // Said again and again, what takes nothing away writes nothing.
  const before = await written()
  for (let i = 0; i < 5; i++) {
    await gone('DELETE', `/v1/me/invites/${team.id}`, asked)
    await gone('DELETE', `/v1/follows/${asked.id}`, host)
    await gone('DELETE', `/v1/teams/${team.id}/members/${leaver.id}`, leaver)
  }
  assert.equal(await written(), before)
  await gone('DELETE', `/v1/teams/${team.id}`, host)
  await gone('DELETE', '/v1/sessions/current', leaver)
  await gone('DELETE', '/v1/sessions', removed)
  await gone('DELETE', '/v1/me', stays)
})

test('a member comes with the avatar of their account, and loses it when the profile is emptied', async () => {
  const { team, host, members } = await group(1)
  const guest = members[1]
  const avatar = 'a1bfkaaacbdaa'
  await db.prepare('UPDATE accounts SET avatar = ? WHERE id = ?').bind(avatar, guest.id).run()
  const h = await phone(host, team.id)
  const g = await phone(guest, team.id)
  const arrived = (await h.next('member')).member
  assert.equal(arrived.avatar, avatar)
  // Without one, nothing is said of it.
  assert.ok(!('avatar' in g.welcome.members.find((m) => m.id === host.id)))
  // What a phone says of itself does not count.
  g.send({ type: 'update', n: 1, state: {}, avatar: 'a1zzzzzzzzzzz' })
  assert.equal((await h.next('member')).member.avatar, avatar)
  // What it adds to a message, for each member who has one.
  const bytes = (member) => Buffer.byteLength(JSON.stringify(member))
  const { avatar: _, ...without } = arrived
  assert.equal(bytes(arrived) - bytes(without), 25)
  // As `review clear-profile` does it.
  await db.prepare("UPDATE accounts SET avatar = '' WHERE id = ?").bind(guest.id).run()
  const emptied = (await h.next('member')).member
  assert.equal(emptied.id, guest.id)
  assert.ok(!('avatar' in emptied))
})
