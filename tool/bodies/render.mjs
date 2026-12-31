// Renders assets/body. See README.md.
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import http from 'node:http'
import { createRequire } from 'node:module'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const clone = process.argv[2]
if (!clone) throw new Error('give the path of the upstream clone')
const here = path.dirname(fileURLToPath(import.meta.url))
// The tools of tool/thumbs.
const tools = createRequire(path.join(here, '../thumbs/package.json'))
const { build } = tools('esbuild')
const { chromium } = tools('playwright-core')
const out = path.resolve(here, '../../assets/body')
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'

const data = fs.mkdtempSync(path.join(os.tmpdir(), 'bodies-'))
execFileSync(process.env.PYTHON ?? 'python3', ['-B', path.join(here, 'areas.py'), path.resolve(clone), data], { stdio: 'inherit' })
const bundle = (await build({
  entryPoints: [path.join(here, 'page.ts')],
  bundle: true,
  write: false,
  format: 'iife',
  nodePaths: [path.join(here, '../thumbs/node_modules')],
})).outputFiles[0].text
const server = http.createServer((request, reply) => {
  if (request.url === '/') return reply.setHeader('content-type', 'text/html').end('<!doctype html><canvas></canvas><script src="/out.js"></script>')
  if (request.url === '/out.js') return reply.setHeader('content-type', 'text/javascript').end(bundle)
  const sex = /^\/(male|female)\.json$/.exec(request.url)?.[1]
  if (!sex) return reply.writeHead(404).end()
  reply.end(fs.readFileSync(path.join(data, `${sex}.json`)))
})
await new Promise((done) => server.listen(0, '127.0.0.1', done))
const browser = await chromium.launch({ executablePath: CHROME, args: ['--use-angle=metal', '--enable-gpu'] })
const page = await browser.newPage()
page.on('pageerror', (e) => console.error('page error:', e.message))
await page.goto(`http://127.0.0.1:${server.address().port}/`)
await page.waitForFunction(() => document.title === 'ready')
fs.rmSync(out, { recursive: true, force: true })
fs.mkdirSync(out, { recursive: true })
let bytes = 0
for (const sex of ['male', 'female']) {
  for (const view of ['front', 'back']) {
    const made = await page.evaluate(([sex, back]) => window.bodies(sex, back), [sex, view === 'back'])
    for (const [name, url] of Object.entries(made)) {
      const file = Buffer.from(url.split(',')[1], 'base64')
      bytes += file.length
      const to = path.join(out, `${sex}-${view}-${name}.webp`)
      fs.writeFileSync(to, file)
      execFileSync('webpmux', ['-strip', 'icc', to, '-o', to], { stdio: 'ignore' })
    }
  }
}
console.log(fs.readdirSync(out).length, 'pictures,', Math.round(bytes / 1024), 'KB')
await browser.close()
server.close()
fs.rmSync(data, { recursive: true, force: true })
