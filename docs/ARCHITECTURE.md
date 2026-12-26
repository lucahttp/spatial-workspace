# Arquitectura — Spatial Workspace XR

Ver también:
- [Assessment del proyecto](ASSESSMENT-PROYECTO-2026-12.md)
- [Modelo Windows · Volumes · Spaces](MODELO-VENTANAS-VOLUMENES-ESPACIOS.md)
- [Plan de simplificación](PLAN-SIMPLIFICACION-2026-12.md)
- [Arquitectura futura de agente espacial (patrones Freefall)](ARQUITECTURA-AGENTE-ESPACIAL-FREEFALL.md)

## Capas (Fase 2–3 consolidada)

```
SPACE (SpatialSpaceController + SpatialEnvironment + PicoSpatialMeshManager)
  · Shared Space (MR passthrough) / Full Space (inmersivo)
  · Escaneo de habitación (mesh/planes/semántica, presupuesto 2 ms/frame, freeze)
  · Dueño único de surface snapping (evaluate_wall_table_snap / evaluate_tabletop_snap / should_detach_surface)
  · Superficies y anclas persistentes (user://spatial_anchors.json)
  · IA de entorno (cámara/NPU, tracker 3D, sidecar LAN endurecido en 127.0.0.1 + token)
        │
Desktop Shell (Workspace + 4 módulos cohesivos)
  ├─ workspace_layout.gd          → persistencia layout XR, perfiles responsive, anclas
  ├─ workspace_generative_host.gd → UI generativa, QuickLook, Mapa 3D, OpenSCAD, WebPanel
  ├─ workspace_voice_tools.gd     → GPT Live tools, settings por voz, intents de gestos
  ├─ workspace_demo_director.gd   → tours demo bajo demanda
  ├─ Volume "Voz"  → thinking_orb.gd (hereda SpatialVolumeRoot)
  ├─ Volume "Menú" → launcher_volume.gd (hereda SpatialVolume3D → SpatialVolumeRoot; AppRegistry)
  ├─ WINDOWS       → SpatialWindow3D → SpatialPanel3D / SpatialWebPanel3D / SpatialNote / SensorLab (lazy) / Gestos Lab (lazy)
  └─ VOLUMES       → SpatialVolumeRoot → SpatialVolume3D / DocumentCarousel3D / IdeaGraph3D / ThinkingOrb
  · Chrome único   → SpatialSurfaceChrome (GrabBar + CloseOrb + ray/pointer gating compartido)
        │
Entrada y Gestos (SpatialXRManager + módulos)
  ├─ xr_session_controller.gd     → OpenXR/RealityKit lifecycle, passthrough, chroma PCVR
  ├─ xr_hand_input_processor.gd   → 26 joints, rest-zone, overlap, pointer-arm, aim smoothing
  ├─ interaction_router.gd        → árbitro único de intención, user-input-wins y ruteo de gestos
  ├─ Biblioteca de gestos manuales:
  │   · hand_geometry.gd + hand_gesture_state.gd
  │   · hand_pose_template.gd + hand_pose_library.gd + hand_pose_recorder.gd (8 poses JSON + captura)
  │   · hand_body_pose_detector.gd (poses relativas al cuerpo) + hand_action_bridge.gd
  │   · hand_gesture_dataset_logger.gd + tools/hand_gesture_ml/ (MLP numpy)
  └─ SpatialSettingsManager       → tienda Live JSON delegando en settings_schema.gd + voice_command_parser.gd
        │
IA / voz
  · GptLiveClient (WebSocket realtime) + WorkspaceVoiceTools
  · AgentOrchestratorBridge / ProviderRevolver / LiveModelManager / MCP cards
  · SpatialUiParser + renderers 2D/3D (schema spatial-ui/v1)
  · SpatialSceneRegistry + SpatialObjectController (deixis, manipulación, undo)
```

## Escena principal

`scenes/main.tscn`: `Main` → `XRManager`, `Coordinator`, `XROrigin3D` (`XRCamera3D`, `LeftController`/`RightController` + Pointer, `Workspace` con orbe, paneles base y volúmenes) y `Overlay/DebugLabel`.
En arranque, `Workspace._apply_clean_desktop_state()` oculta paneles/volúmenes/chrome de desarrollo y deja visibles solo el orbe (`ThinkingOrb`) y el menú (`LauncherVolume`). Herramientas avanzadas (`SensorLab`, `Gestos Lab`, `OrchestratorHub`, `SpatialLab`, `CodeStudio`) se abren bajo demanda desde `Avanzado`.

## Flujos clave

1. **Abrir app:** toque en tile 3D del Menú → `Workspace._on_launcher_entry_activated(id)` → `open_app` (Window o Volume) → se coloca al frente y se registra como abierto; el Menú resalta tiles abiertos.
2. **Click y agarre unificados:** mano señalando (puntero armado) o control → `SpatialViewportBridge` / `SpatialSurfaceChrome` (`GrabBarCollider` / `CloseOrbCollider`); dos manos = escalar/rotar.
3. **Gestos de biblioteca → escritorio:** `XRHandPoseLibrary` (`victory`, `thumbs_up`, `thumbs_down`, `stop`) y `XRHandBodyPoseDetector` (`hand_up`) → `SpatialInteractionRouter` (suprimido mientras el usuario manipula + cooldown) → `WorkspaceVoiceTools.handle_gesture_intent`.
4. **Space:** `SpatialSpaceController` centraliza Shared/Full Space, `start_scan`/`freeze_scan`, snap de paredes/mesas para Windows y tabletop para Volumes, y persistencia de anclas.
5. **Voz:** `TranscriptPanel` → `GptLiveClient` → tool call → `WorkspaceVoiceTools._on_gpt_live_tool_call`.

## Persistencia y seguridad

- `user://`: `spatial_settings.json`, `live_interaction_profile.json`, `live_model_config.json`, `cloud_ai_config.json`, `workspace_layout_xr.json`, `spatial_anchors.json`, `refined_room_layout.json`, `hand_poses.json`.
- `tools/spatial-ai-sidecar/server.py`: escucha en `127.0.0.1` por defecto; exponer en LAN (`0.0.0.0` u otra IP no-loopback) exige `SPATIAL_LAN_TOKEN` (Bearer) salvo flag explícito `--allow-unauthenticated-lan`.

## Verificación

- `scenes/dev/unit_tests_suite.gd`: tests unitarios headless por módulo (AppRegistry, SpaceController, InteractionRouter, SurfaceChrome, Window/Volume bases, SettingsSchema/VoiceCommandParser, ManipulationMath, AimStabilizer, Microgestures, SpatialUiParser, SemanticObjectTracker3D).
- `scenes/dev/gesture_suite_test.gd`: suite headless de la biblioteca de gestos (105 checks).
- `scenes/dev/demo_smoke_test.gd`: integración headless end-to-end del escritorio completo.
- `scripts/verify_demo_features.py`: Suite 1 parseo `.gd` + seguridad, Suite 2 contratos de API, Suite 3 escenas `.tscn`, Suite 4 Python/PowerShell/sidecar/`hand_gesture_ml`.
