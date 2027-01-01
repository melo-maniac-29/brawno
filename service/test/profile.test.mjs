// The avatar, and the three parts a person may show: what is taken, what is kept, and who sees it.
import assert from 'node:assert/strict'
import fs from 'node:fs'
import { test } from 'node:test'
import { hex, publish, start } from './harness.mjs'

const server = await start()
const { call, ok, account, db } = server

const DAY = 86_400_000
const date = (ms) => new Date(ms).toISOString().slice(0, 10)
/** The Monday `back` weeks before this one. */
const monday = (back = 0) => date(Date.now() - ((new Date().getUTCDay() + 6) % 7) * DAY - back * 7 * DAY)
const month = (back = 0) => {
  const d = new Date()
  d.setUTCDate(1)
  d.setUTCMonth(d.getUTCMonth() - back)
  return d.toISOString().slice(0, 7)
}

const year = (to = monday(1)) => ({ weeks: `${'-'.repeat(40)}012301230123`, to })
const lift = (from = month(2)) => ({ exercise: 'barbell-squat', reps: 5, from, weights: [60_000, null, 72_500] })
const week = (of = monday()) => ({ of, days: [{ name: 'Legs and glutes', done: 1 }, null, null, { name: 'Back', done: 0 }, null, null, null] })

let counter = 0
/** A whole state, with everything for one audience unless said otherwise. */
const state = (audience = 'anyone', changes = {}) => ({
  n: ++counter,
  year: { for: audience, data: year() },
  lift: { for: audience, data: lift() },
  week: { for: audience === 'anyone' ? 'friends' : audience, data: week() },
  may_name: true,
  ...changes,
})
const NOTHING = { year: { for: 'nobody' }, lift: { for: 'nobody' }, week: { for: 'nobody' }, may_name: false }
const none = (n = ++counter) => ({ n, ...NOTHING })

const person = async (born) => {
  const handle = `h${hex(6)}`
  const made = await account(born ? { born } : { name: 'Person', handle })
  return { ...made, handle }
}
const young = { year: new Date().getUTCFullYear() - 17, month: 1 }
const show = (who, body) => ok('PUT', '/v1/me/shown', { token: who.token, body })
const mine = (who) => ok('GET', '/v1/me/shown', { token: who.token })
const look = (who, at) => call('GET', `/v1/profiles/${at.handle}`, { token: who?.token })
const parts = async (who, at) => {
  const answer = await look(who, at)
  assert.equal(answer.status, 200, JSON.stringify(answer.json))
  return ['year', 'lift', 'week'].filter((part) => part in answer.json)
}
const follow = (who, whom) => ok('PUT', `/v1/follows/${whom.id}`, { token: who.token })
const befriend = async (a, b) => {
  await follow(a, b)
  await follow(b, a)
}

const edit = (who, more) => call('PUT', '/v1/me/profile', { token: who.token, body: { name: 'Person', handle: who.handle, ...more } })

test('an avatar is checked, shown with the profile, and left alone by an app that does not know it', async () => {
  const [me, other] = [await person(), await person()]
  assert.ok(!('avatar' in (await ok('GET', '/v1/me', { token: me.token }))))
  const avatar = 'a1bfkaaacbdaa'
  assert.equal((await edit(me, { avatar })).json.avatar, avatar)
  // The app people already have sends no avatar.
  assert.equal((await edit(me, { line: 'Hello' })).json.avatar, avatar)
  assert.equal((await edit(me, { avatar: null })).json.avatar, avatar)
  for (const bad of ['a1', 'a1bfkaaacbda', 'a1bfkaaacbdaaa', 'a2bfkaaacbdaa', 'a1bfkaaacbdaA', 'a1bfkaaacbda1', 'a1<script>abc', 'a1ééééééééééé']) {
    assert.equal((await edit(me, { avatar: bad })).code, 'bad_request', bad)
  }
  // Any letter is taken: a newer app has more to choose from.
  assert.equal((await edit(me, { avatar: 'a1zzzzzzzzzzz' })).status, 200)
  await edit(me, { avatar })
  assert.equal((await look(other, me)).json.avatar, avatar)
  assert.equal((await look(null, me)).json.avatar, avatar)
  assert.equal((await edit(me, { avatar: '' })).status, 200)
  assert.ok(!('avatar' in (await look(other, me)).json))
})

