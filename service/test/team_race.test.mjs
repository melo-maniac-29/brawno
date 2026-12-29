// Things that cross on the way: a connection with a departure, a message with its socket's closing.
// Locally they hardly ever meet by themselves, so the built object is wrapped to make one step slow.
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { setTimeout as sleep } from 'node:timers/promises'
import { lifted, teamServer } from './team_harness.mjs'

const SLOW = 500
const CHECK_SLOW = 1500

/** `arriving`: a socket reaches the object late. `answering`: the database answers it late. `saying`:
 *  a message with the number 777 is handled late. `checking`: the answer to the object's regular
 *  question who is in is late. `failing`: the first object told to end fails. */
const slowed = (what) => `
import Worker, { Team as Real } from './index.js'
export default Worker
const wait = (ms = ${SLOW}) => new Promise((resolve) => setTimeout(resolve, ms))
let failed = false
export class Team extends Real {
  constructor(state, env) {
    if ('${what}' === 'answering' && !env.DB.slowed) {
      const prepare = env.DB.prepare.bind(env.DB)
      env.DB.slowed = true
      env.DB.prepare = (sql) => {
        const statement = prepare(sql)
        if (!sql.includes('FROM accounts a')) return statement
        const bind = statement.bind.bind(statement)
        statement.bind = (...values) => {
          const bound = bind(...values)
          const first = bound.first.bind(bound)
          bound.first = async (...column) => {
            const row = await first(...column)
            await wait()
            return row
          }
          return bound
        }
        return statement
      }
    }
    if ('${what}' === 'checking' && !env.DB.slowed) {
      const prepare = env.DB.prepare.bind(env.DB)
      env.DB.slowed = true
      env.DB.prepare = (sql) => {
        const statement = prepare(sql)
        if (!sql.startsWith('SELECT account_id FROM team_members WHERE team_id')) return statement
        const bind = statement.bind.bind(statement)
        statement.bind = (...values) => {
          const bound = bind(...values)
          const all = bound.all.bind(bound)
          bound.all = async () => {
            const found = await all()
            await wait(${CHECK_SLOW})
            return found
          }
          return bound
        }
        return statement
      }
    }
    super(state, env)
  }
  async fetch(request) {
    if ('${what}' === 'arriving' && new URL(request.url).pathname === '/socket') await wait()
    if ('${what}' === 'failing' && !failed && new URL(request.url).pathname === '/end') {
      failed = true
      throw new Error('this one cannot be told')
    }
    return super.fetch(request)
  }
  async webSocketMessage(socket, message) {
    if ('${what}' === 'saying' && String(message).includes('"n":777,')) await wait()
    return super.webSocketMessage(socket, message)
  }
}
`

async function crossing(what) {
  const server = await teamServer({ entry: slowed(what) })
  const { team, members } = await server.group(2)
  const [host, guest, other] = members
  const leave = (who) =>
    server.ok('DELETE', `/v1/teams/${team.id}/members/${who.id}`, { token: who.token })
  /** Connects `who`, and while that is under way lets `gone` leave. */
  const cross = async (who, gone) => {
    const connecting = server.upgrade(who, team.id)
    await sleep(SLOW / 2)
    await leave(gone)
    const response = await connecting
    response.webSocket?.accept()
    response.webSocket?.close()
    return response.status
  }
  return { server, team, host, guest, other, cross }
}

test('a socket that arrives after its owner has left is not let in', async () => {
  const { guest, cross } = await crossing('arriving')
  assert.equal(await cross(guest, guest), 404)
})

test('a departure while the database is being asked is not lost', async () => {
  const { server, team, host, guest, other, cross } = await crossing('answering')
  assert.equal(await cross(guest, guest), 429)
  assert.equal((await server.upgrade(guest, team.id)).status, 404)
  // Someone else's going only means trying once more.
  assert.equal(await cross(host, other), 429)
  await server.phone(host, team.id)
})

test('what a replaced socket still had on the way is not heard', async () => {
  const server = await teamServer({ entry: slowed('saying') })
  const { team, host, members } = await server.group(1)
  const [first, other] = await server.phones([host, members[1]], team.id)
  first.update(777, lifted(99000))
  await sleep(SLOW / 5)
  const second = await server.phone(host, team.id)
  await sleep(SLOW * 2)
  other.send('ping')
  let message
  while ((message = await other.next()).type !== 'pong') assert.equal(JSON.stringify(message).includes('99000'), false)
  second.close()
})

test('someone who joins while the object asks who is in is not taken out for it', async () => {
  const server = await teamServer({ entry: slowed('checking'), vars: { TEAM_CHECK_SECONDS: '1' } })
  const started = Date.now()
  const { team, host } = await server.group(0)
  const h = await server.phone(host, team.id)
  // The first check is under way: asked, and not yet answered.
  await sleep(started + 1300 - Date.now())
  const late = await server.person()
  assert.equal((await server.join(late, { code: team.code })).status, 200)
  await sleep(started + 3000 - Date.now())
  h.send('ping')
  let message
  while ((message = await h.next()).type !== 'pong') assert.notEqual(message.type, 'gone')
})

test('one object that fails does not stop the daily job', async () => {
  const server = await teamServer({ entry: slowed('failing') })
  const teams = [await server.group(0), await server.group(0)]
  for (const [i, { team }] of teams.entries()) {
    await server.db.prepare('UPDATE teams SET ends_at = ? WHERE id = ?').bind(Date.now() - 2000 + i, team.id).run()
  }
  await server.daily()
  // The one that failed stays for tomorrow.
  assert.equal(await server.count('teams'), 1)
})
