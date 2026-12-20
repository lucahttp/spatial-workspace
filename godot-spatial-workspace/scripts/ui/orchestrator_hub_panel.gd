extends Control
## Interactive control hub inside Godot 3D workspace for:
##   - Providers (Gemini, Model Ark, MiniMax, Free Tier Revolver + Cost Control)
##   - Agent Orchestrator Bridge (Auto, Orca, OpenCode, T3Code)
##   - MCP Apps -> live 3D Spatial Artifacts & Voice Realtime showcase

const BUDGET_PRESETS := [1.00, 0.25, 0.00, 5.00]

@onready var _btn_run_showcase: Button = %BtnRunFullShowcase
@onready var _btn_voice_demo: Button = %BtnVoiceDemo

@onready var _btn_prov_revolver: Button = %BtnProvRevolver
@onready var _btn_prov_gemini: Button = %BtnProvGemini
@onready var _btn_prov_ark: Button = %BtnProvArk
@onready var _btn_prov_minimax: Button = %BtnProvMiniMax
@onready var _btn_sim_429: Button = %BtnSim429
@onready var _btn_cycle_budget: Button = %BtnCycleBudget
@onready var _revolver_status_label: Label = %RevolverStatusLabel

@onready var _btn_agent_auto: Button = %BtnAgentAuto
@onready var _btn_agent_orca: Button = %BtnAgentOrca
@onready var _btn_agent_opencode: Button = %BtnAgentOpenCode
@onready var _btn_agent_t3code: Button = %BtnAgentT3Code
@onready var _btn_live_toggle: Button = %BtnLiveToggle
@onready var _btn_check_apis: Button = %BtnCheckApis
@onready var _btn_fetch_files: Button = %BtnFetchFiles
@onready var _btn_task_coder: Button = %BtnTaskCoder
@onready var _btn_task_research: Button = %BtnTaskResearch
@onready var _btn_task_architect: Button = %BtnTaskArchitect
@onready var _btn_task_cost: Button = %BtnTaskCost

@onready var _btn_mcp_cost: Button = %BtnMcpCost
@onready var _btn_mcp_pr: Button = %BtnMcpPr
@onready var _btn_mcp_room: Button = %BtnMcpRoom
@onready var _btn_mcp_graph: Button = %BtnMcpGraph
@onready var _btn_mcp_pod: Button = %BtnMcpPod
@onready var _btn_mcp_clear: Button = %BtnMcpClear

@onready var _activity_log: RichTextLabel = %ActivityLog
@onready var _summary_label: Label = %SummaryLabel

var _revolver: Object = null
var _bridge: Node = null
var _mcp_registry: Node3D = null
var _coordinator: Node = null
var _budget_idx := 0
var _voice_step := 0
var _log_lines: Array[String] = []
var _refresh_timer: Timer = null


func _ready() -> void:
	_bind_buttons()
	_refresh_timer = Timer.new()
	_refresh_timer.wait_time = 0.5
	_refresh_timer.autostart = true
	_refresh_timer.timeout.connect(_refresh_status)
	add_child(_refresh_timer)
	call_deferred("_refresh_status")
	call_deferred("_seed_startup_log")


func _seed_startup_log() -> void:
	_append_log("GPT Live: listo (conecta desde Voz o el Orbe)")
	_append_log("Sensor Lab: cámaras L+R, profundidad NPU y manos")
	_append_log("Revolver 429: failover automático con tope diario")
	_append_log("Scene Graph: registro 3D + barras unificadas activos")


func bind_services(revolver: Object, bridge: Node, mcp_registry: Node3D, coordinator: Node) -> void:
	_revolver = revolver
	_bridge = bridge
	_mcp_registry = mcp_registry
	_coordinator = coordinator

	if _revolver != null:
		if not _revolver.is_connected("revolver_rotated", _on_revolver_rotated):
			_revolver.connect("revolver_rotated", _on_revolver_rotated)
		if not _revolver.is_connected("cost_updated", _on_cost_updated):
			_revolver.connect("cost_updated", _on_cost_updated)
		if not _revolver.is_connected("budget_alert", _on_budget_alert):
			_revolver.connect("budget_alert", _on_budget_alert)

	if _bridge != null:
		if not _bridge.is_connected("task_queued", _on_task_queued):
			_bridge.connect("task_queued", _on_task_queued)
		if not _bridge.is_connected("task_progress", _on_task_progress):
			_bridge.connect("task_progress", _on_task_progress)
		if not _bridge.is_connected("task_completed", _on_task_completed):
			_bridge.connect("task_completed", _on_task_completed)
		if _bridge.has_signal("backend_health_updated") and not _bridge.is_connected("backend_health_updated", _on_backend_health_updated):
			_bridge.connect("backend_health_updated", _on_backend_health_updated)
		if _bridge.has_signal("provider_files_received") and not _bridge.is_connected("provider_files_received", _on_provider_files_received):
			_bridge.connect("provider_files_received", _on_provider_files_received)

	if _mcp_registry != null:
		if not _mcp_registry.is_connected("artifact_spawned", _on_artifact_spawned):
			_mcp_registry.connect("artifact_spawned", _on_artifact_spawned)
		if not _mcp_registry.is_connected("artifacts_cleared", _on_artifacts_cleared):
			_mcp_registry.connect("artifacts_cleared", _on_artifacts_cleared)

	_refresh_status()


