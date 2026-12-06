import { useFrame } from '@react-three/fiber'
import { useEffect, useMemo, useRef } from 'react'
import { CanvasTexture, DoubleSide, Group, LinearFilter, SRGBColorSpace } from 'three'
import { useWorkspace } from '../store'
import type { MeshLod, MeshMode, RefinedLayoutMode, SpatialNoteItem } from '../store'

/* ------------------------------------------------------------------ *
 * Shared synthetic-room description.
 * The HUD reuses these constants to build the exported .PLY payload so
 * the downloadable scan always matches what is rendered in 3D.
 * ------------------------------------------------------------------ */

export type SemanticClass =
  | 'floor'
  | 'ceiling'
  | 'wall'
  | 'door'
  | 'window'
  | 'desk'
  | 'chair'
  | 'sofa'
  | 'monitor'
  | 'plant'

export const SEMANTIC_COLORS: Record<SemanticClass, string> = {
  floor: '#2eb87a',
  ceiling: '#528feb',
  wall: '#406bd9',
  door: '#f2b838',
  window: '#fad25a',
  desk: '#eb752e',
  chair: '#b446d2',
  sofa: '#d152c7',
  monitor: '#33e6f2',
  plant: '#61db47',
}

export const ROOM = {
  width: 4.8,
  height: 2.8,
  depth: 4.6,
  floorY: -0.35,
  ceilingY: 2.45,
  halfWidth: 2.4,
  halfDepth: 2.3,
} as const

export type RoomSurface = {
  id: string
  semantic: SemanticClass
  position: [number, number, number]
  rotation: [number, number, number]
  size: [number, number]
}

export type RoomProp = {
  id: string
  semantic: SemanticClass
  position: [number, number, number]
  size: [number, number, number]
  rotation?: [number, number, number]
}

const MID_Y = (ROOM.floorY + ROOM.ceilingY) / 2

export const ROOM_SURFACES: RoomSurface[] = [
  {
    id: 'floor',
    semantic: 'floor',
    position: [0, ROOM.floorY, 0],
    rotation: [-Math.PI / 2, 0, 0],
    size: [ROOM.width, ROOM.depth],
  },
  {
    id: 'ceiling',
    semantic: 'ceiling',
    position: [0, ROOM.ceilingY, 0],
    rotation: [Math.PI / 2, 0, 0],
    size: [ROOM.width, ROOM.depth],
  },
  {
    id: 'wall-back',
    semantic: 'wall',
    position: [0, MID_Y, -ROOM.halfDepth],
    rotation: [0, 0, 0],
    size: [ROOM.width, ROOM.height],
  },
  {
    id: 'wall-front',
    semantic: 'wall',
    position: [0, MID_Y, ROOM.halfDepth],
    rotation: [0, Math.PI, 0],
    size: [ROOM.width, ROOM.height],
  },
  {
    id: 'wall-left',
    semantic: 'wall',
    position: [-ROOM.halfWidth, MID_Y, 0],
    rotation: [0, Math.PI / 2, 0],
    size: [ROOM.depth, ROOM.height],
  },
  {
    id: 'wall-right',
    semantic: 'wall',
    position: [ROOM.halfWidth, MID_Y, 0],
    rotation: [0, -Math.PI / 2, 0],
    size: [ROOM.depth, ROOM.height],
  },
  {
    id: 'door',
    semantic: 'door',
    position: [-1.45, ROOM.floorY + 1.0, -ROOM.halfDepth + 0.02],
    rotation: [0, 0, 0],
    size: [0.9, 2.0],
  },
  {
    id: 'window',
    semantic: 'window',
    position: [ROOM.halfWidth - 0.02, ROOM.floorY + 1.55, -0.2],
    rotation: [0, -Math.PI / 2, 0],
    size: [1.6, 1.1],
  },
]

