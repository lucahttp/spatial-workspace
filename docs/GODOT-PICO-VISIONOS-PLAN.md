# Plan: UI/UX visionOS para Godot nativo en PICO 4 Ultra

> Referencias: `awesome-visionos`, `imclab/Apple-Vision-PRO-AR-VR-XR-AI`, `jetstyle/Apple-Vision-Pro-UI-Kit`, `jtmuller5/Awesome-Vision-Pro`, docs de PICO (hand tracking / Sense Pack) y docs de Godot 4 (passthrough, room scale, OpenXR hand tracking) + addons comunitarios (Godot-XR-AH, GodotXRHandPoseDetector, godot_xr_handtracking, godot-xr-kit).

## 1. Restricciones de PICO 4 Ultra (críticas)

- **Manos o controladores, nunca ambos a la vez.** El `xr_manager` debe conmutar y ofrecer fallback.
- **Hand tracking alineado a OpenXR** desde SDK 2.3.0 + OS 5.7.0.
- **Sense Pack (solo 64-bit)**: VST passthrough, spatial anchors (persistentes por dispositivo/espacio), shared anchors, spatial mesh, scene capture (Room Capture) y **MR Safeguard** (el entorno virtual se vuelve semitransparente al acercarse).
- Verificar qué expone el **Godot OpenXR Vendors plugin (v3.0.0+)** para PICO: passthrough sí; anchors/mesh/safeguard puede requerir extensión.

## 2. Modelo conceptual (imclab / Apple)

`Windows` → `Volumes` → `Spaces`.
- **Windows** = `SubViewport` + `QuadMesh` (ya usado en `spatial_panel_3d`).
- **Volumes** = `Node3D` + malla 3D.
- **Spaces** = Shared Space (passthrough) vs Full Space (sky inmersivo), vía `XRInterface.environment_blend_mode`.

## 3. Passthrough / AR (Godot 4.3+)

- `XRInterface.environment_blend_mode`:
  - `XR_ENV_BLEND_MODE_OPAQUE` → VR, passthrough off.
  - `XR_ENV_BLEND_MODE_ALPHA_BLEND` → AR; `Viewport.transparent_bg = true`.
  - `XR_ENV_BLEND_MODE_ADDITIVE` → AR see-through; fondo negro.
- Consultar `get_supported_environment_blend_modes()` antes de cambiar.
- Oclusión real: `render_mode ... shadow_to_opacity` (manos/mesa ocluyen objetos virtuales).
- PICO/Quest: requiere **OpenXR vendors plugin v3.0.0+** + ajustes de export (passthrough/boundary).

## 4. Room scale (Godot)

- Jerarquía `XROrigin3D → XRCamera3D → Neck`. `XROrigin3D` es el centro del tracking space, **no** el jugador.
- Dos enfoques: origin-centric (XR Tools) o body-centric (más fácil con física).
- Implementar **reset/recenter** al cargar (si no, spawnea en otra sala) y **comfort** (fade a negro cerca de límites).
- Sustituir el "recenter" heurístico por este reset explícito.

## 5. Hand tracking (Godot 4.3+ / OpenXR)

**Setup por mano:**
1. `XRNode3D` bajo `XROrigin3D`; `tracker = /user/hand_tracker/left|right`, `pose = default`, `show_when_tracked = true`.
2. Malla de mano riggeada con **Godot Humanoid Skeleton** (glTF del demo `openxr_hand_tracking_demo`).
3. `XRHandModifier3D` hijo del `Skeleton3D`; `hand_tracker` idem; `Bone Update = Full` (respeta tamaño real) o `Rotation Only` (tamaño fijo).

**Input gestual (recomendado):**
- Activar **`XR_EXT_hand_interaction`** en OpenXR settings.
- Action map: `pinch` (0..1), `pinch ready`, `grasp` (0..1), `grasp ready`, `poke`; se mapean a `select`/`squeeze` → **mismo action map** para manos y mandos (cambio seamless).
- Fallbacks: `XR_MSFT_hand_interaction` (select/squeeze) y `simple controller profile`.

