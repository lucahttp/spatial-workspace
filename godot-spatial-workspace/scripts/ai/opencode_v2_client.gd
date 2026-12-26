class_name OpenCodeV2Client
extends Node
## Verified OpenCode v2.6.5 client for the spatial workspace.
##
## Talks to `opencode serve` (default http://127.0.0.1:4096) with the v2 HTTP
## API (NOT the legacy v1 routes):
##   - One-shot REST calls through short-lived HTTPRequest children.
##   - Non-blocking SSE (`/api/event`) streamed with a raw HTTPClient polled
##     from `_process(delta)`, so the main/XR thread is never blocked.
##
## Auth uses HTTP Basic with the literal username "opencode" and the server
## password (OPENCODE_PASSWORD / OPENCODE_SERVER_PASSWORD / config JSON).

signal health_checked(online: bool, info: Dictionary)
signal sessions_loaded(sessions: Array)
signal session_created(session: Dictionary)
signal messages_loaded(session_id: String, messages: Array)
signal models_loaded(models: Array)
signal text_delta(session_id: String, message_id: String, delta: String)
signal text_ended(session_id: String, message_id: String, full_text: String)
signal tool_event(session_id: String, event_type: String, data: Dictionary)
signal permission_asked(request: Dictionary)
signal session_idle(session_id: String)
signal session_failed(session_id: String, error_text: String)
signal fs_list_loaded(path: String, entries: Array)
signal fs_find_loaded(query: String, paths: Array)
signal fs_read_loaded(path: String, content: String)
signal diff_loaded(session_id: String, diff_data: Variant)
signal shell_result(session_id: String, output: String, ok: bool)
signal sse_connection_changed(connected: bool)

# Extra convenience signals (not part of the minimal contract but useful for UI).
signal sse_reconnected()
signal prompt_sent(session_id: String, item: Dictionary)
signal session_interrupted(session_id: String, interrupted: bool)
signal permission_replied(session_id: String, request_id: String, decision: String, ok: bool)
signal session_model_changed(session_id: String, provider_id: String, model_id: String)
signal request_failed(action: String, message: String)

const DEFAULT_BASE_URL := "http://127.0.0.1:4096"
const DEFAULT_MODEL_PROVIDER_ID := "opencode-go"
const DEFAULT_MODEL_ID := "deepseek-v4.1-flash"

const SSE_TYPES := [
	"session.text.delta",
	"session.text.ended",
	"session.tool.called",
	"session.tool.progress",
	"session.tool.success",
	"session.tool.failed",
	"session.idle",
	"session.execution.failed",
	"permission.asked",
]
const SSE_EVENT_PATH := "/api/event"
const SSE_WATCHDOG_SEC := 45.0
const SSE_BACKOFF_MIN_SEC := 1.0
const SSE_BACKOFF_MAX_SEC := 10.0
const REST_TIMEOUT_SEC := 30.0
const VALID_PERMISSION_DECISIONS := ["once", "always", "reject"]

enum SseState { DISCONNECTED, CONNECTING, WAITING_HEADERS, STREAMING, BACKOFF }

var base_url: String = DEFAULT_BASE_URL
var password: String = ""
var model_provider_id: String = DEFAULT_MODEL_PROVIDER_ID
var model_id: String = DEFAULT_MODEL_ID
var workspace_directory: String = ""
var auto_connect_sse: bool = true
var sse_enabled: bool = true

var _sse_active: bool = false
var _sse_state: int = SseState.DISCONNECTED
var _sse_http: HTTPClient = null
var _sse_buffer: String = ""
var _sse_watchdog: float = 0.0
var _sse_backoff_timer: float = 0.0
var _sse_backoff_delay: float = SSE_BACKOFF_MIN_SEC
var _sse_connected_once: bool = false
var _sse_connected_emitted: bool = false


func _init() -> void:
	_apply_discovered_config(false)


func _ready() -> void:
	_apply_discovered_config(false)
	if auto_connect_sse and sse_enabled:
		start_sse()


func _exit_tree() -> void:
	_teardown_sse_client()
	_sse_active = false
	_sse_state = SseState.DISCONNECTED


func _process(delta: float) -> void:
	if not sse_enabled or not _sse_active:
		return
	match _sse_state:
		SseState.DISCONNECTED:
			_begin_sse_connect()
		SseState.BACKOFF:
			_sse_backoff_timer -= delta
			if _sse_backoff_timer <= 0.0:
				_begin_sse_connect()
		SseState.CONNECTING:
			_sse_watchdog += delta
			if _sse_watchdog >= SSE_WATCHDOG_SEC:
				_fail_sse("connect watchdog")
				return
			_poll_sse_connect()
		SseState.WAITING_HEADERS, SseState.STREAMING:
			_sse_watchdog += delta
			if _sse_watchdog >= SSE_WATCHDOG_SEC:
				_fail_sse("stream watchdog")
				return
			_poll_sse_stream()