test('every list of people carries the avatar', async () => {
  const [me, friend] = [await person(), await person()]
  const avatar = 'a1bfkaaacbdaa'
  await edit(friend, { avatar })
  await befriend(me, friend)
  for (const list of ['following', 'followers', 'friends']) {
    const { items } = await ok('GET', `/v1/me/${list}`, { token: me.token })
    assert.deepEqual(items.map((p) => [p.id, p.avatar]), [[friend.id, avatar]], list)
  }
  await ok('PUT', `/v1/blocks/${friend.id}`, { token: me.token })
  const { items } = await ok('GET', '/v1/me/blocks', { token: me.token })
  assert.deepEqual(items.map((p) => p.avatar), [avatar])
  // As it was when blocked: a later one is not learned.
  await edit(friend, { avatar: 'a1zzzzzzzzzzz' })
  assert.deepEqual((await ok('GET', '/v1/me/blocks', { token: me.token })).items.map((p) => p.avatar), [avatar])
})

test('the whole is kept and replaced, and choosing nobody deletes at once', async () => {
  const me = await person()
  assert.deepEqual(await mine(me), { n: 0, ...NOTHING })
  const first = state('friends')
  assert.deepEqual(await show(me, first), first)
  assert.deepEqual(await mine(me), first)
  const second = state('anyone', { lift: { for: 'friends' }, may_name: false })
  delete second.year.data
  assert.deepEqual(await show(me, second), second)
  const row = () => db.prepare('SELECT year, year_to, lift, week, week_of FROM shown WHERE account_id = ?').bind(me.id).first()
  assert.deepEqual([(await row()).year, (await row()).lift], [null, null])
  const gone = none()
  assert.deepEqual(await show(me, gone), gone)
  assert.deepEqual(await row(), { year: null, year_to: null, lift: null, week: null, week_of: null })
})

test('a request that arrives late can only take away', async () => {
  const me = await person()
  const old = state('friends', { n: 1 })
  const now = state('friends', { n: 2, lift: { for: 'nobody' } })
  await show(me, now)
  assert.deepEqual(await show(me, { ...old, year: { for: 'anyone', data: year(monday(2)) } }), now, 'nothing wider, nothing older')
  const narrowed = await show(me, { ...old, week: { for: 'nobody' }, may_name: false })
  assert.deepEqual(narrowed, { ...now, n: 3, week: { for: 'nobody' }, may_name: false })
  // The same again changes nothing but the number: it says nobody, and that counts from now on.
  assert.deepEqual(await show(me, now), { ...narrowed, n: 4 })
})

test('nobody stays nobody, whatever another phone sends without having seen it', async () => {
  const me = await person()
  await show(me, state('friends', { n: 4 }))
  // Phone A chooses nobody; phone B still holds the answer with 4, and sends its weekly summary.
  await show(me, none(5))
  assert.deepEqual(await show(me, state('friends', { n: 5 })), none(5))
})

test('nobody sent late on a used-up day is not undone the next day', async () => {
  const me = await person()
  await show(me, state('friends', { n: 4 }))
  const writes = (n) => db.prepare('UPDATE accounts SET write_day = ?, writes_today = ? WHERE id = ?').bind(Math.floor(Date.now() / DAY), n, me.id).run()
  await writes(200)
  assert.deepEqual(await show(me, none(6)), none(7))
  await writes(0)
  assert.deepEqual(await show(me, state('friends', { n: 5 })), none(7))
  assert.deepEqual(await show(me, state('friends', { n: 7 })), none(7))
})

test('a late nobody that changes nothing still moves n, so an older waiting choice cannot go through', async () => {
  const me = await person()
  await show(me, none(1))
  // Phone B made this offline, after seeing 1. Phone A had seen nothing yet when it chose nobody.
  const waiting = state('friends', { n: 2 })
  assert.deepEqual(await show(me, { n: 1, week: { for: 'nobody' } }), none(2))
  assert.deepEqual(await show(me, waiting), none(2))
  assert.deepEqual(await show(me, { n: 1, may_name: false }), none(3))
  // What only gives never moves it.
  assert.deepEqual(await show(me, { n: 1, may_name: true }), none(3))
  // On a used-up day the answer is what is stored.
  await db.prepare('UPDATE accounts SET write_day = ?, writes_today = ? WHERE id = ?').bind(Math.floor(Date.now() / DAY), 200, me.id).run()
  assert.deepEqual(await show(me, { n: 1, week: { for: 'nobody' } }), none(3))
})

