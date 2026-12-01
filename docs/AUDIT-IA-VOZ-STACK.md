# Auditoría IA / Voz / Agente — PICO OS Spatial Workspace XR

> Revisión estática, sin ejecutar el runtime.

## Resumen ejecutivo

- **No es "GPT Live":** no hay sesión realtime ni streaming; `wsEndpoint` se guarda y nunca se usa, y la delegación a wZed es *keyword matching*, no function-calling (los `WZED_TOOLS` nunca llegan a Azure).
- **La clave es un secreto público:** `VITE_AZURE_AI_KEY` se compila en el bundle JS y además se guarda en `localStorage` en claro, contradiciendo el comentario del propio archivo.
- **Audio con fugas y riesgo móvil:** `useMicLevel` nunca detiene las pistas del micrófono; el `AudioContext` nunca se reanuda, y toda la inferencia ONNX corre en el hilo principal dentro de `onaudioprocess`.

## Diagrama de secuencia

```
[Mic] → getUserMedia → AudioBatcher (ScriptProcessor 4096, main thread)
  → remuestreo 48k→16k → buffer 1.08 s → cada 0.12 s HeyBuddy.process()
      1 MelSpectrogram ONNX → [1,T,76,32]
      2 SpeechEmbedding ONNX → [n,96] (buffer 16 frames)
      3 SileroVAD(lastBatch 1920) → isSpeaking
      4 WakeWord ONNX x2 → prob ≥ 0.5 → onDetected
  → startCommandMode() → SpeechRecognition es-ES → silencio 1.8 s / isFinal
  → submitCommand() → azureFoundryVoice.handleVoiceCommand()
      ├─ POST /models/chat/completions (api-key, timeout 8 s)
      │    ├─ regex isCodingTask → delegateToWzedSubagent()
      │    │    ├─ undock/dock · vfs.writeFile → snapshot localStorage
      │    │    └─ spatialRuntime.runFile → AsyncFunction → Preview HTML
      │    └─ speak() = speechSynthesis es-ES
      └─ fallback local (sin clave / error / sin WASM)
```

## Componente → rol → riesgo

| Componente (ruta:línea) | Rol | Riesgo |
|---|---|---|
| [azureFoundryVoice.ts:70](/C:/Users/lucas/spatial-workspace/src/services/azureFoundryVoice.ts:70) | Config `VITE_*` | **Crítico**: clave en el bundle |
| [azureFoundryVoice.ts:39](/C:/Users/lucas/spatial-workspace/src/services/azureFoundryVoice.ts:39) | Persistencia | Clave en `localStorage`; hash en historial |
| [azureFoundryVoice.ts:315](/C:/Users/lucas/spatial-workspace/src/services/azureFoundryVoice.ts:315) | Timeout 8 s | `clearTimeout` solo en éxito; sin retry |
| [azureFoundryVoice.ts:345](/C:/Users/lucas/spatial-workspace/src/services/azureFoundryVoice.ts:345) | `isCodingTask` | Regex frágil; subagente por texto, no por tool-call |
| [wakeWordService.ts:85](/C:/Users/lucas/spatial-workspace/src/services/wakeWordService.ts:85) | HeyBuddy al importar | Descarga 5 ONNX al arranque |
| [wakeWordService.ts:131](/C:/Users/lucas/spatial-workspace/src/services/wakeWordService.ts:131) | SpeechRecognition | Dos consumidores del micro a la vez |
| [wakeWordService.ts:174](/C:/Users/lucas/spatial-workspace/src/services/wakeWordService.ts:174) | Reinicio `onend` | Loop infinito si corta por silencio |
| [HeyBuddy.ts:141](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/HeyBuddy.ts:141) | `.test()` en constructor | 5 inferencias al cargar |
| [HeyBuddy.ts:338](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/HeyBuddy.ts:338) | Inferencia | Hilo principal, sin Web Worker |
| [HeyBuddy.ts:392](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/HeyBuddy.ts:392) | Fallback RMS | Sin WASM no hay wake-word |
| [AudioBatcher.ts:91](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/AudioBatcher.ts:91) | `new AudioContext()` | Nunca `resume()`: suspendido en iOS |
| [AudioBatcher.ts:102](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/AudioBatcher.ts:102) | `onaudioprocess` | Inferencia en el callback → glitch |
| [AudioBatcher.ts:120](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/AudioBatcher.ts:120) | Conecta a `destination` | Devuelve el micro al altavoz |
| [onnx.ts:12](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/onnx.ts:12) | Detección CSP | `wasmPaths` no configurado → CDN |
| [base.ts:37](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/models/base.ts:37) | Carga en constructor | Fallo silencioso; espera 500 ms |
| [vad.ts:83](/C:/Users/lucas/spatial-workspace/src/services/heybuddy/models/vad.ts:83) | VAD Silero | 1920 muestras/frame; v5 espera 512 |
| [useMicLevel.ts:20](/C:/Users/lucas/spatial-workspace/src/hooks/useMicLevel.ts:20) | Nivel de micro | **Fuga**: sin `track.stop()` |
| [useHeyBuddy.ts:151](/C:/Users/lucas/spatial-workspace/src/hooks/useHeyBuddy.ts:151) | Hook React | `deps:[options]` → recarga por render |
| [spatialRuntime.ts:96](/C:/Users/lucas/spatial-workspace/src/services/spatialRuntime.ts:96) | `AsyncFunction` | Acceso a `localStorage` |
| [spatialRuntime.ts:165](/C:/Users/lucas/spatial-workspace/src/services/spatialRuntime.ts:165) | `execCommand` | `eval` libre sin sandbox |
| [vfs.ts:117](/C:/Users/lucas/spatial-workspace/src/services/vfs.ts:117) | Snapshot | Escritura síncrona, sin cuota |
| [aiCodingBridge.ts:63](/C:/Users/lucas/spatial-workspace/src/services/aiCodingBridge.ts:63) | Puente de tools | `write_file` sin normalizar rutas |
| [SpatialCodeStudio.tsx:201](/C:/Users/lucas/spatial-workspace/src/components/SpatialCodeStudio.tsx:201) | "Request Sender" | HTTP simulada: la UI miente |

