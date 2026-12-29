// The plans the processor-time measurement uses: the biggest shipped one and the biggest the format allows.
import fs from 'node:fs'

const assets = new URL('../../../assets/', import.meta.url)
const MAX = 256 * 1024
const catalog = JSON.parse(fs.readFileSync(new URL('catalog.json', assets)))
const kinds = JSON.parse(fs.readFileSync(new URL('kinds.json', assets)))
const reps = catalog.map((e) => e.id).filter((id) => !['Duration', 'DistanceDuration'].includes(kinds[id]))
const bytes = (text) => Buffer.byteLength(text)

const shipped = () => {
  const dir = new URL('plans/', assets)
  return fs.readdirSync(dir).map((f) => fs.readFileSync(new URL(f, dir), 'utf8')).sort((a, b) => bytes(b) - bytes(a))[0]
}

const plan = (exercise, extra = {}) =>
  JSON.stringify({
    format: 1, title: 'Big', place: 'gym', days: 7, ...extra,
    routines: Array.from({ length: 14 }, (_, r) => ({ name: `Day ${r}`, exercises: Array.from({ length: 30 }, (_, e) => exercise(r * 30 + e)) })),
    week: [0, 1, 2, 3, 4, 5, 6],
  }).replace('"week":[0,1,2,3,4,5,6]', `"week":[0,1,2,3,4,5,6]`)

// A week has 7 days, so only 7 routines can have one: without `week`, all 14 are allowed.
const noWeek = (text) => text.replace(/,"week":\[[^\]]*\]/, '')

// Grows `n` until the file is as big as it may be.
const fill = (make, most) => {
  let low = 0
  let high = most
  while (low < high) {
    const middle = Math.ceil((low + high) / 2)
    if (bytes(make(middle)) <= MAX) low = middle
    else high = middle - 1
  }
  return make(low)
}

const set = { reps: [8, 12], rest: 90 }
const id = (n) => reps[n % reps.length]

export const cases = {
  'largest shipped plan': shipped(),
  // Every routine and exercise there can be, with as many sets written one by one as fit.
  'max sets, one by one': fill((n) => noWeek(plan((e) => ({ id: id(e), sets: Array(Math.max(1, Math.min(20, Math.ceil((n - e) / 420)))).fill(set) }))), 8400),
  // As many exercise ids to look up as fit: 420 exercises with up to 30 swaps each.
  'max swaps': fill((n) => noWeek(plan((e) => ({ id: id(e), swaps: Array.from({ length: Math.max(0, Math.min(30, Math.ceil((n - e) / 420))) }, (_, s) => id(e + s + 1)), sets: [set] }))), 12600),
  // Nearly all text: the longest notes, in letters of one byte.
  'max notes': fill((n) => noWeek(plan((e) => ({ id: id(e), notes: 'a'.repeat(Math.max(0, Math.min(500, Math.ceil((n - e * 500) )))), sets: [set] }))), 420 * 500),
  // Refused, but only after being read in full: far more sets than an exercise may have.
  'hostile: 25,000 sets': fill((n) => noWeek(plan((e) => ({ id: id(e), sets: e ? [set] : Array(n + 1).fill({ rest: 0 }) }))), 30000),
  // Refused for its unknown fields, each of which is noted.
  'hostile: unknown fields': fill((n) => noWeek(plan((e) => ({ id: id(e), sets: [set] }), Object.fromEntries(Array.from({ length: n }, (_, i) => [`x${i}`, 0])))), 40000),
}
