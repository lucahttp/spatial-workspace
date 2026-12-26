# CABA Locales · Cantina All-Day

Proyecto espacial de Godot para explorar la búsqueda de local comercial en CABA.

## Fuente de datos

- `assets/caba_48_barrios_oportunidades.html`: bloque `<script id="full-data">` con los 48 barrios (scores, alquileres, locales y 7 modelos). Se usa como fuente de datos; no se muestra como superficie.
- `assets/caba_barrios.geojson`: polígonos oficiales de los 48 barrios enriquecedores con scores/colores/centroides.
- `assets/locales20.json`: 20 locales destacados con coordenadas (incluye CdP 3756).
- `assets/web/*.html`: aplicaciones web locales del proyecto (mapa MapLibre GL JS y DynUI con pestañas). Las ventanas de sitio web y chat cargan URLs reales (`zonaprop.com.ar`, `web.whatsapp.com`) en el WebView.
- `assets/habilitacion-3756.pdf`: PDF real de la ficha técnica/habilitación.
- Totales: 376 crudos − 14 excluidos − 2 sin ubicar − 106 duplicados = **254 locales**; **48 barrios**; **7 modelos**.

## Superficies

- `map_main` (**mapa navegable**):
  - En Windows/escritorio con el GDExtension `maplibre-native-godot` disponible: nodo nativo `MapLibreMap` dentro de un `SpatialPanel3D`, con estilo vectorial `CABA Plum Obsidian` (tiles OpenFreeMap/OpenMapTiles, 32 capas, incluidas `caba-barrios-fill` y `caba-barrios-line`) + capa GeoJSON de los 48 barrios, pins y selección por click. Los estilos locales por modo están en `assets/map_style_{nuestra,alt,alq,dens}.json`. Gestos: paneo con arrastre + inercia, zoom con rueda/botones/pinza, pitch con rotación bimanual o arrastre derecho/Shift+rueda, reset de pitch y límites de zoom 3.0–19.5 / pitch 0–65° con snap a plano.
  - En PICO/Android: se compilaron binarios propios `arm64` de `maplibre-native-godot` (maplibre-native WebGPU/wgpu-native con backend Vulkan + puente JNI HTTP) y el mapa usa el mismo nodo nativo `MapLibreMap` dentro de `ProjectMapLibreView`. `assets/web/map.html` (MapLibre GL JS en WebView, mismo estilo Plum vectorial con API de capas y fallback raster) queda solo como fallback si la extensión nativa no está disponible.
- `dynui_insights` (`SpatialWebPanel3D`): `assets/web/dynui.html` con reposo simplificado (1 KPI + barrio) y detalle completo (`Panel/Comparador/Modelos`) al hover prolongado `+8s` o click (`revision: 9`).
- Divulgación progresiva global (`SpatialHoverDwell`, regla `hover_dwell_detail_sec` 5–10 s, default `8.0 s`): reposo → hover breve `0.25 s` (solo ornamento/chrome) → hover prolongado `+8s` (detalle no modal, un solo dwell activo global, cancela con `> 120 px`) → click/overflow `⋯`. `Spotlight` exento; lock explícito en `IdeaGraph3D` mantiene tethers inmediatos.
- `listing_cdp` (`SpatialWebPanel3D`): navegador real que carga el aviso publicado en Zonaprop (URL `https://...`); chrome mínimo con píldora de URL editable + ornamento contextual `← → ↻ Ini ⋯` (se revela en hover/foco) y overflow para subir/bajar página, recargar, inicio, marcador persistido y cerrar.
- `chat_inmo` (`SpatialWebPanel3D`): navegador real que carga `https://web.whatsapp.com/`; marcador y estado del navegador persistidos en el manifest.
- `doc_hab` (`SpatialWebPanel3D` + PdfRenderer nativo): `assets/habilitacion-3756.pdf`; cabecera mínima con título y paginador `‹ 1 / 1 ›`, sin toolbar web ni cierre duplicado; controles `‹ › ⋯` en ornamento contextual.
- `gallery_tabs` (`DocumentCarousel3D`, la galeríaoriginal): tarjetas-pestaña para enfocar Mapa, DynUI, Website, Chat y PDF.
- `idea_map` (`IdeaGraph3D` legacy en modo proyecto): cristal + halo + perlas satélite + líneas de constelación + GrabBar; hover/click sobre una perla muestra las líneas punteadas 3D (`IdeaMapTetherLayer`) hacia las superficies enlazadas.
- `orbe`: `ThinkingOrb` existente del escritorio espacial (no se duplica).

## Persistencia

La semilla se empaqueta en `res://projects/caba-locales.spatialworkspace/` (manifest en `revision: 9`). Al abrir el proyecto se copia a `user://projects/caba-locales.spatialworkspace/`; si existe una copia de una revisión anterior, `ensure_seeded()` actualiza los assets/notas empaquetados (estilos vectoriales, `map.html`, PDF) conservando barrio/local seleccionados y archivos extra del usuario. Los cambios (poses, selección, URLs/marcadores, mensajes, abrir/cerrar superficies) se autoguardan en `workspace.spatial.json`.

## Nota sobre MapLibre native en PICO

El addon `addons/maplibre_native_godot` incluye binarios Windows y Android ARM64 (`libmaplibre_native_godot.android.template_release.arm64.so`, ~31 MB con wgpu-native estático). En Android el puente JNI de HTTP vive en `SpatialAndroidSurfaceBridge.initMapLibreHttp()` + `org.maplibre.android.http.NativeHttpRequest` (HttpURLConnection del sistema) y la app carga la librería con `System.loadLibrary` para que la JVM resuelva el símbolo nativo. Validado en PICO 4 Ultra: Vulkan Adreno inicializa el renderer headless y descarga estilo/tiles HTTPS (OpenFreeMap 200) sin crash; el fallback WebView `map.html` solo se usa si `MapLibreMap` no existe. El generador reproducible es `tools/build_caba_project_assets.py` (lee `tools/caba_map_template.html` y `tools/caba_plum_style.json`).
