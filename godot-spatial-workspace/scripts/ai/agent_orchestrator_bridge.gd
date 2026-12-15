class_name AgentOrchestratorBridge
extends Node
## Unified bridge between the Godot Spatial Orchestrator and external or demo
## coding-agent orchestrators (`Orca`, `OpenCode`, `T3Code`, `Auto`), routed
## through `ProviderRevolver` for Free Tier failover and Cost Control.
##
## Supports configurable LAN / Tailscale base URLs and Bearer tokens so standalone
## PICO 4 Ultra builds connect directly to host services, with automatic demo fallback.

signal task_queued(task: Dictionary)
signal task_progress(task_id: String, progress: float, stage: String, slot_display: String)
signal task_completed(task: Dictionary)
signal task_failed(task_id: String, reason: String)
signal backend_health_updated(backend: String, online: bool, status_text: String)
signal provider_files_received(backend: String, files: Array)
signal provider_file_content_received(backend: String, file_path: String, content: String, diff_text: String)
signal provider_preview_received(payload: Dictionary)

const ProviderRevolverScript := preload("res://scripts/ai/provider_revolver.gd")
const SpatialUiParserScript := preload("res://scripts/ui/spatial_ui_parser.gd")

const CONFIG_SAVE_PATH := "user://orchestrator_api_config.json"
const CONFIG_CANDIDATE_PATHS := [
	"user://orchestrator_api_config.json",
	"/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/orchestrator_api_config.json",
	"/sdcard/orchestrator_api_config.json",
	"user://spatial_workspace_secrets.json",
	"/storage/emulated/0/Android/data/com.spatialworkspace.pico/files/spatial_workspace_secrets.json",
	"/sdcard/spatial_workspace_secrets.json",
]

const BACKENDS := {
	"orca": {
		"name": "Orca",
		"default_url": "http://127.0.0.1:4100",
		"task_path": "/v1/tasks",
		"health_path": "/health",
		"files_path": "/v1/files",
		"file_content_path": "/v1/file",
		"specialty": "Parallel multi-agent execution & telemetry",
	},
	"opencode": {
		"name": "OpenCode",
		"default_url": "http://127.0.0.1:4096",
		"task_path": "/session",
		"health_path": "/global/health",
		"files_path": "/file",
		"file_content_path": "/file/content",
		"specialty": "Codebase engineering, shaders & PR reviews",
	},
	"t3code": {
		"name": "T3Code",
		"default_url": "http://127.0.0.1:3773",
		"task_path": "/api/delegate",
		"health_path": "/api/projects",
		"files_path": "/api/files",
		"file_content_path": "/api/file",
		"specialty": "Thread orchestration, research & MCP workflows",
	},
}

const ROLE_TO_BACKEND := {
	"spatial_coder": "opencode",
	"mcp_researcher": "t3code",
	"scene_architect": "orca",
	"qa_verifier": "opencode",
	"cost_analyst": "orca",
}

const ROLE_DEMO_FILES := {
	"spatial_coder": [
		"scripts/ui/spatial_panel_3d.gd",
		"scripts/xr/pico_spatial_mesh_manager.gd",
		"scripts/ai/agent_orchestrator_bridge.gd",
	],
	"mcp_researcher": [
		"scripts/ai/mcp_spatial_apps_registry.gd",
		"scripts/ai/gpt_live_client.gd",
		"scripts/ai/provider_revolver.gd",
	],
	"scene_architect": [
		"scripts/xr/xr_manager.gd",
		"scripts/workspace/thinking_orb.gd",
		"scripts/workspace/workspace.gd",
	],
	"cost_analyst": [
		"scripts/ai/provider_revolver.gd",
		"scripts/ai/live_model_manager.gd",
	],
}

@export var demo_mode := true

var revolver: ProviderRevolverScript = null

var _tasks: Array[Dictionary] = []
var _task_seq: int = 0
var _active_backend_filter: String = "auto"
var _backend_configs: Dictionary = {}
var _last_loaded_config_path: String = ""


func _init() -> void:
	_reset_backend_defaults()
	load_api_config()


func _ready() -> void:
	if revolver == null:
		revolver = ProviderRevolverScript.new()


func _process(delta: float) -> void:
	if _tasks.is_empty():
		return
	for task: Dictionary in _tasks:
		var st: String = String(task.get("status", ""))
		if st == "completed" or st == "failed":
			continue
		if bool(task.get("live_http", false)):
			continue

		var elapsed: float = float(task.get("elapsed", 0.0)) + delta
		task["elapsed"] = elapsed
		var stage_idx: int = int(task.get("stage_idx", 0))
		var slot_display: String = String(task.get("slot_display", ""))

		if stage_idx == 0 and elapsed >= 0.35:
			task["stage_idx"] = 1
			task["status"] = "running"
			task["progress"] = 0.25
			task["stage"] = "Planificando sub-tareas"
			task_progress.emit(String(task["id"]), 0.25, String(task["stage"]), slot_display)
		elif stage_idx == 1 and elapsed >= 0.85:
			task["stage_idx"] = 2
			task["progress"] = 0.60
			task["stage"] = "Ejecutando MCP & herramientas"
			task_progress.emit(String(task["id"]), 0.60, String(task["stage"]), slot_display)
		elif stage_idx == 2 and elapsed >= 1.20:
			task["stage_idx"] = 3
			task["progress"] = 0.90
			task["stage"] = "Ensamblando Artifact 3D"
			task_progress.emit(String(task["id"]), 0.90, String(task["stage"]), slot_display)
		elif stage_idx < 4 and elapsed >= 1.40:
			_finalize_demo_task(task)


