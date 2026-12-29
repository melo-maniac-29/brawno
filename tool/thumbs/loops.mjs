// Renders assets/loops/<id>.webp: the whole clip as an endless, transparent animated WebP. See README.md.
// With LARGE=1: assets/loops_large, bigger and smoother, for the exercises people meet first.
// Finished files are skipped, so a stopped run can be started again. Delete a file to make it anew.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { execFile } from 'node:child_process'
import { promisify } from 'node:util'
import { PAGES, assets, launch, open, openPage } from './common.mjs'

const run = promisify(execFile)
const IMG2WEBP = process.env.IMG2WEBP ?? 'img2webp'
const LARGE = process.env.LARGE === '1'
const RATE = Number(process.env.RATE ?? (LARGE ? 12 : 10))
const QUALITY = Number(process.env.QUALITY ?? 10)
const SIDE = LARGE ? 480 : 240

const [clone, ...only] = process.argv.slice(2)
const { address, catalog, chosen, job, close } = await open(clone)
const out = path.join(assets, LARGE ? 'loops_large' : 'loops')
fs.mkdirSync(out, { recursive: true })
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'loops-'))

for (const key of only) if (!catalog.some((e) => e.id === key)) throw new Error('unknown exercise ' + key)
const known = LARGE ? large() : catalog.map((e) => e.id)
const queue = known
  .filter((id) => (!only.length || only.includes(id)) && !fs.existsSync(path.join(out, `${id}.webp`)))
  .map((id) => job(id, { side: SIDE, quality: 1, ...chosen.thumbs[id] }))
const total = queue.length
console.log(total, 'to make')

/** The common exercises and those that open a routine of a ready plan. */
function large() {
  const read = (file) => JSON.parse(fs.readFileSync(path.join(assets, file)))
  // A routine opens with its workout: the warm-up and the stretch are around it.
  const opener = (r) => r.exercises.find((e) => !e.part).id
  const first = fs.readdirSync(path.join(assets, 'plans')).flatMap((f) => read(`plans/${f}`).routines.map(opener))
  return [...new Set([...read('common.json'), ...first])]
}

const failed = []
let done = 0
while (queue.length) {
  // A new browser for each batch keeps memory low.
  const batch = queue.splice(0, 60)
  const browser = await launch()
  await Promise.all(Array.from({ length: PAGES }, async () => {
    // The same size as for thumbnails, so that the angle chosen is the same.
    const page = await openPage(browser, address, 640)
    for (let next; (next = batch.shift()); ) {
      const { id } = next
      const folder = path.join(work, id)
      try {
        const started = Date.now()
        const { angle, pictures, delays } = await page.evaluate(([j, rate]) => window.loop(j, rate), [next, RATE])
        fs.mkdirSync(folder)
        const args = ['-loop', '0', '-mixed']
        pictures.forEach((url, i) => {
          const file = path.join(folder, `${String(i).padStart(4, '0')}.png`)
          fs.writeFileSync(file, Buffer.from(url.split(',')[1], 'base64'))
          args.push('-d', String(delays[i]), '-lossy', '-q', String(QUALITY), '-m', '4', file)
        })
        const finished = path.join(folder, 'loop.webp')
        await run(IMG2WEBP, [...args, '-o', finished])
        const size = fs.statSync(finished).size
        fs.copyFileSync(finished, path.join(out, `${id}.tmp`))
        fs.renameSync(path.join(out, `${id}.tmp`), path.join(out, `${id}.webp`))
        console.log(`${++done}/${total} ${id} angle ${angle} frames ${pictures.length} bytes ${size} ms ${Date.now() - started}`)
      } catch (error) {
        failed.push(id)
        console.error('FAILED', id, error.message.slice(0, 500))
      }
      fs.rmSync(folder, { recursive: true, force: true })
    }
  }))
  await browser.close()
}
close()
fs.rmSync(work, { recursive: true, force: true })
if (failed.length) {
  console.error('failed:', failed.join(' '))
  process.exitCode = 1
}
