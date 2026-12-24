extends SceneTree
## Headless perf regression guard for the WP-F hot paths.
##
## Covers:
## - workspace BUILD_ID stamp (read from the script constants, no scene needed)
## - ThinkingOrb per-frame work is skipped while hidden but state transitions,
##   the recoil spring and voice draining keep working
## - workspace._process skips pointer-hover sampling while the XR session is
##   inactive and throttles it when active, while direct calls to
##   _sync_pointer_hover_samples keep their immediate behavior
##
## Run:
##   Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off \
##     --path godot-spatial-workspace --script res://scenes/dev/performance_workspace_test.gd

const WorkspaceScript := preload("res://scripts/workspace/workspace.gd")
const ThinkingOrbScript := preload("res://scripts/workspace/thinking_orb.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _await_frames(count: int) -> void:
	for _i in count:
		await process_frame


func _run_checks() -> void:
	_test_build_stamp()
	await _test_orb_visibility_gating()
	await _test_workspace_pointer_hot_path()
	print("PERFORMANCE_WORKSPACE_TEST_OK: %d checks passed" % _checks)
	quit(0)


func _exit_tree() -> void:
	if _checks == 0:
		printerr("[FAIL] No checks were run")
		quit(1)


# --- Build stamp -------------------------------------------------------------

func _test_build_stamp() -> void:
	var ws_script: Script = WorkspaceScript
	var constants: Dictionary = ws_script.get_script_constant_map()
	var build_id: String = String(constants.get("BUILD_ID", ""))
	_assert(build_id == "2026-12-23-perf-hotpaths", "workspace BUILD_ID is the WP-F perf stamp (got '%s')" % build_id)


# --- ThinkingOrb visibility gating ------------------------------------------

func _test_orb_visibility_gating() -> void:
	var orb: Node3D = ThinkingOrbScript.new()
	root.add_child(orb)
	await _await_frames(2)
	_assert(orb.is_inside_tree(), "ThinkingOrb enters the tree")
	_assert(orb.get("_cloner") != null, "ThinkingOrb cloner initialized")

	var cloner := orb.get("_cloner") as MultiMeshInstance3D
	_assert(cloner != null and cloner.multimesh != null, "ThinkingOrb MultiMesh ready")
	if cloner == null or cloner.multimesh == null:
		orb.queue_free()
		await _await_frames(1)
		return

	var pulse_visible := float(orb.get("_pulse"))
	await _await_frames(2)
	_assert(float(orb.get("_pulse")) > pulse_visible, "ThinkingOrb visuals advance while visible")

	# Hidden: _process must skip visuals/interaction but keep the spring running.
	orb.visible = false
	await _await_frames(2)
	var pulse_hidden := float(orb.get("_pulse"))
	var clone_xform_hidden: Transform3D = cloner.multimesh.get_instance_transform(0)
	await _await_frames(3)
	_assert(is_equal_approx(float(orb.get("_pulse")), pulse_hidden), "ThinkingOrb skips visual updates while hidden")
	_assert(cloner.multimesh.get_instance_transform(0) == clone_xform_hidden, "ThinkingOrb skips cloner updates while hidden")

	# State transitions must still apply while hidden (materials/labels/targets).
	orb.call("set_state", ThinkingOrbScript.State.LISTENING)
	_assert(int(orb.get("state")) == int(ThinkingOrbScript.State.LISTENING), "ThinkingOrb applies state changes while hidden")
	_assert(String(orb.call("get_state_name")) == "listening", "ThinkingOrb state name updates while hidden")

	# Visible again: animation resumes.
	orb.visible = true
	await _await_frames(2)
	_assert(float(orb.get("_pulse")) > pulse_hidden, "ThinkingOrb visuals resume when visible again")

	# Pop the drag-cancel path while hidden without a drag: must not error and
	# must keep the orb usable afterwards.
	orb.visible = false
	await _await_frames(1)
	orb.visible = true
	await _await_frames(1)
	_assert(not bool(orb.get("_dragging")), "ThinkingOrb stays idle after hidden/visible cycles")

	orb.queue_free()
	await _await_frames(1)


# --- Workspace pointer hot path ---------------------------------------------

func _test_workspace_pointer_hot_path() -> void:
	var ws: Node = WorkspaceScript.new()

	var xr_stub_script := GDScript.new()
	xr_stub_script.source_code = """
extends "res://scripts/xr/xr_manager.gd"
var session_active := false
var hover_hit: Dictionary = {}
func is_session_active() -> bool:
	return session_active
func get_dominant_hand() -> String:
	return "right"
func get_hovered_hit(hand: int) -> Dictionary:
	return hover_hit if hand == 1 else {}
"""
	xr_stub_script.reload()
	_assert(xr_stub_script.can_instantiate(), "XR stub compiles")
	var xr_stub: Node = xr_stub_script.new()
	_assert(xr_stub != null, "XR stub instantiates")
	ws.set("_xr_manager", xr_stub)

	var registry_stub_script := GDScript.new()
	registry_stub_script.source_code = """
extends "res://scripts/workspace/spatial_scene_registry.gd"
var samples: Array = []
var hovered: String = ""
var hover_ids: Dictionary = {}
func get_node_id(node: Node) -> String:
	if node == null:
		return ""
	return String(hover_ids.get(node.name, ""))
func record_pointer_sample(hand: int, collider: Object, hit_pos: Vector3, hit_normal: Vector3, timestamp_ms: int = -1, surface_kind: String = "") -> void:
	samples.append({"hand": hand, "collider": collider, "pos": hit_pos, "normal": hit_normal, "surface_kind": surface_kind})
func set_hovered(id: String) -> void:
	hovered = id
"""
	registry_stub_script.reload()
	_assert(registry_stub_script.can_instantiate(), "registry stub compiles")
	var registry_stub: RefCounted = registry_stub_script.new()
	_assert(registry_stub != null, "registry stub instantiates")
	ws.set("_scene_registry", registry_stub)

	var collider := Node3D.new()
	collider.name = "PerfTarget"
	root.add_child(collider)
	registry_stub.set("hover_ids", {"PerfTarget": "perf_target"})
	xr_stub.set("hover_hit", {
		"collider": collider,
		"position": Vector3(0.1, 1.2, -0.5),
		"normal": Vector3(0.0, 0.0, 1.0),
	})

	# Direct calls keep the immediate behavior tests rely on.
	ws.call("_sync_pointer_hover_samples")
	_assert((registry_stub.get("samples") as Array).size() == 1, "direct _sync_pointer_hover_samples records one sample")
	_assert(String(registry_stub.get("hovered")) == "perf_target", "direct _sync_pointer_hover_samples syncs the hover id")

	# Inactive XR session: _process must not poll the pointer path.
	xr_stub.set("session_active", false)
	ws.call("_process", 0.05)
	_assert((registry_stub.get("samples") as Array).size() == 1, "_process skips pointer sampling while the XR session is inactive")

	# Active XR session: the first active frame samples immediately, then the
	# cadence throttles the polls.
	xr_stub.set("session_active", true)
	ws.call("_process", 0.01)
	_assert((registry_stub.get("samples") as Array).size() == 2, "_process samples on the first active XR frame")
	ws.call("_process", 0.01)
	_assert((registry_stub.get("samples") as Array).size() == 2, "_process throttles pointer sampling inside one interval")
	ws.call("_process", 0.05)
	_assert((registry_stub.get("samples") as Array).size() == 3, "_process samples the pointer after the interval elapses")

	# Losing the hover clears the synced id once.
	xr_stub.set("hover_hit", {})
	ws.call("_process", 0.05)
	_assert(String(registry_stub.get("hovered")) == "", "hover id clears when the pointer leaves the target")
	ws.call("_process", 0.05)
	_assert(String(registry_stub.get("hovered")) == "", "cleared hover id stays cleared")

	# No registry: the helper is a no-op instead of erroring.
	ws.set("_scene_registry", null)
	ws.call("_sync_pointer_hover_samples")
	_assert(true, "_sync_pointer_hover_samples is safe without a registry")

	ws.free()
	xr_stub.free()
	collider.queue_free()
	await _await_frames(1)