**Detección de fuente:**
```gdscript
var t: XRHandTracker = XRServer.get_tracker('/user/hand_tracker/left')
if t and t.has_tracking_data:
    match t.hand_tracking_source:
        XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED: pass  # óptico
        XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER:   pass  # inferido
```

**Gestos ricos (addons):**
- **Godot-XR-AH** (`auto_handtracker.tscn` bajo cada `XRController3D`): trigger=pinch, grip=puño, thumbstick=palma arriba; **probado en Pico 4**; requiere habilitar hand tracking en export.
- **GodotXRHandPoseDetector** (MIT): poses custom con Flexion/Curl/Abduction/TipDistance + threshold/hold/release; genera `XRControllerTracker` → `XRController3D`.
- **godot_xr_handtracking**: grabación de poses + pickup.
- **godot-xr-kit**: **filtro 1€** (suavizado de joints) + física.

**Suavizado:** 1€ filter (godot-xr-kit) o EMA propio; sin él, el jitter dispara falsos gestos.

## 6. Componentes UI (Jetstyle → Godot)

| Componente | Godot 4 | Tamaño ref (px) |
|---|---|---|
| Botón con/sin platter | `Button` + `StyleBoxFlat` | 65×32 / 86×44 / 101×52 |
| Symbol button | `Button.icon` | 28/32/44/52/64 |
| Sliders | `HSlider` + Theme | alto 12/16/28/44 |
| Throbber / Progress | `TextureProgressBar` / `ProgressBar` | — |
| Window + tab/toolbar/sidebar | `SubViewport` + `TabContainer`/`VBox`/`PanelContainer` | sidebar 362 |
| Window controls / resizer | `HBoxContainer` / `Control` | 174×14 / 75×75 |
| Window stacker | `Control` + `z_index` + alpha | 1306×734, gap 45 |
| List / List element | `VBoxContainer` / `Button` | 460×60 |
| Toggle / Segmented | `CheckButton` / `ButtonGroup` | 188×44 |
| Volume | `VSlider` + icon | 64×64 |

## 7. Archivos ya creados (revisar/wire)

- `scripts/ui/visionos_motion.gd` — `VisionOSMotion`: spring (`TRANS_BACK`), fade, elevate, `reduced_motion`. ✅
- `scripts/ui/window_controls.gd` — `VisionOSWindowControls`: 3 botones + señales `close/minimize/resize`. ✅ (fix `alignment`)
- `scripts/ui/visionos_theme.gd` — `VisionOSTheme`: platter/glass/button/slider/toggle. ⏳ (agente I1).

## 8. Fases de implementación

1. **Verificar export**: OpenXR vendors plugin, hand tracking en export, 64-bit, passthrough.
2. **UI base**: theme + motion + window controls; cablear en `spatial_panel_3d` (controles) y `system_bars` (dock/ornaments).
3. **Passthrough**: `xr_manager.gd` switch OPAQUE/ALPHA/ADDITIVE + `transparent_bg`.
4. **Room scale**: reset de origen + comfort fade.
5. **Manos**: nodos XR + `XR_EXT_hand_interaction` + acción compartida; modo manos/controladores.
6. **Gestos**: integrar Godot-XR-AH o HandPoseDetector + filtro 1€.
7. **Spatial notes**: notas ancladas con spatial anchors (idea FloatNotes).

## 9. Riesgos / verificación

- **No hay Godot local** → los `.gd` nuevos no están compilados; abrir el proyecto en Godot 4.3+ y revisar errores de parseo.
- El ES: no todo el Sense Pack Unity está en el plugin OpenXR de Godot; validar feature por feature.
- PICO permite manos **o** mandos: probar ambos modos y el cambio.
- El `.tres` de theme es enorme; preferir `VisionOSTheme` programático antes que editar el tema a mano.
