# Arquitectura — Spatial Workspace XR

Ver también:
- [Assessment del proyecto](ASSESSMENT-PROYECTO-2026-12.md)
- [Modelo Windows · Volumes · Spaces](MODELO-VENTANAS-VOLUMENES-ESPACIOS.md)
- [Plan de simplificación](PLAN-SIMPLIFICACION-2026-12.md)

## Capas

```
SPACE (SpatialSpaceController + SpatialEnvironment + PicoSpatialMeshManager)
  · Shared Space (MR passthrough) / Full Space (inmersivo)
  · Escaneo de habitación (mesh/planes/semántica, presupuesto 2 ms/frame, freeze)
  · Superficies y anclas persistentes (user://spatial_anchors.json)
  · IA de entorno (cámara/NPU, tracker 3D, LAN sidecar / nube)
        │
Desktop Shell (Workspace)
  ├─ Volume "Voz"  → scripts/workspace/thinking_orb.gd
  ├─ Volume "Menú" → scripts/workspace/launcher_volume.gd (AppRegistry)
  ├─ WINDOWS       → SpatialPanel3D y derivados (SubViewport 2D, web/PDF nativo)
  └─ VOLUMES       → SpatialVolume3D y derivados (carrusel, ideas, mapa, 3D)
        │
Entrada (SpatialXRManager)
  · 26 joints OpenXR → HandPoseEngine + HandAimStabilizer + MicrogestureEngine
  · Arbitraje manos/controles, puntero armado por gesto de señalar, pinch click
  · SpatialViewportBridge: rayo 3D → eventos 2D en SubViewport
        │
IA / voz
  · GptLiveClient (WebSocket realtime) + Workspace._on_gpt_live_tool_call
  · AgentOrchestratorBridge / ProviderRevolver / LiveModelManager / MCP cards
  · SpatialUiParser + renderers 2D/3D (schema spatial-ui/v1)
  · SpatialSceneRegistry + SpatialObjectController (deixis, manipulación, undo)
```

## Escena principal

`scenes/main.tscn`: `Main` → `XRManager`, `Coordinator`, `XROrigin3D` (`XRCamera3D`, `LeftController`/`RightController` + Pointer, `Workspace` con orbe, paneles base y volúmenes) y `Overlay/DebugLabel`.
En arranque, `Workspace._apply_clean_desktop_state()` oculta paneles/volúmenes/chrome de desarrollo y deja visibles solo el orbe y el `LauncherVolume`.

## Flujos clave

1. **Abrir app:** toque en tile 3D del Menú → `Workspace._on_launcher_entry_activated(id)` → `open_app` (Window o Volume) → se coloca al frente y se registra como abierto; el Menú resalta tiles abiertos.
2. **Click UI:** mano señalando (puntero armado) o control → `SpatialViewportBridge` → `SubViewport`.
3. **Voz:** `TranscriptPanel` → `GptLiveClient` → tool call → `Workspace._on_gpt_live_tool_call` (manipular, renderizar UI, escanear, abrir web, etc.).
4. **Space:** `SpatialSpaceController.start_scan/freeze_scan`, `set_mode(SHARED/FULL)`, `save_anchors/load_anchors`, `get_semantic_surfaces/find_nearest_surface`; `Workspace.start_quick_room_scan/freeze_room_scan` y anclas delegan en él.

## Persistencia

`user://`: `spatial_settings.json`, `live_interaction_profile.json`, `live_model_config.json`, `cloud_ai_config.json`, `workspace_layout_xr.json`, `spatial_anchors.json`, `refined_room_layout.json`.

## Verificación

- `scenes/dev/demo_smoke_test.gd` (headless integración).
- `scripts/verify_demo_features.py`: Suite 1 parseo `.gd` + seguridad, Suite 2 contratos de API, Suite 3 escenas `.tscn`, Suite 4 Python/PowerShell/sidecar, Suite 5 (legacy web) omitida.
