// The real Worker in the real runtime with a real local database. Only Google is stood in for: the
// Worker fetches Google's keys as always, and the fetch is answered here with a key made for the test.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { createHash, generateKeyPairSync, randomBytes, sign } from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { after } from 'node:test'
import { convertV4MiniflareOptions, Miniflare, Response } from 'miniflare'

export const root = path.resolve(import.meta.dirname, '..')
export const CLIENT = 'test-client.apps.googleusercontent.com'
export const KEYS_URL = 'https://www.googleapis.com/oauth2/v3/certs'
// The service's own secret, made for this run. Deployed, it is set with `wrangler secret put`.
const SERVICE_KEY = randomBytes(32).toString('hex')

const bundle = path.join(root, 'build/bundle')
const wasm = fs.readdirSync(bundle).find((f) => f.endsWith('.wasm'))

export const makeKey = (kid = 'test-key') => {
  const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 })
  return { kid, privateKey, jwk: { ...publicKey.export({ format: 'jwk' }), kid, alg: 'RS256', use: 'sig' } }
}
export const googleKey = makeKey()

const base64url = (value) => Buffer.from(typeof value === 'string' ? value : JSON.stringify(value)).toString('base64url')

// An ID token as Google would make it, with anything overridden.
export function idToken(sub, claims = {}, { key = googleKey, header = {} } = {}) {
  const now = Math.floor(Date.now() / 1000)
  const signed = `${base64url({ alg: 'RS256', kid: key.kid, typ: 'JWT', ...header })}.${base64url({ iss: 'https://accounts.google.com', aud: CLIENT, sub, iat: now, exp: now + 3600, email: `${sub}@example.invalid`, ...claims })}`
  return `${signed}.${sign('sha256', Buffer.from(signed), key.privateKey).toString('base64url')}`
}

// Every folder made here goes when the process ends, also when a script stops it early.
const made = new Set()
process.on('exit', () => made.forEach((dir) => fs.rmSync(dir, { recursive: true, force: true })))
function folder(name) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), name))
  made.add(dir)
  return dir
}

// The migrations are applied once, by wrangler as when deploying, and each server gets a copy.
let template
function migrated() {
  if (template) return template
  template = folder('brawno-db-')
  execFileSync(path.join(root, 'node_modules/.bin/wrangler'), ['d1', 'migrations', 'apply', 'DB', '--local', '--persist-to', template], {
    cwd: root,
    stdio: 'pipe',
    env: { ...process.env, WRANGLER_SEND_METRICS: 'false', CI: 'true' },
  })
  return template
}

export const hex = (bytes = 16) => randomBytes(bytes).toString('hex')