# --- Configuration -----------------------------------------------------------

## Applies runtime configuration (base_url, password, model_provider_id,
## model_id, workspace_directory) without clobbering omitted keys. Restarts
## the SSE stream when the endpoint or credentials change.
func configure(config: Dictionary) -> void:
	var reconnect_needed: bool = false
	if config.has("base_url"):
		var new_url: String = String(config["base_url"]).strip_edges()
		if not new_url.is_empty() and new_url != base_url:
			base_url = new_url
			reconnect_needed = true
	if config.has("password"):
		var new_pw: String = String(config["password"])
		if new_pw != password:
			password = new_pw
			reconnect_needed = true
	if config.has("model_provider_id"):
		model_provider_id = String(config["model_provider_id"])
	if config.has("model_id"):
		model_id = String(config["model_id"])
	if config.has("workspace_directory"):
		workspace_directory = String(config["workspace_directory"])
	if reconnect_needed and _sse_active and is_inside_tree():
		var was_emitted: bool = _sse_connected_emitted
		_teardown_sse_client()
		_sse_connected_emitted = false
		_sse_state = SseState.DISCONNECTED
		_sse_backoff_delay = SSE_BACKOFF_MIN_SEC
		_sse_backoff_timer = 0.0
		_sse_watchdog = 0.0
		if was_emitted:
			sse_connection_changed.emit(false)


## Re-reads env/config JSON and applies it over the current client settings.
func reload_config() -> void:
	_apply_discovered_config(true)


## Returns the discovered configuration without mutating the client.
func load_config() -> Dictionary:
	return _discover_config()


func _apply_discovered_config(override_existing: bool) -> void:
	var cfg: Dictionary = _discover_config()
	if cfg.has("password") and (override_existing or password.is_empty()):
		password = String(cfg["password"])
	if cfg.has("base_url") and (override_existing or base_url == DEFAULT_BASE_URL):
		base_url = String(cfg["base_url"])
	if cfg.has("workspace_directory") and (override_existing or workspace_directory.is_empty()):
		workspace_directory = String(cfg["workspace_directory"])
	if cfg.has("model_provider_id") and (override_existing or model_provider_id == DEFAULT_MODEL_PROVIDER_ID):
		model_provider_id = String(cfg["model_provider_id"])
	if cfg.has("model_id") and (override_existing or model_id == DEFAULT_MODEL_ID):
		model_id = String(cfg["model_id"])


func _discover_config() -> Dictionary:
	var cfg: Dictionary = {}
	var env_pw: String = OS.get_environment("OPENCODE_PASSWORD")
	if env_pw.is_empty():
		env_pw = OS.get_environment("OPENCODE_SERVER_PASSWORD")
	if not env_pw.is_empty():
		cfg["password"] = env_pw
	var env_url: String = OS.get_environment("OPENCODE_BASE_URL")
	if not env_url.is_empty():
		cfg["base_url"] = env_url
	var json_cfg: Dictionary = _read_config_json()
	for key: String in ["password", "base_url", "model_provider_id", "model_id", "workspace_directory"]:
		if not cfg.has(key) and json_cfg.has(key):
			cfg[key] = json_cfg[key]
	return cfg


func _config_candidate_paths() -> Array[String]:
	var out: Array[String] = []
	var env_cfg: String = OS.get_environment("OPENCODE_CONFIG")
	if not env_cfg.is_empty():
		out.append(env_cfg)
	if not workspace_directory.is_empty():
		out.append(workspace_directory.path_join("opencode.jsonc"))
		out.append(workspace_directory.path_join("opencode.json"))
	var res_dir: String = ProjectSettings.globalize_path("res://")
	for file_name: String in ["opencode.jsonc", "opencode.json"]:
		out.append(res_dir.path_join(file_name))
		out.append(res_dir.get_base_dir().path_join(file_name))
	out.append("user://opencode.jsonc")
	out.append("user://opencode.json")
	return out


func _read_config_json() -> Dictionary:
	for path: String in _config_candidate_paths():
		if path.is_empty() or not FileAccess.file_exists(path):
			continue
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			continue
		var raw: String = file.get_as_text()
		file.close()
		var cleaned: String = _strip_jsonc(raw)
		var json := JSON.new()
		if json.parse(cleaned) != OK:
			continue
		if json.data is Dictionary:
			var cfg: Dictionary = _normalize_config_dict(json.data as Dictionary)
			if not cfg.is_empty():
				return cfg
	return {}


