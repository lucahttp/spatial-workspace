# Plan para simplificar y aclarar Spatial Workspace XR (decidido)

**Decisiones tomadas (19/12/2026):**
1. **Alcance:** producto dual — **productividad** (ventanas, notas, web/PDF, voz) + **IA espacial** (generative UI, sensores, mapeo, agentes), con la IA accesible desde el menú, no invadiendo el escritorio.
2. **Interacción primaria:** **manos** (señalar → pinchar); controles PICO como alternativa secundaria.
3. **App web legada (`src/`):** se mueve a una rama `deprecated/webxr` y se saca del build principal.
4. **Experiencia de entrada:** escritorio espacial tipo **KDE Plasma / Windows**: al entrar solo se ve el **orbe de voz** y un **menú** para abrir apps y navegar; un **gestor de ventanas** administra lo que se abre.

**Objetivo:** que usar la app sea obvio y tranquilo, y que el código sea fácil de entender y mantener.
**Punto de partida:** `docs/ASSESSMENT-PROYECTO-2026-12.md`.
**Modelo de tipos (Windows / Volumes / Spaces):** ver `docs/MODELO-VENTANAS-VOLUMENES-ESPACIOS.md` (reemplaza el modelo “barra + lista” de la primera versión: el Menú pasa a ser un Volume interactivo y el escaneo/anclaje vive en un SpaceController).

---

## 1. Modelo de producto: escritorio espacial con gestor de ventanas

### 1.1 Lo que se ve al entrar
- **Fondo:** passthrough MR (o sala neutra en VR/desktop).
- **Orbe de voz** flotante al frente (~1.0–1.2 m, tamaño ~0.22 m), único elemento central. Estados: reposo, escuchando, pensando, hablando. Muestra una burbuja efímera con transcripción/respuesta; se desvanece sola.
- **Barra de escritorio mínima** (siempre accesible, discreta): `Menú` · `Ventanas` · `Voz` · `Ajustes`.
- **Nada más**: ni paneles, ni sensores, ni grafo, ni carrusel, ni debug. Todo lo demás se abre desde el menú o por voz.

### 1.2 El Menú (lanzador de apps)
Un panel visionOS frosted glass centrado frente al usuario, invocado con la barra `Menú`, gesto de palma o voz (“abrí el menú”). Es el “Inicio” del escritorio:

| Categoría | Apps |
|---|---|
| **Productividad** | Notas · Archivos/QuickLook (imagen, audio, modelo 3D, texto) · Web/PDF · Mapa 3D · Código (opcional) |
| **IA espacial** | Generar UI (`spatial-ui`) · Sensores (PICO) · Escanear habitación / Mapeo · Agentes y tareas (MCP / Orquestador) |
| **Sistema** | Ajustes · Ayuda · Recentrar escritorio · Diseño de ventanas (arco / cuadrícula / mesa) |

- Cada app tiene ícono, título corto y una línea de descripción (≤6 palabras).
- Botón primario grande por ítem; búsqueda por voz.
- Las apps “de desarrollador” (Sensor Lab completo, Orchestrator Hub, Idea Graph, Pads, Carousel) quedan en una sección **Avanzado** o se abren solo por voz/comando.

### 1.3 Gestor de ventanas
- Cada app se abre como **ventana espacial** (`SpatialPanel3D`, `SpatialVolume3D` o `SpatialWebPanel3D`) en el arco frontal a 1.25 m, o sobre mesa/pared si el usuario lo pide.
- **Barra de título inferior** común: agarrar (mover), orbe de cierre, minimizar, fijar (pin), anclar a superficie.
- **Ventanas abiertas:** la barra `Ventanas` abre una vista compacta (lista/tira) para enfocar, minimizar, cerrar o reordenar; también por voz (“mostrame las ventanas”, “cerrá notas”, “pasá a web”).
- **Foco:** la ventana apuntada/agarrada queda al frente; las demás se atenúan levemente.
- **Escritorio:** `Mostrar escritorio` (o `Inicio`) guarda y oculta todo dejando solo orbe + barra; `Recentrar` reubica todo frente al usuario.
- **Persistencia:** layout por sesión en `user://workspace_layout_xr.json`; al reabrir, se restauran ventanas abiertas (o se ofrece restaurar).
- **Una app = una instancia** por defecto (Notas/Web/Mapa); apps de IA pueden abrir varias (partes generativas, con tope).
- **Apertura desde IA:** siempre con preview + confirmación/undo (nada aparece de golpe).

