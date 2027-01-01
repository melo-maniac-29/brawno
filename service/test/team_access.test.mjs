// Who gets into a team workout, who is taken out, and when it is gone.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { setTimeout as sleep } from 'node:timers/promises'
import { hex, lifted, routine, teamServer } from './team_harness.mjs'

const server = await teamServer()
const { mf, ok, call, db, person, follow, open, join, group, upgrade, phone, phones, account, signIn, daily } = server

const invite = (host, team, who) => call('PUT', `/v1/teams/${team}/invites/${who.id}`, { token: host.token })
const block = (from, to) => ok('PUT', `/v1/blocks/${to.id}`, { token: from.token })
const memberIds = async (team) =>
  (await db.prepare('SELECT account_id FROM team_members WHERE team_id = ?').bind(team).all()).results.map((r) => r.account_id).sort()

/** Runs a statement inside the next write, after the checks and before what it guards. */
async function meanwhile(sql, run) {
  await db.prepare(`CREATE TRIGGER meanwhile AFTER INSERT ON writes BEGIN ${sql}; END`).run()
  try {
    return await run()
  } finally {
    await db.prepare('DROP TRIGGER meanwhile').run()
  }
}

/** Asks the session's object itself, as only the Worker can. */
async function direct(team, account) {
  const object = await mf.getDurableObjectNamespace('TEAM')
  const answer = await object.get(object.idFromName(team)).fetch('http://team/socket', { headers: { Upgrade: 'websocket', 'X-Account': account } })
  answer.webSocket?.accept()
  answer.webSocket?.close()
  return answer.status
}

test('a routine in the plan format, checked, is needed to start', async () => {
  const host = await person()
  const start = (body) => call('POST', '/v1/teams', { token: host.token, body })
  assert.equal((await start(routine({ routines: [{ name: 'A', exercises: [{ id: 'no-such', sets: [{ reps: [8, 8], rest: 60 }] }] }] }))).code, 'bad_plan')
  assert.equal((await start({ ...routine(), days: 2, routines: [routine().routines[0], routine().routines[0]] })).code, 'bad_plan')
  assert.equal((await start(routine({ about: 'x'.repeat(17_000) }))).code, 'too_large')
  assert.equal((await call('POST', '/v1/teams', { body: routine() })).code, 'signed_out')
  assert.equal((await call('POST', '/v1/teams', { token: (await account()).token, body: routine() })).code, 'name_needed')
  assert.equal((await ok('GET', '/v1/me/team', { token: host.token })).team, null)
})

test('one session at a time, and sending a request again does it once', async () => {
  const [host, other] = [await person(), await person()]
  const writeId = hex()
  const first = await ok('POST', '/v1/teams', { token: host.token, body: routine(), writeId })
  assert.deepEqual(await ok('POST', '/v1/teams', { token: host.token, body: routine(), writeId }), first)
  assert.equal((await call('POST', '/v1/teams', { token: host.token, body: routine() })).code, 'too_many')
  const theirs = await open(other)
  assert.equal((await join(host, { code: theirs.code })).code, 'too_many')

  const guest = await person()
  const asked = { token: guest.token, body: { code: first.code }, writeId: hex() }
  await ok('POST', '/v1/teams/join', asked)
  await ok('POST', '/v1/teams/join', asked)
  assert.deepEqual(await memberIds(first.id), [host.id, guest.id].sort())
  // Asking to join where you are is fine.
  assert.equal((await join(guest, { code: first.code })).status, 200)
})

test('10 sessions a day are the most an account starts', async () => {
  const host = await person()
  for (let i = 0; i < 10; i++) {
    const team = await open(host)
    await ok('DELETE', `/v1/teams/${team.id}`, { token: host.token })
  }
  assert.equal((await call('POST', '/v1/teams', { token: host.token, body: routine() })).code, 'daily_limit')
})

test('guessing codes finds nothing and soon stops', async () => {
  const { team } = await group(0)
  const guesser = await person()
  const wrong = [...team.code].reverse().join('') === team.code ? 'AAAAAAAA' : [...team.code].reverse().join('')
  for (const code of [wrong, '', `${team.code}A`, team.code.slice(1)]) {
    assert.equal((await join(guesser, { code })).code, 'not_found', code)
  }
  for (let i = 4; i < 40; i++) assert.equal((await join(guesser, { code: wrong })).code, 'not_found')
  const stopped = await join(guesser, { code: team.code })
  assert.equal(stopped.code, 'daily_limit')
  assert.ok(stopped.json.error.retry_at > Date.now())
  assert.equal((await join(guesser, {})).code, 'bad_request')
})

