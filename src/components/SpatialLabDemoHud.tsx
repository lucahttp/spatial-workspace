import { useCallback, useEffect, useRef, useState } from 'react'
import type { CSSProperties, ReactNode } from 'react'
import { Euler, Vector3 } from 'three'
import { useWorkspace } from '../store'
import type { MeshLod, MeshMode, OrbState, RefinedLayoutMode } from '../store'
import { DETECTIONS, ROOM_PROPS, ROOM_SURFACES, SEMANTIC_COLORS } from './SpatialLabRoom3D'

type TabId = 'mesh' | 'npu' | 'workspace' | 'tour'

const TABS: { id: TabId; label: string }[] = [
  { id: 'mesh', label: 'Mesh' },
  { id: 'npu', label: 'IA NPU' },
  { id: 'workspace', label: 'Workspace' },
  { id: 'tour', label: 'Tour 14/14' },
]

const ORB_STATES: OrbState[] = [
  'breathing',
  'listening',
  'searching',
  'working',
  'solving',
  'connecting',
  'weaving',
  'composing',
  'shaping',
]

const MESH_MODES: { id: MeshMode; label: string }[] = [
  { id: 'semantic', label: 'Semántico' },
  { id: 'occlusion', label: 'Oclusión' },
  { id: 'reskin', label: 'Reskin' },
  { id: 'off', label: 'Off' },
]

const LODS: { id: MeshLod; label: string }[] = [
  { id: 'coarse', label: 'Grueso' },
  { id: 'medium', label: 'Medio' },
  { id: 'fine', label: 'Fino' },
]

const LAYOUT_MODES: { id: RefinedLayoutMode; label: string }[] = [
  { id: 'wireframe', label: 'Wireframe' },
  { id: 'occlusion', label: 'Oclusión' },
  { id: 'reskin', label: 'Reskin' },
  { id: 'off', label: 'Off' },
]

/* ------------------------------------------------------------------ *
 * Colour helpers
 * ------------------------------------------------------------------ */

function hexToRgb(hex: string): [number, number, number] {
  const value = hex.replace('#', '')
  return [
    parseInt(value.slice(0, 2), 16),
    parseInt(value.slice(2, 4), 16),
    parseInt(value.slice(4, 6), 16),
  ]
}

function clamp255(value: number) {
  return Math.max(0, Math.min(255, Math.round(value)))
}

/** Google "Turbo" colormap approximation, used for the depth heatmap. */
function turbo(x: number): [number, number, number] {
  const t = Math.max(0, Math.min(1, x))
  const r =
    0.13572138 + 4.6153926 * t - 42.66032258 * t * t + 132.13108234 * t ** 3 - 152.94239396 * t ** 4 + 59.28637943 * t ** 5
  const g =
    0.09140261 + 2.19418839 * t + 4.84296658 * t * t - 14.18503333 * t ** 3 + 4.27729857 * t ** 4 + 2.82956604 * t ** 5
  const b =
    0.1066733 + 12.64194608 * t - 60.58204836 * t * t + 110.36276771 * t ** 3 - 89.90310912 * t ** 4 + 27.34824973 * t ** 5
  return [clamp255(r * 255), clamp255(g * 255), clamp255(b * 255)]
}

/* ------------------------------------------------------------------ *
 * PLY export (real ASCII mesh with normals + semantic RGB)
 * ------------------------------------------------------------------ */

type PlyFace = {
  origin: [number, number, number]
  u: [number, number, number]
  v: [number, number, number]
  n: [number, number, number]
}