### 1.4 Reglas de interacción (manos primero)
- **Manos:** señalar (índice extendido, resto cerrado) ~50 ms → aparece puntero; pinchar = click. Sin click por apoyar el dedo. Agarrar ventanas solo desde la barra u objeto explícito; dos manos = escalar/rotar.
- **Controles PICO (alternativa):** trigger = click; grip = mover; A/X = voz; stick = recentrar/profundidad.
- **Voz:** orbe o `Voz`; comandos de escritorio (“abrí notas en la pared”, “cerrá todo”, “ordenar ventanas”).
- **Ajustes visibles:** ~15 opciones en 4 secciones (Escritorio, Manos, Entorno, Voz); el resto en `Avanzado`.

---

## 2. Fase 0 — Congelar y ordenar la base (0,5–1 día)

| Acción | Criterio de hecho |
|---|---|
| Correr smoke + verify y **commit + tag** del estado verde (`v0.9-mr-baseline`) | `git status` limpio; APK reproducible desde el tag |
| Crear rama `deprecated/webxr` con `src/`, `index.html`, `package.json`, `vite.config.ts`, `ms.config.json`, `public/`, `memory-bank.md`, workflow `deploy.yml` | Rama creada; en `main` esas rutas ya no existen |
| Sacar Suite 5 (WebXR/Vite) de `verify_demo_features.py` y ajustar `build-xr.yml` | Verificación nativa pasa sin Node |
| Reescribir `README.md` raíz y `godot-spatial-workspace/README.md` | 1 página: qué es, cómo correr, instalar en PICO, mapa de carpetas |
| Crear `docs/ARCHITECTURE.md` enlazando assessment + este plan | Un solo documento de arquitectura vigente |

---

## 3. Fase 1 — Shell de escritorio y menú (3–5 días)

1. **`AppRegistry`** (`scripts/workspace/app_registry.gd`): catálogo declarativo de apps (id, título, categoría, ícono, tipo, factory, placement, singleton). El menú y el gestor de ventanas se generan desde acá.
2. **`DesktopShell`**: controla el estado “escritorio limpio” (solo orbe + barra), restauración de ventanas, `mostrar escritorio`, `recentrar`, organizar en arco/cuadrícula.
3. **`LauncherMenu`** (panel 2D): categorías Productividad / IA / Sistema / Avanzado con botones grandes (≥66 px ≈ 3° gaze) y búsqueda por voz.
4. **`WindowManager` / barra `Ventanas`**: lista de ventanas abiertas, foco, minimizar, cerrar, cambiar layout; atajos de voz.
5. **Arranque limpio en `main.tscn`**: ocultar por defecto `CodeStudioPanel`, `WebPreviewPanel`, `TranscriptPanel`, `SpatialLabPanel`, `OrchestratorHubPanel`, `DocumentCarousel`, `IdeaGraph3D`, `SpatialPads3D`, `DebugLabel`; dejar `ThinkingOrb` + barra mínima.
6. **Orbe de voz** como widget central con burbuja de transcripción/respuesta y activación por pinch/trigger/voz.
7. **Copia de seguridad de apps**: `web_preview` y `code_studio` pasan a abrirse desde el menú como “Web/PDF” y “Código”, no fijos en escena.
8. **Textos**: revisar títulos y botones a ≤8 palabras, sin jerga; ayuda de 3 gestos.

**Aceptación Fase 1:** al entrar solo se ve orbe + barra; desde `Menú` se abre Notas/Web/Mapa/Sensores/Generar UI; se puede mover, minimizar, enfocar y cerrar cada ventana; `Mostrar escritorio` vuelve al estado inicial; un usuario nuevo lo usa en <30 s.

---

## 4. Fase 2 — Código claro y contrato común (1–2 semanas)

