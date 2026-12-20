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


func _ready() -> void:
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

	var btn_theme: Theme = ThemeHelperScript.make_button_theme(Color(0.86, 0.90, 0.96, 1.0))

	_mode_badge_lbl = Label.new()
	_mode_badge_lbl.text = "MAPA 3D"
	_mode_badge_lbl.add_theme_font_size_override("font_size", 14)
	_mode_badge_lbl.add_theme_color_override("font_color", Color(0.72, 0.88, 1.0, 0.98))
	_toolbar_container.add_child(_mode_badge_lbl)

	_search_edit = LineEdit.new()
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.custom_minimum_size = Vector2(200, TOOLBAR_BUTTON_MIN_H)
	_search_edit.placeholder_text = "Buscar lugar (ej. Bariloche, París, Tokyo)..."
	_search_edit.text = _current_place
	_search_edit.add_theme_font_size_override("font_size", 16)
	_search_edit.text_submitted.connect(func(q: String) -> void: search_place(q))
	_toolbar_container.add_child(_search_edit)

	var go_btn := Button.new()
	go_btn.text = "Ir"
	go_btn.theme = btn_theme
	go_btn.custom_minimum_size = Vector2(54, TOOLBAR_BUTTON_MIN_H)
	go_btn.focus_mode = Control.FOCUS_NONE
	go_btn.pressed.connect(func() -> void:
		if _search_edit != null:
			search_place(_search_edit.text)
	)
	_toolbar_container.add_child(go_btn)

	var next_city_btn := Button.new()
	next_city_btn.text = "🌍"
	next_city_btn.theme = btn_theme
	next_city_btn.custom_minimum_size = Vector2(54, TOOLBAR_BUTTON_MIN_H)
	next_city_btn.focus_mode = Control.FOCUS_NONE
	next_city_btn.tooltip_text = "Siguiente ciudad"
	next_city_btn.pressed.connect(cycle_preset_place)
	_toolbar_container.add_child(next_city_btn)

	_style_btn = Button.new()
	_style_btn.text = "3D Vector"
	_style_btn.theme = btn_theme
	_style_btn.custom_minimum_size = Vector2(118, TOOLBAR_BUTTON_MIN_H)
	_style_btn.focus_mode = Control.FOCUS_NONE
	_style_btn.pressed.connect(cycle_style)
	_toolbar_container.add_child(_style_btn)

	var zoom_in_btn := Button.new()
	zoom_in_btn.text = "＋"
	zoom_in_btn.theme = btn_theme
	zoom_in_btn.custom_minimum_size = Vector2(50, TOOLBAR_BUTTON_MIN_H)
	zoom_in_btn.focus_mode = Control.FOCUS_NONE
	zoom_in_btn.pressed.connect(zoom_in)
	_toolbar_container.add_child(zoom_in_btn)

	var zoom_out_btn := Button.new()
	zoom_out_btn.text = "－"
	zoom_out_btn.theme = btn_theme
	zoom_out_btn.custom_minimum_size = Vector2(50, TOOLBAR_BUTTON_MIN_H)
	zoom_out_btn.focus_mode = Control.FOCUS_NONE
	zoom_out_btn.pressed.connect(zoom_out)
	_toolbar_container.add_child(zoom_out_btn)

	_tilt_btn = Button.new()
	_tilt_btn.text = "3D"
	_tilt_btn.theme = btn_theme
	_tilt_btn.custom_minimum_size = Vector2(58, TOOLBAR_BUTTON_MIN_H)
	_tilt_btn.focus_mode = Control.FOCUS_NONE
	_tilt_btn.pressed.connect(toggle_3d_tilt)
	_toolbar_container.add_child(_tilt_btn)

	var rot_btn := Button.new()
	rot_btn.text = "↻"
	rot_btn.theme = btn_theme
	rot_btn.custom_minimum_size = Vector2(50, TOOLBAR_BUTTON_MIN_H)
	rot_btn.focus_mode = Control.FOCUS_NONE
	rot_btn.pressed.connect(rotate_bearing)
	_toolbar_container.add_child(rot_btn)

	var diorama_btn := Button.new()
	diorama_btn.text = "Relieve"
	diorama_btn.theme = btn_theme
	diorama_btn.custom_minimum_size = Vector2(92, TOOLBAR_BUTTON_MIN_H)
	diorama_btn.focus_mode = Control.FOCUS_NONE
	diorama_btn.pressed.connect(func() -> void:
		diorama_requested.emit(_current_lat, _current_lon, _current_place)
	)
	_toolbar_container.add_child(diorama_btn)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.theme = btn_theme
	close_btn.custom_minimum_size = Vector2(52, TOOLBAR_BUTTON_MIN_H)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(request_close)
	_toolbar_container.add_child(close_btn)


