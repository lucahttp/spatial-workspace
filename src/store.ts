import { create } from 'zustand'
import { playArchiveSound, playClickSound, playGrabSound, playSpotlightSound, playTrashSound, playUndockSound } from './sound'
import { layout } from './theme'

export type OrbState =
  | 'breathing'
  | 'listening'
  | 'searching'
  | 'working'
  | 'solving'
  | 'connecting'
  | 'weaving'
  | 'composing'
  | 'shaping'

export type Card = {
  id: string
  badge: string
  title: string
  url: string
  summary: string
  /** true for the "+ Spotlight" seed card */
  isSpotlight?: boolean
  favorite?: boolean
  rating?: number
  readProgress?: number
  /** When detached, card floats independently in 3D space outside carousel */
  detached?: boolean
  position?: [number, number, number]
  rotation?: [number, number, number]
}

export type Source = {
  id: string
  title: string
  badge: string
  url: string
}

export type Droplet = {
  id: string
  start: [number, number, number]
  end: [number, number, number]
}

export type Mode = 'carousel' | 'focus'

/** Scene Mesh render mode produced by the synthetic room scan. */
export type MeshMode = 'off' | 'semantic' | 'occlusion' | 'reskin'

/** Scene Mesh level of detail (wireframe subdivision density). */
export type MeshLod = 'coarse' | 'medium' | 'fine'

/** NPU pipeline currently running on device. */
export type NpuMode = 'off' | 'depth' | 'yolo'

/** SpatialLM refined room layout overlay. */
export type RefinedLayoutMode = 'off' | 'wireframe' | 'occlusion' | 'reskin'

/** A 3D sticky note anchored in world space. */
export type SpatialNoteItem = {
  id: string
  text: string
  color: string
  position: [number, number, number]
}

type Workspace = {
  cards: Card[]
  selectedId: string | null
  sources: Source[]
  orb: OrbState
  transcript: string[]
  mode: Mode
  /** panel id -> hidden */
  hidden: Record<string, boolean>
  /** last action, surfaced in the status line */
  status: string
  /** bumped to ask the workspace to re-anchor at eye height */
  recenterTick: number
  /** active animated droplets travelling to IdeaGraph */
  droplets: Droplet[]

  /** Spatial transforms for movable groups & objects */
  carouselPosition: [number, number, number]
  carouselRotation: [number, number, number]
  graphPosition: [number, number, number]
  graphRotation: [number, number, number]
  orbPosition: [number, number, number]
  archivePosition: [number, number, number]
  trashPosition: [number, number, number]
  isGripActive: boolean

  /** wZed Studio View Undocking & Floating Window Positions */
  undockedViews: Record<string, boolean>
  viewPositions: Record<string, [number, number, number]>

  /** Voice interaction & Hey-Buddy wake word state */
  voiceListening: boolean
  voiceTranscript: string
  voiceResponse: string | null
  wakeWordEnabled: boolean

  /** --- Spatial Lab Demo (synthetic scene mesh / NPU / SpatialLM) --- */
  /** master switch for the whole Spatial Lab demo */
  demoMode: boolean
  /** Scene Mesh render mode */
  meshMode: MeshMode
  /** Scene Mesh level of detail */
  meshLod: MeshLod
  /** freeze the live scan sweep animation */
  meshFrozen: boolean
  /** passthrough camera feed visible */
  cameraOn: boolean
  /** on-device NPU pipeline */
  npuMode: NpuMode
  /** SpatialLM refined layout overlay */
  refinedLayoutMode: RefinedLayoutMode
  /** latest multimodal analysis produced by the NIM VLM */
  nimAnalysis: string | null
  /** 3D spatial notes anchored in the scene */
  spatialNotes: SpatialNoteItem[]
  /** feature key -> already exercised at least once */
  testedFeatures: Record<string, boolean>
  /** true while the automated 14-step tour is running */
  demoTourRunning: boolean

  select: (id: string) => void
  toggleFavorite: (id: string) => void
  setRating: (id: string, rating: number) => void
  setProgress: (id: string, progress: number) => void
  spawnSpotlight: (custom?: { title: string; summary: string; badge: string; url: string }) => void
  archive: (id: string, startPos?: [number, number, number]) => void
  discard: (id: string) => void
  detachCard: (id: string, position?: [number, number, number]) => void
  reattachCard: (id: string) => void
  updateCardTransform: (id: string, pos: [number, number, number], rot?: [number, number, number]) => void
  setCarouselTransform: (pos: [number, number, number], rot?: [number, number, number]) => void
  setGraphTransform: (pos: [number, number, number], rot?: [number, number, number]) => void
  setOrbPosition: (pos: [number, number, number]) => void
  setArchivePosition: (pos: [number, number, number]) => void
  setTrashPosition: (pos: [number, number, number]) => void
  setIsGripActive: (active: boolean) => void
  undockView: (viewId: string) => void
  dockView: (viewId: string) => void
  toggleDockView: (viewId: string) => void
  updateViewPosition: (viewId: string, pos: [number, number, number]) => void
  setVoiceListening: (v: boolean) => void
  setVoiceTranscript: (t: string) => void
  setVoiceResponse: (r: string | null) => void
  setWakeWordEnabled: (v: boolean) => void
  removeDroplet: (id: string) => void
  setOrb: (s: OrbState) => void
  setTranscript: (lines: string[]) => void
  setStatus: (s: string) => void
  toggleMode: (m: Mode) => void
  toggleHidden: (id: string) => void
  showAll: () => void
  recenter: () => void

  /** --- Spatial Lab Demo actions --- */
  setDemoMode: (on: boolean) => void
  setMeshMode: (mode: MeshMode) => void
  setMeshLod: (lod: MeshLod) => void
  toggleMeshFrozen: () => void
  setCameraOn: (on: boolean) => void
  setNpuMode: (mode: NpuMode) => void
  setRefinedLayoutMode: (mode: RefinedLayoutMode) => void
  triggerNimDemo: () => void
  spawnSpatialNote: (text?: string) => void
  clearSpatialNotes: () => void
  markFeatureTested: (key: string) => void
  setDemoTourRunning: (running: boolean) => void
  resetDemoState: () => void
}

