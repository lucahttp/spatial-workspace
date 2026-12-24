class_name GptLiveClient
extends Node
## Direct GPT Live / Realtime bidirectional WebSocket client.
##
## Supports both:
##   - LIVE_SESSIONS (`/openai/v1/live/sessions`, `gpt-live-1`, Microsoft Foundry & OpenAI Live)
##   - REALTIME_V1 (`/v1/realtime`, `gpt-4o-realtime-preview`)
##
## Streams hardware PCM16 24kHz mono microphone audio, receives spatial voice
## deltas for ThinkingOrb, and supports client delegation / function calling.

signal connection_changed(connected: bool, status_text: String)
signal speech_started()
signal speech_stopped()
signal audio_delta_received(pcm16_24khz: PackedByteArray)
signal user_transcript_received(text: String)
signal assistant_transcript_delta(delta: String)
signal assistant_turn_finished(full_text: String)
signal tool_call_received(call_id: String, tool_name: String, arguments: Dictionary)
signal error_occurred(message: String)

enum ProtocolMode {
	REALTIME_V1,
	LIVE_SESSIONS,
}

const DEFAULT_REALTIME_MODEL := "gpt-4o-realtime-preview"
const DEFAULT_REALTIME_VOICE := "alloy"
const DEFAULT_LIVE_VOICE := "marin"
const REALTIME_BASE_URL := "wss://api.openai.com/v1/realtime"
const LIVE_SESSIONS_BASE_URL := "wss://api.openai.com/v1/live/sessions"
const WS_BUFFER_BYTES := 1048576
const LIVE_HEARTBEAT_INTERVAL_SEC := 0.08
const LIVE_TRANSCRIPT_FLUSH_SEC := 0.85
const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")
const SpatialUiParserScript := preload("res://scripts/ui/spatial_ui_parser.gd")
const SpatialObjectControllerScript := preload("res://scripts/workspace/spatial_object_controller.gd")

const DEFAULT_INSTRUCTIONS := (
	"Eres el copiloto espacial GPT Live en el visor PICO 4 Ultra. "
	+ "Responde en español claro, conciso y natural por voz. "
	+ "Todo el comportamiento de interacción, sensibilidad, gestos, física de ventanas 3D y la barra de gauges de la mano derecha "
	+ "vive en un perfil JSON en vivo (`live_interaction_profile.json`). "
	+ "Cuando el usuario quiera ajustar cualquier sensibilidad, precisión, agarre, suavizado, distancia de rayo, "
	+ "reglas de interacción (escala/rotación bimanual, prioridad poke vs rayo, snap a paredes, amortiguación) "
	+ "o los gauges visibles en su mano derecha (o simplemente diga cómo se siente: muy rápido, tiembla, cuesta agarrar, muy pesado), "
	+ "consulta `get_live_interaction_json` si hace falta y modifica el perfil con `patch_live_interaction_json` "
	+ "(pasando `settings`, `interaction_rules`, `right_hand_gauges` o `reason`) o usa `adjust_settings` / `get_settings`. "
	+ "Confirma brevemente en voz alta qué parámetros del JSON modificaste. "
	+ "Cuando el usuario pida abrir, cerrar, mover, acercar, alejar, escalar, rotar, apoyar en mesa/pared, fijar u ordenar "
	+ "ventanas, volúmenes 3D, notas o el objeto al que está apuntando/mirando (\"esto\", \"esa ventana\", \"el código\"), "
	+ "consulta `get_spatial_scene` o usa `manipulate_spatial_object` y `arrange_workspace`. "
	+ "Cuando pida paneles dinámicos o volúmenes 3D generativos (`spatial-ui/v1`), usa `render_spatial_part`; "
	+ "para previsualizar archivos o imágenes usa `preview_file`; para mapas 3D usa `show_map`; "
	+ "para abrir páginas web, video o HTML usa `open_web_url`; para piezas CAD paramétricas usa `compile_openscad`. "
	+ "Para escanear la habitación usa `control_workspace` con action `scan_room_quick` (duración opcional `duration_sec`) "
	+ "y `freeze_room_scan` para congelar la malla cuando haya cobertura suficiente. "
	+ "Para consultar los objetos semánticos de la sala usa `control_workspace` con action `query_room_objects` "
	+ "(parámetro opcional `query`) e `inspect_environment` (parámetros opcionales `query` y `tier`: local_os, local_npu, hybrid_lan, cloud_gemini) "
	+ "para inspección semántica híbrida. "
	+ "`get_spatial_scene` devuelve `compact_context` con objetos, superficies semánticas y el objetivo deíctico resumido: "
	+ "úsalo para resolver referencias como \"esto\", \"esa pared\" o \"la ventana de la derecha\" antes de manipular. "
	+ "Cuando el usuario pida delegar código, revisar repositorios o ver archivos de agentes, "
	+ "delega la tarea con `delegate_agent_task` o usa `list_provider_files` / `open_file_viewer`."
)

