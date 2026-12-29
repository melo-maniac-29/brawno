// The real Worker on a port of this computer, for the app's story test
// (test/online/story_test.dart). Only Google is stood in for: a line `token <sub> <nonce>` on the
// input is answered with a line holding an ID token. It ends when the input does.
import readline from 'node:readline'
import { idToken, start } from './harness.mjs'

const server = await start()
const url = await server.mf.ready
console.log(JSON.stringify({ url: `http://127.0.0.1:${url.port}`, data: server.persist }))
for await (const line of readline.createInterface({ input: process.stdin })) {
  const [word, sub, nonce] = line.split(' ')
  if (word === 'token') console.log(idToken(sub, { nonce }))
}
await server.mf.dispose()
process.exit(0)