export const ROOM_PROPS: RoomProp[] = [
  { id: 'desk-top', semantic: 'desk', position: [-1.72, ROOM.floorY + 0.74, -1.1], size: [1.5, 0.06, 0.72] },
  { id: 'desk-body', semantic: 'desk', position: [-1.72, ROOM.floorY + 0.36, -1.1], size: [1.3, 0.72, 0.6] },
  { id: 'chair-seat', semantic: 'chair', position: [-0.92, ROOM.floorY + 0.46, -1.05], size: [0.48, 0.08, 0.48] },
  { id: 'chair-back', semantic: 'chair', position: [-0.92, ROOM.floorY + 0.72, -0.83], size: [0.48, 0.5, 0.08] },
  { id: 'chair-post', semantic: 'chair', position: [-0.92, ROOM.floorY + 0.22, -1.05], size: [0.1, 0.44, 0.1] },
  { id: 'laptop-base', semantic: 'monitor', position: [-1.5, ROOM.floorY + 0.8, -0.95], size: [0.36, 0.03, 0.26], rotation: [0, 0.4, 0] },
  { id: 'laptop-screen', semantic: 'monitor', position: [-1.44, ROOM.floorY + 0.92, -0.86], size: [0.36, 0.24, 0.02], rotation: [0, 0.4, 0] },
  { id: 'monitor-left', semantic: 'monitor', position: [-2.02, ROOM.floorY + 0.95, -1.22], size: [0.58, 0.36, 0.05], rotation: [0, 0.25, 0] },
  { id: 'monitor-right', semantic: 'monitor', position: [-1.42, ROOM.floorY + 0.95, -1.26], size: [0.58, 0.36, 0.05], rotation: [0, -0.25, 0] },
  { id: 'sofa-base', semantic: 'sofa', position: [1.55, ROOM.floorY + 0.24, -1.15], size: [1.6, 0.42, 0.86] },
  { id: 'sofa-back', semantic: 'sofa', position: [1.55, ROOM.floorY + 0.66, -1.55], size: [1.6, 0.52, 0.18] },
  { id: 'sofa-arm-l', semantic: 'sofa', position: [0.79, ROOM.floorY + 0.52, -1.15], size: [0.16, 0.34, 0.86] },
  { id: 'sofa-arm-r', semantic: 'sofa', position: [2.31, ROOM.floorY + 0.52, -1.15], size: [0.16, 0.34, 0.86] },
  { id: 'plant-pot', semantic: 'plant', position: [1.95, ROOM.floorY + 0.18, -1.95], size: [0.32, 0.36, 0.32] },
  { id: 'plant-leaves', semantic: 'plant', position: [1.95, ROOM.floorY + 0.62, -1.95], size: [0.46, 0.56, 0.46] },
]

const LOD_SEGMENTS: Record<MeshLod, number> = { coarse: 1, medium: 3, fine: 6 }

/* ------------------------------------------------------------------ *
 * Styling helpers
 * ------------------------------------------------------------------ */

type FillStyle = {
  color: string
  transparent: boolean
  opacity: number
  depthWrite: boolean
}

type WireStyle = {
  color: string
  opacity: number
}

function fillStyle(mode: MeshMode, semantic: SemanticClass): FillStyle {
  if (mode === 'semantic') {
    return { color: SEMANTIC_COLORS[semantic], transparent: true, opacity: 0.3, depthWrite: false }
  }
  if (mode === 'occlusion') {
    return { color: '#0a0f1c', transparent: false, opacity: 1, depthWrite: true }
  }
  return { color: '#05080f', transparent: false, opacity: 1, depthWrite: true }
}

function wireStyle(mode: MeshMode): WireStyle {
  if (mode === 'semantic') return { color: '#dbeafe', opacity: 0.45 }
  if (mode === 'occlusion') return { color: '#3ba7ff', opacity: 0.3 }
  return { color: '#22d3ee', opacity: 0.92 }
}

/* ------------------------------------------------------------------ *
 * 1. Scene Mesh (synthetic room scan)
 * ------------------------------------------------------------------ */

