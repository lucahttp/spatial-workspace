# Spatial STT Sidecar — 3-Tier Bilingual ES/EN Speech-to-Text

Utterance-based dictation for Spatial Workspace (PICO 4 Ultra + PC LAN + cloud fallback), with bilingual Spanish/English code-switching support and an OpenAI-compatible `/v1/audio/transcriptions` contract shared by every tier.

```
PICO 4 Ultra (Godot)
  AudioCaptureService  ── 16 kHz mono PCM16 WAV (PTT or tap + VAD auto-stop, anti-silence gate)
        │
        ▼
  SpatialSttClient (scripts/ai/stt_client.gd)
        ├─► Tier 1  on_device : Sherpa-ONNX Parakeet TDT 0.6B v3 (reflection bridge, optional AAR)
        ├─► Tier 2  lan       : POST http://<PC>:8178/v1/audio/transcriptions  (this sidecar)
        │                         ├─► 1. whisper-server.exe Vulkan (RX 6800 XT, WHISPER_CPP_URL)
        │                         ├─► 2. onnx_asr (Parakeet v3 / Cohere Transcribe 2.0 Nano)
        │                         ├─► 3. faster-whisper (large-v3-turbo INT8, Ryzen 9900X AVX-512)
        │                         └─► 4. optional cloud relay (OpenAI / Groq)
        └─► Tier 3  cloud     : direct OpenAI gpt-4o-mini-transcribe → Groq whisper-large-v3-turbo
```

Every tier is optional and fails over automatically. Default `stt_provider_mode` is `auto` (`on_device → lan → cloud`).

---

## 1. Tier 1 — PICO 4 Ultra on-device Parakeet TDT 0.6B v3 (Sherpa-ONNX)

Model directory on the headset:

```
/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/models/parakeet-v3/
  ├── encoder.int8.onnx
  ├── decoder.int8.onnx
  ├── joiner.int8.onnx
  └── tokens.txt
```

Download and push with the helper script:

```powershell
powershell -ExecutionPolicy Bypass -File tools\stt-sidecar\setup_parakeet_pico.ps1
# Optional flags:
#   -LocalArchive <path.tar.bz2>   use an already-downloaded archive
#   -AdbPath <path-to-adb.exe>     explicit adb path
#   -Serial <device-serial>        pick a specific device
#   -SkipPush                      only download/extract locally
#   -SkipDownload                  reuse cached/extracted files
```

**Optional AAR (reflection-only bridge):** `SpatialAndroidSurfaceBridge.kt` exposes

- `isOnDeviceSttAvailable(): Boolean`
- `getOnDeviceSttModelDir(): String`
- `transcribePcm16(pcmBytes: ByteArray, sampleRate: Int): String`

It locates `com.k2fsa.sherpa.onnx.OfflineRecognizer` and its config classes via `Class.forName` / java reflection **only at runtime**. The app compiles and runs when the AAR is absent; `isOnDeviceSttAvailable()` simply returns `false` and `SpatialSttClient` falls back to LAN/cloud. To activate the tier, place a matching `sherpa-onnx-*.aar` (with `com.k2fsa.sherpa.onnx.*` classes, e.g. from k2-fsa/sherpa-onnx releases) in your custom Godot Android build's Gradle libs (for this repo's build script: `godot-spatial-workspace/android/build/libs/`) and rebuild the APK. The recognizer is lazily created once and cached; inference runs on CPU with 2 threads.

---

## 2. Tier 2 — PC LAN sidecar (`tools/stt-sidecar/server.py`)

Zero-dependency Python 3.12 `ThreadingHTTPServer`, default `127.0.0.1:8178`. Requires `STT_LAN_TOKEN` Bearer auth when bound to a non-loopback interface (`STT_ALLOW_UNAUTH_LAN=1` overrides explicitly). `GET /health` and `OPTIONS` stay unauthenticated.

```powershell
# On the PC (LAN-accessible, token required):
$env:STT_LAN_TOKEN = "choose-a-long-random-lan-token"
python -B tools\stt-sidecar\server.py --host 0.0.0.0 --port 8178

# Health check:
curl.exe http://127.0.0.1:8178/health
```

On the headset, either point `stt_lan_url` at the PC's LAN IP (`http://192.168.1.50:8178`), or forward the port over USB:

```powershell
adb reverse tcp:8178 tcp:8178
```

### Endpoints

| Method | Path | Description |
|---|---|---|
| `GET` | `/health` | Service status, configured/available backends, backend order, model ids, auth flag, last backend errors |
| `POST` | `/v1/audio/transcriptions` | OpenAI-compatible multipart (`file=@audio.wav`, optional `model`, `language`, `prompt`, `response_format`, `temperature`). Returns `{"text", "model", "backend", "ok"}` |

