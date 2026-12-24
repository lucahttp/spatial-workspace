class_name SpatialSettingsSchema
extends RefCounted
## Declarative schema, presets, value coercion and formatting for XR settings
## and interaction rules. Extracted from SpatialSettingsManager so schema data
## and pure coercion helpers live independently of persistence and voice NLP.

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
	"sensor_lab",
	"mic_mute",
	"agent_studio",
	"toggle_mr",
	"desktop",
	"recenter",
	"spawn_note",
	"spotlight",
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
	"hover_dwell_detail_sec": {
		"type": "float",
		"default": 8.0,
		"min": 5.0,
		"max": 10.0,
		"step": 0.5,
		"unit": "s",
		"label_es": "Hover Prolongado (Detalle)",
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
	"pose_library_enabled": {
		"type": "bool",
		"default": true,
		"label": "Catálogo de poses plantilla",
		"label_es": "Catálogo de poses plantilla",
		"category": "Reglas XR",
	},
	"body_poses_enabled": {
		"type": "bool",
		"default": true,
		"label": "Poses relativas al cuerpo",
		"label_es": "Poses relativas al cuerpo",
		"category": "Reglas XR",
	},
	"interaction_profile": {
		"type": "enum",
		"default": "balanced",
		"options": ["balanced", "showcase", "editing"],
		"label": "Perfil de interaccion",
		"label_es": "Perfil de interaccion",
		"category": "Reglas XR",
	},
	"poke_sensitivity": {
		"type": "float",
		"default": 1.0,
		"min": 0.25,
		"max": 3.0,
		"step": 0.05,
		"label": "Sensibilidad Momentum Poke",
		"label_es": "Sensibilidad Momentum Poke",
		"category": "Reglas XR",
	},
	"poke_damping": {
		"type": "float",
		"default": 2.0,
		"min": 0.2,
		"max": 12.0,
		"step": 0.1,
		"unit": "1/s",
		"label": "Amortiguacion inercia Poke",
		"label_es": "Amortiguacion inercia Poke",
		"category": "Reglas XR",
	},
	"poke_max_speed": {
		"type": "float",
		"default": 6.0,
		"min": 0.5,
		"max": 12.0,
		"step": 0.5,
		"unit": "rad/s",
		"label": "Velocidad maxima Poke",
		"label_es": "Velocidad maxima Poke",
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
		"default": 0.24,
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
	"captions_enabled": {
		"type": "bool",
		"default": true,
		"label": "Subtítulos / Captions",
		"label_es": "Subtítulos / Captions",
		"category": "Accesibilidad",
	},
	"captions_font_scale": {
		"type": "float",
		"default": 1.0,
		"min": 0.8,
		"max": 1.5,
		"step": 0.1,
		"unit": "x",
		"label": "Escala Subtítulos",
		"label_es": "Escala Subtítulos",
		"category": "Accesibilidad",
	},
	"passthrough_enabled": {
		"type": "bool",
		"default": true,
		"label_es": "Passthrough Realidad Mixta",
		"category": "Realidad Mixta",
	},
	"room_mesh_mode": {
		"type": "enum",
		"values": ["occlusion", "wireframe", "neon", "collision_only"],
		"default": "occlusion",
		"label_es": "Visual Malla Habitación",
		"category": "Realidad Mixta",
	},
	"audio_volume": {
		"type": "float",
		"default": 0.50,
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
	"stt_provider_mode": {
		"type": "enum",
		"values": ["auto", "on_device", "lan", "cloud"],
		"default": "auto",
		"label": "Proveedor STT",
		"label_es": "Proveedor STT",
		"category": "Audio",
	},
	"stt_lan_url": {
		"type": "string",
		"default": "http://127.0.0.1:8178",
		"label": "URL STT LAN",
		"label_es": "URL STT LAN",
		"category": "Audio",
	},
	"stt_model": {
		"type": "string",
		"default": "large-v3-turbo",
		"label": "Modelo STT",
		"label_es": "Modelo STT",
		"category": "Audio",
	},
	"opencode_url": {
		"type": "string",
		"default": "http://127.0.0.1:4096",
		"label": "URL OpenCode",
		"label_es": "URL OpenCode",
		"category": "Agentes",
	},
	"opencode_model": {
		"type": "string",
		"default": "opencode-go/deepseek-v4.1-flash",
		"label": "Modelo OpenCode",
		"label_es": "Modelo OpenCode",
		"category": "Agentes",
	},
	"mcp_bridge_ws_url": {
		"type": "string",
		"default": "ws://127.0.0.1:4130/ws/godot",
		"label": "URL WS Bridge MCP",
		"label_es": "URL WS Bridge MCP",
		"category": "Agentes",
	},
	"agent_safety_mode": {
		"type": "enum",
		"values": ["dry_run", "guide", "drive"],
		"default": "drive",
		"label": "Modo seguridad agentes",
		"label_es": "Modo seguridad agentes",
		"category": "Agentes",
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


static func resolve_preset_key(preset_name: String) -> String:
	var p: String = preset_name.strip_edges().to_lower()
	if p in ["preciso", "precise", "fino", "estatico", "estabilidad", "estable", "precision"]:
		return "preciso"
	if p in ["rapido", "fast", "agil", "responsivo", "dinamico", "quick"]:
		return "rapido"
	if p in ["minimalista", "minimal", "limpio", "clean", "sin distracciones"]:
		return "minimalista"
	if p in ["accesible", "accessible", "facil", "comodo", "suave"]:
		return "accesible"
	if p in ["balanceado", "balanced", "normal", "default", "estandar", "medio"]:
		return "balanceado"
	return ""


static func coerce_value(key: String, raw_val: Variant) -> Variant:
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




static func values_differ(key: String, a: Variant, b: Variant) -> bool:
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


