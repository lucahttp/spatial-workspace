class_name WorkspaceAgentRuntime
extends Node
## Cohesive runtime coordinator owned by Workspace that wires together:
##   - SpatialActionHistory (unified undo/redo across hand, voice & MCP)
##   - SpatialSttClient (3-tier ES/EN STT: On-Device Parakeet / LAN / Cloud)
##   - OpenCodeV2Client (OpenCode v2.6.5 REST + SSE, opencode-go/deepseek-v4.1-flash)
##   - SpatialMcpWsClient + SpatialElementTable + SpatialSafetyGate + SpatialGuideOverlay
##   - On-demand MR surfaces: Spotlight, AgentStudio, Side Chat, Files, Diff, Terminal, real WebView Browser.

const ActionHistoryScript := preload("res://scripts/workspace/spatial_action_history.gd")
const SttClientScript := preload("res://scripts/ai/stt_client.gd")
const OpenCodeV2ClientScript := preload("res://scripts/ai/opencode_v2_client.gd")
const ElementTableScript := preload("res://scripts/ai/spatial_element_table.gd")
const SafetyGateScript := preload("res://scripts/ai/spatial_safety_gate.gd")
const McpWsClientScript := preload("res://scripts/ai/spatial_mcp_ws_client.gd")
const GuideOverlayScript := preload("res://scripts/ui/spatial_guide_overlay.gd")
const SpotlightWindowScript := preload("res://scripts/ui/spotlight_window_3d.gd")
const AgentStudioWindowScript := preload("res://scripts/ui/agent_studio_window.gd")
const FilesWindowScript := preload("res://scripts/ui/spatial_files_window.gd")
const DiffWindowScript := preload("res://scripts/ui/spatial_diff_window.gd")
const TerminalWindowScript := preload("res://scripts/ui/spatial_terminal_window.gd")
const WebPanelScript := preload("res://scripts/ui/spatial_web_panel_3d.gd")
const MapLibreWindowScript := preload("res://scripts/ui/spatial_maplibre_window.gd")
const RuntimeMeshLoaderScript := preload("res://scripts/ui/runtime_mesh_loader.gd")
const SpatialVolume3DScript := preload("res://scripts/ui/spatial_volume_3d.gd")
const AppRegistryScript := preload("res://scripts/workspace/app_registry.gd")

var _ws: Node = null
var _history: RefCounted = null
var _stt: Node = null
var _opencode: Node = null
var _element_table: RefCounted = null
var _safety_gate: RefCounted = null
var _mcp_ws: Node = null
var _guide_overlay: Node3D = null

var _spotlight: Node3D = null
var _agent_studio: Node3D = null
var _side_chat: Node3D = null
var _files_window: Node3D = null
var _diff_window: Node3D = null
var _terminal_window: Node3D = null
var _browser_window: Node3D = null
var _maplibre_window: Node3D = null

var _dictation_target: String = "" # "spotlight" | "agent_studio" | "side_chat" | "terminal" | "transcript"
var _audio_capture: Node = null
var _active_session_id: String = ""
var _mic_muted: bool = false


func setup(workspace: Node) -> void:
	_ws = workspace
	if _history == null:
		_history = ActionHistoryScript.new()
		_history.connect("history_changed", _on_history_changed)

	if _stt == null:
		_stt = SttClientScript.new()
		_stt.name = "SpatialSttClient"
		add_child(_stt)
		_stt.connect("transcription_ready", _on_stt_transcription_ready)
		_stt.connect("transcription_failed", _on_stt_transcription_failed)

	if _opencode == null:
		_opencode = OpenCodeV2ClientScript.new()
		_opencode.name = "OpenCodeV2Client"
		add_child(_opencode)
		_opencode.connect("session_created", _on_opencode_session_created)
		_opencode.connect("fs_find_loaded", _on_opencode_fs_find_loaded)
		_opencode.connect("fs_read_loaded", _on_opencode_fs_read_loaded)

	if _element_table == null:
		_element_table = ElementTableScript.new()
		var reg: Variant = _ws.get("_scene_registry")
		var space_ctrl: Variant = _ws.get("_space")
		if _element_table.has_method("configure"):
			_element_table.call("configure", reg, space_ctrl, _history)

	if _safety_gate == null:
		_safety_gate = SafetyGateScript.new()
		var xr_mgr: Variant = _ws.call("_get_xr_manager") if _ws.has_method("_get_xr_manager") else null
		if xr_mgr != null and xr_mgr.has_method("get_interaction_router"):
			var router: Variant = xr_mgr.call("get_interaction_router")
			if router != null and _safety_gate.has_method("set_interaction_router"):
				_safety_gate.call("set_interaction_router", router)

	if _guide_overlay == null:
		_guide_overlay = GuideOverlayScript.new() as Node3D
		_guide_overlay.name = "SpatialGuideOverlay"
		var spatial_parent: Node = _spatial_parent()
		spatial_parent.add_child(_guide_overlay)

	if _mcp_ws == null:
		_mcp_ws = McpWsClientScript.new()
		_mcp_ws.name = "SpatialMcpWsClient"
		add_child(_mcp_ws)
		_mcp_ws.connect("connection_changed", _on_mcp_connection_changed)
		_mcp_ws.connect("tool_request_received", _on_mcp_tool_request)
		if _mcp_ws.has_method("set_table_provider"):
			_mcp_ws.call("set_table_provider", Callable(self, "build_element_table_snapshot"))

	apply_settings_from_manager()
	bind_hand_menus.call_deferred()
	bind_transcript_and_audio.call_deferred()


func apply_settings_from_manager() -> void:
	if _ws == null or not _ws.has_method("get_settings_manager"):
		return
	var mgr: Variant = _ws.call("get_settings_manager")
	if mgr == null or not mgr.has_method("get_all_settings"):
		return
	var settings: Dictionary = mgr.call("get_all_settings")
	if _stt != null and _stt.has_method("configure"):
		_stt.call("configure", {
			"mode": String(settings.get("stt_provider_mode", "auto")),
			"lan_url": String(settings.get("stt_lan_url", "http://127.0.0.1:8178")),
			"model": String(settings.get("stt_model", "large-v3-turbo")),
		})
	if _opencode != null and _opencode.has_method("configure"):
		var model_spec: String = String(settings.get("opencode_model", "opencode-go/deepseek-v4.1-flash"))
		var provider_id: String = "opencode-go"
		var model_id: String = model_spec
		var slash: int = model_spec.find("/")
		if slash > 0:
			provider_id = model_spec.substr(0, slash)
			model_id = model_spec.substr(slash + 1)
		_opencode.call("configure", {
			"base_url": String(settings.get("opencode_url", "http://127.0.0.1:4096")),
			"model_provider_id": provider_id,
			"model_id": model_id,
		})
	if _mcp_ws != null and _mcp_ws.has_method("configure"):
		var ws_url: String = String(settings.get("mcp_bridge_ws_url", "ws://127.0.0.1:4130/ws/godot"))
		var token: String = OS.get_environment("SPATIAL_LAN_TOKEN").strip_edges()
		if DisplayServer.get_name() != "headless":
			_mcp_ws.call("configure", ws_url, token)
	if _safety_gate != null and _safety_gate.has_method("set_mode_name"):
		var mode_name: String = String(settings.get("agent_safety_mode", "drive"))
		_safety_gate.call("set_mode_name", mode_name)
		if _element_table != null and _element_table.has_method("set_agent_mode"):
			_element_table.call("set_agent_mode", mode_name)


