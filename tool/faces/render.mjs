// Renders assets/face. See README.md.
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import http from 'node:http'
import { createRequire } from 'node:module'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const COMMIT = 'bb23e63eb1ffb52d192842584e12abadb783ffe4'
const clone = process.argv[2]
if (!clone) throw new Error('give the path of the upstream clone')
const head = execFileSync('git', ['-C', clone, 'rev-parse', 'HEAD']).toString().trim()
if (head !== COMMIT) throw new Error(`clone is at ${head}, not ${COMMIT}`)

const here = path.dirname(fileURLToPath(import.meta.url))
// The tools of tool/thumbs, or those of the folder TOOLS points at.
const modules = process.env.TOOLS ?? path.join(here, '../thumbs/node_modules')
const tools = createRequire(path.join(modules, 'x'))
const { build } = tools('esbuild')
const { chromium } = tools('playwright-core')
const out = process.env.OUT ?? path.resolve(here, '../../assets/face')
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
const data = path.resolve(clone, 'data')
const player = path.resolve(clone, 'web/src/player')

const bundle = (await build({
  entryPoints: [path.join(here, 'page.ts')],
  bundle: true,
  write: false,
  format: 'iife',
  alias: { player: path.join(player, 'index.ts'), 'player-asset': path.join(player, 'asset.ts') },
  nodePaths: [modules],
})).outputFiles[0].text

const server = http.createServer((request, reply) => {
  if (request.url === '/') return reply.setHeader('content-type', 'text/html').end('<!doctype html><canvas></canvas><script src="/out.js"></script>')
  if (request.url === '/out.js') return reply.setHeader('content-type', 'text/javascript').end(bundle)
  const file = path.join(data, request.url.replace(/^\/data\//, ''))
  if (!request.url.startsWith('/data/') || !file.startsWith(data + path.sep) || !fs.existsSync(file)) return reply.writeHead(404).end()
  reply.end(fs.readFileSync(file))
})
await new Promise((done) => server.listen(0, '127.0.0.1', done))
const browser = await chromium.launch({ executablePath: CHROME, args: ['--use-angle=metal', '--enable-gpu'] })
try {
  const page = await browser.newPage()
  page.on('pageerror', (e) => console.error('page error:', e.message))
  await page.goto(`http://127.0.0.1:${server.address().port}/`)
  await page.waitForFunction(() => document.title === 'ready')
  fs.rmSync(out, { recursive: true, force: true })
  fs.mkdirSync(out, { recursive: true })
  let bytes = 0
  // "a" is the narrow shape, "b" the broad one.
  for (const [sex, shape] of [['female', 'a'], ['male', 'b']]) {
    const made = await page.evaluate((s) => window.parts(s), sex)
    for (const [name, url] of Object.entries(made)) {
      const file = Buffer.from(url.split(',')[1], 'base64')
      bytes += file.length
      const to = path.join(out, `${shape}-${name}.webp`)
      fs.writeFileSync(to, file)
      execFileSync('webpmux', ['-strip', 'icc', to, '-o', to], { stdio: 'ignore' })
    }
  }
  console.log(fs.readdirSync(out).length, 'pictures,', Math.round(bytes / 1024), 'KB')
} finally {
  await browser.close()
  server.close()
}
