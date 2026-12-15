# Spatial AI LAN Sidecar

Zero-dependency Python 3.12 sidecar that accepts PICO 4 Ultra / OpenXR keyframe observations over the LAN, runs optional LAN/cloud spatial grounding, lifts 2D detections to 3D, and maintains a thread-safe versioned scene graph while keeping local SLAM metric geometry authoritative.

```
PICO 4 Ultra (xr.observation.v1 keyframes + local_tracks)
        │  LAN HTTP/JSON
        ▼
PC-LAN Sidecar (this service, default 0.0.0.0:8765)
        ├─► LAN VLM: Qwen3-VL / MolmoPoint (OpenAI-compatible /v1/chat/completions)
        ├─► Cloud escalation: Gemini Robotics ER (generateContent)
        └─► Optional SpatialLM / 3D reconstruction upstream (SPATIAL_3D_UPSTREAM_URL)
```

No model credentials are stored in source; everything is configured through environment variables. With no backends configured, the sidecar still reconciles `local_tracks` into the scene graph and synthesizes local room layouts.

## Quickstart

Requires Python 3.12 (no `pip install` needed).

```powershell
# Start on all interfaces, port 8765
python -B tools\spatial-ai-sidecar\server.py --host 0.0.0.0 --port 8765

# Or bind only loopback for local development
python -B tools\spatial-ai-sidecar\server.py --host 127.0.0.1 --port 8765

# Health check
curl.exe http://127.0.0.1:8765/health

# Run the self-contained test suite
python -B tools\spatial-ai-sidecar\test_sidecar.py
```

Bash/macOS equivalent:

```bash
python3 -B tools/spatial-ai-sidecar/server.py --host 0.0.0.0 --port 8765
```

Example LAN VLM configuration (PowerShell):

```powershell
$env:SPATIAL_VLM_BASE_URL = "http://192.168.1.50:8000/v1"
$env:SPATIAL_VLM_MODEL = "Qwen/Qwen3-VL-8B-Instruct"
$env:SPATIAL_LAN_TOKEN = "choose-a-long-random-lan-token"
python -B tools\spatial-ai-sidecar\server.py
```

Cloud escalation (Gemini Robotics ER):

```powershell
$env:GEMINI_API_KEY = "your-key-from-your-own-environment"
$env:GEMINI_SPATIAL_MODEL = "gemini-robotics-er-2-preview"
python -B tools\spatial-ai-sidecar\server.py
```

## Environment Variables

| Variable | Default | Description |
|---|---|---|
| `SPATIAL_SIDECAR_HOST` | `0.0.0.0` | Bind address (`--host` overrides) |
| `SPATIAL_SIDECAR_PORT` | `8765` | Bind port (`--port` overrides) |
| `SPATIAL_LAN_TOKEN` | unset | When set, `/v1/*` endpoints require `Authorization: Bearer <token>` (`GET /health` and `OPTIONS` remain open) |
| `SPATIAL_VLM_BASE_URL` | unset | OpenAI-compatible LAN VLM base URL; `/v1/chat/completions` or `/chat/completions` is appended if needed |
| `SPATIAL_VLM_MODEL` | `Qwen/Qwen3-VL-8B-Instruct` | Model name sent to the LAN VLM |
| `SPATIAL_VLM_API_KEY` | unset | Optional Bearer key for the LAN VLM |
| `GEMINI_API_KEY` | unset | Enables Gemini Robotics ER cloud adapter (`x-goog-api-key` header) |
| `GEMINI_SPATIAL_MODEL` | `gemini-robotics-er-2-preview` | Gemini model ID used in `/v1beta/models/{model}:generateContent` |
| `SPATIAL_3D_UPSTREAM_URL` | unset | If set, `/v1/spatiallm` and `/v1/reconstruct` are forwarded here; otherwise local layout synthesis is used |
| `SPATIAL_SIDECAR_VERBOSE` | unset | Set to `1` for request/upstream debug logging |

## Endpoints

