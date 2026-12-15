class_name SpatialSettingsManager
extends RefCounted
## Central Live JSON engine & bilingual voice/tool controller for all XR,
## hand tracking, interaction rules, visuals, audio, and workspace settings.
## Persists a live editable JSON profile in user://live_interaction_profile.json
## (mirrored on Android) with hot-reload polling and model-driven patching.

signal settings_changed(changed_keys: PackedStringArray, snapshot: Dictionary)
signal live_json_updated(changed_keys: PackedStringArray, document: Dictionary, actor: String)

const SETTINGS_PATH := "user://spatial_settings.json"
const LIVE_JSON_PATH := "user://live_interaction_profile.json"
const ANDROID_MIRROR_PATH := "/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/live_interaction_profile.json"

const DEFAULT_RIGHT_HAND_GAUGES: Array = [
	"pinch_sensitivity",
	"grip_sensitivity",
	"pointer_smoothing",
	"pinch_lock_strength",
	"pinch_drag_threshold_cm",
	"hand_skeleton_opacity",
	"direct_grab_radius_cm",
	"audio_volume",
]

const DEFAULT_LEFT_PALM_ACTIONS: Array = [
	"voice",
	"settings",
	"recenter",
	"toggle_mr",
	"spawn_note",
]

const RULE_SPECS := {
	"bimanual_scale_enabled": {
		"type": "bool",
		"default": true,
		"label_es": "Escalado Bimanual",
		"category": "Reglas XR",
	},
	"bimanual_rotate_enabled": {
		"type": "bool",
		"default": true,
		"label_es": "Rotación Bimanual",
		"category": "Reglas XR",
	},
	"direct_poke_priority": {
		"type": "bool",
		"default": true,
		"label_es": "Prioridad Toque Directo",
		"category": "Reglas XR",
	},
	"thumbstick_depth_speed": {
		"type": "float",
		"default": 1.6,
		"min": 0.4,
		"max": 4.0,
		"step": 0.3,
		"unit": "m/s",
		"label_es": "Velocidad Profundidad",
		"category": "Reglas XR",
	},
	"panel_drag_yaw_follow_speed": {
		"type": "float",
		"default": 6.0,
		"min": 1.0,
		"max": 14.0,
		"step": 1.5,
		"unit": "x",
		"label_es": "Giro Al Mover Ventana",
		"category": "Reglas XR",
	},
	"panel_wall_snap_offset_cm": {
		"type": "float",
		"default": 4.5,
		"min": 1.5,
		"max": 12.0,
		"step": 1.0,
		"unit": "cm",
		"label_es": "Separación Pared",
		"category": "Reglas XR",
	},
	"hover_elevation_mm": {
		"type": "float",
		"default": 8.0,
		"min": 0.0,
		"max": 20.0,
		"step": 2.0,
		"unit": "mm",
		"label_es": "Elevación Al Apuntar",
		"category": "Reglas XR",
	},
	"focus_dim_alpha": {
		"type": "float",
		"default": 0.82,
		"min": 0.45,
		"max": 1.00,
		"step": 0.06,
		"unit": "%",
		"label_es": "Brillo Ventanas Inactivas",
		"category": "Reglas XR",
	},
	"palm_menu_grace_sec": {
		"type": "float",
		"default": 0.35,
		"min": 0.10,
		"max": 1.50,
		"step": 0.10,
		"unit": "s",
		"label_es": "Retención Menú Palma",
		"category": "Reglas XR",
	},
	"right_hand_gauges": {
		"type": "array",
		"default": DEFAULT_RIGHT_HAND_GAUGES,
		"label_es": "Gauges Mano Derecha",
		"category": "Reglas XR",
	},
	"left_palm_actions": {
		"type": "array",
		"default": DEFAULT_LEFT_PALM_ACTIONS,
		"label_es": "Acciones Palma Izquierda",
		"category": "Reglas XR",
	},
	"max_generative_parts": {
		"type": "int",
		"default": 8,
		"min": 1,
		"max": 20,
		"step": 1,
		"label_es": "Máx. Partes Generativas",
		"category": "Reglas XR",
	},
	"default_volume_scale": {
		"type": "float",
		"default": 1.0,
		"min": 0.4,
		"max": 2.0,
		"step": 0.1,
		"unit": "x",
		"label_es": "Escala Volumen 3D",
		"category": "Reglas XR",
	},
	"auto_tabletop_snap": {
		"type": "bool",
		"default": false,
		"label_es": "Snap Automático a Mesa",
		"category": "Reglas XR",
	},
	"openscad_sidecar_url": {
		"type": "string",
		"default": "http://127.0.0.1:4120",
		"label_es": "URL Sidecar OpenSCAD",
		"category": "Reglas XR",
	},
	"dominant_hand": {
		"type": "enum",
		"values": ["right", "left"],
		"default": "right",
		"label_es": "Mano Dominante",
		"category": "Reglas XR",
	},
	"one_handed_mode": {
		"type": "bool",
		"default": false,
		"label_es": "Modo Una Mano",
		"category": "Reglas XR",
	},
	"targeting_priority": {
		"type": "enum",
		"values": ["pointer", "gaze"],
		"default": "pointer",
		"label_es": "Prioridad Apuntado",
		"category": "Reglas XR",
	},
	"mesh_scan_query_ms": {
		"type": "int",
		"default": 300,
		"min": 120,
		"max": 1000,
		"step": 50,
		"unit": "ms",
		"label_es": "Intervalo Query Mesh",
		"category": "Reglas XR",
	},
	"mesh_auto_freeze_sec": {
		"type": "float",
		"default": 12.0,
		"min": 5.0,
		"max": 30.0,
		"step": 1.0,
		"unit": "s",
		"label_es": "Auto-Freeze Escaneo",
		"category": "Reglas XR",
	},
	"pinch_release_debounce_ms": {
		"type": "int",
		"default": 75,
		"min": 20,
		"max": 150,
		"step": 5,
		"unit": "ms",
		"label_es": "Debounce Soltar Pinza",
		"category": "Reglas XR",
	},
	"snap_capture_cm": {
		"type": "float",
		"default": 10.0,
		"min": 5.0,
		"max": 18.0,
		"step": 1.0,
		"unit": "cm",
		"label_es": "Radio Captura Snap",
		"category": "Reglas XR",
	},
	"snap_detach_cm": {
		"type": "float",
		"default": 22.0,
		"min": 14.0,
		"max": 35.0,
		"step": 2.0,
		"unit": "cm",
		"label_es": "Radio Despegue Snap",
		"category": "Reglas XR",
	},
	"web_composition_mode": {
		"type": "enum",
		"values": ["hole_punch", "alpha_overlay"],
		"default": "hole_punch",
		"label_es": "Composición Quad Web",
		"category": "Reglas XR",
	},
	"pinch_aim_latch_enabled": {
		"type": "bool",
		"default": true,
		"label": "Bloqueo puntero al pellizcar",
		"label_es": "Bloqueo puntero al pellizcar",
		"category": "Reglas XR",
	},
	"indirect_aim_mode": {
		"type": "enum",
		"default": "hand_ray",
		"options": ["hand_ray", "head_hand_t2i"],
		"label": "Modo rayo indirecto",
		"label_es": "Modo rayo indirecto",
		"category": "Reglas XR",
	},
	"microgestures_enabled": {
		"type": "bool",
		"default": true,
		"label": "Microgestos pulgar-índice",
		"label_es": "Microgestos pulgar-índice",
		"category": "Reglas XR",
	},
	"orbit_shell_windows": {
		"type": "bool",
		"default": true,
		"label": "Ventanas en órbita esférica",
		"label_es": "Ventanas en órbita esférica",
		"category": "Reglas XR",
	},
	"spatial_ai_tier": {
		"type": "enum",
		"default": "hybrid_lan",
		"options": ["local_os", "local_npu", "hybrid_lan", "cloud_gemini"],
		"label": "Nivel IA espacial",
		"label_es": "Nivel IA espacial",
		"category": "Reglas XR",
	},
	"spatial_lan_url": {
		"type": "string",
		"default": "",
		"label": "URL servidor PC-LAN",
		"label_es": "URL servidor PC-LAN",
		"category": "Reglas XR",
	},
}

const SETTING_SPECS := {
	"pinch_sensitivity": {
		"type": "float",
		"default": 1.00,
		"min": 0.30,
		"max": 2.00,
		"step": 0.20,
		"unit": "x",
		"label_es": "Sensibilidad Pinza",
		"category": "Manos",
	},
	"grip_sensitivity": {
		"type": "float",
		"default": 1.00,
		"min": 0.30,
		"max": 2.00,
		"step": 0.20,
		"unit": "x",
		"label_es": "Sensibilidad Agarre/Puño",
		"category": "Manos",
	},
	"pinch_drag_threshold_cm": {
		"type": "float",
		"default": 2.2,
		"min": 0.8,
		"max": 6.0,
		"step": 0.5,
		"unit": "cm",
		"label_es": "Umbral Arrastre Pinza",
		"category": "Manos",
	},
	"direct_grab_radius_cm": {
		"type": "float",
		"default": 14.0,
		"min": 6.0,
		"max": 28.0,
		"step": 3.0,
		"unit": "cm",
		"label_es": "Radio Agarre Directo",
		"category": "Manos",
	},
	"near_field_poke_cm": {
		"type": "float",
		"default": 1.2,
		"min": 0.5,
		"max": 3.5,
		"step": 0.4,
		"unit": "cm",
		"label_es": "Profundidad Toque Directo",
		"category": "Manos",
	},
	"pointer_smoothing": {
		"type": "float",
		"default": 0.50,
		"min": 0.00,
		"max": 1.00,
		"step": 0.15,
		"unit": "%",
		"label_es": "Suavizado Puntero",
		"category": "Puntero",
	},
	"pinch_lock_strength": {
		"type": "float",
		"default": 0.70,
		"min": 0.00,
		"max": 1.00,
		"step": 0.15,
		"unit": "%",
		"label_es": "Bloqueo Pinch-Lock",
		"category": "Puntero",
	},
	"ray_visible": {
		"type": "bool",
		"default": true,
		"label_es": "Rayo Láser",
		"category": "Puntero",
	},
	"reticle_visible": {
		"type": "bool",
		"default": true,
		"label_es": "Retícula Puntero",
		"category": "Puntero",
	},
	"near_field_enabled": {
		"type": "bool",
		"default": true,
		"label_es": "Toque Directo Dedo",
		"category": "Interacción",
	},
	"palm_menu_enabled": {
		"type": "bool",
		"default": true,
		"label_es": "Menú Palma Izquierda",
		"category": "Interacción",
	},
	"palm_menu_hold_sec": {
		"type": "float",
		"default": 0.45,
		"min": 0.15,
		"max": 1.50,
		"step": 0.15,
		"unit": "s",
		"label_es": "Tiempo Menú Palma",
		"category": "Interacción",
	},
	"bimanual_auto_recenter": {
		"type": "bool",
		"default": false,
		"label_es": "Auto-Recentro Bimanual",
		"category": "Interacción",
	},
	"haptic_strength": {
		"type": "float",
		"default": 1.00,
		"min": 0.00,
		"max": 1.50,
		"step": 0.25,
		"unit": "%",
		"label_es": "Vibración Háptica",
		"category": "Interacción",
	},
	"hand_skeleton_opacity": {
		"type": "float",
		"default": 1.00,
		"min": 0.00,
		"max": 1.50,
		"step": 0.25,
		"unit": "%",
		"label_es": "Opacidad Esqueleto Manos",
		"category": "Visual",
	},
	"grab_bar_visible": {
		"type": "bool",
		"default": true,
		"label_es": "Barra Inferior Ventanas",
		"category": "Visual",
	},
	"panel_wall_snap": {
		"type": "bool",
		"default": true,
		"label_es": "Snap a Paredes",
		"category": "Ventanas",
	},
	"panel_auto_face_user": {
		"type": "bool",
		"default": true,
		"label_es": "Auto-Orientar Ventanas",
		"category": "Ventanas",
	},
	"reduced_motion": {
		"type": "bool",
		"default": false,
		"label_es": "Movimiento Reducido",
		"category": "Confort",
	},
	"passthrough_enabled": {
		"type": "bool",
		"default": true,
		"label_es": "Passthrough Realidad Mixta",
		"category": "Realidad Mixta",
	},
	"room_mesh_mode": {
		"type": "enum",
		"values": ["occlusion", "wireframe", "neon"],
		"default": "occlusion",
		"label_es": "Visual Malla Habitación",
		"category": "Realidad Mixta",
	},
	"audio_volume": {
		"type": "float",
		"default": 1.00,
		"min": 0.00,
		"max": 1.50,
		"step": 0.20,
		"unit": "%",
		"label_es": "Volumen Efectos SFX",
		"category": "Audio",
	},
	"audio_muted": {
		"type": "bool",
		"default": false,
		"label_es": "Silenciar Efectos SFX",
		"category": "Audio",
	},
	"mic_vad_threshold": {
		"type": "float",
		"default": 0.035,
		"min": 0.010,
		"max": 0.150,
		"step": 0.010,
		"unit": "",
		"label_es": "Umbral Micrófono VAD",
		"category": "Audio",
	},
	"mic_silence_timeout_sec": {
		"type": "float",
		"default": 1.2,
		"min": 0.4,
		"max": 3.0,
		"step": 0.2,
		"unit": "s",
		"label_es": "Pausa Silencio Mic",
		"category": "Audio",
	},
}

