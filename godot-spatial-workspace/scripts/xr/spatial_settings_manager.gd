class_name SpatialSettingsManager
extends RefCounted
## Central runtime manager & bilingual voice command parser for all XR, hand,
## visual, audio, and workspace settings. Persists state in user://spatial_settings.json.

signal settings_changed(changed_keys: PackedStringArray, snapshot: Dictionary)

const SETTINGS_PATH := "user://spatial_settings.json"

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


func _init(auto_load: bool = true) -> void:
	_apply_defaults_in_memory()
	if auto_load:
		load_settings()


func _apply_defaults_in_memory() -> void:
	_values.clear()
	for key_var in SETTING_SPECS.keys():
		var key: String = str(key_var)
		var spec: Dictionary = SETTING_SPECS[key]
		_values[key] = spec["default"]


func load_settings(path: String = SETTINGS_PATH) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	var raw_txt: String = FileAccess.get_file_as_string(path)
	if raw_txt.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(raw_txt)
	if not (parsed is Dictionary):
		return false
	var data: Dictionary = parsed
	for key_var in data.keys():
		var key: String = str(key_var)
		if SETTING_SPECS.has(key):
			_values[key] = _coerce_value(key, data[key])
	return true


func save_settings(path: String = SETTINGS_PATH) -> bool:
	if path.is_empty():
		return false
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	var payload: Dictionary = _values.duplicate(true)
	payload["updated_at"] = Time.get_datetime_string_from_system()
	f.store_string(JSON.stringify(payload, "  "))
	f.flush()
	return true


func get_setting(key: String, fallback: Variant = null) -> Variant:
	if _values.has(key):
		return _values[key]
	if SETTING_SPECS.has(key):
		var spec: Dictionary = SETTING_SPECS[key]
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
	if SETTING_SPECS.has(key):
		var spec: Dictionary = SETTING_SPECS[key]
		return str(spec.get("label_es", key))
	return key


func format_value(key: String) -> String:
	if not SETTING_SPECS.has(key):
		return str(get_setting(key, ""))
	var spec: Dictionary = SETTING_SPECS[key]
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
		return v
	var num: float = get_float(key)
	var unit: String = str(spec.get("unit", ""))
	if unit == "%":
		return "%d%%" % int(round(num * 100.0))
	if unit == "x":
		return "%.2fx" % num
	if unit == "cm":
		return "%.1f cm" % num
	if unit == "s":
		return "%.2f s" % num
	return "%.3f" % num


func set_setting(key: String, value: Variant, persist: bool = true) -> Dictionary:
	if not SETTING_SPECS.has(key):
		return {"ok": false, "changed": false, "summary": "Ajuste desconocido: %s" % key}
	var coerced: Variant = _coerce_value(key, value)
	var prev: Variant = _values.get(key, null)
	var changed: bool = _values_differ(key, prev, coerced)
	_values[key] = coerced
	if persist:
		save_settings()
	var changed_arr: PackedStringArray = PackedStringArray([key])
	settings_changed.emit(changed_arr, get_all_settings())
	var summary: String = "%s: %s" % [get_label(key), format_value(key)]
	return {
		"ok": true,
		"changed": changed,
		"key": key,
		"value": coerced,
		"changed_keys": [key],
		"summary": summary,
		"settings": get_all_settings(),
	}


func step_setting(key: String, direction: int, steps: int = 1, persist: bool = true) -> Dictionary:
	if not SETTING_SPECS.has(key):
		return {"ok": false, "changed": false, "summary": "Ajuste desconocido: %s" % key}
	var spec: Dictionary = SETTING_SPECS[key]
	var t: String = str(spec.get("type", "float"))
	if t == "bool":
		return set_setting(key, direction > 0, persist)
	if t == "enum":
		var vals: Array = spec.get("values", [])
		if vals.is_empty():
			return {"ok": false, "changed": false, "summary": "Sin opciones"}
		var idx: int = vals.find(get_string(key))
		if idx < 0:
			idx = 0
		var next_idx: int = (idx + (1 if direction >= 0 else -1) * maxi(steps, 1) + vals.size() * 4) % vals.size()
		return set_setting(key, str(vals[next_idx]), persist)
	var cur: float = get_float(key)
	var step_sz: float = float(spec.get("step", 0.1)) * float(maxi(steps, 1))
	var next_val: float = cur + (step_sz if direction >= 0 else -step_sz)
	return set_setting(key, next_val, persist)