function buildPly(): string {
  const rows: string[] = []

  const push = (point: Vector3, normal: Vector3, rgb: [number, number, number]) => {
    rows.push(
      `${point.x.toFixed(4)} ${point.y.toFixed(4)} ${point.z.toFixed(4)} ` +
        `${normal.x.toFixed(4)} ${normal.y.toFixed(4)} ${normal.z.toFixed(4)} ` +
        `${rgb[0]} ${rgb[1]} ${rgb[2]}`
    )
  }

  for (const surface of ROOM_SURFACES) {
    const rgb = hexToRgb(SEMANTIC_COLORS[surface.semantic])
    const euler = new Euler(surface.rotation[0], surface.rotation[1], surface.rotation[2])
    const normal = new Vector3(0, 0, 1).applyEuler(euler)
    const [w, h] = surface.size
    const steps = 4
    for (let i = 0; i <= steps; i += 1) {
      for (let j = 0; j <= steps; j += 1) {
        const local = new Vector3(-w / 2 + (w * i) / steps, -h / 2 + (h * j) / steps, 0)
        const world = local.applyEuler(euler).add(new Vector3(...surface.position))
        push(world, normal, rgb)
      }
    }
  }

  for (const prop of ROOM_PROPS) {
    const rgb = hexToRgb(SEMANTIC_COLORS[prop.semantic])
    const euler = new Euler(prop.rotation?.[0] ?? 0, prop.rotation?.[1] ?? 0, prop.rotation?.[2] ?? 0)
    const [sx, sy, sz] = prop.size
    const faces: PlyFace[] = [
      { origin: [sx / 2, 0, 0], u: [0, 0, -sz], v: [0, sy, 0], n: [1, 0, 0] },
      { origin: [-sx / 2, 0, 0], u: [0, 0, sz], v: [0, sy, 0], n: [-1, 0, 0] },
      { origin: [0, sy / 2, 0], u: [sx, 0, 0], v: [0, 0, -sz], n: [0, 1, 0] },
      { origin: [0, -sy / 2, 0], u: [sx, 0, 0], v: [0, 0, sz], n: [0, -1, 0] },
      { origin: [0, 0, sz / 2], u: [sx, 0, 0], v: [0, sy, 0], n: [0, 0, 1] },
      { origin: [0, 0, -sz / 2], u: [-sx, 0, 0], v: [0, sy, 0], n: [0, 0, -1] },
    ]
    const steps = 2
    for (const face of faces) {
      const normal = new Vector3(...face.n).applyEuler(euler)
      for (let i = 0; i <= steps; i += 1) {
        for (let j = 0; j <= steps; j += 1) {
          const local = new Vector3(...face.origin)
            .add(new Vector3(...face.u).multiplyScalar(i / steps - 0.5))
            .add(new Vector3(...face.v).multiplyScalar(j / steps - 0.5))
          const world = local.applyEuler(euler).add(new Vector3(...prop.position))
          push(world, normal, rgb)
        }
      }
    }
  }

  const header = [
    'ply',
    'format ascii 1.0',
    'comment PICO Spatial Lab - synthetic room scan',
    'comment semantic classes: floor ceiling wall door window desk chair sofa monitor plant',
    `element vertex ${rows.length}`,
    'property float x',
    'property float y',
    'property float z',
    'property float nx',
    'property float ny',
    'property float nz',
    'property uchar red',
    'property uchar green',
    'property uchar blue',
    'end_header',
  ]

  return `${header.join('\n')}\n${rows.join('\n')}\n`
}

function downloadPly() {
  const ply = buildPly()
  const blob = new Blob([ply], { type: 'application/octet-stream' })
  const url = URL.createObjectURL(blob)
  const anchor = document.createElement('a')
  anchor.href = url
  anchor.download = 'room_scan_demo.ply'
  document.body.appendChild(anchor)
  anchor.click()
  document.body.removeChild(anchor)
  window.setTimeout(() => URL.revokeObjectURL(url), 1500)
}

/* ------------------------------------------------------------------ *
 * Workspace helpers used by the HUD and by the automated tour
 * ------------------------------------------------------------------ */

function ensurePanelVisible(id: string) {
  const state = useWorkspace.getState()
  if (state.hidden[id]) state.toggleHidden(id)
}

function blinkPanel(id: string) {
  const state = useWorkspace.getState()
  if (!state.hidden[id]) {
    state.toggleHidden(id)
    window.setTimeout(() => {
      const current = useWorkspace.getState()
      if (current.hidden[id]) current.toggleHidden(id)
    }, 700)
  } else {
    state.toggleHidden(id)
  }
}

function runVoiceDemo() {
  const state = useWorkspace.getState()
  state.setOrb('listening')
  state.setVoiceListening(true)
  state.setVoiceTranscript('Hey Buddy')
  state.setVoiceResponse('Orbe despierto. Entorno espacial listo para el tour de 14 funciones.')
  state.markFeatureTested('voice_orb')
  state.setStatus('Voz: wake word "Hey Buddy" detectado')
  window.setTimeout(() => {
    const current = useWorkspace.getState()
    current.setVoiceListening(false)
    current.setOrb('breathing')
  }, 2800)
}

type TourStep = { key: string; label: string; tab: TabId; run: () => void }