func _normalize_config_dict(raw: Dictionary) -> Dictionary:
	var cfg: Dictionary = {}
	var pw: String = String(raw.get("password", raw.get("server_password", raw.get("opencode_password", ""))))
	var server: Variant = raw.get("server", null)
	if pw.is_empty() and server is Dictionary:
		var server_dict: Dictionary = server as Dictionary
		pw = String(server_dict.get("password", ""))
	if not pw.is_empty():
		cfg["password"] = pw
	var url: String = String(raw.get("base_url", raw.get("server_url", raw.get("url", ""))))
	if url.is_empty() and server is Dictionary:
		var sd: Dictionary = server as Dictionary
		url = String(sd.get("url", sd.get("base_url", "")))
	if not url.is_empty():
		cfg["base_url"] = url
	var dir: String = String(raw.get("workspace_directory", raw.get("directory", "")))
	if not dir.is_empty():
		cfg["workspace_directory"] = dir
	if raw.has("model_provider_id"):
		cfg["model_provider_id"] = String(raw["model_provider_id"])
	if raw.has("model_id"):
		cfg["model_id"] = String(raw["model_id"])
	var model_v: Variant = raw.get("model", null)
	if model_v is String:
		var model_str: String = String(model_v)
		var slash: int = model_str.find("/")
		if slash > 0:
			cfg["model_provider_id"] = model_str.substr(0, slash)
			cfg["model_id"] = model_str.substr(slash + 1)
	elif model_v is Dictionary:
		var md: Dictionary = model_v as Dictionary
		var pid: String = String(md.get("providerID", md.get("provider_id", "")))
		var mid: String = String(md.get("id", md.get("model_id", md.get("modelID", ""))))
		if not pid.is_empty():
			cfg["model_provider_id"] = pid
		if not mid.is_empty():
			cfg["model_id"] = mid
	return cfg


## Removes // and /* */ comments from JSONC while preserving string contents.
static func _strip_jsonc(src: String) -> String:
	var out: String = ""
	var i: int = 0
	var n: int = src.length()
	var in_string: bool = false
	var escaped: bool = false
	while i < n:
		var ch: String = src.substr(i, 1)
		var nxt: String = src.substr(i + 1, 1) if i + 1 < n else ""
		if in_string:
			out += ch
			if escaped:
				escaped = false
			elif ch == "\\":
				escaped = true
			elif ch == "\"":
				in_string = false
			i += 1
			continue
		if ch == "\"":
			in_string = true
			out += ch
			i += 1
		elif ch == "/" and nxt == "/":
			i += 2
			while i < n and src.substr(i, 1) != "\n":
				i += 1
		elif ch == "/" and nxt == "*":
			i += 2
			while i + 1 < n and not (src.substr(i, 1) == "*" and src.substr(i + 1, 1) == "/"):
				i += 1
			i += 2
		else:
			out += ch
			i += 1
	return out


# --- Auth / URL helpers ------------------------------------------------------

## Returns the full Authorization header value ("Basic ...") or "" without a password.
func get_auth_header_value() -> String:
	if password.is_empty():
		return ""
	return "Basic " + Marshalls.utf8_to_base64("opencode:" + password)


## Returns the Authorization header line or "" without a password.
func get_auth_header_line() -> String:
	var value: String = get_auth_header_value()
	return "" if value.is_empty() else ("Authorization: " + value)


func _request_headers() -> PackedStringArray:
	var headers: PackedStringArray = PackedStringArray([
		"Accept: application/json",
		"Content-Type: application/json",
	])
	var auth: String = get_auth_header_value()
	if not auth.is_empty():
		headers.append("Authorization: " + auth)
	return headers


func _join_url(path: String) -> String:
	var url: String = base_url.strip_edges()
	while url.ends_with("/"):
		url = url.substr(0, url.length() - 1)
	var suffix: String = path if path.begins_with("/") else ("/" + path)
	return url + suffix


func _api_url(path: String, query: Dictionary = {}) -> String:
	var url: String = _join_url(path)
	if query.is_empty():
		return url
	var parts: PackedStringArray = PackedStringArray()
	for key_v: Variant in query.keys():
		var key: String = String(key_v)
		var value: Variant = query[key_v]
		if value == null:
			continue
		parts.append(key.uri_encode() + "=" + String(value).uri_encode())
	if parts.is_empty():
		return url
	return url + "?" + "&".join(parts)


func _parse_base_url() -> Dictionary:
	var raw: String = base_url.strip_edges()
	var use_tls: bool = false
	var rest: String = raw
	if rest.begins_with("https://"):
		use_tls = true
		rest = rest.substr(8)
	elif rest.begins_with("http://"):
		rest = rest.substr(7)
	var prefix: String = ""
	var slash: int = rest.find("/")
	if slash != -1:
		prefix = rest.substr(slash)
		rest = rest.substr(0, slash)
	var host: String = rest
	var port: int = 443 if use_tls else 80
	if rest.begins_with("["):
		var close_idx: int = rest.find("]")
		if close_idx != -1:
			host = rest.substr(0, close_idx + 1)
			var after: String = rest.substr(close_idx + 1)
			if after.begins_with(":") and after.substr(1).is_valid_int():
				port = int(after.substr(1))
	else:
		var colon: int = rest.rfind(":")
		if colon != -1 and rest.substr(colon + 1).is_valid_int():
			host = rest.substr(0, colon)
			port = int(rest.substr(colon + 1))
	if host.is_empty():
		host = "127.0.0.1"
	if prefix.ends_with("/"):
		prefix = prefix.substr(0, prefix.length() - 1)
	return {"host": host, "port": port, "tls": use_tls, "prefix": prefix}