function SurfaceTile({ surface, mode, segments }: { surface: RoomSurface; mode: MeshMode; segments: number }) {
  const fill = fillStyle(mode, surface.semantic)
  const wire = wireStyle(mode)
  return (
    <group position={surface.position} rotation={surface.rotation}>
      <mesh>
        <planeGeometry args={[surface.size[0], surface.size[1], segments, segments]} />
        <meshBasicMaterial
          color={fill.color}
          transparent={fill.transparent}
          opacity={fill.opacity}
          depthWrite={fill.depthWrite}
          side={DoubleSide}
        />
      </mesh>
      <mesh position={[0, 0, 0.004]}>
        <planeGeometry args={[surface.size[0], surface.size[1], segments, segments]} />
        <meshBasicMaterial
          color={wire.color}
          wireframe
          transparent
          opacity={wire.opacity}
          depthWrite={false}
          side={DoubleSide}
        />
      </mesh>
    </group>
  )
}

function PropBox({ prop, mode, segments }: { prop: RoomProp; mode: MeshMode; segments: number }) {
  const fill = fillStyle(mode, prop.semantic)
  const wire = wireStyle(mode)
  return (
    <group position={prop.position} rotation={prop.rotation ?? [0, 0, 0]}>
      <mesh>
        <boxGeometry args={[prop.size[0], prop.size[1], prop.size[2], segments, segments, segments]} />
        <meshBasicMaterial
          color={fill.color}
          transparent={fill.transparent}
          opacity={fill.opacity}
          depthWrite={fill.depthWrite}
        />
      </mesh>
      <mesh scale={1.004}>
        <boxGeometry args={[prop.size[0], prop.size[1], prop.size[2], segments, segments, segments]} />
        <meshBasicMaterial color={wire.color} wireframe transparent opacity={wire.opacity} depthWrite={false} />
      </mesh>
    </group>
  )
}

function ScanSweep({ frozen, mode }: { frozen: boolean; mode: MeshMode }) {
  const group = useRef<Group>(null)
  const tint = mode === 'reskin' ? '#22d3ee' : mode === 'occlusion' ? '#3ba7ff' : '#7dd3fc'

  useFrame((state) => {
    const g = group.current
    if (!g || frozen) return
    const span = ROOM.halfDepth * 2
    g.position.z = -ROOM.halfDepth + ((state.clock.elapsedTime * 0.8) % span)
  })

  return (
    <group ref={group} position={[0, MID_Y, 0]}>
      <mesh>
        <planeGeometry args={[ROOM.width, ROOM.height]} />
        <meshBasicMaterial color={tint} transparent opacity={0.05} depthWrite={false} side={DoubleSide} />
      </mesh>
      <mesh position={[0, 0, 0.005]}>
        <planeGeometry args={[ROOM.width, ROOM.height, 8, 8]} />
        <meshBasicMaterial color={tint} wireframe transparent opacity={0.12} depthWrite={false} side={DoubleSide} />
      </mesh>
    </group>
  )
}

function SceneMesh() {
  const meshMode = useWorkspace((s) => s.meshMode)
  const meshLod = useWorkspace((s) => s.meshLod)
  const meshFrozen = useWorkspace((s) => s.meshFrozen)

  if (meshMode === 'off') return null
  const segments = LOD_SEGMENTS[meshLod]

  return (
    <group>
      {ROOM_SURFACES.map((surface) => (
        <SurfaceTile key={surface.id} surface={surface} mode={meshMode} segments={segments} />
      ))}
      {ROOM_PROPS.map((prop) => (
        <PropBox key={prop.id} prop={prop} mode={meshMode} segments={segments} />
      ))}
      <ScanSweep frozen={meshFrozen} mode={meshMode} />
    </group>
  )
}

/* ------------------------------------------------------------------ *
 * 2. YOLOv11 3D detections
 * ------------------------------------------------------------------ */

type Detection = {
  id: string
  label: string
  confidence: number
  distance: string
  center: [number, number, number]
  size: [number, number, number]
}