test('a huge n never locks anybody out of nobody', async () => {
  const me = await person()
  const most = 1_000_000_000
  await show(me, state('friends', { n: most }))
  // The next one is taken though it is over the limit, and so is the one after.
  assert.deepEqual(await show(me, none(most + 1)), none(most + 1))
  assert.deepEqual(await show(me, state('friends', { n: most + 2 })), state('friends', { n: most + 2 }))
  // A choice that waited with an n from before is taken too, and only takes away.
  assert.deepEqual(await show(me, { n: most + 1, week: { for: 'nobody' } }), { ...state('friends', { n: most + 3 }), week: { for: 'nobody' } })
  // Over the limit nothing else counts.
  assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body: none(most + 5) })).code, 'bad_request')
})

test('of two phones that send for the first time, the second only takes away and is refused after', async () => {
  const me = await person()
  const first = state('friends', { n: 1 })
  await show(me, first)
  const second = await show(me, state('friends', { n: 1, week: { for: 'nobody' } }))
  assert.deepEqual(second, { ...first, n: 2, week: { for: 'nobody' } })
  assert.deepEqual(await show(me, state('friends', { n: 2 })), second)
  // A reinstalled phone asks first, and goes on from there.
  const { n } = await mine(me)
  assert.equal((await show(me, state('friends', { n: n + 1 }))).week.for, 'friends')
})

test('what is left out stays, so that an app that does not know a part never deletes it', async () => {
  const me = await person()
  const all = state('friends', { n: 1 })
  await show(me, all)
  assert.deepEqual(await show(me, { n: 2 }), { ...all, n: 2 })
  assert.deepEqual(await show(me, { n: 3, lift: { for: 'nobody' } }), { ...all, n: 3, lift: { for: 'nobody' } })
  // Also from one that is late.
  assert.deepEqual(await show(me, { n: 1, may_name: false }), { ...all, n: 4, lift: { for: 'nobody' }, may_name: false })
  assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body: { n: 5, year: {} } })).code, 'bad_request', 'a part needs its for')
  const other = await person()
  assert.deepEqual(await show(other, { n: 1 }), none(1))
})

test('the names of days are kept without the spaces around them', async () => {
  const me = await person()
  const sent = week()
  sent.days[0].name = `  ${'x'.repeat(60)}  `
  const answer = await show(me, state('friends', { week: { for: 'friends', data: sent } }))
  assert.equal(answer.week.data.days[0].name, 'x'.repeat(60))
  assert.deepEqual((await mine(me)).week, answer.week)
})

test('a month past the year 9999 is to come, not long past', async () => {
  const me = await person()
  const data = { ...lift('9999-12'), weights: [1000, 1000] }
  assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body: state('friends', { lift: { for: 'friends', data } }) })).code, 'bad_request')
})

test('the daily job deletes what is out of date, and keeps who was to see it', async () => {
  const [me, current] = [await person(), await person()]
  await show(me, state('friends'))
  const kept = state('friends', { year: { for: 'friends', data: year(monday(51)) }, lift: { for: 'friends', data: lift(month(13)) }, week: { for: 'friends', data: week(monday(1)) } })
  // A week that began 7 days ago is still shown.
  kept.week.data = week(monday(new Date().getUTCDay() === 1 ? 1 : 0))
  await show(current, kept)
  await db.prepare('UPDATE shown SET year_to = ?, week_of = ?, lift = ? WHERE account_id = ?').bind(monday(52), monday(2), JSON.stringify(lift(month(14))), me.id).run()
  await server.daily()
  const row = (who) => db.prepare('SELECT year, year_to, lift, week, week_of, year_for, lift_for, week_for, may_name FROM shown WHERE account_id = ?').bind(who.id).first()
  assert.deepEqual(await row(me), { year: null, year_to: null, lift: null, week: null, week_of: null, year_for: 1, lift_for: 1, week_for: 1, may_name: 1 })
  assert.deepEqual(await mine(current), kept)
})