func bind_hand_menus() -> void:
	if _ws == null:
		return
	var gmenu: Node3D = _ws.call("_get_right_gauge_menu") as Node3D if _ws.has_method("_get_right_gauge_menu") else null
	if gmenu != null:
		if gmenu.has_method("bind_action_history"):
			gmenu.call("bind_action_history", _history)
		if gmenu.has_signal("undo_requested") and not gmenu.is_connected("undo_requested", _on_right_hand_undo):
			gmenu.connect("undo_requested", _on_right_hand_undo)
		if gmenu.has_signal("redo_requested") and not gmenu.is_connected("redo_requested", _on_right_hand_redo):
			gmenu.connect("redo_requested", _on_right_hand_redo)
		if gmenu.has_signal("menu_requested") and not gmenu.is_connected("menu_requested", _on_right_hand_menu):
			gmenu.connect("menu_requested", _on_right_hand_menu)
		if gmenu.has_signal("spotlight_requested") and not gmenu.is_connected("spotlight_requested", _on_right_hand_spotlight):
			gmenu.connect("spotlight_requested", _on_right_hand_spotlight)
	sync_left_palm_menu_state()


func bind_transcript_and_audio() -> void:
	if _ws == null:
		return
	var transcript_node: Variant = _ws.get("_transcript")
	if not (transcript_node is Node3D) or not is_instance_valid(transcript_node):
		return
	var vp := (transcript_node as Node3D).get_node_or_null("PanelViewport") as SubViewport
	if vp == null:
		return
	var host := vp.get_node_or_null("Content")
	if host == null:
		return
	for child in host.get_children():
		if child.has_method("set_stt_client") and _stt != null:
			child.call("set_stt_client", _stt)
		if child.has_signal("mic_toggled") and not child.is_connected("mic_toggled", _on_transcript_mic_toggled):
			child.connect("mic_toggled", _on_transcript_mic_toggled)
		if child.has_method("get_audio_capture"):
			var cap: Variant = child.call("get_audio_capture")
			if cap is Node and is_instance_valid(cap):
				_audio_capture = cap as Node
				if _audio_capture.has_signal("dictation_wav_ready") and not _audio_capture.is_connected("dictation_wav_ready", _on_dictation_wav_ready):
					_audio_capture.connect("dictation_wav_ready", _on_dictation_wav_ready)
				if _audio_capture.has_signal("dictation_cancelled") and not _audio_capture.is_connected("dictation_cancelled", _on_dictation_cancelled):
					_audio_capture.connect("dictation_cancelled", _on_dictation_cancelled)


func get_action_history() -> RefCounted:
	return _history


func get_stt_client() -> Node:
	return _stt


func get_opencode_client() -> Node:
	return _opencode


func get_mcp_ws_client() -> Node:
	return _mcp_ws


func get_element_table() -> RefCounted:
	return _element_table


func get_safety_gate() -> RefCounted:
	return _safety_gate


func get_guide_overlay() -> Node3D:
	return _guide_overlay


func get_managed_windows() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for w in [_spotlight, _agent_studio, _side_chat, _files_window, _diff_window, _terminal_window, _browser_window, _maplibre_window]:
		if w != null and is_instance_valid(w):
			out.append(w)
	return out


func hide_all_managed_windows() -> void:
	for w in get_managed_windows():
		w.visible = false
	sync_left_palm_menu_state()


func record_action(actor: String, label: String, undo_cb: Callable, redo_cb: Callable = Callable(), meta: Dictionary = {}) -> int:
	if _history == null:
		return -1
	var entry_id: int = int(_history.call("record_action", actor, label, undo_cb, redo_cb, meta))
	_mark_scene_dirty()
	return entry_id


func record_visibility_toggle(node: Node3D, was_visible: bool, now_visible: bool, actor: String, label: String) -> void:
	if node == null or not is_instance_valid(node) or was_visible == now_visible:
		return
	var node_ref: WeakRef = weakref(node)
	var undo_cb := func() -> void:
		var n: Variant = node_ref.get_ref()
		if n is Node3D and is_instance_valid(n):
			(n as Node3D).visible = was_visible
	var redo_cb := func() -> void:
		var n: Variant = node_ref.get_ref()
		if n is Node3D and is_instance_valid(n):
			(n as Node3D).visible = now_visible
	record_action(actor, label, undo_cb, redo_cb)


func record_transform_change(node: Node3D, prev_xf: Transform3D, prev_scale: Vector3, actor: String, label: String) -> void:
	if node == null or not is_instance_valid(node):
		return
	var next_xf: Transform3D = node.global_transform
	var next_scale: Vector3 = node.scale
	if prev_xf.origin.distance_to(next_xf.origin) < 0.005 and prev_scale.distance_to(next_scale) < 0.005:
		return
	var node_ref: WeakRef = weakref(node)
	var undo_cb := func() -> void:
		var n: Variant = node_ref.get_ref()
		if n is Node3D and is_instance_valid(n):
			(n as Node3D).global_transform = prev_xf
			(n as Node3D).scale = prev_scale
	var redo_cb := func() -> void:
		var n: Variant = node_ref.get_ref()
		if n is Node3D and is_instance_valid(n):
			(n as Node3D).global_transform = next_xf
			(n as Node3D).scale = next_scale
	record_action(actor, label, undo_cb, redo_cb)


func undo() -> Dictionary:
	if _history != null and int(_history.call("get_undo_depth")) > 0:
		var res: Dictionary = _history.call("undo")
		_mark_scene_dirty()
		return res
	return {"ok": false, "reason": "empty_history"}


func redo() -> Dictionary:
	if _history != null and int(_history.call("get_redo_depth")) > 0:
		var res: Dictionary = _history.call("redo")
		_mark_scene_dirty()
		return res
	return {"ok": false, "reason": "empty_history"}


# --- Mic mute (without closing live session or opening Transcript) ---------

func is_mic_muted() -> bool:
	return _mic_muted


