# Cómo mostrar un proyecto real en el Spatial Workspace: CABA Locales / Belgrano

**Caso:** proyecto tipo *Belgrano Locales Rental Search* (Cantina All-Day, caja $8.51M, 254 locales deduplicados, 48 barrios CABA, 7 modelos de negocio) usando el boceto `IMG_3731.jpg` y el ejemplo interactivo `caba_48_barrios_oportunidades.html`.
**Mockup visual:** `reports/caba-locales-spatial-mockup.html` (generado con los datos reales del HTML: polígonos de los 48 barrios, scores, alquileres y locales).
**Spec base:** `docs/SPEC-SPATIALWORKSPACE-PROJECT.md`.

---

## 1. Idea central

El HTML de los 48 barrios no se muestra como una captura plana: se **descompone en instrumentos espaciales** alrededor del proyecto y se conserva la **interactividad real** (WebView / DynUI) para el análisis profundo.

- **Lo espacial:** qué barrio/local estoy mirando, cómo se conecta con la idea y con las pruebas (web, PDF, chat).
- **Lo interactivo:** el explorador HTML completo (mapa de 48 barrios + tabla + comparador + matriz de 7 modelos) vive en una ventana WebView/DynUI real, no como textura estática.

El **proyecto activo** es el contexto compartido: todo lo que se abre queda vinculado a él (no son apps sueltas).

---

## 2. Mapa del boceto → proyecto CABA Locales

| Zona del boceto | Qué muestra en este proyecto | Fuente de datos | Interacción |
|---|---|---|---|
| **Orbe** (izq. arriba) | Estado del proyecto: “Cantina All-Day · caja $8.51M · 48 barrios · 254 locales”. Burbuja con resumen y preguntas sugeridas. | `workspace.spatial.json` + `SpatialElementTable` + `SpatialSceneRegistry` | Voz/tap: “¿qué barrio conviene?”, “mostrame 4v+gas con alquiler < $1.5M”, “compará Villa Crespo, Almagro y Chacarita”. Ejecuta tools seguras con preview/undo. |
| **DynUI historial** (izq. abajo) | Widgets persistidos: timeline de habilitación/planos/gas/4v/campana; barras de score del barrio seleccionado (`Nuestra idea`, `Noche/Verano`, `Caja`, `Trenes`, `4v`); comparador de hasta 3 barrios; matriz de 7 modelos; calculadora de caja. | `full-data` del HTML (`barrios`, `modelos`, `stats`) | Tocás un widget → enfoca/filtra el barrio; el LLM puede generar una nueva vista (`spatial-ui/v1` / MCP App) y queda guardada en `dynui/`. |
| **Idea Map** (arriba centro) | Nodo central **Cantina All-Day** + satélites: barrios top (Villa Crespo 87, Almagro 82, Chacarita 82, Caballito/Palermo 77), modelos alternativos (Dark Kitchen 93–94 en Villa Crespo/Almagro), verificación (gas + 4v, campana $700k, Finaer, habilitación 2023), y **local candidato** (Cdad. de la Paz 3756 · $1.9M). | JSON del proyecto: `idea_map.nodes[]` con `item_id` / `pin_id` | **Líneas punteadas solo al apuntar/agarrar un nodo** (sticky al pinchar). Tocar el nodo enfoca su superficie y vuela el mapa al pin. |
| **Mapa circular** (centro) | Dos modos: **(A) Explorador CABA** (48 barrios coloreados por score, click = seleccionar barrio, filtros por macro/modelo, tabla y comparador) y **(B) Foco MapLibre 3D** sobre Belgrano/CdP con pines de locales. | HTML interactivo + `SpatialMapLibreWindow` (`lat/lon/zoom/pitch/style` + `pins[]`) | Seleccionar barrio en el mapa actualiza Idea Map + DynUI + métricas. Pin de local abre/resalta Website, PDF y Chat. Pin ↔ Idea Map bidireccional. |
| **Website inmobiliaria** (der. arriba) | Ficha real del local: Cabaprop/Zonaprop, precio ($1.9M/mes o $2.15M Scalabrini 926), m², gas/4v, barrio, URL y scroll. | `items[].data.url` + metadatos scrapeados del HTML (`locs_all`) | WebView real en PICO (VirtualDisplay), se mueve/escala con manos; al cambiar URL/scroll autosave del proyecto. |
| **Web Chat inmobiliaria** (der. arriba) | Conversación con la inmobiliaria/WhatsApp Web vinculada al local: “¿campana incluida? ¿Finaer?”; respuestas y compromisos. | `items[].type = side_chat`, `context_item_id = web` | Escribir por voz/manos o dictar; “resumí esta conversación al Orbe” → actualiza el nodo de verificación del Idea Map. |
| **PDF habilitación** (der. abajo) | Habilitación AGC 2023 + planos + notas (“campana 1.8×0.8 con tiraje a 4 vientos, opcional $700k”); ruta relativa `assets/habilitacion-2023.pdf`, página actual. | `items[].type = pdf`, `data.path`, `data.page` | PdfRenderer nativo (0 costo WebView); botón “preguntar al Orbe” sobre la página; al mover la ventana se guarda página/pose. |
| **Spotlight · buscar más** (abajo centro) | Barra compacta: buscar barrio/local/PDF/URL, cambiar de `.spatialworkspace`, dictar STT ES/EN, pedir a OpenCode/LLM “agregá otro local en Belgrano y poné el pin”, “compará los 3 mejores con 4v+gas”. | `SpatialSpotlightWindow3D` + `OpenCodeV2Client` + MCP bridge | Resultados en vivo; `Enter` ejecuta acción segura; chips rápidos: `Villa Crespo`, `Belgrano`, `4v+gas`, `PDF habilitación`, `Dark Kitchen`. |
| **Chrome de sistema** | Mano izquierda: Menú · Spotlight · Mic IA · Escritorio · Recentrar. Mano derecha: Apps · Spotlight · Historial (↶/↷) · Pin · ×. | Hand docks existentes | No hay barras fijas 2D; el escritorio espacial se maneja con gestos y voz. |