test('what is sent is checked strictly, and no more than 1 KB', async () => {
  const me = await person()
  const bad = (changes, why) => [state('friends', changes), why]
  const withYear = (data) => ({ year: { for: 'friends', data: { ...year(), ...data } } })
  const withLift = (data) => ({ lift: { for: 'friends', data: { ...lift(), ...data } } })
  const withWeek = (data) => ({ week: { for: 'friends', data: { ...week(), ...data } } })
  const seven = (day) => [day, null, null, null, null, null, null]
  // Two ahead for what is to come: near the end of a week or month the next one has begun somewhere.
  const cases = [
    bad(withYear({ weeks: '0'.repeat(51) }), 'short'),
    bad(withYear({ weeks: '0'.repeat(53) }), 'long'),
    bad(withYear({ weeks: `${'0'.repeat(51)}a` }), 'letter'),
    bad(withYear({ weeks: `0-${'0'.repeat(50)}` }), 'a gap after the first'),
    bad(withYear({ weeks: '-'.repeat(52) }), 'nothing at all'),
    bad(withYear({ to: date(Date.parse(monday(1)) + DAY) }), 'not a Monday'),
    bad(withYear({ to: monday(-1) }), 'a week that is not over'),
    bad(withYear({ to: '2026-02-30' }), 'no date'),
    bad(withYear({ day: 'Monday' }), 'more than asked'),
    bad(withLift({ exercise: 'my-own-thing' }), 'not ours'),
    bad(withLift({ exercise: 'plank' }), 'for time'),
    bad(withLift({ reps: 0 }), 'no reps'),
    bad(withLift({ reps: 1001 }), 'too many reps'),
    bad(withLift({ weights: [] }), 'no weights'),
    bad(withLift({ weights: Array(13).fill(1000), from: month(12) }), '13 months'),
    bad(withLift({ weights: [null, 1000] }), 'starts with nothing'),
    bad(withLift({ weights: [1000, null] }), 'ends with nothing'),
    bad(withLift({ weights: [0] }), 'no weight'),
    bad(withLift({ weights: [2_000_001] }), 'too heavy'),
    bad(withLift({ from: month(-2), weights: [1000] }), 'a month to come'),
    bad(withLift({ from: '2026-13' }), 'no month'),
    bad(withWeek({ of: date(Date.parse(monday()) + DAY) }), 'not a Monday'),
    bad(withWeek({ of: monday(-2) }), 'a week to come'),
    bad(withWeek({ days: seven(null).slice(1) }), 'six days'),
    bad(withWeek({ days: seven({ name: '', done: 0 }) }), 'no name'),
    bad(withWeek({ days: seven({ name: 'x'.repeat(61), done: 0 }) }), 'a long name'),
    bad(withWeek({ days: seven({ name: 'ക'.repeat(21), done: 0 }) }), 'a long name in bytes'),
    bad(withWeek({ days: seven({ name: '"'.repeat(31), done: 0 }) }), 'quotation marks count two'),
    bad(withWeek({ days: seven({ name: 'two\nlines', done: 0 }) }), 'two lines'),
    bad(withWeek({ days: seven({ name: 'Legs', done: 10 }) }), 'ten a day'),
    bad(withWeek({ days: seven({ name: 'Legs', done: 1, at: '18:00' }) }), 'a time'),
    bad({ week: { for: 'anyone', data: week() } }, 'the week for anyone'),
    bad({ year: { for: 'nobody', data: year() } }, 'data for nobody'),
    bad({ notes: 'hello' }, 'more than asked'),
    bad({ n: 0 }, 'no n'),
    bad({ n: 2 ** 60 }, 'too large an n'),
    bad({ n: 1_000_000_001 }, 'an n over a thousand million'),
    bad({ year: null }, 'null is not left out: only nobody deletes'),
    bad({ lift: null }, 'null for the exercise'),
    bad({ week: null }, 'null for the week'),
    bad({ may_name: null }, 'null for the name'),
  ]
  for (const [body, why] of cases) assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body })).code, 'bad_request', why)
  // The longest of everything there is: it has to fit, also with names JSON has to escape.
  const exercise = JSON.parse(fs.readFileSync(new URL('../../assets/catalog.json', import.meta.url))).map((e) => e.id).sort((a, b) => b.length - a.length)[0]
  const long = state('friends', {
    year: { for: 'friends', data: { weeks: '9'.repeat(52), to: monday(1) } },
    lift: { for: 'friends', data: { exercise, reps: 1000, from: month(11), weights: Array(12).fill(2_000_000) } },
    ...withWeek({ days: Array(7).fill({ name: 'ക'.repeat(20), done: 9 }) }),
    may_name: false,
  })
  assert.ok(Buffer.byteLength(JSON.stringify(long)) <= 1024, `${Buffer.byteLength(JSON.stringify(long))} bytes`)
  assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body: long })).status, 200)
  for (const name of ['"'.repeat(30), '\\'.repeat(30), 'x'.repeat(60)]) {
    const body = { ...long, n: 1_000_000_000, week: { for: 'friends', data: { of: monday(), days: Array(7).fill({ name, done: 9 }) } } }
    assert.ok(Buffer.byteLength(JSON.stringify(body)) <= 1024, `${Buffer.byteLength(JSON.stringify(body))} bytes`)
    assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body })).status, 200, name)
  }
  const raw = `${JSON.stringify(state('friends'))}${' '.repeat(1100)}`
  assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, raw })).code, 'too_large')
  await assert.rejects(db.prepare('UPDATE shown SET week_for = 2').run(), /CHECK/, 'the database says so too')
  await assert.rejects(db.prepare('UPDATE shown SET year_for = 0').run(), /CHECK/, 'nothing kept for nobody')
})