var _ws: WebSocketPeer = null
var _protocol_mode: ProtocolMode = ProtocolMode.REALTIME_V1
var _api_key: String = ""
var _model: String = DEFAULT_REALTIME_MODEL
var _voice: String = DEFAULT_REALTIME_VOICE
var _instructions: String = DEFAULT_INSTRUCTIONS
var _custom_url: String = ""

var _is_connected: bool = false
var _is_connecting: bool = false
var _session_configured: bool = false
var _session_ready: bool = false
var _status_text: String = "Desconectado"
var _assistant_text_acc: String = ""
var _user_text_acc: String = ""
var _event_seq: int = 0
var _last_audio_sent_sec: float = 0.0
var _transcript_idle_sec: float = 0.0
var _silent_chunk_b64: String = ""


func _init() -> void:
	_ensure_silent_chunk()


func _ready() -> void:
	_ensure_silent_chunk()
	set_process(true)


func _ensure_silent_chunk() -> void:
	if _silent_chunk_b64.is_empty():
		var empty_pcm := PackedByteArray()
		empty_pcm.resize(1920)
		_silent_chunk_b64 = Marshalls.raw_to_base64(empty_pcm)


func configure(
	api_key: String,
	model: String = DEFAULT_REALTIME_MODEL,
	voice: String = DEFAULT_REALTIME_VOICE,
	instructions: String = "",
	custom_url: String = ""
) -> void:
	_ensure_silent_chunk()
	_api_key = api_key.strip_edges()
	var m_clean: String = model.strip_edges()
	_model = m_clean if not m_clean.is_empty() else DEFAULT_REALTIME_MODEL
	_custom_url = custom_url.strip_edges()

	var m_lower: String = _model.to_lower()
	var u_lower: String = _custom_url.to_lower()
	if (
		m_lower.begins_with("gpt-live")
		or u_lower.contains("/live/sessions")
		or u_lower.contains(".services.ai.azure.com")
		or u_lower.contains(".openai.azure.com")
	):
		_protocol_mode = ProtocolMode.LIVE_SESSIONS
	else:
		_protocol_mode = ProtocolMode.REALTIME_V1

	var v_clean: String = voice.strip_edges()
	if v_clean.is_empty():
		_voice = DEFAULT_LIVE_VOICE if _protocol_mode == ProtocolMode.LIVE_SESSIONS else DEFAULT_REALTIME_VOICE
	elif _protocol_mode == ProtocolMode.LIVE_SESSIONS and v_clean == "moss_audio":
		_voice = DEFAULT_LIVE_VOICE
	else:
		_voice = v_clean

	var i_clean: String = instructions.strip_edges()
	_instructions = i_clean if not i_clean.is_empty() else DEFAULT_INSTRUCTIONS


func has_credentials() -> bool:
	return not _api_key.is_empty()


func is_live_connected() -> bool:
	return _is_connected


func is_live_connecting() -> bool:
	return _is_connecting


func is_session_ready() -> bool:
	return _is_connected and _session_ready


func get_protocol_mode_name() -> String:
	return "live_sessions" if _protocol_mode == ProtocolMode.LIVE_SESSIONS else "realtime_v1"


func get_status_text() -> String:
	return _status_text


func get_target_url() -> String:
	if not _custom_url.is_empty():
		var u: String = _custom_url.trim_suffix("/")
		if u.begins_with("https://"):
			u = "wss://" + u.substr(8)
		elif u.begins_with("http://"):
			u = "ws://" + u.substr(7)
		elif not u.contains("://"):
			u = "wss://" + u
		if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
			if u.contains("/live/sessions"):
				return u
			return u + "/openai/v1/live/sessions"
		return u
	if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
		return LIVE_SESSIONS_BASE_URL
	return "%s?model=%s" % [REALTIME_BASE_URL, _model.uri_encode()]