---

## 3. Cómo se conserva la interactividad del HTML

El HTML de chat es un buen ejemplo porque permite explorar datos (mapa + filtros + tabla + comparador). En MR lo hacemos interactivo de tres formas complementarias:

1. **Explorador 48 barrios como ventana WebView real (`SpatialWebPanel3D`)**
   - Se copia a `assets/caba_48_barrios_oportunidades.html` del `.spatialworkspace` y se abre en una ventana (tamaño ~1.0×0.7 m).
   - Se interactúa con mano (señalar+pinch = click, scroll) o control; se puede agrandar con dos manos o “modo foco”.
   - El contenido sigue siendo HTML real (WebGL/DOM), no una imagen.
2. **Puente de selección HTML ↔ Proyecto (JS bridge)**
   - Al tocar un barrio en el HTML, un pequeño script hace `window.parent.postMessage({type:'barrio_selected', key, score, ...})` / `SpatialAndroidSurfaceBridge.evalJs` y el proyecto recibe `project_selection_changed`.
   - Eso actualiza en vivo: el **Idea Map** (nodo del barrio), el **DynUI** (barras/timeline), el **mapa circular** (vuela al barrio/pin) y la ficha de **Website** si corresponde.
   - Al revés: tocar un pin o un nodo del Idea Map ejecuta `evalJs("selectBarrio('villa crespo')")` dentro del explorador.
3. **DynUI nativa + MCP Apps para lo que tiene que ser espacial**
   - El timeline, comparador de 3 barrios y matriz de 7 modelos se pueden renderizar también como widgets `spatial-ui/v1` (o MCP App) guardados en `dynui/`, legibles a distancia y manipulables con manos/voz sin abrir el HTML completo.
   - El HTML queda como “análisis profundo” cuando se quiere tabla densa/filtros; los widgets son el “tablero” del proyecto en el espacio.

---

## 4. User flow concreto (de cero a decidir)

