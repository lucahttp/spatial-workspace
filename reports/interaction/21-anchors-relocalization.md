# 21 · Anclajes espaciales, relocalización y contenido anclado al entorno real

> **Proyecto:** Spatial Workspace — PICO 4 Ultra (standalone, Android ARM64, PICO OS), Godot 4.7.2 + `godot_openxr_vendors` 5.2.0 + GDExtension propia `pico_openxr_spatial`.
> **Fecha:** 2026-12-14.
> **Método:** lectura de especificación OpenXR (Khronos), inventario de conformidad del runtime, documentación oficial de PICO, documentación y código fuente de Godot 4.7.2 / `godot_openxr_vendors` 5.2.0, y código del repo. Todo lo que no pude confirmar con una fuente leída está marcado **no verificado**.
> **Alcance:** anclas espaciales, persistencia/relocalización, estabilidad virtual-real, anclaje a superficies, semántica de objetos, oclusión, guardian/safeguard y contenido fuera del campo de visión.

---

## 0. Resumen ejecutivo

1. **El camino correcto para este proyecto es el estándar Khronos, no una API propietaria.** PICO 4 Ultra anuncia soporte de `XR_EXT_spatial_entity`, `XR_EXT_spatial_anchor`, `XR_EXT_spatial_persistence` y `XR_EXT_spatial_persistence_operations` en el inventario de conformidad del runtime ([inventario](https://raw.githubusercontent.com/KhronosGroup/OpenXR-Inventory/main/runtimes/bytedance_pico_4_ultra.json)). Godot 4.7.2 ya implementa esas extensiones en su módulo OpenXR ([tutorial](https://docs.godotengine.org/en/4.7/tutorials/xr/openxr_spatial_entities.html)), así que **no hace falta escribir C++ para anclas locales persistentes**.
2. **Hoy el proyecto no tiene anclas reales.** `project.godot` tiene `spatial_entity/enabled=false`, `enable_spatial_anchors=false`, `enable_persistent_anchors=false` y `enable_builtin_anchor_detection=false`. La GDExtension propia implementa sensing/mesh/scene/plane, **no** `XR_BD_spatial_anchor`. Los “anclajes activos” que aparecen en documentación interna y en textos de demo son afirmaciones sin implementación detrás. Hay que construirlos.
3. **Persistencia sí, pero condicionada.** El UUID de un ancla persistente sobrevive sesiones; el contenido no. La app debe guardar en `user://` el mapa `UUID → qué contenido va ahí`. Godot expone `OpenXRAnchorTracker.uuid` y `uuid_changed`; al descubrir anclas persistidas, **solo asigna UUID cuando el estado de persistencia es `LOADED`** ([fuente](https://raw.githubusercontent.com/godotengine/godot/4.7.2-stable/modules/openxr/extensions/spatial_entities/openxr_spatial_anchor.cpp)). Un ancla que el runtime no logra localizar no se puede distinguir por UUID desde la API de alto nivel de Godot: hay que detectarla por timeout y por estado de tracking, o bajar a discovery propio.
4. **La calidad depende de la distancia y de la geometría observable.** PICO recomienda colocar/usar anclas a menos de **3 m del HMD** y dice que la recuperación depende de cuánto se miró/alrededor del ancla, con un radio máximo de **~5 m**; más lejos puede no recuperarse ([doc PICO](https://developer-global.pico-interactive.com/document/unity-openxr/spatial-anchor)). Meta documenta el mismo patrón con el objeto: el drift crece con la distancia al ancla ([best practices](https://developers.meta.com/vr/documentation/unity/unity-spatial-anchors-best-practices)).
5. **El contenido debe colgar de un `XRAnchor3D`, no de una pose copiada.** El runtime corrige la pose del ancla de forma independiente; copiar la transformada a un `Node3D` normal congela el error y produce el clásico “el panel se va solo”. Además, un ancla no se puede mover: para reubicar contenido se crea otra ancla y se borra la anterior (documentado en el [demo de referencia de Godot](https://github.com/BastiaanOlij/spatial-entities-demo)).
6. **Para superficies, la mejor señal disponible en PICO es el mesh semántico (`XR_BD_spatial_mesh`, 28 etiquetas) más los planos (`XR_EXT_spatial_plane_tracking`).** PICO **no** anuncia `XR_EXT_spatial_plane_semantic_label` ni `XR_EXT_spatial_object_tracking` ni `XR_EXT_spatial_marker_tracking`; por lo tanto `plane_label` puede venir vacío y no hay tracking de objetos arbitrarios.
7. **Oclusión:** PICO 4 Ultra no anuncia depth del entorno por ojo; la oclusión realista se hace con el mesh espacial y un material que escriba profundidad (el proyecto ya lo tiene). El mesh se actualiza con la mirada, tiene LOD y se limita a ~5 m alrededor del HMD ([doc PICO mesh](https://developer-global.pico-interactive.com/document/unity/spatial-mesh)); no es un collider de seguridad.
8. **UX:** el patrón que mejor funciona es *“localizar sin bloquear, mostrar fantasma solo cuando hay pose creíble, y ofrecer re-anclar cuando no la hay”*. Nunca renderizar contenido en el origen (0,0,0) “mientras carga”: `XRAnchor3D` se queda en el origen hasta que el ancla existe ([doc Godot](https://docs.godotengine.org/en/4.7/classes/class_xranchor3d.html)).
9. **Seguridad:** en PICO, las apps OpenXR “tradicionales” usan por defecto **VR safety mode** (boundary); el modo MR sin boundary es opcional para el desarrollador ([doc PICO](https://developer-global.pico-interactive.com/document/spatial-design/security-protection)). MR Safeguard es experimental, requiere Spatial Mesh y revisión de la app ([doc PICO](https://developer-global.pico-interactive.com/document/unity-openxr/mr-safeguard)).
10. **Riesgo principal:** la API de entidades espaciales de Godot está marcada como *experimental* en 4.7.2; conviene aislarla detrás de un manager propio para poder cambiarla sin tocar el resto de la app.

---

## 1. Estado real del proyecto (auditoría rápida)

| Hecho | Evidencia | Consecuencia |
|---|---|---|
| Entidades espaciales deshabilitadas | `godot-spatial-workspace/project.godot`: `xr/openxr/extensions/spatial_entity/*=false` | Ninguna ancla Khronos se crea ni se descubre hoy. |
| No hay código de anclas | Búsqueda en `scripts/`: solo usos de `XRServer.TRACKER_ANCHOR` para planos y texto de demo | No existe `OpenXRSpatialAnchorCapability` en el proyecto. |
| La GDExtension propia no implementa anclas | `addons/pico_openxr_spatial/README.md` y headers: sensing, mesh, scene, plane, future | No hay `xrCreateSpatialAnchorAsyncBD` ni `XR_BD_spatial_anchor`. |
| Permiso de datos espaciales | `build_and_install_pico.ps1` inyecta `com.picovr.permission.SPATIAL_DATA` en el manifest | El permiso está resuelto para el flujo de build por script; si se exporta desde el editor, hay que agregarlo a mano. |
| Planos ya integrados | `scripts/xr/spatial_environment.gd` crea `XRAnchor3D` para `OpenXRPlaneTracker` | La infraestructura de `XRAnchor3D` ya se usa, pero para planos, no para anclas creadas por la app. |
| Mesh y semántica ya integrados | `scripts/xr/pico_spatial_mesh_manager.gd` (LOD, labels en `COLOR.r`, colisión) | Se puede reutilizar para snapping y oclusión. |
| Oclusión ya integrada | Shader de oclusión del mesh (`depth_draw_always`) | Reutilizar; no reemplazar por depth texture (no existe en PICO 4 Ultra). |

> **Conclusión de la auditoría:** el proyecto está a una capa de distancia (un manager de anclas + activar settings + permiso) de tener persistencia real, pero **hoy no la tiene**.

---

## 2. Tabla maestra: concepto → API/técnica → disponibilidad en PICO 4 Ultra → fuente

> “Sí” = la extensión figura en el inventario de conformidad del PICO 4 Ultra o la funcionalidad está documentada por PICO. “No” = no figura / no existe. “No verificado” = no encontré confirmación explícita para este runtime o para Godot.

### 2.1 Núcleo de anclas y persistencia

| Concepto | API o técnica exacta | PICO 4 Ultra | URL |
|---|---|---|---|
| Ancla espacial estándar | `XR_EXT_spatial_anchor`; `xrCreateSpatialAnchorEXT`; componente `XR_SPATIAL_COMPONENT_TYPE_ANCHOR_EXT` | **Sí** | https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_anchor.html |
| Persistencia entre sesiones | `XR_EXT_spatial_persistence`; `XrSpatialPersistenceContextEXT`; UUID por entidad | **Sí** | https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_persistence.html |
| Guardar/borrar persistencia | `XR_EXT_spatial_persistence_operations`; `xrPersistSpatialEntityAsyncEXT`, `xrUnpersistSpatialEntityAsyncEXT` | **Sí** | https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_persistence_operations.html |
| Ancla propietaria PICO | `XR_BD_spatial_anchor`; provider `XR_SENSE_DATA_PROVIDER_TYPE_ANCHOR_BD`; `xrCreateSpatialAnchorAsyncBD`, `xrPersistSpatialAnchorAsyncBD` | **Sí** | https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_spatial_anchor.html |
| Anclas compartidas PICO | `XR_BD_spatial_anchor_sharing`; `xrShareSpatialAnchorAsyncBD`, `xrDownloadSharedSpatialAnchorAsyncBD` | **Sí** (requiere nube/cuenta) | https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_spatial_anchor_sharing.html |
| `XR_ANDROID_anchor` | No existe con ese nombre. Android XR usa `XR_ANDROID_trackables`, `XR_ANDROID_spatial_anchor_space`, `XR_ANDROID_device_anchor_persistence`, `XR_ANDROID_geospatial_anchor` | **No** (no aplica a PICO) | https://github.com/KhronosGroup/OpenXR-Docs/blob/main/specification/registry/xr.xml |
| Crear ancla desde GDScript | `OpenXRSpatialAnchorCapability.create_new_anchor(transform_local, RID(), null)` | **Sí** (Godot 4.7; API experimental) | https://docs.godotengine.org/en/4.7/classes/class_openxrspatialanchorcapability.html |
| Hacer persistente | `OpenXRSpatialAnchorCapability.persist_anchor(tracker, RID(), Callable())` + `uuid_changed` | **Sí** en runtime; **no verificado** en dispositivo con Godot | https://docs.godotengine.org/en/4.7/classes/class_openxrspatialanchorcapability.html |
| Quitar ancla persistente | `unpersist_anchor()` y, al completar, `remove_anchor()` | **Sí** | https://docs.godotengine.org/en/4.7/classes/class_openxrspatialanchorcapability.html |
| Auto-detección al arrancar | `xr/openxr/extensions/spatial_entity/enable_builtin_anchor_detection=true` | **Sí** (Godot 4.7) | https://docs.godotengine.org/en/4.7/tutorials/xr/openxr_spatial_entities.html |
| UUID del ancla | `OpenXRAnchorTracker.uuid` (solo cuando `XR_SPATIAL_PERSISTENCE_STATE_LOADED_EXT`) | **Sí** | https://docs.godotengine.org/en/4.7/classes/class_openxranchortracker.html |
| Estado de tracking | `OpenXRSpatialEntityTracker.ENTITY_TRACKING_STATE_TRACKING/PAUSED/STOPPED` | **Sí** | https://docs.godotengine.org/en/4.7/classes/class_openxrspatialentitytracker.html |
| Estado de persistencia | `LOADED` / `NOT_FOUND` (`XrSpatialPersistenceStateEXT`) | **Sí** | https://raw.githubusercontent.com/KhronosGroup/OpenXR-SDK/release-1.1.63/include/openxr/openxr.h |
| Fallo al persistir | `ENTITY_NOT_TRACKING`, `PERSIST_UUID_NOT_FOUND` | **Sí** | https://raw.githubusercontent.com/KhronosGroup/OpenXR-Docs/main/specification/sources/chapters/extensions/ext/ext_spatial_persistence.adoc |
| Permiso de datos espaciales | `com.picovr.permission.SPATIAL_DATA` (manifest + grant) | **Sí** (obligatorio) | https://raw.githubusercontent.com/KhronosGroup/OpenXR-Docs/main/specification/config/bd_spatial_data_perm.adoc |

### 2.2 Superficies, semántica y objetos

| Concepto | API o técnica exacta | PICO 4 Ultra | URL |
|---|---|---|---|
| Planos (piso, pared, mesa, techo) | `XR_EXT_spatial_plane_tracking`; `OpenXRPlaneTracker`; `plane_alignment` | **Sí** | https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_plane_tracking.html |
| Etiqueta semántica de plano | `XR_EXT_spatial_plane_semantic_label`; `plane_label` | **No** en inventario | https://raw.githubusercontent.com/KhronosGroup/OpenXR-Inventory/main/runtimes/bytedance_pico_4_ultra.json |
| Mesh semántico en vivo | `XR_BD_spatial_mesh`; 28 etiquetas (`XrSemanticLabelBD`); LOD coarse/medium/fine | **Sí** | https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_spatial_mesh.html |
| Cajas/superficies semánticas de Room Capture | `XR_BD_spatial_scene`; escenas y “scene anchors” del sistema (solo lectura para la app) | **Sí** | https://developer-global.pico-interactive.com/document/unity/scene-capture/ |
| Detección de objetos arbitrarios | `XR_EXT_spatial_object_tracking` | **No** en el inventario (sin API estándar de object tracking) | https://raw.githubusercontent.com/KhronosGroup/OpenXR-Inventory/main/runtimes/bytedance_pico_4_ultra.json |
| QR / marcadores | `XR_EXT_spatial_marker_tracking` | **No** en el inventario (sin API estándar de markers) | https://raw.githubusercontent.com/KhronosGroup/OpenXR-Inventory/main/runtimes/bytedance_pico_4_ultra.json |
| Oclusión por geometría real | Mesh `XR_BD_spatial_mesh` + material que escribe profundidad | **Sí** (mesh); depth del entorno por ojo **No** | https://developer-global.pico-interactive.com/document/unity/spatial-mesh/ |
| Alcance del mesh | ~5 m de radio alrededor del HMD; se actualiza según campo de visión | **Sí** (documentado) | https://developer-global.pico-interactive.com/document/unity/spatial-mesh/ |
| Detección de objetos por IA | YOLO/SecureMR (proyecto) + raycast a mesh/planos | **Parcial** (2D por frame, sin ID persistente) | `godot-spatial-workspace/scripts/xr/pico_ondevice_ai_manager.gd` |

### 2.3 Estabilidad, timing y seguridad

| Concepto | API o técnica exacta | PICO 4 Ultra | URL |
|---|---|---|---|
| Tiempo de pose / predicción | `XrFrameState.predictedDisplayTime`; `xrLocateViews` lo más tarde posible | **Sí** (core OpenXR) | https://github.com/KhronosGroup/OpenXR-Docs/blob/main/specification/sources/chapters/rendering.adoc |
| Reprojection del compositor | El runtime reproyecta la capa de proyección; usar un espacio world-locked | **Sí** (core) | https://github.com/KhronosGroup/OpenXR-Docs/blob/main/specification/sources/chapters/rendering.adoc |
| Frame synthesis | `XR_EXT_frame_synthesis`; setting Godot `xr/openxr/extensions/frame_synthesis` | Runtime **Sí**; Godot+PICO **no verificado** | https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_frame_synthesis.html |
| Application Space Warp | `XR_FB_space_warp`; setting “Application Space Warp” del plugin | **Sí** (el plugin documenta Meta y Pico) | https://github.com/GodotVR/godot_openxr_vendors/blob/5.2.0-stable/docs/manual/meta/application_space_warp.rst |
| Boundary / play area en Godot | `XRInterface.get_play_area()` (polígono convexo) | **Sí** si el runtime lo expone; **no verificado** en PICO | https://docs.godotengine.org/en/4.7/classes/class_xrinterface.html |
| Boundary nativo PICO | `XR_PICO_virtual_boundary`; `xrGetVirtualBoundaryGeometryPICO`, `xrGetVirtualBoundaryStatusPICO` | **Sí** (nativo); no expuesto por Godot | https://developer-global.pico-interactive.com/document/native/openxr-sdk-controller/ |
| Modos de seguridad | Spatial / MR / VR safety mode; OpenXR tradicional usa VR por defecto | **Sí** | https://developer-global.pico-interactive.com/document/spatial-design/security-protection |
| MR Safeguard | Esfera de detección 20 cm (HMD) / 10 cm (mandos); requiere mesh; experimental | **Sí** | https://developer-global.pico-interactive.com/document/unity-openxr/mr-safeguard |
| Campo de visión para UI | Núcleo dentro de ±33.5° H (±42° máx.) y ±20° V (±22.5° máx.) | **Sí** (guía de diseño) | https://developer-global.pico-interactive.com/document/spatial-design/pico-design-guidelines/ |

---

## 3. Cómo funciona de verdad (modelo mental correcto)

### 3.1 Ciclo de vida de un ancla

1. **Crear** el ancla en una pose del espacio de juego (`xrCreateSpatialAnchorEXT`). En Godot, `create_new_anchor` usa `baseSpace = play space` y `time = predicted display time` ([código](https://raw.githubusercontent.com/godotengine/godot/4.7.2-stable/modules/openxr/extensions/spatial_entities/openxr_spatial_anchor.cpp)). Es decir: el ancla nace en la pose *predicha para el frame*, no en la pose “actual” del CPU.
2. **Esperar tracking.** El runtime puede devolver el ancla en `PAUSED`; solo se debe leer su pose si el estado es `TRACKING` ([spec](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_anchor.html)).
3. **Persistir** (opcional) con `xrPersistSpatialEntityAsyncEXT`. La operación puede esperar a que el ancla entre en tracking; si no lo logra, devuelve `ENTITY_NOT_TRACKING` ([spec](https://raw.githubusercontent.com/KhronosGroup/OpenXR-Docs/main/specification/sources/chapters/extensions/ext/ext_spatial_persistence.adoc)).
4. **Obtener UUID.** Al completar, el runtime entrega un `XrUuid` válido entre sesiones. Godot lo asigna al tracker y emite `uuid_changed`.
5. **Reutilizar en otra sesión.** Con `enable_builtin_anchor_detection`, Godot crea un `OpenXRAnchorTracker` por ancla persistente descubierta; el UUID se setea cuando el estado es `LOADED`.
6. **Borrar.** Primero `unpersist` (destruye el UUID y el registro), después `remove_anchor`. Godot falla si intentás borrar un ancla todavía persistente ([doc](https://docs.godotengine.org/en/4.7/classes/class_openxrspatialanchorcapability.html)).
7. **Mover.** No se puede: el ancla representa un punto físico fijo. Si el contenido debe moverse, se crea un ancla nueva y se destruye la vieja.

### 3.2 Qué pasa si el usuario cambia de habitación o mueve muebles

- El ancla sigue apuntando al punto físico original. Si el mueble se movió, el contenido queda flotando donde estaba el mueble, no donde está ahora.
- Si el usuario está en otra habitación, el runtime puede no localizar el ancla. PICO lo dice explícitamente: si no se puede recuperar, conviene **guiar al usuario de vuelta al lugar** o dejarlo **volver a colocar** el contenido / capturar el espacio nuevo ([doc PICO](https://developer-global.pico-interactive.com/document/unity-openxr/spatial-anchor)).
- La recuperación depende de la zona observada: PICO recomienda colocar anclas dentro de 3 m del HMD y dice que el área de recuperación está relacionada con lo que el usuario miró alrededor, con máximo ~5 m; más allá puede no recuperarse. *(Es guía del SDK Unity de PICO; el comportamiento exacto del camino Khronos en Godot hay que medirlo en dispositivo.)*
- **Un ancla no persistida se destruye al salir de la app.** Si el contenido debe sobrevivir, persistí el ancla; el UUID es lo que te permite reencontrarla ([doc PICO](https://developer-global.pico-interactive.com/document/unity-openxr/spatial-anchor)).
- **Anclas compartidas:** el receptor descarga el ancla desde la nube y puede localizarla, pero no puede persistirla ni “despersistirla” localmente; el creador necesita cuenta PICO y conexión ([doc PICO](https://developer-global.pico-interactive.com/document/unity/shared-spatial-anchors/)).
- **No hay una señal de “este UUID falló” en la API de alto nivel de Godot.** El tracker aparece cuando el runtime lo descubre; si no aparece, no hay callback. La app debe implementar timeout + estado de tracking + (si se necesita precisión) discovery propio con filtro de UUID.

### 3.3 Deriva, jitter y “swim”

| Fenómeno | Qué se ve | Causa | Mitigación |
|---|---|---|---|
| **Deriva (drift)** | El contenido se desplaza lentamente respecto al objeto real, sobre todo al alejarse. | El mapa SLAM se corrige con nueva geometría; errores acumulados. | Anclar el contenido, mantenerlo a <3 m del ancla, no copiar poses. |
| **Jitter** | Temblor de alta frecuencia en reposo. | Ruido de tracking, actualización de pose a distinta fase que el render. | No filtrar la pose del ancla; filtar solo manos/controles; usar el tracker tal cual. |
| **Swim / lag** | El contenido “nada” cuando el usuario gira la cabeza. | Latencia entre pose y display; falta de reproyección. | Respetar `predictedDisplayTime`; el motor ya lo hace; evitar picos de frame; space warp. |
| **Pop / snap** | El contenido salta de golpe. | Relocalización o corrección del runtime. | Crossfade breve; no lerp entre poses inválidas; ocultar en `PAUSED`. |

La especificación es explícita: el runtime **ajusta la pose del ancla de forma independiente** para mantener el mapeo al mundo real, y las anclas **no se ven afectadas por el recenter del sistema** ([spec](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_anchor.html)). Por eso el contenido debe colgar del ancla y no de una transformada copiada.

Sobre latencia, la spec de rendering dice que el `predictedDisplayTime` debe ser preciso para evitar “black pull-in” y judder, y que conviene pedir las poses de vista lo más tarde posible para minimizar el error de predicción ([spec](https://github.com/KhronosGroup/OpenXR-Docs/blob/main/specification/sources/chapters/rendering.adoc)). Godot/OpenXR ya hacen esa parte; lo que la app puede arruinar es el frame time y el filtrado posterior.

---

## 4. Guía de implementación en Godot 4.7.2

### 4.1 Requisitos de proyecto y export

En `project.godot`:

```ini
[xr]
openxr/extensions/spatial_entity/enabled=true
openxr/extensions/spatial_entity/enable_spatial_anchors=true
openxr/extensions/spatial_entity/enable_persistent_anchors=true
openxr/extensions/spatial_entity/enable_builtin_anchor_detection=true
```

- `enabled` habilita el núcleo `XR_EXT_spatial_entity`; sin esto no hay nada.
- `enable_plane_tracking` es independiente; el proyecto ya usa planos.
- `enable_builtin_anchor_detection` es lo que hace que las anclas persistidas aparezcan solas como trackers al arrancar.

En export Android:

- Mantener `com.picovr.permission.SPATIAL_DATA` en el manifest. El script `build_and_install_pico.ps1` ya lo inyecta; si exportás desde el editor, verificá el manifest final.
- PICO exige además el grant en runtime; el runtime lo pide al crear el provider ([spec](https://raw.githubusercontent.com/KhronosGroup/OpenXR-Docs/main/specification/config/bd_spatial_data_perm.adoc)). Para el camino Khronos, **no verifiqué** si el runtime exige además algún meta-data específico; probar en dispositivo.
- El plugin `godot_openxr_vendors` 5.2.0 no aporta nada para anclas PICO: su manager de anclas es Meta (`XR_FB_spatial_entity`). **No usar `OpenXRFbSpatialAnchorManager` en PICO.**

Comprobación en runtime, después de `session_begun`:

```gdscript
func _ready() -> void:
    var xr := XRServer.find_interface("OpenXR") as OpenXRInterface
    if xr and not xr.is_initialized():
        await xr.session_begun
    print("anchor: ", OpenXRSpatialAnchorCapability.is_spatial_anchor_supported())
    print("persist: ", OpenXRSpatialAnchorCapability.is_spatial_persistence_supported())
```

Si `persist` es `false`, la app debe funcionar igual en modo “solo sesión” y avisarlo.

### 4.2 Arquitectura recomendada

```
XROrigin3D
├── XRCamera3D
├── SpatialEnvironment        (mesh/planos)
├── SpatialAnchorManager      (Node3D en identidad; escucha XRServer)
└── Anchor_<id>               (XRAnchor3D; hijo directo del origen)
    └── Contenido             (panel, nota, volumen, etc.)
```

- **Un `XRAnchor3D` por ancla.** No copiar `global_transform` a un `Node3D`.
- **El `XRAnchor3D` debe ser hijo directo de `XROrigin3D`.** El manager puede ser otro hijo del origen (en identidad) y crear los nodos de ancla bajo el origen, no bajo sí mismo.
- **Un ancla por grupo rígido.** Si varios objetos no se mueven entre sí, compartir el mismo ancla; así no se separan cuando el runtime corrige una y no la otra ([spec](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_anchor.html)).
- **El manager guarda el registro** `UUID → escena/props`. El ancla solo guarda la pose.
- **El contenido no se renderiza hasta que el ancla está `TRACKING`.** `XRAnchor3D` se queda en el origen hasta que el ancla existe; si lo dejás visible, aparece un panel en el piso.

### 4.3 Manager mínimo (crear, restaurar, detectar fallos)

```gdscript
class_name SpatialAnchorManager
extends Node3D

signal anchor_restored(uuid: String, node: XRAnchor3D)
signal anchor_missing(uuid: String, record: Dictionary)
signal anchor_state_changed(uuid: String, state: int)

const STORE_PATH := "user://spatial_anchors.json"
const RESTORE_TIMEOUT_SEC := 15.0

var _records: Dictionary = {}      # uuid -> record
var _nodes: Dictionary = {}        # tracker name -> XRAnchor3D
var _by_uuid: Dictionary = {}      # uuid -> XRAnchor3D
var _pending: Dictionary = {}      # tracker name -> record (recién creado)
var _persisting: Dictionary = {}   # tracker name -> true (persistencia en curso)
var _seen: Dictionary = {}         # uuid -> true (en esta sesión)

func _ready() -> void:
    _load()
    XRServer.tracker_added.connect(_on_tracker_added)
    XRServer.tracker_removed.connect(_on_tracker_removed)
    for tracker_name in XRServer.get_trackers(XRServer.TRACKER_ANCHOR):
        _on_tracker_added(tracker_name, XRServer.TRACKER_ANCHOR)
    await get_tree().create_timer(RESTORE_TIMEOUT_SEC).timeout
    _report_missing()

func _on_tracker_added(tracker_name: StringName, type: int) -> void:
    if type != XRServer.TRACKER_ANCHOR or _nodes.has(tracker_name):
        return
    var tracker := XRServer.get_tracker(tracker_name)
    if not (tracker is OpenXRAnchorTracker):
        return
    var anchor := XRAnchor3D.new()
    anchor.name = "Anchor_%s" % String(tracker_name).get_file()
    anchor.tracker = tracker_name
    anchor.pose = &"default"
    anchor.visible = false
    get_parent().add_child(anchor)   # XRAnchor3D debe colgar de XROrigin3D
    _nodes[tracker_name] = anchor
    tracker.uuid_changed.connect(_on_uuid_changed.bind(tracker_name, tracker))
    tracker.spatial_tracking_state_changed.connect(_on_state_changed.bind(tracker_name, tracker))
    _try_match(tracker_name, tracker)

func _spawn_unknown(tracker_name: StringName) -> void:
    # Placeholder visible para un UUID que no está en el registro guardado.
    _nodes[tracker_name].visible = true

func _offset_from_record(_rec: Dictionary) -> Transform3D:
    # Offset local del contenido respecto del pivote del ancla.
    # Debe ser un offset que guardaste vos; nunca una pose mundial.
    return Transform3D.IDENTITY

func _try_match(tracker_name: StringName, tracker: OpenXRAnchorTracker) -> void:
    var uuid := tracker.uuid
    if uuid.is_empty():
        return
    _seen[uuid] = true
    if not _records.has(uuid):
        _spawn_unknown(tracker_name)
        return
    if _by_uuid.has(uuid):
        return
    var rec: Dictionary = _records[uuid]
    var scene_path := String(rec.get("scene", ""))
    if scene_path.is_empty():
        _spawn_unknown(tracker_name)
        return
    var packed := load(scene_path) as PackedScene
    if packed == null:
        _spawn_unknown(tracker_name)
        return
    var content := packed.instantiate()
    if content is Node3D:
        (content as Node3D).transform = _offset_from_record(rec)
    _nodes[tracker_name].add_child(content)
    _nodes[tracker_name].visible = true
    _by_uuid[uuid] = _nodes[tracker_name]
    anchor_restored.emit(uuid, _nodes[tracker_name])

func _on_uuid_changed(tracker_name: StringName, tracker: OpenXRAnchorTracker) -> void:
    _try_match(tracker_name, tracker)

func _on_state_changed(state: int, tracker_name: StringName, tracker: OpenXRAnchorTracker) -> void:
    var anchor: XRAnchor3D = _nodes.get(tracker_name)
    if anchor == null:
        return
    # PAUSED/STOPPED: la pose no es confiable. No mover contenido.
    anchor.visible = state == OpenXRSpatialEntityTracker.ENTITY_TRACKING_STATE_TRACKING
    anchor_state_changed.emit(tracker.uuid, state)

func _on_tracker_removed(tracker_name: StringName, type: int) -> void:
    if type != XRServer.TRACKER_ANCHOR:
        return
    var anchor: XRAnchor3D = _nodes.get(tracker_name)
    if anchor:
        anchor.queue_free()
    _nodes.erase(tracker_name)

func _report_missing() -> void:
    for uuid in _records:
        if not _seen.has(uuid):
            anchor_missing.emit(uuid, _records[uuid])

func _load() -> void:
    if not FileAccess.file_exists(STORE_PATH):
        return
    var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(STORE_PATH))
    if data is Dictionary:
        _records = data.get("objects", {})

func _save() -> void:
    var f := FileAccess.open(STORE_PATH, FileAccess.WRITE)
    if f:
        f.store_string(JSON.stringify({"version": 1, "objects": _records}, "\t"))
```

Puntos finos:

- `uuid_changed` puede llegar **después** de `tracker_added`: por eso se conecta y se reintenta.
- `spatial_tracking_state == PAUSED` significa "no leas la pose": ocultar o mostrar fantasma, no mover.
- `_offset_from_record` debe ser un offset **local** guardado por vos (por ejemplo, el pivote del contenido respecto del ancla). **Nunca** reaplicar una pose mundial guardada: si cambió el espacio de juego, es basura.
- El manager solo **restaura** contenido existente. Cuando creás un ancla nueva, el código de colocación agrega el contenido como hijo del `XRAnchor3D` de ese tracker; el manager no lo duplica.
- El timeout de 15 s es deliberadamente conservador: PICO advierte que la recuperación mejora si el usuario mira y se mueve alrededor. No declares "perdido" mientras el usuario todavía no hizo ese recorrido; ofrecé "reintentar" antes de borrar nada.

### 4.4 Crear y persistir un ancla (flujo correcto)

```gdscript
func create_and_persist(world_pose: Transform3D, record: Dictionary) -> void:
    if not OpenXRSpatialAnchorCapability.is_spatial_anchor_supported():
        push_warning("Anclas no soportadas")
        return
    # create_new_anchor espera una transformada local al XROrigin3D
    var local := global_transform.affine_inverse() * world_pose
    var tracker := OpenXRSpatialAnchorCapability.create_new_anchor(local, RID(), null)
    if tracker == null:
        return
    _pending[tracker.name] = record
    tracker.spatial_tracking_state_changed.connect(_on_new_anchor_state.bind(tracker))
    if tracker.spatial_tracking_state == OpenXRSpatialEntityTracker.ENTITY_TRACKING_STATE_TRACKING:
        _on_new_anchor_state(OpenXRSpatialEntityTracker.ENTITY_TRACKING_STATE_TRACKING, tracker)

func _on_new_anchor_state(state: int, tracker: OpenXRAnchorTracker) -> void:
    if state != OpenXRSpatialEntityTracker.ENTITY_TRACKING_STATE_TRACKING:
        return
    if _persisting.has(tracker.name):
        return
    _persisting[tracker.name] = true
    if not OpenXRSpatialAnchorCapability.is_spatial_persistence_supported():
        _pending.erase(tracker.name)   # ancla de sesión: no hay UUID
        _persisting.erase(tracker.name)
        return
    var fut := OpenXRSpatialAnchorCapability.persist_anchor(tracker, RID(), Callable())
    fut.completed.connect(_on_persisted.bind(tracker, fut))

func _on_persisted(_result: OpenXRFutureResult, tracker: OpenXRAnchorTracker, fut: OpenXRFutureResult) -> void:
    if fut.get_result_value() != true:
        _persisting.erase(tracker.name)
        push_warning("No se pudo persistir el ancla")
        return
    var rec: Dictionary = _pending.get(tracker.name, {})
    rec["uuid"] = tracker.uuid
    _records[tracker.uuid] = rec
    _pending.erase(tracker.name)
    _seen[tracker.uuid] = true
    _save()
```

Notas:

- `persist_anchor` puede completarse con `false` si el ancla dejó de trackearse; hay que tratar ese caso como fallo de colocación, no como éxito.
- El UUID se setea recién en el callback de persistencia (Godot llama `set_uuid(completion.persistUuid)`); no lo leas antes.
- Si el usuario está moviendo la mano rápido, esperá ~150 ms de estabilidad antes de crear el ancla. Es una recomendación de UX, no una API.

### 4.5 Borrar / reemplazar

```gdscript
func remove_anchor(uuid: String) -> void:
    var anchor: XRAnchor3D = _by_uuid.get(uuid)
    if anchor == null:
        return
    var tracker := XRServer.get_tracker(anchor.tracker) as OpenXRAnchorTracker
    if tracker and tracker.has_uuid() and OpenXRSpatialAnchorCapability.is_spatial_persistence_supported():
        var fut := OpenXRSpatialAnchorCapability.unpersist_anchor(tracker, RID(), Callable())
        fut.completed.connect(func(_r): OpenXRSpatialAnchorCapability.remove_anchor(tracker))
    else:
        OpenXRSpatialAnchorCapability.remove_anchor(tracker)
    _records.erase(uuid)
    _save()
```

Para **mover** contenido: crear ancla nueva en la pose nueva, reparentar el contenido, borrar la vieja. No intentes “actualizar” la pose del ancla; no existe esa operación.

### 4.6 Colocación sobre superficies (snapping)

Flujo recomendado:

1. Raycast desde la mano/controlador contra **mesh** (`ConcavePolygonShape3D` del proyecto) y **planos** (`OpenXRPlaneTracker.get_shape()`).
2. Elegir el hit más cercano; descartar normales casi horizontales si el objeto es un panel de pared.
3. Clasificar la superficie:
   - `normal.y > 0.8` + altura < 0.25 m → piso.
   - `normal.y > 0.8` + altura 0.25–1.3 m → mesa.
   - `normal.y < -0.8` → techo.
   - resto → pared.
   - Si hay `plane_label` no vacío, usarlo como verdad; en PICO puede venir vacío (**no verificado**).
4. Alinear el “up” del objeto a la normal y sumar un offset por semiextensión + margen (2 cm; 5 cm si el mesh es LOD coarse).
5. Mostrar fantasma semitransparente sin colisión; confirmar con pinch/trigger.
6. Recién ahí crear el ancla en la pose del fantasma.

Helper de snap (aproximación por caja, suficiente para paneles/volúmenes). Para objetos “parados” sobre una mesa alinea el **up** local a la normal; para paneles de pared alinea el **forward (+Z)** a `−normal`:

```gdscript
static func snap_pose(hit: Vector3, normal: Vector3, size: Vector3,
        clearance := 0.02, yaw := 0.0, wall_mounted := false) -> Transform3D:
    var n := normal.normalized()
    var basis: Basis
    if wall_mounted:
        var f := -n                      # el panel mira hacia el usuario
        var up := Vector3.UP - f * f.dot(Vector3.UP)
        if up.length_squared() < 1e-4:
            up = Vector3.FORWARD
        up = up.normalized()
        var right := up.cross(f).normalized()
        basis = Basis(right, up, f)
    else:
        var q := Quaternion(Vector3.UP, n) if n.dot(Vector3.UP) > -0.999 \
            else Quaternion(Vector3.RIGHT, PI)
        basis = Basis(q) * Basis(Vector3.UP, yaw)
    var half := size * 0.5
    var support := absf(n.dot(basis.x)) * half.x \
        + absf(n.dot(basis.y)) * half.y \
        + absf(n.dot(basis.z)) * half.z
    return Transform3D(basis, hit + n * (support + clearance))
```

Para evitar interpenetración:

- Antes de confirmar, hacer `intersect_shape` o `ShapeCast3D` con el AABB del contenido; si colisiona, subir el margen.
- No usar el mesh como verdad absoluta: se actualiza cada ~120 ms en el proyecto y tiene LOD; para objetos en movimiento rápido, sumar margen.
- Para paneles de pared, el frente debe mirar **−normal**; para mesas, el “up” debe ser la normal. No uses `look_at` ciego con `Vector3.UP` cuando la normal es vertical (degenera).

### 4.7 Oclusión y colisión

- **Oclusión:** reutilizar el mesh del proyecto con material de profundidad. El patrón documentado por Godot para “hole punch” con passthrough usa `unshaded, shadow_to_opacity` y albedo negro ([tutorial](https://docs.godotengine.org/en/4.7/tutorials/xr/openxr_spatial_entities.html)); el proyecto usa `depth_draw_always`. Si aparece color negro en el visor, la variante correcta es escribir solo profundidad (alpha 0 + `depth_draw_always`); **verificar visualmente en dispositivo**.
- **Colisión:** el mesh ya genera `ConcavePolygonShape3D`. Mantener una capa separada para “entorno real” y no mezclarla con la capa de UI.
- **No hay depth texture por ojo:** PICO 4 Ultra no anuncia `XR_META_environment_depth`; la oclusión fina depende del mesh. Los bordes de objetos finos (patas de silla, cables) van a tener artefactos.

### 4.8 Estabilidad: qué hacer y qué no

**Hacer:**

- Colgar el contenido de `XRAnchor3D` y dejar que el runtime actualice la pose.
- Mantener el contenido interactivo a **0.5–3 m** del usuario y del ancla.
- Ocultar el contenido cuando el estado es `PAUSED`/`STOPPED`; mostrar fantasma, no mover.
- Mantener frame time estable (72 Hz = 13.9 ms; 90 Hz = 11.1 ms). Un pico aislado se percibe como “el panel se movió”.
- Si usás Application Space Warp, llamar `skip_space_warp_frame()` después de un recenter/teleport ([doc del plugin](https://github.com/GodotVR/godot_openxr_vendors/blob/5.2.0-stable/docs/manual/meta/application_space_warp.rst)).
- Medir jitter en reposo: guardar la pose del ancla por frame y calcular la delta; si supera ~1–2 mm/frame con el usuario quieto, es tracking/frame time, no tu código.

**No hacer:**

- No aplicar One-Euro/suavizado a la pose del ancla. El runtime ya la corrige; un filtro extra agrega lag y “swim”.
- No copiar `global_transform` del ancla a un `Node3D` y luego moverlo por física.
- No reaplicar una pose mundial guardada al restaurar.
- No cambiar la escala del mundo (`XROrigin3D.scale`) con anclas activas: el código de Godot tiene un TODO explícito sobre world scale/reference frame ([fuente](https://raw.githubusercontent.com/godotengine/godot/4.7.2-stable/modules/openxr/extensions/spatial_entities/openxr_spatial_anchor.cpp)).
- No usar `look_at` cada frame para paneles “auto-face-user” anclados: eso convierte el jitter de tracking en rotación visible. Usar histéresis/deadzone y actualizar a ~5–10 Hz, o solo al colocar.

### 4.9 Integración concreta con este repo

| Pieza actual | Qué hacer | Por qué |
|---|---|---|
| `scenes/main.tscn` / `XROrigin3D` | Agregar `SpatialAnchorManager` como hijo de `XROrigin3D`, al lado de `SpatialEnvironment`. | `XRAnchor3D` debe colgar de `XROrigin3D`; el manager necesita el origen para convertir poses. |
| `scripts/workspace/spatial_notes.gd` | Mantener `attach_to_anchor()`; reemplazar la serialización `{position, rotation}` por `{anchor_uuid, local_offset}` cuando el ancla sea persistente. Dejar la pose mundial solo como fallback de sesión. | `get_anchor_data()`/`apply_anchor_data()` guardan una pose que deja de ser válida al cambiar el espacio de juego. |
| `scripts/ui/spatial_panel_3d.gd` | Los paneles “fijos” se anclan; los “auto-face-user” se dejan sin ancla o con anclaje débil (solo posición, sin corrección agresiva de rotación). | Un panel que persigue la cabeza no puede ser estable en el mundo. |
| `scripts/ui/spatial_volume_3d.gd` | Al soltar un volumen sobre una mesa, hacer snap + crear ancla; guardar UUID en el registro del volumen. | Volúmenes sobre superficies son el caso ideal para anclas persistentes. |
| `scripts/workspace/spatial_object_controller.gd` | La intención de voz `pin`/`ancla` (línea ~971) debe llamar al manager y crear un ancla, no solo congelar la transformada. | “Fijar” sin ancla se rompe al recentrar o al mover la cabeza. |
| `scripts/xr/spatial_environment.gd` | No tocar la lógica de planos; el nuevo manager maneja solo anclas creadas por la app. | Evitar duplicar `XRAnchor3D` para planos y anclas. |
| `scripts/workspace/spatial_scene_registry.gd` | Agregar `anchor_uuid` al registro de objetos y persistirlo junto con el resto del estado. | El registro ya es el lugar natural para saber “qué objeto vive en qué ancla”. |
| `scripts/xr/spatial_settings_manager.gd` | Añadir comandos de voz: “anclar esto”, “soltar ancla”, “volver a colocar”, “dónde está…”. | La voz ya controla objetos; el ancla es otra acción de ese mismo modelo. |

Regla de migración: **el estado persistente debe ser `UUID + offset local + metadata`**, no una pose mundial. Las poses mundiales sirven para la sesión actual y para el preview de escritorio, no para la siguiente sesión.

---

## 5. Patrones de UX para relocalización y recuperación

### 5.1 Máquina de estados

| Estado | Cómo se detecta | Qué muestra la app | Acción permitida |
|---|---|---|---|
| `UNSUPPORTED` | `is_spatial_anchor_supported() == false` | Aviso discreto: “Este dispositivo no permite anclar contenido”. | Usar solo contenido frente al usuario; sin persistencia. |
| `NO_PERSISTENCE` | `is_spatial_persistence_supported() == false` | “El contenido se mantiene solo durante esta sesión”. | Anclas de sesión; no prometer persistencia. |
| `RESTORING` | Hay registros guardados y todavía no llegó el UUID | Nada en el mundo; indicador sutil en muñeca/menú. **No** renderizar en el origen. | Mover la cabeza/mirar alrededor. |
| `LOCALIZED` | Llegó el tracker con UUID `LOADED` y estado `TRACKING` | Contenido con fade-in de 150–250 ms. | Interactuar. |
| `PAUSED` | `spatial_tracking_state == PAUSED` | Fantasma translúcido o contenido oculto + “Buscando superficie…”. | Sin input hasta que vuelva. |
| `MISSING` | Timeout de restauración o UUID no visto | Tarjeta: “No encontramos [objeto] en este espacio”. | “Buscar”, “Volver a colocar”, “Ocultar”. |
| `OTHER_ROOM` | Ancla localizada a > 5–10 m del usuario | “Este contenido está en otra habitación”. | Guiar con mapa/flecha; no teletransportar. |

### 5.2 Patrón “fantasma + confirmación” (colocación)

- Fantasma semitransparente, sin colisión, con grid o contorno.
- Snap a superficie con histéresis (no vibrar entre dos planos).
- Confirmación explícita (pinch/trigger). Si el usuario suelta, no se crea ancla.
- Micro-animación de “asentado” (scale 0.98→1.0, 120 ms) para comunicar que quedó fijado.
- Texto: “Anclado a esta mesa. Se guardará en este dispositivo.”

### 5.3 Patrón de recuperación cuando el ancla no aparece

**No inventes una pose.** Si el ancla no se localizó, no sabés dónde está el contenido. Mostrar el contenido “en el último lugar” es engañoso y rompe la confianza. En su lugar:

1. **Explicar:** “No pudimos ubicar esta nota en el espacio actual.”
2. **Ofrecer buscar:** overlay con instrucción “Caminá hacia donde la dejaste y mirá alrededor”; botón “Reintentar”.
3. **Ofrecer re-anclar:** el contenido aparece en una bandeja flotante frente al usuario; se coloca con el flujo de fantasma; al confirmar, se crea un ancla nueva y se hace `unpersist` de la vieja.
4. **Ofrecer ocultar/eliminar:** “Ocultar por ahora” (mantiene el registro) y “Eliminar” (unpersist + borrar registro).

Copia sugerida (español rioplatense, breve):

- “No encontramos este contenido en el espacio actual.”
- “Acercate al lugar donde lo dejaste y mirá alrededor. Puede tardar unos segundos.”
- “¿Querés volver a colocarlo acá?”
- “Se guardó en este dispositivo. Si cambiás de habitación, va a quedar donde está.”

### 5.4 Patrón multi-habitación

- Guardar un `space_id` propio (texto libre o agrupación por proximidad de anclas). PICO no expone un “room id” en las APIs que leí; **no verificado**.
- Al restaurar, ordenar candidatos por distancia al usuario; usar el más cercano ([Meta best practices](https://developers.meta.com/vr/documentation/unity/unity-spatial-anchors-best-practices)).
- Si el ancla está a más de ~10 m, no renderizar contenido crítico; ofrecer mapa/flecha ([Meta](https://developers.meta.com/vr/documentation/unity/unity-spatial-anchors-best-practices)).
- Guardar **todas** las anclas, no solo la última: el usuario puede usar la app en varias habitaciones.

### 5.5 Patrón para contenido fuera de visión

- El contenido world-locked **no** sigue la mirada: si el usuario gira, desaparece. Es correcto; no lo fuerces a la cabeza.
- Para contenido crítico fuera de FOV: indicador de dirección en el borde, audio espacial, o mini-mapa.
- Núcleo de UI dentro de ±33.5° H / ±20° V; lo secundario, en periferia ([PICO](https://developer-global.pico-interactive.com/document/spatial-design/pico-design-guidelines/)).
- A más de 10 m, fade-out y señalización simple; no mostrar texto pequeño ([Meta](https://developers.meta.com/vr/documentation/unity/unity-spatial-anchors-best-practices)).
- Al recentrar, no teletransportar contenido anclado: el ancla no se mueve con el recenter ([spec](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_anchor.html)); si el usuario espera “volver a mi contenido”, ofrecer un botón “ir al contenido” con fade, no un salto seco.

---

## 6. Interacción con objetos reales

### 6.1 Qué se puede hacer con la API disponible

| Acción | Cómo | Límite real |
|---|---|---|
| **Apoyar** un objeto virtual sobre una mesa | Raycast a plano/mesh + snap por normal + ancla | El mesh tiene LOD y ~120 ms de latencia; sumar margen. |
| **Rodear** contenido (caminar alrededor) | Ancla world-locked + oclusión por mesh | El mesh solo cubre ~5 m; fuera de eso no hay oclusión. |
| **Medir** | Distancia entre dos anclas; tamaño de `XRAnchor3D.get_size()` para planos; bbox de `XR_BD_spatial_scene` para muebles | Precisión no documentada; **no verificado**. |
| **Señalar** un objeto real | Raycast + etiqueta semántica del mesh (`FLOOR`, `TABLE`, `WALL`, etc.) | 28 etiquetas; no hay instancias/IDs de objetos. |
| **Adjuntar a un objeto que se mueve** | No hay object tracking en PICO 4 Ultra | **No disponible**. Si el objeto se mueve, el ancla queda atrás. |
| **Reconocer un objeto arbitrario** | YOLO/SecureMR del proyecto (2D) + proyección a mundo | Sin ID persistente; no sirve como ancla estable. |

### 6.2 Semántica disponible

- **Mesh:** 28 etiquetas (`XrSemanticLabelBD`): piso, techo, pared, puerta, ventana, abertura, mesa, sofá, silla, humano, viga, columna, cortina, armario, cama, planta, pantalla, pared virtual, heladera, lavarropas, aire acondicionado, lámpara, cuadro, escalera, teclado, mouse, notebook ([enum en openxr.h](https://raw.githubusercontent.com/KhronosGroup/OpenXR-SDK/release-1.1.63/include/openxr/openxr.h)). El proyecto las codifica en `COLOR.r` (`label/255`) y las expone como `dominant_semantic_name` por bloque ([`pico_spatial_mesh_manager.gd`](C:/Users/lucas/spatial-workspace/godot-spatial-workspace/scripts/xr/pico_spatial_mesh_manager.gd)).
- **Scene Capture:** el sistema Room Capture genera “scene anchors” con etiquetas y componentes (paredes, piso, techo, muebles) que la app puede **leer** pero no modificar ([doc PICO](https://developer-global.pico-interactive.com/document/unity/scene-capture/)).
- **Planos:** `plane_alignment` (horizontal up/down, vertical, arbitrario) es confiable; `plane_label` depende de una extensión que PICO no anuncia.

### 6.3 Oclusión

- El mesh es la única geometría real disponible; no hay depth texture.
- Para que un objeto virtual quede detrás de una pared, el mesh debe escribir profundidad antes de dibujar el objeto. El proyecto ya lo hace con `depth_draw_always`.
- Los agujeros del mesh (superficies no escaneadas) se ven como “el objeto atraviesa la pared”. Es esperable; no vender oclusión perfecta.
- No usar el mesh como collider de seguridad para el usuario: es geometría reconstruida, puede estar desactualizada.

---

## 7. Obstáculos, guardian y límites

### 7.1 Modos de seguridad de PICO

PICO documenta tres modos ([doc](https://developer-global.pico-interactive.com/document/spatial-design/security-protection)):

- **Spatial safety mode:** detection de círculo/velocidad/obstáculos; el entorno real se revela a 0.5 m, mitad a 1 m, completo a 1.5 m. Adecuado para la mayoría de apps inmersivas.
- **VR safety mode:** boundary definido por el usuario; alerta al acercarse al borde; si el usuario sale, se revela el entorno. Adecuado para movimiento intenso.
- **MR safety mode:** sin boundary; detección de obstáculos y velocidad; revela el área obstruida cuando un objeto virtual tapa la visión y el usuario se acerca.

**Dato clave para este proyecto:** las apps OpenXR “tradicionales” usan **VR safety mode por defecto**; el modo MR es una opción del desarrollador. Si la app es MR y no pide modo MR, el usuario va a ver un boundary que no espera.

### 7.2 MR Safeguard

- Extensión de PICO para que el entorno real se vea cuando la “bola de detección” del HMD (20 cm) o de los mandos (10 cm) choca con el mesh.
- Requiere Spatial Mesh activo.
- Es **experimental** y requiere revisión de la app; no es un reemplazo del boundary para movimiento intenso ([doc](https://developer-global.pico-interactive.com/document/unity-openxr/mr-safeguard)).

### 7.3 Qué pasa cuando el usuario camina hacia contenido anclado

- El contenido no se mueve: el usuario se le acerca. Si está entre el usuario y un obstáculo, el sistema de seguridad (MR/Spatial) revela el entorno; el contenido puede quedar “dentro” de la pared si el ancla está mal.
- Reglas prácticas:
  - No colocar contenido interactivo en la trayectoria natural de caminata.
  - Mantener 0.5 m de margen alrededor de obstáculos y del contenido.
  - Si el contenido está a menos de 0.5 m de la cara, ocultarlo o desvanecerlo (confort).
  - Si el ancla queda fuera del play area (`XRInterface.get_play_area()`), avisar antes de que el usuario camine.

### 7.4 Boundary en Godot

- `XRInterface.get_play_area()` devuelve un polígono convexo en espacio virtual; vacío si no está disponible ([doc](https://docs.godotengine.org/en/4.7/classes/class_xrinterface.html)).
- `play_area_changed` permite reaccionar si el usuario redibuja el boundary.
- Para PICO nativo existe `XR_PICO_virtual_boundary` con geometría/estado/visibilidad, pero **no está expuesto por Godot**; requeriría GDExtension propia ([doc PICO](https://developer-global.pico-interactive.com/document/native/openxr-sdk-controller/)).

---

## 8. Riesgos y mitigaciones

| Riesgo | Probabilidad | Impacto | Mitigación |
|---|---|---|---|
| El scope de persistencia que soporta PICO no es `LOCAL_ANCHORS` (solo `SYSTEM_MANAGED`, read-only) | Media | Alto (no se puede guardar) | Verificar en dispositivo con `is_persistence_scope_supported()`; si no, implementar `XR_BD_spatial_anchor` en la GDExtension propia. |
| `XR_EXT_spatial_anchor` no funciona en la versión de PICO OS del dispositivo | Baja/media | Alto | Test temprano; fallback a anclas de sesión + re-colocación. |
| Falta `SPATIAL_DATA` en un export hecho desde el editor | Media | Alto | Checklist de manifest; test de instalación limpia. |
| UUID no aparece porque el ancla no relocalizó | Alta | Medio | Timeout + UX de recuperación; no bloquear el arranque. |
| Anclas de otra habitación aparecen lejos | Alta | Medio | Filtrar por distancia; agrupar por `space_id`; no restaurar a ciegas. |
| Muebles movidos: contenido flotando | Alta | Medio | Flujo “re-anclar”; no prometer magia. |
| Jitter por frame time | Media | Alto | Presupuesto de frame; space warp; evitar filtros sobre anclas. |
| API experimental de Godot cambia | Media | Medio | Aislar en `SpatialAnchorManager`; no dispersar llamadas. |
| Oclusión con agujeros/artefactos | Alta | Bajo/medio | Margen, no apoyar seguridad en mesh; comunicar límites. |
| Performance (mesh + anclas + YOLO) | Media | Alto | LOD, bajar frecuencia de queries, apagar mesh si no se usa. |
| Privacidad (mesh/anclas del hogar) | Media | Alto | Guardar local; no subir sin consentimiento; borrado claro. |
| Anclas compartidas dependen de nube/login | Media | Medio | No incluirlas en el MVP; documentar requisito 5.15.0+ y cuenta PICO. |

---

## 9. Plan de validación en dispositivo (mínimo)

| # | Test | Criterio de aceptación |
|---|---|---|
| 1 | Crear ancla, persistir, matar app, relanzar en el mismo lugar | Contenido reaparece a < 2 cm de la pose original. |
| 2 | Reiniciar headset y repetir | Idem; UUID estable. |
| 3 | Alejarse 6 m y volver | El ancla se recupera al acercarse/mirar; no aparece en el origen. |
| 4 | Ir a otra habitación | No se renderiza contenido lejos; UI “no encontrado/otra habitación”. |
| 5 | Mover la mesa 30 cm | El contenido queda donde estaba; flujo “re-anclar” funciona y borra el UUID viejo. |
| 6 | Denegar `SPATIAL_DATA` | La app detecta falta de permiso y muestra fallback, sin crashear. |
| 7 | 20 anclas + mesh medium + YOLO | Sin picos > 13.9 ms a 72 Hz; sin jitter visible en reposo. |
| 8 | Recenter con space warp activo | `skip_space_warp_frame()`; sin artefactos. |
| 9 | Oclusión: panel detrás de pared | El panel no se ve; sin halos negros. |
| 10 | Usuario camina hacia un panel anclado | MR/Spatial safety revela el entorno; no hay interpenetración con la pared. |

---

## 10. Preguntas abiertas (no verificadas)

1. ¿PICO OS soporta `PERSISTENCE_SCOPE_LOCAL_ANCHORS` para `XR_EXT_spatial_persistence`, o solo `SYSTEM_MANAGED`? Godot imprime los scopes al inicializar; hay que leer el log en dispositivo.
2. ¿El camino Khronos requiere algún meta-data/capability extra en el manifest, además de `SPATIAL_DATA`? La doc de PICO que leí es de Unity/PXR; no encontré la equivalente nativa para `XR_EXT_spatial_anchor`.
3. ¿Cuál es el máximo de anclas persistentes en PICO? PICO no lo documenta en las páginas leídas; Meta declara que no hay máximo ([Meta](https://developers.meta.com/vr/documentation/unity/unity-spatial-anchors-best-practices)). No asumir.
4. ¿Las anclas sobreviven cambio de cuenta PICO, reinstalación o “clear data”? El scope local es “mismo dispositivo, mismo usuario, misma app”; el resto no está documentado.
5. ¿`plane_label` llega con valor en PICO? La extensión `XR_EXT_spatial_plane_semantic_label` no figura en el inventario; probablemente vacío.
6. ¿Application Space Warp y `XR_EXT_frame_synthesis` funcionan bien con el renderer mobile de Godot en PICO? El plugin documenta Pico, pero no hay test en este repo.
7. ¿Hay un “room id” estable en PICO OS 6 para agrupar anclas? No lo encontré en las APIs leídas.
8. ¿Precisión numérica de relocalización de PICO? No hay cifra oficial en las páginas leídas; medir en dispositivo.

---

## 11. Fuentes

### Especificación y registro OpenXR

1. `XR_EXT_spatial_anchor` — https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_anchor.html
2. `XR_EXT_spatial_entity` — https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_entity.html
3. `XR_EXT_spatial_persistence` — https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_persistence.html
4. `XR_EXT_spatial_persistence_operations` — https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_persistence_operations.html
5. `XR_BD_spatial_anchor` — https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_spatial_anchor.html
6. `XR_BD_spatial_anchor_sharing` — https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_spatial_anchor_sharing.html
7. `XR_EXT_spatial_plane_tracking` — https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_spatial_plane_tracking.html
8. `XR_EXT_frame_synthesis` — https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_EXT_frame_synthesis.html
9. Texto normativo de persistencia (fuente `.adoc`) — https://raw.githubusercontent.com/KhronosGroup/OpenXR-Docs/main/specification/sources/chapters/extensions/ext/ext_spatial_persistence.adoc
10. Texto normativo de anclas (fuente `.adoc`) — https://raw.githubusercontent.com/KhronosGroup/OpenXR-Docs/main/specification/sources/chapters/extensions/ext/ext_spatial_anchor.adoc
11. Texto normativo de anclas PICO (fuente `.adoc`) — https://raw.githubusercontent.com/KhronosGroup/OpenXR-Docs/main/specification/sources/chapters/extensions/bd/bd_spatial_anchor.adoc
12. Permiso `SPATIAL_DATA` — https://raw.githubusercontent.com/KhronosGroup/OpenXR-Docs/main/specification/config/bd_spatial_data_perm.adoc
13. Registro de extensiones (`xr.xml`) — https://github.com/KhronosGroup/OpenXR-Docs/blob/main/specification/registry/xr.xml
14. Capítulo de rendering (predicted display time, reproyección) — https://github.com/KhronosGroup/OpenXR-Docs/blob/main/specification/sources/chapters/rendering.adoc
15. Inventario de conformidad PICO 4 Ultra — https://raw.githubusercontent.com/KhronosGroup/OpenXR-Inventory/main/runtimes/bytedance_pico_4_ultra.json
16. Blog Khronos de spatial entities (implementación temprana de PICO) — https://www.khronos.org/blog/openxr-spatial-entities-extensions-released-for-developer-feedback

### Godot 4.7.2

17. Tutorial “OpenXR spatial entities” — https://docs.godotengine.org/en/4.7/tutorials/xr/openxr_spatial_entities.html
18. `OpenXRSpatialAnchorCapability` — https://docs.godotengine.org/en/4.7/classes/class_openxrspatialanchorcapability.html
19. `OpenXRAnchorTracker` — https://docs.godotengine.org/en/4.7/classes/class_openxranchortracker.html
20. `OpenXRSpatialEntityTracker` — https://docs.godotengine.org/en/4.7/classes/class_openxrspatialentitytracker.html
21. `OpenXRPlaneTracker` — https://docs.godotengine.org/en/4.7/classes/class_openxrplanetracker.html
22. `XRAnchor3D` — https://docs.godotengine.org/en/4.7/classes/class_xranchor3d.html
23. `XRInterface.get_play_area()` — https://docs.godotengine.org/en/4.7/classes/class_xrinterface.html
24. Código de `OpenXRSpatialAnchorCapability` (4.7.2) — https://raw.githubusercontent.com/godotengine/godot/4.7.2-stable/modules/openxr/extensions/spatial_entities/openxr_spatial_anchor.cpp
25. Demo de referencia de spatial entities — https://github.com/BastiaanOlij/spatial-entities-demo
26. Vendors 5.2.0, Space Warp (Meta y Pico) — https://github.com/GodotVR/godot_openxr_vendors/blob/5.2.0-stable/docs/manual/meta/application_space_warp.rst
27. Vendors 5.2.0, `OpenXRFbSpatialAnchorManager` (Meta) — https://github.com/GodotVR/godot_openxr_vendors/blob/5.2.0-stable/doc_classes/OpenXRFbSpatialAnchorManager.xml

### PICO

28. Spatial Anchor (OpenXR) — https://developer-global.pico-interactive.com/document/unity-openxr/spatial-anchor
29. Shared Spatial Anchor — https://developer-global.pico-interactive.com/document/unity/shared-spatial-anchors/
30. Spatial Mesh — https://developer-global.pico-interactive.com/document/unity/spatial-mesh/
31. Scene Capture — https://developer-global.pico-interactive.com/document/unity/scene-capture/
32. MR Safeguard — https://developer-global.pico-interactive.com/document/unity-openxr/mr-safeguard
33. Modos de seguridad (Spatial/MR/VR) — https://developer-global.pico-interactive.com/document/spatial-design/security-protection
34. PICO Design Guidelines (FOV y confort) — https://developer-global.pico-interactive.com/document/spatial-design/pico-design-guidelines/
35. Boundary nativo (`XR_PICO_virtual_boundary`) — https://developer-global.pico-interactive.com/document/native/openxr-sdk-controller/
36. Sense Pack overview (64-bit) — https://developer-global.pico-interactive.com/document/unity/sense-pack-overview

### Otros (contexto de UX/estabilidad)

37. Meta Spatial Anchors Best Practices (drift vs distancia, ancla no encontrada, multi-habitación) — https://developers.meta.com/vr/documentation/unity/unity-spatial-anchors-best-practices
38. One Euro Filter (filtrado de input, no de anclas) — https://gery.casiez.net/1euro/

---

## 12. Conclusión operativa

Para este proyecto, el orden de implementación de menor riesgo es:

1. **Activar** las cuatro flags de `spatial_entity` y verificar en dispositivo que `is_spatial_anchor_supported()` y `is_spatial_persistence_supported()` devuelven `true`.
2. **Implementar `SpatialAnchorManager`** con `XRAnchor3D`, guardado de UUID en `user://spatial_anchors.json`, timeout de restauración y estados de tracking.
3. **Conectar la colocación** al mesh/planos existentes (raycast + snap + fantasma + confirmación).
4. **Agregar la UX de recuperación** (missing/otra habitación/re-anclar) antes de agregar más features.
5. **Medir** jitter, frame time y tasa de relocalización en el dispositivo; recién después evaluar space warp/frame synthesis y anclas compartidas.

Las anclas no “pegan” contenido por sí solas: lo que hace que se sienta estable es **colgar el contenido de un ancla, no filtrar su pose, mantenerlo cerca y tener un plan claro para cuando el runtime no la encuentra**.