test('a blocked pair never meets, by code or invitation, whoever blocked, and is told nothing', async () => {
  for (const blockerIsInside of [true, false]) {
    const { team, members } = await group(1)
    const [host, inside] = members
    // With the host, and with a member who is not the host.
    for (const there of [host, inside]) {
      const outside = await person()
      await follow(host, outside)
      assert.equal((await invite(host, team.id, outside)).status, 204)
      await (blockerIsInside ? block(there, outside) : block(outside, there))
      const wrong = await join(outside, { code: 'AAAAAAAA' })
      for (const asked of [{ code: team.code }, { team: team.id }]) {
        const answer = await join(outside, asked)
        assert.deepEqual([answer.status, answer.json], [wrong.status, wrong.json])
      }
      assert.ok(!(await memberIds(team.id)).includes(outside.id))
    }
  }
})

test('a refusal reads the same to someone who is in another session', async () => {
  const { team, host, members } = await group(1)
  const [blocked, blocker, removed, late] = [await person(), await person(), await person(), await person()]
  await block(members[1], blocked)
  await block(blocker, members[1])
  await join(removed, { code: team.code })
  await ok('DELETE', `/v1/teams/${team.id}/members/${removed.id}`, { token: host.token })
  // Also as to anyone else there: the answer comes before the session is asked whom it takes.
  for (const who of [blocked, blocker, removed, await person()]) {
    await open(who)
    assert.equal((await join(who, { code: team.code })).code, 'too_many')
  }
  for (let i = 2; i < 8; i++) await join(await person(), { code: team.code })
  await open(late)
  assert.equal((await join(late, { code: team.code })).code, 'too_many')
})

test('a block arriving while joining is heeded, both ways, as are a removal and the last place', async () => {
  for (const reversed of [false, true]) {
    const { team, members } = await group(1)
    const guest = await person()
    const [from, to] = reversed ? [guest.id, members[1].id] : [members[1].id, guest.id]
    await meanwhile(`INSERT INTO blocks (account_id, other_id, n, name) VALUES ('${from}', '${to}', ${Date.now() + Number(reversed)}, '')`, async () => {
      assert.equal((await join(guest, { code: team.code })).code, 'not_found')
    })
    assert.equal((await memberIds(team.id)).length, 2)
  }
  const { team } = await group(0)
  const guest = await person()
  await meanwhile(`INSERT INTO team_removed SELECT '${team.id}', key FROM sign_ins WHERE account_id = '${guest.id}'`, async () => {
    assert.equal((await join(guest, { code: team.code })).code, 'not_found')
  })
  assert.equal((await memberIds(team.id)).length, 1)

  const full = await group(6)
  const [last, late] = [await person(), await person()]
  await meanwhile(`INSERT INTO team_members VALUES ('${late.id}', '${full.team.id}')`, async () => {
    assert.equal((await join(last, { code: full.team.code })).code, 'not_found')
  })
  assert.equal((await memberIds(full.team.id)).length, 8)
})

test('a block during a session parts the two without saying why', async () => {
  // The host's block takes the other out.
  const one = await group(2)
  const [h, a, v] = await phones(one.members, one.team.id)
  await block(one.host, one.members[1])
  assert.deepEqual(await a.next('gone'), { type: 'gone', id: one.members[1].id, why: 'removed' })
  assert.equal(await a.ended, 4001)
  for (const other of [h, v]) assert.equal((await other.next('gone')).id, one.members[1].id)
  assert.equal((await join(one.members[1], { code: one.team.code })).code, 'not_found')

  // Anyone else who blocks, the host or another, leaves; the other one notices nothing but that.
  for (const target of [0, 2]) {
    const two = await group(2)
    const all = await phones(two.members, two.team.id)
    await block(two.members[1], two.members[target])
    assert.deepEqual(await all[1].next('gone'), { type: 'gone', id: two.members[1].id, why: 'left' })
    assert.deepEqual(await all[target].next('gone'), { type: 'gone', id: two.members[1].id, why: 'left' })
    assert.deepEqual(await memberIds(two.team.id), [two.members[0].id, two.members[2].id].sort())
  }
})

