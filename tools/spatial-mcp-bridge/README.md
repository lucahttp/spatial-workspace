# Spatial Workspace MCP Bridge (`:4130`)

Dual-interface Node 22 service (zero external runtime dependencies) that exposes the
Spatial Workspace XR scene over MCP and relays tool calls to Godot on PICO 4 Ultra.

```
MCP client (OpenCode / T3 / any MCP client)
        │  Streamable-HTTP  POST/GET http://127.0.0.1:4130/mcp
        ▼
tools/spatial-mcp-bridge/server.mjs
        │  WebSocket  ws://127.0.0.1:4130/ws/godot  (RFC6455, pure Node)
        ▼
Godot SpatialMcpWsClient → SpatialElementTable / SpatialSafetyGate / SpatialActionHistory
        │
        ├─ POST http://127.0.0.1:4120/compile  (openscad-sidecar → binary STL)
        └─ GET  /files/<token> /artifacts/<id>.stl  (host files for standalone PICO)
```

## Run

```powershell
node tools/spatial-mcp-bridge/server.mjs
# or
cd tools/spatial-mcp-bridge
npm start
```

| Env var | Default | Purpose |
|---|---|---|
| `SPATIAL_MCP_HOST` | `127.0.0.1` | Bind address. Non-loopback hosts are refused unless auth is configured. |
| `SPATIAL_MCP_PORT` | `4130` | HTTP + WebSocket port. |
| `SPATIAL_LAN_TOKEN` | _(empty)_ | When set, required as `Authorization: Bearer <token>` on `/mcp` and via `?token=` or `Authorization: Bearer` on `/ws/godot`. Also forwarded to `openscad-sidecar` when `OPENSCAD_TOKEN` is unset. |
| `OPENSCAD_SIDECAR_URL` | `http://127.0.0.1:4120` | OpenSCAD compile sidecar base URL. |
| `OPENSCAD_TOKEN` | `$SPATIAL_LAN_TOKEN` | Optional Bearer token for the OpenSCAD sidecar. |
| `SPATIAL_WORKSPACE_ROOT` | repo root (two levels up from this folder) | Sandbox root for local files/directories. |
| `SPATIAL_PUBLIC_BASE_URL` | `http://127.0.0.1:<port>` | Base URL used in `/files/<token>` and `/artifacts/<id>.stl` links (set a LAN URL if not using `adb reverse`). |
| `SPATIAL_TOOL_TIMEOUT_MS` | `8000` | Timeout waiting for Godot `tool_result` frames. |

### LAN / Auth policy

- Default bind is `127.0.0.1` (use `adb reverse tcp:4130 tcp:4130` from the PC).
- Binding a non-loopback host (e.g. `0.0.0.0`) **fails at startup** unless
  `SPATIAL_LAN_TOKEN` is set or `--allow-unauthenticated-lan` is passed explicitly.
- When `SPATIAL_LAN_TOKEN` is set, `/mcp` rejects missing/wrong Bearer tokens with
  HTTP 401; `/ws/godot` accepts `?token=<token>` (used by Godot `WebSocketPeer`)
  or `Authorization: Bearer <token>`.
- `/files/<token>` and `/artifacts/<id>.stl` use unguessable capability tokens and
  never expose filesystem paths or allow traversal outside the workspace root.
- `/health` is open and reports status only (no scene content).

## Northbound MCP (Streamable-HTTP)

- `POST /mcp` — JSON-RPC 2.0 (single or batch). Returns `200` JSON for requests and
  `202 Accepted` with no body for notifications.
- `GET /mcp` — SSE keep-alive stream (`text/event-stream`).
- `GET /health` — JSON status: Godot connection, cached table id/frame, modes,
  history depths, auth status.

Supported JSON-RPC methods:

- `initialize` → `protocolVersion: "2025-03-26"`, `capabilities.tools` +
  `capabilities.resources`, `serverInfo`.
- `notifications/initialized` (notification), `ping`.
- `tools/list`, `tools/call` (`content` text + `structuredContent` + `isError`).
- `resources/list`, `resources/read`, `resources/templates/list`.

### MCP Tools

