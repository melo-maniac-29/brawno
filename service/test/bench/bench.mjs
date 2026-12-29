// Estimates the processor time of checking a plan, on a running `wrangler dev`. Run by bench.sh.
// Local time is this computer's, not Cloudflare's: see README.md.
import { cases } from './plans.mjs'

const [port, inspector, runs = '50'] = process.argv.slice(2)
const url = (path) => `http://127.0.0.1:${port}${path}`
const post = async (path, body) => {
  const start = performance.now()
  const response = await fetch(url(path), { method: 'POST', body })
  const answer = await response.text()
  return { ms: performance.now() - start, status: response.status, answer }
}
const quantile = (list, q) => list.toSorted((a, b) => a - b)[Math.min(list.length - 1, Math.floor(q * list.length))]

// The inspector, for a processor profile of the Worker itself.
async function profiler() {
  const [target] = await (await fetch(`http://127.0.0.1:${inspector}/json`)).json()
  // The inspector refuses a connection without an Origin it trusts.
  const socket = new WebSocket(target.webSocketDebuggerUrl, { headers: { Origin: `http://127.0.0.1:${inspector}` } })
  await new Promise((ok, fail) => ((socket.onopen = ok), (socket.onerror = fail)))
  let next = 0
  const waiting = new Map()
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data)
    waiting.get(message.id)?.(message.result)
  }
  const send = (method, params) => new Promise((ok) => (waiting.set(++next, ok), socket.send(JSON.stringify({ id: next, method, params }))))
  await send('Profiler.enable')
  await send('Profiler.setSamplingInterval', { interval: 100 })
  return { send, close: () => socket.close() }
}

// Milliseconds the profile spent doing something.
function busy({ nodes, samples, timeDeltas }) {
  const idle = new Set(nodes.filter((n) => ['(idle)', '(program)', '(root)'].includes(n.callFrame.functionName)).map((n) => n.id))
  return samples.reduce((total, node, i) => total + (idle.has(node) ? 0 : timeDeltas[i]), 0) / 1000
}

const first = await post('/check', cases['max sets, one by one'])
console.log(`first request after start (max sets): ${first.ms.toFixed(1)} ms wall, status ${first.status}`)

const profile = inspector ? await profiler().catch((e) => console.log(`no profile: ${e.message}`)) : null
console.log('| plan | KB | answer | wall ms median | p95 | reading the body only | checking (difference) | profiled ms per request |')
console.log('|---|---|---|---|---|---|---|---|')
for (const [name, body] of Object.entries(cases)) {
  const read = []
  const check = []
  let last
  for (let i = 0; i < Number(runs); i++) {
    read.push((await post('/read', body)).ms)
    last = await post('/check', body)
    check.push(last.ms)
  }
  let cpu = '-'
  if (profile) {
    await profile.send('Profiler.start')
    for (let i = 0; i < Number(runs); i++) await post('/check', body)
    cpu = (busy((await profile.send('Profiler.stop')).profile) / Number(runs)).toFixed(2)
  }
  const [a, b] = [quantile(read, 0.5), quantile(check, 0.5)]
  console.log(`| ${name} | ${(Buffer.byteLength(body) / 1024).toFixed(1)} | ${last.status} ${last.status === 200 ? '' : last.answer.slice(0, 60)} | ${b.toFixed(2)} | ${quantile(check, 0.95).toFixed(2)} | ${a.toFixed(2)} | ${(b - a).toFixed(2)} | ${cpu} |`)
}
// The inspector connection does not end by itself.
process.exit(0)
