# Investigación: Apple Vision Pro → Godot 4 + OpenXR (PICO 4 Ultra)

## Resumen
- Se investigó el modelo conceptual de Apple Vision Pro (Windows → Volumes → Spaces) y se mapeó a componentes nativos de Godot 4 + OpenXR para PICO 4 Ultra.
- Godot 4 usa `SubViewport` + `QuadMesh` para emular "ventanas" espaciales 2D en el espacio 3D, y `XRInterface` para controlar el modo de espacio (Shared Space via passthrough, Full Space via VR sky).
- La entrada por mirada + pellizco se mapea a controladores OpenXR: `grip` para manipulación espacial 3D (mover/rotar/escala) y `trigger` para interacción 2D dentro de `SubViewport`.

## Modelo conceptual

### Apple Vision Pro
1. **Windows**: Apps 2D que flotan en el espacio real (ej: Safari, Notas)
2. **Volumes**: Objetos 3D interactivos en el espacio (ej: modelos 3D, juegos)
3. **Spaces**: Contexto de interacción:
   - **Shared Space**: Espacio compartido con el mundo real (passthrough AR)
   - **Full Space**: Experiencia inmersiva VR (sin vista del mundo real)
4. **Entrada**: Mirada + Pellizco (manos sin controladores)
5. **Audio**: Audio espacial basado en posición

### Godot 4 + OpenXR
1. **SubViewport + QuadMesh**: Emula "Windows" 2D en el espacio 3D:
   - `SubViewport`: Renderiza la UI 2D (botones, texto, scroll)
   - `QuadMesh`: Superficie 3D donde se proyecta el `SubViewport`
   - `MeshInstance3D`: Coloca el `QuadMesh` en el espacio 3D con posición/rotación/escala
2. **Node3D + MeshInstance3D**: Equivalente a "Volumes" (objetos 3D interactivos)
3. **XROrigin3D + XRInterface**: Controla el "Space":
   - **Shared Space**: `XRInterface` con passthrough AR habilitado
   - **Full Space**: `WorldEnvironment` con Sky (VR inmersivo)
4. **XRController3D + Raycast3D**: Equivalente a mirada + pellizco:
   - `grip`: Agarre/manipulación espacial 3D (como pellizco medio)
   - `trigger`: Selección/interacción 2D (como pellizco índice)
   - `Raycast3D`: Detecta intersecciones con objetos 3D y superficies de `SubViewport`
5. **AudioStreamPlayer3D**: Audio espacial posicionado en el espacio 3D

## Tabla: Concepto → Godot

| Concepto Apple Vision Pro | Equivalente Godot 4 | Descripción |
|---------------------------|----------------------|-------------|
| Windows (2D apps en espacio) | `SubViewport` + `QuadMesh` + `MeshInstance3D` | UI 2D renderizada en una superficie 3D flotante |
| Volumes (objetos 3D) | `Node3D` + `MeshInstance3D` | Objetos 3D interactivos en el espacio |
| Shared Space (passthrough AR) | `XRInterface` + Passthrough (OpenXR) | Vista del mundo real con apps superpuestas |
| Full Space (VR inmersivo) | `WorldEnvironment` + `Sky` | Entorno VR completo sin vista del mundo real |
| Mirada + Pellizco | `XRController3D` (grip/trigger) + `Raycast3D` | Entrada por controladores con raycast para detección |
| ARKit Custom Gestures | `XRController3D` input mapping + GDScript | Implementación de gestos vía código GDScript |
| Spatial Audio | `AudioStreamPlayer3D` | Audio posicionado en el espacio 3D |
| Spaces (cambio de contexto) | `XRInterface` initialization + scene switching | Cambio entre modos AR/VR y escenas |

## 5 Reglas de diseño para Godot + PICO 4 Ultra

1. **Usa `SubViewport` + `QuadMesh` para ventanas 2D espaciales**:
   - Crea `SubViewportContainer` con `SubViewport` para la UI 2D
   - Usa `ViewportTexture` para proyectar el `SubViewport` en un `QuadMesh`
   - Coloca el `MeshInstance3D` con el `QuadMesh` en el espacio 3D

2. **Controla el espacio con `XRInterface`**:
   - **Shared Space**: Habilita passthrough AR via `XRInterface`
   - **Full Space**: Desactiva passthrough y usa `WorldEnvironment` con Sky

3. **Separa `grip` (manipulación 3D) de `trigger` (interacción 2D)**:
   - **Grip**: Mover/rotar/escala objetos 3D y ventanas (`SpatialPanel3D`)
   - **Trigger**: Clics y selección dentro de `SubViewport` (via `spatial_viewport_bridge`)

4. **Usa `AudioStreamPlayer3D` para audio espacial**:
   - Posiciona el `AudioStreamPlayer3D` en el espacio 3D (no `AudioStreamPlayer` 2D)
   - Configura `unit_size` y `max_distance` para realismo

5. **Usa `XROrigin3D` como punto de referencia**:
   - `XROrigin3D`: Centro del espacio de juego 6DoF
   - `XRCamera3D`: Hijo de `XROrigin3D`, controlado por el tracking del visor
   - `XRController3D`: Hijos de `XROrigin3D`, controlados por tracking de manos/controladores

## Fuentes
1. **GitHub Repo (Apple Vision Pro concepts)**: https://github.com/imclab/Apple-Vision-PRO-AR-VR-XR-AI
2. **Godot XR Docs**: https://docs.godotengine.org/en/stable/tutorials/xr/setting_up_xr.html
3. **Local Godot Project**: `C:\Users\lucas\spatial-workspace\godot-spatial-workspace\`
   - `project.godot`: Configuración OpenXR y hand tracking
   - `xr_manager.gd`: Detección de runtime (OpenXR/RealityKit) y passthrough
   - `spatial_viewport_bridge.gd`: Raycast 3D → eventos 2D en `SubViewport`
   - `spatial_audio.gd`: Síntesis procedural de audio espacial
   - `spatial_panel_3d.gd`: Manipulación bimanual (grip para mover/rotar/escala)