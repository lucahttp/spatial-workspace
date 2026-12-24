#!/usr/bin/env python3
"""Builds the native/web assets for projects/caba-locales.spatialworkspace.

Sources (defaults point at the local cantina-local project):
  - caba_48_barrios_oportunidades.html  (full-data JSON: 48 barrios, modelos, locales)
  - caba_geo_cache/barrios.geojson      (48 official barrio polygons)
  - data/locales.js                     (20 highlighted locales with coords + photos)
  - fotos/cdp-3756/*.jpg                (photos embedded into the listing/gallery page)
  - OpenFreeMap Liberty style JSON      (cached local copy for the native MapLibre style)

Outputs into the Godot project:
  assets/caba_barrios.geojson           (enriched + rounded polygons)
  assets/locales20.json
  assets/map_style_{nuestra,alt,alq,dens}.json  (MapLibre native styles)
  assets/web/{map,dynui}.html                  (local project web apps; website/chat use live URLs)
  assets/habilitacion-3756.pdf                  (real PDF for PdfRenderer)
  assets/cdp-3756-0N.photo              (raw JPEG bytes)
"""

from __future__ import annotations

import argparse
import base64
import html
import io
import json
import math
import pathlib
import re
import subprocess
import unicodedata

DEFAULT_SRC = pathlib.Path(r"C:\Users\lucas\.t3\projects\cantina-local\mapa")
DEFAULT_OUT = pathlib.Path(r"C:\Users\lucas\spatial-workspace\godot-spatial-workspace\projects\caba-locales.spatialworkspace\assets")
DEFAULT_STYLE = pathlib.Path(r"C:\Users\lucas\AppData\Local\Temp\opencode\liberty_style.json")


def norm_name(s: str) -> str:
    s = unicodedata.normalize("NFD", s.lower())
    s = "".join(c for c in s if unicodedata.category(c) != "Mn")
    return re.sub(r"[^a-z0-9]", "", s)


def parse_full_data(html_path: pathlib.Path) -> dict:
    text = html_path.read_text(encoding="utf-8")
    m = re.search(r'<script id="full-data" type="application/json">(.*?)</script>', text, re.S)
    if not m:
        raise RuntimeError("full-data script not found")
    return json.loads(m.group(1))


def load_locales(locales_js: pathlib.Path) -> list[dict]:
    if locales_js.exists():
        js = (
            "const fs=require('fs'),vm=require('vm');"
            f"const s=fs.readFileSync({json.dumps(str(locales_js))},'utf8');"
            "const ctx={window:{}};vm.createContext(ctx);vm.runInContext(s,ctx);"
            "process.stdout.write(JSON.stringify(ctx.window.LOCALES_DATA));"
        )
        out = subprocess.check_output(["node", "-e", js])
        return json.loads(out.decode("utf-8"))
    raise RuntimeError("locales.js not found: %s" % locales_js)


def color_score(sn: float) -> str:
    if sn >= 82:
        return "#15803d"
    if sn >= 75:
        return "#22c55e"
    if sn >= 68:
        return "#eab308"
    if sn >= 60:
        return "#f97316"
    return "#94a3b8"


def color_rent(level: int) -> str:
    return {1: "#22c55e", 2: "#84cc16", 3: "#f59e0b", 4: "#ef4444"}.get(level, "#94a3b8")


def color_dens(dens: float) -> str:
    if dens >= 28000:
        return "#991b1b"
    if dens >= 20000:
        return "#dc2626"
    if dens >= 15000:
        return "#f59e0b"
    if dens >= 11000:
        return "#60a5fa"
    return "#94a3b8"


def ring_centroid(ring: list) -> tuple[float, float]:
    area = cx = cy = 0.0
    n = len(ring)
    for i in range(n):
        x0, y0 = ring[i][0], ring[i][1]
        x1, y1 = ring[(i + 1) % n][0], ring[(i + 1) % n][1]
        cross = x0 * y1 - x1 * y0
        area += cross
        cx += (x0 + x1) * cross
        cy += (y0 + y1) * cross
    if abs(area) < 1e-12:
        xs = [p[0] for p in ring]
        ys = [p[1] for p in ring]
        return (sum(xs) / len(xs), sum(ys) / len(ys))
    area *= 0.5
    return (cx / (6.0 * area), cy / (6.0 * area))


def round_coords(obj, digits=5):
    if isinstance(obj, float):
        return round(obj, digits)
    if isinstance(obj, list):
        return [round_coords(x, digits) for x in obj]
    return obj


