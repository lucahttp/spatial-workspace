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

const SchemaScript := preload("res://scripts/xr/settings_schema.gd")
const VoiceParserScript := preload("res://scripts/xr/voice_command_parser.gd")

const DEFAULT_RIGHT_HAND_GAUGES: Array = SchemaScript.DEFAULT_RIGHT_HAND_GAUGES
const DEFAULT_LEFT_PALM_ACTIONS: Array = SchemaScript.DEFAULT_LEFT_PALM_ACTIONS
const RULE_SPECS := SchemaScript.RULE_SPECS
const SETTING_SPECS := SchemaScript.SETTING_SPECS
const PRESETS := SchemaScript.PRESETS
const SPANISH_NUMBERS := SchemaScript.SPANISH_NUMBERS

var _voice_parser: VoiceParserScript = null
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
			"collision_only":
				return "Solo colisión"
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




func _get_voice_parser() -> VoiceParserScript:
	if _voice_parser == null:
		_voice_parser = VoiceParserScript.new(self)
	return _voice_parser


static func normalize_text(text: String) -> String:
	return VoiceParserScript.normalize_text(text)


static func looks_like_settings_command(utterance: String) -> bool:
	return VoiceParserScript.looks_like_settings_command(utterance)


func parse_and_apply_voice_command(utterance: String, persist: bool = true) -> Dictionary:
	return _get_voice_parser().parse_and_apply_voice_command(utterance, persist)


func _try_xr_rule_phrase(norm: String, persist: bool) -> Dictionary:
	return _get_voice_parser()._try_xr_rule_phrase(norm, persist)


func _rule_phrase_result(key: String, value: Variant, persist: bool) -> Dictionary:
	return _get_voice_parser()._rule_phrase_result(key, value, persist)


func _rule_phrase_numeric(key: String, norm: String, persist: bool) -> Dictionary:
	return _get_voice_parser()._rule_phrase_numeric(key, norm, persist)


static func _extract_url_token(norm: String) -> String:
	return VoiceParserScript._extract_url_token(norm)


func _coerce_value(key: String, raw_val: Variant) -> Variant:
	return SchemaScript.coerce_value(key, raw_val)


func _values_differ(key: String, a: Variant, b: Variant) -> bool:
	return SchemaScript.values_differ(key, a, b)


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