const PRESETS := {
	"preciso": {
		"pinch_sensitivity": 0.78,
		"grip_sensitivity": 0.85,
		"pointer_smoothing": 0.82,
		"pinch_lock_strength": 0.92,
		"pinch_drag_threshold_cm": 3.2,
		"direct_grab_radius_cm": 12.0,
	},
	"balanceado": {
		"pinch_sensitivity": 1.00,
		"grip_sensitivity": 1.00,
		"pinch_drag_threshold_cm": 2.2,
		"direct_grab_radius_cm": 14.0,
		"near_field_poke_cm": 1.2,
		"pointer_smoothing": 0.50,
		"pinch_lock_strength": 0.70,
		"ray_visible": true,
		"reticle_visible": true,
		"near_field_enabled": true,
		"palm_menu_enabled": true,
		"hand_skeleton_opacity": 1.00,
		"grab_bar_visible": true,
		"panel_wall_snap": true,
		"panel_auto_face_user": true,
		"reduced_motion": false,
	},
	"rapido": {
		"pinch_sensitivity": 1.35,
		"grip_sensitivity": 1.30,
		"pointer_smoothing": 0.20,
		"pinch_lock_strength": 0.40,
		"pinch_drag_threshold_cm": 1.4,
		"direct_grab_radius_cm": 18.0,
	},
	"minimalista": {
		"hand_skeleton_opacity": 0.00,
		"ray_visible": false,
		"reticle_visible": true,
		"grab_bar_visible": true,
		"passthrough_enabled": true,
	},
	"accesible": {
		"pinch_sensitivity": 1.45,
		"grip_sensitivity": 1.40,
		"pointer_smoothing": 0.75,
		"pinch_lock_strength": 0.85,
		"direct_grab_radius_cm": 20.0,
		"reduced_motion": true,
	},
}

const SPANISH_NUMBERS := {
	"cero": 0.0,
	"uno": 1.0,
	"una": 1.0,
	"dos": 2.0,
	"tres": 3.0,
	"cuatro": 4.0,
	"cinco": 5.0,
	"seis": 6.0,
	"siete": 7.0,
	"ocho": 8.0,
	"nueve": 9.0,
	"diez": 10.0,
	"quince": 15.0,
	"veinte": 20.0,
	"veinticinco": 25.0,
	"treinta": 30.0,
	"cuarenta": 40.0,
	"cincuenta": 50.0,
	"sesenta": 60.0,
	"setenta": 70.0,
	"ochenta": 80.0,
	"noventa": 90.0,
	"cien": 100.0,
	"ciento": 100.0,
	"mitad": 50.0,
	"medio": 50.0,
}

var _values: Dictionary = {}
var _rules: Dictionary = {}
var _profile_name: String = "balanceado"
var _updated_by: String = "default"
var _last_model_note: String = ""
var _history: Array[Dictionary] = []
var _last_saved_mtime: int = 0
var _last_mirror_mtime: int = 0
var _last_saved_hash: int = 0
var _last_mirror_hash: int = 0


func _init(auto_load: bool = true) -> void:
	_apply_defaults_in_memory()
	if auto_load:
		if not load_settings(LIVE_JSON_PATH):
			save_settings(LIVE_JSON_PATH)


func _apply_defaults_in_memory() -> void:
	_values.clear()
	for key_var in SETTING_SPECS.keys():
		var key: String = str(key_var)
		var spec: Dictionary = SETTING_SPECS[key]
		_values[key] = spec["default"]
	_rules.clear()
	for r_var in RULE_SPECS.keys():
		var r_key: String = str(r_var)
		var r_spec: Dictionary = RULE_SPECS[r_key]
		var def_v: Variant = r_spec["default"]
		_rules[r_key] = (def_v as Array).duplicate(true) if def_v is Array else def_v
	_profile_name = "balanceado"
	_updated_by = "default"
	_last_model_note = ""


static func get_spec(key: String) -> Dictionary:
	if SETTING_SPECS.has(key):
		return SETTING_SPECS[key]
	if RULE_SPECS.has(key):
		return RULE_SPECS[key]
	return {}


static func is_setting_key(key: String) -> bool:
	return SETTING_SPECS.has(key)


static func is_rule_key(key: String) -> bool:
	return RULE_SPECS.has(key)


func load_settings(path: String = LIVE_JSON_PATH) -> bool:
	var candidate: String = path
	if candidate == LIVE_JSON_PATH:
		var user_mtime: int = int(FileAccess.get_modified_time(LIVE_JSON_PATH)) if FileAccess.file_exists(LIVE_JSON_PATH) else 0
		var mirror_mtime: int = 0
		if OS.get_name() == "Android" and FileAccess.file_exists(ANDROID_MIRROR_PATH):
			mirror_mtime = int(FileAccess.get_modified_time(ANDROID_MIRROR_PATH))
		if mirror_mtime > user_mtime:
			candidate = ANDROID_MIRROR_PATH
		elif not FileAccess.file_exists(LIVE_JSON_PATH) and FileAccess.file_exists(SETTINGS_PATH):
			candidate = SETTINGS_PATH
	if candidate.is_empty() or not FileAccess.file_exists(candidate):
		return false
	var raw_txt: String = FileAccess.get_file_as_string(candidate)
	if raw_txt.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(raw_txt)
	if not (parsed is Dictionary):
		return false
	_apply_loaded_document(parsed as Dictionary)
	if FileAccess.file_exists(LIVE_JSON_PATH):
		_last_saved_mtime = int(FileAccess.get_modified_time(LIVE_JSON_PATH))
		_last_saved_hash = FileAccess.get_file_as_string(LIVE_JSON_PATH).hash()
	if OS.get_name() == "Android" and FileAccess.file_exists(ANDROID_MIRROR_PATH):
		_last_mirror_mtime = int(FileAccess.get_modified_time(ANDROID_MIRROR_PATH))
		_last_mirror_hash = FileAccess.get_file_as_string(ANDROID_MIRROR_PATH).hash()
	return true


func _apply_loaded_document(data: Dictionary) -> Array[String]:
	var changed: Array[String] = []
	var settings_src: Dictionary = data.get("settings", {}) if data.get("settings", null) is Dictionary else data
	for key_var in settings_src.keys():
		var key: String = str(key_var)
		if SETTING_SPECS.has(key):
			var coerced: Variant = _coerce_value(key, settings_src[key_var])
			if _values_differ(key, _values.get(key, null), coerced):
				changed.append(key)
			_values[key] = coerced

	var rules_src: Dictionary = data.get("interaction_rules", {}) if data.get("interaction_rules", null) is Dictionary else {}
	for r_var in rules_src.keys():
		var r_key: String = str(r_var)
		if RULE_SPECS.has(r_key):
			var coerced_r: Variant = _coerce_value(r_key, rules_src[r_var])
			if _values_differ(r_key, _rules.get(r_key, null), coerced_r):
				changed.append(r_key)
			_rules[r_key] = coerced_r
	# Also allow flat rule keys on patch/legacy imports
	for flat_r in RULE_SPECS.keys():
		var fr_key: String = str(flat_r)
		if not rules_src.has(fr_key) and data.has(fr_key):
			var coerced_fr: Variant = _coerce_value(fr_key, data[fr_key])
			if _values_differ(fr_key, _rules.get(fr_key, null), coerced_fr):
				changed.append(fr_key)
			_rules[fr_key] = coerced_fr

	if data.has("profile_name") and not str(data["profile_name"]).strip_edges().is_empty():
		_profile_name = str(data["profile_name"]).strip_edges()
	if data.has("updated_by") and not str(data["updated_by"]).strip_edges().is_empty():
		_updated_by = str(data["updated_by"]).strip_edges()
	var adapt_var: Variant = data.get("adaptive_model", null)
	if adapt_var is Dictionary:
		var adapt: Dictionary = adapt_var
		if adapt.has("last_note"):
			_last_model_note = str(adapt.get("last_note", ""))
		var hist_var: Variant = adapt.get("history", null)
		if hist_var is Array:
			_history.clear()
			for entry_v in (hist_var as Array):
				if entry_v is Dictionary:
					_history.append(entry_v as Dictionary)
			while _history.size() > 16:
				_history.pop_front()
	return changed


func save_settings(path: String = LIVE_JSON_PATH) -> bool:
	if path.is_empty():
		return false
	var json_str: String = get_live_json_string(true)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(json_str)
	f.flush()
	if path == LIVE_JSON_PATH or path == SETTINGS_PATH:
		if FileAccess.file_exists(path):
			_last_saved_mtime = int(FileAccess.get_modified_time(path))
		_last_saved_hash = json_str.hash()
		if OS.get_name() == "Android":
			var mf: FileAccess = FileAccess.open(ANDROID_MIRROR_PATH, FileAccess.WRITE)
			if mf != null:
				mf.store_string(json_str)
				mf.flush()
				_last_mirror_mtime = int(FileAccess.get_modified_time(ANDROID_MIRROR_PATH))
				_last_mirror_hash = json_str.hash()
	return true


func poll_external_live_json(path: String = LIVE_JSON_PATH) -> Dictionary:
	var watch_path: String = ""
	var disk_mtime: int = 0
	var raw_txt: String = ""
	if FileAccess.file_exists(path):
		var m_main: int = int(FileAccess.get_modified_time(path))
		var main_txt: String = FileAccess.get_file_as_string(path)
		if m_main > _last_saved_mtime or (not main_txt.is_empty() and main_txt.hash() != _last_saved_hash):
			watch_path = path
			disk_mtime = m_main
			raw_txt = main_txt
	if OS.get_name() == "Android" and FileAccess.file_exists(ANDROID_MIRROR_PATH):
		var m_mir: int = int(FileAccess.get_modified_time(ANDROID_MIRROR_PATH))
		var mir_txt: String = FileAccess.get_file_as_string(ANDROID_MIRROR_PATH)
		if (m_mir > _last_mirror_mtime or (not mir_txt.is_empty() and mir_txt.hash() != _last_mirror_hash)) and m_mir >= disk_mtime:
			watch_path = ANDROID_MIRROR_PATH
			disk_mtime = m_mir
			raw_txt = mir_txt
	if watch_path.is_empty() or raw_txt.is_empty():
		return {"reloaded": false, "changed_keys": [], "summary": ""}

	var parsed: Variant = JSON.parse_string(raw_txt)
	if not (parsed is Dictionary):
		return {"reloaded": false, "changed_keys": [], "summary": ""}

	var changed: Array[String] = _apply_loaded_document(parsed as Dictionary)
	if watch_path == ANDROID_MIRROR_PATH:
		_last_mirror_mtime = disk_mtime
		_last_mirror_hash = raw_txt.hash()
		var synced_txt: String = get_live_json_string(true)
		var uf: FileAccess = FileAccess.open(LIVE_JSON_PATH, FileAccess.WRITE)
		if uf != null:
			uf.store_string(synced_txt)
			uf.flush()
			_last_saved_mtime = int(FileAccess.get_modified_time(LIVE_JSON_PATH))
			_last_saved_hash = synced_txt.hash()
	else:
		_last_saved_mtime = disk_mtime
		_last_saved_hash = raw_txt.hash()
		if OS.get_name() == "Android":
			var synced_m: String = get_live_json_string(true)
			var mf2: FileAccess = FileAccess.open(ANDROID_MIRROR_PATH, FileAccess.WRITE)
			if mf2 != null:
				mf2.store_string(synced_m)
				mf2.flush()
				_last_mirror_mtime = int(FileAccess.get_modified_time(ANDROID_MIRROR_PATH))
				_last_mirror_hash = synced_m.hash()

	if changed.is_empty():
		return {"reloaded": false, "changed_keys": [], "summary": ""}

	_updated_by = "live_json_file"
	_append_history("live_json_file", "Recarga externa desde %s" % watch_path.get_file(), changed)
	_emit_updates(changed, "live_json_file")
	return {
		"reloaded": true,
		"changed_keys": changed,
		"summary": "Live JSON recargado (%s)" % ", ".join(changed),
	}


