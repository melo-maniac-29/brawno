// Processor time of the finished service's heaviest requests, profiled in the local runtime:
// `node test/bench/service.mjs [runs]`, after service/check or a build. See README.md.
import { publish, start } from '../harness.mjs'
import { cases } from './plans.mjs'

const runs = Number(process.argv[2] ?? 60)
const port = 19230
const server = await start({ inspectorPort: port })
const person = await server.account({ name: 'Bench' })

const targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json()
const target = targets.find((t) => !/proxy|entry/i.test(t.id)) ?? targets[0]
const socket = new WebSocket(target.webSocketDebuggerUrl, { headers: { Origin: `http://127.0.0.1:${port}` } })
await new Promise((ok, fail) => ((socket.onopen = ok), (socket.onerror = () => fail(new Error('no inspector')))))
let next = 0
const waiting = new Map()
socket.onmessage = ({ data }) => {
  const message = JSON.parse(data)
  waiting.get(message.id)?.(message.result)
}
const send = (method, params) => new Promise((ok) => (waiting.set(++next, ok), socket.send(JSON.stringify({ id: next, method, params }))))
await send('Profiler.enable')
await send('Profiler.setSamplingInterval', { interval: 100 })

// Milliseconds the profile spent doing something.
async function profiled(work) {
  await send('Profiler.start')
  for (let i = 0; i < runs; i++) await work(i)
  const { profile } = await send('Profiler.stop')
  const idle = new Set(profile.nodes.filter((n) => ['(idle)', '(program)', '(root)'].includes(n.callFrame.functionName)).map((n) => n.id))
  return profile.samples.reduce((t, id, i) => t + (idle.has(id) ? 0 : profile.timeDeltas[i]), 0) / 1000 / runs
}

const largest = cases['max swaps']
const plan = JSON.parse(cases['largest shipped plan'])
const id = await publish(server, person, plan)
const big = 'b'.repeat(32)
await server.ok('PUT', `/v1/plans/${big}`, { token: person.token, raw: largest })
for (let i = 0; i < 25; i++) await publish(server, person, plan)
const token = person.token
// A new title each time, so that every run writes.
const change = (file, i) => ({ ...JSON.parse(file), title: `Changed ${i}` })

console.log('| request | profiled ms |\n|---|---|')
for (const [name, work] of Object.entries({
  'publish the largest shipped plan': (i) => server.ok('PUT', `/v1/plans/${id}`, { token, body: change(cases['largest shipped plan'], i) }),
  'publish a 256 KB plan': (i) => server.ok('PUT', `/v1/plans/${big}`, { token, raw: largest.replace('"Big"', `"B${i % 10}g"`) }),
  'open a 256 KB plan': () => server.ok('GET', `/v1/plans/${big}`),
  'a page of 20 plans': () => server.ok('GET', '/v1/plans'),
  'your own account': () => server.ok('GET', '/v1/me', { token }),
})) {
  console.log(`| ${name} | ${(await profiled(work)).toFixed(2)} |`)
}
// Without this the runtime outlives the script.
socket.close()
await server.mf.dispose()
process.exit(0)
