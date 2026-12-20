# Spatial Workspace XR — escritorio espacial para PICO 4 Ultra

Aplicación nativa en **Godot 4.7.2 + OpenXR** (PICO 4 Ultra; presets para Meta Quest, Apple Vision Pro y escritorio) que organiza la experiencia con el modelo de **visionOS**:

- **Windows (Ventanas):** superficies 2D flotantes (Ajustes, Ayuda, Web/Preview, Notas, Voz, Sensores, Agentes, Código).
- **Volumes (Volúmenes):** objetos 3D acotados e interactivos (Orbe de voz, Menú/Lanzador, Artículos, Ideas, Mapa 3D, modelos 3D).
- **Spaces (Espacios):** el entorno · **Shared Space** (MR con passthrough) o **Full Space** (inmersivo) + escaneo de la habitación, superficies y anclas.

Al entrar solo se ve el **orbe de voz** y el **volumen Menú**; desde ahí se abren ventanas y volúmenes. Todo se puede mover, escalar y cerrar con barra inferior + orbe de cierre.

## Estructura

```
godot-spatial-workspace/     App nativa Godot (producto principal)
  scripts/xr/                Runtime XR, manos, puntero, malla espacial, settings
  scripts/workspace/         Workspace, AppRegistry, LauncherVolume, SpaceController,
                             ventanas/volúmenes, notas, carrusel, grafo, orbe
  scripts/ui/                Base de paneles/volúmenes, renderers spatial-ui, web/PDF, mapa
  scripts/ai/                GPT Live, modelos, orquestador, MCP
  scripts/spatial_ai/        Tracker 3D, cliente nube/LAN, layout, simulador demo
  addons/                    GDExtension PICO (spatial sensing, cámara, SecureMR, body),
                             Godot OpenXR Vendors y bridge Android (WebView/PDF/video)
tools/                       Sidecars: spatial-ai-sidecar, openscad-sidecar, model-bench,
                             map-anything-camera
docs/                        Arquitectura, assessment y plan de simplificación
reports/                     Investigación (interaction/, etc.)
```

## Correr y verificar

```powershell
# Smoke test headless
& 'D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe' --headless --xr-mode off `
  --path godot-spatial-workspace --script res://scenes/dev/demo_smoke_test.gd

# Verificación estática + contratos + sidecar
python -B scripts\verify_demo_features.py

# Compilar e instalar APK en PICO 4 Ultra (ADB)
.\godot-spatial-workspace\build_and_install_pico.ps1
# Solo compilar:
.\godot-spatial-workspace\build_and_install_pico.ps1 -BuildOnly
```

## Documentación

- [Arquitectura](docs/ARCHITECTURE.md)
- [Modelo Windows · Volumes · Spaces](docs/MODELO-VENTANAS-VOLUMENES-ESPACIOS.md)
- [Assessment del proyecto](docs/ASSESSMENT-PROYECTO-2026-12.md)
- [Plan de simplificación](docs/PLAN-SIMPLIFICACION-2026-12.md)

## App web legada

La antigua app WebXR/React (`src/`, `package.json`, Vite) se archivó en la rama **`deprecated/webxr`**; ya no forma parte del build ni de la verificación principal.
Baseline estable previo a la simplificación: tag **`v0.9-mr-baseline`**.
