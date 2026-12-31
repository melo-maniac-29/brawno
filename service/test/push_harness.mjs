// A stand-in for Google's side of messages: the token service and FCM. It checks what the Worker
// signs as Google would.
import assert from 'node:assert/strict'
import { generateKeyPairSync, verify } from 'node:crypto'
import { Response } from 'miniflare'
import { meetServer } from './meet_harness.mjs'

export const PROJECT = 'brawno-test'
const EMAIL = 'push@brawno-test.iam.gserviceaccount.com'
const { publicKey, privateKey } = generateKeyPairSync('rsa', { modulusLength: 2048 })
export const account = JSON.stringify({
  type: 'service_account',
  project_id: PROJECT,
  client_email: EMAIL,
  private_key: privateKey.export({ format: 'pem', type: 'pkcs8' }),
})

const part = (text) => JSON.parse(Buffer.from(text, 'base64url'))

/** The token service and FCM themselves. */
export function fcmStandIn() {
  const google = {
    /** Every message taken, as its `message` object. */
    sent: [],
    tokens: 0,
    /** Addresses Google no longer knows. */
    gone: new Set(),
    /** Answer everything with this status instead. */
    down: 0,
  }

  async function outbound(request) {
    if (request.url === 'https://oauth2.googleapis.com/token') {
      if (google.down) return new Response('down', { status: google.down })
      const form = new URLSearchParams(await request.text())
      assert.equal(form.get('grant_type'), 'urn:ietf:params:oauth:grant-type:jwt-bearer')
      const [header, claims, signature] = form.get('assertion').split('.')
      assert.ok(verify('sha256', Buffer.from(`${header}.${claims}`), publicKey, Buffer.from(signature, 'base64url')), 'signed with the key')
      assert.equal(part(header).alg, 'RS256')
      const said = part(claims)
      assert.deepEqual([said.iss, said.aud, said.scope], [EMAIL, 'https://oauth2.googleapis.com/token', 'https://www.googleapis.com/auth/firebase.messaging'])
      assert.ok(said.exp - said.iat <= 3600)
      google.tokens++
      return Response.json({ access_token: 'access-1', expires_in: 3599, token_type: 'Bearer' })
    }
    if (request.url === `https://fcm.googleapis.com/v1/projects/${PROJECT}/messages:send`) {
      if (google.down) return new Response('down', { status: google.down })
      assert.equal(request.headers.get('authorization'), 'Bearer access-1')
      const { message } = await request.json()
      if (google.gone.has(message.fid)) {
        return Response.json({ error: { code: 404, status: 'NOT_FOUND', details: [{ errorCode: 'UNREGISTERED' }] } }, { status: 404 })
      }
      google.sent.push(message)
      return Response.json({ name: `projects/${PROJECT}/messages/1` })
    }
    return null
  }

  return { google, outbound, sent: google.sent }
}

/** `secret: false` is a service that was given no key. */
export async function pushServer({ secret = true, ...options } = {}) {
  const { google, outbound } = fcmStandIn()

  const server = await meetServer({ ...options, outbound, vars: secret ? { FCM_SERVICE_ACCOUNT: account } : {} })
  const { ok, call, friends } = server

  let addresses = 0
  /** A new address as a phone would have it. */
  const address = () => `fid_${String(++addresses).padStart(18, '0')}`
  const register = async (who, fid = address(), body = {}) => {
    const answer = await call('PUT', `/v1/me/push/${fid}`, { token: who.token, body })
    assert.equal(answer.status, 204, JSON.stringify(answer.json))
    who.fid = fid
    return fid
  }

  /** Two friends, each with a phone that takes messages. */
  async function phones() {
    const two = await friends()
    for (const one of two) await register(one)
    return two
  }

  /** Waits until the service has stopped sending, then takes what arrived, oldest first. */
  async function arrived() {
    let before = -1
    while (before !== server.fetched.length) {
      before = server.fetched.length
      await new Promise((done) => setTimeout(done, 250))
    }
    return google.sent.splice(0)
  }

  /** The same as "who got which kind". */
  const got = async (...people) =>
    (await arrived()).map((m) => [people.findIndex((p) => p.fid === m.fid), m.data.kind]).sort()

  const stored = async () => (await server.db.prepare('SELECT token, account_id, kinds, seen_day FROM push_tokens ORDER BY token').all()).results

  return { ...server, google, address, register, phones, arrived, got, stored, ok }
}