func _append_history(actor: String, reason: String, changed: Array[String]) -> void:
	_updated_by = actor
	if not reason.is_empty():
		_last_model_note = reason
	_history.append({
		"ts": Time.get_datetime_string_from_system(),
		"actor": actor,
		"reason": reason,
		"changed": changed.duplicate(),
	})
	while _history.size() > 16:
		_history.pop_front()


func _emit_updates(changed_list: Array[String], actor: String) -> void:
	var packed := PackedStringArray()
	for k in changed_list:
		packed.append(k)
	# Snapshot carries interaction rules too: XRManager.apply_spatial_settings()
	# reads rule keys (dominant_hand, one_handed_mode, targeting_priority,
	# pinch_release_debounce_ms, ...) straight from this payload.
	var snapshot: Dictionary = get_all_settings()
	snapshot.merge(get_all_rules(), false)
	settings_changed.emit(packed, snapshot)
	live_json_updated.emit(packed, get_live_document(), actor)


func get_live_document() -> Dictionary:
	return {
		"schema_version": 1,
		"profile_name": _profile_name,
		"updated_by": _updated_by,
		"updated_at": Time.get_datetime_string_from_system(),
		"live_json_path": ANDROID_MIRROR_PATH if OS.get_name() == "Android" else LIVE_JSON_PATH,
		"settings": get_all_settings(),
		"interaction_rules": get_all_rules(),
		"adaptive_model": {
			"last_note": _last_model_note,
			"history": _history.duplicate(true),
		},
	}


func get_live_json_string(pretty: bool = true) -> String:
	var doc: Dictionary = get_live_document()
	return JSON.stringify(doc, "  ") if pretty else JSON.stringify(doc)


func get_all_rules() -> Dictionary:
	return _rules.duplicate(true)


func get_rule(key: String, fallback: Variant = null) -> Variant:
	if _rules.has(key):
		return _rules[key]
	if RULE_SPECS.has(key):
		var spec: Dictionary = RULE_SPECS[key]
		return spec.get("default", fallback)
	return fallback


func get_rule_float(key: String) -> float:
	var val: Variant = get_rule(key, 0.0)
	if val is float or val is int:
		return float(val)
	if val is bool:
		return 1.0 if bool(val) else 0.0
	return float(str(val))


func get_rule_bool(key: String) -> bool:
	var val: Variant = get_rule(key, false)
	if val is bool:
		return bool(val)
	if val is float or val is int:
		return float(val) != 0.0
	var s: String = str(val).strip_edges().to_lower()
	return s == "true" or s == "1" or s == "on" or s == "si"


func get_right_hand_gauges() -> Array[String]:
	var out: Array[String] = []
	var raw_var: Variant = get_rule("right_hand_gauges", DEFAULT_RIGHT_HAND_GAUGES)
	if raw_var is Array:
		for item_v in (raw_var as Array):
			var k: String = str(item_v).strip_edges()
			var rtype: String = str(RULE_SPECS[k].get("type", "")) if RULE_SPECS.has(k) else ""
			if (SETTING_SPECS.has(k) or (RULE_SPECS.has(k) and rtype != "array" and rtype != "string")) and not out.has(k):
				out.append(k)
	if out.is_empty():
		for dk in DEFAULT_RIGHT_HAND_GAUGES:
			out.append(str(dk))
	return out


func get_profile_name() -> String:
	return _profile_name


func get_last_actor() -> String:
	return _updated_by


func get_last_model_note() -> String:
	return _last_model_note


func get_setting(key: String, fallback: Variant = null) -> Variant:
	if _values.has(key):
		return _values[key]
	if _rules.has(key):
		return _rules[key]
	var spec: Dictionary = get_spec(key)
	if not spec.is_empty():
		return spec.get("default", fallback)
	return fallback


func get_float(key: String) -> float:
	var val: Variant = get_setting(key, 0.0)
	if val is float or val is int:
		return float(val)
	if val is bool:
		return 1.0 if bool(val) else 0.0
	return float(str(val))


func get_bool(key: String) -> bool:
	var val: Variant = get_setting(key, false)
	if val is bool:
		return bool(val)
	if val is float or val is int:
		return float(val) != 0.0
	var s: String = str(val).strip_edges().to_lower()
	return s == "true" or s == "1" or s == "on" or s == "si"


func get_string(key: String) -> String:
	return str(get_setting(key, ""))


func get_all_settings() -> Dictionary:
	return _values.duplicate(true)


func get_label(key: String) -> String:
	var spec: Dictionary = get_spec(key)
	if not spec.is_empty():
		return str(spec.get("label_es", key))
	return key


func format_value(key: String) -> String:
	var spec: Dictionary = get_spec(key)
	if spec.is_empty():
		return str(get_setting(key, ""))
	var t: String = str(spec.get("type", "float"))
	if t == "bool":
		return "Activado" if get_bool(key) else "Desactivado"
	if t == "enum":
		var v: String = get_string(key)
		match v:
			"occlusion":
				return "Oclusión MR"
			"wireframe":
				return "Wireframe"
			"neon":
				return "Neón"
			"right":
				return "Derecha"
			"left":
				return "Izquierda"
			"pointer":
				return "Puntero"
			"gaze":
				return "Mirada"
			"hole_punch":
				return "Hole Punch"
			"alpha_overlay":
				return "Alpha Overlay"
			"hand_ray":
				return "Rayo Mano"
			"head_hand_t2i":
				return "Cabeza + Mano (T2I)"
			"local_os":
				return "IA Local (OS)"
			"local_npu":
				return "IA NPU Local"
			"hybrid_lan":
				return "IA Híbrida PC-LAN"
			"cloud_gemini":
				return "IA Nube Gemini"
		return v
	if t == "array":
		var arr_v: Variant = get_setting(key, [])
		var arr_len: int = (arr_v as Array).size() if arr_v is Array else 0
		return "%d ítems" % arr_len
	if t == "string":
		return get_string(key)
	var unit: String = str(spec.get("unit", ""))
	if t == "int":
		var i_val: int = int(round(get_float(key)))
		if unit == "ms":
			return "%d ms" % i_val
		if unit.is_empty():
			return "%d" % i_val
		return "%d %s" % [i_val, unit]
	var num: float = get_float(key)
	if unit == "ms":
		return "%d ms" % int(round(num))
	if unit == "%":
		return "%d%%" % int(round(num * 100.0))
	if unit == "x":
		return "%.2fx" % num
	if unit == "cm":
		return "%.1f cm" % num
	if unit == "mm":
		return "%.0f mm" % num
	if unit == "m/s":
		return "%.1f m/s" % num
	if unit == "s":
		return "%.2f s" % num
	return "%.3f" % num


func set_rule(key: String, value: Variant, persist: bool = true, actor: String = "user") -> Dictionary:
	return set_setting(key, value, persist, actor)


func set_right_hand_gauges(gauge_keys: Array, persist: bool = true, actor: String = "user") -> Dictionary:
	return set_setting("right_hand_gauges", gauge_keys, persist, actor)


func set_setting(key: String, value: Variant, persist: bool = true, actor: String = "user") -> Dictionary:
	var spec: Dictionary = get_spec(key)
	if spec.is_empty():
		return {"ok": false, "changed": false, "summary": "Ajuste desconocido: %s" % key}
	var coerced: Variant = _coerce_value(key, value)
	var is_rule := RULE_SPECS.has(key)
	var prev: Variant = _rules.get(key, null) if is_rule else _values.get(key, null)
	var changed: bool = _values_differ(key, prev, coerced)
	if is_rule:
		_rules[key] = coerced
	else:
		_values[key] = coerced
	_append_history(actor, "", [key])
	if persist:
		save_settings()
	_emit_updates([key], actor)
	var summary: String = "%s: %s" % [get_label(key), format_value(key)]
	return {
		"ok": true,
		"changed": changed,
		"key": key,
		"value": coerced,
		"changed_keys": [key],
		"summary": summary,
		"settings": get_all_settings(),
		"interaction_rules": get_all_rules(),
		"live_document": get_live_document(),
	}


func step_setting(key: String, direction: int, steps: int = 1, persist: bool = true, actor: String = "user") -> Dictionary:
	var spec: Dictionary = get_spec(key)
	if spec.is_empty():
		return {"ok": false, "changed": false, "summary": "Ajuste desconocido: %s" % key}
	var t: String = str(spec.get("type", "float"))
	if t == "bool":
		return set_setting(key, direction > 0, persist, actor)
	if t == "enum":
		var vals_var: Variant = spec.get("options", null)
		if vals_var == null:
			vals_var = spec.get("values", [])
		var vals: Array = (vals_var as Array) if vals_var is Array else []
		if vals.is_empty():
			return {"ok": false, "changed": false, "summary": "Sin opciones"}
		var idx: int = vals.find(get_string(key))
		if idx < 0:
			idx = 0
		var next_idx: int = (idx + (1 if direction >= 0 else -1) * maxi(steps, 1) + vals.size() * 4) % vals.size()
		return set_setting(key, str(vals[next_idx]), persist, actor)
	var cur: float = get_float(key)
	var step_sz: float = float(spec.get("step", 0.1)) * float(maxi(steps, 1))
	var next_val: float = cur + (step_sz if direction >= 0 else -step_sz)
	return set_setting(key, next_val, persist, actor)


func apply_settings_patch(patch: Dictionary, persist: bool = true, summary_prefix: String = "", actor: String = "user") -> Dictionary:
	var changed_list: Array[String] = []
	var touched_keys: Array[String] = []
	for key_var in patch.keys():
		var key: String = str(key_var)
		if get_spec(key).is_empty():
			continue
		touched_keys.append(key)
		var coerced: Variant = _coerce_value(key, patch[key_var])
		var is_rule := RULE_SPECS.has(key)
		var prev: Variant = _rules.get(key, null) if is_rule else _values.get(key, null)
		if _values_differ(key, prev, coerced) or (is_rule and not _rules.has(key)) or (not is_rule and not _values.has(key)):
			changed_list.append(key)
		if is_rule:
			_rules[key] = coerced
		else:
			_values[key] = coerced
	_append_history(actor, summary_prefix, changed_list if not changed_list.is_empty() else touched_keys)
	if persist:
		save_settings()
	if not touched_keys.is_empty():
		_emit_updates(changed_list if not changed_list.is_empty() else touched_keys, actor)

	var parts: Array[String] = []
	for ks in touched_keys:
		parts.append("%s %s" % [get_label(ks), format_value(ks)])
	var desc: String = ", ".join(parts)
	if not summary_prefix.is_empty():
		desc = "%s (%s)" % [summary_prefix, desc] if not desc.is_empty() else summary_prefix
	return {
		"ok": true,
		"changed": not changed_list.is_empty(),
		"changed_keys": changed_list,
		"summary": desc,
		"settings": get_all_settings(),
		"interaction_rules": get_all_rules(),
		"live_document": get_live_document(),
	}