func _bind_buttons() -> void:
	_btn_run_showcase.pressed.connect(_on_run_showcase_pressed)
	_btn_voice_demo.pressed.connect(_on_voice_demo_pressed)

	_btn_prov_revolver.pressed.connect(func() -> void: _set_provider_mode("free_revolver", "Free Tier Revolver"))
	_btn_prov_gemini.pressed.connect(func() -> void: _set_provider_mode("gemini", "Gemini"))
	_btn_prov_ark.pressed.connect(func() -> void: _set_provider_mode("model_ark", "Model Ark"))
	_btn_prov_minimax.pressed.connect(func() -> void: _set_provider_mode("minimax", "MiniMax"))
	_btn_sim_429.pressed.connect(_on_sim_429_pressed)
	_btn_cycle_budget.pressed.connect(_on_cycle_budget_pressed)

	_btn_agent_auto.pressed.connect(func() -> void: _set_agent_backend("auto"))
	_btn_agent_orca.pressed.connect(func() -> void: _set_agent_backend("orca"))
	_btn_agent_opencode.pressed.connect(func() -> void: _set_agent_backend("opencode"))
	_btn_agent_t3code.pressed.connect(func() -> void: _set_agent_backend("t3code"))
	_btn_live_toggle.pressed.connect(_on_live_toggle_pressed)
	_btn_check_apis.pressed.connect(_on_check_apis_pressed)
	_btn_fetch_files.pressed.connect(_on_fetch_files_pressed)

	_btn_task_coder.pressed.connect(func() -> void: _dispatch_expert("spatial_coder", "Optimizar shader de oclusión MR y SpatialPanel3D"))
	_btn_task_research.pressed.connect(func() -> void: _dispatch_expert("mcp_researcher", "Indexar OpenXR XR_BD_spatial_mesh + SecureMR NPU"))
	_btn_task_architect.pressed.connect(func() -> void: _dispatch_expert("scene_architect", "Construir Room Twin 3D con oclusión semántica"))
	_btn_task_cost.pressed.connect(func() -> void: _dispatch_expert("cost_analyst", "Auditar ahorro Free Tier Revolver vs costos pagados"))

	_btn_mcp_cost.pressed.connect(func() -> void: _spawn_mcp("mcp.cost_telemetry.hud"))
	_btn_mcp_pr.pressed.connect(func() -> void: _spawn_mcp("mcp.github.pr_board"))
	_btn_mcp_room.pressed.connect(func() -> void: _spawn_mcp("mcp.spatial_room.twin"))
	_btn_mcp_graph.pressed.connect(func() -> void: _spawn_mcp("mcp.docs.knowledge_graph"))
	_btn_mcp_pod.pressed.connect(func() -> void: _spawn_mcp("mcp.terminal.task_runner"))
	_btn_mcp_clear.pressed.connect(_on_mcp_clear_pressed)


func _on_run_showcase_pressed() -> void:
	var coord := _resolve_coordinator()
	if coord != null and coord.has_method("run_orchestrator_full_demo"):
		coord.call("run_orchestrator_full_demo")
		_append_log("Demo iniciada")
	else:
		_append_log("Demo no disponible")


func _on_voice_demo_pressed() -> void:
	var prompts := [
		"Hey Buddy, simula un limite 429 en el free revolver",
		"Hey Buddy, delega a opencode revisar el shader espacial y poblar artifact",
		"Hey Buddy, pide a t3code investigar OpenXR MCP Apps",
		"Hey Buddy, pide a orca auditar el room twin y costo",
	]
	var utterance: String = prompts[_voice_step % prompts.size()]
	_voice_step += 1
	var coord := _resolve_coordinator()
	if coord != null and coord.has_method("trigger_voice_demo_command"):
		coord.call("trigger_voice_demo_command", utterance)
	_append_log("Voz: \"%s\"" % utterance)