func set_mic_muted(muted: bool) -> void:
	_mic_muted = muted
	var transcript_ctrl := _find_transcript_panel_2d()
	if transcript_ctrl != null and transcript_ctrl.has_method("set_mic_muted"):
		if bool(transcript_ctrl.call("is_mic_muted")) != muted:
			transcript_ctrl.call("set_mic_muted", muted)
	elif _audio_capture != null and _audio_capture.has_method("set_active"):
		_audio_capture.call("set_active", not muted)
	var orb: Variant = _ws.get("_orb") if _ws != null else null
	if orb != null and is_instance_valid(orb) and orb.has_method("set_mic_muted"):
		orb.call("set_mic_muted", muted)
	sync_left_palm_menu_state()
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Micrófono IA silenciado" if muted else "Micrófono IA activo")


func toggle_mic_mute() -> bool:
	set_mic_muted(not _mic_muted)
	return _mic_muted


func _on_transcript_mic_toggled(active: bool) -> void:
	_mic_muted = not active
	var orb: Variant = _ws.get("_orb") if _ws != null else null
	if orb != null and is_instance_valid(orb) and orb.has_method("set_mic_muted"):
		orb.call("set_mic_muted", _mic_muted)
	sync_left_palm_menu_state()


func sync_left_palm_menu_state() -> void:
	if _ws == null or not _ws.has_method("_find_xr_origin"):
		return
	var origin: Variant = _ws.call("_find_xr_origin")
	if not (origin is Node):
		return
	var menu: Node = (origin as Node).get_node_or_null("HandPalmMenu3D")
	var launcher: Variant = _ws.get("_launcher")
	var launcher_open: bool = launcher is Node3D and is_instance_valid(launcher) and (launcher as Node3D).visible
	var spotlight_open: bool = _spotlight != null and is_instance_valid(_spotlight) and _spotlight.visible
	if menu != null:
		if menu.has_method("set_launcher_open"):
			menu.call("set_launcher_open", launcher_open)
		if menu.has_method("set_spotlight_open"):
			menu.call("set_spotlight_open", spotlight_open)
		if menu.has_method("set_mic_muted"):
			menu.call("set_mic_muted", _mic_muted)
	var gmenu: Node3D = _ws.call("_get_right_gauge_menu") as Node3D if _ws.has_method("_get_right_gauge_menu") else null
	if gmenu != null:
		if gmenu.has_method("set_launcher_open"):
			gmenu.call("set_launcher_open", launcher_open)
		if gmenu.has_method("set_spotlight_open"):
			gmenu.call("set_spotlight_open", spotlight_open)


# --- App / Surface launchers ------------------------------------------------

func handle_open_app(app_id: String, params: Dictionary = {}, actor: String = "hand") -> bool:
	match app_id:
		"spotlight":
			toggle_spotlight(String(params.get("query", "")))
			return true
		"agent_studio":
			open_agent_studio(String(params.get("prompt", "")), actor)
			return true
		"side_chat":
			open_side_chat(String(params.get("context_title", "")), String(params.get("prompt", "")), actor)
			return true
		"files":
			open_files_window(String(params.get("directory", "")), actor)
			return true
		"diff":
			open_diff_window(String(params.get("session_id", "")), actor)
			return true
		"terminal":
			open_terminal_window(String(params.get("command", "")), actor)
			return true
		"web", "browser":
			var url: String = String(params.get("url", "https://docs.godotengine.org"))
			var html: String = String(params.get("html", ""))
			var title: String = String(params.get("title", "Browser"))
			open_real_browser(url, title, html, actor)
			return true
		"map":
			open_maplibre_map(
				String(params.get("query", "")),
				float(params.get("latitude", -34.6037)),
				float(params.get("longitude", -58.3816)),
				actor
			)
			return true
	return false


func is_managed_app_open(app_id: String) -> bool:
	match app_id:
		"spotlight":
			return _spotlight != null and is_instance_valid(_spotlight) and _spotlight.visible
		"agent_studio":
			return _agent_studio != null and is_instance_valid(_agent_studio) and _agent_studio.visible
		"side_chat":
			return _side_chat != null and is_instance_valid(_side_chat) and _side_chat.visible
		"files":
			return _files_window != null and is_instance_valid(_files_window) and _files_window.visible
		"diff":
			return _diff_window != null and is_instance_valid(_diff_window) and _diff_window.visible
		"terminal":
			return _terminal_window != null and is_instance_valid(_terminal_window) and _terminal_window.visible
		"web", "browser":
			return _browser_window != null and is_instance_valid(_browser_window) and _browser_window.visible
		"map":
			return _maplibre_window != null and is_instance_valid(_maplibre_window) and _maplibre_window.visible
	return false


func toggle_spotlight(initial_query: String = "") -> Node3D:
	var created_now: bool = false
	if _spotlight == null or not is_instance_valid(_spotlight):
		created_now = true
		_spotlight = SpotlightWindowScript.new() as Node3D
		_spotlight.name = "SpatialSpotlightWindow3D"
		_spotlight.visible = false
		_spatial_parent().add_child(_spotlight)
		_spotlight.connect("action_triggered", _on_spotlight_action)
		_spotlight.connect("dictation_requested", func() -> void: start_dictation_for("spotlight"))
		_spotlight.connect("remote_search_requested", _on_spotlight_remote_search)
		_spotlight.connect("close_requested", func() -> void:
			_spotlight.visible = false
			sync_left_palm_menu_state()
		)
		_register_managed_window("spotlight", _spotlight, "Spotlight")
	if (not created_now) and _spotlight.visible and initial_query.is_empty():
		_spotlight.call("close_spotlight")
	else:
		_refresh_spotlight_sources()
		_place_in_front(_spotlight, false, 0.08, 1.05)
		_spotlight.call("open_spotlight", initial_query)
	sync_left_palm_menu_state()
	return _spotlight


func open_maplibre_map(query: String = "", lat: float = -34.6037, lon: float = -58.3816, actor: String = "hand") -> Node3D:
	var was_vis: bool = _maplibre_window != null and is_instance_valid(_maplibre_window) and _maplibre_window.visible
	if _maplibre_window == null or not is_instance_valid(_maplibre_window):
		_maplibre_window = MapLibreWindowScript.new() as Node3D
		_maplibre_window.name = "SpatialMapLibreWindow"
		_spatial_parent().add_child(_maplibre_window)
		if _maplibre_window.has_signal("close_requested"):
			_maplibre_window.connect("close_requested", func() -> void:
				var prev_v: bool = _maplibre_window.visible
				_maplibre_window.visible = false
				record_visibility_toggle(_maplibre_window, prev_v, false, "hand", "Cerrar Mapa 3D")
			)
		if _maplibre_window.has_signal("diorama_requested"):
			_maplibre_window.connect("diorama_requested", func(d_lat: float, d_lon: float, d_place: String) -> void:
				if _ws != null and _ws.has_method("show_spatial_map"):
					_ws.call("show_spatial_map", "", {"latitude": d_lat, "longitude": d_lon, "title": "Relieve: %s" % d_place})
			)
		_register_managed_window("map", _maplibre_window, "Mapa 3D (MapLibre)")
	_maplibre_window.visible = true
	_place_in_front(_maplibre_window, false, 0.06, 1.26)
	if not query.strip_edges().is_empty() and _maplibre_window.has_method("search_place"):
		_maplibre_window.call("search_place", query.strip_edges())
	elif (absf(lat - (-34.6037)) > 0.001 or absf(lon - (-58.3816)) > 0.001) and _maplibre_window.has_method("fly_to"):
		_maplibre_window.call("fly_to", lat, lon, 15.0, 55.0)
	record_visibility_toggle(_maplibre_window, was_vis, true, actor, "Abrir Mapa 3D")
	return _maplibre_window


