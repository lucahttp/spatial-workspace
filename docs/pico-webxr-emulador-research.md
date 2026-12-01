# PICO XR para WebXR — soporte y emulador local

> Investigación web + hallazgos locales. Fuentes primarias: `developer.picoxr.com`.
> Nota: parte del contenido proviene de un subagente de investigación; lo marcado como **no verificado** no debe tomarse como certeza.

## Resumen ejecutivo

- **Paridad WebXR sólida en PICO 4 Ultra (Chromium 125+ / PICO OS 6)**: `immersive-vr`, `immersive-ar` (video passthrough), hand tracking, WebXR Layers, Hit Test, Plane Detection y Anchors. **WebGPU no funciona dentro de sesiones WebXR activas** → usar WebGL2.
- **Diseño espacial alineado con PICO OS 5/6**: zona de confort `±33.5°` H / `±20°` V, jerarquía por profundidad, esquinas redondeadas y vidrio legible sobre passthrough. OS 6 añade *Shared Space* vs *Full Space*.
- **El emulador sirve para UI web**, pero **no está verificado** que simule `immersive-ar` completo (passthrough/planos/anclas) igual que un PICO 4 Ultra físico; validar MR en hardware.

## Soporte WebXR

| Feature | Soporte PICO | Notas |
|---|---|---|
| `immersive-vr` | Sí | PICO Browser / Web Runtime (Chromium 125+). |
| `immersive-ar` / passthrough | Sí | Módulo WebXR AR; passthrough color en PICO 4 Ultra. |
| Hand tracking | Sí | WebXR Hand Input; perfiles PICO 4 / 4 Ultra / Neo3. |
| WebXR Layers | Sí | Capas de compositor para texto/UI nítidos; evitar exceso de capas. |
| Anchors | Sí | Anclaje a poses del mundo físico. |
| Plane Detection / Hit Test | Sí | Superficies y colocación por raycast. |
| Foveation (`fixedFoveation`) | **No verificado** | No figura explícito en la matriz; detectar en runtime (`'fixedFoveation' in layer`). |
| WebGPU en WebXR | No | WebGPU solo en 2D dentro de PICO; en sesión XR usar WebGL2. |

Fuentes: `https://developer.picoxr.com/document/web/webxr/`, `https://developer.picoxr.com/document/web/webxr-performance/`.

## Emulador PICO en esta máquina

Instalación detectada (no es el paquete de Android Studio, es el standalone "sparrow"):

- Launcher: `D:\downs\ABDM\Compressed\picoemu\start-emulator.bat`
- Emulador: `D:\downs\ABDM\Compressed\picoemu\picoemulator\emulator.exe`
- AVD: `Pico_34` (Android 34), en `...\picoAvdConfig\avd`
- Comando que ejecuta el `.bat`: `emulator.exe -avd Pico_34 -gpu angle_indirect -allow-host-audio -writable-system`
- `adb`: `D:\downs\ABDM\Compressed\picoemu\platform-tools\adb.exe`

Probar la app web dentro del emulador:

1. `npm run dev -- --host` (Vite escucha en toda la red).
2. En el navegador del emulador abrir `http://10.0.2.2:5173/` (`10.0.2.2` = `localhost` del PC; evita exigir HTTPS en dev).
3. En PICO físico: `adb reverse tcp:5173 tcp:5173`, o HTTPS local, o *Developer Mode* (HTTP) en OS 6.

> El `.zip` de `Downloads` (`sparrow_rls_oversea_K_pico_emulator_win64_20250924.zip`) parece una descarga parcial/incompleta (8.9 MB y directorio ZIP inválido). No es necesario: la instalación completa está en `D:\downs\ABDM\Compressed\picoemu`.

## Aplicación al proyecto

- Solicitar `immersive-ar` con `optionalFeatures: ['hand-tracking','layers','hit-test','plane-detection','anchors']` y degradar a `immersive-vr` (compatibilidad cruzada con Vision Pro/Quest).
- Mantener paneles dentro de `±33.5°`/`±20°`, vidrio de alto contraste en passthrough y soporte dual manos + controladores.
- En `createXRStore`, activar `layers` (texto nítido) y foveación media solo tras verificar soporte en dispositivo.
