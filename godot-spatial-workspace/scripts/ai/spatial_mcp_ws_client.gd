class_name SpatialMcpWsClient
extends Node
## Outbound WebSocket client connecting Godot/PICO to the Spatial MCP Bridge
## (`ws://127.0.0.1:4130/ws/godot`).
##
## - Reconnects with exponential backoff (1 s → 10 s).
## - Pushes the latest element_table_update every 2 s (heartbeat) or when
##   `mark_dirty()` / `send_element_table()` is called.
## - Emits `tool_request_received(call_id, tool_name, args)` when the bridge
##   dispatches a JSON-RPC `tool_call`; the workspace answers with
##   `send_tool_result(call_id, ok, payload)`.

signal connection_changed(connected: bool, status_text: String)
signal tool_request_received(call_id: String, tool_name: String, args: Dictionary)

const DEFAULT_BRIDGE_URL := "ws://127.0.0.1:4130/ws/godot"
const MIN_RECONNECT_SEC := 1.0
const MAX_RECONNECT_SEC := 10.0
const HEARTBEAT_INTERVAL_SEC := 2.0

@export var auto_connect: bool = true
@export var heartbeat_interval_sec: float = HEARTBEAT_INTERVAL_SEC

var _bridge_url: String = DEFAULT_BRIDGE_URL
var _auth_token: String = ""
var _ws: WebSocketPeer = null
var _connected: bool = false
var _status_text: String = "Desconectado"
var _retry_delay_sec: float = MIN_RECONNECT_SEC
var _next_retry_at_ms: int = 0
var _heartbeat_elapsed_sec: float = 0.0
var _dirty: bool = false
var _want_connection: bool = false
var _configured: bool = false
var _last_table: Dictionary = {}
var _table_provider: Callable = Callable()


func _ready() -> void:
	set_process(true)
	if auto_connect:
		_want_connection = true
	if _want_connection and _ws == null:
		_open_socket()


func _exit_tree() -> void:
	_want_connection = false
	_close_socket_now()


# --- Public API -------------------------------------------------------------

## Configures the bridge URL and optional auth token (appended as `?token=`).
func configure(url: String, token: String = "") -> void:
	var clean_url: String = url.strip_edges()
	_bridge_url = clean_url if not clean_url.is_empty() else DEFAULT_BRIDGE_URL
	_auth_token = token.strip_edges()
	_retry_delay_sec = MIN_RECONNECT_SEC
	_next_retry_at_ms = 0
	_want_connection = true
	_configured = true
	if is_inside_tree():
		_close_socket_now()
		_open_socket()


func get_bridge_url() -> String:
	return _display_url()


func get_status_text() -> String:
	return _status_text


func get_retry_delay_sec() -> float:
	return _retry_delay_sec


func is_bridge_connected() -> bool:
	if not _connected or _ws == null:
		return false
	return _ws.get_ready_state() == WebSocketPeer.STATE_OPEN


## Sends an element table snapshot immediately and remembers it for heartbeats.
func send_element_table(table: Dictionary) -> void:
	if table == null:
		return
	_last_table = table.duplicate(true)
	_dirty = false
	if is_bridge_connected():
		_send_table_payload(_last_table)


## Answers a `tool_call` from the bridge. `payload` is the tool result body.
func send_tool_result(call_id: String, ok: bool, payload: Dictionary) -> void:
	if call_id.is_empty():
		return
	var safe_payload: Dictionary = payload.duplicate(true) if payload != null else {}
	if not safe_payload.has("ok"):
		safe_payload["ok"] = ok
	_send_json({
		"type": "tool_result",
		"call_id": call_id,
		"ok": ok,
		"payload": safe_payload,
	})


## Marks the scene table dirty; pushes immediately when connected (next tick)
## and otherwise waits for the next connection/heartbeat.
func mark_dirty() -> void:
	_dirty = true
	if is_bridge_connected():
		_push_table_now()


## Optional provider called on heartbeat/mark_dirty to rebuild the table
## (`func() -> Dictionary`). When unset the last `send_element_table` is reused.
func set_table_provider(provider: Callable) -> void:
	_table_provider = provider


func request_reconnect_now() -> void:
	_retry_delay_sec = MIN_RECONNECT_SEC
	_next_retry_at_ms = 0
	if is_inside_tree() and not is_bridge_connected():
		_close_socket_now()
		_open_socket()


# --- Frame processing -------------------------------------------------------

func _process(delta: float) -> void:
	if _ws == null:
		if _want_connection and Time.get_ticks_msec() >= _next_retry_at_ms:
			_open_socket()
		return
	_ws.poll()
	var state := _ws.get_ready_state()
	match state:
		WebSocketPeer.STATE_CONNECTING:
			if _connected:
				_set_connection(false, "Reconectando a %s..." % _display_url())
		WebSocketPeer.STATE_OPEN:
			if not _connected:
				_set_connection(true, "Conectado al bridge MCP")
				_retry_delay_sec = MIN_RECONNECT_SEC
				_heartbeat_elapsed_sec = 0.0
				if _dirty or not _last_table.is_empty():
					_push_table_now()
			_read_packets()
			_heartbeat_elapsed_sec += delta
			var interval: float = maxf(heartbeat_interval_sec, 0.25)
			if _heartbeat_elapsed_sec >= interval:
				_heartbeat_elapsed_sec = 0.0
				_on_heartbeat()
		WebSocketPeer.STATE_CLOSING, WebSocketPeer.STATE_CLOSED:
			var reason: String = "Conexión cerrada con el bridge MCP"
			if _ws != null:
				var code: int = _ws.get_close_code()
				var close_reason: String = _ws.get_close_reason()
				if code > 0:
					reason = "Bridge MCP cerrado (%d%s)" % [
						code,
						(": " + close_reason) if not close_reason.is_empty() else "",
					]
			_handle_socket_lost(reason)