func open_agent_studio(initial_prompt: String = "", actor: String = "hand") -> Node3D:
	var was_vis: bool = _agent_studio != null and is_instance_valid(_agent_studio) and _agent_studio.visible
	if _agent_studio == null or not is_instance_valid(_agent_studio):
		_agent_studio = AgentStudioWindowScript.new() as Node3D
		_agent_studio.name = "SpatialAgentStudioWindow"
		_spatial_parent().add_child(_agent_studio)
		_agent_studio.call("bind_opencode_client", _opencode)
		_agent_studio.connect("surface_requested", _on_agent_surface_requested)
		_agent_studio.connect("dictation_requested", func() -> void: start_dictation_for("agent_studio"))
		_agent_studio.connect("close_requested", func() -> void:
			var prev_v: bool = _agent_studio.visible
			_agent_studio.visible = false
			record_visibility_toggle(_agent_studio, prev_v, false, "hand", "Cerrar Agente IA")
		)
		_agent_studio.connect("safety_mode_changed", _on_agent_safety_mode_changed)
		_register_managed_window("agent_studio", _agent_studio, "Agente IA (OpenCode)")
	_agent_studio.visible = true
	_place_in_front(_agent_studio, false, 0.06, 1.24)
	if _mcp_ws != null and _agent_studio.has_method("set_mcp_connected"):
		_agent_studio.call("set_mcp_connected", bool(_mcp_ws.call("is_bridge_connected")))
	if _safety_gate != null and _agent_studio.has_method("set_safety_mode"):
		_agent_studio.call("set_safety_mode", String(_safety_gate.call("get_mode_name")))
	if not initial_prompt.strip_edges().is_empty() and _agent_studio.has_method("submit_prompt_text"):
		_agent_studio.call("submit_prompt_text", initial_prompt.strip_edges())
	record_visibility_toggle(_agent_studio, was_vis, true, actor, "Abrir Agente IA")
	return _agent_studio


func open_side_chat(context_title: String = "", initial_prompt: String = "", actor: String = "hand") -> Node3D:
	var was_vis: bool = _side_chat != null and is_instance_valid(_side_chat) and _side_chat.visible
	if _side_chat == null or not is_instance_valid(_side_chat):
		_side_chat = AgentStudioWindowScript.new() as Node3D
		_side_chat.name = "SpatialSideChatWindow"
		_spatial_parent().add_child(_side_chat)
		_side_chat.call("configure_compact_side_chat", context_title)
		_side_chat.call("bind_opencode_client", _opencode)
		_side_chat.connect("dictation_requested", func() -> void: start_dictation_for("side_chat"))
		_side_chat.connect("close_requested", func() -> void:
			var prev_v: bool = _side_chat.visible
			_side_chat.visible = false
			record_visibility_toggle(_side_chat, prev_v, false, "hand", "Cerrar Side Chat")
		)
		_register_managed_window("side_chat", _side_chat, "Side Chat")
	elif not context_title.is_empty() and _side_chat.has_method("configure_compact_side_chat"):
		_side_chat.call("configure_compact_side_chat", context_title)
	_side_chat.visible = true
	_place_in_front(_side_chat, false, 0.04, 1.18, 0.42)
	if not initial_prompt.strip_edges().is_empty() and _side_chat.has_method("submit_prompt_text"):
		_side_chat.call("submit_prompt_text", initial_prompt.strip_edges())
	record_visibility_toggle(_side_chat, was_vis, true, actor, "Abrir Side Chat")
	return _side_chat


func open_files_window(directory: String = "", actor: String = "hand") -> Node3D:
	var was_vis: bool = _files_window != null and is_instance_valid(_files_window) and _files_window.visible
	if _files_window == null or not is_instance_valid(_files_window):
		_files_window = FilesWindowScript.new() as Node3D
		_files_window.name = "SpatialFilesWindow"
		_spatial_parent().add_child(_files_window)
		_files_window.call("bind_opencode_client", _opencode)
		_files_window.connect("file_selected", _on_files_window_file_selected)
		_files_window.connect("close_requested", func() -> void:
			var prev_v: bool = _files_window.visible
			_files_window.visible = false
			record_visibility_toggle(_files_window, prev_v, false, "hand", "Cerrar Archivos")
		)
		_register_managed_window("files", _files_window, "Archivos")
	_files_window.visible = true
	_place_in_front(_files_window, false, 0.06, 1.24, -0.32)
	if not directory.is_empty():
		_files_window.call("navigate_to", directory)
	else:
		_files_window.call("refresh")
	record_visibility_toggle(_files_window, was_vis, true, actor, "Abrir Archivos")
	return _files_window


func open_diff_window(session_id: String = "", actor: String = "hand") -> Node3D:
	var was_vis: bool = _diff_window != null and is_instance_valid(_diff_window) and _diff_window.visible
	if _diff_window == null or not is_instance_valid(_diff_window):
		_diff_window = DiffWindowScript.new() as Node3D
		_diff_window.name = "SpatialDiffWindow"
		_spatial_parent().add_child(_diff_window)
		_diff_window.call("bind_opencode_client", _opencode)
		_diff_window.connect("close_requested", func() -> void:
			var prev_v: bool = _diff_window.visible
			_diff_window.visible = false
			record_visibility_toggle(_diff_window, prev_v, false, "hand", "Cerrar Diff")
		)
		_register_managed_window("diff", _diff_window, "Diff")
	var sid: String = session_id if not session_id.is_empty() else _active_session_id
	if not sid.is_empty():
		_diff_window.call("set_session", sid)
	_diff_window.visible = true
	_place_in_front(_diff_window, false, 0.06, 1.24, 0.34)
	_diff_window.call("refresh")
	record_visibility_toggle(_diff_window, was_vis, true, actor, "Abrir Diff")
	return _diff_window