const TOUR_STEPS: TourStep[] = [
  {
    key: 'scene_mesh',
    label: 'Scene Mesh semántico',
    tab: 'mesh',
    run: () => {
      const state = useWorkspace.getState()
      state.setDemoMode(true)
      state.setMeshMode('semantic')
    },
  },
  {
    key: 'mesh_lod',
    label: 'Scene Mesh LOD (coarse/medium/fine)',
    tab: 'mesh',
    run: () => useWorkspace.getState().setMeshLod('fine'),
  },
  {
    key: 'ply_export',
    label: 'Exportación .PLY',
    tab: 'mesh',
    run: () => {
      downloadPly()
      useWorkspace.getState().markFeatureTested('ply_export')
    },
  },
  {
    key: 'camera_feed',
    label: 'Feed passthrough de cámara',
    tab: 'npu',
    run: () => useWorkspace.getState().setCameraOn(true),
  },
  {
    key: 'depth_npu',
    label: 'Depth-Anything-V2 en NPU',
    tab: 'npu',
    run: () => useWorkspace.getState().setNpuMode('depth'),
  },
  {
    key: 'yolo_3d',
    label: 'YOLOv11 3D en NPU',
    tab: 'npu',
    run: () => useWorkspace.getState().setNpuMode('yolo'),
  },
  {
    key: 'spatiallm_layout',
    label: 'Layout refinado SpatialLM',
    tab: 'mesh',
    run: () => useWorkspace.getState().setRefinedLayoutMode('wireframe'),
  },
  {
    key: 'nim_vlm',
    label: 'Análisis multimodal NIM VLM',
    tab: 'npu',
    run: () => useWorkspace.getState().triggerNimDemo(),
  },
  {
    key: 'spatial_notes',
    label: 'Notas espaciales 3D',
    tab: 'workspace',
    run: () => useWorkspace.getState().spawnSpatialNote(),
  },
  {
    key: 'code_studio',
    label: 'wZed Code Studio',
    tab: 'workspace',
    run: () => {
      blinkPanel('code')
      useWorkspace.getState().markFeatureTested('code_studio')
    },
  },
  {
    key: 'undock_views',
    label: 'Vistas flotantes desacopladas',
    tab: 'workspace',
    run: () => {
      const state = useWorkspace.getState()
      state.undockView('terminal')
      state.undockView('explorer')
      state.undockView('ai')
      state.markFeatureTested('undock_views')
    },
  },
  {
    key: 'web_preview',
    label: 'Web Preview',
    tab: 'workspace',
    run: () => {
      blinkPanel('preview')
      useWorkspace.getState().markFeatureTested('web_preview')
    },
  },
  {
    key: 'carousel_graph_pads',
    label: 'Carrusel + IdeaGraph + pads',
    tab: 'workspace',
    run: () => {
      const state = useWorkspace.getState()
      ensurePanelVisible('carousel')
      ensurePanelVisible('graph')
      ensurePanelVisible('archive')
      state.markFeatureTested('carousel_graph_pads')
    },
  },
  {
    key: 'voice_orb',
    label: 'Orbe de voz (Hey Buddy)',
    tab: 'workspace',
    run: () => runVoiceDemo(),
  },
]

const FEATURES = TOUR_STEPS.map((step) => ({ key: step.key, label: step.label }))

/* ------------------------------------------------------------------ *
 * NPU preview canvas
 * ------------------------------------------------------------------ */

function drawIdle(ctx: CanvasRenderingContext2D, w: number, h: number, t: number) {
  ctx.fillStyle = '#050912'
  ctx.fillRect(0, 0, w, h)
  ctx.strokeStyle = 'rgba(56, 189, 248, 0.16)'
  ctx.lineWidth = 1
  const offset = (t * 18) % 24
  for (let y = -24 + offset; y < h; y += 24) {
    ctx.beginPath()
    ctx.moveTo(0, y)
    ctx.lineTo(w, y)
    ctx.stroke()
  }
  ctx.fillStyle = 'rgba(148, 163, 184, 0.9)'
  ctx.font = '600 12px ui-monospace, monospace'
  ctx.fillText('NPU EN REPOSO', 10, h / 2)
  ctx.fillStyle = 'rgba(148, 163, 184, 0.55)'
  ctx.font = '500 10px ui-monospace, monospace'
  ctx.fillText('activá la cámara o el modo profundidad', 10, h / 2 + 16)
}