1. **Entrar** al proyecto `caba-locales.spatialworkspace` → se cargan poses, Idea Map, pines y vínculos; el Orbe saluda con el resumen (48 barrios, 254 locales, top Villa Crespo 87 / Almagro 82 / Chacarita 82, caja $8.51M).
2. **Preguntar** (voz/manos): “¿Qué barrio conviene para cantina all-day con 4v+gas?” → el Orbe consulta el proyecto + HTML vía tool segura; el mapa circular resalta los barrios, el DynUI muestra el ranking, el Idea Map agrega/actualiza nodos.
3. **Apuntar a un nodo del Idea Map** (“Local CdP 3756”): recién ahí aparecen las líneas punteadas hacia su pin en el mapa, la web de Cabaprop, el PDF de habilitación y el chat; pinch → foco en esas ventanas (las demás se atenúan).
4. **Explorar en detalle** en la ventana del HTML (ventana WebView): filtrar por macro-zona/modelo, comparar 3 barrios, abrir la tabla; lo que seleccionás se refleja en las líneas y widgets.
5. **Verificar el local**: tocar el pin de CdP 3756 → Website + PDF + Chat al frente; preguntar al Orbe “¿me alcanza la caja con campana y Finaer?” → DynUI calcula entrada/depósito/honorarios/campana y marca alertas (gas activo, 4v, habilitación).
6. **Expandir con Spotlight**: “buscá otro local en Belgrano con gas y agregalo al mapa” → el agente busca, crea un pin pendiente, agrega nodo al Idea Map y un item web; todo con preview/undo (mano derecha).
7. **Guardar**: cada movimiento/tamaño/URL/página de PDF/selección/nota se autoguarda en `workspace.spatial.json`; al volver a abrir el visor el proyecto queda tal cual (incluso anclas de pared/mesa).

---

## 5. Datos reales del HTML que alimentan la demo

- **KPIs:** 376 crudos − 14 excluidos − 2 sin ubicar − 106 duplicados = **254 locales**; **48 barrios**; **7 modelos**; 6 macro-zonas.
- **Top para “Nuestra Idea”:** Villa Crespo 87 (31 locales; top: Scalabrini Ortiz 926 $2.15M / 900 $1.4M 4v+gas), Almagro 82 (Sarmiento y Gascón DD $950k), Chacarita 82 (Concepción Arenal 4300 $800k), Caballito 77, Palermo 77.
- **Modelos:** Cantina All-Day ($4.1–4.6M + entrada, requiere gas+4v), Dark Kitchen ($2.5–3.8M, mejor en Almagro 94 / Villa Crespo 93), Café sin 4v ($3.5–5.5M), Oficina Diurno, Al Paso Volumen, Polo Barrial, Cocina Central B2B.
- **Local destacado del hilo (Belgrano/Núñez):** Cdad. de la Paz 3756 — $1.9M/mes, 50 m², gas activo, 4v opcional, campana+motor $700k, habilitación previa, Finaer aceptada.

**Nota sobre pines:** el HTML trae centroides de barrio (para choropleth), no lat/lon de cada local. Para pines por local hay que geocodificar la dirección (Nominatim/GCBA) y guardar `lat/lon` en `locs_all` o en `pins[]` del proyecto.

---

## 6. Estructura de proyecto propuesta (Etapa 1)

```text
projects/caba-locales.spatialworkspace/
  workspace.spatial.json
  assets/
    caba_48_barrios_oportunidades.html
    habilitacion-2023.pdf
  dynui/
    timeline-habilitacion.json
    comparador-barrios.json
    caja-cantina.json
  notes/
    criterios.md
```

`workspace.spatial.json` guarda: `items[]` (explorador html, mapa circular, website, pdf, chat, dynui, orbe), `idea_map.nodes/edges` con `item_id`/`pin_id`, `map.pins[]` (`lat/lon`, `barrio_key`, `local_url`, `price`, `linked_item_ids`) y `selection` actual. El HTML y el PDF van por ruta relativa; las URLs, página y poses se autoguardan.

---

## 7. Qué falta implementar para que sea real (orden sugerido)

1. **`SpatialProjectStore` + seed `caba-locales.spatialworkspace`** (manifest, carga/guardado, autosave, abrir proyecto al iniciar desde el Orbe/Spotlight).
2. **Explorador HTML interactivo**: abrir el archivo local en `SpatialWebPanel3D`; inyectar script de selección (`postMessage`/`evalJs`); evento global `project_selection_changed` que actualice Idea Map/DynUI/mapa; copiar `caba_48_barrios_oportunidades.html` a `assets/`.
3. **Mapa circular con pines**: modo choropleth (48 barrios) + modo MapLibre foco (pins geocodificados de locales); `pin_selected(pin_id)` bidireccional.
4. **DynUI persistidos**: timeline + score bars + calculadora de caja como `spatial-ui/v1` con estado enlazado a la selección; bloque `timeline` en `SpatialUiRenderer2D`.
5. **Idea Map + `IdeaMapTetherLayer`**: nodos desde el manifest, líneas punteadas pointer-only/sticky, foco cruzado con superficies y pines.
6. **Orbe y Spotlight con tools de proyecto**: `project_get_state`, `project_add_web/pdf/pin/dynui`, `project_link_idea`, `project_compare`; búsqueda fuzzy de barrios/locales; dictado STT ES/EN; “preguntar a OpenCode” sobre el proyecto.