func _set_provider_mode(mode: String, label: String) -> void:
	if _revolver == null:
		return
	_revolver.call("set_routing_mode", mode)
	_append_log("Proveedor: %s" % label)
	_refresh_status()


func _on_sim_429_pressed() -> void:
	if _revolver == null:
		return
	var next_slot: Dictionary = _revolver.call("simulate_rate_limit_failover")
	_append_log("429 -> %s" % String(next_slot.get("display", "")))
	_refresh_status()


func _on_cycle_budget_pressed() -> void:
	if _revolver == null:
		return
	_budget_idx = (_budget_idx + 1) % BUDGET_PRESETS.size()
	var cap: float = BUDGET_PRESETS[_budget_idx]
	_revolver.call("set_budget_cap", cap, true)
	_btn_cycle_budget.text = "Tope: $%.2f" % cap
	_append_log("Tope: $%.2f" % cap)
	_refresh_status()


func _set_agent_backend(backend: String) -> void:
	if _bridge == null:
		return
	_bridge.call("set_preferred_backend", backend)
	_append_log("Agente: %s" % backend.to_upper())
	_refresh_status()


func _dispatch_expert(role: String, prompt: String) -> void:
	if _bridge == null:
		return
	var task: Dictionary = _bridge.call("dispatch_expert_task", "auto", role, prompt, _revolver)
	_append_log("%s -> %s (%s)" % [
		role,
		String(task.get("backend_name", "Agent")),
		String(task.get("model", "")),
	])
	_refresh_status()


func _spawn_mcp(app_id: String) -> void:
	if _mcp_registry == null:
		return
	var payload: Dictionary = {}
	if app_id == "mcp.cost_telemetry.hud" and _revolver != null:
		var cs: Dictionary = _revolver.call("get_cost_summary")
		payload = {
			"title": "Costos",
			"subtitle": "%s · %d fails" % [String(cs.get("active_model", "")), int(cs.get("failover_count", 0))],
			"body": "Gasto: $%.4f / $%.2f\nAhorro: $%.4f\nRequests: %d" % [
				float(cs.get("session_spent_usd", 0.0)),
				float(cs.get("daily_budget_usd", 1.0)),
				float(cs.get("estimated_saved_usd", 0.0)),
				int(cs.get("total_requests", 0)),
			],
			"bars": [0.92, 0.78, 0.86, 1.0],
		}
	elif app_id == "mcp.terminal.task_runner":
		payload = {
			"title": "Tareas",
			"subtitle": "Orca · OpenCode · T3Code",
			"body": "Listo",
		}
	_mcp_registry.call("populate_artifact", app_id, payload)
	_refresh_status()


func _on_mcp_clear_pressed() -> void:
	if _mcp_registry == null:
		return
	_mcp_registry.call("clear_artifacts")
	_append_log("3D limpio")
	_refresh_status()


func _on_revolver_rotated(from_id: String, to_id: String, reason: String) -> void:
	_append_log("Revolver: %s (%s -> %s)" % [reason, from_id, to_id])
	_refresh_status()


func _on_cost_updated(_summary: Dictionary) -> void:
	_refresh_status()


func _on_budget_alert(level: String, spent_usd: float, cap_usd: float) -> void:
	_append_log("Alerta %s: $%.4f / $%.2f" % [level, spent_usd, cap_usd])


func _on_task_queued(task: Dictionary) -> void:
	_append_log("Cola: %s (%s)" % [String(task.get("backend_name", "")), String(task.get("role", ""))])
	_refresh_status()


func _on_task_progress(_id: String, pct: float, stage: String, slot_display: String) -> void:
	_summary_label.text = "En curso (%d%%): %s [%s]" % [int(round(pct * 100.0)), stage, slot_display]


func _on_task_completed(task: Dictionary) -> void:
	_append_log("%s listo (%s · %d)" % [
		String(task.get("backend_name", "")),
		String(task.get("model", "")),
		(task.get("artifacts", []) as Array).size(),
	])
	_refresh_status()


func _on_artifact_spawned(artifact: Dictionary) -> void:
	_append_log("3D: %s" % String(artifact.get("title", "")))
	_refresh_status()


func _on_artifacts_cleared() -> void:
	_refresh_status()


func _on_live_toggle_pressed() -> void:
	if _bridge == null:
		return
	var next_live: bool = not bool(_bridge.call("is_live_mode"))
	_bridge.call("set_live_mode", next_live)
	_bridge.call("save_api_config", {})
	_append_log("Modo: %s" % ("API" if next_live else "Demo"))
	_refresh_status()


