# Spec: Proyecto Espacial `.spatialworkspace` (Canvas 3D + Idea Map + Mapa con Pines + DynUI + Orbe/Spotlight)

**Fecha:** 2026-12-20  
**Origen:** Boceto del usuario (`IMG_3731.jpg`) — pasar de "apps sueltas" a **un proyecto espacial vivo, persistente y editable tanto con las manos como por voz/LLM (MCP)**.

---

## 1. De "apps sueltas" a un Proyecto Espacial (`.spatialworkspace`)

Un proyecto es una **carpeta autocontenida** (amigable con Git, con el usuario y con OpenCode/MCP):

```text
projects/
  <nombre-proyecto>.spatialworkspace/
    workspace.spatial.json        # Manifiesto del espacio: layout 3D, Idea Map, mapas+pines, webs, PDFs, chats, DynUI
    assets/                       # PDFs, imágenes, STL/OpenSCAD locales (siempre por ruta relativa)
      habilitacion-2023.pdf
    dynui/                        # Widgets generativos (spatial-ui/v1) guardados del proyecto
      historial-habilitacion.json
    notes/                        # Notas Markdown vinculadas al proyecto
      notas.md
```

### Esquema `workspace.spatial.json` (`spatial-workspace/v1`)
Cada elemento del proyecto guarda **qué es**, **dónde está en el espacio 3D**, **su contenido/metadata**, y **cómo se vincula en el Idea Map**:

```json
{
  "schema": "spatial-workspace/v1",
  "project_id": "inmobiliaria-ejemplo",
  "title": "Búsqueda Local Comercial",
  "updated_at": "2026-12-20T15:53:00Z",
  "space": { "mode": "shared_mr", "anchor_ref": "desk_primary" },
  "items": [
    {
      "id": "map_main",
      "type": "map",
      "title": "Mapa Zona",
      "transform": { "pos": [0.0, 1.02, -1.04], "rot": [-25.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0] },
      "size": [0.76, 0.76],
      "shape": "circular",
      "data": {
        "style": "liberty",
        "center": { "lat": -34.5627, "lon": -58.4584 },
        "zoom": 15.6,
        "pitch": 55.0,
        "pins": [
          {
            "id": "pin_1",
            "lat": -34.5621,
            "lon": -58.4568,
            "label": "Local $3600",
            "metadata": { "price": "$3600", "status": "habilitacion_2023" },
            "linked_item_ids": ["web_inmo_1", "pdf_hab_1", "dynui_hist_1", "chat_inmo_1"]
          }
        ]
      }
    },
    {
      "id": "web_inmo_1",
      "type": "webview",
      "title": "Website Inmobiliaria ($3600)",
      "transform": { "pos": [0.84, 1.38, -1.16], "rot": [0.0, -24.0, 0.0], "scale": [1.0, 1.0, 1.0] },
      "size": [0.88, 0.56],
      "data": { "url": "https://...", "scroll_y": 0, "tags": ["$3600"] }
    },
    {
      "id": "pdf_hab_1",
      "type": "pdf",
      "title": "PDF Habilitación",
      "transform": { "pos": [0.84, 0.80, -1.16], "rot": [0.0, -24.0, 0.0], "scale": [1.0, 1.0, 1.0] },
      "size": [0.84, 0.54],
      "data": { "path": "assets/habilitacion-2023.pdf", "page": 1 }
    },
    {
      "id": "dynui_hist_1",
      "type": "dynui",
      "title": "DynUI Historial Habilitación 2023",
      "transform": { "pos": [-0.82, 0.96, -1.10], "rot": [0.0, 22.0, 0.0], "scale": [1.0, 1.0, 1.0] },
      "data": { "spec_path": "dynui/historial-habilitacion.json" }
    },
    {
      "id": "chat_inmo_1",
      "type": "side_chat",
      "title": "Web Chat Inmobiliaria",
      "transform": { "pos": [0.76, 1.78, -1.16], "rot": [0.0, -20.0, 0.0], "scale": [1.0, 1.0, 1.0] },
      "data": { "context_item_id": "web_inmo_1", "session_id": "" }
    }
  ],
  "idea_map": {
    "transform": { "pos": [0.0, 1.66, -1.18] },
    "nodes": [
      { "id": "n_local", "label": "Local $3600", "item_id": "web_inmo_1", "pin_id": "pin_1" },
      { "id": "n_hab", "label": "Habilitación 2023", "item_id": "pdf_hab_1" },
      { "id": "n_hist", "label": "Historial DynUI", "item_id": "dynui_hist_1" },
      { "id": "n_chat", "label": "Chat Inmobiliaria", "item_id": "chat_inmo_1" }
    ],
    "edges": [
      { "from": "n_local", "to": "n_hab", "label": "habilitación" },
      { "from": "n_hab", "to": "n_hist", "label": "timeline" },
      { "from": "n_local", "to": "n_chat", "label": "consulta" }
    ]
  }
}
```

