# Culling de visibilidad por grupos — Spatial Workspace PICO (25 dic 2026)

## Objetivo

Aplicar la idea del video de Alt Video (*Optimizing my video store game until it runs on low end PCs*) al workspace espacial: los paneles pesados se renderizan en `SubViewport` (algunos además en `CompositionLayerQuad` nativo). Godot ya descarta su quad 3D cuando está fuera del frustum, pero el render target 2D sigue actualizándose aun cuando el usuario mira para otro lado. La meta es pausar ese trabajo invisible sin ocultar nodos, romper colliders, hover, drag, foco ni estado lógico.

## Diseño

`scripts/workspace/spatial_visibility_culler.gd` (`SpatialVisibilityCuller`, `Node3D`):

- **Cadencia liviana:** un pase cada `REFRESH_INTERVAL_SEC = 0.12 s` (~8 Hz).
- **Histéresis de salida:** un objetivo fuera del frustum espera `CULL_EXIT_HOLD_SEC = 0.35 s` antes de suspenderse (evita parpadeo/pop al girar la cabeza).
- **Margen de frustum:** `FRUSTUM_MARGIN_M = 0.28 m`; los AABB se expanden por ese margen y se prueban contra los planos de `Camera3D.get_frustum()` (con normalización defensiva de planos).
- **Cámara proveedora:** `set_camera_provider()` apunta a `Workspace._active_spatial_camera()`; fallback a `get_viewport().get_camera_3d()`. Si no hay cámara o frustum (p. ej. headless sin frame), no toca nada.
- **Registro por grupo:** los objetivos se agregan al grupo `spatial_cull_target` y exponen `set_culling_suspended(bool)`; opcionalmente `is_culling_exempt()` y `get_culling_local_aabb()`. Si no hay AABB propio, el culler escanea `VisualInstance3D` hijos y compone el AABB local.
- **Sin efectos colaterales lógicos:** nunca cambia `visible`, colliders, transforms ni la escena; solo llama a `set_culling_suspended`.
- **Métricas y debug:** `get_state_snapshot()`, `get_debug_summary()`, `set_debug_overlay_enabled()`, `toggle_debug_overlay()`. El overlay dibuja el frustum de la cámara en amarillo y wireframes de AABB en verde (activo) / rojo (pausado), con `ImmediateMesh` unshaded, sin sombra y sin depth test.

### Integración

| Archivo | Qué hace |
|---|---|
| `scripts/workspace/spatial_visibility_culler.gd` | Culler, histéresis, AABB, overlay debug. |
| `scripts/workspace/workspace.gd` | `_setup_visibility_culler()` en `_ready()`, cámara proveedora, taggeo de `_studio`, `_preview`, `_transcript`, `_spatial_lab`, `_orchestrator_hub`, `_help_window`, `SensorLabPanel3D` y del panel creado on-demand; hotkey **F4** para el overlay. |
| `scripts/ui/spatial_panel_3d.gd` | `set_culling_suspended` / `is_culling_suspended`; `_sync_viewport_update_mode()` usa `UPDATE_DISABLED` cuando está suspendido (sin cambiar `visible`); `is_culling_exempt()` protege drag/resize/segunda mano/hover/botones; `request_panel_redraw()` no fuerza frames mientras está culled; AABB según `panel_size` (espesor 0.14 m). |
| `scripts/ui/spatial_web_panel_3d.gd` | Hereda el suspendido y además oculta su `CompositionLayerQuad` nativo mientras está culled (`_sync_comp_layer_visibility_and_rect`). |
| `scripts/workspace/spatial_organizer_shelf_3d.gd` | Culling propio del `SubViewport` de la Bandeja; exento con drag/drop-hover/hover/focus/hover-dwell; AABB según `panel_size` (0.16 m). |
| `scripts/projects/project_workspace.gd` | `_register_item_node()` agrega paneles/volúmenes/galería del proyecto al grupo `spatial_cull_target`. |
| `scenes/dev/performance_visibility_culling_test.gd` | Suite headless nueva (27 checks). |

### Reglas de exención

- En `SpatialPanel3D`: `_dragging`, `_resizing_corner`, `_second_hand >= 0`, `_panel_hovered` o `_hovered_buttons` no vacío.
- En `SpatialOrganizerShelf3D`: drag, drop-hover, hover, foco interno o hover-dwell activo/expandido.
- Un objetivo no visible en el árbol se trata como no suspendido (el propio panel ya apaga su viewport cuando `!is_visible_in_tree()`).

## Verificación

Ejecutado con `Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off`:

- `performance_visibility_culling_test.gd`: **OK (27 checks)** — activo en frustum, histéresis 0.12 s × 3 = 0.36 s, suspensión con `visible` intacto y `SubViewport` en `UPDATE_DISABLED`, reanudación inmediata al volver al frustum, exención por drag, overlay F4 (frustum + wireframes) y ciclo de la Bandeja.
- `performance_viewport_policy_test.gd`: **OK (55 checks)**.
- Resto de suites UI/UX/a11y/ergonomía/proyecto/unit: ver [`docs/UI-UNIFICADA-IMPLEMENTACION-2026-12-24.md`](UI-UNIFICADA-IMPLEMENTACION-2026-12-24.md) §4.

## Uso en visor

- **F4** activa/desactiva el overlay de culling en el workspace (también `Workspace._toggle_visibility_culling_debug()` / `get_visibility_culler().toggle_debug_overlay()`).
- Sin overlay el culler trabaja siempre; el debug no altera el estado de suspensión.
- Pendiente de validar en PICO 4 Ultra puesto: suavidad en giros rápidos (0.35 s de hold), reanudación de WebPanel nativo y Bandeja, y que el overlay F4 se lea bien en passthrough.
