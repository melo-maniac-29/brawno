// Proves that every exercise has a sound loop: node tool/thumbs/check_loops.mjs
// Reads the WebP containers directly, so it needs nothing but Node.
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const assets = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../assets')
const catalog = JSON.parse(fs.readFileSync(path.join(assets, 'catalog.json')))

/** The chunks of a RIFF file or of part of one. */
function* chunks(bytes, from) {
  for (let at = from; at + 8 <= bytes.length; ) {
    const size = bytes.readUInt32LE(at + 4)
    if (at + 8 + size > bytes.length) throw new Error('cut off')
    yield [bytes.toString('latin1', at, at + 4), bytes.subarray(at + 8, at + 8 + size)]
    at += 8 + size + (size % 2)
  }
}

function read(file) {
  const bytes = fs.readFileSync(file)
  if (bytes.toString('latin1', 0, 4) !== 'RIFF' || bytes.toString('latin1', 8, 12) !== 'WEBP') throw new Error('not WebP')
  if (bytes.readUInt32LE(4) + 8 !== bytes.length) throw new Error('wrong length')
  const found = { bytes: bytes.length, frames: 0, ms: 0 }
  for (const [name, body] of chunks(bytes, 12)) {
    if (name === 'VP8X') {
      found.animated = Boolean(body[0] & 2)
      found.alpha = Boolean(body[0] & 16)
      found.width = 1 + body.readUIntLE(4, 3)
      found.height = 1 + body.readUIntLE(7, 3)
    } else if (name === 'ANIM') {
      found.loops = body.readUInt16LE(4)
      found.background = body.readUInt32LE(0)
    } else if (name === 'ANMF') {
      const x = 2 * body.readUIntLE(0, 3)
      const y = 2 * body.readUIntLE(3, 3)
      const width = 1 + body.readUIntLE(6, 3)
      const height = 1 + body.readUIntLE(9, 3)
      if (x + width > found.width || y + height > found.height) throw new Error('frame leaves the canvas')
      found.frames++
      found.ms += body.readUIntLE(12, 3)
    }
  }
  return found
}

const wrong = []
const all = []
const large = fs.readdirSync(path.join(assets, 'loops_large')).map((f) => [path.parse(f).name, 'loops_large', 480])
for (const [id, folder, side] of [...catalog.map((e) => [e.id, 'loops', 240]), ...large]) {
  try {
    const loop = read(path.join(assets, folder, `${id}.webp`))
    const problems = [
      !loop.animated && 'not animated',
      !loop.alpha && 'no transparency',
      loop.loops !== 0 && 'does not loop forever',
      // img2webp joins equal neighbours, so a still moment counts once and lasts longer.
      loop.frames <= 10 && `only ${loop.frames} frames`,
      Math.abs(Math.max(loop.width, loop.height) - side) > 2 && `size ${loop.width}x${loop.height}`,
    ].filter(Boolean)
    if (problems.length) wrong.push(`${id}: ${problems.join(', ')}`)
    all.push({ id, ...loop })
  } catch (error) {
    wrong.push(`${id}: ${error.message}`)
  }
}
const extra = fs.readdirSync(path.join(assets, 'loops')).filter((f) => !catalog.some((e) => `${e.id}.webp` === f))
wrong.push(...extra.map((f) => `unexpected file ${f}`))

const total = all.reduce((sum, l) => sum + l.bytes, 0)
const sorted = [...all].sort((a, b) => b.bytes - a.bytes)
const show = (l) => `${l.id} ${(l.bytes / 1000).toFixed(0)} KB, ${l.frames} frames, ${(l.ms / 1000).toFixed(1)} s`
console.log(`${all.length} of ${catalog.length + large.length} loops, total ${(total / 1e6).toFixed(1)} MB, average ${(total / all.length / 1000).toFixed(1)} KB`)
console.log('largest:', sorted.slice(0, 5).map(show).join('; '))
console.log('fewest frames:', [...all].sort((a, b) => a.frames - b.frames).slice(0, 5).map(show).join('; '))
if (wrong.length) {
  console.error(wrong.join('\n'))
  process.exitCode = 1
} else console.log('all sound: animated, endless, transparent, more than 10 frames')