## Explicit alias for patching interaction rules/settings from a dictionary.
func apply_rules_patch(patch: Dictionary, persist: bool = true, summary_prefix: String = "", actor: String = "user") -> Dictionary:
	return apply_settings_patch(patch, persist, summary_prefix, actor)


func apply_live_json_patch(patch_or_json: Variant, persist: bool = true, actor: String = "model", reason: String = "") -> Dictionary:
	var patch_dict: Dictionary = {}
	if patch_or_json is Dictionary:
		patch_dict = patch_or_json as Dictionary
	elif patch_or_json is String:
		var parsed: Variant = JSON.parse_string(str(patch_or_json))
		if parsed is Dictionary:
			patch_dict = parsed as Dictionary
	if patch_dict.is_empty():
		return {"ok": false, "handled": false, "changed_keys": [], "summary": "JSON patch vacío o inválido"}

	if patch_dict.has("live_json_patch") and patch_dict["live_json_patch"] is Dictionary:
		patch_dict = patch_dict["live_json_patch"] as Dictionary

	var note: String = str(patch_dict.get("reason", reason)).strip_edges()
	if bool(patch_dict.get("reset", false)):
		return reset_defaults(persist, actor)

	var flat_patch: Dictionary = {}
	var s_sub: Variant = patch_dict.get("settings", null)
	if s_sub is Dictionary:
		for sk_v in (s_sub as Dictionary).keys():
			var sk: String = str(sk_v)
			if SETTING_SPECS.has(sk):
				flat_patch[sk] = (s_sub as Dictionary)[sk_v]
	var r_sub: Variant = patch_dict.get("interaction_rules", null)
	if r_sub is Dictionary:
		for rk_v in (r_sub as Dictionary).keys():
			var rk: String = str(rk_v)
			if RULE_SPECS.has(rk):
				flat_patch[rk] = (r_sub as Dictionary)[rk_v]
	for top_k_v in patch_dict.keys():
		var top_k: String = str(top_k_v)
		if SETTING_SPECS.has(top_k) or RULE_SPECS.has(top_k):
			flat_patch[top_k] = patch_dict[top_k_v]

	var preset_arg: String = str(patch_dict.get("preset", "")).strip_edges()
	var resolved_preset: String = _resolve_preset_key(preset_arg) if not preset_arg.is_empty() else ""
	var preset_summary: String = ""
	if not resolved_preset.is_empty() and PRESETS.has(resolved_preset):
		_profile_name = resolved_preset
		var p_dict: Dictionary = PRESETS[_profile_name]
		for pk_v in p_dict.keys():
			var pk: String = str(pk_v)
			if not flat_patch.has(pk):
				flat_patch[pk] = p_dict[pk_v]
		preset_summary = "Perfil %s" % _profile_name.capitalize()
	elif patch_dict.has("profile_name") and not str(patch_dict["profile_name"]).strip_edges().is_empty():
		var raw_pn: String = str(patch_dict["profile_name"]).strip_edges()
		var resolved_pn: String = _resolve_preset_key(raw_pn)
		_profile_name = resolved_pn if not resolved_pn.is_empty() else raw_pn.to_lower()

	var prefix: String = note if not note.is_empty() else preset_summary
	var res: Dictionary = apply_settings_patch(flat_patch, persist, prefix, actor)
	res["handled"] = true
	res["live_document"] = get_live_document()
	return res


static func _resolve_preset_key(preset_name: String) -> String:
	var norm: String = normalize_text(preset_name)
	if norm.is_empty():
		return ""
	if norm.contains("precis") or norm.contains("fino") or norm.contains("fine") or norm.contains("quirurg"):
		return "preciso"
	if norm.contains("rapid") or norm.contains("agil") or norm.contains("veloz") or norm.contains("fast") or norm.contains("snappy"):
		return "rapido"
	if norm.contains("minimal") or norm.contains("limpio") or norm.contains("clean"):
		return "minimalista"
	if norm.contains("accesib") or norm.contains("accessib") or norm.contains("comodo") or norm.contains("suave"):
		return "accesible"
	if norm.contains("balance") or norm.contains("normal") or norm.contains("equilibr"):
		return "balanceado"
	if PRESETS.has(norm):
		return norm
	return ""


func apply_preset(preset_name: String, persist: bool = true, actor: String = "user") -> Dictionary:
	var resolved: String = _resolve_preset_key(preset_name)

	if resolved.is_empty() or not PRESETS.has(resolved):
		return {"ok": false, "changed": false, "summary": "Preset no reconocido: %s" % preset_name}
	_profile_name = resolved
	var preset_dict: Dictionary = PRESETS[resolved]
	var res: Dictionary = apply_settings_patch(preset_dict, persist, "Preset %s aplicado" % resolved.capitalize(), actor)
	res["preset"] = resolved
	return res


func reset_defaults(persist: bool = true, actor: String = "user") -> Dictionary:
	_apply_defaults_in_memory()
	var keys_arr: Array[String] = []
	for k_var in SETTING_SPECS.keys():
		keys_arr.append(str(k_var))
	for r_var in RULE_SPECS.keys():
		keys_arr.append(str(r_var))
	_append_history(actor, "Reset defaults", keys_arr)
	if persist:
		save_settings()
	_emit_updates(keys_arr, actor)
	return {
		"ok": true,
		"changed": true,
		"changed_keys": keys_arr,
		"summary": "Ajustes XR y reglas Live JSON restaurados a valores por defecto",
		"settings": get_all_settings(),
		"interaction_rules": get_all_rules(),
		"live_document": get_live_document(),
	}


static func extract_json_patch_from_text(text: String) -> Dictionary:
	var start_idx: int = text.find("{")
	var end_idx: int = text.rfind("}")
	if start_idx < 0 or end_idx <= start_idx:
		return {}
	var slice: String = text.substr(start_idx, end_idx - start_idx + 1)
	var parsed: Variant = JSON.parse_string(slice)
	if not (parsed is Dictionary):
		return {}
	var d: Dictionary = parsed as Dictionary
	if d.has("live_json_patch") or d.has("settings") or d.has("interaction_rules") or d.has("right_hand_gauges"):
		return d
	for k_v in d.keys():
		if not get_spec(str(k_v)).is_empty():
			return d
	return {}


func get_human_summary() -> String:
	return (
		"Pinza %s | Agarre %s | Suavizado %s | Pinch-Lock %s | Arrastre %s | "
		+ "Esqueleto %s | Rayo %s | Toque %s | Snap %s | Menú Palma %s | Passthrough %s | Audio %s"
	) % [
		format_value("pinch_sensitivity"),
		format_value("grip_sensitivity"),
		format_value("pointer_smoothing"),
		format_value("pinch_lock_strength"),
		format_value("pinch_drag_threshold_cm"),
		format_value("hand_skeleton_opacity"),
		"ON" if get_bool("ray_visible") else "OFF",
		"ON" if get_bool("near_field_enabled") else "OFF",
		"ON" if get_bool("panel_wall_snap") else "OFF",
		"ON" if get_bool("palm_menu_enabled") else "OFF",
		"ON" if get_bool("passthrough_enabled") else "OFF",
		"Mute" if get_bool("audio_muted") else format_value("audio_volume"),
	]


static func normalize_text(text: String) -> String:
	var s: String = text.strip_edges().to_lower()
	var pairs := [
		["á", "a"], ["à", "a"], ["ä", "a"], ["â", "a"],
		["é", "e"], ["è", "e"], ["ë", "e"], ["ê", "e"],
		["í", "i"], ["ì", "i"], ["ï", "i"], ["î", "i"],
		["ó", "o"], ["ò", "o"], ["ö", "o"], ["ô", "o"],
		["ú", "u"], ["ù", "u"], ["ü", "u"], ["û", "u"],
		["ñ", "n"],
		["¿", " "], ["?", " "], ["¡", " "], ["!", " "], [";", " "],
	]
	for p in pairs:
		s = s.replace(str(p[0]), str(p[1]))
	while s.contains("  "):
		s = s.replace("  ", " ")
	return s.strip_edges()


static func _strip_wake_phrases(norm: String) -> String:
	var out: String = norm
	var wakes := [
		"hey buddy,", "hey buddy", "hello buddy,", "hello buddy", "hi buddy,", "hi buddy",
		"oye orbe,", "oye orbe", "oye buddy,", "oye buddy",
		"ok jarvis,", "ok jarvis", "hey jarvis,", "hey jarvis", "jarvis,", "jarvis",
		"computer,", "computer",
	]
	for w in wakes:
		if out.begins_with(w):
			out = out.substr(w.length()).strip_edges()
			out = out.trim_prefix(",").strip_edges()
			break
	return out


static func _is_blocked_non_settings_utterance(norm: String) -> bool:
	if norm.is_empty():
		return true
	# Never hijack search/coding/agent/orchestrator commands
	var hard_prefixes := [
		"busca ", "buscar ", "search ", "googlea ", "investiga ",
		"corre wzed", "ejecuta ", "compila ", "crea tarjeta", "crea componente",
		"simula ", "simula un ", "delega ", "navega ",
	]
	for pref in hard_prefixes:
		if norm.begins_with(pref) and not norm.contains("sensibilidad") and not norm.contains("ajuste") and not norm.contains("suavizado"):
			return true
	if norm.contains("429") or norm.contains("revolver") or norm.contains("opencode") or norm.contains("t3code") or norm.contains("orca"):
		return true
	# Never hijack mic mute/unmute (reserved for microphone mute toggle, not SFX mute)
	if (norm.contains("micro") or norm.contains("microfono")) and not norm.contains("microgesto") and not norm.contains("umbral") and not norm.contains("sensibilidad") and not norm.contains("silencio") and not norm.contains("vad") and not norm.contains("pausa") and not norm.contains("sensible"):
		return true
	# Plain panel visibility toggles belong to Workspace / Needle, not GrabBar / XR visual settings
	var panel_words := ["editor", "wzed", "preview", "navegador", "browser", "transcripcion", "carrusel", "fuentes", "mapa", "grafo", "bandejas", "orquestador", "escaneo", "spatial lab"]
	var mentions_setting := norm.contains("barra") or norm.contains("snap") or norm.contains("orientar") or norm.contains("sensibilidad") or norm.contains("ajust") or norm.contains("gauge") or norm.contains("regla") or norm.contains("bimanual") or norm.contains("elevacion") or norm.contains("brillo") or norm.contains("tiembla") or norm.contains("pinch") or norm.contains("live json")
	if not mentions_setting:
		for pw in panel_words:
			if norm.contains(pw) and (norm.contains("oculta") or norm.contains("muestra") or norm.contains("mostra") or norm.contains("abre") or norm.contains("cierra")):
				return true
	# Plain "reset layout" / "reinicia layout" / "recentra" belong to layout controller
	if (norm.contains("layout") or norm.contains("escritorio") or norm.contains("paneles")) and (norm.contains("reinicia") or norm.contains("reset")):
		return true
	if (norm.contains("recentra") or norm.contains("recenter") or norm.contains("centrar")) and not norm.contains("bimanual") and not norm.contains("auto"):
		return true
	return false