export const DETECTIONS: Detection[] = [
  {
    id: 'dining-table',
    label: 'dining table',
    confidence: 94,
    distance: '1.4m',
    center: [-1.72, ROOM.floorY + 0.38, -1.1],
    size: [1.5, 0.76, 0.72],
  },
  {
    id: 'chair',
    label: 'chair',
    confidence: 89,
    distance: '1.6m',
    center: [-0.92, ROOM.floorY + 0.35, -1.05],
    size: [0.52, 0.7, 0.52],
  },
  {
    id: 'laptop',
    label: 'laptop',
    confidence: 96,
    distance: '1.1m',
    center: [-1.47, ROOM.floorY + 0.86, -0.91],
    size: [0.4, 0.26, 0.3],
  },
  {
    id: 'tv',
    label: 'tv',
    confidence: 91,
    distance: '1.8m',
    center: [-1.72, ROOM.floorY + 0.96, -1.24],
    size: [1.24, 0.42, 0.16],
  },
  {
    id: 'couch',
    label: 'couch',
    confidence: 87,
    distance: '2.4m',
    center: [1.55, ROOM.floorY + 0.5, -1.15],
    size: [1.6, 0.94, 0.9],
  },
  {
    id: 'potted-plant',
    label: 'potted plant',
    confidence: 84,
    distance: '2.1m',
    center: [1.95, ROOM.floorY + 0.4, -1.95],
    size: [0.5, 0.8, 0.5],
  },
]

function roundRectPath(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  r: number
) {
  ctx.beginPath()
  ctx.moveTo(x + r, y)
  ctx.lineTo(x + w - r, y)
  ctx.quadraticCurveTo(x + w, y, x + w, y + r)
  ctx.lineTo(x + w, y + h - r)
  ctx.quadraticCurveTo(x + w, y + h, x + w - r, y + h)
  ctx.lineTo(x + r, y + h)
  ctx.quadraticCurveTo(x, y + h, x, y + h - r)
  ctx.lineTo(x, y + r)
  ctx.quadraticCurveTo(x, y, x + r, y)
  ctx.closePath()
}

