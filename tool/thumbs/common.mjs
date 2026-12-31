// What render.mjs and loops.mjs share: the pinned upstream clone, the page server and the choices per exercise.
import { build } from 'esbuild'
import { chromium } from 'playwright-core'
import fs from 'node:fs'
import http from 'node:http'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { execFileSync } from 'node:child_process'

const COMMIT = 'bb23e63eb1ffb52d192842584e12abadb783ffe4'
export const PAGES = Number(process.env.PAGES ?? 4)
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
const here = path.dirname(fileURLToPath(import.meta.url))
const assets = path.resolve(here, '../../assets')

export { assets }
// Chrome adds the sRGB profile, which a phone assumes anyway: 464 bytes in every picture.
export const plain = (file) => execFileSync('webpmux', ['-strip', 'icc', file, '-o', file], { stdio: 'ignore' })
export const launch = () => chromium.launch({ executablePath: CHROME, args: ['--use-angle=metal', '--enable-gpu'] })

/** Serves the page and the clone's data, and describes how every picture is to be made. */
export async function open(clone) {
  if (!clone) throw new Error('give the path of the upstream clone')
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

  return { address, catalog, chosen, job, close: () => server.close() }
}

export async function openPage(browser, address, view) {
  const page = await browser.newPage({ viewport: { width: view, height: view }, deviceScaleFactor: 1 })
  page.on('pageerror', (e) => console.error('page error:', e.message))
  await page.goto(address)
  await page.waitForFunction(() => document.title === 'ready')
  return page
}