static func looks_like_settings_command(utterance: String) -> bool:
	var norm: String = _strip_wake_phrases(normalize_text(utterance))
	if _is_blocked_non_settings_utterance(norm):
		return false
	var cues := [
		"sensibilidad", "sensitivity", "sensible",
		"pinza", "pellizc", "pinch", "agarre", "puno", "grip", "grasp",
		"suavizado", "smoothing", "estabiliz", "temblor", "jitter",
		"pinch lock", "pinch-lock", "bloqueo de pinza", "bloqueo del rayo",
		"rayo", "laser", "reticula", "reticle",
		"toque directo", "poke", "near field", "near-field",
		"menu palma", "menu de palma", "palm menu",
		"recentrado bimanual", "auto recentrado", "autorecentrado", "dos palmas",
		"haptica", "vibracion", "haptic",
		"esqueleto", "huesos", "articulaciones", "opacidad de manos", "visibilidad de manos", "oculta las manos", "muestra las manos", "mostra las manos",
		"barra inferior", "barrita", "grab bar",
		"snap", "iman", "paredes",
		"auto orientar", "autoorientar", "orientar ventanas", "auto face",
		"movimiento reducido", "reduced motion",
		"passthrough", "realidad mixta", "modo mr", "modo vr",
		"malla", "wireframe", "neon", "oclusion",
		"volumen", "sfx", "pitido", "sonido", "efectos", "mute sfx", "unmute sfx",
		"umbral", "vad", "pausa silencio", "tiempo de silencio",
		"arrastre", "radio directo", "agarre directo",
		"ajustes", "configuracion", "settings",
		"modo preciso", "preset preciso", "modo rapido", "preset rapido", "modo balanceado", "preset balanceado", "modo minimalista", "preset minimalista", "modo accesible",
		"gauge", "gauges", "mano derecha", "live json", "json live", "reglas de interaccion",
		"escalado bimanual", "escala bimanual", "rotacion bimanual", "prioridad toque", "prioridad poke",
		"velocidad de profundidad", "velocidad profundidad", "giro de ventanas", "giro al mover", "ventanas giren",
		"separacion pared", "elevacion al apuntar", "brillo de ventanas", "brillo ventanas", "oscurecer inactivas", "retencion palma",
		"mano dominante", "modo una mano", "una sola mano", "prioridad mirada", "prioridad puntero", "prioridad apuntado",
		"composicion hole punch", "composicion overlay", "composicion quad", "hole punch", "alpha overlay",
		"intervalo query mesh", "query mesh", "intervalo de escaneo", "frecuencia de escaneo", "auto freeze", "congelar escaneo",
		"debounce de pinza", "debounce soltar pinza", "radio captura snap", "radio despegue snap", "captura snap", "despegue snap",
		"modo cabeza y mano", "modo t2i", "modo rayo mano", "microgesto", "bloqueo pinza", "ventanas en orbita", "desactivar orbita", "ia espacial", "servidor pc-lan",
		"tiembla", "tembloroso", "arrastra sin querer", "al hacer clic", "cuesta agarrar", "no agarra", "clics accidentales", "clicks accidentales",
	]
	for c in cues:
		if norm.contains(c):
			return true
	if (norm.contains("puntero") or norm.contains("pointer")) and (
		norm.contains("rapid") or norm.contains("lent") or norm.contains("suav")
		or norm.contains("estab") or norm.contains("agil") or norm.contains("sensib")
		or norm.contains("lag") or norm.contains("sub") or norm.contains("baj")
	):
		return true
	return false


func parse_and_apply_voice_command(utterance: String, persist: bool = true) -> Dictionary:
	var norm: String = _strip_wake_phrases(normalize_text(utterance))
	if _is_blocked_non_settings_utterance(norm):
		return {
			"handled": false,
			"changed_keys": [],
			"summary": "",
			"settings": get_all_settings(),
			"interaction_rules": get_all_rules(),
			"ui_action": "",
			"is_query": false,
		}

	# 0a. Qualitative comfort / feel tuning ("me tiembla mucho", "se mueven las tarjetas al hacer clic", etc.)
	var qual_res: Dictionary = _try_qualitative_comfort_patch(norm, persist)
	if bool(qual_res.get("handled", false)):
		return qual_res

	# 0b. Right-hand Gauges Bar open/close/pin or customize ("pon volumen en los gauges de mi mano derecha")
	if norm.contains("gauge") or norm.contains("mano derecha"):
		var wants_add_gauge: bool = (norm.contains("pone") or norm.contains("pon ") or norm.contains("agrega") or norm.contains("anad") or norm.contains("mete") or norm.contains("inclui")) and not norm.contains("abre") and not norm.contains("abri") and not norm.contains("cierra") and not norm.contains("oculta") and not norm.contains("muestra") and not norm.contains("mostra") and not norm.contains("fija") and not norm.contains("suelta") and not norm.contains("solt")
		if wants_add_gauge:
			var g_targets: Array[String] = _detect_setting_targets(norm)
			if not g_targets.is_empty():
				var g_key: String = g_targets[0]
				var cur_gauges: Array[String] = get_right_hand_gauges()
				cur_gauges.erase(g_key)
				cur_gauges.push_front(g_key)
				var g_res: Dictionary = set_right_hand_gauges(cur_gauges, persist, "voice")
				g_res["handled"] = true
				g_res["ui_action"] = "open_gauges"
				g_res["is_query"] = false
				g_res["summary"] = "Gauge '%s' agregado a mano derecha" % get_label(g_key)
				return g_res
		if norm.contains("fija") or norm.contains("ancla") or norm.contains("pin"):
			return {"handled": true, "changed_keys": [], "summary": "Barra de gauges fijada en el espacio", "settings": get_all_settings(), "interaction_rules": get_all_rules(), "ui_action": "pin_gauges", "is_query": false}
		if norm.contains("suelta") or norm.contains("solt") or norm.contains("desancla") or norm.contains("desfija"):
			return {"handled": true, "changed_keys": [], "summary": "Barra de gauges liberada", "settings": get_all_settings(), "interaction_rules": get_all_rules(), "ui_action": "unpin_gauges", "is_query": false}
		if norm.contains("cierra") or norm.contains("cerra") or norm.contains("oculta") or norm.contains("esconde") or norm.contains("saca") or norm.contains("close") or norm.contains("hide"):
			return {"handled": true, "changed_keys": [], "summary": "Barra de gauges cerrada", "settings": get_all_settings(), "interaction_rules": get_all_rules(), "ui_action": "close_gauges", "is_query": false}
		if norm.contains("abre") or norm.contains("abri") or norm.contains("muestra") or norm.contains("mostra") or norm.contains("ver ") or norm.contains("activa") or norm.contains("open") or norm.contains("show"):
			return {"handled": true, "changed_keys": [], "summary": "Mostrando gauges en tu mano derecha", "settings": get_all_settings(), "interaction_rules": get_all_rules(), "ui_action": "open_gauges", "is_query": false}

	# 1. Explicit UI open/close commands for Settings view
	if (norm.contains("ajuste") or norm.contains("configuracion") or norm.contains("settings") or norm.contains("calibracion")) and not _contains_mutation_verb(norm):
		if norm.contains("cierra") or norm.contains("cerra") or norm.contains("oculta") or norm.contains("saca") or norm.contains("close") or norm.contains("hide"):
			return {
				"handled": true,
				"changed_keys": [],
				"summary": "Panel de ajustes cerrado",
				"settings": get_all_settings(),
				"ui_action": "close_settings",
				"is_query": false,
			}
		if norm.contains("que ") or norm.contains("cual") or norm.contains("como estan") or norm.contains("how ") or norm.contains("what "):
			return {
				"handled": true,
				"changed_keys": [],
				"summary": get_human_summary(),
				"settings": get_all_settings(),
				"ui_action": "open_settings",
				"is_query": true,
			}
		if norm.contains("abre") or norm.contains("abri") or norm.contains("muestra") or norm.contains("mostra") or norm.contains("ver ") or norm.contains("open") or norm.contains("show"):
			return {
				"handled": true,
				"changed_keys": [],
				"summary": "Abriendo ajustes de manos y XR",
				"settings": get_all_settings(),
				"ui_action": "open_settings",
				"is_query": false,
			}

	# 2. Query current settings / sensitivity
	if (norm.contains("que sensibilidad") or norm.contains("como esta la sensibilidad") or norm.contains("cuales son mis ajustes") or norm.contains("que ajustes tengo") or norm.contains("estado de ajustes")):
		return {
			"handled": true,
			"changed_keys": [],
			"summary": get_human_summary(),
			"settings": get_all_settings(),
			"ui_action": "open_settings",
			"is_query": true,
		}

	# 3. Full reset (strictly scoped to settings/sensibilidad/configuracion/valores)
	var asks_reset := norm.contains("restaur") or norm.contains("reset") or norm.contains("reinicia") or norm.contains("valores de fabrica") or norm.contains("por defecto") or norm.contains("default")
	var mentions_reset_scope := norm.contains("ajuste") or norm.contains("configuracion") or norm.contains("settings") or norm.contains("todo") or norm.contains("fabrica") or norm.contains("valores")
	if asks_reset and mentions_reset_scope and _detect_setting_targets(norm).is_empty():
		var reset_res: Dictionary = reset_defaults(persist)
		reset_res["handled"] = true
		reset_res["ui_action"] = ""
		reset_res["is_query"] = false
		return reset_res

	# 4. Presets
	if norm.contains("preset") or norm.contains("modo preciso") or norm.contains("modo rapido") or norm.contains("modo balanceado") or norm.contains("modo minimalista") or norm.contains("modo accesible") or norm.contains("perfil preciso") or norm.contains("perfil rapido"):
		var p_res: Dictionary = apply_preset(norm, persist)
		if bool(p_res.get("ok", false)):
			p_res["handled"] = true
			p_res["ui_action"] = ""
			p_res["is_query"] = false
			return p_res

	# 5. Compound clauses ("subi sensibilidad de pinza y baja el suavizado")
	var clauses: Array[String] = _split_compound_clauses(norm)
	if clauses.size() > 1:
		var all_changed: Array[String] = []
		var summaries: Array[String] = []
		var any_handled := false
		for cl in clauses:
			var sub_res: Dictionary = _parse_single_clause(cl, persist)
			if bool(sub_res.get("handled", false)):
				any_handled = true
				var ck: Array = sub_res.get("changed_keys", [])
				for k_item in ck:
					var ks: String = str(k_item)
					if not all_changed.has(ks):
						all_changed.append(ks)
				var s_txt: String = str(sub_res.get("summary", ""))
				if not s_txt.is_empty():
					summaries.append(s_txt)
		if any_handled and summaries.size() >= 2:
			return {
				"handled": true,
				"changed_keys": all_changed,
				"summary": " | ".join(summaries),
				"settings": get_all_settings(),
				"ui_action": "",
				"is_query": false,
			}

	# 6. Single clause
	return _parse_single_clause(norm, persist)


func _contains_mutation_verb(norm: String) -> bool:
	var verbs := [
		"sub", "aument", "increment", "mas ", "baj", "reduc", "dismin", "menos ",
		"pon", "fija", "set ", "ajusta", "cambia", "activa", "desactiva", "habilit",
		"oculta", "escond", "muestra", "mostra", "prende", "apaga", "silencia", "quita",
	]
	for v in verbs:
		if norm.contains(v):
			return true
	return false


func _split_compound_clauses(norm: String) -> Array[String]:
	var sep_replaced: String = norm.replace(" y ", " | ").replace(" and ", " | ").replace(", ", " | ")
	var raw_parts: PackedStringArray = sep_replaced.split("|", false)
	if raw_parts.size() <= 1:
		return [norm]
	var candidates: Array[String] = []
	for p in raw_parts:
		var t: String = p.strip_edges()
		if t.is_empty():
			continue
		candidates.append(t)
	if candidates.size() <= 1:
		return [norm]
	# Ensure every split clause has at least a target OR an explicit action
	var valid_count := 0
	for c in candidates:
		if not _detect_setting_targets(c).is_empty():
			valid_count += 1
	if valid_count < 2:
		return [norm]
	return candidates


