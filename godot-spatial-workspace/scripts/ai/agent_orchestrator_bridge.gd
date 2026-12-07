class_name AgentOrchestratorBridge
extends Node
## Unified bridge between the Godot Spatial Orchestrator and external or demo
## coding-agent orchestrators (`Orca`, `OpenCode`, `T3Code`, `Auto`), routed
## through `ProviderRevolver` for Free Tier failover and Cost Control.

signal task_queued(task: Dictionary)
signal task_progress(task_id: String, progress: float, stage: String, slot_display: String)
signal task_completed(task: Dictionary)
signal task_failed(task_id: String, reason: String)

const ProviderRevolverScript := preload("res://scripts/ai/provider_revolver.gd")

const BACKENDS := {
	"orca": {
		"name": "Orca",
		"default_url": "http://127.0.0.1:4100/v1/tasks",
		"specialty": "Parallel multi-agent execution & telemetry",
	},
	"opencode": {
		"name": "OpenCode",
		"default_url": "http://127.0.0.1:4096/session",
		"specialty": "Codebase engineering, shaders & PR reviews",
	},
	"t3code": {
		"name": "T3Code",
		"default_url": "http://127.0.0.1:3773/api/delegate",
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

@export var demo_mode := true

var revolver: ProviderRevolverScript = null

var _tasks: Array[Dictionary] = []
var _task_seq: int = 0
var _active_backend_filter: String = "auto"


func _ready() -> void:
	if revolver == null:
		revolver = ProviderRevolverScript.new()


func _process(delta: float) -> void:
	if _tasks.is_empty():
		return
	for task in _tasks:
		if String(task.get("status", "")) == "completed" or String(task.get("status", "")) == "failed":
			continue
		var elapsed := float(task.get("elapsed", 0.0)) + delta
		task["elapsed"] = elapsed
		var stage_idx := int(task.get("stage_idx", 0))
		var slot_display := String(task.get("slot_display", ""))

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
	var slot := active_rev.acquire_slot(role, 1800)

	_task_seq += 1
	var task_id := "task_%03d_%s" % [_task_seq, resolved_backend]
	var task: Dictionary = {
		"id": task_id,
		"backend": resolved_backend,
		"backend_name": String(backend_info.get("name", resolved_backend)),
		"endpoint": String(backend_info.get("default_url", "")),
		"role": role,
		"prompt": prompt,
		"status": "queued",
		"progress": 0.0,
		"stage": "En cola",
		"stage_idx": 0,
		"elapsed": 0.0,
		"provider_slot": String(slot.get("id", "")),
		"provider": String(slot.get("provider", "")),
		"model": String(slot.get("model", "")),
		"slot_display": String(slot.get("display", "")),
		"free_tier": bool(slot.get("free_tier", true)),
		"cost_usd": 0.0,
		"saved_usd": 0.0,
		"artifacts": [],
		"_revolver_ref": active_rev,
	}

	_tasks.append(task)
	while _tasks.size() > 24:
		_tasks.remove_at(0)

	task_queued.emit(task.duplicate(true))
	return task.duplicate(true)


func complete_demo_tasks_immediately() -> void:
	for task in _tasks:
		if String(task.get("status", "")) != "completed" and String(task.get("status", "")) != "failed":
			_finalize_demo_task(task)


func get_tasks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in _tasks:
		var clean := t.duplicate(true)
		clean.erase("_revolver_ref")
		out.append(clean)
	return out


func get_active_count() -> int:
	var count := 0
	for t in _tasks:
		var st := String(t.get("status", ""))
		if st == "queued" or st == "running":
			count += 1
	return count


func clear_finished_tasks() -> void:
	for i in range(_tasks.size() - 1, -1, -1):
		var st := String(_tasks[i].get("status", ""))
		if st == "completed" or st == "failed":
			_tasks.remove_at(i)


func _finalize_demo_task(task: Dictionary) -> void:
	var rev := task.get("_revolver_ref", revolver) as ProviderRevolverScript
	var slot_id := String(task.get("provider_slot", ""))
	if rev != null:
		var usage := rev.record_usage(slot_id, 1450, 620)
		task["cost_usd"] = float(usage.get("cost_usd", 0.0))
		task["saved_usd"] = float(usage.get("saved_usd", 0.0))

	task["stage_idx"] = 4
	task["status"] = "completed"
	task["progress"] = 1.0
	task["stage"] = "Completado"
	task["artifacts"] = _build_demo_artifacts_for_task(task, rev)

	var snapshot := task.duplicate(true)
	snapshot.erase("_revolver_ref")
	task_progress.emit(String(task["id"]), 1.0, "Completado", String(task.get("slot_display", "")))
	task_completed.emit(snapshot)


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