func open_terminal_window(command: String = "", actor: String = "hand") -> Node3D:
	var was_vis: bool = _terminal_window != null and is_instance_valid(_terminal_window) and _terminal_window.visible
	if _terminal_window == null or not is_instance_valid(_terminal_window):
		_terminal_window = TerminalWindowScript.new() as Node3D
		_terminal_window.name = "SpatialTerminalWindow"
		_spatial_parent().add_child(_terminal_window)
		_terminal_window.call("bind_opencode_client", _opencode)
		_terminal_window.connect("dictation_requested", func() -> void: start_dictation_for("terminal"))
		_terminal_window.connect("close_requested", func() -> void:
			var prev_v: bool = _terminal_window.visible
			_terminal_window.visible = false
			record_visibility_toggle(_terminal_window, prev_v, false, "hand", "Cerrar Terminal")
		)
		_register_managed_window("terminal", _terminal_window, "Terminal")
	if not _active_session_id.is_empty():
		_terminal_window.call("set_session", _active_session_id)
	_terminal_window.visible = true
	_place_in_front(_terminal_window, false, -0.02, 1.22)
	if not command.strip_edges().is_empty():
		_terminal_window.call("submit_command", command.strip_edges())
	record_visibility_toggle(_terminal_window, was_vis, true, actor, "Abrir Terminal")
	return _terminal_window


func open_real_browser(url: String, title: String = "Browser", html: String = "", actor: String = "hand") -> Node3D:
	var was_vis: bool = _browser_window != null and is_instance_valid(_browser_window) and _browser_window.visible
	if _browser_window == null or not is_instance_valid(_browser_window):
		_browser_window = WebPanelScript.new() as Node3D
		_browser_window.name = "SpatialBrowserWebView3D"
		_spatial_parent().add_child(_browser_window)
		if _browser_window.has_signal("close_requested"):
			_browser_window.connect("close_requested", func() -> void:
				var prev_v: bool = _browser_window.visible
				_browser_window.visible = false
				record_visibility_toggle(_browser_window, prev_v, false, "hand", "Cerrar Browser")
			)
		_register_managed_window("browser", _browser_window, title)
	_browser_window.visible = true
	_place_in_front(_browser_window, false, 0.06, 1.28)
	if not html.strip_edges().is_empty() and _browser_window.has_method("load_html"):
		_browser_window.call("load_html", html, url if not url.is_empty() else "https://localhost/", title)
	elif not url.strip_edges().is_empty() and _browser_window.has_method("load_url"):
		_browser_window.call("load_url", url, title)
	record_visibility_toggle(_browser_window, was_vis, true, actor, "Abrir Browser (%s)" % title)
	return _browser_window


func interrupt_active_agent() -> void:
	if _opencode != null and not _active_session_id.is_empty() and _opencode.has_method("interrupt_session"):
		_opencode.call("interrupt_session", _active_session_id)


# --- Dictation / STT wiring -------------------------------------------------

func start_dictation_for(target: String) -> void:
	if _mic_muted:
		set_mic_muted(false)
	if _audio_capture == null:
		bind_transcript_and_audio()
	if _audio_capture == null or not _audio_capture.has_method("start_dictation"):
		if _ws != null and _ws.has_method("_status"):
			_ws.call("_status", "STT: micrófono no inicializado")
		return
	if bool(_audio_capture.call("is_dictating")):
		_audio_capture.call("stop_dictation", true)
		_set_target_dictating(_dictation_target, false)
		return
	_dictation_target = target
	_audio_capture.call("start_dictation", true, 0.9, 45.0)
	_set_target_dictating(target, true)
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Dictando (ES/EN)...")


func _on_dictation_wav_ready(wav_bytes: PackedByteArray, _duration_sec: float) -> void:
	_set_target_dictating(_dictation_target, false)
	if _stt != null and _stt.has_method("transcribe_wav"):
		_stt.call("transcribe_wav", wav_bytes, _dictation_target)
		if _ws != null and _ws.has_method("_status"):
			_ws.call("_status", "Transcribiendo (ES/EN)...")


func _on_dictation_cancelled(reason: String) -> void:
	_set_target_dictating(_dictation_target, false)
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Dictado cancelado (%s)" % reason)


func _on_stt_transcription_ready(text: String, tier: String, latency_ms: int) -> void:
	var cleaned: String = text.strip_edges()
	if cleaned.is_empty():
		return
	match _dictation_target:
		"spotlight":
			if _spotlight != null and is_instance_valid(_spotlight):
				_spotlight.call("set_query_text", cleaned, true)
		"agent_studio":
			if _agent_studio != null and is_instance_valid(_agent_studio):
				_agent_studio.call("append_dictated_text", cleaned, false)
		"side_chat":
			if _side_chat != null and is_instance_valid(_side_chat):
				_side_chat.call("append_dictated_text", cleaned, false)
		"terminal":
			if _terminal_window != null and is_instance_valid(_terminal_window):
				_terminal_window.call("append_dictated_text", cleaned, false)
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "STT (%s · %d ms): %s" % [tier, latency_ms, cleaned.substr(0, 48)])


func _on_stt_transcription_failed(reason: String) -> void:
	_set_target_dictating(_dictation_target, false)
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "Error STT: %s" % reason)


func _set_target_dictating(target: String, active: bool) -> void:
	match target:
		"spotlight":
			if _spotlight != null and is_instance_valid(_spotlight):
				_spotlight.call("set_dictating", active)
		"agent_studio":
			if _agent_studio != null and is_instance_valid(_agent_studio):
				_agent_studio.call("set_dictating", active)
		"side_chat":
			if _side_chat != null and is_instance_valid(_side_chat):
				_side_chat.call("set_dictating", active)
		"terminal":
			if _terminal_window != null and is_instance_valid(_terminal_window):
				_terminal_window.call("set_dictating", active)


# --- Spotlight & AgentStudio signal handlers --------------------------------

func _refresh_spotlight_sources() -> void:
	if _spotlight == null or not is_instance_valid(_spotlight):
		return
	var catalog: Array[Dictionary] = []
	for app_v in AppRegistryScript.APPS:
		if app_v is Dictionary:
			var app: Dictionary = app_v as Dictionary
			catalog.append({
				"id": String(app.get("id", "")),
				"title": String(app.get("title", "")),
				"subtitle": String(app.get("category", "")),
				"group": "surfaces" if String(app.get("id", "")) in ["web", "files", "diff", "terminal", "side_chat", "agents", "agent_studio"] else "apps",
			})
	_spotlight.call("set_catalog_items", catalog)

	var open_list: Array[Dictionary] = []
	var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
	if reg != null and reg.has_method("get_all_objects"):
		var objs: Variant = reg.call("get_all_objects")
		if objs is Dictionary:
			for oid_v in (objs as Dictionary).keys():
				var rec: Variant = (objs as Dictionary)[oid_v]
				if rec is Dictionary:
					var n: Variant = (rec as Dictionary).get("node", null)
					if n is Node3D and is_instance_valid(n as Node3D) and (n as Node3D).visible:
						open_list.append({
							"id": String(oid_v),
							"title": String((rec as Dictionary).get("title", oid_v)),
							"subtitle": String((rec as Dictionary).get("kind", "window")),
						})
	_spotlight.call("set_open_windows", open_list)