func _try_qualitative_comfort_patch(norm: String, persist: bool) -> Dictionary:
	if norm.contains("tiembla") or norm.contains("tembloroso") or norm.contains("mucho jitter"):
		var r_j: Dictionary = apply_settings_patch({
			"pointer_smoothing": get_float("pointer_smoothing") + 0.20,
			"pinch_lock_strength": get_float("pinch_lock_strength") + 0.15,
		}, persist, "Estabilización anti-temblor", "voice_model")
		r_j["handled"] = true
		r_j["ui_action"] = ""
		r_j["is_query"] = false
		return r_j
	if norm.contains("mueven las tarjetas") or norm.contains("mueve al hacer clic") or norm.contains("arrastra sin querer") or norm.contains("mueve al pellizcar"):
		var r_d: Dictionary = apply_settings_patch({
			"pinch_drag_threshold_cm": get_float("pinch_drag_threshold_cm") + 1.0,
			"pinch_lock_strength": get_float("pinch_lock_strength") + 0.15,
		}, persist, "Click firme sin arrastre accidental", "voice_model")
		r_d["handled"] = true
		r_d["ui_action"] = ""
		r_d["is_query"] = false
		return r_d
	if norm.contains("no me toma el pinch") or norm.contains("no detecta pinza") or norm.contains("cuesta pellizcar") or norm.contains("cuesta hacer pinza"):
		var r_p: Dictionary = apply_settings_patch({
			"pinch_sensitivity": get_float("pinch_sensitivity") + 0.25,
		}, persist, "Pinza más sensible", "voice_model")
		r_p["handled"] = true
		r_p["ui_action"] = ""
		r_p["is_query"] = false
		return r_p
	if norm.contains("hace pinch solo") or norm.contains("clicks accidentales") or norm.contains("clics accidentales") or norm.contains("pellizca solo"):
		var r_lp: Dictionary = apply_settings_patch({
			"pinch_sensitivity": get_float("pinch_sensitivity") - 0.25,
		}, persist, "Menos clicks accidentales", "voice_model")
		r_lp["handled"] = true
		r_lp["ui_action"] = ""
		r_lp["is_query"] = false
		return r_lp
	if norm.contains("cuesta agarrar") or norm.contains("no agarra") or norm.contains("no me toma el agarre"):
		var r_g: Dictionary = apply_settings_patch({
			"grip_sensitivity": get_float("grip_sensitivity") + 0.25,
			"direct_grab_radius_cm": get_float("direct_grab_radius_cm") + 3.0,
		}, persist, "Agarre más amplio y sensible", "voice_model")
		r_g["handled"] = true
		r_g["ui_action"] = ""
		r_g["is_query"] = false
		return r_g
	if norm.contains("se me pegan") or norm.contains("se queda pegado") or norm.contains("se quedan pegadas") or norm.contains("me quedan pegadas") or norm.contains("agarra solo") or norm.contains("agarres accidentales"):
		var r_sg: Dictionary = apply_settings_patch({
			"grip_sensitivity": maxf(0.30, get_float("grip_sensitivity") - 0.20),
			"pinch_drag_threshold_cm": get_float("pinch_drag_threshold_cm") + 0.5,
		}, persist, "Agarre menos intrusivo al apuntar", "voice_model")
		r_sg["handled"] = true
		r_sg["ui_action"] = ""
		r_sg["is_query"] = false
		return r_sg
	return {"handled": false}


func _parse_single_clause(norm: String, persist: bool) -> Dictionary:
	# XR rule phrases (dominant hand, one-handed mode, targeting, mesh cadence, snap radii, web compositing)
	var rule_phrase: Dictionary = _try_xr_rule_phrase(norm, persist)
	if bool(rule_phrase.get("handled", false)):
		return rule_phrase

	# Special phrase: room mesh mode ("malla wireframe", "malla neon", "malla oclusion")
	if norm.contains("malla") or norm.contains("mesh") or norm.contains("wireframe") or norm.contains("oclusion"):
		var target_mode := ""
		if norm.contains("wireframe") or norm.contains("alambre"):
			target_mode = "wireframe"
		elif norm.contains("neon"):
			target_mode = "neon"
		elif norm.contains("oclusion") or norm.contains("occlusion"):
			target_mode = "occlusion"
		if not target_mode.is_empty():
			var r_mesh: Dictionary = set_setting("room_mesh_mode", target_mode, persist)
			r_mesh["handled"] = true
			r_mesh["ui_action"] = ""
			r_mesh["is_query"] = false
			return r_mesh

	var targets: Array[String] = _detect_setting_targets(norm)
	if targets.is_empty():
		return {
			"handled": false,
			"changed_keys": [],
			"summary": "",
			"settings": get_all_settings(),
			"interaction_rules": get_all_rules(),
			"ui_action": "",
			"is_query": false,
		}

	var first_key: String = targets[0]
	var spec: Dictionary = get_spec(first_key)
	var spec_type: String = str(spec.get("type", "float"))

	# Special bool phrases where "modo vr" disables passthrough and "modo mr" enables it
	if first_key == "passthrough_enabled":
		if norm.contains("modo vr") or norm.contains("vr puro") or norm.contains("inmersivo") or _has_disable_intent(norm):
			var r_vr: Dictionary = set_setting("passthrough_enabled", false, persist)
			r_vr["handled"] = true
			r_vr["ui_action"] = ""
			r_vr["is_query"] = false
			return r_vr
		if norm.contains("modo mr") or norm.contains("realidad mixta") or norm.contains("camara real") or _has_enable_intent(norm):
			var r_mr: Dictionary = set_setting("passthrough_enabled", true, persist)
			r_mr["handled"] = true
			r_mr["ui_action"] = ""
			r_mr["is_query"] = false
			return r_mr

	# Per-setting reset ("sensibilidad por defecto")
	if norm.contains("por defecto") or norm.contains("default"):
		var patch_def: Dictionary = {}
		for k in targets:
			var ks: Dictionary = get_spec(k)
			if not ks.is_empty():
				patch_def[k] = ks["default"]
		var r_def: Dictionary = apply_settings_patch(patch_def, persist)
		r_def["handled"] = true
		r_def["ui_action"] = ""
		r_def["is_query"] = false
		return r_def

	# Boolean target
	if spec_type == "bool":
		var b_val: bool = false
		if first_key == "audio_muted":
			if norm.contains("unmute") or norm.contains("con sonido") or (_has_enable_intent(norm) and not norm.contains("silencia") and not norm.contains("mute")):
				b_val = false
			elif _has_disable_intent(norm):
				b_val = true
			elif norm.contains("alterna") or norm.contains("toggle") or norm.contains("cambia") or norm.contains("conmuta"):
				b_val = not get_bool(first_key)
			else:
				return {"handled": false, "changed_keys": [], "summary": "", "settings": get_all_settings(), "ui_action": "", "is_query": false}
		else:
			var want_enable := _has_enable_intent(norm)
			var want_disable := _has_disable_intent(norm)
			if not want_enable and not want_disable:
				if norm.contains("alterna") or norm.contains("toggle") or norm.contains("cambia") or norm.contains("conmuta"):
					want_enable = not get_bool(first_key)
				else:
					return {"handled": false, "changed_keys": [], "summary": "", "settings": get_all_settings(), "ui_action": "", "is_query": false}
			b_val = true if want_enable else false
		var r_bool: Dictionary = set_setting(first_key, b_val, persist)
		r_bool["handled"] = true
		r_bool["ui_action"] = ""
		r_bool["is_query"] = false
		return r_bool

	# Explicit numeric value ("al 80%", "en 1.5", "a 3 cm", "al maximo", "al minimo")
	var explicit_num: Dictionary = _extract_numeric_target(norm, first_key)
	if bool(explicit_num.get("found", false)):
		var num_val: float = float(explicit_num["value"])
		if targets.size() == 1:
			var r_num: Dictionary = set_setting(first_key, num_val, persist)
			r_num["handled"] = true
			r_num["ui_action"] = ""
			r_num["is_query"] = false
			return r_num
		var multi_patch: Dictionary = {}
		for tk in targets:
			multi_patch[tk] = num_val
		var r_multi: Dictionary = apply_settings_patch(multi_patch, persist)
		r_multi["handled"] = true
		r_multi["ui_action"] = ""
		r_multi["is_query"] = false
		return r_multi

	# Hand skeleton hide/show shortcuts map to opacity 0.0 / 1.0
	if first_key == "hand_skeleton_opacity":
		if _has_disable_intent(norm):
			var r_hide_h: Dictionary = set_setting("hand_skeleton_opacity", 0.0, persist)
			r_hide_h["handled"] = true
			r_hide_h["ui_action"] = ""
			r_hide_h["is_query"] = false
			return r_hide_h
		if _has_enable_intent(norm):
			var r_show_h: Dictionary = set_setting("hand_skeleton_opacity", 1.0, persist)
			r_show_h["handled"] = true
			r_show_h["ui_action"] = ""
			r_show_h["is_query"] = false
			return r_show_h

	# Audio mute/unmute via "activa/apaga" or relative direction
	var dir: int = _detect_direction(norm, first_key)
	if dir == 0:
		# Special: haptic or volume on/off phrases
		if (first_key == "haptic_strength" or first_key == "audio_volume") and _has_disable_intent(norm):
			var r_zero: Dictionary = set_setting(first_key, 0.0, persist)
			r_zero["handled"] = true
			r_zero["ui_action"] = ""
			r_zero["is_query"] = false
			return r_zero
		return {"handled": false, "changed_keys": [], "summary": "", "settings": get_all_settings(), "ui_action": "", "is_query": false}

	var step_mult := 2 if (norm.contains("mucho") or norm.contains("bastante") or norm.contains("doble") or norm.contains("fuerte")) else 1
	if targets.size() == 1:
		var r_step: Dictionary = step_setting(first_key, dir, step_mult, persist)
		r_step["handled"] = true
		r_step["ui_action"] = ""
		r_step["is_query"] = false
		return r_step

	var patch_step: Dictionary = {}
	for tk in targets:
		var s_spec: Dictionary = get_spec(tk)
		var s_sz: float = float(s_spec.get("step", 0.2)) * float(step_mult)
		patch_step[tk] = _coerce_value(tk, get_float(tk) + (s_sz if dir > 0 else -s_sz))
	var r_patch: Dictionary = apply_settings_patch(patch_step, persist)
	r_patch["handled"] = true
	r_patch["ui_action"] = ""
	r_patch["is_query"] = false
	return r_patch