func _encode_path(path: String) -> String:
	var normalized: String = path.replace("\\", "/")
	var segments: PackedStringArray = normalized.split("/", true)
	var out: PackedStringArray = PackedStringArray()
	for seg: String in segments:
		out.append(seg.uri_encode())
	return "/".join(out)


func _session_path(session_id: String, suffix: String = "") -> String:
	# Session ids are opaque; encode them so unusual characters stay valid.
	return "/api/session/%s%s" % [session_id.uri_encode(), suffix]


# --- REST requests -----------------------------------------------------------

func _start_request(
	method: int,
	path: String,
	body: Variant = null,
	query: Dictionary = {},
	meta: Dictionary = {}
) -> HTTPRequest:
	var req := HTTPRequest.new()
	req.name = "RestRequest"
	req.timeout = REST_TIMEOUT_SEC
	req.use_threads = false
	add_child(req)
	req.request_completed.connect(_on_rest_completed.bind(req, meta))
	var body_text: String = ""
	if body != null:
		body_text = JSON.stringify(body)
	var err: int = req.request(_api_url(path, query), _request_headers(), method, body_text)
	if err != OK:
		req.queue_free()
		var action: String = String(meta.get("action", "request"))
		var msg: String = "No se pudo iniciar la petición HTTP (%d)" % err
		call_deferred("_emit_request_failure", action, msg)
		return null
	return req


func _on_rest_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray,
	req: HTTPRequest,
	meta: Dictionary
) -> void:
	var text: String = body.get_string_from_utf8()
	var parsed: Variant = null
	if not text.is_empty():
		var json := JSON.new()
		if json.parse(text) == OK:
			parsed = json.data
	var ok: bool = result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300
	if ok:
		_dispatch_success(meta, parsed, text)
	else:
		var error_text: String = _extract_error_text(parsed, text)
		if result != HTTPRequest.RESULT_SUCCESS:
			error_text = "Error de red HTTP (%d): %s" % [result, error_text]
		elif error_text.is_empty():
			error_text = "HTTP %d" % response_code
		_dispatch_error(meta, response_code, error_text)
	if req != null and is_instance_valid(req):
		req.queue_free()


func _emit_request_failure(action: String, message: String) -> void:
	request_failed.emit(action, message)


func _extract_error_text(parsed: Variant, raw_text: String) -> String:
	var out: String = ""
	if parsed is Dictionary:
		var d: Dictionary = parsed as Dictionary
		if d.has("message"):
			out = String(d["message"])
		elif d.has("error"):
			var e: Variant = d["error"]
			if e is Dictionary:
				out = String((e as Dictionary).get("message", ""))
				if out.is_empty():
					out = JSON.stringify(e)
			else:
				out = String(e)
		elif d.has("data") and d["data"] is Dictionary:
			var dd: Dictionary = d["data"] as Dictionary
			out = String(dd.get("message", ""))
		if out.is_empty():
			out = JSON.stringify(d)
	elif raw_text.length() > 0:
		out = raw_text.strip_edges()
	if out.length() > 600:
		out = out.substr(0, 600)
	return out


func _unwrap_payload(parsed: Variant) -> Variant:
	if parsed is Dictionary:
		var d: Dictionary = parsed as Dictionary
		if d.has("data"):
			return d["data"]
		if d.has("items"):
			return d["items"]
	return parsed


func _as_array(value: Variant) -> Array:
	if value is Array:
		return value as Array
	return []


func _as_dict(value: Variant) -> Dictionary:
	if value is Dictionary:
		return value as Dictionary
	return {}


func _dispatch_error(meta: Dictionary, status_code: int, message: String) -> void:
	var action: String = String(meta.get("action", ""))
	match action:
		"health":
			health_checked.emit(false, {"online": false, "error": message, "status": status_code})
		"sessions":
			sessions_loaded.emit([])
		"session_create":
			pass
		"messages":
			messages_loaded.emit(String(meta.get("session_id", "")), [])
		"models":
			models_loaded.emit([])
		"fs_list":
			fs_list_loaded.emit(String(meta.get("path", "")), [])
		"fs_find":
			fs_find_loaded.emit(String(meta.get("query", "")), [])
		"fs_read":
			fs_read_loaded.emit(String(meta.get("path", "")), "")
		"diff":
			diff_loaded.emit(String(meta.get("session_id", "")), {"error": message, "ok": false})
		"shell":
			shell_result.emit(String(meta.get("session_id", "")), message, false)
		"permission_reply":
			permission_replied.emit(
				String(meta.get("session_id", "")),
				String(meta.get("request_id", "")),
				String(meta.get("decision", "")),
				false
			)
	request_failed.emit(action, message)


