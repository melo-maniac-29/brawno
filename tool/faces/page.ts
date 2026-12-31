// Runs in the browser: every part of the avatar, alone and in grey with the rest of the head cut out of it, then in
// two flat tones. The app gives each part its colour and lays them on each other (lib/ui/face.dart).
import * as THREE from 'three'
import { readClip, Skin } from 'player'
import { Asset } from 'player-asset'
import { Head, aid, beard, cover, glasses, hair } from './parts'

// The parts are lit on a square of this many pixels, and the app's square is cut out of it.
const SIZE = 384
const CUT = { x: 46, y: 14, size: 302 }
const YAW = 24

const canvas = document.querySelector('canvas')!
const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true, preserveDrawingBuffer: true })
renderer.shadowMap.enabled = true
renderer.shadowMap.type = THREE.PCFSoftShadowMap
renderer.setSize(SIZE, SIZE, false)

const get = async (url: string) => (await fetch(url)).arrayBuffer()

/** The head of the standing figure, at the start of the squat. */
async function head(sex: string) {
  const clip = readClip(await get(`/data/clips/bodyweight-squat-${sex}.bin`))
  const rig = `/data/rigs/${clip.header.rig}`
  const skin = new Skin(clip, new Asset(await (await fetch(`${rig}.json`)).json(), await get(`${rig}.bin`)) as any)
  skin.pose(0)
  return new Head({ points: [...skin.points], normals: [...skin.normals], tri: [...skin.triangles] })
}

const TOPS: Record<string, string> = {
  tee: 'if(p.y>-.158-.42*(p.z+.02)&&abs(p.x)<.115)discard;if(p.y>-.1)discard;',
  tank: 'float s=abs(p.x);if(p.y>-.185-.75*max(p.z+.04,-.05)-3.*p.x*p.x&&s<.085)discard;if(s>.125+.25*max(0.,-.25-p.y)&&p.y>-.42)discard;if(p.y>-.15)discard;',
}

function material(roughness: number, cut?: string) {
  const m = new THREE.MeshStandardMaterial({ color: '#d8d8d8', roughness, side: THREE.DoubleSide })
  if (cut) {
    m.userData.cut = true
    m.onBeforeCompile = (s) => {
      s.vertexShader = s.vertexShader.replace('#include <common>', '#include <common>\nvarying vec3 vP;').replace('#include <begin_vertex>', '#include <begin_vertex>\nvP=position;')
      s.fragmentShader = s.fragmentShader.replace('#include <common>', '#include <common>\nvarying vec3 vP;').replace('#include <clipping_planes_fragment>', `{vec3 p=vP;${cut}}`)
    }
    m.customProgramCacheKey = () => cut
  }
  return m
}

/** Thin hair and stubble let the skin show through. */
function thin(m: THREE.Material, opacity: number) {
  if (opacity < 1) Object.assign(m, { transparent: true, opacity, side: THREE.FrontSide })
  return m
}

/** Every part by its file name, each with what draws it. */
function parts(h: Head) {
  const list: Record<string, { shape: () => THREE.BufferGeometry[]; material: () => THREE.Material }> = {}
  const add = (name: string, shape: () => THREE.BufferGeometry[], m: () => THREE.Material) => (list[name] = { shape, material: m })
  add('skin', () => [h.skin()], () => material(0.55))
  for (const top of ['tee', 'tank']) add(top, () => [h.skin(0.013, 4)], () => material(0.85, TOPS[top]))
  add('aid', () => aid(h), () => material(0.4))
  for (const kind of ['round', 'square']) add(kind, () => glasses(h, kind), () => material(0.35))
  for (const [name, make] of Object.entries(hair)) add(`h-${name}`, () => make(h), () => thin(material(0.55), name === 'buzz' ? 0.82 : 1))
  for (const [name, make] of Object.entries(beard)) add(`b-${name}`, () => make(h), () => thin(material(0.65), name === 'stubble' ? 0.42 : 1))
  for (const [name, make] of Object.entries(cover)) add(`c-${name}`, () => make(h), () => material(0.85))
  return list
}

