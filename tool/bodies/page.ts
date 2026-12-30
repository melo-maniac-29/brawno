// Runs in the browser: the standing body from the front or the back, grey, and one layer for each muscle that
// holds the body painted red where the muscle is and nothing elsewhere. The app lays the layers over the grey one.
import * as THREE from 'three'

const W = 420
const H = 860
const canvas = document.querySelector('canvas')!
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true, preserveDrawingBuffer: true })
renderer.setSize(W, H, false)
const bodies: any = {}

/** Takes the bumps out of the chest: these pictures are shared. */
function calm(body: any, sex: string) {
  const P = body.p
  const T = body.t
  const n = P.length / 3
  const height = sex === 'female' ? 1.71 : 1.82
  const area = new Float32Array(n)
  const front = new Float32Array(n)
  const at = (i: number) => new THREE.Vector3(P[3 * i], P[3 * i + 1], P[3 * i + 2])
  for (let i = 0; i < T.length; i += 3) {
    const a = at(T[i])
    const normal = at(T[i + 1]).sub(a).cross(at(T[i + 2]).sub(a))
    for (let j = 0; j < 3; j++) {
      area[T[i + j]] += normal.length() / 6
      front[T[i + j]] += normal.z / 6
    }
  }
  const chest: number[] = []
  for (let i = 0; i < n; i++) {
    const y = P[3 * i + 1]
    if (y > height * 0.66 && y < height * 0.85 && Math.abs(P[3 * i]) < height * 0.115 && front[i] > 0) chest.push(i)
  }
  const sigma = sex === 'female' ? 0.017 : 0.01
  const step = (a: number, b: number, x: number) => {
    const t = Math.min(1, Math.max(0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)
  }
  for (let pass = 0; pass < 2; pass++) {
    const z = chest.map((i) => {
      let sum = 0
      let weight = 0
      for (const j of chest) {
        const d = (P[3 * i] - P[3 * j]) ** 2 + (P[3 * i + 1] - P[3 * j + 1]) ** 2
        if (d < 0.005 && Math.abs(P[3 * i + 2] - P[3 * j + 2]) < 0.035) {
          const q = area[j] * Math.exp(-d / (2 * sigma * sigma))
          sum += q * P[3 * j + 2]
          weight += q
        }
      }
      return sum / weight
    })
    chest.forEach((i, m) => {
      const y = P[3 * i + 1] / height
      const x = Math.abs(P[3 * i]) / height
      const share = step(0.66, 0.69, y) * step(0.85, 0.8, y) * step(0.105, 0.075, x) * 0.85
      P[3 * i + 2] += (z[m] - P[3 * i + 2]) * share
    })
  }
}

/** How much each point belongs to a muscle, softened at the edges. */
function weights(body: any, triangles: number[]) {
  const T = body.t
  const n = body.p.length / 3
  const level = new Float32Array(T.length / 3)
  for (const t of triangles) level[t] = 1
  const value = new Float32Array(n)
  const count = new Float32Array(n)
  for (let i = 0; i < T.length; i++) {
    value[T[i]] += level[(i / 3) | 0]
    count[T[i]]++
  }
  for (let i = 0; i < n; i++) value[i] /= count[i] || 1
  const next = new Float32Array(n)
  for (let pass = 0; pass < 6; pass++) {
    next.fill(0)
    for (let i = 0; i < T.length; i += 3) {
      const mean = (value[T[i]] + value[T[i + 1]] + value[T[i + 2]]) / 3
      for (let j = 0; j < 3; j++) next[T[i + j]] += mean
    }
    for (let i = 0; i < n; i++) value[i] = next[i] / (count[i] || 1)
  }
  return value
}

/** One picture: lit in a colour, or flat in a shade for each point. */
function draw(body: any, sex: string, back: boolean, material: THREE.Material, shades: Float32Array | null, lit: boolean) {
  const geometry = new THREE.BufferGeometry()
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(body.p, 3))
  geometry.setIndex(body.t)
  geometry.computeVertexNormals()
  if (shades) {
    const colors = new Float32Array(shades.length * 3)
    shades.forEach((v, i) => colors.set([v, v, v], 3 * i))
    geometry.setAttribute('color', new THREE.BufferAttribute(colors, 3))
  }
  const scene = new THREE.Scene()
  scene.add(new THREE.Mesh(geometry, material))
  const height = sex === 'female' ? 1.71 : 1.82
  const camera = new THREE.PerspectiveCamera(12, W / H, 0.1, 40)
  const far = (height * 0.52) / Math.tan((6 * Math.PI) / 180)
  const side = back ? -1 : 1
  camera.position.set(far * 0.16 * side, height * 0.52, far * side)
  camera.lookAt(0, height * 0.5, 0)
  if (lit) {
    scene.add(new THREE.HemisphereLight(0xffffff, 0x50565c, 0.95))
    const key = new THREE.DirectionalLight(0xffffff, 2.6)
    key.position.set(-2.2 * side, 2.6, 1.7 * side)
    const rim = new THREE.DirectionalLight(0xffffff, 2.2)
    rim.position.set(2.6 * side, 1.6, -1.6 * side)
    scene.add(key, rim)
  }
  renderer.render(scene, camera)
  const flat = new OffscreenCanvas(W, H)
  const context = flat.getContext('2d')!
  context.drawImage(canvas, 0, 0)
  geometry.dispose()
  return context.getImageData(0, 0, W, H)
}

function webp(image: ImageData) {
  const out = document.createElement('canvas')
  out.width = W
  out.height = H
  out.getContext('2d')!.putImageData(image, 0, 0)
  return out.toDataURL('image/webp', 0.84)
}

/** The grey body and its layers, by name. */
;(window as any).bodies = async (sex: string, back: boolean) => {
  let body = bodies[sex]
  if (!body) {
    body = bodies[sex] = await (await fetch(`/${sex}.json`)).json()
    calm(body, sex)
  }
  const skin = (color: string) => new THREE.MeshStandardMaterial({ color, roughness: 0.62 })
  const made: Record<string, string> = { base: webp(draw(body, sex, back, skin('#aab2ba'), null, true)) }
  const red = draw(body, sex, back, skin('#ee2f33'), null, true)
  for (const [muscle, triangles] of Object.entries(body.a)) {
    const flat = new THREE.MeshBasicMaterial({ vertexColors: true })
    const mask = draw(body, sex, back, flat, weights(body, triangles as number[]), false)
    const layer = new ImageData(new Uint8ClampedArray(red.data), W, H)
    for (let i = 0; i < layer.data.length; i += 4) {
      // The shade comes out of the renderer in screen values; back to the share of the muscle.
      const t = (mask.data[i] / 255) ** 2.2
      const share = t * t * (3 - 2 * t)
      layer.data[i + 3] = Math.round(layer.data[i + 3] * share)
      if (layer.data[i + 3] === 0) layer.data.fill(0, i, i + 3)
    }
    // Every muscle has a layer from both sides, an empty one where it does not show: the app need not know which.
    made[muscle.toLowerCase().replaceAll(' ', '-')] = webp(layer)
  }
  return made
}
document.title = 'ready'