func _dispatch_success(meta: Dictionary, parsed: Variant, raw_text: String) -> void:
	var action: String = String(meta.get("action", ""))
	var payload: Variant = _unwrap_payload(parsed)
	match action:
		"health":
			var info: Dictionary = {}
			if payload is Dictionary:
				info = payload as Dictionary
			elif parsed is Dictionary:
				info = parsed as Dictionary
			health_checked.emit(true, info.duplicate())
		"sessions":
			var sessions: Array = _as_array(payload)
			if sessions.is_empty() and parsed is Dictionary and (parsed as Dictionary).has("sessions"):
				sessions = _as_array((parsed as Dictionary)["sessions"])
			sessions_loaded.emit(sessions)
		"session_create":
			var session: Dictionary = _as_dict(payload)
			if session.is_empty() and parsed is Dictionary:
				session = (parsed as Dictionary).duplicate()
			session_created.emit(session)
		"messages":
			messages_loaded.emit(String(meta.get("session_id", "")), _as_array(payload))
		"models":
			models_loaded.emit(_as_array(payload))
		"prompt":
			prompt_sent.emit(String(meta.get("session_id", "")), _as_dict(payload))
		"interrupt":
			var interrupted: bool = true
			if payload is Dictionary and (payload as Dictionary).has("interrupted"):
				interrupted = bool((payload as Dictionary)["interrupted"])
			session_interrupted.emit(String(meta.get("session_id", "")), interrupted)
		"permission_reply":
			permission_replied.emit(
				String(meta.get("session_id", "")),
				String(meta.get("request_id", "")),
				String(meta.get("decision", "")),
				true
			)
		"model_switch":
			session_model_changed.emit(
				String(meta.get("session_id", "")),
				String(meta.get("provider_id", "")),
				String(meta.get("model_id", ""))
			)
		"fs_list":
			fs_list_loaded.emit(String(meta.get("path", "")), _as_array(payload))
		"fs_find":
			var paths: Array = []
			for entry_v: Variant in _as_array(payload):
				if entry_v is Dictionary:
					var entry: Dictionary = entry_v as Dictionary
					var entry_path: String = String(entry.get("path", ""))
					if not entry_path.is_empty():
						paths.append(entry_path)
				elif entry_v is String:
					paths.append(String(entry_v))
			fs_find_loaded.emit(String(meta.get("query", "")), paths)
		"fs_read":
			fs_read_loaded.emit(String(meta.get("path", "")), raw_text)
		"diff":
			var diff_data: Variant = payload if payload != null else parsed
			diff_loaded.emit(String(meta.get("session_id", "")), diff_data)
		"shell":
			var output: String = ""
			if payload is Dictionary:
				var pd: Dictionary = payload as Dictionary
				if pd.has("output"):
					var ov: Variant = pd["output"]
					if ov is Dictionary:
						output = String((ov as Dictionary).get("output", ""))
					else:
						output = String(ov)
				elif pd.has("text"):
					output = String(pd["text"])
			elif payload is String:
				output = String(payload)
			shell_result.emit(String(meta.get("session_id", "")), output, true)


# --- Public REST API ---------------------------------------------------------

## GET /api/info
func check_health() -> HTTPRequest:
	return _start_request(HTTPClient.METHOD_GET, "/api/info", null, {}, {"action": "health"})


## GET /api/session
func list_sessions() -> HTTPRequest:
	var query: Dictionary = {}
	if not workspace_directory.is_empty():
		query["directory"] = workspace_directory
	return _start_request(HTTPClient.METHOD_GET, "/api/session", null, query, {"action": "sessions"})


## POST /api/session with { title, model: { providerID, id }, location?: { directory } }
func create_session(title: String = "") -> HTTPRequest:
	var body: Dictionary = {
		"title": title,
		"model": {"providerID": model_provider_id, "id": model_id},
	}
	if not workspace_directory.is_empty():
		body["location"] = {"directory": workspace_directory}
	return _start_request(HTTPClient.METHOD_POST, "/api/session", body, {}, {"action": "session_create"})


## GET /api/session/{id}/message
func get_session_messages(session_id: String) -> HTTPRequest:
	var query: Dictionary = {"order": "asc"}
	return _start_request(
		HTTPClient.METHOD_GET,
		_session_path(session_id, "/message"),
		null,
		query,
		{"action": "messages", "session_id": session_id}
	)