func apply_settings_patch(patch: Dictionary, persist: bool = true, summary_prefix: String = "") -> Dictionary:
	var changed_list: Array[String] = []
	for key_var in patch.keys():
		var key: String = str(key_var)
		if not SETTING_SPECS.has(key):
			continue
		var coerced: Variant = _coerce_value(key, patch[key_var])
		var prev: Variant = _values.get(key, null)
		if _values_differ(key, prev, coerced) or not _values.has(key):
			changed_list.append(key)
		_values[key] = coerced
	if persist:
		save_settings()
	var packed := PackedStringArray()
	for k in changed_list:
		packed.append(k)
	if not patch.is_empty():
		if packed.is_empty():
			for key_var in patch.keys():
				var ks: String = str(key_var)
				if SETTING_SPECS.has(ks):
					packed.append(ks)
		settings_changed.emit(packed, get_all_settings())

	var parts: Array[String] = []
	for key_var in patch.keys():
		var ks: String = str(key_var)
		if SETTING_SPECS.has(ks):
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
	}


func apply_preset(preset_name: String, persist: bool = true) -> Dictionary:
	var norm: String = normalize_text(preset_name)
	var resolved: String = ""
	if norm.contains("precis") or norm.contains("fino") or norm.contains("fine") or norm.contains("quirurg"):
		resolved = "preciso"
	elif norm.contains("rapid") or norm.contains("agil") or norm.contains("veloz") or norm.contains("fast") or norm.contains("snappy"):
		resolved = "rapido"
	elif norm.contains("minimal") or norm.contains("limpio") or norm.contains("clean"):
		resolved = "minimalista"
	elif norm.contains("accesib") or norm.contains("comodo") or norm.contains("suave"):
		resolved = "accesible"
	elif norm.contains("balance") or norm.contains("normal") or norm.contains("equilibr"):
		resolved = "balanceado"
	elif PRESETS.has(norm):
		resolved = norm

	if resolved.is_empty() or not PRESETS.has(resolved):
		return {"ok": false, "changed": false, "summary": "Preset no reconocido: %s" % preset_name}
	var preset_dict: Dictionary = PRESETS[resolved]
	var res: Dictionary = apply_settings_patch(preset_dict, persist, "Preset %s aplicado" % resolved.capitalize())
	res["preset"] = resolved
	return res


func reset_defaults(persist: bool = true) -> Dictionary:
	_apply_defaults_in_memory()
	if persist:
		save_settings()
	var keys := PackedStringArray()
	var keys_arr: Array[String] = []
	for k_var in SETTING_SPECS.keys():
		var ks: String = str(k_var)
		keys.append(ks)
		keys_arr.append(ks)
	settings_changed.emit(keys, get_all_settings())
	return {
		"ok": true,
		"changed": true,
		"changed_keys": keys_arr,
		"summary": "Ajustes XR y de manos restaurados a valores por defecto",
		"settings": get_all_settings(),
	}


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
	if (norm.contains("micro") or norm.contains("microfono")) and not norm.contains("umbral") and not norm.contains("sensibilidad") and not norm.contains("silencio") and not norm.contains("vad") and not norm.contains("pausa") and not norm.contains("sensible"):
		return true
	# Plain panel visibility toggles belong to Workspace / Needle, not GrabBar / XR visual settings
	var panel_words := ["editor", "wzed", "preview", "navegador", "browser", "transcripcion", "carrusel", "fuentes", "mapa", "grafo", "bandejas", "orquestador", "escaneo", "spatial lab"]
	var mentions_setting := norm.contains("barra") or norm.contains("snap") or norm.contains("orientar") or norm.contains("sensibilidad") or norm.contains("ajust")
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
			"ui_action": "",
			"is_query": false,
		}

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


