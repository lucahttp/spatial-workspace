class_name SpatialVoiceCommandParser
extends RefCounted
## Bilingual (ES/EN) natural-language voice command parser for XR settings,
## interaction rules and comfort presets. Extracted from SpatialSettingsManager
## so NLP heuristics can be tested and evolved independently of persistence.

const SchemaScript := preload("res://scripts/xr/settings_schema.gd")

var _mgr_ref: WeakRef = null


func _init(manager: Object = null) -> void:
	bind_manager(manager)


func bind_manager(manager: Object) -> void:
	_mgr_ref = weakref(manager) if manager != null else null


func _m() -> Object:
	return _mgr_ref.get_ref() if _mgr_ref != null else null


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
			"settings": _m().get_all_settings(),
			"interaction_rules": _m().get_all_rules(),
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
				var cur_gauges: Array[String] = _m().get_right_hand_gauges()
				cur_gauges.erase(g_key)
				cur_gauges.push_front(g_key)
				var g_res: Dictionary = _m().set_right_hand_gauges(cur_gauges, persist, "voice")
				g_res["handled"] = true
				g_res["ui_action"] = "open_gauges"
				g_res["is_query"] = false
				g_res["summary"] = "Gauge '%s' agregado a mano derecha" % _m().get_label(g_key)
				return g_res
		if norm.contains("fija") or norm.contains("ancla") or norm.contains("pin"):
			return {"handled": true, "changed_keys": [], "summary": "Barra de gauges fijada en el espacio", "settings": _m().get_all_settings(), "interaction_rules": _m().get_all_rules(), "ui_action": "pin_gauges", "is_query": false}
		if norm.contains("suelta") or norm.contains("solt") or norm.contains("desancla") or norm.contains("desfija"):
			return {"handled": true, "changed_keys": [], "summary": "Barra de gauges liberada", "settings": _m().get_all_settings(), "interaction_rules": _m().get_all_rules(), "ui_action": "unpin_gauges", "is_query": false}
		if norm.contains("cierra") or norm.contains("cerra") or norm.contains("oculta") or norm.contains("esconde") or norm.contains("saca") or norm.contains("close") or norm.contains("hide"):
			return {"handled": true, "changed_keys": [], "summary": "Barra de gauges cerrada", "settings": _m().get_all_settings(), "interaction_rules": _m().get_all_rules(), "ui_action": "close_gauges", "is_query": false}
		if norm.contains("abre") or norm.contains("abri") or norm.contains("muestra") or norm.contains("mostra") or norm.contains("ver ") or norm.contains("activa") or norm.contains("open") or norm.contains("show"):
			return {"handled": true, "changed_keys": [], "summary": "Mostrando gauges en tu mano derecha", "settings": _m().get_all_settings(), "interaction_rules": _m().get_all_rules(), "ui_action": "open_gauges", "is_query": false}

	# 1. Explicit UI open/close commands for Settings view
	if (norm.contains("ajuste") or norm.contains("configuracion") or norm.contains("settings") or norm.contains("calibracion")) and not _contains_mutation_verb(norm):
		if norm.contains("cierra") or norm.contains("cerra") or norm.contains("oculta") or norm.contains("saca") or norm.contains("close") or norm.contains("hide"):
			return {
				"handled": true,
				"changed_keys": [],
				"summary": "Panel de ajustes cerrado",
				"settings": _m().get_all_settings(),
				"ui_action": "close_settings",
				"is_query": false,
			}
		if norm.contains("que ") or norm.contains("cual") or norm.contains("como estan") or norm.contains("how ") or norm.contains("what "):
			return {
				"handled": true,
				"changed_keys": [],
				"summary": _m().get_human_summary(),
				"settings": _m().get_all_settings(),
				"ui_action": "open_settings",
				"is_query": true,
			}
		if norm.contains("abre") or norm.contains("abri") or norm.contains("muestra") or norm.contains("mostra") or norm.contains("ver ") or norm.contains("open") or norm.contains("show"):
			return {
				"handled": true,
				"changed_keys": [],
				"summary": "Abriendo ajustes de manos y XR",
				"settings": _m().get_all_settings(),
				"ui_action": "open_settings",
				"is_query": false,
			}

	# 2. Query current settings / sensitivity
	if (norm.contains("que sensibilidad") or norm.contains("como esta la sensibilidad") or norm.contains("cuales son mis ajustes") or norm.contains("que ajustes tengo") or norm.contains("estado de ajustes")):
		return {
			"handled": true,
			"changed_keys": [],
			"summary": _m().get_human_summary(),
			"settings": _m().get_all_settings(),
			"ui_action": "open_settings",
			"is_query": true,
		}

	# 3. Full reset (strictly scoped to settings/sensibilidad/configuracion/valores)
	var asks_reset := norm.contains("restaur") or norm.contains("reset") or norm.contains("reinicia") or norm.contains("valores de fabrica") or norm.contains("por defecto") or norm.contains("default")
	var mentions_reset_scope := norm.contains("ajuste") or norm.contains("configuracion") or norm.contains("settings") or norm.contains("todo") or norm.contains("fabrica") or norm.contains("valores")
	if asks_reset and mentions_reset_scope and _detect_setting_targets(norm).is_empty():
		var reset_res: Dictionary = _m().reset_defaults(persist)
		reset_res["handled"] = true
		reset_res["ui_action"] = ""
		reset_res["is_query"] = false
		return reset_res

	# 4. Presets
	if norm.contains("preset") or norm.contains("modo preciso") or norm.contains("modo rapido") or norm.contains("modo balanceado") or norm.contains("modo minimalista") or norm.contains("modo accesible") or norm.contains("perfil preciso") or norm.contains("perfil rapido"):
		var p_res: Dictionary = _m().apply_preset(norm, persist)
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
				"settings": _m().get_all_settings(),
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
		var r_j: Dictionary = _m().apply_settings_patch({
			"pointer_smoothing": _m().get_float("pointer_smoothing") + 0.20,
			"pinch_lock_strength": _m().get_float("pinch_lock_strength") + 0.15,
		}, persist, "Estabilización anti-temblor", "voice_model")
		r_j["handled"] = true
		r_j["ui_action"] = ""
		r_j["is_query"] = false
		return r_j
	if norm.contains("mueven las tarjetas") or norm.contains("mueve al hacer clic") or norm.contains("arrastra sin querer") or norm.contains("mueve al pellizcar"):
		var r_d: Dictionary = _m().apply_settings_patch({
			"pinch_drag_threshold_cm": _m().get_float("pinch_drag_threshold_cm") + 1.0,
			"pinch_lock_strength": _m().get_float("pinch_lock_strength") + 0.15,
		}, persist, "Click firme sin arrastre accidental", "voice_model")
		r_d["handled"] = true
		r_d["ui_action"] = ""
		r_d["is_query"] = false
		return r_d
	if norm.contains("no me toma el pinch") or norm.contains("no detecta pinza") or norm.contains("cuesta pellizcar") or norm.contains("cuesta hacer pinza"):
		var r_p: Dictionary = _m().apply_settings_patch({
			"pinch_sensitivity": _m().get_float("pinch_sensitivity") + 0.25,
		}, persist, "Pinza más sensible", "voice_model")
		r_p["handled"] = true
		r_p["ui_action"] = ""
		r_p["is_query"] = false
		return r_p
	if norm.contains("hace pinch solo") or norm.contains("clicks accidentales") or norm.contains("clics accidentales") or norm.contains("pellizca solo"):
		var r_lp: Dictionary = _m().apply_settings_patch({
			"pinch_sensitivity": _m().get_float("pinch_sensitivity") - 0.25,
		}, persist, "Menos clicks accidentales", "voice_model")
		r_lp["handled"] = true
		r_lp["ui_action"] = ""
		r_lp["is_query"] = false
		return r_lp
	if norm.contains("cuesta agarrar") or norm.contains("no agarra") or norm.contains("no me toma el agarre"):
		var r_g: Dictionary = _m().apply_settings_patch({
			"grip_sensitivity": _m().get_float("grip_sensitivity") + 0.25,
			"direct_grab_radius_cm": _m().get_float("direct_grab_radius_cm") + 3.0,
		}, persist, "Agarre más amplio y sensible", "voice_model")
		r_g["handled"] = true
		r_g["ui_action"] = ""
		r_g["is_query"] = false
		return r_g
	if norm.contains("se me pegan") or norm.contains("se queda pegado") or norm.contains("se quedan pegadas") or norm.contains("me quedan pegadas") or norm.contains("agarra solo") or norm.contains("agarres accidentales"):
		var r_sg: Dictionary = _m().apply_settings_patch({
			"grip_sensitivity": maxf(0.30, _m().get_float("grip_sensitivity") - 0.20),
			"pinch_drag_threshold_cm": _m().get_float("pinch_drag_threshold_cm") + 0.5,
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

	# Special phrase: room mesh mode ("malla wireframe", "malla neon", "malla oclusion", "solo colision")
	if norm.contains("malla") or norm.contains("mesh") or norm.contains("wireframe") or norm.contains("oclusion") or norm.contains("colision"):
		var target_mode := ""
		if norm.contains("wireframe") or norm.contains("alambre"):
			target_mode = "wireframe"
		elif norm.contains("neon"):
			target_mode = "neon"
		elif norm.contains("colision") or norm.contains("colisionador") or norm.contains("collider"):
			target_mode = "collision_only"
		elif norm.contains("oclusion") or norm.contains("occlusion"):
			target_mode = "occlusion"
		if not target_mode.is_empty():
			var r_mesh: Dictionary = _m().set_setting("room_mesh_mode", target_mode, persist)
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
			"settings": _m().get_all_settings(),
			"interaction_rules": _m().get_all_rules(),
			"ui_action": "",
			"is_query": false,
		}

	var first_key: String = targets[0]
	var spec: Dictionary = SchemaScript.get_spec(first_key)
	var spec_type: String = str(spec.get("type", "float"))

	# Special bool phrases where "modo vr" disables passthrough and "modo mr" enables it
	if first_key == "passthrough_enabled":
		if norm.contains("modo vr") or norm.contains("vr puro") or norm.contains("inmersivo") or _has_disable_intent(norm):
			var r_vr: Dictionary = _m().set_setting("passthrough_enabled", false, persist)
			r_vr["handled"] = true
			r_vr["ui_action"] = ""
			r_vr["is_query"] = false
			return r_vr
		if norm.contains("modo mr") or norm.contains("realidad mixta") or norm.contains("camara real") or _has_enable_intent(norm):
			var r_mr: Dictionary = _m().set_setting("passthrough_enabled", true, persist)
			r_mr["handled"] = true
			r_mr["ui_action"] = ""
			r_mr["is_query"] = false
			return r_mr

	# Per-setting reset ("sensibilidad por defecto")
	if norm.contains("por defecto") or norm.contains("default"):
		var patch_def: Dictionary = {}
		for k in targets:
			var ks: Dictionary = SchemaScript.get_spec(k)
			if not ks.is_empty():
				patch_def[k] = ks["default"]
		var r_def: Dictionary = _m().apply_settings_patch(patch_def, persist)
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
				b_val = not _m().get_bool(first_key)
			else:
				return {"handled": false, "changed_keys": [], "summary": "", "settings": _m().get_all_settings(), "ui_action": "", "is_query": false}
		else:
			var want_enable := _has_enable_intent(norm)
			var want_disable := _has_disable_intent(norm)
			if not want_enable and not want_disable:
				if norm.contains("alterna") or norm.contains("toggle") or norm.contains("cambia") or norm.contains("conmuta"):
					want_enable = not _m().get_bool(first_key)
				else:
					return {"handled": false, "changed_keys": [], "summary": "", "settings": _m().get_all_settings(), "ui_action": "", "is_query": false}
			b_val = true if want_enable else false
		var r_bool: Dictionary = _m().set_setting(first_key, b_val, persist)
		r_bool["handled"] = true
		r_bool["ui_action"] = ""
		r_bool["is_query"] = false
		return r_bool

	# Explicit numeric value ("al 80%", "en 1.5", "a 3 cm", "al maximo", "al minimo")
	var explicit_num: Dictionary = _extract_numeric_target(norm, first_key)
	if bool(explicit_num.get("found", false)):
		var num_val: float = float(explicit_num["value"])
		if targets.size() == 1:
			var r_num: Dictionary = _m().set_setting(first_key, num_val, persist)
			r_num["handled"] = true
			r_num["ui_action"] = ""
			r_num["is_query"] = false
			return r_num
		var multi_patch: Dictionary = {}
		for tk in targets:
			multi_patch[tk] = num_val
		var r_multi: Dictionary = _m().apply_settings_patch(multi_patch, persist)
		r_multi["handled"] = true
		r_multi["ui_action"] = ""
		r_multi["is_query"] = false
		return r_multi

	# Hand skeleton hide/show shortcuts map to opacity 0.0 / 1.0
	if first_key == "hand_skeleton_opacity":
		if _has_disable_intent(norm):
			var r_hide_h: Dictionary = _m().set_setting("hand_skeleton_opacity", 0.0, persist)
			r_hide_h["handled"] = true
			r_hide_h["ui_action"] = ""
			r_hide_h["is_query"] = false
			return r_hide_h
		if _has_enable_intent(norm):
			var r_show_h: Dictionary = _m().set_setting("hand_skeleton_opacity", 1.0, persist)
			r_show_h["handled"] = true
			r_show_h["ui_action"] = ""
			r_show_h["is_query"] = false
			return r_show_h

	# Audio mute/unmute via "activa/apaga" or relative direction
	var dir: int = _detect_direction(norm, first_key)
	if dir == 0:
		# Special: haptic or volume on/off phrases
		if (first_key == "haptic_strength" or first_key == "audio_volume") and _has_disable_intent(norm):
			var r_zero: Dictionary = _m().set_setting(first_key, 0.0, persist)
			r_zero["handled"] = true
			r_zero["ui_action"] = ""
			r_zero["is_query"] = false
			return r_zero
		return {"handled": false, "changed_keys": [], "summary": "", "settings": _m().get_all_settings(), "ui_action": "", "is_query": false}

	var step_mult := 2 if (norm.contains("mucho") or norm.contains("bastante") or norm.contains("doble") or norm.contains("fuerte")) else 1
	if targets.size() == 1:
		var r_step: Dictionary = _m().step_setting(first_key, dir, step_mult, persist)
		r_step["handled"] = true
		r_step["ui_action"] = ""
		r_step["is_query"] = false
		return r_step

	var patch_step: Dictionary = {}
	for tk in targets:
		var s_spec: Dictionary = SchemaScript.get_spec(tk)
		var s_sz: float = float(s_spec.get("step", 0.2)) * float(step_mult)
		patch_step[tk] = SchemaScript.coerce_value(tk, _m().get_float(tk) + (s_sz if dir > 0 else -s_sz))
	var r_patch: Dictionary = _m().apply_settings_patch(patch_step, persist)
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
	if SchemaScript.get_spec(key).is_empty():
		return {"handled": false}
	var res: Dictionary = _m().set_setting(key, value, persist, "voice")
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
		var res: Dictionary = _m().step_setting(key, dir, 1, persist, "voice")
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
	var spec: Dictionary = SchemaScript.get_spec(key)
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
			if SchemaScript.SPANISH_NUMBERS.has(tok):
				raw_num = float(SchemaScript.SPANISH_NUMBERS[tok])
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