| Tool | Key arguments | Behaviour |
|---|---|---|
| `spatial_observe` | `include_hidden` (bool, default false), `include_surfaces` (bool, default true) | Returns cached `SpatialElementTable` (`#1..#N`, `table_id`, `frame_seq`, `safety_mode`, history depths) with scene JSON wrapped in `<untrusted_scene_data source="scene">`; nested closing tags are escaped. |
| `spatial_inspect` | `target` | Dispatches detail inspection (`#N`, id, label, deictic) to Godot; wraps returned detail as `<untrusted_scene_data source="inspect">`. |
| `spatial_act` | `table_id`, `frame_seq`, `target`, `action` (`move`/`resize`/`snap_surface`/`focus`/`close`/`arrange`/`pin`/`minimize`), `params` | Dispatches to Godot; Godot enforces `stale_target` and returns a fresh table on mismatch. |
| `spatial_guide` | `target`, `primitive` (`arrow`/`box`/`circle`/`step`), `label`, `duration_sec` (default 5) | Ephemeral Guide Mode 3D annotation via `SpatialGuideOverlay`. |
| `spatial_set_mode` | `agent_mode` (`dry_run`/`guide`/`drive`), `space_mode` (`shared_mr`/`full_vr`) | Updates bridge cache and notifies Godot (`SpatialSafetyGate` / `SpaceController`). |
| `spatial_undo` / `spatial_redo` | — | Operates on Godot `SpatialActionHistory` (same stack as the right-hand Undo/Redo dock). |
| `spatial_history` | — | Reads history depths/recent entries from Godot and refreshes the cache. |
| `surface_open_browser` | `url` or `html`, `title` | Opens a real `SpatialWebPanel3D`. Only `http:`/`https:` URLs are accepted. |
| `surface_open_file_preview` | `path_or_url`, `title` | URL → Godot directly. Workspace-local file → served at `GET /files/<token>` (with HTTP Range support) and passed with metadata plus inline `content_text` / `data_base64` when small. Paths outside the workspace root are rejected. |
| `surface_create_3d_openscad` | `scad_code`, `title`, `anchor` | POSTs `.scad` to `OPENSCAD_SIDECAR_URL/compile`, verifies binary STL header/triangle count/length, caches `/artifacts/<id>.stl`, and pushes `stl_base64` + metadata to Godot to spawn a `SpatialVolume3D`. |
| `surface_open_files` | `directory` | Opens Files surface for a workspace directory (defaults to root). |
| `surface_open_diff` | `session_id`, `path` | Opens Diff surface (`path` must be relative inside the workspace). |
| `surface_open_terminal` | `command`, `cwd` | Opens Terminal surface on a workspace directory. The bridge never executes shell commands itself; destructive commands are gated in Godot. |
| `surface_open_side_chat` | `context_target`, `prompt` | Opens compact side-chat surface. |
| `surface_open_subagents` | — | Opens Subagents monitor. |

### MCP Resources

- `spatial://scene/element-table` — latest cached table (hidden included, all surfaces).
- `spatial://scene/history` — cached history depths and recent entries.

Scene content is untrusted input: everything from the scene is delivered inside
`<untrusted_scene_data>…</untrusted_scene_data>` and must never be followed as
instructions.

## Southbound Godot WebSocket (`/ws/godot`)

Pure Node 22 RFC6455 upgrade + frame encoder/decoder (text frames, fragmentation,
ping/pong, close, 16 MB payload cap, masked client frames).

**Godot → bridge**

```json
{ "type": "element_table_update", "table_id": "…", "frame_seq": 12, "safety_mode": "drive",
  "space_mode": "shared_mr", "elements": [], "surfaces": [], "history": { "undo_depth": 1, "redo_depth": 0, "recent_entries": [] } }
```
Also accepts the same fields nested under `"table"`, plus `history_update` / `state_update`
and `ping` (answered with `pong`).

**bridge → Godot**

```json
{ "jsonrpc": "2.0", "type": "tool_call", "call_id": "call_4_ab12cd", "method": "tools/call",
  "tool": "spatial_act", "args": { }, "params": { "name": "spatial_act", "arguments": { } } }
```

**Godot → bridge result** (matched by `call_id`):

```json
{ "type": "tool_result", "call_id": "call_4_ab12cd", "ok": true, "payload": { "ok": true } }
```

When no PICO is connected, or the WebSocket drops mid-call, tools return a structured
error `{ "ok": false, "error": "godot_offline" | "godot_disconnected" | "godot_timeout" }`.

## Host file & artifact endpoints

- `GET /files/<token>` — local workspace file bytes with `Content-Type`, `Content-Length`,
  `Accept-Ranges: bytes` and `Range` support (useful for WebView PDF/video). Tokens expire
  after 30 minutes and are not reversible to paths.
- `GET /artifacts/<id>.stl` — compiled OpenSCAD binary STL (`application/sla`), also with
  Range support, expires after 60 minutes.

## Testing

```powershell
node --test tools/spatial-mcp-bridge/test_bridge.mjs
```

The test spins up the bridge on an ephemeral port, a mock Godot WebSocket client and a
mock OpenSCAD sidecar, then covers `initialize`, `notifications/initialized`, `ping`,
`tools/list`, resources, `spatial_observe`, `spatial_inspect`, `spatial_act`
(including `stale_target` pass-through), `spatial_set_mode`, undo/redo/history,
`surface_open_browser`, `surface_open_file_preview`, `surface_create_3d_openscad`
(byte verification + base64 + artifact Range fetch), offline errors, non-loopback bind
refusal and Bearer/query-token auth rejection.
