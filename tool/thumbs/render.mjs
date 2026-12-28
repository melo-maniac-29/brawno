// Renders assets/thumbs/<id>.webp and assets/hero/<group>.webp. See README.md.
import fs from 'node:fs'
import path from 'node:path'
import { PAGES, assets, launch, open, openPage } from './common.mjs'

const [clone, ...only] = process.argv.slice(2)
const { address, catalog, chosen, job, close } = await open(clone)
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
    const browser = await launch()
    await Promise.all(Array.from({ length: view === 640 ? PAGES : 1 }, async () => {
      const page = await openPage(browser, address, view)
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
close()
if (failed.length) {
  console.error('failed:', failed.join(' '))
  process.exitCode = 1
}