const SEED: Card[] = [
  {
    id: 'spotlight',
    badge: 'SPOTLIGHT',
    title: '+ Nueva búsqueda',
    url: 'spotlight://new',
    summary: 'Buscar, crear un Google Doc o abrir una fuente nueva.',
    isSpotlight: true,
  },
  {
    id: 'doc-spatial',
    badge: 'GOOGLE DOC',
    title: 'Diseño Spatial UI en Pico',
    url: 'https://docs.google.com/spatial-pico-spec',
    summary: 'Especificación de ventanas con barrita inferior, snap magnético y grafo de ideas.',
    favorite: true,
    rating: 5,
    readProgress: 65,
  },
  {
    id: 'web-wolvic',
    badge: 'WEB',
    title: 'Wolvic & WebXR Layers',
    url: 'https://wolvic.com/webxr-layers',
    summary: 'Integración de navegador espacial multi-ventana y puente nativo SystemBridge.',
    favorite: false,
    rating: 4,
    readProgress: 40,
  },
  {
    id: 'note-xr',
    badge: 'RESEARCH PAPER',
    title: 'Spatial Ergonomics 2026',
    url: 'https://arxiv.org/abs/spatial-ux-2026',
    summary: 'Cono de confort visual de 33.5 grados, anti-fatiga cervical y físicas magnéticas.',
    favorite: true,
    rating: 5,
    readProgress: 85,
  },
]

