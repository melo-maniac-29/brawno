// Renders assets/loops/<id>.webp: the whole clip as an endless, transparent animated WebP. See README.md.
// Finished files are skipped, so a stopped run can be started again. Delete a file to make it anew.
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { execFile } from 'node:child_process'
import { promisify } from 'node:util'
import { PAGES, assets, launch, open, openPage } from './common.mjs'

const run = promisify(execFile)
const IMG2WEBP = process.env.IMG2WEBP ?? 'img2webp'
const RATE = Number(process.env.RATE ?? 10)
const QUALITY = Number(process.env.QUALITY ?? 10)
const SIDE = 240

const [clone, ...only] = process.argv.slice(2)
const { address, catalog, chosen, job, close } = await open(clone)
const out = path.join(assets, 'loops')
fs.mkdirSync(out, { recursive: true })
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'loops-'))

for (const key of only) if (!catalog.some((e) => e.id === key)) throw new Error('unknown exercise ' + key)
const queue = catalog
  .map((e) => e.id)
  .filter((id) => (!only.length || only.includes(id)) && !fs.existsSync(path.join(out, `${id}.webp`)))
  .map((id) => job(id, { side: SIDE, quality: 1, ...chosen.thumbs[id] }))
const total = queue.length
console.log(total, 'to make')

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