func _parse_single_clause(norm: String, persist: bool) -> Dictionary:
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
			"ui_action": "",
			"is_query": false,
		}

	var first_key: String = targets[0]
	var spec: Dictionary = SETTING_SPECS.get(first_key, {})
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
			if SETTING_SPECS.has(k):
				var ks: Dictionary = SETTING_SPECS[k]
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
		var s_spec: Dictionary = SETTING_SPECS[tk]
		var s_sz: float = float(s_spec.get("step", 0.2)) * float(step_mult)
		patch_step[tk] = _coerce_value(tk, get_float(tk) + (s_sz if dir > 0 else -s_sz))
	var r_patch: Dictionary = apply_settings_patch(patch_step, persist)
	r_patch["handled"] = true
	r_patch["ui_action"] = ""
	r_patch["is_query"] = false
	return r_patch


func _detect_setting_targets(norm: String) -> Array[String]:
	var out: Array[String] = []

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
	var spec: Dictionary = SETTING_SPECS.get(key, {})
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
	elif unit == "x":
		if has_percent_sign or raw_num > 5.0:
			resolved = raw_num / 100.0
	elif key == "mic_vad_threshold" and (has_percent_sign or raw_num >= 1.0):
		resolved = raw_num / 100.0

	return {"found": true, "value": clampf(resolved, min_v, max_v)}


func _coerce_value(key: String, raw_val: Variant) -> Variant:
	var spec: Dictionary = SETTING_SPECS.get(key, {})
	var t: String = str(spec.get("type", "float"))
	if t == "bool":
		if raw_val is bool:
			return bool(raw_val)
		if raw_val is float or raw_val is int:
			return float(raw_val) != 0.0
		var s: String = str(raw_val).strip_edges().to_lower()
		return s == "true" or s == "1" or s == "on" or s == "si" or s == "sí"
	if t == "enum":
		var vals: Array = spec.get("values", [])
		var s_val: String = str(raw_val).strip_edges().to_lower()
		if vals.has(s_val):
			return s_val
		return spec.get("default", "")
	var min_v: float = float(spec.get("min", 0.0))
	var max_v: float = float(spec.get("max", 1.0))
	var f_val: float = float(raw_val)
	if is_nan(f_val) or is_inf(f_val):
		f_val = float(spec.get("default", 0.0))
	return clampf(roundf(f_val * 1000.0) / 1000.0, min_v, max_v)


func _values_differ(key: String, a: Variant, b: Variant) -> bool:
	if a == null:
		return true
	var spec: Dictionary = SETTING_SPECS.get(key, {})
	var t: String = str(spec.get("type", "float"))
	if t == "float":
		return not is_equal_approx(float(a), float(b))
	return a != b


func apply_structured_tool_call(arguments: Dictionary, persist: bool = true) -> Dictionary:
	if bool(arguments.get("reset", false)):
		return reset_defaults(persist)

	var preset_arg: String = str(arguments.get("preset", "")).strip_edges()
	if not preset_arg.is_empty():
		return apply_preset(preset_arg, persist)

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
		elif SETTING_SPECS.has(setting_arg):
			keys_to_apply = [setting_arg]

		if not keys_to_apply.is_empty():
			if has_val:
				var patch: Dictionary = {}
				for k in keys_to_apply:
					patch[k] = arguments.get("value")
				return apply_settings_patch(patch, persist)
			if dir_arg == "up" or dir_arg == "increase" or dir_arg == "subir":
				var patch_up: Dictionary = {}
				for k in keys_to_apply:
					var sp: Dictionary = SETTING_SPECS[k]
					patch_up[k] = _coerce_value(k, get_float(k) + float(sp.get("step", 0.15)))
				return apply_settings_patch(patch_up, persist)
			if dir_arg == "down" or dir_arg == "decrease" or dir_arg == "bajar":
				var patch_dn: Dictionary = {}
				for k in keys_to_apply:
					var sp: Dictionary = SETTING_SPECS[k]
					patch_dn[k] = _coerce_value(k, get_float(k) - float(sp.get("step", 0.15)))
				return apply_settings_patch(patch_dn, persist)
			if dir_arg == "toggle":
				var k0: String = keys_to_apply[0]
				var t_spec: Dictionary = SETTING_SPECS[k0]
				if str(t_spec.get("type", "")) == "bool":
					return set_setting(k0, not get_bool(k0), persist)
				return step_setting(k0, 1, 1, persist)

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
	}