Backends are tried in order and the first non-empty transcript wins; failures are recorded and skipped.

### 2a. RX 6800 XT Vulkan `whisper-server` (primary local backend)

1. Download a `whisper.cpp` Windows build with Vulkan (`ggml-vulkan`) support and the model `ggml-large-v3-turbo-q8_0.bin` (huggingface.co/ggerganov/whisper.cpp).
2. Run whisper-server on port **8179** (the sidecar owns 8178):

```powershell
.\whisper-server.exe -m .\models\ggml-large-v3-turbo-q8_0.bin `
  --host 127.0.0.1 --port 8179 `
  --inference-path /v1/audio/transcriptions
```

3. Tell the sidecar where it is:

```powershell
$env:WHISPER_CPP_URL = "http://127.0.0.1:8179"
# Optional: $env:WHISPER_CPP_API_KEY = "bearer-key-if-configured"
python -B tools\stt-sidecar\server.py --host 0.0.0.0 --port 8178
```

The sidecar forwards `prompt` (bilingual biasing), explicit `language`, `response_format`, `temperature` and the WAV file. Language is omitted for `auto` so whisper detects ES/EN per utterance.

### 2b. Ryzen 9 9900X AVX-512 CPU alternatives

Optional Python engines, tried after `whisper-server` and loaded lazily only when installed:

```powershell
# Parakeet v3 ONNX (or Cohere Transcribe 2.0 Nano):
pip install onnx-asr
$env:STT_ONNX_MODEL = "nvidia/parakeet-tdt-0.6b-v3"
# $env:STT_ONNX_MODEL = "CohereLabs/cohere-transcribe-2.0-nano"

# faster-whisper large-v3-turbo INT8 on CPU:
pip install faster-whisper
$env:FASTER_WHISPER_MODEL = "large-v3-turbo"
$env:FASTER_WHISPER_DEVICE = "cpu"
$env:FASTER_WHISPER_COMPUTE_TYPE = "int8"
$env:FASTER_WHISPER_CPU_THREADS = "12"   # physical cores on 9900X
```

### 2c. Optional sidecar cloud relay

If no local engine is running, the sidecar can relay to OpenAI or Groq when keys are present:

```powershell
$env:OPENAI_API_KEY = "sk-..."
$env:GROQ_API_KEY = "gsk_..."
# Optional: $env:STT_CLOUD_PROVIDER = "groq"   # default "auto" = OpenAI first, then Groq
```

---

## 3. Tier 3 — Direct cloud fallback from Godot

`SpatialSttClient` calls the same multipart endpoint directly when on-device and LAN both fail:

| Provider | Endpoint | Default model |
|---|---|---|
| OpenAI | `https://api.openai.com/v1/audio/transcriptions` | `gpt-4o-mini-transcribe` |
| Groq | `https://api.groq.com/openai/v1/audio/transcriptions` | `whisper-large-v3-turbo` |

---

## 4. Godot configuration (`SpatialSttClient`)

`godot-spatial-workspace/scripts/ai/stt_client.gd` reads configuration from, in order of precedence:

1. `SpatialSettingsManager` keys: `stt_provider_mode`, `stt_lan_url`, `stt_model`
2. `user://cloud_ai_config.json` (and the PICO external-files mirror)
3. `spatial_workspace_secrets.json` (`user://`, `/sdcard/`, `/sdcard/Download/`, app external files, `res://secrets.json`); JSON or `KEY=VALUE` format
4. Environment variables: `STT_LAN_URL`, `STT_LAN_TOKEN`, `OPENAI_API_KEY`, `GROQ_API_KEY` (plus optional `STT_PROVIDER_MODE`, `STT_MODEL`, `STT_LAN_MODEL`, `STT_CLOUD_PROVIDER`, `OPENAI_STT_MODEL`, `GROQ_STT_MODEL`, `OPENAI_STT_URL`, `GROQ_STT_URL`)
5. Programmatic `client.configure({...})`

Example `spatial_workspace_secrets.json`:

```json
{
  "stt_provider_mode": "auto",
  "stt_lan_url": "http://192.168.1.50:8178",
  "stt_lan_token": "choose-a-long-random-lan-token",
  "stt_model": "whisper-large-v3-turbo",
  "openai_api_key": "sk-...",
  "groq_api_key": "gsk_..."
}
```

`stt_provider_mode` values: `auto` (on_device → lan → cloud), `on_device`/`local`/`hybrid`/`pico` (prefer device, still fail over), `lan` (lan → cloud), `cloud` (cloud only), `lan_only`, `on_device_only`, `local_only`.

Default bilingual biasing prompt (sent as `prompt`):