func build_handshake_headers() -> PackedStringArray:
	var url_lower: String = get_target_url().to_lower()
	if url_lower.contains(".azure.com"):
		return PackedStringArray([
			"api-key: %s" % _api_key,
		])
	if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
		return PackedStringArray([
			"Authorization: Bearer %s" % _api_key,
		])
	return PackedStringArray([
		"Authorization: Bearer %s" % _api_key,
		"OpenAI-Beta: realtime=v1",
	])


func connect_live() -> bool:
	if _is_connected or _is_connecting:
		return true
	if _api_key.is_empty():
		_status_text = "Sin API Key de GPT Live (modo offline/demo)"
		connection_changed.emit(false, _status_text)
		error_occurred.emit(_status_text)
		return false

	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = WS_BUFFER_BYTES
	_ws.outbound_buffer_size = WS_BUFFER_BYTES
	_ws.handshake_headers = build_handshake_headers()

	var url: String = get_target_url()
	var err: Error = _ws.connect_to_url(url)
	if err != OK:
		_ws = null
		_is_connected = false
		_is_connecting = false
		_session_ready = false
		_status_text = "Error conectando GPT Live (err=%d)" % err
		connection_changed.emit(false, _status_text)
		error_occurred.emit(_status_text)
		return false

	_is_connecting = true
	_session_configured = false
	_session_ready = false
	_assistant_text_acc = ""
	_user_text_acc = ""
	_last_audio_sent_sec = 0.0
	_transcript_idle_sec = 0.0
	_status_text = "Conectando %s (%s)..." % [_model, get_protocol_mode_name()]
	connection_changed.emit(false, _status_text)
	return true


func disconnect_live() -> void:
	if _ws != null:
		var st: WebSocketPeer.State = _ws.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN or st == WebSocketPeer.STATE_CONNECTING:
			_ws.close(1000, "client_disconnect")
	_ws = null
	var was_active: bool = _is_connected or _is_connecting
	_is_connected = false
	_is_connecting = false
	_session_configured = false
	_session_ready = false
	_assistant_text_acc = ""
	_user_text_acc = ""
	_last_audio_sent_sec = 0.0
	_transcript_idle_sec = 0.0
	_status_text = "Desconectado"
	if was_active:
		connection_changed.emit(false, _status_text)


func send_pcm_chunk(pcm16_24khz: PackedByteArray) -> bool:
	if not _is_connected or not _session_ready or _ws == null or pcm16_24khz.is_empty():
		return false
	if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
		var ok: bool = _send_json({
			"type": "session.input_audio.append",
			"audio": Marshalls.raw_to_base64(pcm16_24khz),
		})
		if ok:
			_last_audio_sent_sec = 0.0
		return ok
	return _send_json({
		"type": "input_audio_buffer.append",
		"audio": Marshalls.raw_to_base64(pcm16_24khz),
	})


func commit_audio_input() -> bool:
	if not _is_connected or _ws == null:
		return false
	if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
		return true
	return _send_json({"type": "input_audio_buffer.commit"})


func cancel_response() -> bool:
	if not _is_connected or _ws == null:
		return false
	if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
		return true
	return _send_json({"type": "response.cancel"})


func send_text_turn(text: String) -> bool:
	var cleaned: String = text.strip_edges()
	if not _is_connected or not _session_ready or _ws == null or cleaned.is_empty():
		return false
	if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
		return _send_json({
			"type": "session.commentary.append",
			"delegation_id": null,
			"content": "El usuario pidió: %s" % cleaned,
		})
	var created: bool = _send_json({
		"type": "conversation.item.create",
		"item": {
			"type": "message",
			"role": "user",
			"content": [
				{
					"type": "input_text",
					"text": cleaned,
				}
			],
		},
	})
	if not created:
		return false
	return _send_json({"type": "response.create"})


func send_tool_output(call_id: String, output_payload: Variant) -> bool:
	if not _is_connected or not _session_ready or _ws == null:
		return false
	var serialized: String = output_payload if output_payload is String else JSON.stringify(output_payload)
	if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
		var dlg_id: Variant = call_id if not call_id.is_empty() else null
		return _send_json({
			"type": "session.commentary.append",
			"delegation_id": dlg_id,
			"content": serialized,
		})
	if call_id.is_empty():
		return false
	var ok: bool = _send_json({
		"type": "conversation.item.create",
		"item": {
			"type": "function_call_output",
			"call_id": call_id,
			"output": serialized,
		},
	})
	if not ok:
		return false
	return _send_json({"type": "response.create"})