function drawPassthrough(ctx: CanvasRenderingContext2D, w: number, h: number, t: number) {
  const sky = ctx.createLinearGradient(0, 0, 0, h)
  sky.addColorStop(0, '#1b2a3a')
  sky.addColorStop(0.52, '#32475c')
  sky.addColorStop(0.53, '#4a3f31')
  sky.addColorStop(1, '#241c15')
  ctx.fillStyle = sky
  ctx.fillRect(0, 0, w, h)

  ctx.fillStyle = 'rgba(253, 224, 71, 0.3)'
  ctx.fillRect(w * 0.76, h * 0.18, w * 0.2, h * 0.3)

  const horizon = h * 0.53
  ctx.strokeStyle = 'rgba(226, 232, 240, 0.22)'
  ctx.lineWidth = 1
  for (let i = -4; i <= 4; i += 1) {
    ctx.beginPath()
    ctx.moveTo(w / 2 + i * 14, horizon)
    ctx.lineTo(w / 2 + i * 62, h)
    ctx.stroke()
  }
  for (let i = 1; i < 6; i += 1) {
    const y = horizon + Math.pow(i / 6, 2.1) * (h - horizon)
    ctx.beginPath()
    ctx.moveTo(0, y)
    ctx.lineTo(w, y)
    ctx.stroke()
  }

  ctx.fillStyle = 'rgba(12, 18, 30, 0.8)'
  ctx.fillRect(w * 0.04, h * 0.46, w * 0.34, h * 0.05)
  ctx.fillRect(w * 0.09, h * 0.51, w * 0.04, h * 0.32)
  ctx.fillStyle = 'rgba(15, 23, 42, 0.9)'
  ctx.fillRect(w * 0.16, h * 0.29, w * 0.2, h * 0.17)
  ctx.fillStyle = 'rgba(51, 230, 242, 0.35)'
  ctx.fillRect(w * 0.165, h * 0.295, w * 0.19, h * 0.16)

  const sweep = ((t * 0.35) % 1) * h
  const band = ctx.createLinearGradient(0, sweep - 24, 0, sweep + 24)
  band.addColorStop(0, 'rgba(125, 211, 252, 0)')
  band.addColorStop(0.5, 'rgba(125, 211, 252, 0.3)')
  band.addColorStop(1, 'rgba(125, 211, 252, 0)')
  ctx.fillStyle = band
  ctx.fillRect(0, sweep - 24, w, 48)

  ctx.fillStyle = 'rgba(255, 255, 255, 0.04)'
  for (let i = 0; i < 180; i += 1) {
    const x = (i * 97 + Math.floor(t * 30) * 31) % w
    const y = (i * 53 + Math.floor(t * 30) * 17) % h
    ctx.fillRect(x, y, 1, 1)
  }

  ctx.fillStyle = 'rgba(0, 0, 0, 0.45)'
  ctx.fillRect(0, 0, w, 18)
  ctx.fillStyle = '#e2e8f0'
  ctx.font = '600 11px ui-monospace, monospace'
  ctx.fillText('PASSTHROUGH · CAM 01', 8, 13)
  ctx.fillStyle = '#f87171'
  ctx.beginPath()
  ctx.arc(w - 16, 9, 4, 0, Math.PI * 2)
  ctx.fill()
  ctx.fillStyle = '#e2e8f0'
  ctx.fillText('REC', w - 48, 13)
}

function drawDepth(
  ctx: CanvasRenderingContext2D,
  w: number,
  h: number,
  t: number,
  scratch: HTMLCanvasElement
) {
  const sctx = scratch.getContext('2d')
  if (!sctx) return
  const image = sctx.createImageData(w, h)
  const data = image.data
  for (let y = 0; y < h; y += 1) {
    for (let x = 0; x < w; x += 1) {
      const nx = (x / w) * 2 - 1
      const ny = (y / h) * 2 - 1
      const persp = 1 - y / h
      let depth = 0.2 + persp * 0.55
      depth += Math.sin(nx * 5.2 + t * 0.9) * 0.07
      depth += Math.cos(ny * 6.1 - t * 0.6) * 0.06
      depth += Math.exp(-(nx * nx * 3 + (ny + 0.25) * (ny + 0.25) * 5)) * 0.22
      const [r, g, b] = turbo(Math.max(0, Math.min(1, depth)))
      const index = (y * w + x) * 4
      data[index] = r
      data[index + 1] = g
      data[index + 2] = b
      data[index + 3] = 255
    }
  }
  sctx.putImageData(image, 0, 0)

  ctx.imageSmoothingEnabled = true
  ctx.drawImage(scratch, 0, 0, ctx.canvas.width, ctx.canvas.height)

  ctx.fillStyle = 'rgba(0, 0, 0, 0.45)'
  ctx.fillRect(0, 0, ctx.canvas.width, 18)
  ctx.fillStyle = '#e2e8f0'
  ctx.font = '600 11px ui-monospace, monospace'
  ctx.fillText('DEPTH-ANYTHING-V2 · NPU 0.8 ms', 8, 13)

  const cw = ctx.canvas.width
  const ch = ctx.canvas.height
  for (let i = 0; i < cw; i += 1) {
    const [r, g, b] = turbo(i / (cw - 1))
    ctx.fillStyle = `rgb(${r},${g},${b})`
    ctx.fillRect(i, ch - 8, 1, 8)
  }
}

/* ------------------------------------------------------------------ *
 * Shared styles
 * ------------------------------------------------------------------ */

const GLASS: CSSProperties = {
  background: 'linear-gradient(158deg, rgba(10, 16, 32, 0.95), rgba(4, 8, 18, 0.97))',
  border: '1px solid rgba(56, 189, 248, 0.28)',
  borderRadius: 18,
  boxShadow: '0 26px 64px rgba(0, 0, 0, 0.6), inset 0 1px 0 rgba(255, 255, 255, 0.07)',
  backdropFilter: 'blur(18px)',
  color: '#e2e8f0',
  fontFamily: 'ui-sans-serif, system-ui, -apple-system, "Segoe UI", Roboto, sans-serif',
  WebkitFontSmoothing: 'antialiased',
}

const SECTION: CSSProperties = {
  fontSize: 10,
  letterSpacing: '0.14em',
  textTransform: 'uppercase',
  color: '#7dd3fc',
  fontWeight: 700,
  margin: '14px 0 6px',
}