/** Starts a server with an empty database, stopped when the test file ends. */
export async function start({ limits = {}, clients = CLIENT, serviceKey = SERVICE_KEY, inspectorPort, vars = {}, teams = true, entry, outbound } = {}) {
  const persist = folder('brawno-test-')
  fs.cpSync(migrated(), persist, { recursive: true })
  const logs = []
  const fetched = []
  const options = convertV4MiniflareOptions({
    modules: [
      // A test's own way in, around the built one: the first module is where requests arrive.
      ...(entry ? [{ type: 'ESModule', path: path.join(bundle, 'entry.js'), contents: entry }] : []),
      { type: 'ESModule', path: path.join(bundle, 'index.js') },
      { type: 'CompiledWasm', path: path.join(bundle, wasm) },
    ],
    modulesRoot: bundle,
    compatibilityDate: '2026-12-01',
    bindings: { GOOGLE_CLIENT_IDS: clients, SERVICE_KEY: serviceKey, ...vars },
    d1Databases: { DB: 'local' },
    // Without the team's, everything that needs a team's object fails.
    durableObjects: { ...(teams && { TEAM: { className: 'Team', useSQLite: true } }), COACH: { className: 'Coaching', useSQLite: true } },
    // So that a test can say which address it calls from, as Cloudflare does in production.
    stripCfConnectingIp: false,
    ratelimits: {
      LIMIT_ADDRESS: { namespace_id: '1001', simple: { limit: limits.address ?? 100_000, period: 60 } },
      LIMIT_SIGN_IN: { namespace_id: '1002', simple: { limit: limits.signIn ?? 100_000, period: 60 } },
      LIMIT_ACCOUNT: { namespace_id: '1003', simple: { limit: limits.account ?? 100_000, period: 60 } },
      LIMIT_NONCE: { namespace_id: '1005', simple: { limit: limits.nonce ?? 100_000, period: 60 } },
      LIMIT_SEARCH: { namespace_id: '1004', simple: { limit: limits.search ?? 100_000, period: 60 } },
    },
    // Everything the Worker prints, for the test that nothing personal is in it.
    handleStructuredLogs: ({ message }) => logs.push(message),
    logRequests: false,
    async outboundService(request) {
      fetched.push(request.url)
      // A test's own stand-in for another of Google's addresses.
      const stood = await outbound?.(request)
      if (stood) return stood
      if (request.url !== KEYS_URL) return new Response('no internet in tests', { status: 599 })
      return Response.json({ keys: [googleKey.jwk] }, { headers: { 'Cache-Control': 'public, max-age=3600' } })
    },
  })
  // Where wrangler keeps local databases.
  // `cf: false`: otherwise it asks the internet for request details and caches them.
  const mf = new Miniflare({ ...options, cf: false, resourcePersistencePath: path.join(persist, 'v3'), inspectorPort })
  const db = await mf.getD1Database('DB')
  after(async () => {
    await mf.dispose()
    fs.rmSync(persist, { recursive: true, force: true })
  })

  async function call(method, url, { token, body, writeId, headers = {}, raw } = {}) {
    const all = { ...headers }
    if (token) all.Authorization = `Bearer ${token}`
    if (writeId !== null && method !== 'GET' && token) all['Write-Id'] = writeId ?? hex()
    const response = await mf.dispatchFetch(`http://brawno.test${url}`, {
      method,
      headers: all,
      body: raw ?? (body === undefined ? undefined : JSON.stringify(body)),
    })
    const text = await response.text()
    let json = null
    try {
      json = text ? JSON.parse(text) : null
    } catch {
      assert.fail(`${method} ${url} answered ${response.status} with something that is not JSON: ${text.slice(0, 200)}`)
    }
    return { status: response.status, json, code: json?.error?.code }
  }

  /** Makes the call and expects it to work. */
  async function ok(method, url, options) {
    const answer = await call(method, url, options)
    assert.ok(answer.status < 300, `${method} ${url}: ${answer.status} ${JSON.stringify(answer.json)}`)
    return answer.json
  }

  /** Signs in as the phone does: a nonce from the service, then Google's token holding it. */
  async function signIn(sub, { born, claims = {}, how, headers } = {}) {
    const nonce = (await ok('POST', '/v1/nonces', { headers })).nonce
    return call('POST', '/v1/sessions', { headers, body: { id_token: idToken(sub, { nonce, ...claims }, how), born } })
  }

  /** Runs the daily job. */
  const daily = async () => (await mf.getWorker()).scheduled({ cron: '17 3 * * *' })

  /** A signed-in account: an adult unless `born` says otherwise, with a profile if `name` is given. */
  async function account({ sub = hex(8), born = { year: 1990, month: 5 }, name, handle } = {}) {
    const answer = await signIn(sub, { born })
    assert.equal(answer.status, 200, JSON.stringify(answer.json))
    const session = answer.json
    const person = { sub, token: session.token, id: session.account_id }
    if (name) await ok('PUT', '/v1/me/profile', { token: person.token, body: { name, handle } })
    return person
  }

  /** An account a week old, whose reports count towards hiding a plan. */
  async function old(options) {
    const person = await account(options)
    await db.prepare('UPDATE accounts SET created_at = ? WHERE id = ?').bind(Date.now() - 8 * 86400_000, person.id).run()
    return person
  }

  return { mf, db, call, ok, account, old, signIn, daily, logs, fetched, persist }
}

export const sha256 = (text) => createHash('sha256').update(text).digest('hex')

/** A plan file as the phone would send it. */
export const planFile = (changes = {}) => ({
  format: 1,
  title: 'Legs and back',
  about: 'For anyone starting out.',
  place: 'gym',
  days: 2,
  routines: [{ name: 'Day one', exercises: [{ id: 'bodyweight-squat', sets: [{ count: 3, reps: [8, 12], rest: 90 }] }] }],
  ...changes,
})

/** Publishes a plan for this account, and lists it unless `waiting` is wanted. */
export async function publish(server, person, changes, { listed = true, id = hex() } = {}) {
  if (listed) await server.db.prepare('UPDATE accounts SET trusted = 1 WHERE id = ?').bind(person.id).run()
  await server.ok('PUT', `/v1/plans/${id}`, { token: person.token, body: planFile(changes) })
  return id
}

/** Follows `next` until the list ends, and gives every item. */
export async function everyPage(server, url, options) {
  const items = []
  let cursor = null
  do {
    const joint = url.includes('?') ? '&' : '?'
    const page = await server.ok('GET', cursor ? `${url}${joint}cursor=${cursor}` : url, options)
    assert.ok(page.items.length <= 20)
    assert.ok(page.items.length === 20 || page.next === null, 'only the last page is short')
    items.push(...page.items)
    cursor = page.next
  } while (cursor)
  return items
}
