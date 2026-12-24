class_name SpatialMapLibreWindow
extends "res://scripts/ui/spatial_web_panel_3d.gd"
## Real interactive MapLibre GL JS 3D vector & satellite map window for MR.
##
## Runs MapLibre GL JS v5 inside the hardware-accelerated Android WebView
## (VirtualDisplay + Presentation on OpenXRCompositionLayerQuad), giving real
## OpenFreeMap Liberty 3D extruded buildings, Esri World Imagery satellite,
## Dark MR map, smooth flyTo navigation, Nominatim place search, 2D/3D pitch
## toggle, and 1-tap handoff to a tabletop 3D relief SpatialMapDiorama volume.

signal diorama_requested(latitude: float, longitude: float, place_name: String)

const MapGestureScript := preload("res://scripts/ui/project/map_gesture_controller.gd")
const MIN_ZOOM := 3.0
const MAX_ZOOM := 19.5
const MIN_PITCH := 0.0
const MAX_PITCH := 65.0
const PITCH_SNAP_DEG := 2.5

const DEFAULT_LAT := -34.6037
const DEFAULT_LON := -58.3816
const DEFAULT_ZOOM := 15.2
const DEFAULT_PITCH := 55.0
const DEFAULT_PLACE := "Buenos Aires"

const PRESET_PLACES := [
	{"name": "Buenos Aires", "lat": -34.6037, "lon": -58.3816, "zoom": 15.2, "pitch": 55.0},
	{"name": "Bariloche", "lat": -41.1335, "lon": -71.3103, "zoom": 13.5, "pitch": 58.0},
	{"name": "Tokyo", "lat": 35.6812, "lon": 139.7671, "zoom": 15.4, "pitch": 58.0},
	{"name": "París", "lat": 48.8584, "lon": 2.2945, "zoom": 15.4, "pitch": 55.0},
	{"name": "New York", "lat": 40.7484, "lon": -73.9857, "zoom": 15.4, "pitch": 58.0},
]

var _current_lat: float = DEFAULT_LAT
var _current_lon: float = DEFAULT_LON
var _current_zoom: float = DEFAULT_ZOOM
var _current_pitch: float = DEFAULT_PITCH
var _current_place: String = DEFAULT_PLACE
var _current_style: String = "liberty"
var _preset_idx: int = 0
var _map_loaded_html: bool = false

var _search_edit: LineEdit = null
var _style_btn: Button = null
var _tilt_btn: Button = null
var _map_menu: MenuButton = null


func _init() -> void:
	respect_preconfigured_size = true


func _ready() -> void:
	respect_preconfigured_size = true
	panel_size = Vector2(1.16, 0.74)
	native_surface_size = Vector2i(1408, 864)
	composition_mode = CompositionMode.ALPHA_OVERLAY
	super._ready()
	_customize_map_toolbar()
	call_deferred("_load_maplibre_html")


func _customize_map_toolbar() -> void:
	if _toolbar_container == null:
		return
	for child in _toolbar_container.get_children():
		_toolbar_container.remove_child(child)
		child.queue_free()
	_overflow_menu = null
	_back_btn = null
	_forward_btn = null
	_style_btn = null
	_tilt_btn = null

	var btn_theme: Theme = ThemeHelperScript.make_button_theme(Color(0.86, 0.90, 0.96, 1.0))
	var btn_h: float = TOOLBAR_BUTTON_MIN_H

	_search_edit = LineEdit.new()
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.custom_minimum_size = Vector2(200, btn_h)
	_search_edit.placeholder_text = "Buscar lugar (ej. Bariloche, París, Tokyo)..."
	_search_edit.tooltip_text = "Escribí un lugar y presioná Enter"
	_search_edit.text = _current_place
	_search_edit.add_theme_font_size_override("font_size", 16)
	_search_edit.text_submitted.connect(func(q: String) -> void: search_place(q))
	_toolbar_container.add_child(_search_edit)

	_map_menu = MenuButton.new()
	_map_menu.name = "MoreMenu"
	_map_menu.text = "⋯"
	_map_menu.tooltip_text = "Más acciones"
	_map_menu.theme = btn_theme
	_map_menu.focus_mode = Control.FOCUS_NONE
	_map_menu.custom_minimum_size = Vector2(52, btn_h)
	_map_menu.add_theme_font_size_override("font_size", 24)
	_map_menu.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var map_popup: PopupMenu = _map_menu.get_popup()
	map_popup.add_item("Siguiente ciudad", 0)
	map_popup.add_item("Cambiar estilo", 1)
	map_popup.add_item("2D / 3D", 2)
	map_popup.add_item("Rotar 45°", 3)
	map_popup.add_item("Zoom +", 4)
	map_popup.add_item("Zoom −", 5)
	map_popup.add_item("Relieve 3D", 6)
	map_popup.id_pressed.connect(_on_map_menu_id_pressed)
	_toolbar_container.add_child(_map_menu)