test('each part is seen by whom it is for, and nothing tells that more is there', async () => {
  const me = await person()
  const [stranger, follower, followed, friend, child] = [await person(), await person(), await person(), await person(), await person(young)]
  await follow(follower, me)
  await follow(me, followed)
  await befriend(me, friend)
  await follow(child, me)
  await show(me, state('friends', { lift: { for: 'anyone', data: lift() } }))

  for (const [who, expected, name] of [
    [me, ['year', 'lift', 'week'], 'mine'],
    [friend, ['year', 'lift', 'week'], 'a friend'],
    [stranger, ['lift'], 'a stranger'],
    [follower, ['lift'], 'a follower'],
    [followed, ['lift'], 'one I follow'],
    [child, [], 'under 18'],
    [null, [], 'signed out'],
  ]) {
    assert.deepEqual(await parts(who, me), expected, name)
  }
  const seen = (await look(friend, me)).json
  assert.deepEqual([seen.year, seen.lift, seen.week], [year(), lift(), week()])
  assert.deepEqual([seen.follows, seen.follows_me], [true, true])
  const half = (await look(follower, me)).json
  assert.deepEqual([half.follows, half.follows_me], [true, undefined])

  // With nothing for anyone, a stranger gets what a person who shows nothing gives.
  await show(me, state('friends'))
  const hidden = (await look(stranger, me)).json
  await show(me, none())
  assert.deepEqual((await look(stranger, me)).json, hidden)
  assert.ok(!JSON.stringify(hidden).includes('"for"'))
})

test('a follow made under 18 makes no friend', async () => {
  const me = await person()
  const other = await account({ born: young })
  await follow(other, me)
  await db.prepare('UPDATE accounts SET adult_month = 0, name = ?, handle = ? WHERE id = ?').bind('Grown', `g${hex(6)}`, other.id).run()
  await follow(me, other)
  await show(me, state('friends'))
  assert.deepEqual(await parts(other, me), [])
})

test('unfollowing takes the parts away at once, and so does removing friendship from either side', async () => {
  const [me, friend] = [await person(), await person()]
  await befriend(me, friend)
  await show(me, state('friends'))
  assert.equal((await parts(friend, me)).length, 3)
  await ok('DELETE', `/v1/follows/${friend.id}`, { token: me.token })
  assert.deepEqual(await parts(friend, me), [])
})

test('not there, blocked and under 18 answer all alike', async () => {
  const me = await person()
  const [blocked, blocker] = [await person(), await person()]
  await befriend(me, blocked)
  await befriend(me, blocker)
  await show(me, state('anyone'))
  await ok('PUT', `/v1/blocks/${blocked.id}`, { token: me.token })
  await ok('PUT', `/v1/blocks/${me.id}`, { token: blocker.token })
  const child = await account({ born: young })
  await db.prepare('UPDATE accounts SET name = ?, handle = ? WHERE id = ?').bind('Kid', 'kid_handle', child.id).run()
  const absent = await look(blocked, { handle: 'nobody_here' })
  assert.equal(absent.status, 404)
  for (const [who, at] of [[blocked, me], [blocker, me], [me, blocker], [blocked, { handle: 'kid_handle' }]]) {
    const answer = await look(who, at)
    assert.deepEqual([answer.status, answer.json], [absent.status, absent.json])
  }
})

test('a part out of date is not shown', async () => {
  const [me, stranger] = [await person(), await person()]
  await show(me, state('anyone', { year: { for: 'anyone', data: year(monday(51)) }, lift: { for: 'anyone', data: lift(month(13)) }, week: { for: 'friends' } }))
  // The lift's last month is 11 months ago, the year's last week 51 weeks: both still there.
  assert.deepEqual(await parts(stranger, me), ['year', 'lift'])
  await db.prepare('UPDATE shown SET year_to = ?, lift = ? WHERE account_id = ?').bind(monday(52), JSON.stringify(lift(month(14))), me.id).run()
  assert.deepEqual(await parts(stranger, me), [])
  await show(me, state('friends', { week: { for: 'friends', data: week(monday(2)) } }))
  assert.deepEqual(await parts(me, me), ['year', 'lift'])
  assert.deepEqual((await mine(me)).week.data, week(monday(2)), 'it is still the owner’s to see')
})