test('a removed person cannot come back, not even with a new account', async () => {
  const { team, host, members } = await group(2)
  const [, out, stays] = members
  const [h, o, s] = await phones(members, team.id)
  await ok('DELETE', `/v1/teams/${team.id}/members/${out.id}`, { token: host.token })
  assert.deepEqual(await o.next('gone'), { type: 'gone', id: out.id, why: 'removed' })
  assert.equal(await o.ended, 4001)
  assert.equal((await h.next('gone')).why, 'removed')
  assert.equal((await s.next('gone')).id, out.id)
  h.update(1)
  await s.next('member')
  assert.equal(o.inbox.length, 0, 'and hears nothing more')

  assert.equal((await upgrade(out, team.id)).status, 404)
  // Even if the database had not caught up, the object itself refuses.
  assert.equal(await direct(team.id, out.id), 404)
  assert.equal((await join(out, { code: team.code })).code, 'not_found')
  await follow(host, out)
  await invite(host, team.id, out)
  assert.equal((await join(out, { team: team.id })).code, 'not_found')
  assert.deepEqual((await ok('GET', '/v1/me/invites', { token: out.token })).items, [])

  await ok('DELETE', '/v1/me', { token: out.token })
  const again = await person('Again', { sub: out.sub })
  assert.equal((await join(again, { code: team.code })).code, 'not_found')
  assert.equal((await ok('GET', '/v1/me/team', { token: stays.token })).team.id, team.id)
})

test('only the host ends, removes and invites; outsiders with the id learn nothing', async () => {
  const { team, host, members } = await group(2)
  const [, a, b] = members
  const outsider = await person()
  await follow(outsider, a)
  const all = await phones(members, team.id)
  for (const [who, code] of [[outsider, 'not_found'], [a, 'forbidden']]) {
    assert.equal((await call('DELETE', `/v1/teams/${team.id}`, { token: who.token })).code, code)
    assert.equal((await call('DELETE', `/v1/teams/${team.id}/members/${b.id}`, { token: who.token })).code, code)
    assert.equal((await invite(who, team.id, who === a ? outsider : a)).code, code)
  }
  const object = await upgrade(outsider, team.id)
  assert.equal(object.status, 404)
  assert.equal((await upgrade(null, team.id)).status, 401)
  assert.equal((await upgrade(host, hex())).status, 404)
  assert.equal((await call('GET', `/v1/teams/${team.id}/socket`, { token: host.token })).code, 'bad_request')
  assert.equal((await join(outsider, { team: team.id })).code, 'not_found')
  // Leaving what you are not in changes nothing.
  await ok('DELETE', `/v1/teams/${team.id}/members/${outsider.id}`, { token: outsider.token })
  assert.equal((await call('DELETE', `/v1/teams/${team.id}/members/${outsider.id}`, { token: host.token })).code, 'not_found')
  assert.equal((await memberIds(team.id)).length, 3)
  all[0].update(1)
  await all[1].next('member')
})

test('invitations are between two who follow each other, and end when that does', async () => {
  const { team, host } = await group(0)
  const [friend, fan, child] = [await person(), await person(), await account({ born: { year: new Date().getFullYear() - 17, month: 1 } })]
  await ok('PUT', `/v1/follows/${host.id}`, { token: fan.token })
  await ok('PUT', `/v1/follows/${host.id}`, { token: child.token })
  for (const who of [fan, child, { id: hex() }]) assert.equal((await invite(host, team.id, who)).code, 'not_found')
  await ok('PUT', `/v1/follows/${fan.id}`, { token: host.token })
  assert.equal((await invite(host, team.id, fan)).status, 204)

  await follow(host, friend)
  await invite(host, team.id, friend)
  await ok('DELETE', `/v1/follows/${friend.id}`, { token: host.token })
  assert.deepEqual((await ok('GET', '/v1/me/invites', { token: friend.token })).items, [])
  assert.equal((await join(friend, { team: team.id })).code, 'not_found')

  // Following each other without an invitation is not enough.
  const uninvited = await person()
  await follow(host, uninvited)
  assert.equal((await join(uninvited, { team: team.id })).code, 'not_found')

  // Both follows must be ones the other can see: one made under 18 is not.
  const hidden = await person()
  await follow(host, hidden)
  await invite(host, team.id, hidden)
  for (const [from, to] of [[host.id, hidden.id], [hidden.id, host.id]]) {
    const shown = (value) => db.prepare('UPDATE follows SET shown = ? WHERE account_id = ? AND other_id = ?').bind(value, from, to).run()
    await shown(0)
    assert.deepEqual((await ok('GET', '/v1/me/invites', { token: hidden.token })).items, [])
    assert.equal((await join(hidden, { team: team.id })).code, 'not_found')
    assert.equal((await invite(host, team.id, hidden)).code, 'not_found')
    await shown(1)
  }
  assert.equal((await ok('GET', '/v1/me/invites', { token: hidden.token })).items.length, 1)

  // Declined is gone.
  await ok('DELETE', `/v1/me/invites/${team.id}`, { token: fan.token })
  assert.equal((await join(fan, { team: team.id })).code, 'not_found')

  // At most 20 are open.
  for (let i = 0; i < 20; i++) {
    const filler = await account()
    await db.prepare('INSERT INTO team_invites VALUES (?, ?)').bind(filler.id, team.id).run()
  }
  await invite(host, team.id, fan)
  assert.equal(await db.prepare('SELECT count(*) AS n FROM team_invites WHERE account_id = ?').bind(fan.id).first('n'), 0)
})