/** The picture with the part `wanted` alone: everything else hides it where it is in front, unseen. */
function lit(all: { name: string; meshes: THREE.Mesh[] }[], wanted: string) {
  const scene = new THREE.Scene()
  for (const { name, meshes } of all) {
    for (const mesh of meshes) {
      const seen = name === wanted
      ;(mesh.material as THREE.Material).colorWrite = seen
      mesh.renderOrder = seen ? 0 : -1
      scene.add(mesh)
    }
  }
  const camera = new THREE.PerspectiveCamera(9, 1, 0.1, 20)
  const a = (YAW * Math.PI) / 180
  const far = 0.225 / Math.tan((4.5 * Math.PI) / 180)
  camera.position.set(Math.sin(a) * far, 0.01, Math.cos(a) * far)
  camera.lookAt(0, -0.052, 0)
  scene.add(new THREE.HemisphereLight(0xffffff, 0x6a7076, 1.15))
  const key = new THREE.DirectionalLight(0xffffff, 2.7)
  key.position.set(-0.9, 1.5, 1.5)
  key.castShadow = true
  key.shadow.mapSize.set(2048, 2048)
  Object.assign(key.shadow.camera, { left: -0.4, right: 0.4, top: 0.4, bottom: -0.4, near: 0.5, far: 4 })
  Object.assign(key.shadow, { radius: 7, bias: -0.0006, normalBias: 0.004 })
  const rim = new THREE.DirectionalLight(0xffffff, 2.4)
  rim.position.set(2, 1.4, -1.4)
  scene.add(key, rim)
  renderer.render(scene, camera)
}

const square = (size: number) => {
  const c = document.createElement('canvas')
  c.width = c.height = size
  return [c, c.getContext('2d', { willReadFrequently: true })!] as const
}

/** Two tones of what was lit: full where the light falls, a fifth darker in the shade, with a soft step between. */
function flat(shaded: boolean) {
  const [, soft] = square(SIZE)
  soft.filter = 'blur(7px)'
  soft.drawImage(canvas, 0, 0)
  const light = soft.getImageData(0, 0, SIZE, SIZE).data
  const [two, context] = square(SIZE)
  context.drawImage(canvas, 0, 0)
  const picture = context.getImageData(0, 0, SIZE, SIZE)
  const d = picture.data
  // Skin is darker where it is lit, so its shade starts lower.
  const from = shaded ? 0.3 : 0.4
  for (let i = 0; i < d.length; i += 4) {
    const share = Math.min(1, Math.max(0, (light[i] / 255 - from) * 30 + 0.5))
    d[i] = d[i + 1] = d[i + 2] = d[i + 3] ? Math.round(255 * (0.8 + 0.2 * share)) : 0
  }
  context.putImageData(picture, 0, 0)
  const [out, cut] = square(CUT.size)
  cut.filter = 'blur(1px)'
  cut.drawImage(two, -CUT.x, -CUT.y)
  // At 0.9 it cannot be told from lossless and is a third of the size.
  return out.toDataURL('image/webp', 0.9)
}

/** The parts of one head, by name. */
;(window as any).parts = async (sex: string) => {
  const list = parts(await head(sex))
  const made = Object.entries(list).map(([name, part]) => {
    const m = part.material()
    const meshes = part.shape().map((shape) => {
      const mesh = new THREE.Mesh(shape, m.clone())
      // A top is cut by its shader, so it must not cast the shadow of what was cut away.
      mesh.material.onBeforeCompile = m.onBeforeCompile
      mesh.material.customProgramCacheKey = m.customProgramCacheKey
      mesh.castShadow = !m.userData.cut
      mesh.receiveShadow = true
      return mesh
    })
    return { name, meshes }
  })
  const out: Record<string, string> = {}
  // Each part is lit alone with the skin and the top under it, so nothing else shades or hides it.
  for (const part of made) {
    const with_ = made.filter((o) => o.name === part.name || o.name === 'skin' || (o.name === 'tee' && part.name !== 'tank'))
    lit(with_, part.name)
    out[part.name] = flat(part.name === 'skin')
  }
  return out
}
document.title = 'ready'
