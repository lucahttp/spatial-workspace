class_name GptLiveClient
extends Node
## Direct OpenAI GPT Realtime (GPT Live) bidirectional WebSocket client.
##
## Connects over WebSocketPeer to OpenAI's Realtime API (PCM16 24kHz mono),
## streams hardware microphone frames, receives spatial voice deltas for
## ThinkingOrb, and exposes workspace/provider function-calling tools.

signal connection_changed(connected: bool, status_text: String)
signal speech_started()
signal speech_stopped()
signal audio_delta_received(pcm16_24khz: PackedByteArray)
signal user_transcript_received(text: String)
signal assistant_transcript_delta(delta: String)
signal assistant_turn_finished(full_text: String)
signal tool_call_received(call_id: String, tool_name: String, arguments: Dictionary)
signal error_occurred(message: String)

const DEFAULT_REALTIME_MODEL := "gpt-4o-realtime-preview"
const DEFAULT_REALTIME_VOICE := "alloy"
const REALTIME_BASE_URL := "wss://api.openai.com/v1/realtime"
const WS_BUFFER_BYTES := 1048576

const DEFAULT_INSTRUCTIONS := (
	"Eres el copiloto espacial GPT Live en el visor PICO 4 Ultra. "
	+ "Responde en español claro, conciso y natural por voz. "
	+ "Cuando el usuario pida delegar código, revisar repositorios, ver archivos o mostrar previews, "
	+ "usa las herramientas delegate_agent_task, list_provider_files, open_file_viewer o control_workspace."
)

var _ws: WebSocketPeer = null
var _api_key: String = ""
var _model: String = DEFAULT_REALTIME_MODEL
var _voice: String = DEFAULT_REALTIME_VOICE
var _instructions: String = DEFAULT_INSTRUCTIONS
var _custom_url: String = ""

var _is_connected: bool = false
var _is_connecting: bool = false
var _session_configured: bool = false
var _status_text: String = "Desconectado"
var _assistant_text_acc: String = ""


func _ready() -> void:
	set_process(true)


func configure(
	api_key: String,
	model: String = DEFAULT_REALTIME_MODEL,
	voice: String = DEFAULT_REALTIME_VOICE,
	instructions: String = "",
	custom_url: String = ""
) -> void:
	_api_key = api_key.strip_edges()
	var m_clean: String = model.strip_edges()
	_model = m_clean if not m_clean.is_empty() else DEFAULT_REALTIME_MODEL
	var v_clean: String = voice.strip_edges()
	_voice = v_clean if not v_clean.is_empty() else DEFAULT_REALTIME_VOICE
	var i_clean: String = instructions.strip_edges()
	_instructions = i_clean if not i_clean.is_empty() else DEFAULT_INSTRUCTIONS
	_custom_url = custom_url.strip_edges()


func has_credentials() -> bool:
	return not _api_key.is_empty()


func is_live_connected() -> bool:
	return _is_connected


func is_live_connecting() -> bool:
	return _is_connecting


func get_status_text() -> String:
	return _status_text


func get_target_url() -> String:
	if not _custom_url.is_empty():
		return _custom_url
	return "%s?model=%s" % [REALTIME_BASE_URL, _model.uri_encode()]


func connect_live() -> bool:
	if _is_connected or _is_connecting:
		return true
	if _api_key.is_empty():
		_status_text = "Sin OPENAI_API_KEY (modo offline/demo)"
		connection_changed.emit(false, _status_text)
		error_occurred.emit(_status_text)
		return false

	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = WS_BUFFER_BYTES
	_ws.outbound_buffer_size = WS_BUFFER_BYTES
	_ws.handshake_headers = PackedStringArray([
		"Authorization: Bearer %s" % _api_key,
		"OpenAI-Beta: realtime=v1",
	])

	var url: String = get_target_url()
	var err: Error = _ws.connect_to_url(url)
	if err != OK:
		_ws = null
		_is_connected = false
		_is_connecting = false
		_status_text = "Error conectando GPT Live (err=%d)" % err
		connection_changed.emit(false, _status_text)
		error_occurred.emit(_status_text)
		return false

	_is_connecting = true
	_session_configured = false
	_assistant_text_acc = ""
	_status_text = "Conectando GPT Live (%s)..." % _model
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
	_assistant_text_acc = ""
	_status_text = "Desconectado"
	if was_active:
		connection_changed.emit(false, _status_text)