test('under 18 there are no team workouts, not even with the code', async () => {
  const { team } = await group(0)
  const child = await account({ born: { year: new Date().getFullYear() - 17, month: 1 } })
  assert.equal((await call('POST', '/v1/teams', { token: child.token, body: routine() })).code, 'adults_only')
  assert.equal((await join(child, { code: team.code })).code, 'adults_only')
  assert.equal((await join(child, { team: team.id })).code, 'adults_only')
})

test('8 is the most in one session', async () => {
  const { team } = await group(7)
  const ninth = await person()
  const answer = await join(ninth, { code: team.code })
  assert.equal(answer.code, 'not_found')
  assert.equal((await memberIds(team.id)).length, 8)
})

test('the host leaving does not end it; the last one does', async () => {
  const { team, host, members } = await group(2)
  const [, a, b] = members
  const [h, pa, pb] = await phones(members, team.id)
  await ok('DELETE', `/v1/teams/${team.id}/members/${host.id}`, { token: host.token })
  assert.equal((await h.next('gone')).why, 'left')
  assert.equal(await h.ended, 4001)
  for (const other of [pa, pb]) assert.equal((await other.next('gone')).id, host.id)
  pa.update(1, lifted())
  assert.equal((await pb.next('member')).member.id, a.id)
  assert.equal((await call('DELETE', `/v1/teams/${team.id}`, { token: host.token })).code, 'not_found')
  // Who leaves of their own may come back.
  assert.equal((await join(host, { code: team.code })).status, 200)
  for (const each of [pa, pb]) assert.equal((await each.next('member')).member.id, host.id)
  await ok('DELETE', `/v1/teams/${team.id}/members/${host.id}`, { token: host.token })
  for (const each of [pa, pb]) assert.equal((await each.next('gone')).id, host.id)
  await ok('DELETE', `/v1/teams/${team.id}/members/${a.id}`, { token: a.token })
  for (const each of [pa, pb]) assert.equal((await each.next('gone')).id, a.id)
  await ok('DELETE', `/v1/teams/${team.id}/members/${b.id}`, { token: b.token })
  await pb.next('ended')
  assert.equal(await db.prepare('SELECT count(*) AS n FROM teams WHERE id = ?').bind(team.id).first('n'), 0)
})

test('deleting the account takes it out, and signing out everywhere too', async () => {
  const { team, host, members } = await group(2)
  const [, a, b] = members
  const [h, pa, pb] = await phones(members, team.id)
  await ok('DELETE', '/v1/me', { token: host.token })
  assert.equal(await h.ended, 4001)
  assert.equal((await pa.next('gone')).id, host.id)
  await pb.next('gone')
  // Nothing of them is left in the session, not even that they hosted it.
  pa.close()
  await pb.next('member')
  const back = await phone(a, team.id)
  assert.equal(back.welcome.host, null)
  assert.ok(!JSON.stringify(back.welcome).includes(host.id))
  await pb.next('member')

  await ok('DELETE', '/v1/sessions', { token: a.token })
  assert.equal(await back.ended, 4001)
  assert.equal((await pb.next('gone')).id, a.id)
  assert.deepEqual(await memberIds(team.id), [b.id])
})

test('the account can be signed out and deleted when the session objects fail', async () => {
  const broken = await teamServer({ teams: false })
  const person = await broken.person()
  const inOne = async (id) => {
    await broken.db.prepare('INSERT INTO teams VALUES (?, NULL, ?, ?)').bind(id, id, Date.now() + 3600_000).run()
    await broken.db.prepare('INSERT INTO team_members VALUES (?, ?)').bind(person.id, id).run()
    await broken.db.prepare("INSERT INTO team_members VALUES (?, ?)").bind((await broken.person()).id, id).run()
  }
  await inOne(hex())
  await broken.ok('DELETE', '/v1/sessions', { token: person.token })
  const again = await broken.person('Again', { sub: person.sub })
  await broken.ok('DELETE', '/v1/me', { token: again.token })
  assert.equal(await broken.db.prepare('SELECT count(*) AS n FROM accounts WHERE id = ?').bind(person.id).first('n'), 0)
})