func _on_map_menu_id_pressed(id: int) -> void:
	match id:
		0:
			cycle_preset_place()
		1:
			cycle_style()
		2:
			toggle_3d_tilt()
		3:
			rotate_bearing()
		4:
			zoom_in()
		5:
			zoom_out()
		6:
			diorama_requested.emit(_current_lat, _current_lon, _current_place)


func _load_maplibre_html() -> void:
	_map_loaded_html = true
	var html: String = build_maplibre_html(_current_lat, _current_lon, _current_zoom, _current_pitch, _current_style)
	load_html(html, "Mapa 3D (%s)" % _current_place, "https://tiles.openfreemap.org/")


func fly_to(lat: float, lon: float, zoom_level: float = 15.2, pitch_deg: float = 55.0, label: String = "") -> void:
	_current_lat = lat
	_current_lon = lon
	_current_zoom = clampf(zoom_level, MIN_ZOOM, MAX_ZOOM)
	_current_pitch = clampf(pitch_deg, MIN_PITCH, MAX_PITCH)
	if not label.is_empty():
		_current_place = label
	if _search_edit != null and not label.is_empty():
		_search_edit.text = label
	_sync_tilt_button()
	if not _map_loaded_html:
		_load_maplibre_html()
		return
	eval_js("window.spatialMap && window.spatialMap.flyTo(%f, %f, %f, %f);" % [lat, lon, _current_zoom, _current_pitch])


func search_place(query: String) -> void:
	var q: String = query.strip_edges()
	if q.is_empty():
		return
	_current_place = q
	var escaped: String = JSON.stringify(q)
	eval_js("window.spatialMap && window.spatialMap.search(%s);" % escaped)


func set_map_style(style_id: String) -> void:
	_current_style = style_id
	if _style_btn != null:
		match style_id:
			"liberty":
				_style_btn.text = "3D Vector"
			"satellite":
				_style_btn.text = "Satélite"
			"dark":
				_style_btn.text = "Oscuro"
			"topo":
				_style_btn.text = "Topo"
	eval_js("window.spatialMap && window.spatialMap.setStyle(%s);" % JSON.stringify(style_id))


func cycle_style() -> void:
	var order: Array[String] = ["liberty", "satellite", "dark", "topo"]
	var idx: int = order.find(_current_style)
	var next_id: String = order[(idx + 1) % order.size()]
	set_map_style(next_id)


func cycle_preset_place() -> void:
	_preset_idx = (_preset_idx + 1) % PRESET_PLACES.size()
	var p: Dictionary = PRESET_PLACES[_preset_idx]
	fly_to(float(p["lat"]), float(p["lon"]), float(p["zoom"]), float(p["pitch"]), String(p["name"]))


func zoom_in() -> void:
	_current_zoom = clampf(_current_zoom + 1.2, MIN_ZOOM, MAX_ZOOM)
	eval_js("window.spatialMap && window.spatialMap.zoomBy(1.2);")


func zoom_out() -> void:
	_current_zoom = clampf(_current_zoom - 1.2, MIN_ZOOM, MAX_ZOOM)
	eval_js("window.spatialMap && window.spatialMap.zoomBy(-1.2);")


func toggle_3d_tilt() -> void:
	_current_pitch = 0.0 if _current_pitch > 20.0 else 58.0
	_sync_tilt_button()
	eval_js("window.spatialMap && window.spatialMap.setPitch(%f);" % _current_pitch)