func send_pcm_chunk(pcm16_24khz: PackedByteArray) -> bool:
	if not _is_connected or _ws == null or pcm16_24khz.is_empty():
		return false
	return _send_json({
		"type": "input_audio_buffer.append",
		"audio": Marshalls.raw_to_base64(pcm16_24khz),
	})


func commit_audio_input() -> bool:
	if not _is_connected or _ws == null:
		return false
	return _send_json({"type": "input_audio_buffer.commit"})


func cancel_response() -> bool:
	if not _is_connected or _ws == null:
		return false
	return _send_json({"type": "response.cancel"})


func send_text_turn(text: String) -> bool:
	var cleaned: String = text.strip_edges()
	if not _is_connected or _ws == null or cleaned.is_empty():
		return false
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
	if not _is_connected or _ws == null or call_id.is_empty():
		return false
	var serialized: String = output_payload if output_payload is String else JSON.stringify(output_payload)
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
				"model": "whisper-1",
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
					"description": "Controla el espacio 3D XR: recentrar vista, abrir/cerrar paneles o cambiar passthrough.",
					"parameters": {
						"type": "object",
						"properties": {
							"action": {"type": "string", "enum": ["recenter", "reset_layout", "toggle_panel", "open_preview"]},
							"panel_id": {"type": "string"},
							"visible": {"type": "boolean"},
						},
						"required": ["action"],
					},
				},
			],
			"tool_choice": "auto",
		},
	}


func _process(_delta: float) -> void:
	if _ws == null:
		return
	_ws.poll()
	var state: WebSocketPeer.State = _ws.get_ready_state()
	match state:
		WebSocketPeer.STATE_OPEN:
			if _is_connecting or not _is_connected:
				_is_connecting = false
				_is_connected = true
				_status_text = "GPT Live conectado (%s · %s)" % [_model, _voice]
				if not _session_configured:
					_send_json(build_session_update_payload())
					_session_configured = true
				connection_changed.emit(true, _status_text)

			while _ws.get_available_packet_count() > 0:
				var pkt: PackedByteArray = _ws.get_packet()
				if not _ws.was_string_packet() or pkt.is_empty():
					continue
				var raw_text: String = pkt.get_string_from_utf8()
				var parsed: Variant = JSON.parse_string(raw_text)
				if parsed is Dictionary:
					handle_server_event(parsed)

		WebSocketPeer.STATE_CLOSED:
			var code: int = _ws.get_close_code()
			var reason: String = _ws.get_close_reason()
			var was_live: bool = _is_connected or _is_connecting
			_ws = null
			_is_connected = false
			_is_connecting = false
			_session_configured = false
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
		"session.created", "session.updated":
			_status_text = "GPT Live listo (%s · %s)" % [_model, _voice]
		"input_audio_buffer.speech_started":
			_assistant_text_acc = ""
			speech_started.emit()
		"input_audio_buffer.speech_stopped":
			speech_stopped.emit()
		"conversation.item.input_audio_transcription.completed":
			var transcript: String = str(event.get("transcript", "")).strip_edges()
			if not transcript.is_empty():
				user_transcript_received.emit(transcript)
		"response.audio.delta", "response.output_audio.delta":
			var b64: String = str(event.get("delta", ""))
			if not b64.is_empty():
				var pcm: PackedByteArray = Marshalls.base64_to_raw(b64)
				if not pcm.is_empty():
					audio_delta_received.emit(pcm)
		"response.audio_transcript.delta", "response.output_audio_transcript.delta":
			var text_delta: String = str(event.get("delta", ""))
			if not text_delta.is_empty():
				_assistant_text_acc += text_delta
				assistant_transcript_delta.emit(text_delta)
		"response.audio_transcript.done", "response.output_audio_transcript.done":
			var done_text: String = str(event.get("transcript", "")).strip_edges()
			if done_text.is_empty():
				done_text = _assistant_text_acc.strip_edges()
			_assistant_text_acc = ""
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
		"response.done":
			var left_text: String = _assistant_text_acc.strip_edges()
			if not left_text.is_empty():
				_assistant_text_acc = ""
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