def build_geojson(full: dict, geojson_path: pathlib.Path) -> dict:
    by_name = {norm_name(b["n"]): b for b in full["barrios"]}
    by_name.update({norm_name(b["lbl"]): b for b in full["barrios"]})
    gj = json.loads(geojson_path.read_text(encoding="utf-8"))
    out_features = []
    for feat in gj["features"]:
        name = feat["properties"]["nombre"]
        b = by_name.get(norm_name(name))
        if not b:
            raise RuntimeError("unmatched barrio: %s" % name)
        model = full["modelos"].get(b["alt_cat"], {})
        geom = feat["geometry"]
        if geom["type"] == "Polygon":
            centroid = ring_centroid(geom["coordinates"][0])
        elif geom["type"] == "MultiPolygon":
            centroid = ring_centroid(geom["coordinates"][0][0])
        else:
            raise RuntimeError("unexpected geometry %s" % geom["type"])
        props = {
            "key": b["k"],
            "name": b["n"],
            "label": b["lbl"],
            "score": int(b["sn"]),
            "rent": b["alq"],
            "alq_level": int(b["alq_lvl"]),
            "dens": int(b["dens"]),
            "cnt": int(b["cnt"]),
            "alt_cat": b["alt_cat"],
            "alt_short": model.get("short", ""),
            "alt_color": model.get("color", "#94a3b8"),
            "alt_score": int(b["alt_sc"]),
            "centroid_lon": round(centroid[0], 6),
            "centroid_lat": round(centroid[1], 6),
            "c_nuestra": color_score(float(b["sn"])),
            "c_alt": model.get("color", "#94a3b8"),
            "c_alq": color_rent(int(b["alq_lvl"])),
            "c_dens": color_dens(float(b["dens"])),
        }
        out_features.append({
            "type": "Feature",
            "properties": props,
            "geometry": {
                "type": geom["type"],
                "coordinates": round_coords(geom["coordinates"], 5),
            },
        })
    return {"type": "FeatureCollection", "name": "barrios", "features": out_features}