func _reset_backend_defaults() -> void:
	_backend_configs.clear()
	for backend_key: String in BACKENDS.keys():
		var meta: Dictionary = BACKENDS[backend_key]
		_backend_configs[backend_key] = {
			"name": String(meta.get("name", backend_key)),
			"base_url": String(meta.get("default_url", "")),
			"token": "",
			"task_path": String(meta.get("task_path", "")),
			"health_path": String(meta.get("health_path", "/health")),
			"files_path": String(meta.get("files_path", "/files")),
			"file_content_path": String(meta.get("file_content_path", "/file")),
			"online": false,
			"last_health_text": "Sin verificar",
		}


## Loads LAN/Tailscale URLs, tokens, and live_mode flag from disk + environment variables.
func load_api_config() -> Dictionary:
	_reset_backend_defaults()
	_last_loaded_config_path = ""

	for path: String in CONFIG_CANDIDATE_PATHS:
		if not FileAccess.file_exists(path):
			continue
		var txt: String = FileAccess.get_file_as_string(path)
		if txt.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(txt)
		if not (parsed is Dictionary):
			continue
		var data: Dictionary = parsed
		_apply_config_dict(data)
		_last_loaded_config_path = path
		if path.ends_with("orchestrator_api_config.json"):
			break

	var env_host: String = OS.get_environment("ORCHESTRATOR_HOST").strip_edges()
	if not env_host.is_empty():
		configure_backend("opencode", "http://%s:4096" % env_host)
		configure_backend("t3code", "http://%s:3773" % env_host)
		configure_backend("orca", "http://%s:4100" % env_host)

	var env_opencode: String = OS.get_environment("OPENCODE_API_URL").strip_edges()
	if not env_opencode.is_empty():
		configure_backend("opencode", env_opencode, OS.get_environment("OPENCODE_API_TOKEN"))
	elif not OS.get_environment("OPENCODE_API_TOKEN").is_empty():
		configure_backend("opencode", "", OS.get_environment("OPENCODE_API_TOKEN"))

	var env_t3: String = OS.get_environment("T3CODE_API_URL").strip_edges()
	if not env_t3.is_empty():
		configure_backend("t3code", env_t3, OS.get_environment("T3CODE_API_TOKEN"))
	elif not OS.get_environment("T3CODE_API_TOKEN").is_empty():
		configure_backend("t3code", "", OS.get_environment("T3CODE_API_TOKEN"))

	var env_orca: String = OS.get_environment("ORCA_API_URL").strip_edges()
	if not env_orca.is_empty():
		configure_backend("orca", env_orca, OS.get_environment("ORCA_API_TOKEN"))
	elif not OS.get_environment("ORCA_API_TOKEN").is_empty():
		configure_backend("orca", "", OS.get_environment("ORCA_API_TOKEN"))

	var env_live: String = OS.get_environment("ORCHESTRATOR_LIVE_MODE").strip_edges().to_lower()
	if env_live == "1" or env_live == "true" or env_live == "on":
		demo_mode = false

	return get_all_backend_configs()


static func _safe_str(d: Dictionary, key1: String, key2: String = "") -> String:
	var v: Variant = d.get(key1, null)
	if v == null and not key2.is_empty():
		v = d.get(key2, null)
	if v == null:
		return ""
	return str(v).strip_edges()


func _apply_config_dict(data: Dictionary) -> void:
	if data.has("live_mode"):
		demo_mode = not bool(data.get("live_mode", false))
	var host_ip: String = _safe_str(data, "host_ip", "orchestrator_host")
	if not host_ip.is_empty():
		configure_backend("opencode", "http://%s:4096" % host_ip)
		configure_backend("t3code", "http://%s:3773" % host_ip)
		configure_backend("orca", "http://%s:4100" % host_ip)

	var backends_var: Variant = data.get("backends", null)
	if backends_var is Dictionary:
		var bdict: Dictionary = backends_var
		for b_key: String in BACKENDS.keys():
			if bdict.has(b_key) and bdict[b_key] is Dictionary:
				var entry: Dictionary = bdict[b_key]
				var base_u: String = _safe_str(entry, "base_url", "url")
				var tok: String = _safe_str(entry, "token", "api_key")
				configure_backend(b_key, base_u, tok)

	# Flat alias keys convenience
	for b_key: String in BACKENDS.keys():
		var u_flat: String = _safe_str(data, "%s_url" % b_key)
		var t_flat: String = _safe_str(data, "%s_token" % b_key)
		if not u_flat.is_empty() or not t_flat.is_empty():
			configure_backend(b_key, u_flat, t_flat)