const BTN: CSSProperties = {
  appearance: 'none',
  border: '1px solid rgba(148, 163, 184, 0.25)',
  background: 'rgba(255, 255, 255, 0.05)',
  color: '#cbd5e1',
  borderRadius: 10,
  padding: '7px 10px',
  fontSize: 11,
  fontWeight: 600,
  cursor: 'pointer',
  lineHeight: 1.2,
  textAlign: 'center',
}

function HudButton({
  active,
  onClick,
  children,
  tone,
}: {
  active?: boolean
  onClick: () => void
  children: ReactNode
  tone?: 'primary' | 'danger'
}) {
  const style: CSSProperties = {
    ...BTN,
    background: active
      ? 'linear-gradient(140deg, rgba(14, 165, 233, 0.95), rgba(2, 132, 199, 0.95))'
      : tone === 'danger'
        ? 'rgba(190, 18, 60, 0.22)'
        : tone === 'primary'
          ? 'rgba(14, 165, 233, 0.18)'
          : 'rgba(255, 255, 255, 0.05)',
    borderColor: active
      ? 'rgba(125, 211, 252, 0.75)'
      : tone === 'danger'
        ? 'rgba(248, 113, 113, 0.45)'
        : 'rgba(148, 163, 184, 0.25)',
    color: active ? '#f0f9ff' : tone === 'danger' ? '#fecaca' : '#cbd5e1',
  }
  return (
    <button type="button" style={style} onClick={onClick}>
      {children}
    </button>
  )
}

function Row({ children, gap = 6 }: { children: ReactNode; gap?: number }) {
  return <div style={{ display: 'flex', gap, flexWrap: 'wrap' }}>{children}</div>
}

function Grid2({ children }: { children: ReactNode }) {
  return (
    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 6 }}>{children}</div>
  )
}

/* ------------------------------------------------------------------ *
 * HUD
 * ------------------------------------------------------------------ */