| Method | Path | Description |
|---|---|---|
| `GET` | `/health` | Service status, backend booleans, scene graph version and object count |
| `POST` | `/v1/observe` | Accepts `xr.observation.v1`, pose-gates redundant VLM calls, runs provider cascade, fuses local tracks + 2D detections into 3D scene graph |
| `GET` | `/v1/scene-graph` | Current versioned scene graph: `{ok, version, updated_ms, nodes, relations}` |
| `POST` | `/v1/scene-graph/reset` | Clears scene graph and keyframe cache; increments version |
| `POST` | `/v1/spatiallm` | Forwarded to `SPATIAL_3D_UPSTREAM_URL` or local layout synthesis (`walls`, `doors`, `windows`, `objects`) |
| `POST` | `/v1/reconstruct` | Same forwarding/local layout behavior for point/track reconstruction |
| `OPTIONS` | `*` | CORS preflight (`204`, allows `Authorization` and `Content-Type`) |

All responses include `Access-Control-Allow-Origin: *`. Request bodies are limited to 10 MB (`413` on overflow); malformed JSON or schema returns `400`.

### `POST /v1/observe`

Request (`xr.observation.v1`):

```json
{
  "schema": "xr.observation.v1",
  "timestamp_ms": 1797261123456,
  "image_jpeg_base64": "<base64 JPEG>",
  "camera_pose": {
    "translation_m": [0.0, 1.6, 0.0],
    "rotation_xyzw": [0.0, 0.0, 0.0, 1.0]
  },
  "intrinsics": { "fx": 640, "fy": 640, "cx": 640, "cy": 360, "width": 1280, "height": 720 },
  "local_tracks": [
    { "local_id": "local-table", "label": "table", "center_m": [0.0, 0.75, 1.9], "size_m": [1.2, 0.75, 1.4], "confidence": 0.95 }
  ],
  "prompt": "",
  "tasks": ["detect_and_ground"],
  "force": false
}
```

Response (`xr.observation.result.v1`):

```json
{
  "ok": true,
  "schema": "xr.observation.result.v1",
  "cached": false,
  "source": "local",
  "detections_2d": [],
  "objects_3d": [
    {
      "id": "obj-1",
      "label": "table",
      "center_m": [0.0, 0.75, 1.9],
      "size_m": [1.2, 0.75, 1.4],
      "geometry_authority": "local"
    }
  ],
  "relations": [],
  "scene_graph_version": 1
}
```

Behavior notes:

- **Pose-gated keyframe deduplication:** if the camera moved `< 0.15 m` and rotated `< 8°` within `2.0 s` of the last processed keyframe, a cached reconciliation is returned (`cached: true`, version unchanged) unless `force: true` or an explicit `prompt` is provided.
- **Provider cascade:**
  1. If `tasks`/request asks for cloud escalation (e.g. contains `cloud`, `escalate`, `gemini`) or `prefer_cloud: true`, Gemini is tried first when configured.
  2. Otherwise, if `SPATIAL_VLM_BASE_URL` is set, the LAN OpenAI-compatible multimodal chat endpoint is called for calibrated JSON detections (Qwen3-VL / MolmoPoint format).
  3. If the selected provider fails and the other is configured, it falls back; if no provider is configured or all fail, only `local_tracks` are used (`source: "local"`).
  4. Gemini boxes/points are parsed as normalized `0..1000` `[ymin, xmin, ymax, xmax]` / `[y, x]` and converted to canonical xyxy / `[x, y]`.
- **2D→3D lifting & fusion:** detections are projected with the pinhole intrinsics, using matched local track depth when available. Local tracks keep metric geometry authority; matched detections only confirm semantics/provenance. Unmatched detections become estimated nodes. Pairwise relations are derived deterministically: `on_top_of`, `under`, `next_to`, `in_front_of`.
- **Scene graph:** nodes and relations are protected by a re-entrant lock and versioned; `reset` clears nodes, relations, keyframe cache and bumps the version.

## Testing

```powershell
python -B -m py_compile tools\spatial-ai-sidecar\server.py tools\spatial-ai-sidecar\test_sidecar.py
python -B tools\spatial-ai-sidecar\test_sidecar.py
# Expected final line: SPATIAL_SIDECAR_TESTS_OK
```

The test suite starts `SidecarServer` in-process on `127.0.0.1:0` (ephemeral port), uses synthetic `local_tracks`, and makes no external network calls.