func save_api_config(custom_cfg: Dictionary = {}) -> bool:
	if not custom_cfg.is_empty():
		_apply_config_dict(custom_cfg)
	var out: Dictionary = {
		"live_mode": not demo_mode,
		"backends": get_all_backend_configs(),
		"updated_at": Time.get_datetime_string_from_system(),
	}
	var f: FileAccess = FileAccess.open(CONFIG_SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(out, "  "))
	f.flush()
	return true


func set_live_mode(enabled: bool) -> void:
	demo_mode = not enabled


func is_live_mode() -> bool:
	return not demo_mode


func configure_backend(backend: String, base_url: String, token: String = "") -> void:
	var key: String = backend.strip_edges().to_lower()
	if not _backend_configs.has(key):
		return
	var cfg: Dictionary = _backend_configs[key]
	var clean_url: String = _normalize_base_url(base_url)
	if not clean_url.is_empty():
		cfg["base_url"] = clean_url
	if not token.strip_edges().is_empty():
		cfg["token"] = token.strip_edges()
	_backend_configs[key] = cfg


func get_backend_config(backend: String) -> Dictionary:
	var key: String = backend.strip_edges().to_lower()
	if _backend_configs.has(key):
		return (_backend_configs[key] as Dictionary).duplicate(true)
	return {}


func get_all_backend_configs() -> Dictionary:
	return _backend_configs.duplicate(true)


func set_revolver(rev: ProviderRevolverScript) -> void:
	if rev != null:
		revolver = rev


func set_preferred_backend(backend: String) -> void:
	var cleaned := backend.strip_edges().to_lower()
	if cleaned in ["auto", "orca", "opencode", "t3code"]:
		_active_backend_filter = cleaned


func get_preferred_backend() -> String:
	return _active_backend_filter


func resolve_backend(backend: String, role: String) -> String:
	var requested := backend.strip_edges().to_lower()
	if requested == "auto" or requested.is_empty():
		requested = _active_backend_filter
	if requested == "auto" or requested.is_empty():
		return String(ROLE_TO_BACKEND.get(role, "orca"))
	if BACKENDS.has(requested):
		return requested
	return "orca"


func dispatch_expert_task(backend: String, role: String, prompt: String, custom_revolver: Object = null) -> Dictionary:
	var active_rev := (custom_revolver as ProviderRevolverScript) if (custom_revolver is ProviderRevolverScript) else revolver
	if active_rev == null:
		active_rev = ProviderRevolverScript.new()
		revolver = active_rev

	var resolved_backend := resolve_backend(backend, role)
	var backend_info: Dictionary = BACKENDS.get(resolved_backend, BACKENDS["orca"])
	var cfg: Dictionary = get_backend_config(resolved_backend)
	var slot := active_rev.acquire_slot(role, 1800)

	_task_seq += 1
	var task_id := "task_%03d_%s" % [_task_seq, resolved_backend]
	var task_ep: String = String(cfg.get("base_url", String(backend_info.get("default_url", "")))) + String(cfg.get("task_path", ""))
	var task: Dictionary = {
		"id": task_id,
		"backend": resolved_backend,
		"backend_name": String(backend_info.get("name", resolved_backend)),
		"endpoint": task_ep,
		"role": role,
		"prompt": prompt,
		"status": "queued",
		"progress": 0.0,
		"stage": "En cola",
		"stage_idx": 0,
		"elapsed": 0.0,
		"live_http": false,
		"provider_slot": String(slot.get("id", "")),
		"provider": String(slot.get("provider", "")),
		"model": String(slot.get("model", "")),
		"slot_display": String(slot.get("display", "")),
		"free_tier": bool(slot.get("free_tier", true)),
		"cost_usd": 0.0,
		"saved_usd": 0.0,
		"files": [],
		"summary": "",
		"preview": {},
		"artifacts": [],
		"_revolver_ref": active_rev,
	}

	_tasks.append(task)
	while _tasks.size() > 24:
		_tasks.remove_at(0)

	task_queued.emit(task.duplicate(true))

	if not demo_mode and is_inside_tree():
		_start_live_http_task(task)

	return task.duplicate(true)


func complete_demo_tasks_immediately() -> void:
	for task: Dictionary in _tasks:
		var st: String = String(task.get("status", ""))
		if st != "completed" and st != "failed":
			task["live_http"] = false
			_finalize_demo_task(task)


func get_tasks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t: Dictionary in _tasks:
		var clean := t.duplicate(true)
		clean.erase("_revolver_ref")
		out.append(clean)
	return out


func get_active_count() -> int:
	var count := 0
	for t: Dictionary in _tasks:
		var st := String(t.get("status", ""))
		if st == "queued" or st == "running":
			count += 1
	return count