## POST /api/session/{id}/prompt with { text, delivery } ("steer" | "queue").
func send_prompt(session_id: String, text: String, delivery: String = "steer") -> HTTPRequest:
	var body: Dictionary = {
		"text": text,
		"delivery": delivery if delivery in ["steer", "queue"] else "steer",
	}
	return _start_request(
		HTTPClient.METHOD_POST,
		_session_path(session_id, "/prompt"),
		body,
		{},
		{"action": "prompt", "session_id": session_id}
	)


## POST /api/session/{id}/interrupt
func interrupt_session(session_id: String) -> HTTPRequest:
	return _start_request(
		HTTPClient.METHOD_POST,
		_session_path(session_id, "/interrupt"),
		null,
		{},
		{"action": "interrupt", "session_id": session_id}
	)


## POST /api/session/{id}/permission/{req}/reply with { decision: once|always|reject }.
func reply_permission(session_id: String, request_id: String, decision: String) -> HTTPRequest:
	var normalized: String = decision.strip_edges().to_lower()
	if not (normalized in VALID_PERMISSION_DECISIONS):
		normalized = "reject"
	var body: Dictionary = {"decision": normalized}
	return _start_request(
		HTTPClient.METHOD_POST,
		_session_path(session_id, "/permission/%s/reply" % request_id.uri_encode()),
		body,
		{},
		{
			"action": "permission_reply",
			"session_id": session_id,
			"request_id": request_id,
			"decision": normalized,
		}
	)


## GET /api/model?types=chat
func list_models() -> HTTPRequest:
	return _start_request(HTTPClient.METHOD_GET, "/api/model", null, {"types": "chat"}, {"action": "models"})


## POST /api/session/{id}/model with { model: { providerID, id } }.
func set_session_model(session_id: String, provider_id: String, model: String) -> HTTPRequest:
	var body: Dictionary = {"model": {"providerID": provider_id, "id": model}}
	model_provider_id = provider_id
	model_id = model
	return _start_request(
		HTTPClient.METHOD_POST,
		_session_path(session_id, "/model"),
		body,
		{},
		{
			"action": "model_switch",
			"session_id": session_id,
			"provider_id": provider_id,
			"model_id": model,
		}
	)


## GET /api/fs/list?path=...
func list_files(directory: String = "") -> HTTPRequest:
	var query: Dictionary = {}
	if not workspace_directory.is_empty():
		query["location[directory]"] = workspace_directory
	if not directory.is_empty():
		query["path"] = directory
	return _start_request(
		HTTPClient.METHOD_GET,
		"/api/fs/list",
		null,
		query,
		{"action": "fs_list", "path": directory}
	)


## GET /api/fs/find?query=...
func find_files(query_text: String) -> HTTPRequest:
	var query: Dictionary = {"query": query_text}
	if not workspace_directory.is_empty():
		query["location[directory]"] = workspace_directory
	return _start_request(
		HTTPClient.METHOD_GET,
		"/api/fs/find",
		null,
		query,
		{"action": "fs_find", "query": query_text}
	)


## GET /api/fs/read/{uri_encoded_path}
func read_file(path: String) -> HTTPRequest:
	var query: Dictionary = {}
	if not workspace_directory.is_empty():
		query["location[directory]"] = workspace_directory
	return _start_request(
		HTTPClient.METHOD_GET,
		"/api/fs/read/" + _encode_path(path),
		null,
		query,
		{"action": "fs_read", "path": path}
	)


## GET /api/session/{id}/diff
func get_session_diff(session_id: String) -> HTTPRequest:
	return _start_request(
		HTTPClient.METHOD_GET,
		_session_path(session_id, "/diff"),
		null,
		{},
		{"action": "diff", "session_id": session_id}
	)


## POST /api/session/{id}/shell with { command }.
func run_shell(session_id: String, command: String) -> HTTPRequest:
	var body: Dictionary = {"command": command}
	return _start_request(
		HTTPClient.METHOD_POST,
		_session_path(session_id, "/shell"),
		body,
		{},
		{"action": "shell", "session_id": session_id}
	)


# --- Non-blocking SSE stream (HTTPClient) ------------------------------------

## Builds the /api/event query string with one repeated `types=` per filter.
static func build_sse_query() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for event_type_v: Variant in SSE_TYPES:
		parts.append("types=" + String(event_type_v).uri_encode())
	return "&".join(parts)


## Starts the non-blocking SSE reader (idempotent).
func start_sse() -> void:
	sse_enabled = true
	_sse_active = true
	_sse_backoff_delay = SSE_BACKOFF_MIN_SEC
	if not is_inside_tree():
		return
	if _sse_state != SseState.DISCONNECTED:
		return
	_begin_sse_connect()