func _on_check_apis_pressed() -> void:
	if _bridge == null:
		return
	_bridge.call("check_backend_health", "all")
	_append_log("Verificando APIs")


func _on_fetch_files_pressed() -> void:
	var coord := _resolve_coordinator()
	if coord != null and coord.has_method("open_provider_file_viewer"):
		var backend_str: String = "auto"
		if _bridge != null:
			backend_str = String(_bridge.call("get_preferred_backend"))
		coord.call("open_provider_file_viewer", backend_str)
		_append_log("Archivos: %s" % backend_str.to_upper())


func _on_backend_health_updated(backend: String, _online: bool, status_text: String) -> void:
	_append_log("%s: %s" % [backend.to_upper(), status_text])


func _on_provider_files_received(backend: String, files: Array) -> void:
	_append_log("%s: %d archivos" % [backend.to_upper(), files.size()])


func _refresh_status() -> void:
	if _revolver != null:
		var cs: Dictionary = _revolver.call("get_cost_summary")
		var mode := String(cs.get("routing_mode", "free_revolver"))
		_revolver_status_label.text = "Slot: %s · $%.4f / $%.2f · Ahorro $%.4f · Fails %d" % [
			String(cs.get("active_display", "--")),
			float(cs.get("session_spent_usd", 0.0)),
			float(cs.get("daily_budget_usd", 1.0)),
			float(cs.get("estimated_saved_usd", 0.0)),
			int(cs.get("failover_count", 0)),
		]
		_btn_cycle_budget.text = "Tope: $%.2f" % float(cs.get("daily_budget_usd", 1.0))
		_highlight_selected(_btn_prov_revolver, mode == "free_revolver")
		_highlight_selected(_btn_prov_gemini, mode == "gemini")
		_highlight_selected(_btn_prov_ark, mode == "model_ark")
		_highlight_selected(_btn_prov_minimax, mode == "minimax")

	var backend_str := "Auto"
	var active_tasks := 0
	var is_live := false
	if _bridge != null:
		backend_str = String(_bridge.call("get_preferred_backend")).to_upper()
		active_tasks = int(_bridge.call("get_active_count"))
		is_live = bool(_bridge.call("is_live_mode"))
		_highlight_selected(_btn_agent_auto, backend_str == "AUTO")
		_highlight_selected(_btn_agent_orca, backend_str == "ORCA")
		_highlight_selected(_btn_agent_opencode, backend_str == "OPENCODE")
		_highlight_selected(_btn_agent_t3code, backend_str == "T3CODE")
		if _btn_live_toggle != null:
			_btn_live_toggle.text = "Modo: API" if is_live else "Modo: Demo"
			_highlight_selected(_btn_live_toggle, is_live)

	var artifacts_count := 0
	if _mcp_registry != null:
		artifacts_count = int(_mcp_registry.call("get_artifacts_count"))

	var visible_windows := 0
	var scene_objects := 0
	var coord := _resolve_coordinator()
	if coord != null:
		if coord.has_method("_xr_layout_panels"):
			var pmap_var: Variant = coord.call("_xr_layout_panels")
			if pmap_var is Dictionary:
				for p_node in (pmap_var as Dictionary).values():
					if p_node is Node3D and is_instance_valid(p_node as Node3D) and (p_node as Node3D).visible:
						visible_windows += 1
		if coord.has_method("get_scene_registry"):
			var reg_var: Variant = coord.call("get_scene_registry")
			if reg_var != null and reg_var.has_method("list_objects"):
				scene_objects = (reg_var.call("list_objects", false) as Array).size()

	_summary_label.text = "FPS %d · %s · Ventanas: %d · Objetos: %d · MCP: %d · Tareas: %d" % [
		int(Engine.get_frames_per_second()),
		backend_str,
		visible_windows,
		scene_objects,
		artifacts_count,
		active_tasks,
	]


func _highlight_selected(btn: Button, selected: bool) -> void:
	if btn != null:
		btn.modulate = Color(1.0, 1.0, 1.0, 1.0) if selected else Color(0.68, 0.71, 0.76, 1.0)


func _resolve_coordinator() -> Node:
	if _coordinator != null and is_instance_valid(_coordinator):
		return _coordinator
	var tree := get_tree()
	if tree != null and tree.root != null:
		_coordinator = tree.root.find_child("Coordinator", true, false)
	return _coordinator


func _append_log(bbcode_line: String) -> void:
	_log_lines.append(bbcode_line)
	while _log_lines.size() > 18:
		_log_lines.remove_at(0)
	if _activity_log != null:
		_activity_log.text = "\n".join(_log_lines)