func clear_finished_tasks() -> void:
	for i in range(_tasks.size() - 1, -1, -1):
		var st := String(_tasks[i].get("status", ""))
		if st == "completed" or st == "failed":
			_tasks.remove_at(i)


## Pings one or all configured backends (`opencode`, `t3code`, `orca`) over HTTP.
func check_backend_health(backend: String = "all") -> void:
	var targets: Array[String] = []
	var b_clean: String = backend.strip_edges().to_lower()
	if b_clean == "all" or b_clean.is_empty() or b_clean == "auto":
		targets = ["opencode", "t3code", "orca"]
	elif BACKENDS.has(b_clean):
		targets = [b_clean]
	else:
		return

	if demo_mode or not is_inside_tree():
		for b_key: String in targets:
			var cfg: Dictionary = _backend_configs.get(b_key, {})
			cfg["online"] = false
			cfg["last_health_text"] = "Demo listo (%s)" % String(cfg.get("base_url", ""))
			_backend_configs[b_key] = cfg
			backend_health_updated.emit(b_key, false, String(cfg["last_health_text"]))
		return

	for b_key: String in targets:
		var cfg: Dictionary = _backend_configs.get(b_key, {})
		var base_u: String = String(cfg.get("base_url", ""))
		var h_path: String = String(cfg.get("health_path", "/health"))
		var tok: String = String(cfg.get("token", ""))
		var url: String = base_u + h_path
		var req := _spawn_http_request(3.0)
		req.request_completed.connect(func(res: int, code: int, hdrs: PackedStringArray, body: PackedByteArray) -> void:
			req.queue_free()
			var ok: bool = res == HTTPRequest.RESULT_SUCCESS and (code >= 200 and code < 400 or code == 401)
			var status_msg: String = ""
			if res != HTTPRequest.RESULT_SUCCESS:
				status_msg = "Offline (err=%d) · %s" % [res, base_u]
			elif code == 401:
				status_msg = "Activo · Token requerido (401)"
			elif _is_html_response(hdrs, body):
				status_msg = "HTTP %d (SPA/Web) · %s" % [code, base_u]
			else:
				status_msg = "Online HTTP %d · %s" % [code, base_u]
			var upd: Dictionary = _backend_configs.get(b_key, {})
			upd["online"] = ok
			upd["last_health_text"] = status_msg
			_backend_configs[b_key] = upd
			backend_health_updated.emit(b_key, ok, status_msg)
		)
		var err: Error = req.request(url, _build_headers(tok), HTTPClient.METHOD_GET)
		if err != OK:
			req.queue_free()
			backend_health_updated.emit(b_key, false, "Error HTTP (%d)" % err)