## Stops the SSE reader and emits sse_connection_changed(false) if it was open.
func stop_sse() -> void:
	_sse_active = false
	var was_emitted: bool = _sse_connected_emitted
	_teardown_sse_client()
	_sse_state = SseState.DISCONNECTED
	_sse_connected_emitted = false
	_sse_backoff_delay = SSE_BACKOFF_MIN_SEC
	_sse_backoff_timer = 0.0
	_sse_watchdog = 0.0
	if was_emitted:
		sse_connection_changed.emit(false)


func is_sse_connected() -> bool:
	return _sse_state == SseState.STREAMING and _sse_connected_emitted


func get_sse_state() -> int:
	return _sse_state


func get_sse_backoff_delay() -> float:
	return _sse_backoff_delay


func _teardown_sse_client() -> void:
	if _sse_http != null:
		_sse_http.close()
		_sse_http = null
	_sse_buffer = ""


func _begin_sse_connect() -> void:
	_teardown_sse_client()
	var parsed: Dictionary = _parse_base_url()
	var host: String = String(parsed.get("host", "127.0.0.1"))
	var port: int = int(parsed.get("port", 4096))
	var use_tls: bool = bool(parsed.get("tls", false))
	_sse_http = HTTPClient.new()
	_sse_http.read_chunk_size = 4096
	var err: int = OK
	if use_tls:
		err = _sse_http.connect_to_host(host, port, TLSOptions.client())
	else:
		err = _sse_http.connect_to_host(host, port)
	_sse_buffer = ""
	_sse_watchdog = 0.0
	if err != OK:
		_sse_http = null
		_fail_sse("connect_to_host error %d" % err)
		return
	_sse_state = SseState.CONNECTING


func _poll_sse_connect() -> void:
	if _sse_http == null:
		_fail_sse("missing SSE client")
		return
	_sse_http.poll()
	var status: int = _sse_http.get_status()
	match status:
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING:
			return
		HTTPClient.STATUS_CONNECTED:
			_send_sse_request()
		_:
			_fail_sse("SSE connect status %d" % status)


func _send_sse_request() -> void:
	if _sse_http == null:
		_fail_sse("missing SSE client")
		return
	var parsed: Dictionary = _parse_base_url()
	var prefix: String = String(parsed.get("prefix", ""))
	var target: String = prefix + SSE_EVENT_PATH + "?" + build_sse_query()
	var headers: PackedStringArray = PackedStringArray([
		"Accept: text/event-stream",
		"Cache-Control: no-cache",
		"Connection: keep-alive",
	])
	var auth: String = get_auth_header_value()
	if not auth.is_empty():
		headers.append("Authorization: " + auth)
	var err: int = _sse_http.request(HTTPClient.METHOD_GET, target, headers)
	if err != OK:
		_fail_sse("SSE request error %d" % err)
		return
	_sse_state = SseState.WAITING_HEADERS
	_sse_watchdog = 0.0


func _poll_sse_stream() -> void:
	if _sse_http == null:
		_fail_sse("missing SSE client")
		return
	_sse_http.poll()
	var status: int = _sse_http.get_status()
	if _sse_state == SseState.WAITING_HEADERS:
		if status == HTTPClient.STATUS_REQUESTING or status == HTTPClient.STATUS_CONNECTED:
			return
		if status != HTTPClient.STATUS_BODY:
			_fail_sse("SSE headers status %d" % status)
			return
		if not _sse_http.has_response():
			return
		var code: int = _sse_http.get_response_code()
		if code != 200:
			_fail_sse("SSE HTTP %d" % code)
			return
		_sse_state = SseState.STREAMING
		_mark_sse_connected()
	status = _sse_http.get_status()
	if status == HTTPClient.STATUS_BODY or status == HTTPClient.STATUS_CONNECTED:
		while _sse_http != null and _sse_http.has_response():
			var st_now: int = _sse_http.get_status()
			if st_now != HTTPClient.STATUS_BODY and st_now != HTTPClient.STATUS_CONNECTED:
				break
			var chunk: PackedByteArray = _sse_http.read_response_body_chunk()
			if chunk.size() == 0:
				break
			_sse_watchdog = 0.0
			_sse_buffer += chunk.get_string_from_utf8()
			_consume_sse_buffer()
		var after_status: int = _sse_http.get_status() if _sse_http != null else HTTPClient.STATUS_DISCONNECTED
		if after_status != HTTPClient.STATUS_BODY and after_status != HTTPClient.STATUS_CONNECTED:
			_consume_sse_buffer()
			_fail_sse("SSE stream ended (%d)" % after_status)
		return
	# Server closed the stream or errored: drain buffered frames, then reconnect.
	_consume_sse_buffer()
	_fail_sse("SSE stream status %d" % status)


func _mark_sse_connected() -> void:
	_sse_backoff_delay = SSE_BACKOFF_MIN_SEC
	var reconnected: bool = _sse_connected_once
	_sse_connected_once = true
	if not _sse_connected_emitted:
		_sse_connected_emitted = true
		sse_connection_changed.emit(true)
	if reconnected:
		sse_reconnected.emit()