func _on_spotlight_remote_search(query: String) -> void:
	if _opencode != null and _opencode.has_method("find_files") and query.strip_edges().length() >= 2:
		_opencode.call("find_files", query.strip_edges())


func _on_opencode_fs_find_loaded(_query: String, paths: Array) -> void:
	if _spotlight != null and is_instance_valid(_spotlight):
		_spotlight.call("set_remote_files", paths)


func _on_opencode_fs_read_loaded(path: String, content: String) -> void:
	if _ws != null and _ws.has_method("preview_file_buffer"):
		_ws.call("preview_file_buffer", path.get_file(), content, {"title": path.get_file(), "subtitle": path})
	elif _ws != null:
		var ql: Variant = _ws.get("_quick_look")
		if ql != null and ql.has_method("preview_buffer"):
			ql.call("preview_buffer", path.get_file(), content, {"title": path.get_file(), "subtitle": path})


func _on_files_window_file_selected(path: String) -> void:
	if path.is_empty():
		return
	if FileAccess.file_exists(path) and _ws != null and _ws.has_method("preview_any_file"):
		_ws.call("preview_any_file", path, {"title": path.get_file()})
		return
	if _opencode != null and _opencode.has_method("read_file"):
		_opencode.call("read_file", path)


func _on_spotlight_action(action_kind: String, payload: Dictionary) -> void:
	if _spotlight != null and is_instance_valid(_spotlight):
		_spotlight.call("close_spotlight")
	match action_kind:
		"open_app", "open_surface":
			var app_id: String = String(payload.get("id", payload.get("surface_id", "")))
			if _ws != null and _ws.has_method("open_app"):
				_ws.call("open_app", app_id)
		"focus_window":
			var oid: String = String(payload.get("id", ""))
			var reg: Variant = _ws.get("_scene_registry") if _ws != null else null
			if reg != null and reg.has_method("get_object"):
				var rec: Variant = reg.call("get_object", oid)
				if rec is Dictionary and (rec as Dictionary).get("node") is Node3D:
					var target_node: Node3D = (rec as Dictionary)["node"] as Node3D
					target_node.visible = true
					_place_in_front(target_node, false, 0.06, 1.22)
		"open_file":
			_on_files_window_file_selected(String(payload.get("path", "")))
		"open_url":
			open_real_browser(String(payload.get("url", "")), "Browser", "", "hand")
		"ask_agent":
			open_agent_studio(String(payload.get("prompt", "")), "hand")
		"quick_action":
			var qid: String = String(payload.get("id", ""))
			match qid:
				"recenter":
					if _ws.has_method("recenter"):
						_ws.call("recenter")
				"show_desktop":
					if _ws.has_method("show_desktop"):
						_ws.call("show_desktop")
				"scan_room":
					if _ws.has_method("start_quick_room_scan"):
						_ws.call("start_quick_room_scan")
				"toggle_space_mode":
					var sp: Variant = _ws.get("_space")
					if sp != null and sp.has_method("toggle_mode"):
						sp.call("toggle_mode")
				"undo":
					_on_right_hand_undo()
				"redo":
					_on_right_hand_redo()
				"new_thread":
					open_agent_studio("", "hand")
					if _opencode != null and _opencode.has_method("create_session"):
						_opencode.call("create_session", "Sesión XR")
				"toggle_mic_mute":
					toggle_mic_mute()
	sync_left_palm_menu_state()


func _on_agent_surface_requested(surface_id: String, params: Dictionary) -> void:
	match surface_id:
		"browser", "web":
			open_real_browser(String(params.get("url", "https://docs.godotengine.org")), "Browser", "", "hand")
		"terminal":
			open_terminal_window(String(params.get("command", "")), "hand")
		"files":
			open_files_window(String(params.get("directory", "")), "hand")
		"diff":
			open_diff_window(String(params.get("session_id", _active_session_id)), "hand")
		"openscad", "3d_openscad":
			if _ws != null and _ws.has_method("compile_openscad_part"):
				_ws.call("compile_openscad_part", "difference() { cube([40,40,12], center=true); cylinder(h=16, r=10, center=true, $fn=48); }", {"title": "Modelo OpenSCAD"})
		"side_chat":
			open_side_chat("Side Chat", "", "hand")
		"subagents":
			if _ws != null and _ws.has_method("open_app"):
				_ws.call("open_app", "agents")
		"device":
			if _ws != null and _ws.has_method("open_app"):
				_ws.call("open_app", "sensors")
		"linked", "linked_items":
			if _ws != null and _ws.has_method("open_app"):
				_ws.call("open_app", "ideas")
		"pr", "pull_request":
			open_real_browser("https://github.com/pulls", "Pull Requests", "", "hand")


func _on_agent_safety_mode_changed(mode_name: String) -> void:
	if _safety_gate != null and _safety_gate.has_method("set_mode_name"):
		_safety_gate.call("set_mode_name", mode_name)
	if _element_table != null and _element_table.has_method("set_agent_mode"):
		_element_table.call("set_agent_mode", mode_name)
	_mark_scene_dirty()


func _on_opencode_session_created(session: Dictionary) -> void:
	var sid: String = String(session.get("id", ""))
	if not sid.is_empty():
		_active_session_id = sid


func _on_history_changed(_u: int, _r: int, _entries: Array) -> void:
	_mark_scene_dirty()


func _on_right_hand_undo() -> void:
	if _ws != null and _ws.has_method("undo_spatial_action"):
		var res: Dictionary = _ws.call("undo_spatial_action")
		if _ws.has_method("_status"):
			_ws.call("_status", "Deshecho: %s" % String(res.get("label", "acción")) if bool(res.get("ok", false)) else "Nada para deshacer")


func _on_right_hand_redo() -> void:
	if _ws != null and _ws.has_method("redo_spatial_action"):
		var res: Dictionary = _ws.call("redo_spatial_action")
		if _ws.has_method("_status"):
			_ws.call("_status", "Rehecho: %s" % String(res.get("label", "acción")) if bool(res.get("ok", false)) else "Nada para rehacer")


func _on_right_hand_menu() -> void:
	if _ws != null and _ws.has_method("toggle_launcher"):
		_ws.call("toggle_launcher")


func _on_right_hand_spotlight() -> void:
	toggle_spotlight()


