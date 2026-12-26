# Godot Spatial Workspace (Native XR)

App nativa Godot 4.7.2 (OpenXR 1.1.54) para **PICO 4 Ultra** con soporte de presets para Meta Quest, Apple Vision Pro y escritorio. Sigue el modelo de **Windows / Volumes / Spaces**.

## Arranque

- Se abre en **Shared Space** mostrando solo el **Volume “Voz”** (orbe) y el **Volume “Menú”** (lanzador 3D).
- El Menú agrupa apps en Productividad, IA espacial y Sistema; las apps abiertas se resaltan y se pueden enfocar, mover y cerrar.
- **Mostrar escritorio** oculta todo menos orbe y menú.
- **Escanear** inicia el escaneo rápido de la habitación (gestionado por `SpatialSpaceController`).
- **Espacio completo** alterna entre Shared Space (MR passthrough) y Full Space (inmersivo).

## Controles

**Manos (principal)**
- Señalar (índice extendido, resto cerrado) ~50 ms → aparece el puntero.
- Pinch pulgar-índice → click.
- Agarrar desde la barra inferior → mover/rotar; dos manos → escalar/rotar.
- Palma arriba → menú de palma; microgestos pulgar-índice → scroll/tap.

**Controles PICO**
- Trigger: click · Grip: mover · A/X: voz · B/Y/Menú: menús · click de stick: recentrar · stick al mover: profundidad.

## Arquitectura

- `scripts/xr/xr_manager.gd`: runtime XR, entrada de manos/controles, puntero armado, passthrough.
- `scripts/workspace/app_registry.gd`: catálogo de apps (Window / Volume / Space action).
- `scripts/workspace/launcher_volume.gd`: Menú como Volume 3D interactivo (tiles con colliders).
- `scripts/workspace/space_controller.gd`: fachada del Space (Shared/Full, escaneo, superficies, anclas).
- `scripts/workspace/workspace.gd`: coordinador del escritorio espacial.
- `scripts/ui/spatial_panel_3d.gd` (Window) y `scripts/ui/spatial_volume_3d.gd` (Volume): bases con barra, orbe de cierre, snap y manipulación.

## Exportación

- Presets en `export_presets.cfg`: `PICO 4 Ultra`, `Meta Quest`, `Apple Vision Pro`, `Windows/macOS/Linux Desktop`.
- Build local PICO: `build_and_install_pico.ps1` (verificación, Gradle, zipalign, firma debug, ADB install/launch).
- CI: `.github/workflows/build-xr.yml` compila GDExtension + artefactos PICO/Quest/visionOS.