export const useWorkspace = create<Workspace>((set, get) => ({
  cards: SEED,
  selectedId: SEED[1].id,
  sources: [
    {
      id: 'src-seed',
      title: 'Arquitectura WebXR Pico',
      badge: 'DOC',
      url: 'https://developer.picoxr.com/webxr',
    },
  ],
  orb: 'breathing',
  transcript: ['Asistente espacial listo. Apuntá a una tarjeta o hablale al Orbe.'],
  mode: 'carousel',
  hidden: {},
  status: 'Apuntá a una tarjeta, al dock o arrastrá a las bandejas',
  recenterTick: 0,
  droplets: [],
  carouselPosition: [0, 0, 0],
  carouselRotation: [0, 0, 0],
  graphPosition: [layout.graphX, layout.graphY, layout.graphZ],
  graphRotation: [0, 0, 0],
  orbPosition: [layout.leftX, layout.orbY, layout.orbZ],
  archivePosition: [-layout.padX, layout.padY, layout.padZ],
  trashPosition: [layout.padX, layout.padY, layout.padZ],
  isGripActive: false,
  undockedViews: {},
  viewPositions: {
    terminal: [0.65, -0.15, -1.05],
    explorer: [-0.68, 0.22, -1.15],
    ai: [0.72, 0.28, -1.18],
    git: [-0.65, -0.18, -1.05],
    search: [0.0, 0.45, -1.2],
  },
  voiceListening: false,
  voiceTranscript: '',
  voiceResponse: null,
  wakeWordEnabled: false,

  demoMode: false,
  meshMode: 'off',
  meshLod: 'medium',
  meshFrozen: false,
  cameraOn: false,
  npuMode: 'off',
  refinedLayoutMode: 'off',
  nimAnalysis: null,
  spatialNotes: [],
  testedFeatures: {},
  demoTourRunning: false,

  select: (id) => {
    playClickSound()
    set({ selectedId: id, mode: 'focus' })
    const card = get().cards.find((c) => c.id === id)
    if (card && !card.isSpotlight) {
      set({
        orb: 'working',
        transcript: [`Leyendo: ${card.title}`, `URL: ${card.url}`, 'Listo para archivar en Idea o descartar.'],
      })
      setTimeout(() => set({ orb: 'breathing' }), 2000)
    }
  },

  toggleFavorite: (id) => {
    playClickSound()
    set({
      cards: get().cards.map((c) => (c.id === id ? { ...c, favorite: !c.favorite } : c)),
    })
  },

  setRating: (id, rating) => {
    playClickSound()
    set({
      cards: get().cards.map((c) => (c.id === id ? { ...c, rating } : c)),
    })
  },

  setProgress: (id, progress) => {
    set({
      cards: get().cards.map((c) => (c.id === id ? { ...c, readProgress: progress } : c)),
    })
  },

  spawnSpotlight: (custom) => {
    playSpotlightSound()
    const n = get().cards.length + 1
    const card: Card = custom
      ? {
          id: `custom-${Date.now()}`,
          badge: custom.badge || 'SPOTLIGHT',
          title: custom.title,
          url: custom.url || `spotlight://doc-${n}`,
          summary: custom.summary,
        }
      : {
          id: `gen-${Date.now()}`,
          badge: `SPOTLIGHT #${n}`,
          title: `Fuente XR #${n}: Spatial UI`,
          url: `https://docs.google.com/xr-note-${n}`,
          summary: 'Documento generado desde Spotlight con soporte de arrastre y archivo directo.',
        }
    set({
      cards: [...get().cards, card],
      selectedId: card.id,
      orb: 'searching',
      status: `Nueva tarjeta: ${card.title}`,
      transcript: [`Buscando fuentes para "${card.title}"…`, 'Tarjeta añadida al Carrusel de cosas.'],
    })
    setTimeout(() => set({ orb: 'composing' }), 900)
    setTimeout(() => set({ orb: 'breathing' }), 2600)
  },

  archive: (id, startPos) => {
    const card = get().cards.find((c) => c.id === id)
    if (!card || card.isSpotlight) return
    playArchiveSound()

    const dropStart: [number, number, number] = startPos || [-layout.padX, layout.padY, layout.padZ]
    const dropEnd: [number, number, number] = [layout.graphX, layout.graphY, layout.graphZ]
    const newDroplet: Droplet = {
      id: `drop-${Date.now()}`,
      start: dropStart,
      end: dropEnd,
    }

    set({
      cards: get().cards.filter((c) => c.id !== id),
      sources: [...get().sources, { id: card.id, title: card.title, badge: card.badge, url: card.url }],
      orb: 'connecting',
      status: `Archivado en Idea: ${card.title}`,
      transcript: [`"${card.title}" sumado al grafo de Idea y Fuentes.`, 'Nodo conectado con éxito.'],
      droplets: [...get().droplets, newDroplet],
    })

    setTimeout(() => set({ orb: 'weaving' }), 500)
    setTimeout(() => set({ orb: 'breathing' }), 2200)
  },

  discard: (id) => {
    const card = get().cards.find((c) => c.id === id)
    if (!card || card.isSpotlight) return
    playTrashSound()
    set({
      cards: get().cards.filter((c) => c.id !== id),
      orb: 'shaping',
      status: `Descartado a Basura: ${card.title}`,
      transcript: [`Tarjeta descartada: "${card.title}".`],
    })
    setTimeout(() => set({ orb: 'breathing' }), 1400)
  },

  detachCard: (id, position) => {
    playClickSound()
    const card = get().cards.find((c) => c.id === id)
    if (!card) return
    const defaultPos: [number, number, number] = position || [0, layout.carouselY + 0.1, -0.9]
    set({
      cards: get().cards.map((c) =>
        c.id === id ? { ...c, detached: true, position: defaultPos, rotation: [0, 0, 0] } : c
      ),
      status: `Tarjeta desprendida: ${card.title} (flotante)`,
      transcript: [`"${card.title}" extraída del carrusel. Puedes moverla libremente.`],
    })
  },

  reattachCard: (id) => {
    playClickSound()
    const card = get().cards.find((c) => c.id === id)
    if (!card) return
    set({
      cards: get().cards.map((c) =>
        c.id === id ? { ...c, detached: false, position: undefined, rotation: undefined } : c
      ),
      status: `Tarjeta re-acoplada al carrusel: ${card.title}`,
      transcript: [`"${card.title}" devuelta al Carrusel de fuentes.`],
    })
  },

  updateCardTransform: (id, pos, rot) => {
    set({
      cards: get().cards.map((c) =>
        c.id === id ? { ...c, position: pos, rotation: rot || c.rotation } : c
      ),
    })
  },

  setCarouselTransform: (carouselPosition, carouselRotation) => {
    set({
      carouselPosition,
      carouselRotation: carouselRotation || get().carouselRotation,
    })
  },

  setGraphTransform: (graphPosition, graphRotation) => {
    playGrabSound()
    set({
      graphPosition,
      graphRotation: graphRotation || get().graphRotation,
    })
  },

  setOrbPosition: (orbPosition) => { playGrabSound(); set({ orbPosition }) },
  setArchivePosition: (archivePosition) => { playGrabSound(); set({ archivePosition }) },
  setTrashPosition: (trashPosition) => { playGrabSound(); set({ trashPosition }) },
  setIsGripActive: (isGripActive) => set({ isGripActive }),
  undockView: (viewId) => {
    playClickSound()
    playUndockSound()
    set({
      undockedViews: { ...get().undockedViews, [viewId]: true },
      status: `Vista desacoplada como ventana flotante: ${viewId.toUpperCase()}`,
      transcript: [`${viewId.toUpperCase()} desacoplada. Puedes moverla en el espacio con dos manos.`],
    })
  },
  dockView: (viewId) => {
    playClickSound()
    const next = { ...get().undockedViews }
    delete next[viewId]
    set({
      undockedViews: next,
      status: `Vista re-acoplada al editor: ${viewId.toUpperCase()}`,
      transcript: [`${viewId.toUpperCase()} re-acoplada al panel principal de wZed.`],
    })
  },
  toggleDockView: (viewId) => {
    if (get().undockedViews[viewId]) {
      get().dockView(viewId)
    } else {
      get().undockView(viewId)
    }
  },
  updateViewPosition: (viewId, pos) => {
    set({
      viewPositions: { ...get().viewPositions, [viewId]: pos },
    })
  },
  setVoiceListening: (voiceListening) => set({ voiceListening }),
  setVoiceTranscript: (voiceTranscript) => set({ voiceTranscript }),
  setVoiceResponse: (voiceResponse) => set({ voiceResponse }),
  setWakeWordEnabled: (wakeWordEnabled) => set({ wakeWordEnabled }),

  removeDroplet: (id) => {
    set({ droplets: get().droplets.filter((d) => d.id !== id) })
  },

  setOrb: (orb) => set({ orb }),
  setTranscript: (transcript) => set({ transcript }),
  setStatus: (status) => set({ status }),
  recenter: () => set({ recenterTick: get().recenterTick + 1 }),
  toggleMode: (mode) => set({ mode }),
  toggleHidden: (id) => set({ hidden: { ...get().hidden, [id]: !get().hidden[id] } }),
  showAll: () => set({ hidden: {} }),

  /* ------------------------------------------------------------------ *
   * Spatial Lab Demo actions
   * ------------------------------------------------------------------ */

  setDemoMode: (on) => {
    if (on) {
      set({
        demoMode: true,
        meshMode: 'semantic',
        testedFeatures: { ...get().testedFeatures, scene_mesh: true },
        status: 'Spatial Lab: Scene Mesh semántico activo',
        transcript: ['Scene Mesh sintético cargado: planta + muros + mobiliario segmentado.'],
      })
      return
    }
    set({
      demoMode: false,
      meshMode: 'off',
      cameraOn: false,
      npuMode: 'off',
      refinedLayoutMode: 'off',
      status: 'Spatial Lab: demo desactivada',
    })
  },

  setMeshMode: (mode) => {
    set({
      meshMode: mode,
      demoMode: mode === 'off' ? false : true,
      testedFeatures:
        mode === 'off'
          ? get().testedFeatures
          : { ...get().testedFeatures, scene_mesh: true },
    })
  },

  setMeshLod: (lod) => {
    set({
      meshLod: lod,
      testedFeatures: { ...get().testedFeatures, mesh_lod: true },
      status: `Scene Mesh LOD: ${lod}`,
    })
  },

  toggleMeshFrozen: () => {
    const next = !get().meshFrozen
    set({
      meshFrozen: next,
      status: next ? 'Escaneo congelado' : 'Escaneo reanudado',
    })
  },

  setCameraOn: (on) => {
    set({
      cameraOn: on,
      testedFeatures: on ? { ...get().testedFeatures, camera_feed: true } : get().testedFeatures,
      status: on ? 'Feed passthrough de cámara activo' : 'Feed passthrough de cámara apagado',
    })
  },

  setNpuMode: (mode) => {
    set({
      npuMode: mode,
      testedFeatures:
        mode === 'off'
          ? get().testedFeatures
          : {
              ...get().testedFeatures,
              ...(mode === 'depth' ? { depth_npu: true } : { yolo_3d: true }),
            },
      status:
        mode === 'depth'
          ? 'Depth-Anything-V2 corriendo en la NPU'
          : mode === 'yolo'
            ? 'YOLOv11 3D corriendo en la NPU'
            : 'NPU en reposo',
    })
  },

  setRefinedLayoutMode: (mode) => {
    set({
      refinedLayoutMode: mode,
      testedFeatures:
        mode === 'off'
          ? get().testedFeatures
          : { ...get().testedFeatures, spatiallm_layout: true },
      status:
        mode === 'off'
          ? 'Layout refinado SpatialLM oculto'
          : `Layout refinado SpatialLM: ${mode}`,
    })
  },

  triggerNimDemo: () => {
    const analysis =
      'Análisis multimodal (NIM VLM + Depth + YOLO): escritorio de trabajo en un home office. ' +
      'Se detectan 1 mesa de comedor, 1 silla, 1 laptop, 1 televisor, 1 sofá y 1 planta en maceta. ' +
      'Profundidad estimada entre 1.1 m y 2.4 m; luz lateral cálida entrando por la ventana derecha. ' +
      'Layout SpatialLM sugerido: liberar 0.9 m de pasillo central, rotar la silla 15° hacia el ASA ' +
      'y reubicar la planta junto a la ventana para ganar luz natural. ' +
      'Confianza del análisis: 92%. Objetos sin ocluir: 6/6.'
    set({
      nimAnalysis: analysis,
      testedFeatures: { ...get().testedFeatures, nim_vlm: true },
      status: 'NIM VLM: análisis multimodal listo',
      transcript: ['NIM VLM: 6 objetos COCO detectados y layout refinado propuesto.'],
    })
  },

  spawnSpatialNote: (text) => {
    const notes = get().spatialNotes
    const index = notes.length
    const palette = [
      '#ffe6a7',
      '#bff0d8',
      '#c7dcff',
      '#ffd0e8',
      '#e3d2ff',
      '#ffe0bd',
      '#c9f2f5',
      '#e4f5b8',
    ]
    const seeds = [
      'Mover la planta a la ventana para capturar más luz natural.',
      'Probar el modo oclusión: valida la profundidad real del pasillo.',
      'El escritorio queda despejado: ideal para el modo wireframe.',
      'Anotar la distancia mínima: 0.9 m de pasillo central.',
      'Validar el layout refinado con el sofá a la derecha.',
      'Probar la exportación .PLY y abrirla en un visor externo.',
      'Chequear que el feed de cámara no sature la NPU.',
      'Marcar esta nota como lista para la revisión del equipo.',
    ]
    const note: SpatialNoteItem = {
      id: `note-${Date.now()}-${index}`,
      text: text && text.trim().length > 0 ? text.trim() : seeds[index % seeds.length],
      color: palette[index % palette.length],
      position: [
        -0.45 + ((index * 0.16) % 0.9),
        1.12 + ((index % 4) * 0.11),
        -0.78 + ((index % 3) * 0.02),
      ],
    }
    const next = [...notes, note]
    set({
      spatialNotes: next.length > 24 ? next.slice(next.length - 24) : next,
      testedFeatures: { ...get().testedFeatures, spatial_notes: true },
      status: `Nota 3D añadida (${next.length})`,
    })
  },

  clearSpatialNotes: () => {
    set({ spatialNotes: [], status: 'Notas 3D limpiadas' })
  },

  markFeatureTested: (key) => {
    if (get().testedFeatures[key]) return
    set({ testedFeatures: { ...get().testedFeatures, [key]: true } })
  },

  setDemoTourRunning: (running) => set({ demoTourRunning: running }),

  resetDemoState: () => {
    set({
      demoMode: false,
      meshMode: 'off',
      meshLod: 'medium',
      meshFrozen: false,
      cameraOn: false,
      npuMode: 'off',
      refinedLayoutMode: 'off',
      nimAnalysis: null,
      spatialNotes: [],
      testedFeatures: {},
      demoTourRunning: false,
      status: 'Spatial Lab: estado reiniciado',
    })
  },
}))