## Riesgos de seguridad y errores

1. **Secreto en el bundle:** cualquiera que abra el sitio extrae `VITE_AZURE_AI_KEY` del JS y factura la cuenta. Un `VITE_*` nunca debe llevar credenciales.
2. **Clave en `localStorage`:** legible por XSS, persiste entre sesiones; `#key=` queda en historial y capturas.
3. **Ejecución sin sandbox:** lo que escribe el subagente corre con `AsyncFunction` en el origen de la app → exfiltración trivial de la clave.
4. **Fuga de micrófono:** `useMicLevel` no detiene las pistas; indicador de grabación permanente y tresquisitionadores del micro.
5. **Degradación invisible:** si ONNX no carga, la UI sigue mostrando "⚡ Foundry Conectado"; `isConfigured()` solo valida Foundry. El fallback RMS y el `window.prompt` no avisan.
6. **Timeout huérfano:** si el `fetch` falla antes de 8 s, el temporizador del `AbortController` no se limpia.

## 5 mejoras priorizadas

1. **P0 — Sacar la clave del bundle.** Eliminar `VITE_AZURE_AI_KEY`/`VITE_AZURE_FOUNDRY_ENDPOINT`; migrar a proxy server-side o Entra ID con PKCE. Rotar la clave expuesta y guardarla solo en memoria/`sessionStorage`.
2. **P0 — Sandbox del runtime.** Ejecutar el código del VFS en `iframe` con `sandbox="allow-scripts"` (sin `allow-same-origin`) y `postMessage` acotado; normalizar rutas en `write_file` contra `/project/`.
3. **P1 — Corregir audio y ONNX en worker.** `track.stop()` + `ctx.close()` en el cleanup de `useMicLevel`; `ctx.resume()` tras gesto de usuario; mover la inferencia a **Web Worker** con `ort.env.wasm.numThreads` y `wasmPaths` locales; sustituir `ScriptProcessorNode` por `AudioWorklet`.
4. **P1 — Capa de agente real.** Enviar `WZED_TOOLS` como function-calling a Azure, usar `wsEndpoint` para la sesión realtime con streaming, reemplazar los regex por llamadas estructuradas, y mostrar un indicador visible de degradación (ONNX ausente, sin permisos, sin credenciales).
5. **P2 — Robustez y observabilidad.** `clearTimeout` en `finally` con retry/backoff; watchdog de timeout para `AsyncFunction` en vez de `eval` libre; debounce del snapshot del VFS con control de cuota; telemetría de latencia wake→respuesta y error por etapa.
