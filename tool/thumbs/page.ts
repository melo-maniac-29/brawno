// Runs in the browser. `player` is the upstream web player, resolved by render.mjs.
import * as THREE from 'three'
import { ExercisePlayer } from 'player'

interface Job {
  id: string
  /** Share of each muscle, in catalogue order. */
  muscles: number[]
  /** Place in the movement, 0 to 1, or null to choose. */
  frame: number | null
  /** Degrees to turn the camera from the clip's own view, or null to choose. */
  angle: number | null
  /** The main muscle is on the back of the body, so views from behind are tried too. */
  behind: boolean
  /** Frame the figure and equipment. Without it, the clip's own framing is kept. */
  fit: boolean
  /** Longest side of the result in pixels. */
  side: number
  quality: number
}

/** Camera turns to try, each with how much it is preferred: the clip's own view wins unless another shows clearly more muscle. */
const FRONT: [number, number][] = [[0, 1], [45, 0.6], [-45, 0.6], [90, 0.4], [-90, 0.4]]
const BACK: [number, number][] = [[0, 1], [45, 0.7], [-45, 0.7], [90, 0.75], [-90, 0.65], [135, 0.65], [-135, 0.65], [180, 0.4]]

const canvas = document.querySelector('canvas')!
const player = new ExercisePlayer(canvas, { data: '/data', background: null })
const P = player as any
const lights = P.scene.children.filter((c: any) => c.isLight)
// Studio light.
lights[0].intensity = 0.75
lights[1].intensity = 3.1
lights[1].position.set(-4, 4, 1.5)
lights[2].intensity = 2.6
lights[2].position.set(3.5, 3, -3)
lights[3].intensity = 0.35
const lightHomes = lights.map((l: any) => l.position.clone())

let home: THREE.Vector3

function turn(degrees: number) {
  const radians = (degrees * Math.PI) / 180
  const target = P.controls.target
  P.camera.position.copy(target).add(home.clone().applyAxisAngle(P.camera.up, radians))
  P.camera.lookAt(target)
  lights.forEach((l: any, i: number) => i && l.position.copy(lightHomes[i]).applyAxisAngle(P.camera.up, radians))
}

type Box = [left: number, right: number, bottom: number, top: number]
const NOTHING: Box = [Infinity, -Infinity, Infinity, -Infinity]

/** Widens `box` to hold everything solid in the current pose, as the camera sees it. */
function measure([left, right, bottom, top]: Box): Box {
  const camera = P.camera as THREE.PerspectiveCamera
  camera.clearViewOffset()
  camera.updateMatrixWorld()
  P.scene.updateMatrixWorld(true)
  const point = new THREE.Vector3()
  P.loaded.group.traverse((mesh: any) => {
    // Floor shadows and water are see-through and do not count.
    if (!mesh.isMesh || !mesh.visible) return
    const material = [mesh.material].flat()[0]
    if (material.isMeshBasicMaterial || material.transparent) return
    const position = mesh.geometry.getAttribute('position')
    for (let i = 0; i < position.count; i++) {
      point.fromBufferAttribute(position, i).applyMatrix4(mesh.matrixWorld).project(camera)
      left = Math.min(left, point.x)
      right = Math.max(right, point.x)
      bottom = Math.min(bottom, point.y)
      top = Math.max(top, point.y)
    }
  })
  return [left, right, bottom, top]
}

/** Zooms so that the box fills the square picture. */
function zoom([left, right, bottom, top]: Box) {
  const s = canvas.width
  const side = (Math.max(right - left, top - bottom) / 2) * s * 1.03
  const x = ((left + right) / 4 + 0.5) * s
  const y = (0.5 - (bottom + top) / 4) * s
  P.camera.setViewOffset(s, s, x - side / 2, y - side / 2, side, side)
}

const fit = () => zoom(measure(NOTHING))

function snapshot(size: number) {
  P.renderer.render(P.scene, P.camera)
  const copy = document.createElement('canvas')
  copy.width = copy.height = size
  const g = copy.getContext('2d', { willReadFrequently: true })!
  g.imageSmoothingQuality = 'high'
  g.drawImage(canvas, 0, 0, size, size)
  return { copy, pixels: g.getImageData(0, 0, size, size).data }
}

/** Mid-clip is usually the far end of the movement. When it is not (alternating sides), take the frame that is. */
function farFrame() {
  const skin = P.loaded.skin
  const pose = (at: number) => {
    player.seek(Math.round(player.frames * at) % player.frames)
    return Float32Array.from(skin.points as ArrayLike<number>)
  }
  const start = pose(0)
  const moved = [1, 2, 3, 4, 5, 6, 7].map((k) => {
    const now = pose(k / 8)
    let sum = 0
    for (let i = 0; i < now.length; i += 3) sum += Math.hypot(now[i] - start[i], now[i + 1] - start[i + 1], now[i + 2] - start[i + 2])
    return { at: k / 8, sum }
  })
  const most = moved.reduce((a, b) => (b.sum > a.sum ? b : a))
  return moved[3].sum >= 0.6 * most.sum ? 0.5 : most.at
}

/** Lying, or close to it: wider on the floor than it is tall. Turning round such a figure shows head or feet end on. */
function lying() {
  const points = P.loaded.skin.points as ArrayLike<number>
  const low = [Infinity, Infinity, Infinity]
  const high = [-Infinity, -Infinity, -Infinity]
  for (let i = 0; i < points.length; i++) {
    low[i % 3] = Math.min(low[i % 3], points[i])
    high[i % 3] = Math.max(high[i % 3], points[i])
  }
  const [x, y, z] = high.map((v, i) => v - low[i])
  return y < 0.9 * Math.hypot(x, z)
}