```
Godot, GDScript, OpenXR, PICO 4 Ultra, OpenCode, DeepSeek, MCP, WebView, OpenSCAD, diff, commit, branch, terminal, chequeá, abrí, cerrá, mové, escalá.
```

API:

```gdscript
# Signals
transcription_started(tier: String)
transcription_ready(text: String, tier: String, latency_ms: int)
transcription_failed(reason: String)

# Methods
var stt := SpatialSttClient.new()
add_child(stt)                         # loads config automatically
stt.configure({"stt_provider_mode": "auto"})
stt.transcribe_wav(wav_bytes, "editor de código")   # context_hint appended to prompt
stt.get_status()                       # configuration + availability + last result
```

Dictation capture (`AudioCaptureService`):

```gdscript
# Push-to-talk:
audio.start_dictation(false)           # emits dictation_started
# ... on button release:
var wav: PackedByteArray = audio.stop_dictation()   # emits dictation_wav_ready or dictation_cancelled
# Tap with VAD auto-stop (0.9 s silence, 45 s max):
audio.start_dictation(true, 0.9, 45.0)
# Cancel:
audio.cancel_dictation()
```

The capture pipeline produces 16 kHz mono PCM16 (box-averaged decimation to avoid aliasing) in a standard 44-byte RIFF/WAVE container. Clips shorter than 0.30 s or with peak RMS below the speech threshold are cancelled (`too_short` / `silence`) so Whisper/Parakeet never hallucinate on silence. Existing 24 kHz GPT Live PCM streaming is unchanged.

---

## 5. Environment variables (sidecar)

| Variable | Default | Description |
|---|---|---|
| `STT_SIDECAR_HOST` / `STT_HOST` | `127.0.0.1` | Bind address (`--host` overrides) |
| `STT_SIDECAR_PORT` / `STT_PORT` | `8178` | Bind port (`--port` overrides) |
| `STT_LAN_TOKEN` | unset | Bearer token for `/v1/audio/transcriptions`; mandatory for non-loopback binds |
| `STT_ALLOW_UNAUTH_LAN` | unset | Set `1` to explicitly allow non-loopback without token |
| `WHISPER_CPP_URL` | `http://127.0.0.1:8179` | Base URL of `whisper-server.exe`; set empty to disable |
| `WHISPER_CPP_API_KEY` | unset | Optional Bearer key for whisper-server |
| `STT_ENABLE_ONNX_ASR` | `1` | Enable optional `onnx_asr` backend if installed |
| `STT_ONNX_MODEL` | `nvidia/parakeet-tdt-0.6b-v3` | `onnx_asr` model id (e.g. `CohereLabs/cohere-transcribe-2.0-nano`) |
| `STT_ENABLE_FASTER_WHISPER` | `1` | Enable optional `faster_whisper` backend if installed |
| `FASTER_WHISPER_MODEL` | `large-v3-turbo` | faster-whisper model |
| `FASTER_WHISPER_DEVICE` | `cpu` | faster-whisper device |
| `FASTER_WHISPER_COMPUTE_TYPE` | `int8` | faster-whisper compute type |
| `FASTER_WHISPER_CPU_THREADS` | `0` (auto) | CPU threads for faster-whisper |
| `OPENAI_API_KEY` | unset | Enables OpenAI direct fallback and sidecar cloud relay |
| `OPENAI_STT_URL` | OpenAI transcriptions URL | Override OpenAI endpoint |
| `OPENAI_STT_MODEL` | `gpt-4o-mini-transcribe` | OpenAI transcription model |
| `GROQ_API_KEY` | unset | Enables Groq direct fallback and sidecar cloud relay |
| `GROQ_STT_URL` | Groq transcriptions URL | Override Groq endpoint |
| `GROQ_STT_MODEL` | `whisper-large-v3-turbo` | Groq transcription model |
| `STT_CLOUD_PROVIDER` | `auto` | `auto`, `openai`, or `groq` relay preference |
| `STT_UPSTREAM_TIMEOUT` | `60` | Upstream HTTP timeout in seconds |
| `STT_SIDECAR_VERBOSE` | unset | Set `1` for request/upstream debug logging |

---

## 6. Tests

```powershell
# From tools\stt-sidecar:
cd tools\stt-sidecar
python -B -m unittest -v test_stt_sidecar

# Or from the repo root:
python -B -m unittest discover -s tools/stt-sidecar -p "test_stt_sidecar.py" -v
```

The suite covers `/health`, non-loopback token enforcement, Bearer auth, multipart parsing/building, oversized bodies, mock transcription, backend failover (including whisper-server proxy and OpenAI→Groq cloud relay), and requires no network or model credentials.
