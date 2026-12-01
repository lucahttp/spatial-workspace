# Meta MCP (`metavr`) — verificación y uso

> Verificado 2026-12-01. Lo confirmado directamente en esta sesión: el paquete existe en npm (`metavr` y `@meta-quest/metavr`, **1.10.0**). Los detalles de herramientas/lanzamiento provienen de la investigación del subagente y de las URLs citadas; no se ejecutó el binario todavía.

## Qué es

Meta publicó un servidor MCP integrado en **Meta VR CLI (`metavr`)**, sucesor de *Horizon Debug Bridge (`hzdb`)`, con el repo de skills oficial [`meta-quest/agentic-tools`](https://github.com/meta-quest/agentic-tools). Es un **MCP de Horizon OS / Quest**, local (`stdio`), no remoto.

- Paquetes: `metavr` / `@meta-quest/metavr` (v1.10.0, binario nativo + wrapper npm).
- Transporte: **solo `stdio`**.
- Runtime: binario sin dependencias (`win32-x64`, `darwin-*`, `linux-x64`) o vía `npx` (Node >= 16).

## Qué expone (40+ herramientas)

- **Docs**: búsqueda/lectura de `developers.meta.com/horizon/documentation/` (ampliable con `--enable-full-docs`).
- **Dispositivo (ADB/Quest)**: `device`, `app` (instalar/lanzar/parar), `log` (logcat), `files` (ls/push/pull/rm), `shell`, `input`, `ui`, `window`, `capture`.
- **Perf/simulación**: `perf` (Perfetto), `ssim` (SpatialSim), `xrsim` (Meta XR Simulator), `tapedeck`, `vrc-local`.
- **Plataforma**: `asset` (modelos 3D), `store` (Horizon Store).
- **Skills**: `hz-spatial-sdk`, `hz-api-upgrade`, `hz-unity-sdk-upgrade`, `hz-iwsdk-webxr`, etc.

## Instalación / configuración en OpenCode

Opción sin instalación (recomendada para probar):

```json
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "metavr": {
      "type": "local",
      "command": ["npx", "-y", "metavr", "mcp", "server", "--no-telemetry"],
      "enabled": true
    }
  }
}
```

Con binario nativo instalado, cambiar `command` a `["metavr", "mcp", "server", "--no-telemetry"]` para menor latencia.

> Estado: **no activado**. Requiere confirmación antes de habilitarlo (ver riesgos).

## Riesgos

- **Acceso local potente**: expone `shell`, `adb`, gestión de archivos e instalación de APKs sobre visores conectados. Aprobar/limitar acciones destructivas.
- **Licencia**: las skills son Apache-2.0, pero el CLI/MCP (`@meta-quest/metavr`) es **binario propietario** bajo la Meta Platform Technologies SDK License (no OSI).
- **Telemetría**: activa por defecto; usar `--no-telemetry` y `metavr telemetry disable`.
- **Madurez**: ecosistema reciente (2026), cambios frecuentes; fijar versión.
- **Alcance**: útil para Quest/Horizon OS; no sustituye la validación de PICO/Vision Pro.

## Recomendación

Úsalo con `--no-telemetry` y aprobaciones estrictas si se trabaja con Quest/Horizon OS. Para este proyecto (WebXR, sin dispositivo Quest conectado ahora mismo) el valor inmediato es la **búsqueda de documentación oficial**; las herramientas `shell`/`adb` pueden esperar.

## Fuentes

- https://github.com/meta-quest/agentic-tools
- https://github.com/meta-quest/agentic-tools/blob/main/docs/metavr-cli.md
- https://www.npmjs.com/package/@meta-quest/metavr
- https://developers.meta.com/horizon/