test('the friends list says who allows their name on pictures', async () => {
  const [me, yes, no] = [await person(), await person(), await person()]
  await befriend(me, yes)
  await befriend(me, no)
  await show(yes, { n: ++counter, may_name: true })
  const { items } = await ok('GET', '/v1/me/friends', { token: me.token })
  assert.deepEqual(items.map((p) => [p.id, p.may_name]), [[no.id, undefined], [yes.id, true]])
})

test('a new account with only a name shows nothing of its training, to a friend or to anyone', async () => {
  const [me, friend, stranger] = [await person(), await person(), await person()]
  await befriend(me, friend)
  assert.deepEqual(await mine(me), { n: 0, ...NOTHING })
  assert.deepEqual(await parts(friend, me), [])
  assert.deepEqual(await parts(stranger, me), [])
  assert.deepEqual(await parts(null, me), [])
})

test('under 18 and without a name nothing is shown', async () => {
  const child = await account({ born: young })
  const unnamed = await account()
  for (const [who, code] of [[child, 'adults_only'], [unnamed, 'name_needed']]) {
    assert.equal((await call('PUT', '/v1/me/shown', { token: who.token, body: state('friends') })).code, code)
  }
  assert.equal((await call('GET', '/v1/me/shown', { token: child.token })).code, 'adults_only')
  assert.equal((await call('GET', '/v1/me/shown')).code, 'signed_out')
})

test('the day’s writes stop a change, and never what takes away', async () => {
  const me = await person()
  await show(me, state('friends'))
  const today = Math.floor(Date.now() / DAY)
  await db.prepare('UPDATE accounts SET write_day = ?, writes_today = 200 WHERE id = ?').bind(today, me.id).run()
  assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body: state('friends') })).code, 'daily_limit')
  assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body: state('anyone') })).code, 'daily_limit')
  // Takes the week away and widens the rest: only the first is done.
  const answer = await show(me, state('anyone', { week: { for: 'nobody' } }))
  assert.deepEqual([answer.year.for, answer.lift.for, answer.week], ['friends', 'friends', { for: 'nobody' }])
  assert.deepEqual((await show(me, none())).year, { for: 'nobody' })
})

test('deleting the account takes what was shown, and signing out everywhere ends the writing of it', async () => {
  const [me, friend] = [await person(), await person()]
  await befriend(me, friend)
  await edit(me, { avatar: 'a1bfkaaacbdaa' })
  await show(me, state('anyone'))
  await ok('PUT', `/v1/blocks/${me.id}`, { token: friend.token })
  await ok('DELETE', '/v1/sessions', { token: me.token })
  assert.equal((await call('PUT', '/v1/me/shown', { token: me.token, body: { n: ++counter } })).code, 'signed_out')
  const count = (table, column) => db.prepare(`SELECT count(*) AS n FROM ${table} WHERE ${column} = ?`).bind(me.id).first('n')
  assert.equal(await count('shown', 'account_id'), 1, 'kept, like the profile')
  const again = await server.signIn(me.sub)
  await ok('DELETE', '/v1/me', { token: again.json.token })
  assert.deepEqual([await count('shown', 'account_id'), await count('blocks', 'other_id'), await count('accounts', 'id')], [0, 0, 0])
})

test('what is meant for one person is not to be cached for another', async () => {
  const me = await person()
  for (const url of [`/v1/profiles/${me.handle}`, '/v1/me/shown', '/v1/me']) {
    const response = await server.mf.dispatchFetch(`http://brawno.test${url}`, { headers: { Authorization: `Bearer ${me.token}` } })
    assert.equal(response.headers.get('Cache-Control'), 'private, no-store', url)
    await response.text()
  }
})

test('the app people already have reads a profile as before', async () => {
  const [me, friend] = [await person(), await person()]
  await befriend(me, friend)
  await publish(server, me, {})
  await show(me, state('anyone'))
  const profile = (await look(friend, me)).json
  for (const key of ['id', 'handle', 'name', 'line', 'town', 'links', 'follows']) assert.ok(key in profile, key)
  const mineNow = await ok('GET', '/v1/me', { token: me.token })
  assert.ok(!('year' in mineNow) && 'version' in mineNow)
})
