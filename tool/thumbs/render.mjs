// Renders assets/thumbs/<id>.webp. See README.md.
import fs from 'node:fs'
import path from 'node:path'
import { PAGES, assets, launch, open, openPage, plain } from './common.mjs'

const [clone, ...only] = process.argv.slice(2)
const { address, catalog, chosen, job, close } = await open(clone)
const jobs = catalog
  .map((e) => ({ key: e.id, file: `thumbs/${e.id}.webp`, ...job(e.id, { side: 320, quality: 0.82, ...chosen.thumbs[e.id] }) }))
  .filter((j) => !only.length || only.includes(j.key))
for (const key of only) if (!jobs.some((j) => j.key === key)) throw new Error('nothing to render for ' + key)

const failed = []
let done = 0
// A new browser for each batch keeps memory low.
for (let at = 0; at < jobs.length; at += 120) {
  const batch = jobs.slice(at, at + 120)
  const browser = await launch()
  await Promise.all(Array.from({ length: PAGES }, async () => {
    const page = await openPage(browser, address, 640)
    for (let next; (next = batch.shift()); ) {
      const { key, file, ...input } = next
      try {
        const picture = await page.evaluate((j) => window.render(j), input)
        fs.mkdirSync(path.dirname(path.join(assets, file)), { recursive: true })
        fs.writeFileSync(path.join(assets, file), Buffer.from(picture.url.split(',')[1], 'base64'))
        plain(path.join(assets, file))
        console.log(`${++done}/${jobs.length} ${key} frame ${picture.frame} angle ${picture.angle} ${picture.width}x${picture.height}`)
      } catch (error) {
        failed.push(key)
        console.error('FAILED', key, error.message)
      }
    }
  }))
  await browser.close()
}
close()
if (failed.length) {
  console.error('failed:', failed.join(' '))
  process.exitCode = 1
}