---

## 8. Implementación nativa Godot (Etapa 1 completada)

La primera etapa quedó implementada como **superficies 100% nativas de Godot** (sin WebView para el tablero espacial; el HTML de 48 barrios queda en `assets/` como fuente de datos `full-data`).

- **Proyecto semilla:** `godot-spatial-workspace/projects/caba-locales.spatialworkspace/workspace.spatial.json` + `assets/` (HTML fuente, fotos `.photo` crudas) + `notes/contexto.md`. Se copia a `user://projects/...` al primer uso y se autoguarda con escritura atómica.
- **`SpatialProjectStore`** (`scripts/projects/spatial_project_store.gd`): lista/carga/guarda proyectos, extrae `full-data` del HTML, valida rutas relativas y siembra assets faltantes.
- **`SpatialProjectWorkspace`** (`scripts/projects/project_workspace.gd`): crea los `SpatialPanel3D` nativos con tamaño/pose del manifest, los registra en `SpatialSceneRegistry` con id `project:<project_id>:<item_id>`, sincroniza selección entre superficies, actualiza tethers y autoguarda (debounce + flush en drag end/cierre).
- **Mapa circular nativo** (`scripts/ui/project/caba_barrios_map.gd` + `project_map_panel.gd`): dibuja con `Control._draw` los polígonos de los 48 barrios recortados a un disco, con 4 modos de color, etiquetas con declutter, hover/click por hit-test y leyenda/KPIs dinámicos.
- **DynUI nativo** (`project_insights_panel.gd`): timeline del local, barras de score del barrio seleccionado y comparador clickeable de barrios top.
- **Superficies de evidencia nativas:** `project_listing_panel.gd` (ficha con fotos locales), `project_chat_panel.gd` (registro de consultas persistido) y `project_doc_panel.gd` (checklist de habilitación/planos).
- **Idea Map 3D nativo** (`scripts/projects/project_idea_map.gd` + `idea_map_tether_layer.gd`): nodos con colliders apuntables, bloqueo al hacer click; `IdeaMapTetherLayer` dibuja líneas punteadas 3D solo cuando hay nodo apuntado o fijado.
- **Integración:** app `Proyecto CABA` en el Menú, apertura automática al iniciar en dispositivo (se omite en headless), entradas en Spotlight (proyecto, superficies, barrios top), comandos de voz simples y tools MCP `project_get_state` / `project_open` / `project_focus_item` / `project_select_barrio` con permiso reversible en `SpatialSafetyGate`.
- **Pruebas:** `unit_tests_suite.gd` (+ proyecto: store, datos, mapa, paneles, tether) y `scenes/dev/project_workspace_smoke_test.gd` (main.tscn → abrir proyecto → selección → tethers → cierre/foco → autosave → reload).

---

## 9. Iteración 2: mapa MapLibre navegable, ventanas WebView, Idea Map legacy y galería

Cambios pedidos sobre la Etapa 1:

- **Mapa navegable con `maplibre-native-godot`**
  - Addon `godot-spatial-workspace/addons/maplibre_native_godot/` (release v0.2.5; binarios Windows + `wgpu_native.dll`). En escritorio, `ProjectMapLibreView` incrusta un nodo real `MapLibreMap` dentro de `ProjectMapPanel` con estilo OpenFreeMap Liberty + los 48 barrios como fuente GeoJSON inline (`assets/map_style_*.json`, uno por modo de color). Navegación: arrastre para pan, rueda/botones de zoom, inclinación 2D/3D, rotación, recentrar; overlay nativo con contorno/selección del barrio, etiqueta y pins de los 20 locales usando `geo_to_screen`.
  - En PICO/Android se compilaron binarios ARM64 propios de `maplibre-native-godot` a partir de `maplibre-native` (commit `db984960`, WebGPU/wgpu-native `768f15f` cross-compilado con NDK r27 `arm64-v8a`): el mapa usa el mismo nodo nativo `MapLibreMap` con backend Vulkan headless. El puente HTTP de Android es JNI (`SpatialAndroidSurfaceBridge.initMapLibreHttp()` + `org.maplibre.android.http.NativeHttpRequest`, basado en `HttpURLConnection`) y la librería se registra con `System.loadLibrary`; en PICO se validó inicialización Vulkan y descarga HTTPS de estilo/tiles OpenFreeMap. `assets/web/map.html` (MapLibre GL JS en WebView) queda como fallback si la extensión nativa no está presente.