/** How much painted muscle can be seen. */
function redness(pixels: Uint8ClampedArray) {
  let sum = 0
  for (let i = 0; i < pixels.length; i += 4) {
    if (pixels[i + 3] > 200) sum += Math.max(0, pixels[i] - pixels[i + 1] - 25)
  }
  return sum
}

/** Pool lane ropes would shrink the swimmer to a speck. Posing shows them again, so call this after every seek. */
function hideRopes() {
  if (!P.loaded.skin.clip.header.water) return
  P.loaded.group.traverse((o: any) => {
    if (/Cylinder|Sphere/.test(o.geometry?.type ?? '')) o.visible = false
  })
}

/** Loads the clip, poses it at the thumbnail's frame and turns to the thumbnail's angle. */
async function setup(job: Job) {
  P.camera.clearViewOffset()
  if (!(await player.load(job.id, 'male', job.muscles))) throw new Error('load was stopped')
  player.pause()
  const frame = job.frame ?? farFrame()
  player.seek(Math.round(player.frames * frame) % player.frames)
  home = P.camera.position.clone().sub(P.controls.target)

  hideRopes()

  let angle = job.angle ?? (lying() ? 0 : null)
  if (angle === null) {
    // Judge by the main muscles only.
    const most = Math.max(...job.muscles)
    const all = P.opacity
    P.opacity = job.muscles.map((share) => (share >= 0.85 * most ? 0.8 : 0))
    P.repaint()
    let best = -1
    for (const [degrees, weight] of job.behind ? BACK : FRONT) {
      turn(degrees)
      fit()
      const score = weight * redness(snapshot(200).pixels)
      if (score > best) [best, angle] = [score, degrees]
    }
    P.opacity = all
    P.repaint()
  }
  turn(angle!)
  return { frame, angle: angle! }
}

/** The box round every solid-enough pixel of the current picture, added to `box`. */
function cover([left, top, right, bottom]: number[]) {
  const size = canvas.width
  const { copy, pixels } = snapshot(size)
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      if (pixels[(y * size + x) * 4 + 3] <= 90) continue
      left = Math.min(left, x)
      right = Math.max(right, x)
      top = Math.min(top, y)
      bottom = Math.max(bottom, y)
    }
  }
  return { copy, box: [left, top, right, bottom] }
}

/** Cuts the box out of a picture and scales its longest side down to `side`. */
function cut(copy: HTMLCanvasElement, [left, top, right, bottom]: number[], side: number) {
  if (right < 0) throw new Error('blank picture')
  const w = right - left + 1
  const h = bottom - top + 1
  const k = Math.min(1, side / Math.max(w, h))
  const out = document.createElement('canvas')
  out.width = Math.round(w * k)
  out.height = Math.round(h * k)
  const g = out.getContext('2d')!
  g.imageSmoothingQuality = 'high'
  g.drawImage(copy, left, top, w, h, 0, 0, out.width, out.height)
  return out
}

const EMPTY = [Infinity, Infinity, -1, -1]

async function render(job: Job) {
  const { frame, angle } = await setup(job)
  if (job.fit) fit()
  else P.camera.clearViewOffset()

  // Cut away the empty border, keeping soft floor shadows inside it.
  const { copy, box } = cover(EMPTY)
  const out = cut(copy, box, job.side)
  return { angle, frame, width: out.width, height: out.height, url: out.toDataURL('image/webp', job.quality) }
}

/**
 * Animated WebP keeps transparency losslessly in every frame, and it is half the file.
 * Five levels keep edges smooth enough and halve that part; the faintest floor haze goes.
 */
function coarsen(picture: HTMLCanvasElement) {
  const g = picture.getContext('2d')!
  const image = g.getImageData(0, 0, picture.width, picture.height)
  const d = image.data
  for (let i = 0; i < d.length; i += 4) {
    d[i + 3] = d[i + 3] < 32 ? 0 : d[i + 3] > 247 ? 255 : Math.round((Math.round((d[i + 3] * 4) / 255) * 255) / 4)
    if (!d[i + 3]) d[i] = d[i + 1] = d[i + 2] = 0
  }
  g.putImageData(image, 0, 0)
  return picture
}

/** The whole clip as PNG frames with one shared box, at about `rate` frames a second. */
async function loop(job: Job, rate: number) {
  const { angle } = await setup(job)
  const frames: number = player.frames
  const seconds = frames / player.fps
  // Very short clips keep at least 12 frames. The last one is one step before the first comes round again.
  const count = Math.max(Math.round(seconds * rate), Math.min(frames, 12))
  const pose = (i: number) => {
    player.seek(Math.round((i * frames) / count) % frames)
    hideRopes()
  }

  let seen = NOTHING
  for (let i = 0; i < count; i++) {
    pose(i)
    seen = measure(seen)
  }
  zoom(seen)
  let box = EMPTY
  for (let i = 0; i < count; i++) {
    pose(i)
    box = cover(box).box
  }
  const pictures: string[] = []
  for (let i = 0; i < count; i++) {
    pose(i)
    pictures.push(coarsen(cut(snapshot(canvas.width).copy, box, job.side)).toDataURL('image/png'))
  }
  // Whole milliseconds that add up to the clip's real length.
  const delays = pictures.map((_, i) => Math.round(((i + 1) * seconds * 1000) / count) - Math.round((i * seconds * 1000) / count))
  return { angle, pictures, delays }
}

;(window as any).render = render
;(window as any).loop = loop
document.title = 'ready'