func rotate_bearing() -> void:
	eval_js("window.spatialMap && window.spatialMap.rotateBy(45);")


func _sync_tilt_button() -> void:
	if _tilt_btn != null:
		_tilt_btn.text = "3D" if _current_pitch > 20.0 else "2D"


func _on_detail_expanded_changed(expanded: bool, reason: String) -> void:
	if _dwell_detail_card != null and is_instance_valid(_dwell_detail_card):
		_dwell_detail_card.anchor_left = 0.16
		_dwell_detail_card.anchor_right = 0.84
		_dwell_detail_card.anchor_top = 0.78
		_dwell_detail_card.anchor_bottom = 0.94
		_dwell_detail_card.offset_left = 0.0
		_dwell_detail_card.offset_right = 0.0
		_dwell_detail_card.offset_top = 0.0
		_dwell_detail_card.offset_bottom = 0.0
		_dwell_detail_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _dwell_detail_title != null:
		_dwell_detail_title.text = _current_place
	if _dwell_detail_body != null:
		_dwell_detail_body.text = "[color=#b2acba]%.4f, %.4f · zoom %.1f · pitch %.0f° · estilo %s[/color]" % [
			_current_lat, _current_lon, _current_zoom, _current_pitch, _current_style
		]
	_set_dwell_card_visible(expanded)
	detail_expanded_changed.emit(expanded, reason)


func pan_by_pixels(delta_px: Vector2) -> void:
	handle_map_gesture({"pan": delta_px})


func pitch_by(delta_deg: float) -> void:
	handle_map_gesture({"pitch": delta_deg})


func reset_pitch() -> void:
	handle_map_gesture({"reset_pitch": true})


func set_pitch(deg: float) -> void:
	_current_pitch = clampf(deg, MIN_PITCH, MAX_PITCH)
	_sync_tilt_button()
	eval_js("window.spatialMap && window.spatialMap.setPitch(%f);" % _current_pitch)


## Same gesture contract as ProjectMapLibreView.handle_map_gesture(); called by
## SpatialViewportBridge for hand gestures and pointer/thumbstick zoom.
func handle_map_gesture(gesture: Dictionary) -> bool:
	if gesture.is_empty():
		return false
	var handled: bool = false
	var payload: Dictionary = {}
	if bool(gesture.get("reset_pitch", false)):
		_current_pitch = 0.0
		payload["reset_pitch"] = true
		_sync_tilt_button()
		handled = true
	if gesture.has("zoom"):
		var z_v: Variant = gesture.get("zoom")
		if z_v is float or z_v is int:
			var dz: float = float(z_v)
			if not is_zero_approx(dz):
				_current_zoom = MapGestureScript.clamp_zoom(_current_zoom + dz)
				payload["zoom"] = dz
				handled = true
	if gesture.has("pitch") or gesture.has("pitch_deg"):
		var p_v: Variant = gesture.get("pitch", gesture.get("pitch_deg", 0.0))
		if p_v is float or p_v is int:
			var dp: float = float(p_v)
			if not is_zero_approx(dp):
				_current_pitch = MapGestureScript.snap_pitch(_current_pitch + dp)
				payload["pitch"] = dp
				_sync_tilt_button()
				handled = true
	if gesture.has("pan"):
		var pan_v: Variant = gesture.get("pan")
		if pan_v is Vector2:
			var pd: Vector2 = pan_v as Vector2
			if pd.length_squared() > 0.0001:
				payload["pan"] = {"x": pd.x, "y": pd.y}
				handled = true
	if not payload.is_empty():
		eval_js("window.spatialMapHandleGesture && window.spatialMapHandleGesture(%s);" % JSON.stringify(payload))
	return handled


func get_map_state() -> Dictionary:
	return {
		"latitude": _current_lat,
		"longitude": _current_lon,
		"zoom": _current_zoom,
		"pitch": _current_pitch,
		"place": _current_place,
		"style": _current_style,
	}