func _try_xr_rule_phrase(norm: String, persist: bool) -> Dictionary:
	if norm.contains("dominante"):
		if norm.contains("izquierd") or norm.contains("left"):
			return _rule_phrase_result("dominant_hand", "left", persist)
		if norm.contains("derech") or norm.contains("right"):
			return _rule_phrase_result("dominant_hand", "right", persist)
	if (
		norm.contains("modo dos manos")
		or norm.contains("dos manos siempre")
		or norm.contains("desactiva modo una mano")
		or norm.contains("apaga modo una mano")
		or norm.contains("sin modo una mano")
	):
		return _rule_phrase_result("one_handed_mode", false, persist)
	if norm.contains("modo una mano") or norm.contains("una sola mano") or norm.contains("one hand") or norm.contains("one-handed"):
		return _rule_phrase_result("one_handed_mode", true, persist)
	if norm.contains("prioridad mirada") or norm.contains("prioridad gaze") or norm.contains("apuntado por mirada") or norm.contains("targeting gaze"):
		return _rule_phrase_result("targeting_priority", "gaze", persist)
	if norm.contains("prioridad puntero") or norm.contains("prioridad pointer") or norm.contains("apuntado por puntero") or norm.contains("targeting pointer"):
		return _rule_phrase_result("targeting_priority", "pointer", persist)
	if norm.contains("composicion hole punch") or norm.contains("composicion hole-punch") or norm.contains("hole punch") or norm.contains("hole-punch"):
		return _rule_phrase_result("web_composition_mode", "hole_punch", persist)
	if norm.contains("composicion overlay") or norm.contains("alpha overlay") or norm.contains("composicion alpha") or norm.contains("superposicion alpha"):
		return _rule_phrase_result("web_composition_mode", "alpha_overlay", persist)
	if (
		norm.contains("intervalo query mesh")
		or norm.contains("query mesh")
		or norm.contains("intervalo de query")
		or norm.contains("intervalo de escaneo")
		or norm.contains("frecuencia de escaneo")
	):
		var q_res: Dictionary = _rule_phrase_numeric("mesh_scan_query_ms", norm, persist)
		if bool(q_res.get("handled", false)):
			return q_res
	if norm.contains("auto freeze") or norm.contains("auto-freeze") or norm.contains("congelar escaneo") or norm.contains("congela el escaneo"):
		var f_res: Dictionary = _rule_phrase_numeric("mesh_auto_freeze_sec", norm, persist)
		if bool(f_res.get("handled", false)):
			return f_res
	if norm.contains("modo cabeza y mano") or norm.contains("modo t2i") or norm.contains("modo cabeza-mano"):
		return _rule_phrase_result("indirect_aim_mode", "head_hand_t2i", persist)
	if norm.contains("modo rayo mano") or norm.contains("modo mano rayo") or norm.contains("modo hand ray"):
		return _rule_phrase_result("indirect_aim_mode", "hand_ray", persist)
	if norm.contains("desactivar microgestos") or norm.contains("desactiva microgestos") or norm.contains("deshabilitar microgestos") or norm.contains("desactivar microgesto"):
		return _rule_phrase_result("microgestures_enabled", false, persist)
	if norm.contains("activar microgestos") or norm.contains("activa microgestos") or norm.contains("habilitar microgestos") or norm.contains("habilitar microgesto"):
		return _rule_phrase_result("microgestures_enabled", true, persist)
	if norm.contains("desactivar bloqueo pinza") or norm.contains("desactiva bloqueo pinza") or norm.contains("desactivar bloqueo puntero") or norm.contains("desactivar bloqueo de pinza"):
		return _rule_phrase_result("pinch_aim_latch_enabled", false, persist)
	if norm.contains("activar bloqueo pinza") or norm.contains("activa bloqueo pinza") or norm.contains("activar bloqueo puntero") or norm.contains("activar bloqueo de pinza"):
		return _rule_phrase_result("pinch_aim_latch_enabled", true, persist)
	if norm.contains("desactivar orbita") or norm.contains("desactiva orbita") or norm.contains("sin orbita") or norm.contains("quitar orbita"):
		return _rule_phrase_result("orbit_shell_windows", false, persist)
	if norm.contains("ventanas en orbita") or norm.contains("activar orbita") or norm.contains("activa orbita") or norm.contains("orbita esferica") or norm.contains("orbita esferica activada"):
		return _rule_phrase_result("orbit_shell_windows", true, persist)
	if norm.contains("ia espacial local") or norm.contains("ia espacial os"):
		return _rule_phrase_result("spatial_ai_tier", "local_os", persist)
	if norm.contains("ia espacial npu"):
		return _rule_phrase_result("spatial_ai_tier", "local_npu", persist)
	if norm.contains("ia espacial hibrida") or norm.contains("ia espacial lan"):
		return _rule_phrase_result("spatial_ai_tier", "hybrid_lan", persist)
	if norm.contains("ia espacial nube") or norm.contains("ia espacial cloud"):
		return _rule_phrase_result("spatial_ai_tier", "cloud_gemini", persist)
	if norm.contains("servidor pc-lan") or norm.contains("url servidor") or norm.contains("url del servidor"):
		var url_val: String = _extract_url_token(norm)
		if not url_val.is_empty():
			return _rule_phrase_result("spatial_lan_url", url_val, persist)
	if norm.contains("debounce") and (norm.contains("pinza") or norm.contains("pinch") or norm.contains("solt")):
		var d_res: Dictionary = _rule_phrase_numeric("pinch_release_debounce_ms", norm, persist)
		if bool(d_res.get("handled", false)):
			return d_res
	if norm.contains("snap") and (norm.contains("captura") or norm.contains("capture")):
		var c_res: Dictionary = _rule_phrase_numeric("snap_capture_cm", norm, persist)
		if bool(c_res.get("handled", false)):
			return c_res
	if norm.contains("snap") and (norm.contains("despegue") or norm.contains("detach")):
		var s_res: Dictionary = _rule_phrase_numeric("snap_detach_cm", norm, persist)
		if bool(s_res.get("handled", false)):
			return s_res
	return {"handled": false}


func _rule_phrase_result(key: String, value: Variant, persist: bool) -> Dictionary:
	if get_spec(key).is_empty():
		return {"handled": false}
	var res: Dictionary = set_setting(key, value, persist, "voice")
	if not bool(res.get("ok", false)):
		return {"handled": false}
	res["handled"] = true
	res["ui_action"] = ""
	res["is_query"] = false
	return res


func _rule_phrase_numeric(key: String, norm: String, persist: bool) -> Dictionary:
	var num: Dictionary = _extract_numeric_target(norm, key)
	if bool(num.get("found", false)):
		return _rule_phrase_result(key, num.get("value", 0.0), persist)
	var dir: int = _detect_direction(norm, key)
	if dir != 0:
		var res: Dictionary = step_setting(key, dir, 1, persist, "voice")
		if bool(res.get("ok", false)):
			res["handled"] = true
			res["ui_action"] = ""
			res["is_query"] = false
			return res
	return {"handled": false}


static func _extract_url_token(norm: String) -> String:
	var tokens: PackedStringArray = norm.split(" ", false)
	for tok in tokens:
		if tok.contains("://") or tok.begins_with("http") or tok.begins_with("www.") or tok.contains(".com") or tok.contains(".local"):
			return tok
	for tok in tokens:
		if tok.contains(".") and tok.length() > 3 and not tok.begins_with(".") and not tok.ends_with("."):
			return tok
	return ""


func _detect_setting_targets(norm: String) -> Array[String]:
	var out: Array[String] = []

	# New XR rules checked first so their specific phrases win over generic cues
	if norm.contains("modo cabeza y mano") or norm.contains("modo t2i") or norm.contains("modo rayo mano"):
		out.append("indirect_aim_mode")
		return out
	if norm.contains("microgesto"):
		out.append("microgestures_enabled")
		return out
	if norm.contains("activar bloqueo pinza") or norm.contains("desactivar bloqueo pinza"):
		out.append("pinch_aim_latch_enabled")
		return out
	if norm.contains("ventanas en orbita") or norm.contains("activar orbita") or norm.contains("desactivar orbita"):
		out.append("orbit_shell_windows")
		return out
	if norm.contains("ia espacial"):
		out.append("spatial_ai_tier")
		return out
	if norm.contains("servidor pc-lan") or norm.contains("url servidor"):
		out.append("spatial_lan_url")
		return out
	if norm.contains("dominante"):
		out.append("dominant_hand")
		return out
	if norm.contains("modo una mano") or norm.contains("una sola mano") or norm.contains("one hand") or norm.contains("modo dos manos"):
		out.append("one_handed_mode")
		return out
	if (
		norm.contains("prioridad mirada")
		or norm.contains("prioridad gaze")
		or norm.contains("prioridad apuntado")
		or norm.contains("prioridad puntero")
		or norm.contains("prioridad pointer")
	):
		out.append("targeting_priority")
		return out
	if norm.contains("intervalo query mesh") or norm.contains("query mesh") or norm.contains("intervalo de escaneo") or norm.contains("frecuencia de escaneo"):
		out.append("mesh_scan_query_ms")
		return out
	if norm.contains("auto freeze") or norm.contains("auto-freeze") or norm.contains("congelar escaneo"):
		out.append("mesh_auto_freeze_sec")
		return out
	if norm.contains("debounce") and (norm.contains("pinza") or norm.contains("pinch") or norm.contains("solt")):
		out.append("pinch_release_debounce_ms")
		return out
	if norm.contains("captura snap") or norm.contains("radio captura") or norm.contains("radio de captura"):
		out.append("snap_capture_cm")
		return out
	if norm.contains("despegue snap") or norm.contains("radio despegue") or norm.contains("radio de despegue"):
		out.append("snap_detach_cm")
		return out
	if (
		norm.contains("composicion quad")
		or norm.contains("composicion web")
		or norm.contains("composicion hole")
		or norm.contains("composicion overlay")
		or norm.contains("hole punch")
		or norm.contains("alpha overlay")
	):
		out.append("web_composition_mode")
		return out

	# Interaction Rules checked first where specific
	if norm.contains("escalado bimanual") or norm.contains("escala bimanual") or norm.contains("escalar con dos manos"):
		out.append("bimanual_scale_enabled")
		return out
	if norm.contains("rotacion bimanual") or norm.contains("rotar con dos manos") or norm.contains("giro bimanual"):
		out.append("bimanual_rotate_enabled")
		return out
	if norm.contains("prioridad toque") or norm.contains("prioridad de toque") or norm.contains("prioridad poke"):
		out.append("direct_poke_priority")
		return out
	if norm.contains("velocidad de profundidad") or norm.contains("velocidad profundidad"):
		out.append("thumbstick_depth_speed")
		return out
	if norm.contains("giro de ventanas") or norm.contains("giro al mover") or norm.contains("ventanas giren"):
		out.append("panel_drag_yaw_follow_speed")
		return out
	if norm.contains("separacion pared") or norm.contains("distancia a la pared"):
		out.append("panel_wall_snap_offset_cm")
		return out
	if norm.contains("elevacion al apuntar") or norm.contains("elevacion hover"):
		out.append("hover_elevation_mm")
		return out
	if norm.contains("brillo de ventanas") or norm.contains("brillo ventanas") or norm.contains("oscurecer inactivas"):
		out.append("focus_dim_alpha")
		return out
	if norm.contains("retencion palma") or norm.contains("retencion menu palma") or norm.contains("tiempo de retencion palma"):
		out.append("palm_menu_grace_sec")
		return out

	var has_pinch := norm.contains("pinza") or norm.contains("pellizc") or norm.contains("pinch")
	var has_grip := norm.contains("agarre") or norm.contains("puno") or norm.contains("grip") or norm.contains("grasp")
	var is_pinch_lock := norm.contains("pinch lock") or norm.contains("pinch-lock") or norm.contains("bloqueo de pinza") or norm.contains("bloqueo al hacer pinza") or norm.contains("bloqueo del rayo") or norm.contains("congela puntero") or norm.contains("bloqueo")
	var is_drag_thresh := norm.contains("arrastre") or norm.contains("drag") or norm.contains("umbral de arrastre")
	var is_direct_grab := norm.contains("agarre directo") or norm.contains("radio de agarre") or norm.contains("radio directo") or norm.contains("grab directo") or norm.contains("direct grab") or norm.contains("alcance de mano")
	var is_poke_depth := norm.contains("profundidad de toque") or norm.contains("profundidad poke") or norm.contains("distancia de toque") or norm.contains("poke depth")

	if is_pinch_lock:
		out.append("pinch_lock_strength")
		return out
	if is_drag_thresh:
		out.append("pinch_drag_threshold_cm")
		return out
	if is_direct_grab:
		out.append("direct_grab_radius_cm")
		return out
	if is_poke_depth:
		out.append("near_field_poke_cm")
		return out

	if has_pinch or has_grip:
		if has_pinch:
			out.append("pinch_sensitivity")
		if has_grip:
			out.append("grip_sensitivity")
		return out

	if norm.contains("umbral") or norm.contains("vad") or ((norm.contains("microfono") or norm.contains("micro")) and (norm.contains("sensibil") or norm.contains("sensib"))):
		out.append("mic_vad_threshold")
		return out
	if norm.contains("pausa silencio") or norm.contains("pausa de silencio") or norm.contains("tiempo de silencio") or norm.contains("silence timeout"):
		out.append("mic_silence_timeout_sec")
		return out

	if norm.contains("sensibilidad") or norm.contains("sensitivity"):
		out.append("pinch_sensitivity")
		out.append("grip_sensitivity")
		return out

	if norm.contains("suavizado") or norm.contains("smoothing") or norm.contains("estabiliz") or norm.contains("temblor") or norm.contains("jitter") or norm.contains("puntero"):
		out.append("pointer_smoothing")
		return out
	if norm.contains("rayo") or norm.contains("laser") or norm.contains("beam"):
		out.append("ray_visible")
		return out
	if norm.contains("reticula") or norm.contains("reticle") or norm.contains("puntito") or norm.contains("mira del puntero"):
		out.append("reticle_visible")
		return out
	if norm.contains("toque directo") or norm.contains("tocar directo") or norm.contains("poke") or norm.contains("near field") or norm.contains("near-field"):
		out.append("near_field_enabled")
		return out
	if norm.contains("tiempo del menu") or norm.contains("tiempo menu") or norm.contains("demora menu") or norm.contains("hold menu"):
		out.append("palm_menu_hold_sec")
		return out
	if norm.contains("menu de palma") or norm.contains("menu palma") or norm.contains("palm menu"):
		out.append("palm_menu_enabled")
		return out
	if norm.contains("bimanual") or norm.contains("auto recentr") or norm.contains("autorecentr") or norm.contains("dos palmas"):
		out.append("bimanual_auto_recenter")
		return out
	if norm.contains("haptica") or norm.contains("vibracion") or norm.contains("haptic"):
		out.append("haptic_strength")
		return out
	if norm.contains("esqueleto") or norm.contains("huesos") or norm.contains("articulaciones") or norm.contains("opacidad de manos") or norm.contains("transparencia de manos") or norm.contains("las manos"):
		out.append("hand_skeleton_opacity")
		return out
	if norm.contains("barra inferior") or norm.contains("barra de arrastre") or norm.contains("barrita") or norm.contains("grab bar"):
		out.append("grab_bar_visible")
		return out
	if norm.contains("snap") or norm.contains("iman") or norm.contains("paredes"):
		out.append("panel_wall_snap")
		return out
	if norm.contains("auto orientar") or norm.contains("autoorientar") or norm.contains("orientar ventanas") or norm.contains("auto face"):
		out.append("panel_auto_face_user")
		return out
	if norm.contains("movimiento reducido") or norm.contains("reduced motion") or norm.contains("sin animaciones") or norm.contains("menos animaciones"):
		out.append("reduced_motion")
		return out
	if norm.contains("passthrough") or norm.contains("realidad mixta") or norm.contains("modo mr") or norm.contains("modo vr") or norm.contains("camara real"):
		out.append("passthrough_enabled")
		return out
	if norm.contains("silencia efectos") or norm.contains("silenciar efectos") or norm.contains("silencia sonido") or norm.contains("silenciar sonido") or norm.contains("silencia el sonido") or norm.contains("apaga sonido") or norm.contains("apaga el sonido") or norm.contains("apaga los pitidos") or norm.contains("desactiva sonido") or norm.contains("desactiva el sonido") or norm.contains("activa sonido") or norm.contains("activa el sonido") or norm.contains("prende sonido") or norm.contains("prende el sonido") or norm.contains("activa los pitidos") or norm.contains("quita pitidos") or norm.contains("sin sonido") or norm.contains("con sonido") or norm.contains("sin pitidos") or norm.contains("mute sfx") or norm.contains("unmute sfx"):
		out.append("audio_muted")
		return out
	if norm.contains("volumen") or norm.contains("efectos") or norm.contains("sonido") or norm.contains("sfx") or norm.contains("pitidos"):
		out.append("audio_volume")
		return out
	return out