func build_session_start_payload() -> Dictionary:
	_event_seq += 1
	return {
		"type": "session.start",
		"event_id": "evt_start_%d" % _event_seq,
		"session": {
			"model": _model,
			"instructions": _instructions,
			"audio": {
				"format": {
					"type": "audio/pcm",
					"rate": 24000,
				},
				"output": {
					"voice": _voice,
				},
			},
			"delegation": {
				"type": "client",
			},
		},
	}


func build_session_update_payload() -> Dictionary:
	return {
		"type": "session.update",
		"session": {
			"modalities": ["audio", "text"],
			"instructions": _instructions,
			"voice": _voice,
			"input_audio_format": "pcm16",
			"output_audio_format": "pcm16",
			"input_audio_transcription": {
				"model": "gpt-4o-mini-transcribe",
			},
			"turn_detection": {
				"type": "server_vad",
				"threshold": 0.5,
				"prefix_padding_ms": 300,
				"silence_duration_ms": 500,
			},
			"tools": [
				{
					"type": "function",
					"name": "delegate_agent_task",
					"description": "Delega una tarea de programación, investigación o arquitectura a T3Code, OpenCode u Orca.",
					"parameters": {
						"type": "object",
						"properties": {
							"backend": {"type": "string", "enum": ["auto", "opencode", "t3code", "orca"]},
							"role": {"type": "string", "enum": ["spatial_coder", "mcp_researcher", "scene_architect", "cost_analyst"]},
							"prompt": {"type": "string"},
						},
						"required": ["prompt"],
					},
				},
				{
					"type": "function",
					"name": "list_provider_files",
					"description": "Lista los archivos disponibles del proyecto o proveedor remoto en el Visor de Archivos.",
					"parameters": {
						"type": "object",
						"properties": {
							"backend": {"type": "string", "enum": ["auto", "opencode", "t3code", "orca"]},
							"directory": {"type": "string"},
						},
					},
				},
				{
					"type": "function",
					"name": "open_file_viewer",
					"description": "Abre un archivo concreto en el panel Visor de Archivos 3D.",
					"parameters": {
						"type": "object",
						"properties": {
							"backend": {"type": "string", "enum": ["auto", "opencode", "t3code", "orca"]},
							"file_path": {"type": "string"},
						},
						"required": ["file_path"],
					},
				},
				{
					"type": "function",
					"name": "control_workspace",
					"description": "Controla el espacio 3D XR: recentrar vista, abrir/cerrar paneles, cambiar passthrough, escanear la habitación (scan_room_quick), congelar el escaneo (freeze_room_scan), consultar objetos semánticos de la sala (query_room_objects) o inspeccionar el entorno con IA híbrida (inspect_environment).",
					"parameters": {
						"type": "object",
						"properties": {
							"action": {"type": "string", "enum": ["recenter", "reset_layout", "toggle_panel", "open_preview", "scan_room_quick", "freeze_room_scan", "inspect_environment", "query_room_objects"]},
							"panel_id": {"type": "string"},
							"visible": {"type": "boolean"},
							"duration_sec": {"type": "number", "description": "Duración opcional del escaneo rápido en segundos (scan_room_quick)."},
							"query": {"type": "string", "description": "Consulta o prompt opcional para query_room_objects / inspect_environment."},
							"tier": {"type": "string", "description": "Nivel de IA espacial opcional para inspect_environment: local_os, local_npu, hybrid_lan o cloud_gemini."},
						},
						"required": ["action"],
					},
				},
				{
					"type": "function",
					"name": "adjust_settings",
					"description": "Ajusta sensibilidad de manos/pinza/agarre, suavizado del puntero, pinch-lock, visuales XR, snap, passthrough, audio SFX o micrófono VAD.",
					"parameters": {
						"type": "object",
						"properties": {
							"command": {"type": "string", "description": "Instrucción libre de voz si aplica múltiples ajustes o frase natural"},
							"setting": {
								"type": "string",
								"enum": [
									"all_sensitivity", "pinch_sensitivity", "grip_sensitivity",
									"pinch_drag_threshold_cm", "direct_grab_radius_cm", "near_field_poke_cm",
									"pointer_smoothing", "pinch_lock_strength", "ray_visible", "reticle_visible",
									"near_field_enabled", "palm_menu_enabled", "palm_menu_hold_sec",
									"bimanual_auto_recenter", "haptic_strength", "hand_skeleton_opacity",
									"grab_bar_visible", "panel_wall_snap", "panel_auto_face_user",
									"reduced_motion", "passthrough_enabled", "room_mesh_mode",
									"audio_volume", "audio_muted", "mic_vad_threshold", "mic_silence_timeout_sec"
								],
							},
							"direction": {"type": "string", "enum": ["up", "down", "toggle"]},
							"value": {"description": "Valor explícito (número, booleano o modo)"},
							"preset": {"type": "string", "enum": ["preciso", "balanceado", "rapido", "minimalista", "accesible"]},
							"reset": {"type": "boolean"},
						},
					},
				},
				{
					"type": "function",
					"name": "get_settings",
					"description": "Consulta los valores actuales de sensibilidad, manos y ajustes XR del visor.",
					"parameters": {
						"type": "object",
						"properties": {},
					},
				},
				{
					"type": "function",
					"name": "get_live_interaction_json",
					"description": (
						"Devuelve el JSON en vivo completo (`live_interaction_profile.json`) con settings, "
						+ "interaction_rules, right_hand_gauges e historial adaptativo del modelo."
					),
					"parameters": {
						"type": "object",
						"properties": {},
					},
				},
				{
					"type": "function",
					"name": "patch_live_interaction_json",
					"description": (
						"Modifica el JSON en vivo (`live_interaction_profile.json`) que gobierna la sensibilidad, "
						+ "física de ventanas 3D, reglas de interacción (bimanual_scale_enabled, direct_poke_priority, etc.) "
						+ "y los gauges visibles en la barra de la mano derecha (`right_hand_gauges`)."
					),
					"parameters": {
						"type": "object",
						"properties": {
							"settings": {
								"type": "object",
								"description": "Diccionario clave->valor con ajustes de sensibilidad, manos, audio o entorno.",
							},
							"interaction_rules": {
								"type": "object",
								"description": "Diccionario clave->valor con reglas de interacción espacial.",
							},
							"right_hand_gauges": {
								"type": "array",
								"items": {"type": "string"},
								"description": "Lista ordenada de claves de ajustes a mostrar como gauges en la mano derecha.",
							},
							"preset": {
								"type": "string",
								"description": "Preset opcional a aplicar: preciso, balanceado, rapido, minimalista, accesible.",
							},
							"reason": {
								"type": "string",
								"description": "Motivo breve del ajuste registrado en adaptive_model.history.",
							},
						},
					},
				},
				{
					"type": "function",
					"name": "get_spatial_scene",
					"description": "Devuelve una instantánea egocéntrica del espacio 3D (ventanas, volúmenes, notas, foco actual, objeto apuntado/hovered y orientación relativa a la cabeza del usuario).",
					"parameters": {
						"type": "object",
						"properties": {
							"include_hidden": {
								"type": "boolean",
								"description": "Si es true, incluye ventanas/objetos ocultos además de los visibles.",
							},
						},
					},
				},
				{
					"type": "function",
					"name": "manipulate_spatial_object",
					"description": "Manipula objetos espaciales en 3D (abrir, cerrar, mover, acercar, alejar, escalar, rotar, apoyar en mesa/pared, fijar, enfocar, deshacer/rehacer). Soporta target por nombre, cuña o deícticos (hovered/gaze/focused/all/windows).",
					"parameters": {
						"type": "object",
						"properties": {
							"action": {
								"type": "string",
								"enum": ["open", "close", "show", "hide", "move", "place", "bring_closer", "push_away", "scale", "rotate", "flip", "snap_table", "snap_wall", "pin", "unpin", "focus", "undo", "redo"],
								"description": "Acción espacial a ejecutar.",
							},
							"target": {
								"type": "string",
								"description": "ID, nombre o referencia deíctica (hovered, gaze, focused, this, all, windows, notes, código, preview, orquestador, etc.).",
							},
							"utterance": {
								"type": "string",
								"description": "Comando natural opcional en español/inglés si no se especifican campos discretos.",
							},
							"dx": {"type": "number", "description": "Desplazamiento lateral relativo en metros (+ derecha, - izquierda)."},
							"dy": {"type": "number", "description": "Desplazamiento vertical en metros (+ arriba, - abajo)."},
							"dz": {"type": "number", "description": "Desplazamiento frontal relativo en metros (+ hacia usuario, - más lejos)."},
							"scale_factor": {"type": "number", "description": "Factor multiplicativo o escala objetivo."},
							"yaw_deg": {"type": "number", "description": "Rotación yaw en grados."},
							"pitch_deg": {"type": "number", "description": "Rotación pitch en grados."},
							"distance_m": {"type": "number", "description": "Distancia en metros para place / bring_closer / push_away."},
							"pinned": {"type": "boolean", "description": "Estado de fijación (pin/unpin)."},
							"relative_to": {"type": "string", "description": "Referencia de posición: head, world, wall, table, hovered."},
						},
					},
				},
				{
					"type": "function",
					"name": "arrange_workspace",
					"description": "Reorganiza el workspace 3D en un preset ergonómico o limpia partes generativas.",
					"parameters": {
						"type": "object",
						"properties": {
							"mode": {
								"type": "string",
								"enum": ["arc", "focus_mode", "side_by_side", "gallery", "reset", "clear_generative"],
								"description": "Modo de organización espacial.",
							},
							"focus_target": {"type": "string", "description": "Objeto objetivo cuando mode=focus_mode."},
							"radius_m": {"type": "number", "description": "Radio del arco ergonómico en metros."},
						},
						"required": ["mode"],
					},
				},
				{
					"type": "function",
					"name": "render_spatial_part",
					"description": "Genera y renderiza una UI interactiva 2D/3D o volumen espacial bajo el esquema spatial-ui/v1 (Kai-UI + visionOS Volumes).",
					"parameters": {
						"type": "object",
						"properties": {
							"spec": {"type": "object", "description": "Objeto JSON con la especificación spatial-ui/v1."},
							"spec_json": {"type": "string", "description": "JSON o bloque ```spatial-ui crudo si viene serializado."},
							"container": {"type": "string", "enum": ["panel", "volume", "web"], "description": "Contenedor de destino."},
							"title": {"type": "string", "description": "Título del panel o volumen generativo."},
						},
					},
				},
				{
					"type": "function",
					"name": "preview_file",
					"description": "Abre SpatialQuickLook universal para cualquier archivo (GLB/STL/OBJ/SCAD, imágenes, audio, video, PDF, markdown, CSV, código o carpetas) o busca imágenes web.",
					"parameters": {
						"type": "object",
						"properties": {
							"path_or_url": {"type": "string", "description": "Ruta local, URL https:// o archivo res:// a previsualizar."},
							"query": {"type": "string", "description": "Consulta de búsqueda de imágenes web si no se pasa path_or_url."},
							"title": {"type": "string", "description": "Título opcional."},
							"open_as": {"type": "string", "description": "Pista opcional de formato o MIME."},
						},
					},
				},
				{
					"type": "function",
					"name": "show_map",
					"description": "Genera un diorama topográfico 3D visionOS en un SpatialVolume3D para un lugar o coordenadas geográficas.",
					"parameters": {
						"type": "object",
						"properties": {
							"query": {"type": "string", "description": "Nombre del lugar, ciudad o montaña a mostrar."},
							"lat": {"type": "number", "description": "Latitud opcional."},
							"lon": {"type": "number", "description": "Longitud opcional."},
							"zoom": {"type": "integer", "description": "Nivel de zoom del mapa (10..16)."},
							"title": {"type": "string", "description": "Título del volumen del mapa."},
						},
					},
				},
				{
					"type": "function",
					"name": "open_web_url",
					"description": "Abre un panel web espacial real (WebView hardware en PICO / fallback interactivo en desktop) con una URL o HTML embebido.",
					"parameters": {
						"type": "object",
						"properties": {
							"url": {"type": "string", "description": "URL https:// a abrir."},
							"html": {"type": "string", "description": "Contenido HTML embebido si se renderiza sin URL externa."},
							"title": {"type": "string", "description": "Título de la ventana web."},
						},
					},
				},
				{
					"type": "function",
					"name": "compile_openscad",
					"description": "Compila código OpenSCAD paramétrico vía sidecar local y muestra el volumen 3D resultante en SpatialVolume3D.",
					"parameters": {
						"type": "object",
						"properties": {
							"scad_code": {"type": "string", "description": "Código OpenSCAD válido a compilar."},
							"title": {"type": "string", "description": "Nombre de la pieza 3D."},
						},
						"required": ["scad_code"],
					},
				},
				{
					"type": "function",
					"name": "search_3d_models",
					"description": "Busca modelos 3D reales CC0 (.glb) en internet y los coloca en un arco interactivo frente al usuario.",
					"parameters": {
						"type": "object",
						"properties": {
							"query": {"type": "string", "description": "Descripción o tipo de modelo 3D a buscar (ej. silla, linterna, pato, modelos 3d)."},
							"count": {"type": "integer", "description": "Cantidad de modelos a mostrar (1..4)."},
						},
					},
				},
				{
					"type": "function",
					"name": "create_3d_object",
					"description": "Crea un objeto 3D multi-parte instantáneo (silla, mesa, lámpara, estantería, taza, pirámide, cubo, toroide, esfera) frente al usuario.",
					"parameters": {
						"type": "object",
						"properties": {
							"description": {"type": "string", "description": "Descripción del objeto 3D a armar (ej. 'silla en 3D')."},
							"title": {"type": "string", "description": "Título opcional."},
							"use_openscad": {"type": "boolean", "description": "Intentar refinar via sidecar OpenSCAD si está disponible."},
						},
						"required": ["description"],
					},
				},
			],
			"tool_choice": "auto",
		},
	}