static func build_maplibre_html(lat: float, lon: float, zoom_level: float, pitch_deg: float, style_id: String) -> String:
	return """<!doctype html>
<html>
<head>
<meta charset="utf-8"/>
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no"/>
<link href="https://unpkg.com/maplibre-gl@5.1.0/dist/maplibre-gl.css" rel="stylesheet"/>
<script src="https://unpkg.com/maplibre-gl@5.1.0/dist/maplibre-gl.js"></script>
<style>
  html, body, #map { margin:0; padding:0; width:100%%; height:100%%; background:#0e1218; overflow:hidden; font-family:system-ui,-apple-system,sans-serif; }
  #hud {
    position:fixed; left:14px; bottom:14px; z-index:10;
    background:rgba(14,18,24,0.78); color:#eef3fa; border:1px solid rgba(255,255,255,0.20);
    border-radius:12px; padding:8px 12px; font-size:13px; backdrop-filter:blur(8px);
    pointer-events:none;
  }
</style>
</head>
<body>
<div id="map"></div>
<div id="hud">Cargando MapLibre 3D...</div>
<script>
const STYLES = {
  liberty: "https://tiles.openfreemap.org/styles/liberty",
  satellite: {
    version: 8,
    sources: {
      esri: {
        type: "raster",
        tiles: ["https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"],
        tileSize: 256,
        attribution: "Esri World Imagery"
      },
      labels: {
        type: "raster",
        tiles: ["https://basemaps.cartocdn.com/rastertiles/voyager_only_labels/{z}/{x}/{y}@2x.png"],
        tileSize: 256
      }
    },
    layers: [
      { id: "esri-sat", type: "raster", source: "esri" },
      { id: "carto-labels", type: "raster", source: "labels" }
    ]
  },
  dark: {
    version: 8,
    sources: {
      dark: {
        type: "raster",
        tiles: ["https://basemaps.cartocdn.com/dark_all/{z}/{x}/{y}@2x.png"],
        tileSize: 256,
        attribution: "CARTO"
      }
    },
    layers: [{ id: "dark-base", type: "raster", source: "dark" }]
  },
  topo: {
    version: 8,
    sources: {
      topo: {
        type: "raster",
        tiles: ["https://a.tile.opentopomap.org/{z}/{x}/{y}.png"],
        tileSize: 256,
        attribution: "OpenTopoMap"
      }
    },
    layers: [{ id: "topo-base", type: "raster", source: "topo" }]
  }
};

const hud = document.getElementById("hud");
const map = new maplibregl.Map({
  container: "map",
  style: STYLES[%s] || STYLES.liberty,
  center: [%f, %f],
  zoom: %f,
  pitch: %f,
  bearing: -18,
  antialias: true,
  minZoom: 3,
  maxZoom: 19.5,
  maxPitch: 65,
  dragRotate: false,
  pitchWithRotate: false
});

const MIN_ZOOM_V = 3.0;
const MAX_ZOOM_V = 19.5;
const MIN_PITCH_V = 0.0;
const MAX_PITCH_V = 65.0;
const PITCH_SNAP_V = 2.5;
function clampZoomV(v) { return Math.max(MIN_ZOOM_V, Math.min(MAX_ZOOM_V, v)); }
function clampPitchV(v) {
  const p = Math.max(MIN_PITCH_V, Math.min(MAX_PITCH_V, v));
  return p <= PITCH_SNAP_V ? 0 : p;
}

// Pointer gestures on top of MapLibre defaults:
//   left drag = pan (MapLibre dragPan), wheel = zoom (MapLibre scrollZoom),
//   right drag vertical = pitch, right click = reset pitch to 0,
//   Shift+wheel = pitch. Two-hand gestures arrive through spatialMapHandleGesture.
const mapCanvas = map.getCanvas();
mapCanvas.addEventListener("contextmenu", (ev) => ev.preventDefault());
let rightDrag = null;
let rightMoved = false;
let rightLastY = 0.0;
mapCanvas.addEventListener("mousedown", (ev) => {
  if (ev.button !== 2) return;
  ev.preventDefault();
  rightDrag = { x: ev.clientX, y: ev.clientY };
  rightMoved = false;
  rightLastY = ev.clientY;
});
window.addEventListener("mousemove", (ev) => {
  if (!rightDrag) return;
  if (!rightMoved && (Math.abs(ev.clientX - rightDrag.x) + Math.abs(ev.clientY - rightDrag.y) > 4)) rightMoved = true;
  if (!rightMoved) return;
  const dy = ev.clientY - rightLastY;
  rightLastY = ev.clientY;
  if (dy !== 0) map.easeTo({ pitch: clampPitchV(map.getPitch() - dy * 0.35), duration: 0 });
});
window.addEventListener("mouseup", (ev) => {
  if (ev.button !== 2 || !rightDrag) return;
  if (!rightMoved) map.easeTo({ pitch: 0, duration: 220 });
  rightDrag = null;
});
mapCanvas.addEventListener("wheel", (ev) => {
  if (!ev.shiftKey) return;
  ev.preventDefault();
  ev.stopImmediatePropagation();
  map.easeTo({ pitch: clampPitchV(map.getPitch() + (ev.deltaY < 0 ? 6 : -6)), duration: 60 });
}, { passive: false, capture: true });

function updateHud(label) {
  const c = map.getCenter();
  hud.textContent = (label ? label + " · " : "") + c.lat.toFixed(4) + ", " + c.lng.toFixed(4) + " · z" + map.getZoom().toFixed(1) + " · " + Math.round(map.getPitch()) + "°";
}
map.on("load", () => updateHud("MapLibre 3D"));
map.on("moveend", () => updateHud(""));

window.spatialMap = {
  _map: map,
  flyTo(lat, lon, z, p) {
    map.flyTo({ center: [lon, lat], zoom: clampZoomV(z ?? 15), pitch: clampPitchV(p ?? 55), duration: 1200 });
  },
  setStyle(id) {
    if (STYLES[id]) map.setStyle(STYLES[id]);
  },
  zoomBy(dz) {
    map.easeTo({ zoom: clampZoomV(map.getZoom() + dz), duration: 300 });
  },
  setPitch(p) {
    map.easeTo({ pitch: clampPitchV(p), duration: 400 });
  },
  rotateBy(db) {
    map.easeTo({ bearing: map.getBearing() + db, duration: 350 });
  },
  panBy(dx, dy) {
    map.panBy([dx, dy], { duration: 0 });
  },
  pitchBy(dp) {
    map.easeTo({ pitch: clampPitchV(map.getPitch() + dp), duration: 0 });
  },
  resetPitch() {
    map.easeTo({ pitch: 0, duration: 220 });
  },
  applyGesture(g) {
    if (!g) return;
    if (g.reset_pitch) map.easeTo({ pitch: 0, duration: 200 });
    if (typeof g.zoom === "number" && g.zoom !== 0) {
      map.easeTo({ zoom: clampZoomV(map.getZoom() + g.zoom), duration: 0 });
    }
    if (typeof g.pitch === "number" && g.pitch !== 0) {
      map.easeTo({ pitch: clampPitchV(map.getPitch() + g.pitch), duration: 0 });
    }
    if (g.pan && (g.pan.x || g.pan.y)) {
      map.panBy([g.pan.x, g.pan.y], { duration: 0 });
    }
  },
  async search(query) {
    hud.textContent = "Buscando " + query + "...";
    try {
      const r = await fetch("https://nominatim.openstreetmap.org/search?format=json&limit=1&q=" + encodeURIComponent(query));
      const arr = await r.json();
      if (arr && arr.length > 0) {
        const lat = parseFloat(arr[0].lat), lon = parseFloat(arr[0].lon);
        map.flyTo({ center: [lon, lat], zoom: 15.0, pitch: 55, duration: 1400 });
        updateHud(arr[0].display_name.split(",")[0]);
      } else {
        hud.textContent = "Sin resultados para " + query;
      }
    } catch (e) {
      hud.textContent = "Error buscando " + query;
    }
  }
};
window.spatialMapHandleGesture = function(g) {
  if (window.spatialMap && typeof window.spatialMap.applyGesture === "function") {
    window.spatialMap.applyGesture(g);
  }
};
</script>
</body>
</html>""" % [JSON.stringify(style_id), lon, lat, zoom_level, pitch_deg]
