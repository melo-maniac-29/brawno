// What the team workout tests share: people who follow each other, a session and a phone's socket.
import assert from 'node:assert/strict'
import { after } from 'node:test'
import { hex, planFile, start } from './harness.mjs'

export { hex }

export const routine = (changes = {}) => planFile({ title: 'Push together', days: 1, ...changes })

export async function teamServer(options) {
  const server = await start(options)
  const { mf, db, ok, call } = server
  const sockets = new Set()
  after(() => sockets.forEach((phone) => phone.close()))

  /** An adult with a name, as team workouts need. */
  const person = (name = `P${hex(3)}`, options = {}) => server.account({ name, handle: `h${hex(6)}`, ...options })

  async function follow(a, b) {
    await ok('PUT', `/v1/follows/${b.id}`, { token: a.token })
    await ok('PUT', `/v1/follows/${a.id}`, { token: b.token })
  }

  const open = (host, plan = routine()) => ok('POST', '/v1/teams', { token: host.token, body: plan })
  const join = (who, asked) => call('POST', '/v1/teams/join', { token: who.token, body: asked })

  /** A host and `others` who joined by the code. */
  async function group(others = 1) {
    const host = await person()
    const team = await open(host)
    const members = [host]
    for (let i = 0; i < others; i++) {
      const next = await person()
      assert.equal((await join(next, { code: team.code })).status, 200)
      members.push(next)
    }
    return { team, host, members }
  }

  const upgrade = (who, team, headers = {}) =>
    mf.dispatchFetch(`http://brawno.test/v1/teams/${team}/socket`, {
      headers: { Upgrade: 'websocket', ...(who && { Authorization: `Bearer ${who.token}` }), ...headers },
    })

  /** Connects like a phone does. Without `hello` it has not said it yet. */
  async function phone(who, team, { hello = true } = {}) {
    const response = await upgrade(who, team)
    assert.equal(response.status, 101, `socket: ${response.status}`)
    const ws = response.webSocket
    const inbox = []
    const waiting = []
    let closed
    const closing = new Promise((resolve) => (closed = resolve))
    ws.addEventListener('message', (event) => {
      const message = event.data === 'pong' ? { type: 'pong' } : JSON.parse(event.data)
      waiting.length ? waiting.shift()(message) : inbox.push(message)
    })
    ws.addEventListener('close', (event) => closed(event.code))
    ws.accept()
    const phone = {
      ws,
      /** The code the service closed the socket with. */
      get ended() {
        const tooLong = new Promise((_, reject) => setTimeout(() => reject(new Error('the socket stayed open')), 8000).unref())
        return Promise.race([closing, tooLong])
      },
      inbox,
      send: (message) => ws.send(typeof message === 'string' ? message : JSON.stringify(message)),
      /** The next message, which must be of this type if one is given. */
      async next(type) {
        const message = inbox.length
          ? inbox.shift()
          : await new Promise((resolve, reject) => {
              const timer = setTimeout(() => reject(new Error(`no ${type ?? 'message'} came`)), 5000)
              waiting.push((m) => (clearTimeout(timer), resolve(m)))
            })
        if (type) assert.equal(message.type, type, JSON.stringify(message))
        return message
      },
      update(n, state = {}) {
        this.send({ type: 'update', n, state })
      },
      close() {
        try {
          ws.close(1000)
        } catch {}
      },
    }
    sockets.add(phone)
    if (hello) {
      phone.send({ type: 'hello', v: 1 })
      phone.welcome = await phone.next('welcome')
    }
    return phone
  }

  /** Phones for everyone, with the news of each other's arrival read. */
  async function phones(members, team) {
    const all = []
    for (const member of members) {
      const next = await phone(member, team)
      for (const earlier of all) assert.equal((await earlier.next('member')).member.id, member.id)
      all.push(next)
    }
    return all
  }

  const count = (table) => db.prepare(`SELECT count(*) AS n FROM ${table}`).first('n')

  return { ...server, person, follow, open, join, group, upgrade, phone, phones, count }
}

/** A state with one done set. */
export const lifted = (weight_g = 60000, reps = 8, changes = {}) => ({
  exercises: [{ slot: 0, sets: [{ set: 0, weight_g, reps }] }],
  ...changes,
})