test('the daily job removes what is left of ended sessions', async () => {
  const { team, host } = await group(0)
  await db.prepare('UPDATE teams SET ends_at = ? WHERE id = ?').bind(Date.now() - 1000, team.id).run()
  assert.equal((await ok('GET', '/v1/me/team', { token: host.token })).team, null)
  assert.equal((await upgrade(host, team.id)).status, 404)
  assert.equal((await join(await person(), { code: team.code })).code, 'not_found')
  // Nobody was let into what has ended.
  assert.deepEqual(await memberIds(team.id), [host.id])
  // Nor is it said to someone elsewhere that there was such a session.
  const busy = await person()
  await open(busy)
  assert.equal((await join(busy, { code: team.code })).code, 'not_found')
  await daily()
  assert.equal(await db.prepare('SELECT count(*) AS n FROM teams WHERE id = ?').bind(team.id).first('n'), 0)
  assert.equal(await db.prepare('SELECT count(*) AS n FROM team_members WHERE team_id = ?').bind(team.id).first('n'), 0)
})

test('the alarm removes a session when its hours are over', { timeout: 60_000 }, async () => {
  const short = await teamServer({ vars: { TEAM_SECONDS: '3' } })
  const host = await short.person()
  const team = await short.open(host)
  const h = await short.phone(host, team.id)
  await h.next('ended')
  assert.equal(await h.ended, 1000)
  assert.ok(Date.now() >= team.ends_at - 50)
  // It says goodbye before it asks the database.
  while (await short.count('teams')) await sleep(5)
  assert.equal(await short.count('team_members'), 0)
  assert.equal((await short.upgrade(host, team.id)).status, 404)
})

test('looking shows who hosts and what is trained, and lets nobody in', async () => {
  const { team, host } = await group(0)
  const name = (await ok('GET', '/v1/me', { token: host.token })).name
  const guest = await person()
  const look = (who, body) => call('POST', '/v1/teams/look', { token: who.token, body })
  const seen = await look(guest, { code: team.code })
  assert.equal(seen.status, 200, JSON.stringify(seen.json))
  assert.deepEqual([seen.json.id, seen.json.host, seen.json.plan.routines[0].name], [team.id, name, 'Day one'])
  assert.deepEqual(await memberIds(team.id), [host.id])
  // The same refusals as joining.
  assert.equal((await look(guest, { team: team.id })).code, 'not_found')
  assert.equal((await look(guest, { code: 'AAAAAAAA' })).code, 'not_found')
  await block(host, guest)
  assert.equal((await look(guest, { code: team.code })).code, 'not_found')
  const child = await account({ born: { year: new Date().getFullYear() - 17, month: 1 } })
  assert.equal((await look(child, { code: team.code })).code, 'adults_only')
  assert.equal((await look(await account(), { code: team.code })).code, 'name_needed')
  assert.equal((await call('POST', '/v1/teams/look', { body: { code: team.code } })).code, 'signed_out')
  // It counts as a try at a code.
  const guesser = await person()
  for (let i = 0; i < 40; i++) await look(guesser, { code: 'AAAAAAAA' })
  assert.equal((await look(guesser, { code: team.code })).code, 'daily_limit')
})

test('friends are those followed both ways, each as the other can see', async () => {
  const [me, friend, fan, idol, hidden] = [await person(), await person('Friend'), await person(), await person(), await person()]
  await follow(me, friend)
  await follow(me, hidden)
  await ok('PUT', `/v1/follows/${me.id}`, { token: fan.token })
  await ok('PUT', `/v1/follows/${idol.id}`, { token: me.token })
  await db.prepare('UPDATE follows SET shown = 0 WHERE account_id = ? AND other_id = ?').bind(hidden.id, me.id).run()
  const friends = async () => (await ok('GET', '/v1/me/friends', { token: me.token })).items.map((p) => p.name)
  assert.deepEqual(await friends(), ['Friend'])
  await db.prepare('UPDATE follows SET shown = 0 WHERE account_id = ? AND other_id = ?').bind(me.id, friend.id).run()
  assert.deepEqual(await friends(), [])
})