- **Ventanas web reales con funciones de navegador**: DynUI, Website y Web Chat son `SpatialWebPanel3D` (WebView nativo en PICO; PdfRenderer para PDF). DynUI carga `assets/web/dynui.html` (app web local), mientras Website (`listing_cdp`) y Chat (`chat_inmo`) cargan URLs reales publicadas (`https://www.zonaprop.com.ar/...` y `https://web.whatsapp.com/`) en vez de HTML local. Cada ventana tiene toolbar compacta de navegador: barra de URL editable + Ir, atrás/adelante con historial forward, recargar, inicio, subir/bajar página, marcador (persistido por item en el manifest) y cerrar. El bridge Kotlin emite `url_changed`, `page_loaded` (URL + título) y `page_error`; `eval_js`/`web_event_received` siguen sincronizando selección de barrio y mensajes. En escritorio sin WebView se muestra una tarjeta de estado limpia; el WebView real se ve en PICO.
- **Idea Map**: se recuperó el `IdeaGraph3D` original (cristal + halo + perlas + líneas de constelación + GrabBar) en modo proyecto (`ProjectIdeaMap3D`), agregando hover/lock de perlas y el `IdeaMapTetherLayer` punteado solo al apuntar/fijar un nodo.
- **Galería vieja**: se instancia `DocumentCarousel3D` como `gallery_tabs`; sus tarjetas funcionan como pestañas del proyecto (Mapa, DynUI, Website, Chat, PDF) y al tocarlas abren/enfocan la superficie correspondiente.
- **Migración de semilla**: el manifest subió a `revision: 3`; `SpatialProjectStore.ensure_seeded()` reemplaza la copia de usuario de una revisión anterior manteniendo `selection.barrio_key` y `local_id`. El generador `tools/build_caba_project_assets.py` ya no produce `web/listing.html` ni `web/chat.html` (esas superficies usan URLs reales).
- **Validación**: `unit_tests_suite.gd` 128 checks OK (incluye migración de revisión), `project_workspace_smoke_test.gd` OK (incluye navegación de URL, atrás/adelante, inicio de app HTML local, marcador persistido) y `demo_smoke_test.gd` OK. APK de PICO recompilado con el bridge Kotlin actualizado.

---

## 10. Iteración 3: chrome mínimo visionOS, mapa vectorial con capas y gestos

Cambios sobre la Iteración 2, priorizando features reutilizables por encima del contenido de la demo:

- **Chrome mínimo compartido**
  - Se eliminan los semáforos legacy (`WindowControls`) de `SpatialPanel3D`; el chrome común queda en `GrabBar` + `CloseOrb` y esquinas de resize en hover. Las acciones secundarias viven en el menú de overflow `⋯` o en ornamentos contextuales.
  - **PDF** (`SpatialWebPanel3D`): cabecera mínima con título y paginador `‹ 1 / 1 ›`; sin badge, sin toolbar web y sin botón de cierre duplicado. En hover/foco aparece el ornamento `‹ › ⋯`.
  - **Web** (`SpatialWebPanel3D`): fila de URL editable (píldora que se edita al tocar) + ornamento contextual `← → ↻ Ini ⋯` que se revela en hover/foco; historial forward, marcador persistido, scroll y cerrar siguen disponibles en el menú `⋯`. El bridge Kotlin emite `url_changed`, `page_loaded`, `page_error`.
  - **Mapa** (`SpatialMapLibreWindow`): campo de búsqueda + botón `⋯`; se eliminó el `NavigationControl` dentro del HTML y los controles duplicados. El mapa sigue siendo un círculo puro con solo MapLibre.
  - **Spotlight**: los 6 chips de filtro se reemplazan por un único selector de alcance `Todo ▾` (`ScopeMenu`) con popover; el micrófono queda compacto embebido y el footer solo se muestra al enfocar el campo. El resto de ventanas (Archivos, Terminal, Diff, Agent Studio, Quick Look) usa botones contextuales/overflow y ya no monta semáforos.
