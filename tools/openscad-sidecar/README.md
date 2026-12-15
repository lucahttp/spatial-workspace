# OpenSCAD Manifold Headless Sidecar

Node.js sidecar server for compiling OpenSCAD `.scad` files to binary STL using the Manifold backend.

## Setup

```bash
cd tools/openscad-sidecar
npm install
npm start
```

Or install OpenSCAD system package as fallback:
- Linux: `apt install openscad`
- macOS: `brew install openscad`
- Windows: Download from https://openscad.org/downloads.html

## Endpoints

| Method | Path | Description |
|--------|------|-------------|
| `GET` | `/health` | Health check with backend info |
| `POST` | `/compile` | Compile SCAD to STL (raw text or JSON `{ scad }`) |
| `OPTIONS` | `*` | CORS preflight |

### Compile Request

**Raw text body:**
```
POST /compile
Content-Type: text/plain

cube([10, 10, 10]);
```

**JSON body:**
```json
POST /compile
Content-Type: application/json

{
  "scad": "cube([10, 10, 10]);"
}
```

### Response

Binary STL (`application/sla`) with headers:
- `X-Compile-Ms`: Compilation time in milliseconds
- `X-Backend`: Backend used (`openscad-wasm-manifold` or `system-openscad-manifold`)

## Configuration

| Env Var | Default | Description |
|---------|---------|-------------|
| `OPENSCAD_PORT` | `4120` | Server port |

## Godot Integration

Set `openscad_sidecar_url` in your `live_interaction_profile.json`:

```json
{
  "openscad_sidecar_url": "http://127.0.0.1:4120"
}
```

Or pass to `SpatialQuickLook.configure()`:
```gdscript
quick_look.configure(host_3d, registry, "http://127.0.0.1:4120")
```

## Backend Priority

1. **`@lofcz/openscad-wasm`** (WASM, no system install needed)
2. **System `openscad`** CLI (`--backend=manifold`)

Both use `--export-format=binstl` for compact binary STL output.
