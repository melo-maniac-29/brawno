// Renders assets/thumbs/<id>.webp and assets/hero/<group>.webp. See README.md.
import { build } from 'esbuild'
import { chromium } from 'playwright-core'
import fs from 'node:fs'
import http from 'node:http'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { execFileSync } from 'node:child_process'

const COMMIT = 'bb23e63eb1ffb52d192842584e12abadb783ffe4'
const PAGES = Number(process.env.PAGES ?? 4)
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
const here = path.dirname(fileURLToPath(import.meta.url))
const assets = path.resolve(here, '../../assets')

const [clone, ...only] = process.argv.slice(2)
if (!clone) throw new Error('usage: node render.mjs <upstream-clone> [exercise id or hero:<group> ...]')
const head = execFileSync('git', ['-C', clone, 'rev-parse', 'HEAD']).toString().trim()
if (head !== COMMIT) throw new Error(`clone is at ${head}, not ${COMMIT}`)
const data = path.resolve(clone, 'data')

const bundle = (await build({
  entryPoints: [path.join(here, 'page.ts')],
  bundle: true,
  write: false,
  format: 'iife',
  alias: { player: path.resolve(clone, 'web/src/player/index.ts') },
  nodePaths: [path.join(here, 'node_modules')],
})).outputFiles[0].text

const html = '<!doctype html><title>wait</title><style>html,body{margin:0;background:transparent}canvas{width:100vw;height:100vh;display:block}</style><canvas></canvas><script src="/out.js"></script>'
const server = http.createServer((request, reply) => {
  const url = request.url.split('?')[0]
  if (url === '/') return reply.setHeader('content-type', 'text/html').end(html)
  if (url === '/out.js') return reply.setHeader('content-type', 'text/javascript').end(bundle)
  const file = path.join(data, url.replace(/^\/data\//, ''))
  if (!url.startsWith('/data/') || !file.startsWith(data + path.sep) || !fs.existsSync(file)) return reply.writeHead(404).end()
  reply.end(fs.readFileSync(file))
})
await new Promise((done) => server.listen(0, '127.0.0.1', done))
const address = `http://127.0.0.1:${server.address().port}/`

const catalog = JSON.parse(fs.readFileSync(path.join(data, 'catalog.json')))
const byId = new Map(catalog.map((e) => [e.id, e]))
const chosen = JSON.parse(fs.readFileSync(path.join(here, 'views.json')))
const BEHIND = /^(Lats|Upper Back|Lower Back|Traps|Glutes|Hamstrings|Calves|Triceps|Rear Delts?)$/
const job = (id, extra) => {
  const exercise = byId.get(id)
  if (!exercise) throw new Error('unknown exercise ' + id)
  const main = exercise.muscles.reduce((a, m) => (m.share > a.share ? m : a))
  return { id, muscles: exercise.muscles.map((m) => m.share), behind: BEHIND.test(main.name), frame: null, angle: null, fit: true, ...extra }
}
const jobs = [
  ...catalog.map((e) => ({ key: e.id, file: `thumbs/${e.id}.webp`, view: 640, ...job(e.id, { side: 320, quality: 0.82, ...chosen.thumbs[e.id] }) })),
  ...Object.entries(chosen.hero).map(([group, { id, ...extra }]) => ({ key: `hero:${group}`, file: `hero/${group}.webp`, view: 1600, ...job(id, { side: 1200, quality: 0.86, ...extra }) })),
].filter((j) => !only.length || only.includes(j.key))
for (const key of only) if (!jobs.some((j) => j.key === key)) throw new Error('nothing to render for ' + key)

const failed = []
let done = 0
for (const view of [640, 1600]) {
  const queue = jobs.filter((j) => j.view === view)
  if (!queue.length) continue
  // A new browser for each batch keeps memory low.
  while (queue.length) {
    const batch = queue.splice(0, 120)
    const browser = await chromium.launch({ executablePath: CHROME, args: ['--use-angle=metal', '--enable-gpu'] })
    await Promise.all(Array.from({ length: view === 640 ? PAGES : 1 }, async () => {
      const page = await browser.newPage({ viewport: { width: view, height: view }, deviceScaleFactor: 1 })
      page.on('pageerror', (e) => console.error('page error:', e.message))
      await page.goto(address)
      await page.waitForFunction(() => document.title === 'ready')
      for (let next; (next = batch.shift()); ) {
        const { key, file, view: _, ...input } = next
        try {
          const picture = await page.evaluate((j) => window.render(j), input)
          fs.mkdirSync(path.dirname(path.join(assets, file)), { recursive: true })
          fs.writeFileSync(path.join(assets, file), Buffer.from(picture.url.split(',')[1], 'base64'))
          console.log(`${++done}/${jobs.length} ${key} frame ${picture.frame} angle ${picture.angle} ${picture.width}x${picture.height}`)
        } catch (error) {
          failed.push(key)
          console.error('FAILED', key, error.message)
        }
      }
    }))
    await browser.close()
  }
}
server.close()
if (failed.length) {
  console.error('failed:', failed.join(' '))
  process.exitCode = 1
}