- **Mapa vectorial con capas**
  - Estilo `CABA Plum Obsidian` sobre tiles vectoriales OpenFreeMap/OpenMapTiles (`tiles.openfreemap.org/styles/plum`), con 32 capas (incluidas `caba-barrios-fill` y `caba-barrios-line` para el choropleth de los 48 barrios).
  - `assets/map_style_{nuestra,alt,alq,dens}.json` se regeneran desde la base Plum (`tools/caba_plum_style.json` + `tools/build_caba_project_assets.py`), y `assets/web/map.html` lleva el mismo estilo vectorial (`buildVectorStyle` / API de capas) con fallback raster si falla la red/tiles.
- **Gestos de mapa básicos** (`MapGestureController`, `ProjectMapLibreView`, `SpatialViewportBridge`)
  - Pan con arrastre + inercia; zoom con rueda, botones o pinch de dos manos; pitch con rotación de dos manos, arrastre derecho o Shift+rueda; reset de pitch con clic derecho, doble clic, doble pinch o API. Límites de zoom 3.0–19.5 y pitch 0–65° con snap a plano (`flat` / -90° en el panel).
- **Migración de semilla (`revision: 8`)**: `SpatialProjectStore.ensure_seeded()` ahora sobrescribe los assets/notas empaquetados cuando sube la revisión del seed, preservando la selección del manifest y los archivos extra del usuario; así los estilos vectoriales, `map.html` y PDFs nuevos llegan a copias existentes en `user://`.
- **Validación**: `unit_tests_suite.gd` 163 checks OK (incluye gestos de mapa, chrome minimal, migración de assets), `project_workspace_smoke_test.gd` OK (toolbar contextual web/PDF, overflow, features de navegador), `demo_smoke_test.gd` OK, `gesture_suite_test.gd` 105 checks OK, `scripts/verify_demo_features.py` todas las suites OK, `test_bridge.mjs` 15/15 y `test_pico_tools.mjs` 7/7. Capturas Desktop con `chrome_map_check.json` verifican mapa circular Plum, PDF y workspace con chrome mínimo.

---

## 11. Iteración 4: Divulgación progresiva y Hover Dwell (+8s)

Según la especificación de Penpot (`Regla · Hover dwell (+8s)`, `Workspace espacial · reposo`, `Workspace +8s`):

- **Máquina de estados compartida (`SpatialHoverDwell`)** en `scripts/ui/spatial_hover_dwell.gd`:
  1. `rest`: vista mínima en reposo (DynUI muestra solo 1 KPI + barrio; Web/Chat muestran título/URL y preview limpio; Idea Map sin líneas punteadas ni subtítulos; herramientas sin overlays densos).
  2. `brief_hover` (`≥ 0.25 s`): revela solo chrome/ornamento contextual (`modulate:a`, `0.14 s`) sin mover el layout.
  3. `prolonged_dwell` (`≥ hover_dwell_detail_sec`, por defecto `8.0 s`, configurable `5.0–10.0 s` en `SpatialSettingsSchema`): despliega detalle no modal de la superficie apuntada. Un solo dwell activo global (WeakRef), se cancela si el puntero se mueve `> 120 px` o sale de la superficie.
  4. `focused`: click/foco/menú `⋯` fija o alterna el detalle al instante sin esperar 8 s; `SpatialSpotlightWindow3D` queda exento.
- **Superficies integradas:** `dynui.html` (vista KPI vs vista completa en-página, `revision: 9`), `ProjectInsightsPanel`, `SpatialWebPanel3D` (Web, Chat, PDF con overlay `DwellDetailCard` e ítem `toggle_detail`), `SpatialMapLibreWindow` / `ProjectMapPanel` (pill inferior al dwell), `IdeaGraph3D` (tethers solo tras dwell `+8s` o lock inmediato), `ContextChrome` (Files, Diff, Terminal, Agent Studio), `SpatialQuickLook` y acciones MCP `expand_detail` / `collapse_detail` / `advance_dwell`.

---

## 12. Iteración 5: Bandeja espacial (SpatialOrganizerShelf3D), navegador Wolvic y Penpot fiel

Cambios sobre la Iteración 4 para consolidar la bandeja/estante de superficies y el navegador:

- **`SpatialOrganizerShelf3D`** (`scripts/workspace/spatial_organizer_shelf_3d.gd`): reemplaza a la galería legacy `DocumentCarousel3D` como `gallery_tabs` del proyecto. Es una superficie 3D con `panel_size`, chrome compartido (`GrabBarCollider` + `CloseOrbCollider`, capa 2 cuando visible y 0 oculta), tarjetas/entradas sincronizadas (`set_project_cards`, `sync_entries`, `get_entries`), filtros (`all` / `stowed` / `active` / `volumes`), zona de drop (`is_point_in_drop_zone`) y halo de destino (`set_drop_hover_target`). Emite `card_selected`, `gallery_closed`, `drag_ended`, `item_stowed`, `item_unstowed` y `stow_requested_for_id`; expone `get_shelf_state()` para inspección/telemetría. Ítems guardados (`stow_entry`) se ocultan y pueden recuperarse (`unstow_entry`, `remove_entry`), con `is_stowed` / `get_stowed_ids`.
- **Integración en `SpatialProjectWorkspace`** (`scripts/projects/project_workspace.gd`): instancia el shelf como `ProjectGalleryTabs`; `stow_surface` / `unstow_surface` ocultan/restauran nodos (paneles del proyecto y superficies externas como el navegador, el mapa o volúmenes) guardando pose, rotación, escala y estado plano en `_stowed_meta`. Durante el arrastre, `_poll_shelf_drop_targets()` consulta la zona de drop del shelf y auto-guarda al soltar dentro del halo. Los ítems del proyecto se persisten en `gallery_tabs.data.stowed` (solo ítems del proyecto; las superficies externas son efímeras) y se restauran al reabrir. Cada guardado/restaurado registra una acción reversible en `SpatialActionHistory` (deshacer/rehacer) y el estado expone `stowed_ids`.
- **Acción "Guardar en bandeja" en `SpatialWebPanel3D`**: nueva señal `stow_requested()` y ítem `stow` en el menú `⋯` para modos URL/HTML, PDF y VIDEO. El runtime (`workspace_agent_runtime.gd`) conecta esa señal en el navegador (`browser`) y el mapa (`map`), enrutando al `stow_surface` del proyecto cuando hay uno abierto (o simplemente ocultando la ventana con historial si no hay proyecto).
- **Puente MCP y puerta de seguridad**: `spatial_act` acepta `stow`, `dock_to_shelf`, `unstow` y `undock_from_shelf` (`VALID_ACTIONS` en `tools/spatial-mcp-bridge/server.mjs`); `SpatialSafetyGate` las trata como acciones reversibles de riesgo `0.08` permitidas en modo `drive`. `SpatialSceneGraphRegistry` añade `get_all_objects()` y el harness XR reporta `organizer_shelf` en el scene dump.
- **Semilla `revision: 10`**: `gallery_tabs` pasa a título "Bandeja · Organizador espacial" con nueva pose (`[-0.68, 1.88, -1.16]`, `rot [0, 18, 0]`), `data.title = "Bandeja espacial"`, `data.stowed = []` y las 5 tarjetas con `kind` (`map`, `dynui`, `web`, `chat`, `pdf`). Las copias `projects/` y `android/build/.../assets/projects/` quedan idénticas byte a byte.
- **Navegador Wolvic**: la capa de navegador real (`SpatialWebPanel3D` / `SpatialAndroidSurfaceBridge`) mantiene la página interactiva en modo WebView/Presentation con toolbar contextual (URL editable, historial, inicio, recarga, scroll, detalle +8s, marcador y guardar en bandeja) y fallback de escritorio vía bridge HTTP.
- **Alineación con Penpot**: el chrome mínimo (GrabBar + CloseOrb sin semáforos), la divulgación progresiva `rest → brief_hover → prolonged_dwell (+8s) → focused`, la bandeja espacial y las ventanas de evidencia siguen los frames y reglas del archivo Penpot (`Workspace espacial · reposo`, `Workspace +8s`, `Regla · Hover dwell (+8s)`).
- **Pruebas**: `unit_tests_suite.gd` cubre el contrato de `SpatialOrganizerShelf3D` (panel, colliders/capas, drop zone, stow/unstow, filtros, estado), la acción `stow` del menú overflow de `SpatialWebPanel3D`, `get_all_objects()` y las acciones de bandeja en `SpatialSafetyGate`; `project_workspace_smoke_test.gd` cubre guardar/restaurar `listing_cdp` con persistencia en el manifest, undo/redo vía `SpatialActionHistory` y stow/unstow de un `SpatialVolume3D` externo.