## Requests file tree / entries from a remote provider, or lists local workspace scripts in Demo mode.
func fetch_remote_files(backend: String = "auto", dir_path: String = "") -> void:
	var resolved: String = resolve_backend(backend, "spatial_coder")
	if demo_mode or not is_inside_tree():
		var local_files: Array = _collect_local_workspace_files(dir_path)
		provider_files_received.emit(resolved, local_files)
		return

	var cfg: Dictionary = get_backend_config(resolved)
	var base_u: String = String(cfg.get("base_url", ""))
	var f_path: String = String(cfg.get("files_path", "/file"))
	var tok: String = String(cfg.get("token", ""))
	var url: String = base_u + f_path
	if not dir_path.strip_edges().is_empty():
		url += "?path=%s" % dir_path.strip_edges().uri_encode()

	var req := _spawn_http_request(6.0)
	req.request_completed.connect(func(res: int, code: int, hdrs: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if res == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300 and not _is_html_response(hdrs, body):
			var files: Array = parse_files_response(resolved, body.get_string_from_utf8())
			if not files.is_empty():
				provider_files_received.emit(resolved, files)
				return
		# Fallback to local workspace files so viewer stays useful
		provider_files_received.emit(resolved, _collect_local_workspace_files(dir_path))
	)
	var err: Error = req.request(url, _build_headers(tok), HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		provider_files_received.emit(resolved, _collect_local_workspace_files(dir_path))


## Fetches file text + optional diff from a remote provider, falling back to local workspace read.
func fetch_remote_file_content(backend: String, file_path: String) -> void:
	var resolved: String = resolve_backend(backend, "spatial_coder")
	var clean_path: String = file_path.strip_edges()
	if clean_path.is_empty():
		return

	if demo_mode or not is_inside_tree():
		_emit_local_file_content(resolved, clean_path)
		return

	var cfg: Dictionary = get_backend_config(resolved)
	var base_u: String = String(cfg.get("base_url", ""))
	var fc_path: String = String(cfg.get("file_content_path", "/file/content"))
	var tok: String = String(cfg.get("token", ""))
	var sep: String = "&" if fc_path.contains("?") else "?"
	var url: String = "%s%s%spath=%s" % [base_u, fc_path, sep, clean_path.uri_encode()]

	var req := _spawn_http_request(6.0)
	req.request_completed.connect(func(res: int, code: int, hdrs: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if res == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300 and not _is_html_response(hdrs, body):
			var raw: String = body.get_string_from_utf8()
			var parsed_dict: Dictionary = parse_file_content_response(raw)
			var content_str: String = String(parsed_dict.get("content", ""))
			var diff_str: String = String(parsed_dict.get("diff", ""))
			if not content_str.is_empty() or not diff_str.is_empty():
				provider_file_content_received.emit(resolved, clean_path, content_str, diff_str)
				return
		_emit_local_file_content(resolved, clean_path)
	)
	var err: Error = req.request(url, _build_headers(tok), HTTPClient.METHOD_GET)
	if err != OK:
		req.queue_free()
		_emit_local_file_content(resolved, clean_path)


func _start_live_http_task(task: Dictionary) -> void:
	var backend: String = String(task.get("backend", "orca"))
	var slot_display: String = String(task.get("slot_display", ""))
	task["status"] = "running"
	task["progress"] = 0.20
	task["stage"] = "Conectando API %s" % String(task.get("backend_name", backend))
	task_progress.emit(String(task["id"]), 0.20, String(task["stage"]), slot_display)

	if backend == "opencode":
		_dispatch_opencode_session_task(task)
	else:
		_dispatch_generic_http_task(task)


func _dispatch_opencode_session_task(task: Dictionary) -> void:
	var cfg: Dictionary = get_backend_config("opencode")
	var base_u: String = String(cfg.get("base_url", ""))
	var tok: String = String(cfg.get("token", ""))
	var create_url: String = base_u + "/session"

	var req := _spawn_http_request(6.0)
	req.request_completed.connect(func(res: int, code: int, hdrs: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if res != HTTPRequest.RESULT_SUCCESS or code < 200 or code >= 300 or _is_html_response(hdrs, body):
			_handle_http_task_failure(task, code, "OpenCode /session HTTP %d" % code)
			return
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		var session_id: String = ""
		if parsed is Dictionary:
			session_id = String((parsed as Dictionary).get("id", ""))
		if session_id.is_empty():
			_handle_http_task_failure(task, code, "OpenCode session id vacío")
			return
		_send_opencode_prompt(task, base_u, tok, session_id)
	)
	var payload: String = JSON.stringify({"title": "Spatial XR: %s" % String(task.get("role", "expert"))})
	var err: Error = req.request(create_url, _build_headers(tok), HTTPClient.METHOD_POST, payload)
	if err != OK:
		req.queue_free()
		_handle_http_task_failure(task, 0, "OpenCode HTTP init error %d" % err)


func _send_opencode_prompt(task: Dictionary, base_u: String, tok: String, session_id: String) -> void:
	var msg_url: String = "%s/session/%s/message" % [base_u, session_id.uri_encode()]
	var slot_display: String = String(task.get("slot_display", ""))
	task["progress"] = 0.55
	task["stage"] = "OpenCode ejecutando prompt"
	task_progress.emit(String(task["id"]), 0.55, String(task["stage"]), slot_display)

	var req := _spawn_http_request(25.0)
	req.request_completed.connect(func(res: int, code: int, hdrs: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if res == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300 and not _is_html_response(hdrs, body):
			var parsed: Dictionary = parse_live_task_response("opencode", body.get_string_from_utf8(), task)
			_finalize_live_task(task, parsed)
		else:
			_handle_http_task_failure(task, code, "OpenCode message HTTP %d" % code)
	)
	var payload: String = JSON.stringify({
		"parts": [{"type": "text", "text": String(task.get("prompt", ""))}],
	})
	var err: Error = req.request(msg_url, _build_headers(tok), HTTPClient.METHOD_POST, payload)
	if err != OK:
		req.queue_free()
		_handle_http_task_failure(task, 0, "OpenCode POST error %d" % err)


func _dispatch_generic_http_task(task: Dictionary) -> void:
	var backend: String = String(task.get("backend", "orca"))
	var cfg: Dictionary = get_backend_config(backend)
	var base_u: String = String(cfg.get("base_url", ""))
	var t_path: String = String(cfg.get("task_path", "/v1/tasks"))
	var tok: String = String(cfg.get("token", ""))
	var url: String = base_u + t_path

	var req := _spawn_http_request(15.0)
	req.request_completed.connect(func(res: int, code: int, hdrs: PackedStringArray, body: PackedByteArray) -> void:
		req.queue_free()
		if res == HTTPRequest.RESULT_SUCCESS and code >= 200 and code < 300 and not _is_html_response(hdrs, body):
			var parsed: Dictionary = parse_live_task_response(backend, body.get_string_from_utf8(), task)
			_finalize_live_task(task, parsed)
		else:
			_handle_http_task_failure(task, code, "%s HTTP %d" % [String(task.get("backend_name", backend)), code])
	)
	var payload: String = JSON.stringify({
		"task_id": String(task.get("id", "")),
		"role": String(task.get("role", "spatial_coder")),
		"prompt": String(task.get("prompt", "")),
		"model": String(task.get("model", "")),
	})
	var err: Error = req.request(url, _build_headers(tok), HTTPClient.METHOD_POST, payload)
	if err != OK:
		req.queue_free()
		_handle_http_task_failure(task, 0, "%s POST error %d" % [backend, err])


func _handle_http_task_failure(task: Dictionary, http_code: int, reason: String) -> void:
	if http_code == 429:
		var rev: ProviderRevolverScript = task.get("_revolver_ref", revolver) as ProviderRevolverScript
		if rev != null:
			rev.report_rate_limit(String(task.get("provider_slot", "")))
	task["fallback_reason"] = reason
	task["live_http"] = false
	_finalize_demo_task(task)


func _finalize_live_task(task: Dictionary, parsed: Dictionary) -> void:
	var rev: ProviderRevolverScript = task.get("_revolver_ref", revolver) as ProviderRevolverScript
	var slot_id: String = String(task.get("provider_slot", ""))
	if rev != null:
		var usage: Dictionary = rev.record_usage(slot_id, 1450, 620)
		task["cost_usd"] = float(usage.get("cost_usd", 0.0))
		task["saved_usd"] = float(usage.get("saved_usd", 0.0))

	var summary_str: String = String(parsed.get("summary", ""))
	var files_arr: Array = parsed.get("files", [])
	var preview_dict: Dictionary = parsed.get("preview", {})

	task["stage_idx"] = 4
	task["status"] = "completed"
	task["progress"] = 1.0
	task["stage"] = "Completado (API Live)"
	task["live_http"] = true
	task["summary"] = summary_str
	task["files"] = files_arr
	task["preview"] = preview_dict
	task["artifacts"] = _build_live_or_demo_artifacts(task, rev, summary_str)

	var backend_key: String = String(task.get("backend", "auto"))
	if not files_arr.is_empty():
		provider_files_received.emit(backend_key, files_arr)
	if not preview_dict.is_empty():
		provider_preview_received.emit(preview_dict)

	var snapshot: Dictionary = task.duplicate(true)
	snapshot.erase("_revolver_ref")
	task_progress.emit(String(task["id"]), 1.0, String(task["stage"]), String(task.get("slot_display", "")))
	task_completed.emit(snapshot)


func _finalize_demo_task(task: Dictionary) -> void:
	var rev := task.get("_revolver_ref", revolver) as ProviderRevolverScript
	var slot_id := String(task.get("provider_slot", ""))
	if rev != null:
		var usage := rev.record_usage(slot_id, 1450, 620)
		task["cost_usd"] = float(usage.get("cost_usd", 0.0))
		task["saved_usd"] = float(usage.get("saved_usd", 0.0))

	var role: String = String(task.get("role", "spatial_coder"))
	var backend_key: String = String(task.get("backend", "auto"))
	var backend_name: String = String(task.get("backend_name", "Agent"))
	var demo_files: Array = ROLE_DEMO_FILES.get(role, ROLE_DEMO_FILES["spatial_coder"])

	task["stage_idx"] = 4
	task["status"] = "completed"
	task["progress"] = 1.0
	task["stage"] = "Completado"
	task["files"] = demo_files.duplicate()
	task["artifacts"] = _build_demo_artifacts_for_task(task, rev)
	var first_art_body: String = ""
	if not (task["artifacts"] as Array).is_empty():
		var first_art: Dictionary = (task["artifacts"] as Array)[0]
		first_art_body = String(first_art.get("body", ""))
	task["summary"] = first_art_body
	task["preview"] = {
		"title": "%s · %s" % [backend_name, role],
		"provider": backend_name,
		"body": first_art_body,
		"url": String(task.get("endpoint", "")),
		"files": demo_files.duplicate(),
	}

	var snapshot := task.duplicate(true)
	snapshot.erase("_revolver_ref")
	task_progress.emit(String(task["id"]), 1.0, "Completado", String(task.get("slot_display", "")))
	task_completed.emit(snapshot)
	provider_files_received.emit(backend_key, demo_files.duplicate())
	provider_preview_received.emit(task["preview"])


func _build_live_or_demo_artifacts(task: Dictionary, rev: ProviderRevolverScript, summary_str: String) -> Array[Dictionary]:
	var artifacts: Array[Dictionary] = _build_demo_artifacts_for_task(task, rev)
	if not summary_str.is_empty() and not artifacts.is_empty():
		var first: Dictionary = artifacts[0]
		first["body"] = summary_str.substr(0, 260)
		artifacts[0] = first
	return artifacts


func _build_demo_artifacts_for_task(task: Dictionary, rev: ProviderRevolverScript) -> Array[Dictionary]:
	var role := String(task.get("role", "spatial_coder"))
	var backend_name := String(task.get("backend_name", "Agent"))
	var model_name := String(task.get("model", "free"))
	var cost_summary := rev.get_cost_summary() if rev != null else {}
	var artifacts: Array[Dictionary] = []

	match role:
		"cost_analyst":
			artifacts.append({
				"app_id": "mcp.cost_telemetry.hud",
				"title": "%s · Cost & Revolver Audit" % backend_name,
				"subtitle": "Modelo: %s | 429 Failovers: %d" % [model_name, int(cost_summary.get("failover_count", 0))],
				"body": "Gasto real: $%.4f / Cap $%.2f\nAhorro Free Tier: $%.4f\nRequests: %d" % [
					float(cost_summary.get("session_spent_usd", 0.0)),
					float(cost_summary.get("daily_budget_usd", 1.0)),
					float(cost_summary.get("estimated_saved_usd", 0.0)),
					int(cost_summary.get("total_requests", 0)),
				],
				"bars": [0.88, 0.72, 0.94, 1.0],
			})
		"spatial_coder", "qa_verifier":
			artifacts.append({
				"app_id": "mcp.github.pr_board",
				"title": "%s · Shader & PR Check" % backend_name,
				"subtitle": "%s · Check pass" % model_name,
				"body": "Diff verificado: SpatialPanel3D + Occlusion Shader\nEstado CI: 5/5 checks OK\nHot-reload listo en wZed.",
				"run_file": "index.js",
			})
		"scene_architect":
			artifacts.append({
				"app_id": "mcp.spatial_room.twin",
				"title": "%s · Room Twin Layout" % backend_name,
				"subtitle": "SpatialLM + PICO Mesh (%s)" % model_name,
				"body": "Sala 4.6m x 2.8m · Mesa, Silla, Sofá\nOclusión 6DoF y anclajes activos.",
				"spawn_note": "Twin 3D generado por %s" % backend_name,
			})
		"mcp_researcher":
			artifacts.append({
				"app_id": "mcp.docs.knowledge_graph",
				"title": "%s · Investigación MCP" % backend_name,
				"subtitle": "Fuentes indexadas (%s)" % model_name,
				"body": "OpenXR XR_BD_spatial_mesh + SecureMR NPU\n3 fuentes añadidas al Carrusel & Mapa de Ideas.",
				"card_title": "MCP Research (%s)" % backend_name,
				"card_badge": "MCP APP",
				"card_summary": String(task.get("prompt", "Síntesis automática de fuentes espaciales.")),
			})
		_:
			artifacts.append({
				"app_id": "mcp.terminal.task_runner",
				"title": "%s · Task Pod" % backend_name,
				"subtitle": "%s · Completado" % model_name,
				"body": String(task.get("prompt", "Tarea de agente completada.")),
			})

	if role != "cost_analyst":
		artifacts.append({
			"app_id": "mcp.terminal.task_runner",
			"title": "%s · Execution Log" % backend_name,
			"subtitle": "%s · $%.4f USD" % [model_name, float(task.get("cost_usd", 0.0))],
			"body": "Task ID: %s\nPrompt: %s\nEstado: OK -> 3D Artifact actualizado." % [
				String(task.get("id", "")),
				String(task.get("prompt", "")),
			],
		})
	return artifacts


## Parses live JSON responses from OpenCode, T3Code, or Orca into a normalized dictionary.
static func parse_live_task_response(backend: String, body_text: String, task_context: Dictionary = {}) -> Dictionary:
	var parsed: Variant = JSON.parse_string(body_text)
	var summary_text: String = ""
	var files: Array = []
	var backend_label: String = String(task_context.get("backend_name", backend.capitalize()))
	var endpoint_url: String = String(task_context.get("endpoint", ""))

	var spatial_ui_specs: Array[Dictionary] = []

	if parsed is Dictionary:
		var root: Dictionary = parsed
		# OpenCode /session/{id}/message returns {info: {...}, parts: [{type: "text", text: "..."}, ...]}
		if root.has("parts") and root["parts"] is Array:
			var text_chunks: Array[String] = []
			for part_var: Variant in root["parts"] as Array:
				if part_var is Dictionary:
					var part: Dictionary = part_var
					var ptype: String = String(part.get("type", ""))
					if ptype == "text" and part.has("text"):
						text_chunks.append(String(part["text"]))
					elif ptype == "patch" and part.has("files") and part["files"] is Array:
						for f_item: Variant in part["files"] as Array:
							files.append(str(f_item))
			summary_text = "\n".join(text_chunks).strip_edges()

		if summary_text.is_empty():
			for key: String in ["summary", "output", "message", "text", "result", "response"]:
				if root.has(key) and root[key] is String:
					summary_text = String(root[key]).strip_edges()
					break

		if files.is_empty():
			for fkey: String in ["files", "changed_files", "paths"]:
				if root.has(fkey) and root[fkey] is Array:
					for item: Variant in root[fkey] as Array:
						if item is Dictionary:
							var p: String = String((item as Dictionary).get("path", (item as Dictionary).get("name", "")))
							if not p.is_empty():
								files.append(p)
						else:
							var s: String = str(item).strip_edges()
							if not s.is_empty():
								files.append(s)
					break

		if root.has("url") and root["url"] is String and not String(root["url"]).is_empty():
			endpoint_url = String(root["url"])

	if summary_text.is_empty():
		summary_text = body_text.strip_edges().substr(0, 600)

	var fences: Array[String] = SpatialUiParserScript.extract_fences(summary_text)
	if fences.is_empty() and not body_text.is_empty():
		fences = SpatialUiParserScript.extract_fences(body_text)
	for fence_text in fences:
		var parsed_ui: Dictionary = SpatialUiParserScript.parse_spec(fence_text)
		if bool(parsed_ui.get("ok", false)):
			var spec_val: Variant = parsed_ui.get("spec", {})
			if spec_val is Dictionary and not (spec_val as Dictionary).is_empty():
				spatial_ui_specs.append((spec_val as Dictionary).duplicate(true))

	return {
		"summary": summary_text,
		"files": files,
		"spatial_ui_specs": spatial_ui_specs,
		"preview": {
			"title": "%s · Live Result" % backend_label,
			"provider": backend_label,
			"body": summary_text,
			"url": endpoint_url,
			"files": files,
		},
	}


static func parse_files_response(_backend: String, body_text: String) -> Array:
	var parsed: Variant = JSON.parse_string(body_text)
	var out: Array = []
	var source_arr: Array = []
	if parsed is Array:
		source_arr = parsed
	elif parsed is Dictionary:
		var root: Dictionary = parsed
		for key: String in ["files", "items", "data", "paths"]:
			if root.has(key) and root[key] is Array:
				source_arr = root[key]
				break

	for item: Variant in source_arr:
		if item is Dictionary:
			var d: Dictionary = item
			var p: String = String(d.get("path", d.get("name", "")))
			if not p.is_empty():
				out.append(p)
		elif item is String:
			var s: String = str(item).strip_edges()
			if not s.is_empty():
				out.append(s)
		if out.size() >= 64:
			break
	return out


static func parse_file_content_response(body_text: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(body_text)
	if parsed is Dictionary:
		var d: Dictionary = parsed
		return {
			"content": String(d.get("content", d.get("text", d.get("body", "")))),
			"diff": String(d.get("diff", d.get("patch", ""))),
		}
	return {
		"content": body_text,
		"diff": "",
	}


func _collect_local_workspace_files(dir_path: String) -> Array:
	var base: String = "res://scripts"
	if not dir_path.strip_edges().is_empty():
		var clean_dir: String = dir_path.strip_edges()
		if clean_dir.begins_with("res://"):
			base = clean_dir
		else:
			base = "res://%s" % clean_dir.trim_prefix("/")
	var found: Array = []
	_scan_dir_recursive(base, found, 32)
	return found


func _scan_dir_recursive(dir_path: String, out: Array, max_items: int) -> void:
	if out.size() >= max_items:
		return
	var da: DirAccess = DirAccess.open(dir_path)
	if da == null:
		return
	da.list_dir_begin()
	var entry: String = da.get_next()
	while not entry.is_empty():
		if out.size() >= max_items:
			break
		if entry.begins_with("."):
			entry = da.get_next()
			continue
		var full: String = dir_path.path_join(entry)
		if da.current_is_dir():
			_scan_dir_recursive(full, out, max_items)
		elif entry.ends_with(".gd") or entry.ends_with(".gdshader") or entry.ends_with(".json"):
			out.append(full.trim_prefix("res://"))
		entry = da.get_next()
	da.list_dir_end()


func _emit_local_file_content(backend: String, file_path: String) -> void:
	var res_path: String = file_path if file_path.begins_with("res://") else ("res://%s" % file_path.trim_prefix("/"))
	var content: String = ""
	if FileAccess.file_exists(res_path):
		content = FileAccess.get_file_as_string(res_path)
	else:
		content = "// Archivo no encontrado localmente: %s\n// Conecta Live Mode (OpenCode / T3Code / Orca) para leer archivos del host." % file_path
	provider_file_content_received.emit(backend, file_path, content, "")


func _spawn_http_request(timeout_sec: float) -> HTTPRequest:
	var req := HTTPRequest.new()
	req.timeout = timeout_sec
	add_child(req)
	return req


func _build_headers(token: String) -> PackedStringArray:
	var headers := PackedStringArray(["Content-Type: application/json", "Accept: application/json"])
	if not token.is_empty():
		headers.append("Authorization: Bearer %s" % token)
	return headers


static func _normalize_base_url(raw_url: String) -> String:
	var s: String = raw_url.strip_edges().trim_suffix("/")
	if s.is_empty():
		return ""
	for suffix: String in ["/v1/tasks", "/api/delegate", "/session"]:
		if s.ends_with(suffix):
			s = s.substr(0, s.length() - suffix.length())
	return s


static func _is_html_response(headers: PackedStringArray, body: PackedByteArray) -> bool:
	for h: String in headers:
		if h.to_lower().contains("content-type:") and h.to_lower().contains("text/html"):
			return true
	var head: String = body.slice(0, mini(64, body.size())).get_string_from_utf8().strip_edges().to_lower()
	return head.begins_with("<!doctype html") or head.begins_with("<html")