### 4.1 `SpatialSurface3D` (contrato único de objeto espacial)
Barra + orbe de cierre + colisiones + hover + `claim_grab/claim_pinch` + reglas de snap/bimanual/auto-face/puntero armado + estados `floating ↔ dragging ↔ surface_locked`.
Migrar: `SpatialPanel3D` → `SpatialVolume3D` → `SpatialNote` → `SpatialWebPanel3D` → `ThinkingOrb` → `IdeaGraph` → `DocumentCarousel` → `McpSpatialAppsRegistry`.
Elimina ~1.500–2.500 líneas duplicadas y unifica el comportamiento.

### 4.2 Partir monolitos
| Actual | Extraer |
|---|---|
| `workspace.gd` (3.273) | `WorkspaceVoiceTools`, `WorkspaceLayout`, `WorkspaceGenerativeHost`, `WorkspaceAnchors`; coordinador <600 |
| `xr_manager.gd` (2.032) | `XRHandInput` + `XRSession`; fachada `SpatialXRManager` |
| `spatial_settings_manager.gd` (2.110) | `SettingsSchema`, `SettingsStore`, `VoiceCommandParser` |
| `sensor_lab_panel_3d.gd` (2.013) | Mover a `scripts/dev/` y cargar solo al abrir Sensores/Avanzado |

### 4.3 `InteractionRouter`
Un solo lugar decide intención por frame (mano izq/der/control, puntero armado, hover, grab, overlap, reposo). Los objetos solo consultan si fueron reclamados. Reglas puras testeadas.

### 4.4 IA opcional y ordenada
- Servicios `scripts/ai/` se cargan on-demand desde `Ajustes → Voz/AI`; sin credenciales la app funciona 100% local.
- `DecisionRouter`, `NeedleToolEngine`, `RealtimeAgentOrchestrator` parcialmente demo → `experimental/` fuera del flujo normal.
- `McpSpatialAppsRegistry` y `AgentOrchestratorBridge` apagados por defecto; se activan al configurar servidor/agente.
- Sidecars LAN: bind `127.0.0.1` por defecto, LAN explícita con token obligatorio.

**Aceptación Fase 2:** archivos núcleo <1.200 líneas; cero lógica duplicada de grab/close; tests unitarios de módulos puros; README de arquitectura actualizado.

---

## 5. Fase 3 — Confianza y mantenimiento (continuo)

- Tests unitarios headless: `HandPoseEngine`, `HandAimStabilizer`, `HandMicrogestureEngine`, `SpatialManipulationMath`, `SpatialUiParser`, `SemanticObjectTracker3D`, `SettingsStore`, `VoiceCommandParser`, `AppRegistry`.
- Partir `demo_smoke_test.gd` (`_run_checks`, 1.619 líneas) en `tests/smoke/*.gd` por área.
- Checklist de visor (5 min): arranque, orbe, menú, manos, controles, dos manos, voz, ventanas, malla, web panel, anclas.
- Métricas HUD opcionales: frame ms, cola de malla, colisión, input.

---

## 6. Roadmap

| Semana | Entregable |
|---|---|
| 1 | Fase 0 (tag, rama `deprecated/webxr`, READMEs, verificación sin web) + diseño de `AppRegistry`/`DesktopShell` |
| 2 | Fase 1: orbe + barra mínima + `LauncherMenu` + barra `Ventanas` + apps desde menú + `Mostrar escritorio` |
| 3–4 | `SpatialSurface3D` en panel/volumen/web; partir `workspace.gd` |
| 5 | Partir `xr_manager.gd` y `spatial_settings_manager.gd`; `InteractionRouter` + tests |
| 6 | IA on-demand, sidecar seguro, checklist visor, APK validada en PICO |

---

## 7. Métricas de éxito

- **Experiencia:** al entrar solo orbe + barra; ≤4 ventanas típicas; 0 mensajes técnicos; 3 gestos para recordar; barra con 4 ítems; abrir/mover/clickear/hablar en <30 s.
- **Código:** archivos núcleo <1.200 líneas; sin lógica duplicada de grab/close; ≥8 módulos con tests unitarios; README + arquitectura vigentes; build reproducible desde tag.
- **Estabilidad:** smoke + unit tests en CI; 0 errores de script en arranque PICO; checklist de visor aprobada.