export function SpatialLabDemoHud() {
  const [open, setOpen] = useState(false)
  const [tab, setTab] = useState<TabId>('mesh')
  const [tourStep, setTourStep] = useState(-1)
  const canvasRef = useRef<HTMLCanvasElement | null>(null)
  const tourTimer = useRef<number | null>(null)

  const demoMode = useWorkspace((s) => s.demoMode)
  const meshMode = useWorkspace((s) => s.meshMode)
  const meshLod = useWorkspace((s) => s.meshLod)
  const meshFrozen = useWorkspace((s) => s.meshFrozen)
  const cameraOn = useWorkspace((s) => s.cameraOn)
  const npuMode = useWorkspace((s) => s.npuMode)
  const refinedLayoutMode = useWorkspace((s) => s.refinedLayoutMode)
  const nimAnalysis = useWorkspace((s) => s.nimAnalysis)
  const noteCount = useWorkspace((s) => s.spatialNotes.length)
  const testedFeatures = useWorkspace((s) => s.testedFeatures)
  const demoTourRunning = useWorkspace((s) => s.demoTourRunning)
  const hidden = useWorkspace((s) => s.hidden)
  const undockedViews = useWorkspace((s) => s.undockedViews)

  const testedCount = FEATURES.filter((feature) => testedFeatures[feature.key]).length

  /* --- live NPU preview canvas --- */
  useEffect(() => {
    const canvas = canvasRef.current
    if (!canvas) return
    const ctx = canvas.getContext('2d')
    if (!ctx) return

    const scratch = document.createElement('canvas')
    scratch.width = 96
    scratch.height = 50

    let raf = 0
    const start = performance.now()
    const render = (now: number) => {
      const t = (now - start) / 1000
      if (npuMode === 'depth') {
        drawDepth(ctx, scratch.width, scratch.height, t, scratch)
      } else if (cameraOn) {
        drawPassthrough(ctx, canvas.width, canvas.height, t)
      } else {
        drawIdle(ctx, canvas.width, canvas.height, t)
      }
      raf = requestAnimationFrame(render)
    }
    raf = requestAnimationFrame(render)
    return () => cancelAnimationFrame(raf)
  }, [cameraOn, npuMode])

  /* --- automated tour --- */
  const stopTour = useCallback(() => {
    if (tourTimer.current !== null) {
      window.clearInterval(tourTimer.current)
      tourTimer.current = null
    }
    useWorkspace.getState().setDemoTourRunning(false)
    setTourStep(-1)
  }, [])

  const startTour = useCallback(() => {
    if (tourTimer.current !== null) window.clearInterval(tourTimer.current)
    const state = useWorkspace.getState()
    state.setDemoTourRunning(true)
    let index = 0
    const tick = () => {
      if (index >= TOUR_STEPS.length) {
        if (tourTimer.current !== null) window.clearInterval(tourTimer.current)
        tourTimer.current = null
        useWorkspace.getState().setDemoTourRunning(false)
        setTourStep(TOUR_STEPS.length - 1)
        useWorkspace.getState().setStatus('Tour completado: 14/14 funciones verificadas')
        return
      }
      const step = TOUR_STEPS[index]
      step.run()
      setTourStep(index)
      setTab(step.tab)
      setOpen(true)
      index += 1
    }
    tick()
    tourTimer.current = window.setInterval(tick, 1300)
  }, [])

  useEffect(() => () => stopTour(), [stopTour])

  const tested = (key: string) => Boolean(testedFeatures[key])

  const wrapperStyle: CSSProperties = {
    position: 'fixed',
    right: 16,
    bottom: 16,
    zIndex: 60,
    display: 'flex',
    flexDirection: 'column',
    alignItems: 'flex-end',
    gap: 10,
  }

  const pillStyle: CSSProperties = {
    ...BTN,
    display: 'inline-flex',
    alignItems: 'center',
    gap: 8,
    padding: '10px 16px',
    fontSize: 12,
    borderRadius: 999,
    border: '1px solid rgba(56, 189, 248, 0.45)',
    background: 'linear-gradient(140deg, rgba(12, 74, 110, 0.92), rgba(8, 20, 40, 0.94))',
    color: '#e0f2fe',
    boxShadow: '0 12px 32px rgba(0, 0, 0, 0.5)',
    cursor: 'pointer',
    pointerEvents: 'auto',
  }

  return (
    <div style={wrapperStyle}>
      {open && (
        <div
          style={{
            ...GLASS,
            width: 390,
            maxHeight: '78vh',
            overflowY: 'auto',
            pointerEvents: 'auto',
            padding: 14,
          }}
        >
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              marginBottom: 10,
            }}
          >
            <div style={{ fontSize: 13, fontWeight: 700, color: '#f0f9ff' }}>🧪 Spatial Lab Demo</div>
            <div style={{ fontSize: 10, color: '#7dd3fc', fontWeight: 700 }}>
              {testedCount}/14 FUNCIONES
            </div>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(4, 1fr)', gap: 5, marginBottom: 10 }}>
            {TABS.map((entry) => (
              <button
                key={entry.id}
                type="button"
                onClick={() => setTab(entry.id)}
                style={{
                  ...BTN,
                  padding: '7px 4px',
                  fontSize: 10.5,
                  background:
                    tab === entry.id ? 'linear-gradient(140deg, #0ea5e9, #0369a1)' : 'rgba(255, 255, 255, 0.04)',
                  borderColor: tab === entry.id ? 'rgba(125, 211, 252, 0.7)' : 'rgba(148, 163, 184, 0.22)',
                  color: tab === entry.id ? '#f0f9ff' : '#94a3b8',
                }}
              >
                {entry.label}
              </button>
            ))}
          </div>

          {tab === 'mesh' && (
            <div>
              <div style={SECTION}>Modo demo</div>
              <Row>
                <HudButton
                  active={demoMode}
                  tone="primary"
                  onClick={() => useWorkspace.getState().setDemoMode(!demoMode)}
                >
                  {demoMode ? '⏻ Demo ON' : '⏻ Demo OFF'}
                </HudButton>
                <HudButton onClick={() => useWorkspace.getState().resetDemoState()}>↺ Reiniciar</HudButton>
              </Row>

              <div style={SECTION}>Scene Mesh</div>
              <Row>
                {MESH_MODES.map((mode) => (
                  <HudButton
                    key={mode.id}
                    active={meshMode === mode.id}
                    onClick={() => useWorkspace.getState().setMeshMode(mode.id)}
                  >
                    {mode.label}
                  </HudButton>
                ))}
              </Row>

              <div style={SECTION}>LOD del escaneo</div>
              <Row>
                {LODS.map((lod) => (
                  <HudButton
                    key={lod.id}
                    active={meshLod === lod.id}
                    onClick={() => useWorkspace.getState().setMeshLod(lod.id)}
                  >
                    {lod.label}
                  </HudButton>
                ))}
              </Row>

              <div style={SECTION}>Escaneo</div>
              <Row>
                <HudButton
                  active={meshFrozen}
                  onClick={() => useWorkspace.getState().toggleMeshFrozen()}
                >
                  {meshFrozen ? '❄ Congelado' : '▶ Escaneando'}
                </HudButton>
                <HudButton
                  tone="primary"
                  onClick={() => {
                    downloadPly()
                    useWorkspace.getState().markFeatureTested('ply_export')
                    useWorkspace.getState().setStatus('PLY exportado: room_scan_demo.ply')
                  }}
                >
                  ⬇ Exportar .PLY
                </HudButton>
              </Row>

              <div style={SECTION}>Layout refinado SpatialLM</div>
              <Row>
                {LAYOUT_MODES.map((mode) => (
                  <HudButton
                    key={mode.id}
                    active={refinedLayoutMode === mode.id}
                    onClick={() => useWorkspace.getState().setRefinedLayoutMode(mode.id)}
                  >
                    {mode.label}
                  </HudButton>
                ))}
              </Row>

              <div
                style={{
                  marginTop: 12,
                  fontSize: 10.5,
                  lineHeight: 1.55,
                  color: '#94a3b8',
                }}
              >
                Habitación sintética 4.8 × 2.8 × 4.6 m con planta, muros, puerta, ventana y mobiliario
                segmentado semánticamente. El .PLY se genera con XYZ, normales y color RGB por clase.
              </div>
            </div>
          )}

          {tab === 'npu' && (
            <div>
              <div style={SECTION}>Vista previa de la NPU</div>
              <canvas
                ref={canvasRef}
                width={320}
                height={165}
                style={{
                  width: '100%',
                  height: 'auto',
                  display: 'block',
                  borderRadius: 12,
                  border: '1px solid rgba(56, 189, 248, 0.3)',
                  background: '#050912',
                }}
              />

              <div style={SECTION}>Pipelines</div>
              <Grid2>
                <HudButton
                  active={cameraOn}
                  onClick={() => useWorkspace.getState().setCameraOn(!cameraOn)}
                >
                  📷 Cámara {cameraOn ? 'ON' : 'OFF'}
                </HudButton>
                <HudButton
                  active={npuMode === 'depth'}
                  onClick={() => useWorkspace.getState().setNpuMode(npuMode === 'depth' ? 'off' : 'depth')}
                >
                  🟣 Depth-Anything-V2
                </HudButton>
                <HudButton
                  active={npuMode === 'yolo'}
                  onClick={() => useWorkspace.getState().setNpuMode(npuMode === 'yolo' ? 'off' : 'yolo')}
                >
                  🟢 YOLOv11 3D
                </HudButton>
                <HudButton tone="danger" onClick={() => useWorkspace.getState().setNpuMode('off')}>
                  ⏹ Parar NPU
                </HudButton>
              </Grid2>

              <div style={SECTION}>Detecciones COCO</div>
              <div style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                {DETECTIONS.map((detection) => (
                  <div
                    key={detection.id}
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      gap: 8,
                      fontSize: 11,
                      padding: '4px 6px',
                      borderRadius: 8,
                      background: 'rgba(255, 255, 255, 0.035)',
                    }}
                  >
                    <span style={{ color: '#e2e8f0', flex: 1 }}>{detection.label}</span>
                    <span style={{ color: '#22d3ee', width: 38, textAlign: 'right' }}>
                      {detection.confidence}%
                    </span>
                    <span style={{ color: '#94a3b8', width: 44, textAlign: 'right' }}>
                      {detection.distance}
                    </span>
                  </div>
                ))}
              </div>

              <div style={SECTION}>NIM VLM</div>
              <HudButton
                tone="primary"
                onClick={() => useWorkspace.getState().triggerNimDemo()}
              >
                ✨ Ejecutar análisis NIM VLM
              </HudButton>
              <div
                style={{
                  marginTop: 8,
                  fontSize: 10.5,
                  lineHeight: 1.6,
                  color: nimAnalysis ? '#cbd5e1' : '#64748b',
                  padding: 10,
                  borderRadius: 10,
                  border: '1px solid rgba(148, 163, 184, 0.18)',
                  background: 'rgba(15, 23, 42, 0.45)',
                }}
              >
                {nimAnalysis ?? 'Sin análisis todavía. Ejecutá el análisis multimodal para ver el resultado.'}
              </div>
            </div>
          )}

          {tab === 'workspace' && (
            <div>
              <div style={SECTION}>Notas espaciales 3D</div>
              <Row>
                <HudButton tone="primary" onClick={() => useWorkspace.getState().spawnSpatialNote()}>
                  + Nota 3D
                </HudButton>
                <HudButton onClick={() => useWorkspace.getState().clearSpatialNotes()}>
                  🗑 Limpiar ({noteCount})
                </HudButton>
              </Row>

              <div style={SECTION}>Paneles del workspace</div>
              <Grid2>
                <HudButton
                  active={!hidden.code}
                  onClick={() => useWorkspace.getState().toggleHidden('code')}
                >
                  💻 wZed Studio
                </HudButton>
                <HudButton
                  active={!hidden.preview}
                  onClick={() => useWorkspace.getState().toggleHidden('preview')}
                >
                  🌐 Web Preview
                </HudButton>
                <HudButton
                  active={!hidden.carousel}
                  onClick={() => useWorkspace.getState().toggleHidden('carousel')}
                >
                  🎠 Carrusel
                </HudButton>
                <HudButton
                  active={!hidden.graph}
                  onClick={() => useWorkspace.getState().toggleHidden('graph')}
                >
                  💡 IdeaGraph
                </HudButton>
                <HudButton
                  active={!hidden.archive}
                  onClick={() => useWorkspace.getState().toggleHidden('archive')}
                >
                  🗂 Bandejas
                </HudButton>
                <HudButton onClick={() => useWorkspace.getState().showAll()}>👁 Mostrar todo</HudButton>
              </Grid2>

              <div style={SECTION}>Vistas flotantes</div>
              <Grid2>
                {(['terminal', 'explorer', 'ai'] as const).map((view) => (
                  <HudButton
                    key={view}
                    active={Boolean(undockedViews[view])}
                    onClick={() => useWorkspace.getState().toggleDockView(view)}
                  >
                    ⇱ {view.toUpperCase()}
                  </HudButton>
                ))}
                <HudButton onClick={() => useWorkspace.getState().recenter()}>🎯 Recentrar</HudButton>
              </Grid2>

              <div style={SECTION}>Voz y contenido</div>
              <Grid2>
                <HudButton onClick={() => useWorkspace.getState().spawnSpotlight()}>✦ Spotlight</HudButton>
                <HudButton
                  onClick={() => {
                    const state = useWorkspace.getState()
                    const next = ORB_STATES[(ORB_STATES.indexOf(state.orb) + 1) % ORB_STATES.length]
                    state.setOrb(next)
                    state.setStatus(`Orbe: ${next}`)
                  }}
                >
                  ◉ Orbe: estado
                </HudButton>
                <HudButton tone="primary" onClick={() => runVoiceDemo()}>
                  🎙 Hey Buddy
                </HudButton>
                <HudButton
                  onClick={() => {
                    const state = useWorkspace.getState()
                    state.setTranscript(['Demo espacial: 14 funciones verificadas en el Scene Mesh, la NPU y el workspace.'])
                    state.setStatus('Transcripción actualizada')
                  }}
                >
                  📝 Transcripción
                </HudButton>
              </Grid2>
            </div>
          )}

          {tab === 'tour' && (
            <div>
              <div style={SECTION}>Checklist del tour</div>
              <div style={{ display: 'flex', flexDirection: 'column', gap: 3 }}>
                {FEATURES.map((feature, index) => {
                  const done = tested(feature.key)
                  const active = tourStep === index
                  return (
                    <div
                      key={feature.key}
                      style={{
                        display: 'flex',
                        alignItems: 'center',
                        gap: 8,
                        fontSize: 11,
                        padding: '5px 8px',
                        borderRadius: 8,
                        background: active
                          ? 'rgba(14, 165, 233, 0.18)'
                          : done
                            ? 'rgba(16, 185, 129, 0.1)'
                            : 'rgba(255, 255, 255, 0.035)',
                        border: active ? '1px solid rgba(125, 211, 252, 0.5)' : '1px solid transparent',
                      }}
                    >
                      <span style={{ width: 14, color: done ? '#34d399' : '#475569' }}>
                        {done ? '✓' : '○'}
                      </span>
                      <span style={{ color: done ? '#a7f3d0' : '#cbd5e1', flex: 1 }}>{feature.label}</span>
                      <span style={{ color: '#64748b', fontSize: 9.5 }}>{index + 1}/14</span>
                    </div>
                  )
                })}
              </div>

              <div
                style={{
                  marginTop: 10,
                  height: 6,
                  borderRadius: 999,
                  background: 'rgba(148, 163, 184, 0.18)',
                  overflow: 'hidden',
                }}
              >
                <div
                  style={{
                    width: `${(testedCount / FEATURES.length) * 100}%`,
                    height: '100%',
                    background: 'linear-gradient(90deg, #10b981, #38bdf8)',
                    transition: 'width 240ms ease',
                  }}
                />
              </div>

              <div style={{ marginTop: 12 }}>
                {demoTourRunning ? (
                  <HudButton tone="danger" onClick={stopTour}>
                    ⏹ Detener tour
                  </HudButton>
                ) : (
                  <HudButton tone="primary" onClick={startTour}>
                    ▶ Probar Todo (Tour Auto)
                  </HudButton>
                )}
              </div>

              <div style={{ marginTop: 8, fontSize: 10.5, lineHeight: 1.55, color: '#94a3b8' }}>
                El tour automático recorre las 14 funciones, un paso cada 1.3 s, y va cambiando de pestaña para
                que puedas ver cada resultado en 3D.
              </div>
            </div>
          )}
        </div>
      )}

      <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
        {demoTourRunning && (
          <button
            type="button"
            style={{
              ...BTN,
              display: 'inline-flex',
              alignItems: 'center',
              gap: 6,
              padding: '10px 14px',
              fontSize: 12,
              borderRadius: 999,
              border: '1px solid rgba(248, 113, 113, 0.55)',
              background: 'linear-gradient(140deg, rgba(190, 18, 60, 0.92), rgba(136, 19, 55, 0.94))',
              color: '#fee2e2',
              boxShadow: '0 12px 32px rgba(0, 0, 0, 0.5)',
              cursor: 'pointer',
              pointerEvents: 'auto',
            }}
            onClick={stopTour}
          >
            ⏹ Detener tour
          </button>
        )}
        <button type="button" style={pillStyle} onClick={() => setOpen((value) => !value)}>
          <span>🧪</span>
          <span>Spatial Lab Demo ({testedCount}/14)</span>
        </button>
      </div>
    </div>
  )
}

export default SpatialLabDemoHud