# --- MCP WebSocket Bridge + Freefall Grounding / SafetyGate -----------------

func build_element_table_snapshot(include_hidden: bool = true) -> Dictionary:
	if _element_table == null:
		return {}
	if _ws != null and _ws.has_method("_find_xr_camera"):
		var cam: Variant = _ws.call("_find_xr_camera")
		if cam is Camera3D:
			_element_table.call("set_camera", cam)
	return _element_table.call("build_snapshot", include_hidden)


func _on_mcp_connection_changed(connected: bool, status_text: String) -> void:
	if _agent_studio != null and is_instance_valid(_agent_studio) and _agent_studio.has_method("set_mcp_connected"):
		_agent_studio.call("set_mcp_connected", connected)
	if _ws != null and _ws.has_method("_status"):
		_ws.call("_status", "MCP Bridge: %s" % status_text)


func _on_mcp_tool_request(call_id: String, tool_name: String, args: Dictionary) -> void:
	var result: Dictionary = execute_mcp_tool(tool_name, args)
	if _mcp_ws != null and _mcp_ws.has_method("send_tool_result"):
		_mcp_ws.call("send_tool_result", call_id, bool(result.get("ok", false)), result)


func execute_mcp_tool(tool_name: String, args: Dictionary = {}) -> Dictionary:
	if _safety_gate != null:
		var verdict: Dictionary = _safety_gate.call("assess", tool_name, args, {"has_undo": _history != null})
		var v_str: String = String(verdict.get("verdict", "allow"))
		if v_str != "allow":
			return {
				"ok": false,
				"error": v_str,
				"reason": String(verdict.get("reason", "blocked_by_safety_gate")),
				"risk": float(verdict.get("risk", 0.5)),
			}

	match tool_name:
		"spatial_observe":
			var inc_hidden: bool = bool(args.get("include_hidden", true))
			return {"ok": true, "table": build_element_table_snapshot(inc_hidden)}

		"spatial_inspect":
			var target: String = String(args.get("target", ""))
			var resolved: Dictionary = _element_table.call("resolve_target", target)
			if not bool(resolved.get("ok", false)):
				return resolved
			var el: Dictionary = resolved.get("element", {})
			return {
				"ok": true,
				"element": el,
				"detail": ElementTableScript.wrap_untrusted(JSON.stringify(el), "spatial_inspect"),
			}

		"spatial_set_mode":
			var amode: String = String(args.get("agent_mode", ""))
			var smode: String = String(args.get("space_mode", ""))
			if not amode.is_empty():
				_on_agent_safety_mode_changed(amode)
				if _agent_studio != null and is_instance_valid(_agent_studio):
					_agent_studio.call("set_safety_mode", amode)
			if not smode.is_empty() and _ws != null:
				var sp: Variant = _ws.get("_space")
				if sp != null and sp.has_method("set_mode"):
					sp.call("set_mode", smode)
			return {"ok": true, "agent_mode": _safety_gate.call("get_mode_name") if _safety_gate != null else "drive"}

		"spatial_guide":
			var g_target: String = String(args.get("target", ""))
			var prim: String = String(args.get("primitive", "arrow"))
			var lbl: String = String(args.get("label", ""))
			var dur: float = float(args.get("duration_sec", 5.0))
			var res_g: Dictionary = _element_table.call("resolve_target", g_target)
			var node_g: Variant = _element_table.call("get_node_for_id", String(res_g.get("id", ""))) if bool(res_g.get("ok", false)) else null
			if node_g is Node3D and is_instance_valid(node_g):
				_guide_overlay.call("show_guide_for_node", node_g, prim, lbl, dur)
				return {"ok": true, "target": String(res_g.get("id", "")), "primitive": prim}
			return {"ok": false, "error": "target_not_found"}

		"spatial_undo":
			return _ws.call("undo_spatial_action") if _ws.has_method("undo_spatial_action") else undo()

		"spatial_redo":
			return _ws.call("redo_spatial_action") if _ws.has_method("redo_spatial_action") else redo()

		"spatial_history":
			return {"ok": true, "history": _history.call("get_status") if _history != null else {}}

		"spatial_act":
			var t_spec: String = String(args.get("target", ""))
			var t_id: String = String(args.get("table_id", ""))
			var f_seq: int = int(args.get("frame_seq", -1))
			var action: String = String(args.get("action", ""))
			var params: Dictionary = args.get("params", {}) if args.get("params") is Dictionary else {}
			var resolved: Dictionary = _element_table.call("resolve_target", t_spec, t_id, f_seq)
			if not bool(resolved.get("ok", false)):
				resolved["fresh_table"] = build_element_table_snapshot(true)
				return resolved
			var obj_id: String = String(resolved.get("id", ""))
			var node_v: Variant = _element_table.call("get_node_for_id", obj_id)
			if not (node_v is Node3D) or not is_instance_valid(node_v):
				return {"ok": false, "error": "node_invalid", "id": obj_id}
			return _execute_spatial_act(node_v as Node3D, obj_id, action, params)

		"surface_open_browser":
			var b_url: String = String(args.get("url", "https://docs.godotengine.org"))
			var b_html: String = String(args.get("html", ""))
			var b_title: String = String(args.get("title", "Browser"))
			open_real_browser(b_url, b_title, b_html, "opencode_mcp")
			return {"ok": true, "surface": "browser", "url": b_url, "title": b_title}

		"surface_open_file_preview":
			var p_or_u: String = String(args.get("path_or_url", ""))
			var f_title: String = String(args.get("title", p_or_u.get_file()))
			var f_content: String = String(args.get("content", ""))
			if not f_content.is_empty():
				var ql: Variant = _ws.get("_quick_look")
				if ql != null and ql.has_method("preview_buffer"):
					var rec: Dictionary = ql.call("preview_buffer", f_title, f_content, {"title": f_title, "subtitle": p_or_u})
					record_action("opencode_mcp", "Preview %s" % f_title, Callable(), Callable())
					return {"ok": true, "preview": rec.get("id", ""), "title": f_title}
			elif _ws != null and _ws.has_method("preview_any_file"):
				var rec2: Variant = _ws.call("preview_any_file", p_or_u, {"title": f_title})
				return {"ok": true, "preview": rec2}
			return {"ok": false, "error": "preview_unavailable"}

		"surface_create_3d_openscad":
			var scad_title: String = String(args.get("title", "Modelo OpenSCAD"))
			var stl_b64: String = String(args.get("stl_base64", ""))
			if not stl_b64.is_empty():
				var stl_bytes: PackedByteArray = Marshalls.base64_to_raw(stl_b64)
				if not stl_bytes.is_empty():
					return _spawn_stl_volume(stl_bytes, scad_title, "opencode_mcp")
			var scad_code: String = String(args.get("scad_code", ""))
			if not scad_code.is_empty() and _ws != null and _ws.has_method("compile_openscad_part"):
				var res_c: Variant = _ws.call("compile_openscad_part", scad_code, {"title": scad_title})
				record_action("opencode_mcp", "Crear 3D: %s" % scad_title, Callable(), Callable())
				return {"ok": true, "title": scad_title, "result": res_c}
			return {"ok": false, "error": "missing_scad_or_stl"}

		"surface_open_files":
			open_files_window(String(args.get("directory", "")), "opencode_mcp")
			return {"ok": true, "surface": "files"}

		"surface_open_diff":
			open_diff_window(String(args.get("session_id", _active_session_id)), "opencode_mcp")
			return {"ok": true, "surface": "diff"}

		"surface_open_terminal":
			open_terminal_window(String(args.get("command", "")), "opencode_mcp")
			return {"ok": true, "surface": "terminal"}

		"surface_open_side_chat":
			open_side_chat(String(args.get("context_target", "Side Chat")), String(args.get("prompt", "")), "opencode_mcp")
			return {"ok": true, "surface": "side_chat"}

		"surface_open_subagents":
			if _ws != null and _ws.has_method("open_app"):
				_ws.call("open_app", "agents")
			return {"ok": true, "surface": "subagents"}

		_:
			return {"ok": false, "error": "unknown_tool", "tool": tool_name}