func _fail_sse(_reason: String) -> void:
	var was_emitted: bool = _sse_connected_emitted
	_teardown_sse_client()
	_sse_connected_emitted = false
	if was_emitted:
		sse_connection_changed.emit(false)
	if not _sse_active or not sse_enabled:
		_sse_state = SseState.DISCONNECTED
		return
	_sse_backoff_timer = _sse_backoff_delay
	_sse_backoff_delay = clampf(_sse_backoff_delay * 2.0, SSE_BACKOFF_MIN_SEC, SSE_BACKOFF_MAX_SEC)
	_sse_state = SseState.BACKOFF


func _consume_sse_buffer() -> void:
	var result: Dictionary = parse_sse_frames(_sse_buffer)
	_sse_buffer = String(result.get("remainder", ""))
	var frames_v: Variant = result.get("frames", [])
	if frames_v is Array:
		for frame_v: Variant in (frames_v as Array):
			if frame_v is Dictionary:
				_handle_sse_event(frame_v as Dictionary)


## Parses complete `text/event-stream` frames (separated by a blank line) and
## returns `{ "frames": Array[Dictionary], "remainder": String }`.
## Each frame dictionary is the parsed JSON payload of its `data:` lines.
static func parse_sse_frames(buffer: String) -> Dictionary:
	var frames: Array[Dictionary] = []
	var norm: String = buffer.replace("\r\n", "\n").replace("\r", "\n")
	var sep: int = norm.find("\n\n")
	while sep != -1:
		var block: String = norm.substr(0, sep)
		norm = norm.substr(sep + 2)
		var frame: Dictionary = _parse_sse_block(block)
		if not frame.is_empty():
			frames.append(frame)
		sep = norm.find("\n\n")
	return {"frames": frames, "remainder": norm}


static func _parse_sse_block(block: String) -> Dictionary:
	var data_lines: PackedStringArray = PackedStringArray()
	var event_name: String = ""
	var event_id: String = ""
	for raw_line: String in block.split("\n"):
		var line: String = raw_line
		if line.is_empty() or line.begins_with(":"):
			continue
		var colon: int = line.find(":")
		var field: String = line if colon == -1 else line.substr(0, colon)
		var value: String = "" if colon == -1 else line.substr(colon + 1)
		if value.begins_with(" "):
			value = value.substr(1)
		match field:
			"data":
				data_lines.append(value)
			"event":
				event_name = value
			"id":
				event_id = value
	if data_lines.is_empty():
		return {}
	var data_text: String = "\n".join(data_lines)
	var json := JSON.new()
	var parsed: Variant = null
	if json.parse(data_text) == OK:
		parsed = json.data
	if parsed is Dictionary:
		var out: Dictionary = parsed as Dictionary
		if not event_name.is_empty() and not out.has("event"):
			out["event"] = event_name
		if not event_id.is_empty() and not out.has("id"):
			out["id"] = event_id
		return out
	return {"type": event_name if not event_name.is_empty() else "message", "raw": data_text}


func _handle_sse_event(event: Dictionary) -> void:
	var event_type: String = String(event.get("type", event.get("event", "")))
	if event_type.is_empty():
		return
	var data_v: Variant = event.get("data", {})
	var data: Dictionary = {}
	if data_v is Dictionary:
		data = data_v as Dictionary
	else:
		data = {"value": data_v}
	var session_id: String = String(data.get("sessionID", data.get("session_id", "")))
	match event_type:
		"server.connected":
			_sse_watchdog = 0.0
		"session.text.delta":
			var message_id: String = String(data.get("assistantMessageID", data.get("messageID", "")))
			var delta: String = String(data.get("delta", ""))
			text_delta.emit(session_id, message_id, delta)
		"session.text.ended":
			var ended_id: String = String(data.get("assistantMessageID", data.get("messageID", "")))
			var full_text: String = String(data.get("text", ""))
			text_ended.emit(session_id, ended_id, full_text)
		"session.tool.called", "session.tool.progress", "session.tool.success", "session.tool.failed":
			tool_event.emit(session_id, event_type, data)
		"permission.asked":
			permission_asked.emit(data)
		"session.idle":
			session_idle.emit(session_id)
		"session.execution.failed":
			session_failed.emit(session_id, _extract_structured_error(data.get("error", null)))
		_:
			pass


func _extract_structured_error(error_v: Variant) -> String:
	if error_v is Dictionary:
		var d: Dictionary = error_v as Dictionary
		var message: String = String(d.get("message", ""))
		if not message.is_empty():
			return message
		return JSON.stringify(d)
	if error_v == null:
		return "Error de ejecución de la sesión"
	return String(error_v)