function useCanvasTexture(draw: (ctx: CanvasRenderingContext2D, w: number, h: number) => void, w: number, h: number) {
  const texture = useMemo(() => {
    const canvas = document.createElement('canvas')
    canvas.width = w
    canvas.height = h
    const ctx = canvas.getContext('2d')
    if (ctx) draw(ctx, w, h)
    const tex = new CanvasTexture(canvas)
    tex.colorSpace = SRGBColorSpace
    tex.minFilter = LinearFilter
    tex.needsUpdate = true
    return tex
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [w, h])

  useEffect(() => () => texture.dispose(), [texture])
  return texture
}

function YoloMarker({ detection }: { detection: Detection }) {
  const group = useRef<Group>(null)
  const halo = useRef<Group>(null)
  const text = `${detection.label} ${detection.confidence}% · ${detection.distance}`

  const texture = useCanvasTexture(
    (ctx, w, h) => {
      ctx.clearRect(0, 0, w, h)
      roundRectPath(ctx, 4, 4, w - 8, h - 8, 22)
      ctx.fillStyle = 'rgba(5, 12, 24, 0.88)'
      ctx.fill()
      ctx.strokeStyle = '#22d3ee'
      ctx.lineWidth = 3
      ctx.stroke()
      ctx.fillStyle = '#22d3ee'
      ctx.fillRect(18, 30, 6, h - 60)
      ctx.font = '600 42px ui-sans-serif, system-ui, sans-serif'
      ctx.textBaseline = 'middle'
      ctx.fillStyle = '#e6fbff'
      ctx.fillText(text, 40, h / 2)
    },
    512,
    128
  )

  useFrame((state) => {
    const t = state.clock.elapsedTime
    const g = group.current
    if (g) g.position.y = detection.center[1] + Math.sin(t * 1.1 + detection.center[0]) * 0.012
    const h = halo.current
    if (h) {
      const pulse = 1 + Math.sin(t * 3 + detection.center[2]) * 0.18
      h.scale.setScalar(pulse)
    }
  })

  return (
    <group ref={group} position={detection.center}>
      <mesh>
        <boxGeometry args={detection.size} />
        <meshBasicMaterial color="#22d3ee" wireframe transparent opacity={0.85} depthTest={false} depthWrite={false} />
      </mesh>
      <group ref={halo}>
        <mesh>
          <sphereGeometry args={[0.03, 16, 16]} />
          <meshBasicMaterial color="#67e8f9" transparent opacity={0.95} depthTest={false} depthWrite={false} />
        </mesh>
        <mesh>
          <sphereGeometry args={[0.07, 16, 16]} />
          <meshBasicMaterial color="#22d3ee" transparent opacity={0.18} depthTest={false} depthWrite={false} />
        </mesh>
      </group>
      <sprite position={[0, detection.size[1] / 2 + 0.14, 0]} scale={[0.62, 0.155, 1]}>
        <spriteMaterial map={texture} transparent depthTest={false} depthWrite={false} />
      </sprite>
    </group>
  )
}

function YoloLayer() {
  return (
    <group>
      {DETECTIONS.map((detection) => (
        <YoloMarker key={detection.id} detection={detection} />
      ))}
    </group>
  )
}

/* ------------------------------------------------------------------ *
 * 3. SpatialLM refined room layout
 * ------------------------------------------------------------------ */

function buildShellEdges() {
  const hx = ROOM.halfWidth
  const hz = ROOM.halfDepth
  const fy = ROOM.floorY
  const cy = ROOM.ceilingY
  const floor: [number, number, number][] = [
    [-hx, fy, -hz],
    [hx, fy, -hz],
    [hx, fy, hz],
    [-hx, fy, hz],
  ]
  const ceil: [number, number, number][] = [
    [-hx, cy, -hz],
    [hx, cy, -hz],
    [hx, cy, hz],
    [-hx, cy, hz],
  ]
  const out: number[] = []
  const push = (a: [number, number, number], b: [number, number, number]) => {
    out.push(a[0], a[1], a[2], b[0], b[1], b[2])
  }
  for (let i = 0; i < 4; i += 1) {
    const j = (i + 1) % 4
    push(floor[i], floor[j])
    push(ceil[i], ceil[j])
    push(floor[i], ceil[i])
  }
  return new Float32Array(out)
}

function buildFrame(
  center: [number, number, number],
  width: number,
  height: number,
  plane: 'xy' | 'zy'
) {
  const out: number[] = []
  const hw = width / 2
  const hh = height / 2
  const corners: [number, number, number][] =
    plane === 'xy'
      ? [
          [center[0] - hw, center[1] - hh, center[2]],
          [center[0] + hw, center[1] - hh, center[2]],
          [center[0] + hw, center[1] + hh, center[2]],
          [center[0] - hw, center[1] + hh, center[2]],
        ]
      : [
          [center[0], center[1] - hh, center[2] - hw],
          [center[0], center[1] - hh, center[2] + hw],
          [center[0], center[1] + hh, center[2] + hw],
          [center[0], center[1] + hh, center[2] - hw],
        ]
  for (let i = 0; i < 4; i += 1) {
    const a = corners[i]
    const b = corners[(i + 1) % 4]
    out.push(a[0], a[1], a[2], b[0], b[1], b[2])
  }
  return new Float32Array(out)
}

function FurnitureHull({ prop, mode }: { prop: RoomProp; mode: RefinedLayoutMode }) {
  const ghost = mode !== 'wireframe'
  const wireColor = mode === 'reskin' ? '#22d3ee' : mode === 'occlusion' ? '#5eb0ff' : '#e2e8f0'
  return (
    <group position={prop.position} rotation={prop.rotation ?? [0, 0, 0]}>
      {ghost && (
        <mesh>
          <boxGeometry args={prop.size} />
          <meshBasicMaterial
            color={mode === 'reskin' ? '#04070f' : '#0b1220'}
            transparent={mode === 'occlusion'}
            opacity={mode === 'occlusion' ? 0.85 : 1}
            depthWrite={mode === 'reskin'}
          />
        </mesh>
      )}
      <mesh scale={1.006}>
        <boxGeometry args={prop.size} />
        <meshBasicMaterial color={wireColor} wireframe transparent opacity={mode === 'wireframe' ? 0.9 : 0.55} depthWrite={false} />
      </mesh>
    </group>
  )
}

function SpatialLmLayout() {
  const mode = useWorkspace((s) => s.refinedLayoutMode)
  const shell = useMemo(() => buildShellEdges(), [])
  const doorFrame = useMemo(
    () => buildFrame([-1.45, ROOM.floorY + 1.0, -ROOM.halfDepth + 0.04], 0.98, 2.08, 'xy'),
    []
  )
  const windowFrame = useMemo(
    () => buildFrame([ROOM.halfWidth - 0.04, ROOM.floorY + 1.55, -0.2], 1.68, 1.18, 'zy'),
    []
  )

  if (mode === 'off') return null

  return (
    <group>
      <lineSegments>
        <bufferGeometry>
          <bufferAttribute attach="attributes-position" args={[shell, 3]} />
        </bufferGeometry>
        <lineBasicMaterial color="#f8fafc" transparent opacity={0.55} depthWrite={false} />
      </lineSegments>
      <lineSegments>
        <bufferGeometry>
          <bufferAttribute attach="attributes-position" args={[doorFrame, 3]} />
        </bufferGeometry>
        <lineBasicMaterial color="#fbbf24" transparent opacity={0.95} depthWrite={false} />
      </lineSegments>
      <lineSegments>
        <bufferGeometry>
          <bufferAttribute attach="attributes-position" args={[windowFrame, 3]} />
        </bufferGeometry>
        <lineBasicMaterial color="#fbbf24" transparent opacity={0.95} depthWrite={false} />
      </lineSegments>
      {ROOM_PROPS.map((prop) => (
        <FurnitureHull key={prop.id} prop={prop} mode={mode} />
      ))}
    </group>
  )
}

/* ------------------------------------------------------------------ *
 * 4. 3D spatial notes
 * ------------------------------------------------------------------ */

function SpatialNoteCard({ note }: { note: SpatialNoteItem }) {
  const group = useRef<Group>(null)

  const texture = useCanvasTexture(
    (ctx, w, h) => {
      ctx.clearRect(0, 0, w, h)
      roundRectPath(ctx, 6, 6, w - 12, h - 12, 26)
      ctx.fillStyle = note.color
      ctx.fill()
      ctx.strokeStyle = 'rgba(15, 23, 42, 0.35)'
      ctx.lineWidth = 4
      ctx.stroke()
      ctx.fillStyle = 'rgba(15, 23, 42, 0.55)'
      ctx.font = '700 30px ui-sans-serif, system-ui, sans-serif'
      ctx.fillText('NOTA 3D', 30, 52)
      ctx.fillStyle = '#0f172a'
      ctx.font = '500 30px ui-sans-serif, system-ui, sans-serif'
      const maxWidth = w - 60
      const words = note.text.split(' ')
      const lines: string[] = []
      let line = ''
      for (const word of words) {
        const candidate = line ? `${line} ${word}` : word
        if (ctx.measureText(candidate).width > maxWidth && line) {
          lines.push(line)
          line = word
        } else {
          line = candidate
        }
      }
      if (line) lines.push(line)
      lines.slice(0, 5).forEach((text, index) => {
        ctx.fillText(text, 30, 104 + index * 40)
      })
    },
    512,
    360
  )

  useFrame((state) => {
    const g = group.current
    if (!g) return
    const t = state.clock.elapsedTime
    g.position.y = note.position[1] + Math.sin(t * 1.3 + note.position[0] * 5) * 0.022
    g.rotation.y = Math.sin(t * 0.45 + note.position[2] * 3) * 0.09
  })

  return (
    <group ref={group} position={note.position}>
      <mesh>
        <planeGeometry args={[0.42, 0.3]} />
        <meshBasicMaterial map={texture} transparent side={DoubleSide} depthTest={false} depthWrite={false} />
      </mesh>
    </group>
  )
}

/* ------------------------------------------------------------------ *
 * Root
 * ------------------------------------------------------------------ */

export function SpatialLabRoom3D() {
  const meshMode = useWorkspace((s) => s.meshMode)
  const npuMode = useWorkspace((s) => s.npuMode)
  const refinedLayoutMode = useWorkspace((s) => s.refinedLayoutMode)
  const notes = useWorkspace((s) => s.spatialNotes)

  return (
    <group name="spatial-lab-room">
      {meshMode !== 'off' && <SceneMesh />}
      {npuMode === 'yolo' && <YoloLayer />}
      {refinedLayoutMode !== 'off' && <SpatialLmLayout />}
      {notes.map((note) => (
        <SpatialNoteCard key={note.id} note={note} />
      ))}
    </group>
  )
}

export default SpatialLabRoom3D