func _execute_spatial_act(node: Node3D, obj_id: String, action: String, params: Dictionary) -> Dictionary:
	var prev_xf: Transform3D = node.global_transform
	var prev_scale: Vector3 = node.scale
	var prev_vis: bool = node.visible
	match action:
		"focus", "bring_to_front":
			node.visible = true
			_place_in_front(node, false, 0.06, 1.22)
			record_transform_change(node, prev_xf, prev_scale, "opencode_mcp", "Enfocar %s" % obj_id)
		"close", "hide", "minimize":
			node.visible = false
			record_visibility_toggle(node, prev_vis, false, "opencode_mcp", "Cerrar %s" % obj_id)
		"show":
			node.visible = true
			record_visibility_toggle(node, prev_vis, true, "opencode_mcp", "Mostrar %s" % obj_id)
		"resize", "scale":
			var factor: float = clampf(float(params.get("scale", 1.15)), 0.4, 2.2)
			node.scale = prev_scale * factor
			record_transform_change(node, prev_xf, prev_scale, "opencode_mcp", "Escalar %s" % obj_id)
		"move":
			var dx: float = float(params.get("dx", 0.0))
			var dy: float = float(params.get("dy", 0.0))
			var dz: float = float(params.get("dz", 0.0))
			node.global_position += Vector3(dx, dy, dz)
			record_transform_change(node, prev_xf, prev_scale, "opencode_mcp", "Mover %s" % obj_id)
		"arrange":
			var ctrl: Variant = _ws.get("_object_controller")
			if ctrl != null and ctrl.has_method("arrange_workspace"):
				var cam: Variant = _ws.call("_find_xr_camera") if _ws.has_method("_find_xr_camera") else null
				ctrl.call("arrange_workspace", String(params.get("mode", "arc")), params, cam)
		_:
			var ctrl2: Variant = _ws.get("_object_controller")
			if ctrl2 != null and ctrl2.has_method("manipulate"):
				var cam2: Variant = _ws.call("_find_xr_camera") if _ws.has_method("_find_xr_camera") else null
				var r: Dictionary = ctrl2.call("manipulate", obj_id, action, params, cam2)
				return r
			return {"ok": false, "error": "unsupported_action", "action": action}
	_mark_scene_dirty()
	return {"ok": true, "id": obj_id, "action": action}


func _spawn_stl_volume(stl_bytes: PackedByteArray, title: String, actor: String) -> Dictionary:
	var mesh: Mesh = RuntimeMeshLoaderScript.parse_stl_from_buffer(stl_bytes)
	if mesh == null:
		return {"ok": false, "error": "stl_parse_failed"}
	var vol: Node3D = SpatialVolume3DScript.new() as Node3D
	vol.name = "McpOpenScadVolume_%d" % Time.get_ticks_msec()
	_spatial_parent().add_child(vol)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.76, 0.84, 0.94, 1.0)
	mat.metallic = 0.25
	mat.roughness = 0.35
	mi.material_override = mat
	if vol.has_method("set_volume_content"):
		vol.call("set_volume_content", mi, title)
	else:
		vol.add_child(mi)
	_place_in_front(vol, true, 0.04, 1.06)
	_register_managed_window("openscad_%d" % vol.get_instance_id(), vol, title, "volume")
	var vol_ref: WeakRef = weakref(vol)
	record_action(actor, "Crear 3D: %s" % title, func() -> void:
		var v: Variant = vol_ref.get_ref()
		if v is Node3D and is_instance_valid(v):
			(v as Node3D).visible = false
	, func() -> void:
		var v: Variant = vol_ref.get_ref()
		if v is Node3D and is_instance_valid(v):
			(v as Node3D).visible = true
	)
	return {"ok": true, "title": title, "kind": "volume"}


# --- Helpers ----------------------------------------------------------------

func _spatial_parent() -> Node:
	if _ws != null and _ws.has_method("_workspace_spatial_parent"):
		return _ws.call("_workspace_spatial_parent") as Node
	return _ws if _ws != null else self


func _place_in_front(node: Node3D, is_volume: bool, y_offset: float, dist: float, x_offset: float = 0.0) -> void:
	if _ws != null and _ws.has_method("_place_node_in_front"):
		_ws.call("_place_node_in_front", node, is_volume, y_offset, dist)
		if absf(x_offset) > 0.001:
			node.global_position += node.global_basis.x * x_offset


func _register_managed_window(id: String, node: Node3D, title: String, kind: String = "window") -> void:
	if _ws == null:
		return
	var reg: Variant = _ws.get("_scene_registry")
	if reg != null and reg.has_method("register_object"):
		reg.call("register_object", id, node, kind, title, [])
	_mark_scene_dirty()


func _find_transcript_panel_2d() -> Node:
	if _ws == null:
		return null
	var transcript_node: Variant = _ws.get("_transcript")
	if not (transcript_node is Node3D) or not is_instance_valid(transcript_node):
		return null
	var vp := (transcript_node as Node3D).get_node_or_null("PanelViewport") as SubViewport
	if vp == null:
		return null
	var host := vp.get_node_or_null("Content")
	if host == null:
		return null
	for child in host.get_children():
		if child.has_method("set_mic_muted"):
			return child
	return null


func _mark_scene_dirty() -> void:
	if _mcp_ws != null and _mcp_ws.has_method("mark_dirty"):
		_mcp_ws.call("mark_dirty")