func _read_packets() -> void:
	if _ws == null:
		return
	while _ws.get_available_packet_count() > 0:
		var packet: PackedByteArray = _ws.get_packet()
		var text: String = packet.get_string_from_utf8()
		if not text.is_empty():
			_handle_bridge_message(text)


func _handle_bridge_message(text: String) -> void:
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var msg: Dictionary = parsed as Dictionary
	var msg_type: String = str(msg.get("type", "")).strip_edges().to_lower()

	if msg_type == "bridge_hello":
		_set_connection(true, "Conectado al bridge MCP")
		return

	if msg_type == "ping":
		_send_json({"type": "pong", "ts_ms": int(Time.get_unix_time_from_system() * 1000.0)})
		return

	if msg_type != "tool_call" and not (msg.has("call_id") and (msg.has("params") or msg.has("tool") or msg.has("name"))):
		return

	var call_id: String = str(msg.get("call_id", msg.get("id", ""))).strip_edges()
	if call_id.is_empty():
		return

	var tool_name: String = ""
	var args: Dictionary = {}
	var params_v: Variant = msg.get("params", null)
	if params_v is Dictionary:
		var params: Dictionary = params_v as Dictionary
		tool_name = str(params.get("name", "")).strip_edges()
		var args_v: Variant = params.get("arguments", null)
		if args_v is Dictionary:
			args = (args_v as Dictionary).duplicate(true)
	if tool_name.is_empty():
		tool_name = str(msg.get("tool", msg.get("name", ""))).strip_edges()
	if args.is_empty():
		var alt_args: Variant = msg.get("args", msg.get("arguments", null))
		if alt_args is Dictionary:
			args = (alt_args as Dictionary).duplicate(true)
	if tool_name.is_empty():
		return
	tool_request_received.emit(call_id, tool_name, args)


# --- Connection lifecycle ---------------------------------------------------

func _display_url() -> String:
	var cut: int = _bridge_url.find("?")
	if cut >= 0:
		return _bridge_url.substr(0, cut)
	return _bridge_url


func _resolved_url() -> String:
	if _auth_token.is_empty():
		return _bridge_url
	if _bridge_url.contains("token="):
		return _bridge_url
	var sep: String = "&" if _bridge_url.contains("?") else "?"
	return _bridge_url + sep + "token=" + _auth_token.uri_encode()


func _open_socket() -> void:
	if not is_inside_tree() or _ws != null:
		return
	var sock := WebSocketPeer.new()
	if "inbound_buffer_size" in sock:
		sock.set("inbound_buffer_size", 4 * 1024 * 1024)
	if "outbound_buffer_size" in sock:
		sock.set("outbound_buffer_size", 4 * 1024 * 1024)
	var err: Error = sock.connect_to_url(_resolved_url())
	if err != OK:
		_schedule_retry("No se pudo iniciar WebSocket (%d)" % int(err))
		return
	_ws = sock
	_set_connection(false, "Conectando a %s..." % _display_url())


func _handle_socket_lost(reason: String) -> void:
	_ws = null
	_heartbeat_elapsed_sec = 0.0
	_schedule_retry(reason)


func _schedule_retry(reason: String) -> void:
	var delay_sec: float = maxf(_retry_delay_sec, MIN_RECONNECT_SEC)
	_next_retry_at_ms = Time.get_ticks_msec() + int(round(delay_sec * 1000.0))
	_retry_delay_sec = minf(_retry_delay_sec * 2.0, MAX_RECONNECT_SEC)
	_set_connection(false, "%s — reintento en %.0fs" % [reason, delay_sec])


func _close_socket_now() -> void:
	if _ws != null:
		var sock: WebSocketPeer = _ws
		_ws = null
		if sock.get_ready_state() == WebSocketPeer.STATE_OPEN or sock.get_ready_state() == WebSocketPeer.STATE_CONNECTING:
			sock.close(1000, "client_reconfigure")
	_heartbeat_elapsed_sec = 0.0
	if _connected or _status_text != "Desconectado":
		_set_connection(false, "Desconectado")


func _set_connection(connected: bool, text: String) -> void:
	var changed: bool = (_connected != connected) or (_status_text != text)
	_connected = connected
	_status_text = text
	if changed:
		connection_changed.emit(_connected, _status_text)


# --- Heartbeat / table push -------------------------------------------------

func _push_table_now() -> void:
	if not is_bridge_connected():
		return
	if _table_provider.is_valid():
		var table_v: Variant = _table_provider.call()
		if table_v is Dictionary and not (table_v as Dictionary).is_empty():
			_last_table = (table_v as Dictionary).duplicate(true)
	if not _last_table.is_empty():
		_send_table_payload(_last_table)
		_dirty = false


func _on_heartbeat() -> void:
	_push_table_now()
	_send_json({
		"type": "heartbeat",
		"ts_ms": int(Time.get_unix_time_from_system() * 1000.0),
	})


func _send_table_payload(table: Dictionary) -> bool:
	var msg: Dictionary = table.duplicate(true)
	msg["type"] = "element_table_update"
	if not msg.has("timestamp_ms"):
		msg["timestamp_ms"] = int(Time.get_unix_time_from_system() * 1000.0)
	return _send_json(msg)


func _send_json(obj: Dictionary) -> bool:
	if not is_bridge_connected() or _ws == null:
		return false
	var text: String = JSON.stringify(obj)
	if text.is_empty():
		return false
	var err: Error = _ws.send_text(text)
	if err != OK:
		push_warning("SpatialMcpWsClient: send_text failed err=%d bytes=%d" % [int(err), text.length()])
		return false
	return true