func _load_maplibre_html() -> void:
	_map_loaded_html = true
	var html: String = build_maplibre_html(_current_lat, _current_lon, _current_zoom, _current_pitch, _current_style)
	load_html(html, "Mapa 3D (%s)" % _current_place, "https://tiles.openfreemap.org/")


func fly_to(lat: float, lon: float, zoom_level: float = 15.2, pitch_deg: float = 55.0, label: String = "") -> void:
	_current_lat = lat
	_current_lon = lon
	_current_zoom = zoom_level
	_current_pitch = pitch_deg
	if not label.is_empty():
		_current_place = label
	if _search_edit != null and not label.is_empty():
		_search_edit.text = label
	if not _map_loaded_html:
		_load_maplibre_html()
		return
	eval_js("window.spatialMap && window.spatialMap.flyTo(%f, %f, %f, %f);" % [lat, lon, zoom_level, pitch_deg])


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
	_current_zoom = clampf(_current_zoom + 1.2, 2.0, 19.5)
	eval_js("window.spatialMap && window.spatialMap.zoomBy(1.2);")


func zoom_out() -> void:
	_current_zoom = clampf(_current_zoom - 1.2, 2.0, 19.5)
	eval_js("window.spatialMap && window.spatialMap.zoomBy(-1.2);")


func toggle_3d_tilt() -> void:
	_current_pitch = 0.0 if _current_pitch > 20.0 else 58.0
	if _tilt_btn != null:
		_tilt_btn.text = "3D" if _current_pitch > 20.0 else "2D"
	eval_js("window.spatialMap && window.spatialMap.setPitch(%f);" % _current_pitch)


func rotate_bearing() -> void:
	eval_js("window.spatialMap && window.spatialMap.rotateBy(45);")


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
  antialias: true
});
map.addControl(new maplibregl.NavigationControl({ visualizePitch: true }), "top-right");

function updateHud(label) {
  const c = map.getCenter();
  hud.textContent = (label ? label + " · " : "") + c.lat.toFixed(4) + ", " + c.lng.toFixed(4) + " · z" + map.getZoom().toFixed(1) + " · " + Math.round(map.getPitch()) + "°";
}
map.on("load", () => updateHud("MapLibre 3D"));
map.on("moveend", () => updateHud(""));

window.spatialMap = {
  flyTo(lat, lon, z, p) {
    map.flyTo({ center: [lon, lat], zoom: z || 15, pitch: p ?? 55, duration: 1200 });
  },
  setStyle(id) {
    if (STYLES[id]) map.setStyle(STYLES[id]);
  },
  zoomBy(dz) {
    map.easeTo({ zoom: Math.max(2, Math.min(19.5, map.getZoom() + dz)), duration: 300 });
  },
  setPitch(p) {
    map.easeTo({ pitch: p, duration: 400 });
  },
  rotateBy(db) {
    map.easeTo({ bearing: map.getBearing() + db, duration: 350 });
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
</script>
</body>
</html>""" % [JSON.stringify(style_id), lon, lat, zoom_level, pitch_deg]