---

## 2. Mapeo Directo del Boceto al Espacio 3D

| Zona del Boceto | Componente en Godot MR | Interacción Manos + Voz/LLM |
|---|---|---|
| **Izquierda arriba: `Orbe`** | `ThinkingOrb` (modo Freefall/Skydive) | Hablás o tocás el orbe → lee el proyecto activo + `SpatialElementTable` y ejecuta acciones seguras (con Undo en mano derecha). |
| **Izquierda abajo: `DynUI historial`** | `SpatialUiRenderer2D` + bloque nuevo `timeline` (`1--1 2023`) | El LLM genera widgets interactivos (timelines, comparadores de precios, checklists) y se guardan en `dynui/*.json`. |
| **Arriba centro: `Idea Map` + líneas punteadas** | `IdeaGraph3D` + nuevo **`IdeaMapTetherLayer`** (líneas 3D sutiles) | Cada nodo del grafo se conecta visualmente por una curva/línea punteada 3D a su objeto real (WebView, Pin del Mapa, PDF, DynUI, Chat). Tocar un nodo enfoca su ventana y vuela el mapa a su pin. |
| **Centro: `Mapa` circular con pin** | `SpatialMapLibreWindow` (máscara circular opcional + pines interactivos) | Guarda `lat/lon/zoom/pitch/style` + `pins[]`. Tocar un pin resalta en el Idea Map y trae al frente su web/PDF/DynUI. |
| **Derecha: `website inmobiliaria`, `web PDF habilitación`, `web chat`** | Múltiples `SpatialWebPanel3D` (WebView + `PdfRenderer`) + `SideChat` | Múltiples instancias simultáneas por proyecto; al mover/redimensionar con manos se auto-guarda posición, tamaño, URL y página de PDF. |
| **Abajo centro: `Spotlight - buscar más`** | `SpatialSpotlightWindow3D` (modo barra compacta inferior) | Buscar/cambiar proyecto `.spatialworkspace`, abrir más webs/PDFs/pines, o dictar al LLM para investigar y expandir el proyecto. |

---

## 3. Fases de Implementación Propuestas

### Etapa 1 — Motor de Proyectos `.spatialworkspace` + Multi-instancia + Autosave
- Nuevo `SpatialProjectStore` (`scripts/workspace/spatial_project_store.gd`): cargar, crear, listar y auto-guardar `workspace.spatial.json` (posiciones, tamaños, URLs, página de PDF, estado de mapa y pines, widgets DynUI, nodos/aristas del Idea Map).
- Soporte de **múltiples ventanas del mismo tipo** por proyecto (ej. 2–3 WebViews + PDFs + Side Chats + DynUIs) con `item_id` estable.
- Nuevo bloque **`timeline`** en `SpatialUiRenderer2D` / `SpatialUiParser` (para widgets como `1--1 habilitación 2023`).
- Proyecto semilla de ejemplo (`ejemplo-inmobiliaria.spatialworkspace`) preinstalado para probar el flujo completo apenas entrás al visor.

### Etapa 2 — `Idea Map` Vivo con Líneas 3D + Mapa Circular con Pines Vinculados
- **`IdeaMapTetherLayer`:** líneas 3D punteadas/curvas discretas en cristal celeste uniendo cada nodo de `IdeaGraph3D` con el objeto 3D real del proyecto (y con el pin del mapa), actualizadas en tiempo real cuando movés ventanas con las manos.
- **Pines bidireccionales en `SpatialMapLibreWindow`:** renderizar pines en MapLibre desde `pins[]` del JSON, emitir `pin_selected(pin_id)` al tocar un pin para resaltar/enfocar sus ventanas vinculadas, y permitir agregar pines con un toque o por voz/LLM.
- Modo **forma circular** (mesa/lente) para `SpatialMapLibreWindow`.

### Etapa 3 — Orbe (Freefall) + Spotlight Inferior + Tools MCP de Proyecto
- **Barra compacta `Spotlight - buscar más`** anclable abajo al centro (como en el boceto): cambiar proyecto, agregar URL/PDF, buscar archivos o dictar tareas al LLM (*"buscá otro local en Belgrano, poné el pin en el mapa y agregalo al Idea Map"*).
- Nuevas tools en `tools/spatial-mcp-bridge/server.mjs` y `WorkspaceAgentRuntime`:
  - `project_get_state` / `project_load` / `project_save`
  - `project_add_web` / `project_add_pdf` / `project_add_pin` / `project_add_dynui` / `project_link_idea`
- Sincronización bidireccional de carpetas `.spatialworkspace/` entre PC host (`projects/`) y PICO 4 Ultra vía el bridge `:4130`.