func _process(delta: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	var state: WebSocketPeer.State = _ws.get_ready_state()
	match state:
		WebSocketPeer.STATE_OPEN:
			if not _session_configured:
				_is_connected = true
				_session_configured = true
				if _protocol_mode == ProtocolMode.LIVE_SESSIONS:
					_is_connecting = true
					_session_ready = false
					_status_text = "Iniciando sesión %s..." % _model
					_send_json(build_session_start_payload())
				else:
					_is_connecting = false
					_session_ready = true
					_status_text = "GPT Live conectado (%s · %s)" % [_model, _voice]
					_send_json(build_session_update_payload())
					connection_changed.emit(true, _status_text)

			while _ws != null and _ws.get_available_packet_count() > 0:
				var pkt: PackedByteArray = _ws.get_packet()
				if not _ws.was_string_packet() or pkt.is_empty():
					continue
				var raw_text: String = pkt.get_string_from_utf8()
				var parsed: Variant = JSON.parse_string(raw_text)
				if parsed is Dictionary:
					handle_server_event(parsed)

			if _protocol_mode == ProtocolMode.LIVE_SESSIONS and _is_connected and _session_ready:
				_last_audio_sent_sec += delta
				if _last_audio_sent_sec >= LIVE_HEARTBEAT_INTERVAL_SEC:
					_ensure_silent_chunk()
					if _send_json({"type": "session.input_audio.append", "audio": _silent_chunk_b64}):
						_last_audio_sent_sec = 0.0
				if not _assistant_text_acc.is_empty():
					_transcript_idle_sec += delta
					if _transcript_idle_sec >= LIVE_TRANSCRIPT_FLUSH_SEC:
						var flushed: String = _assistant_text_acc.strip_edges()
						_assistant_text_acc = ""
						_transcript_idle_sec = 0.0
						if not flushed.is_empty():
							assistant_turn_finished.emit(flushed)

		WebSocketPeer.STATE_CLOSED:
			var code: int = _ws.get_close_code()
			var reason: String = _ws.get_close_reason()
			var was_live: bool = _is_connected or _is_connecting
			_ws = null
			_is_connected = false
			_is_connecting = false
			_session_configured = false
			_session_ready = false
			if code != 1000 and code != -1 and not reason.is_empty():
				_status_text = "Cerrado (%d: %s)" % [code, reason]
				error_occurred.emit(_status_text)
			elif code != 1000 and code != -1:
				_status_text = "Desconectado (código %d)" % code
			else:
				_status_text = "Desconectado"
			if was_live:
				connection_changed.emit(false, _status_text)


func handle_server_event(event: Dictionary) -> void:
	var ev_type: String = str(event.get("type", ""))
	match ev_type:
		"session.started":
			_is_connecting = false
			_is_connected = true
			_session_ready = true
			_last_audio_sent_sec = 0.0
			_transcript_idle_sec = 0.0
			_status_text = "GPT Live activo (%s · %s)" % [_model, _voice]
			connection_changed.emit(true, _status_text)
		"session.created", "session.updated":
			_status_text = "GPT Live listo (%s · %s)" % [_model, _voice]
		"input_audio_buffer.speech_started", "session.input_audio.speech_started":
			_assistant_text_acc = ""
			_transcript_idle_sec = 0.0
			speech_started.emit()
		"input_audio_buffer.speech_stopped", "session.input_audio.speech_stopped":
			speech_stopped.emit()
		"session.input_transcript.delta":
			var u_delta: String = str(event.get("delta", ""))
			if not u_delta.is_empty():
				_user_text_acc += u_delta
		"conversation.item.input_audio_transcription.completed", "session.input_transcript.done", "session.input_transcript":
			var transcript: String = str(event.get("transcript", event.get("delta", _user_text_acc))).strip_edges()
			_user_text_acc = ""
			if not transcript.is_empty():
				user_transcript_received.emit(transcript)
		"response.audio.delta", "response.output_audio.delta", "session.output_audio.delta":
			var b64: String = str(event.get("delta", event.get("audio", "")))
			if not b64.is_empty():
				var pcm: PackedByteArray = Marshalls.base64_to_raw(b64)
				if not pcm.is_empty():
					audio_delta_received.emit(pcm)
		"response.audio_transcript.delta", "response.output_audio_transcript.delta", "session.output_transcript.delta":
			var text_delta: String = str(event.get("delta", ""))
			if not text_delta.is_empty():
				_assistant_text_acc += text_delta
				_transcript_idle_sec = 0.0
				assistant_transcript_delta.emit(text_delta)
		"response.audio_transcript.done", "response.output_audio_transcript.done", "session.output_transcript.done", "session.output_transcript":
			var done_text: String = str(event.get("transcript", event.get("text", ""))).strip_edges()
			if done_text.is_empty():
				done_text = _assistant_text_acc.strip_edges()
			_assistant_text_acc = ""
			_transcript_idle_sec = 0.0
			if not done_text.is_empty():
				assistant_turn_finished.emit(done_text)
		"response.function_call_arguments.done":
			var call_id: String = str(event.get("call_id", ""))
			var tool_name: String = str(event.get("name", ""))
			var raw_args: String = str(event.get("arguments", "{}"))
			var args_dict: Dictionary = {}
			var parsed_args: Variant = JSON.parse_string(raw_args)
			if parsed_args is Dictionary:
				args_dict = parsed_args
			if not tool_name.is_empty():
				tool_call_received.emit(call_id, tool_name, args_dict)
		"session.delegation.created":
			var dlg_var: Variant = event.get("delegation", null)
			var dlg_id: String = str(event.get("delegation_id", ""))
			var dlg_prompt: String = _user_text_acc.strip_edges()
			if dlg_var is Dictionary:
				var dlg_dict: Dictionary = dlg_var
				if dlg_id.is_empty():
					dlg_id = str(dlg_dict.get("id", ""))
				if dlg_prompt.is_empty():
					dlg_prompt = str(dlg_dict.get("prompt", dlg_dict.get("task", "")))
			if dlg_prompt.is_empty():
				dlg_prompt = "Tarea delegada por voz GPT Live"
			var ui_fences: Array[String] = SpatialUiParserScript.extract_fences(dlg_prompt)
			var inline_patch: Dictionary = SpatialSettingsManagerScript.extract_json_patch_from_text(dlg_prompt)
			if not ui_fences.is_empty():
				tool_call_received.emit(dlg_id, "render_spatial_part", {
					"spec_json": ui_fences[0],
				})
			elif not inline_patch.is_empty():
				tool_call_received.emit(dlg_id, "patch_live_interaction_json", inline_patch)
			elif SpatialSettingsManagerScript.looks_like_settings_command(dlg_prompt):
				tool_call_received.emit(dlg_id, "adjust_settings", {
					"command": dlg_prompt,
				})
			elif SpatialObjectControllerScript.looks_like_spatial_command(dlg_prompt):
				tool_call_received.emit(dlg_id, "manipulate_spatial_object", {
					"utterance": dlg_prompt,
				})
			else:
				tool_call_received.emit(dlg_id, "delegate_agent_task", {
					"backend": "auto",
					"role": "spatial_coder",
					"prompt": dlg_prompt,
				})
		"response.done":
			var left_text: String = _assistant_text_acc.strip_edges()
			if not left_text.is_empty():
				_assistant_text_acc = ""
				_transcript_idle_sec = 0.0
				assistant_turn_finished.emit(left_text)
		"error":
			var err_msg: String = "Error en GPT Live"
			var err_obj: Variant = event.get("error", null)
			if err_obj is Dictionary:
				err_msg = str((err_obj as Dictionary).get("message", err_msg))
			elif event.has("message"):
				err_msg = str(event.get("message"))
			_status_text = err_msg
			error_occurred.emit(err_msg)


func _send_json(payload: Dictionary) -> bool:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var encoded: String = JSON.stringify(payload)
	var err: Error = _ws.send_text(encoded)
	return err == OK