func _has_enable_intent(norm: String) -> bool:
	var words := ["activa", "habilit", "enciende", "prende", "prendi", "muestra", "mostra", "pon", "enable", "show", "turn on", "unmute", "conecta", "usa "]
	for w in words:
		if norm.contains(w) and not norm.contains("desactiva") and not norm.contains("deshabilit"):
			return true
	return false


func _has_disable_intent(norm: String) -> bool:
	var words := ["desactiva", "deshabilit", "oculta", "esconde", "apaga", "saca", "quita", "silencia", "mute", "disable", "hide", "turn off", "sin "]
	for w in words:
		if norm.contains(w):
			return true
	return false


func _detect_direction(norm: String, key: String) -> int:
	# Natural inverse phrasings
	if key == "pointer_smoothing":
		if norm.contains("mas rapido") or norm.contains("mas agil") or norm.contains("menos lag") or norm.contains("mas directo"):
			return -1
		if norm.contains("mas lento") or norm.contains("mas estable") or norm.contains("mas suave") or norm.contains("menos temblor") or norm.contains("menos jitter"):
			return 1
	if key == "panel_drag_yaw_follow_speed":
		if norm.contains("mas rapido") or norm.contains("mas agil"):
			return 1
		if norm.contains("mas lento") or norm.contains("mas suave"):
			return -1
	if key == "mic_vad_threshold":
		if norm.contains("mas sensible") or norm.contains("mas sensibilidad") or norm.contains("detecta mas facil"):
			return -1
		if norm.contains("menos sensible") or norm.contains("menos sensibilidad") or norm.contains("filtra ruido"):
			return 1

	var inc_words := ["sub", "aument", "increment", "elev", "alta", "alto", "mayor", "mas ", "more ", "higher", "increase", "up "]
	var dec_words := ["baj", "reduc", "dismin", "menor", "menos ", "less ", "lower", "decrease", "down "]
	for w in inc_words:
		if norm.contains(w):
			return 1
	for w in dec_words:
		if norm.contains(w):
			return -1
	return 0


func _extract_numeric_target(norm: String, key: String) -> Dictionary:
	var spec: Dictionary = get_spec(key)
	var min_v: float = float(spec.get("min", 0.0))
	var max_v: float = float(spec.get("max", 1.0))
	var unit: String = str(spec.get("unit", ""))

	if norm.contains("maximo") or norm.contains("al tope") or norm.contains("al maximo") or norm.contains("full"):
		return {"found": true, "value": max_v}
	if norm.contains("minimo") or norm.contains("al minimo"):
		return {"found": true, "value": min_v}

	var has_percent_sign := norm.contains("%") or norm.contains("por ciento") or norm.contains("porciento")
	var regex := RegEx.new()
	regex.compile("(-?\\d+(?:[\\.,]\\d+)?)")
	var m: RegExMatch = regex.search(norm)
	var raw_num := 0.0
	var got_num := false

	if m != null:
		var num_str: String = m.get_string(1).replace(",", ".")
		raw_num = float(num_str)
		got_num = true
	else:
		var tokens: PackedStringArray = norm.split(" ", false)
		for tok in tokens:
			if SPANISH_NUMBERS.has(tok):
				raw_num = float(SPANISH_NUMBERS[tok])
				got_num = true
				break

	if not got_num:
		return {"found": false, "value": 0.0}

	var resolved := raw_num
	if unit == "%":
		if has_percent_sign or raw_num > max_v + 0.001:
			resolved = raw_num / 100.0
	elif unit == "x" and key != "panel_drag_yaw_follow_speed":
		if has_percent_sign or raw_num > 5.0:
			resolved = raw_num / 100.0
	elif key == "mic_vad_threshold" and (has_percent_sign or raw_num >= 1.0):
		resolved = raw_num / 100.0

	return {"found": true, "value": clampf(resolved, min_v, max_v)}


func _coerce_value(key: String, raw_val: Variant) -> Variant:
	var spec: Dictionary = get_spec(key)
	var t: String = str(spec.get("type", "float"))
	if t == "bool":
		if raw_val is bool:
			return bool(raw_val)
		if raw_val is float or raw_val is int:
			return float(raw_val) != 0.0
		var s: String = str(raw_val).strip_edges().to_lower()
		return s == "true" or s == "1" or s == "on" or s == "si" or s == "sí"
	if t == "enum":
		var opts_var: Variant = spec.get("options", null)
		if opts_var == null:
			opts_var = spec.get("values", [])
		var vals: Array = (opts_var as Array) if opts_var is Array else []
		var s_val: String = str(raw_val).strip_edges().to_lower()
		if vals.has(s_val):
			return s_val
		for opt_v in vals:
			if str(opt_v).to_lower() == s_val:
				return str(opt_v)
		return spec.get("default", "")
	if t == "string":
		if raw_val == null:
			return str(spec.get("default", ""))
		return str(raw_val).strip_edges()
	if t == "int":
		var min_i: int = int(spec.get("min", 0))
		var max_i: int = int(spec.get("max", 100))
		var i_val: int = int(round(float(raw_val)))
		return clampi(i_val, min_i, max_i)
	if t == "array":
		var out_arr: Array[String] = []
		if raw_val is Array:
			for it_v in (raw_val as Array):
				var ks: String = str(it_v).strip_edges()
				if key == "right_hand_gauges":
					var gspec: Dictionary = get_spec(ks)
					if not gspec.is_empty() and str(gspec.get("type", "")) != "array" and not out_arr.has(ks):
						out_arr.append(ks)
				elif not ks.is_empty() and not out_arr.has(ks):
					out_arr.append(ks)
		if out_arr.is_empty():
			var def_arr: Variant = spec.get("default", [])
			if def_arr is Array:
				for d_v in (def_arr as Array):
					out_arr.append(str(d_v))
		return out_arr
	var min_v: float = float(spec.get("min", 0.0))
	var max_v: float = float(spec.get("max", 1.0))
	var f_val: float = float(raw_val)
	if is_nan(f_val) or is_inf(f_val):
		f_val = float(spec.get("default", 0.0))
	return clampf(roundf(f_val * 1000.0) / 1000.0, min_v, max_v)


func _values_differ(key: String, a: Variant, b: Variant) -> bool:
	if a == null:
		return true
	var spec: Dictionary = get_spec(key)
	var t: String = str(spec.get("type", "float"))
	if t == "float":
		return not is_equal_approx(float(a), float(b))
	if t == "array":
		return JSON.stringify(a) != JSON.stringify(b)
	if t == "string":
		return str(a) != str(b)
	if t == "int":
		return int(a) != int(b)
	return a != b


func apply_structured_tool_call(arguments: Dictionary, persist: bool = true) -> Dictionary:
	if bool(arguments.get("reset", false)):
		return reset_defaults(persist, "model")

	if arguments.has("settings") or arguments.has("interaction_rules") or arguments.has("right_hand_gauges") or arguments.has("live_json_patch"):
		return apply_live_json_patch(arguments, persist, "model", str(arguments.get("reason", "")))

	var preset_arg: String = str(arguments.get("preset", "")).strip_edges()
	if not preset_arg.is_empty():
		return apply_preset(preset_arg, persist, "model")

	var command_arg: String = str(arguments.get("command", "")).strip_edges()
	if not command_arg.is_empty():
		var parsed: Dictionary = parse_and_apply_voice_command(command_arg, persist)
		if bool(parsed.get("handled", false)):
			return parsed

	var setting_arg: String = str(arguments.get("setting", "")).strip_edges().to_lower()
	if not setting_arg.is_empty():
		var dir_arg: String = str(arguments.get("direction", "")).strip_edges().to_lower()
		var has_val: bool = arguments.has("value") and arguments.get("value") != null
		var keys_to_apply: Array[String] = []
		if setting_arg == "all_sensitivity" or setting_arg == "sensitivity" or setting_arg == "sensibilidad":
			keys_to_apply = ["pinch_sensitivity", "grip_sensitivity"]
		elif not get_spec(setting_arg).is_empty():
			keys_to_apply = [setting_arg]

		if not keys_to_apply.is_empty():
			if has_val:
				var patch: Dictionary = {}
				for k in keys_to_apply:
					patch[k] = arguments.get("value")
				return apply_settings_patch(patch, persist, str(arguments.get("reason", "")), "model")
			if dir_arg == "up" or dir_arg == "increase" or dir_arg == "subir":
				var patch_up: Dictionary = {}
				for k in keys_to_apply:
					var sp: Dictionary = get_spec(k)
					patch_up[k] = _coerce_value(k, get_float(k) + float(sp.get("step", 0.15)))
				return apply_settings_patch(patch_up, persist, str(arguments.get("reason", "")), "model")
			if dir_arg == "down" or dir_arg == "decrease" or dir_arg == "bajar":
				var patch_dn: Dictionary = {}
				for k in keys_to_apply:
					var sp: Dictionary = get_spec(k)
					patch_dn[k] = _coerce_value(k, get_float(k) - float(sp.get("step", 0.15)))
				return apply_settings_patch(patch_dn, persist, str(arguments.get("reason", "")), "model")
			if dir_arg == "toggle":
				var k0: String = keys_to_apply[0]
				var t_spec: Dictionary = get_spec(k0)
				if str(t_spec.get("type", "")) == "bool":
					return set_setting(k0, not get_bool(k0), persist, "model")
				return step_setting(k0, 1, 1, persist, "model")

	if not command_arg.is_empty():
		return {
			"ok": false,
			"handled": false,
			"changed_keys": [],
			"summary": "No pude interpretar el ajuste solicitado: %s" % command_arg,
			"settings": get_all_settings(),
		}
	return {
		"ok": true,
		"handled": true,
		"changed_keys": [],
		"summary": get_human_summary(),
		"settings": get_all_settings(),
		"interaction_rules": get_all_rules(),
		"live_document": get_live_document(),
	}