def build_native_styles(geojson: dict, liberty_path: pathlib.Path, out_dir: pathlib.Path) -> None:
    plum_path = pathlib.Path(__file__).with_name("caba_plum_style.json")
    base_path = plum_path if plum_path.exists() else liberty_path
    base = json.loads(base_path.read_text(encoding="utf-8"))
    # Make sure all remote references are absolute (Liberty already uses absolute URLs).
    color_props = {
        "nuestra": "c_nuestra",
        "alt": "c_alt",
        "alq": "c_alq",
        "dens": "c_dens",
    }
    for mode, prop in color_props.items():
        style = json.loads(json.dumps(base))
        sources = style.setdefault("sources", {})
        sources["barrios"] = {"type": "geojson", "data": geojson}
        layers = style.setdefault("layers", [])
        first_symbol = None
        for idx, layer in enumerate(layers):
            if layer.get("type") == "symbol":
                first_symbol = idx
                break
        new_layers = [
            {
                "id": "caba-barrios-fill",
                "type": "fill",
                "source": "barrios",
                "paint": {
                    "fill-color": ["get", prop],
                    "fill-opacity": 0.56 if mode == "nuestra" else 0.62,
                    "fill-outline-color": "#0b1220",
                },
            },
            {
                "id": "caba-barrios-line",
                "type": "line",
                "source": "barrios",
                "paint": {
                    "line-color": ["case", ["boolean", ["feature-state", "hover"], False], "#ffffff", "#e2e8f0"],
                    "line-width": ["interpolate", ["linear"], ["zoom"], 9, 0.6, 12, 1.4, 15, 2.4],
                    "line-opacity": 0.72,
                },
            },
        ]
        if first_symbol is None:
            layers.extend(new_layers)
        else:
            layers[first_symbol:first_symbol] = new_layers
        (out_dir / f"map_style_{mode}.json").write_text(json.dumps(style, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")


def js_json(obj) -> str:
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")


def extract_summary(full: dict) -> dict:
    bars = []
    for b in full["barrios"]:
        m = full["modelos"].get(b["alt_cat"], {})
        bars.append({
            "k": b["k"], "n": b["n"], "lbl": b["lbl"],
            "sn": b["sn"], "s_all": b["s_all"], "s_caja": b["s_caja"],
            "s_tick": b["s_tick"], "s_tren": b["s_tren"], "s_4v": b["s_4v"],
            "alq": b["alq"], "cnt": b["cnt"], "dens": b["dens"],
            "alt_short": m.get("short", ""), "alt_score": b["alt_sc"],
            "alt_color": m.get("color", "#94a3b8"), "alt_cat": b["alt_cat"],
            "macro": b["macro"], "polos": b["polos"], "nota": b["nota"],
        })
    bars.sort(key=lambda x: (-x["sn"], x["n"]))
    return {"bars": bars, "models": full["modelos"], "stats": full["stats"]}


def build_web_map_html(full: dict, geojson: dict, locales: list[dict]) -> str:
    summary = extract_summary(full)
    locs = []
    for l in locales:
        locs.append({
            "id": l["id"], "shortName": l.get("shortName", l["id"]),
            "address": l["address"], "barrio": l.get("barrio", ""),
            "coords": l["coords"], "total": l.get("total"),
            "m2Label": l.get("m2Label", ""), "badge": l.get("badge", ""),
            "url": l.get("url", ""),
        })
    data = {
        "geo": geojson,
        "locales": locs,
        "bars": {b["k"]: b for b in summary["bars"]},
        "modes": {
            "nuestra": {"prop": "c_nuestra", "title": "Nuestra idea", "legend": [
                ["#15803d", "82+ Top"], ["#22c55e", "75-81"], ["#eab308", "68-74"],
                ["#f97316", "60-67"], ["#94a3b8", "<60"]]},
            "alt": {"prop": "c_alt", "title": "Mejor alternativa", "legend": [
                [m.get("color", "#94a3b8"), m.get("short", k)] for k, m in full["modelos"].items()]},
            "alq": {"prop": "c_alq", "title": "Alquiler", "legend": [
                ["#22c55e", "$ Bajo"], ["#84cc16", "$$ Medio-bajo"], ["#f59e0b", "$$$ Medio-alto"], ["#ef4444", "$$$$ Alto/USD"]]},
            "dens": {"prop": "c_dens", "title": "Densidad", "legend": [
                ["#991b1b", "28k+"], ["#dc2626", "20-28k"], ["#f59e0b", "15-20k"], ["#60a5fa", "11-15k"], ["#94a3b8", "<11k"]]},
        },
    }
    template_path = pathlib.Path(__file__).with_name("caba_map_template.html")
    template = template_path.read_text(encoding="utf-8")
    return template.replace("__MAP_DATA_JSON__", js_json(data))


def build_dynui_html(full: dict) -> str:
    summary = extract_summary(full)
    timeline = [
        {"t": "Habilitación previa (AGC)", "d": "Rotisería anterior · el contrato nuevo exige habilitación a nombre del titular"},
        {"t": "Gas activo + 4 vientos", "d": "Verificar campana y conducto · 4v opcional"},
        {"t": "Campana + motor", "d": "$700.000 opcionales · garantía propietaria o Finaer"},
    ]
    data = {"bars": summary["bars"], "models": summary["models"], "timeline": timeline}
    return r"""<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1"/>
<title>DynUI · Historial y señales</title>
<style>
  :root{--bg:#0E0B14;--card:rgba(23,19,29,.88);--card2:rgba(34,29,41,.72);--brd:rgba(255,255,255,.12);--txt:#F2F0F5;--muted:#827C8C;--teal:#4ADE80;--blue:#3EA6FF;--amber:#FFB347;--accent:#FF3048}
  *{box-sizing:border-box}
  html,body{margin:0;height:100%;background:
    radial-gradient(500px 300px at 20% 10%,rgba(255,48,72,.14),transparent 65%),
    radial-gradient(420px 300px at 85% 85%,rgba(139,92,246,.14),transparent 65%),var(--bg);
    color:var(--txt);font-family:Inter,ui-sans-serif,system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;overflow:hidden}
  .app{position:relative;height:100%;width:100%;overflow:hidden}
  .rest-view,.detail-view{position:absolute;inset:0;display:flex;flex-direction:column;padding:13px;gap:8px;transition:opacity .12s ease}
  .rest-view{justify-content:center;align-items:flex-start;padding:24px;opacity:1;pointer-events:auto;cursor:pointer}
  body.detail-expanded .rest-view{opacity:0;pointer-events:none}
  .detail-view{opacity:0;pointer-events:none;background:var(--bg)}
  body.detail-expanded .detail-view{opacity:1;pointer-events:auto}
  .rest-kicker{display:flex;width:100%;align-items:center;justify-content:space-between;gap:8px;margin-bottom:6px}
  .rest-kicker span{font-size:18px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;color:var(--muted)}
  .rest-hint{font-size:15px;font-weight:600;padding:6px 14px;border-radius:999px;background:rgba(255,255,255,.06);border:1px solid var(--brd);color:#B2ACBA}
  .rest-score{font-size:96px;font-weight:800;letter-spacing:-.04em;line-height:1;color:var(--teal);margin:2px 0}
  .rest-score small{font-size:30px;font-weight:600;color:var(--muted);margin-left:4px}
  .rest-barrio{font-size:34px;font-weight:700;color:var(--txt);margin:2px 0 0}
  .rest-sub{font-size:20px;color:#B2ACBA;margin:0}
  .head{display:flex;align-items:center;gap:8px;flex:0 0 auto}
  .head h1{margin:0;font-size:17px;font-weight:800;letter-spacing:-.01em;margin-right:auto;white-space:nowrap}
  .collapse-btn{cursor:pointer;font-size:11px;font-weight:700;padding:5px 10px;border-radius:999px;border:1px solid var(--brd);background:rgba(255,255,255,.08);color:var(--txt);white-space:nowrap}
  .collapse-btn:hover{border-color:var(--accent);background:rgba(255,48,72,.22)}
  .chip{font-size:11px;font-weight:800;padding:4px 9px;border-radius:999px;border:1px solid rgba(94,234,212,.5);background:rgba(13,148,136,.28);color:#ccfbf1;white-space:nowrap}
  .tabs{display:flex;gap:6px;flex:0 0 auto}
  .tab{flex:1;cursor:pointer;font-size:11px;font-weight:800;padding:7px 8px;border-radius:10px;border:1px solid var(--brd);background:rgba(13,20,36,.72);color:#cfe0ff}
  .tab.active{background:rgba(59,130,246,.42);border-color:rgba(96,165,250,.85);color:#fff}
  .view{flex:1;min-height:0;display:none;flex-direction:column;gap:7px;overflow:auto;padding-right:2px}
  .view.active{display:flex}
  .card{background:var(--card);border:1px solid var(--brd);border-radius:13px;padding:9px 10px}
  .card h2{margin:0 0 5px;font-size:11px;font-weight:800;color:var(--muted);letter-spacing:.02em;text-transform:uppercase}
  .tl{display:flex;flex-direction:column;gap:6px}
  .tl-item{display:flex;gap:8px;align-items:stretch}
  .tl-bar{width:3px;border-radius:2px;background:var(--teal);flex:none}
  .tl-item:nth-child(2) .tl-bar{background:var(--blue)}
  .tl-item:nth-child(3) .tl-bar{background:var(--amber)}
  .tl-item b{display:block;font-size:12px;line-height:1.25}
  .tl-item span{display:block;font-size:10px;color:var(--muted);line-height:1.3;margin-top:1px}
  .scores{display:grid;grid-template-columns:1fr 1fr;gap:7px 11px}
  .score span{display:flex;justify-content:space-between;font-size:11px;color:var(--muted);gap:6px}
  .score span b{color:#fff;font-size:12px}
  .bar{height:5px;border-radius:3px;background:rgba(148,163,184,.17);margin-top:4px;overflow:hidden}
  .bar i{display:block;height:100%;background:linear-gradient(90deg,var(--teal),var(--blue));border-radius:3px}
  .cmp{display:flex;flex-direction:column;gap:4px}
  .cmp-row{display:flex;align-items:center;justify-content:space-between;gap:8px;cursor:pointer;font-size:11.5px;padding:6px 8px;border-radius:9px;border:1px solid rgba(148,163,184,.14);background:rgba(10,17,31,.56);color:#e2e8f0}
  .cmp-row:hover{border-color:var(--teal)}
  .cmp-row.sel{background:rgba(13,148,136,.22);border-color:rgba(94,234,212,.55);color:#fff;font-weight:800}
  .cmp-row b{font-size:11px;white-space:nowrap}
  .muted{color:var(--muted)}
  .model-card{border-left:3px solid var(--c,#94a3b8)}
  .model-card h3{margin:0 0 4px;font-size:12.5px;display:flex;align-items:center;gap:6px;flex-wrap:wrap}
  .model-card h3 em{font-style:normal;font-size:9.5px;background:var(--c,#475569);color:#fff;border-radius:999px;padding:1px 6px}
  .model-card p{margin:0 0 4px;font-size:10px;color:#cbd5e1;line-height:1.35}
  .model-meta{font-size:9.5px;color:var(--muted);line-height:1.4}
  .table{display:grid;grid-template-columns:1.3fr repeat(5,.7fr);gap:2px 5px;font-size:10px;align-items:center}
  .table .th{font-size:9px;text-transform:uppercase;color:var(--muted);font-weight:800;padding-bottom:3px}
  .table .td{padding:3px 4px;border-radius:6px;background:rgba(10,17,31,.45)}
  .table .name{font-weight:700;color:#fff;cursor:pointer}
  .table .name:hover{color:var(--teal)}
  ::-webkit-scrollbar{width:5px}::-webkit-scrollbar-thumb{background:rgba(148,163,184,.35);border-radius:4px}
</style>
</head>
<body>
<div class="app">
  <div class="rest-view" id="rest-view">
    <div class="rest-kicker"><span>DynUI · KPI</span><div class="rest-hint">Hover +8s · detalle</div></div>
    <div class="rest-score" id="rest-score">—<small>/100</small></div>
    <div class="rest-barrio" id="rest-barrio">—</div>
    <p class="rest-sub" id="rest-sub">—</p>
  </div>
  <div class="detail-view" id="detail-view">
    <div class="head"><h1>DynUI · Historial y señales</h1><div class="chip" id="chip">—</div><button class="collapse-btn" id="collapse-btn">Contraer</button></div>
    <div class="tabs">
      <button class="tab active" data-tab="panel">Panel</button>
      <button class="tab" data-tab="compare">Comparador</button>
      <button class="tab" data-tab="models">Modelos (7)</button>
    </div>
    <div class="view active" id="view-panel"></div>
    <div class="view" id="view-compare"></div>
    <div class="view" id="view-models"></div>
  </div>
</div>
<script>
const DATA = __DATA__;
const byKey = Object.fromEntries(DATA.bars.map(b => [b.k, b]));
const state = { selected: "villa crespo", tab: "panel", expanded: false, pinned: false };
function post(type, payload) {
  try { if (window.SpatialBridge && window.SpatialBridge.postEvent) window.SpatialBridge.postEvent(JSON.stringify(Object.assign({ type }, payload || {}))); } catch (e) {}
}
function scoreColor(v) { return v >= 82 ? "#15803d" : v >= 75 ? "#22c55e" : v >= 68 ? "#eab308" : v >= 60 ? "#f97316" : "#94a3b8"; }
function applyDwellState() {
  document.body.classList.toggle("detail-expanded", Boolean(state.expanded));
}
window.setDwellExpanded = function(expanded, pinned) {
  state.expanded = Boolean(expanded);
  if (typeof pinned === "boolean") state.pinned = pinned;
  applyDwellState();
};
window.getDwellExpanded = function() {
  return Boolean(state.expanded);
};
function chipUpdate() {
  const b = byKey[state.selected]; if (!b) return;
  const col = scoreColor(b.sn);
  const chip = document.getElementById("chip");
  chip.textContent = `${b.n} · ${b.sn}/100`;
  chip.style.borderColor = col;
  chip.style.background = "rgba(15,118,110,.28)";
  const rScore = document.getElementById("rest-score");
  if (rScore) { rScore.innerHTML = `${b.sn}<small>/100</small>`; rScore.style.color = col; }
  const rBarrio = document.getElementById("rest-barrio");
  if (rBarrio) rBarrio.textContent = b.n;
  const rSub = document.getElementById("rest-sub");
  if (rSub) rSub.textContent = `${b.cnt} locales · ${b.alq}`;
}
window.setSelectedBarrio = function(key) {
  key = String(key || "").toLowerCase();
  if (!byKey[key]) return;
  if (state.selected === key) { render(); return; }
  state.selected = key; chipUpdate(); render();
  post("selection_synced", { key });
};
function chooseBarrio(key) {
  if (!byKey[key] || state.selected === key) return;
  state.selected = key; chipUpdate(); render();
  post("select_barrio", { key });
}
function renderPanel() {
  const b = byKey[state.selected];
  const vals = [
    ["Nuestra idea", b.sn, 100], ["Noche / verano", b.s_all, 20], ["Caja", b.s_caja, 20],
    ["Trenes", b.s_tren, 20], ["4 vientos", b.s_4v, 20]
  ];
  const chosen = DATA.bars.slice(0, 6);
  if (!chosen.some(x => x.k === state.selected)) chosen[5] = b;
  const html = `
    <div class="card">
      <h2>Historial del local · CdP 3756</h2>
      <div class="tl">${DATA.timeline.map(x => `<div class="tl-item"><div class="tl-bar"></div><div><b>${x.t}</b><span>${x.d}</span></div></div>`).join("")}</div>
    </div>
    <div class="card">
      <h2>Señales del barrio</h2>
      <div class="scores">${vals.map(([n, v, m]) => `<div class="score"><span>${n}<b>${v}/${m}</b></span><div class="bar"><i style="width:${Math.min(100, v / m * 100)}%;background:${scoreColor(v / m * 100)}"></i></div></div>`).join("")}</div>
    </div>
    <div class="card">
      <h2>Top barrios · comparar</h2>
      <div class="cmp">${chosen.map(x => `<div class="cmp-row ${x.k === state.selected ? "sel" : ""}" data-k="${x.k}"><span>${x.k === state.selected ? "▸ " : ""}${x.n}</span><b>${x.sn}/100 · ${x.cnt} loc.</b></div>`).join("")}</div>
    </div>`;
  const el = document.getElementById("view-panel");
  el.innerHTML = html;
  el.querySelectorAll(".cmp-row").forEach(r => r.addEventListener("click", () => chooseBarrio(r.dataset.k)));
}
function renderCompare() {
  const rows = DATA.bars.slice(0, 12);
  const el = document.getElementById("view-compare");
  el.innerHTML = `<div class="card"><h2>Comparador · top 12</h2>
    <div class="table">
      <div class="th">Barrio</div><div class="th">Nuestra</div><div class="th">Noc</div><div class="th">Caja</div><div class="th">Tren</div><div class="th">4v</div>
      ${rows.map(b => `<div class="td name" data-k="${b.k}" style="${b.k === state.selected ? "outline:1px solid #5eead4" : ""}">${b.n}</div>
        <div class="td" style="color:${scoreColor(b.sn)};font-weight:800">${b.sn}</div><div class="td">${b.s_all}</div><div class="td">${b.s_caja}</div><div class="td">${b.s_tren}</div><div class="td">${b.s_4v}</div>`).join("")}
    </div></div>
    <div class="card"><h2>Alquiler y mejor alternativa</h2><div class="cmp">${rows.map(b => `<div class="cmp-row ${b.k === state.selected ? "sel" : ""}" data-k="${b.k}"><span>${b.n} <span class="muted">· ${b.alq}</span></span><b>${b.alt_short} · ${b.alt_score}</b></div>`).join("")}</div></div>`;
  el.querySelectorAll("[data-k]").forEach(r => r.addEventListener("click", () => chooseBarrio(r.dataset.k)));
}
function renderModels() {
  const el = document.getElementById("view-models");
  const entries = Object.entries(DATA.models);
  el.innerHTML = entries.map(([k, m]) => {
    const winners = DATA.bars.filter(b => b.alt_cat === k).sort((a, b) => b.alt_score - a.alt_score);
    return `<div class="card model-card" style="--c:${m.color || "#94a3b8"}">
      <h3><em style="background:${m.color || "#475569"}">${m.short || k}</em> ${m.label || ""}</h3>
      <p>${m.desc || ""}</p>
      <div class="model-meta"><b>CAPEX:</b> ${m.capex || "—"} · <b>4v:</b> ${m.req_4v || "—"} · <b>BE:</b> ${m.be || "—"}</div>
      <div class="model-meta" style="margin-top:3px"><b>Barrios ganadores (${winners.length}):</b> ${winners.slice(0, 8).map(b => `${b.n} (${b.alt_score})`).join(", ")}${winners.length > 8 ? "…" : ""}</div>
    </div>`;
  }).join("");
}
function render() {
  if (state.tab === "panel") renderPanel();
  else if (state.tab === "compare") renderCompare();
  else renderModels();
}
document.querySelectorAll(".tab").forEach(btn => btn.addEventListener("click", () => {
  document.querySelectorAll(".tab").forEach(x => x.classList.remove("active"));
  btn.classList.add("active");
  state.tab = btn.dataset.tab;
  document.querySelectorAll(".view").forEach(v => v.classList.remove("active"));
  document.getElementById("view-" + state.tab).classList.add("active");
  render();
}));
document.getElementById("rest-view").addEventListener("click", () => {
  window.setDwellExpanded(true, true);
  post("detail_toggled", { expanded: true, pinned: true });
});
document.getElementById("collapse-btn").addEventListener("click", (ev) => {
  ev.stopPropagation();
  window.setDwellExpanded(false, false);
  post("detail_toggled", { expanded: false, pinned: false });
});
applyDwellState(); chipUpdate(); render();
post("web_ready", {});
</script>
</body>
</html>
""".replace("__DATA__", js_json(data))


def data_uri_jpeg(img_bytes: bytes) -> str:
    return "data:image/jpeg;base64," + base64.b64encode(img_bytes).decode("ascii")


def prepare_photos(photos_dir: pathlib.Path, out_dir: pathlib.Path) -> list[str]:
    from PIL import Image
    uris = []
    out_dir.mkdir(parents=True, exist_ok=True)
    for i in range(1, 7):
        src = photos_dir / f"{i:02d}.jpg"
        if not src.exists():
            continue
        raw = src.read_bytes()
        (out_dir / f"cdp-3756-{i:02d}.photo").write_bytes(raw)
        im = Image.open(io.BytesIO(raw))
        im.thumbnail((900, 900))
        buf = io.BytesIO()
        im.convert("RGB").save(buf, format="JPEG", quality=80, optimize=True)
        uris.append(data_uri_jpeg(buf.getvalue()))
    return uris


def pdf_escape(text: str) -> bytes:
    raw = text.encode("cp1252", errors="replace")
    out = bytearray()
    for b in raw:
        if b in (0x28, 0x29, 0x5C):
            out.append(0x5C)
        out.append(b)
    return bytes(out)


def build_pdf(pages: list[list[tuple[str, int, bool]]], out_path: pathlib.Path) -> None:
    objects: list[bytes] = []

    def add_obj(body: bytes) -> int:
        objects.append(body)
        return len(objects)

    catalog_id = add_obj(b"<< /Type /Catalog /Pages 2 0 R >>")
    pages_id = add_obj(b"<< /Type /Pages /Kids [] /Count 0 >>")
    font_regular = add_obj(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
    font_bold = add_obj(b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")

    page_ids = []
    for page_lines in pages:
        commands = []
        y = 792
        margin_x = 48
        for text, size, bold in page_lines:
            if y < 64:
                break
            font = "/F2" if bold else "/F1"
            commands.append(f"BT {font} {size} Tf {margin_x} {y} Td ({pdf_escape(text).decode('latin-1')}) Tj ET")
            y -= max(size + 5, 14)
        stream = "\n".join(commands).encode("latin-1", errors="replace")
        content_id = add_obj(b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream")
        page_id = add_obj(
            f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 842] /Resources << /Font << /F1 {font_regular} 0 R /F2 {font_bold} 0 R >> >> /Contents {content_id} 0 R >>".encode("ascii")
        )
        page_ids.append(page_id)

    kids = " ".join(f"{pid} 0 R" for pid in page_ids)
    objects[pages_id - 1] = f"<< /Type /Pages /Kids [{kids}] /Count {len(page_ids)} >>".encode("ascii")

    out = bytearray(b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n")
    offsets = [0]
    for idx, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += f"{idx} 0 obj\n".encode("ascii") + body + b"\nendobj\n"
    xref_pos = len(out)
    out += f"xref\n0 {len(objects) + 1}\n".encode("ascii")
    out += b"0000000000 65535 f \n"
    for off in offsets[1:]:
        out += f"{off:010d} 00000 n \n".encode("ascii")
    out += f"trailer\n<< /Size {len(objects) + 1} /Root {catalog_id} 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n".encode("ascii")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bytes(out))


def build_habilitacion_pdf(out_path: pathlib.Path) -> None:
    p1 = [
        ("GOBIERNO DE LA CIUDAD DE BUENOS AIRES - AGC", 9, False),
        ("FICHA TECNICA Y ANTECEDENTES DE HABILITACION (RESUMEN DEL RELEVAMIENTO)", 13, True),
        ("Local comercial: Av. Ciudad de la Paz 3756, CABA - Nunez / Belgrano", 10, True),
        ("Superficie: 45 m2 (salon 6,0 x 4,5 m + trasero 4,0 x 4,0 m) - Planta baja", 10, False),
        ("Uso anterior: rotiseria / elaboracion de comidas - cambio de titular", 10, False),
        ("", 6, False),
        ("1. ESTADO DE HABILITACION", 11, True),
        ("- Existe antecedente de habilitacion para rotiseria (AGC 2023) a nombre del titular anterior.", 9, False),
        ("- El contrato nuevo exige tramitar la habilitacion a nombre del nuevo titular.", 9, False),
        ("- Verificar expediente, categoria y vigencia antes de firmar el contrato.", 9, False),
        ("- La campana figura en fotos pero debe declararse y verificarse el tiraje.", 9, False),
        ("", 6, False),
        ("2. INSTALACIONES Y CONDICIONES", 11, True),
        ("- Gas natural activo con canerias visibles en cocina.", 9, False),
        ("- Campana de acero inoxidable de 1,80 x 0,80 m conectada a tiraje a 4 vientos.", 9, False),
        ("- Equipo de campana y motor del inquilino anterior disponible por $700.000.", 9, False),
        ("- Bacha de pie de acero inoxidable; termotanque electrico.", 9, False),
        ("- Salida/ventana sobre frente; puerta principal y puerta interior a trasero.", 9, False),
        ("", 6, False),
        ("3. PLANO DE REFERENCIA (RECONSTRUIDO DESDE FOTOS - NO OFICIAL)", 11, True),
        ("- Frente: salon rotiseria de 6,0 m de ancho x 4,5 m de profundidad.", 9, False),
        ("- Fondo: deposito/produccion de 4,0 m x 4,0 m y bano lateral.", 9, False),
        ("- Divisoria con cabina oscura y columna central izquierda.", 9, False),
        ("- Ver plano adjunto en el proyecto / relevamiento arquitectonico.", 9, False),
    ]
    p2 = [
        ("4. AVISO PUBLICADO Y CONDICIONES COMERCIALES", 11, True),
        ("- Alquiler publicado: $1.900.000 por mes.", 9, False),
        ("- Expensas: a confirmar (el aviso no las publica).", 9, False),
        ("- Honorarios: el texto los menciona; confirmar si corresponde a particular.", 9, False),
        ("- Garantia: propietaria o Finaer (sujeto a aprobacion).", 9, False),
        ("- Tiempo publicado al relevamiento: 47 dias (negociable).", 9, False),
        ("- Fuente: Zonaprop Particular - aviso 60473778.", 9, False),
        ("- Direccion: a media cuadra de Garcia del Rio y 1 cuadra de Av. Cabildo.", 9, False),
        ("", 6, False),
        ("5. CHECKLIST PREVIO A LA FIRMA", 11, True),
        ("[ ] Verificar libre deuda y expensas ordinarias/extraordinarias.", 9, False),
        ("[ ] Pedir copia del expediente de habilitacion anterior y planos registrados.", 9, False),
        ("[ ] Confirmar por escrito que la campana y el motor quedan instalados.", 9, False),
        ("[ ] Verificar salida de tiraje a 4 vientos y conducto hasta cubierta o patio.", 9, False),
        ("[ ] Confirmar carga electrica (trifasica/monofasica) y tablero.", 9, False),
        ("[ ] Definir garantia (propietaria o Finaer) y plazo de obra antes de llave.", 9, False),
        ("", 6, False),
        ("Documento de trabajo generado para el proyecto CABA Locales.", 8, False),
        ("No reemplaza la habilitacion oficial ni el plano municipal.", 8, False),
    ]
    build_pdf([p1, p2], out_path)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", type=pathlib.Path, default=DEFAULT_SRC)
    ap.add_argument("--out", type=pathlib.Path, default=DEFAULT_OUT)
    ap.add_argument("--style", type=pathlib.Path, default=DEFAULT_STYLE)
    args = ap.parse_args()

    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    web = out / "web"
    web.mkdir(parents=True, exist_ok=True)

    full = parse_full_data(args.src / "caba_48_barrios_oportunidades.html")
    geojson = build_geojson(full, args.src / "data" / "caba_geo_cache" / "barrios.geojson")
    (out / "caba_barrios.geojson").write_text(json.dumps(geojson, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    locales = load_locales(args.src / "data" / "locales.js")
    (out / "locales20.json").write_text(json.dumps(locales, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    build_native_styles(geojson, args.style, out)
    (web / "map.html").write_text(build_web_map_html(full, geojson, locales), encoding="utf-8")
    (web / "dynui.html").write_text(build_dynui_html(full), encoding="utf-8")

    prepare_photos(args.src / "fotos" / "cdp-3756", out)
    build_habilitacion_pdf(out / "habilitacion-3756.pdf")
    print("OK:")
    for p in sorted(out.rglob("*")):
        if p.is_file():
            print(f"  {p.relative_to(out)}  {p.stat().st_size} bytes")


if __name__ == "__main__":
    main()
