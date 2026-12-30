// A test's own way in, around the built Worker, to what a test cannot do from outside: the emptying
// of the store of relation 7001 fails, that of 7002 takes its time, and a store is forgotten 1.5
// seconds after its relation ended, not an hour.
export const hooks = `
import * as built from './index.js'
export default built.default
export * from './index.js'
export class Coaching extends built.Coaching {
  constructor(state, env) {
    super(state, env)
    this.held = state
  }
  async fetch(request) {
    const ending = new URL(request.url).pathname === '/end'
    const n = ending && JSON.parse(request.headers.get('x-head')).n
    if (n === 7001) return new Response('made to fail by a test', { status: 500 })
    if (n === 7002) await new Promise((done) => setTimeout(done, 1500))
    const answer = await super.fetch(request)
    // Only where the end was taken: it set the alarm of an hour.
    if (ending && answer.ok && (await this.held.storage.getAlarm()) !== null) await this.held.storage.setAlarm(Date.now() + 1500)
    return answer
  }
}
`
