extends SceneTree
## Headless test for 3D anchor fidelity + undo restore to generative
##
## Run:
##   Godot --headless --xr-mode off --path godot-spatial-workspace \
##     --script res://scenes/dev/anchor_fidelity_test.gd

const SpatialVolume3DScript := preload("res://scripts/ui/spatial_volume_3d.gd")
const SpatialProjectWorkspace := preload("res://scripts/projects/project_workspace.gd")

var _failures: PackedStringArray = PackedStringArray()

func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[ANCHOR_FIDELITY FAIL] ", msg)
	else:
		print("[ANCHOR_FIDELITY OK] ", msg)

class StubAgentRuntime extends RefCounted:
	var _undo_depth: int = 0
	var _actions: Array = []
	
	func record_action(actor: String, label: String, undo_cb: Variant = null, redo_cb: Variant = null, meta: Dictionary = {}) -> void:
		_undo_depth += 1
		_actions.append({"actor": actor, "label": label, "undo": undo_cb, "redo": redo_cb, "meta": meta})
	
	func get_action_history():
		return self
	
	func get_status() -> Dictionary:
		return {"undo_depth": _undo_depth}
	
	func undo() -> Dictionary:
		if _undo_depth > 0:
			var last = _actions.pop_back()
			if last.undo is Callable:
				last.undo.call()
			_undo_depth -= 1
			return {"ok": true}
		return {"ok": false, "error": "nothing_to_undo"}
	
	func redo() -> Dictionary:
		# Not needed for this test
		return {"ok": false}

class StubSettingsManager extends RefCounted:
	var _settings: Dictionary = {"openscad_sidecar_url": "http://127.0.0.1:4120"}
	
	func get_string(key: String, default: String = "") -> String:
		return _settings.get(key, default)
	
	func get_float(key: String, default: float = 0.0) -> float:
		return _settings.get(key, default)
	
	func get_bool(key: String, default: bool = false) -> bool:
		return _settings.get(key, default)
	
	func get_all_settings() -> Dictionary:
		return _settings.duplicate(true)
	
	func get_all_rules() -> Dictionary:
		return {}

class StubSceneRegistry extends RefCounted:
	var _objects: Dictionary = {}
	
	func register_object(id: String, node: Node3D, kind: String, title: String, aliases: Array = [], extra: Dictionary = {}) -> void:
		_objects[id] = {"id": id, "node": node, "kind": kind, "title": title, "aliases": aliases, "extra": extra}
	
	func unregister_object(id: String) -> void:
		_objects.erase(id)
	
	func get_object(id: String) -> Dictionary:
		return _objects.get(id, {})
	
	func list_objects(include_hidden: bool) -> Array:
		var out: Array = []
		for v in _objects.values():
			out.append(v.duplicate(true))
		return out

class WorkspaceStub extends Node:
	var _agent_runtime: StubAgentRuntime = StubAgentRuntime.new()
	var _settings_manager: StubSettingsManager = StubSettingsManager.new()
	var _scene_registry: StubSceneRegistry = StubSceneRegistry.new()
	var _generative_parts: Dictionary = {}
	var _generative_order: Array = []
	var _generative_counter: int = 0
	var _restore_hook_should_succeed: bool = true
	var _restore_called: bool = false
	var _last_restored_item: Dictionary = {}
	var _last_restored_node: Node3D = null
	
	func get_agent_runtime() -> StubAgentRuntime:
		return _agent_runtime
	
	func get_settings_manager() -> StubSettingsManager:
		return _settings_manager
	
	func _restore_anchored_part_to_generative(item: Dictionary, node: Node3D) -> bool:
		_restore_called = true
		_last_restored_item = item.duplicate(true)
		_last_restored_node = node
		return _restore_hook_should_succeed

func _initialize() -> void:
	call_deferred("_run_checks")

func _run_checks() -> void:
	print("=== ANCHOR FIDELITY TEST START ===")
	
	# Create workspace stub
	var ws_stub = WorkspaceStub.new()
	
	# Create and setup SpatialProjectWorkspace
	var pw = SpatialProjectWorkspace.new()
	root.add_child(pw)
	pw.setup(ws_stub)
	
	# Manually set required internal state for headless test
	pw._loaded = true
	pw._project = {"items": [], "idea_map": {"nodes": []}}
	pw._items_by_id = {}
	pw._data = {}
	pw._project_id = "test"
	pw._dirty = false
	pw._save_elapsed = 0.0
	pw.set_process(false)
	
	await process_frame
	
	# TEST 1: anchor_generated_node stores scad_code, description, from_part_id
	print("\n--- TEST 1: anchor_generated_node metadata ---")
	var fake_node = SpatialVolume3DScript.new()
	fake_node.name = "TestVolume"
	root.add_child(fake_node)
	
	var anchor_res = pw.anchor_generated_node("part_1", fake_node, "Silla 3D", "chair", {
		"actor": "hand",
		"link_idea": false,
		"scad_code": "cube([10,10,10]);",
		"description": "Test chair description",
		"source_url": "https://example.com/model.glb",
		"provenance": "procedural",
		"generator": "procedural",
	})
	_assert(bool(anchor_res.get("ok", false)), "anchor_generated_node returns ok")
	
	var item_id = String(anchor_res.get("item_id", ""))
	_assert(not item_id.is_empty(), "anchor_generated_node returns item_id")
	
	var stored_item = pw._items_by_id.get(item_id, null)
	_assert(stored_item != null, "Item stored in _items_by_id")
	if stored_item is Dictionary:
		var data = stored_item.get("data", {})
		_assert(data is Dictionary, "Item has data dictionary")
		if data is Dictionary:
			_assert(String(data.get("scad_code", "")).strip_edges() == "cube([10,10,10]);", "scad_code persisted in item.data")
			_assert(String(data.get("description", "")).strip_edges() == "Test chair description", "description persisted in item.data")
			_assert(String(data.get("from_part_id", "")).strip_edges() == "part_1", "from_part_id persisted in item.data")
			_assert(String(data.get("source_url", "")).strip_edges() == "https://example.com/model.glb", "source_url persisted in item.data")
	
	var panel = pw._panels.get(item_id, null)
	_assert(panel != null and is_instance_valid(panel), "Panel created in _panels")
	
	fake_node.queue_free()
	await process_frame
	
	# TEST 2: _spawn_3d_item with catalogo_cc0 in headless (no network)
	print("\n--- TEST 2: _spawn_3d_item catalogo_cc0 headless ---")
	var cc0_item = {
		"id": "test_cc0_1",
		"type": "3d",
		"title": "CC0 Chair",
		"transform": {"pos": [0, 1.3, -1.2], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		"open": true,
		"data": {
			"kind": "chair",
			"provenance": "catalogo_cc0",
			"source_url": "https://example.invalid/model.glb",
			"fallback_kind": "cube",
		},
	}
	
	var spawned_vol = pw._spawn_3d_item(cc0_item)
	_assert(spawned_vol != null and is_instance_valid(spawned_vol), "SpatialVolume3D created")
	_assert(spawned_vol.get_meta("project_item_type", "") == "3d", "Meta project_item_type is '3d'")
	_assert(spawned_vol.get_meta("provenance", "") == "catalogo_cc0", "Meta provenance preserved")
	# In headless, no HTTPRequest should be made - just verify no crash
	print("Headless catalogo_cc0 spawn OK (no network)")
	
	spawned_vol.queue_free()
	await process_frame
	
	# TEST 3: Undo restore - hook returns true (node NOT freed)
	print("\n--- TEST 3: Undo restore with hook returning true ---")
	ws_stub._restore_hook_should_succeed = true
	ws_stub._restore_called = false
	
	var test_item = {
		"id": "test_restore_1",
		"type": "3d",
		"title": "Restore Chair",
		"transform": {"pos": [0.5, 1.3, -1.0], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		"open": true,
		"data": {
			"kind": "chair",
			"provenance": "procedural",
			"from_part_id": "orig_part_1",
		},
	}
	
	var spawned_restore = pw._spawn_3d_item(test_item)
	_assert(spawned_restore != null and is_instance_valid(spawned_restore), "Item spawned for restore test")
	var restore_item_id = "test_restore_1"
	# Manually add to _items_by_id since _spawn_3d_item doesn't do it
	pw._items_by_id[restore_item_id] = test_item
	_assert(pw._panels.has(restore_item_id), "Panel in _panels before remove")
	_assert(pw._items_by_id.has(restore_item_id), "Item in _items_by_id before remove")
	
	# Call _remove_custom_item (simulating undo)
	var remove_res = pw._remove_custom_item(restore_item_id, "")
	_assert(remove_res == true, "_remove_custom_item returns true")
	
	# Wait a frame to let any queue_free process
	await process_frame
	
	_assert(ws_stub._restore_called == true, "Hook _restore_anchored_part_to_generative was called")
	_assert(ws_stub._last_restored_item.get("id", "") == restore_item_id, "Hook received correct item")
	_assert(ws_stub._last_restored_node == spawned_restore, "Hook received correct node")
	
	# Node should NOT be freed (hook returned true)
	_assert(is_instance_valid(spawned_restore), "Node still valid after restore (not freed)")
	_assert(spawned_restore.get_parent() != null, "Node still has parent (not freed)")
	
	# But item/panel/registry should be cleaned up
	_assert(not pw._items_by_id.has(restore_item_id), "Item removed from _items_by_id")
	_assert(not pw._panels.has(restore_item_id), "Panel removed from _panels")
	_assert(not pw._registry_ids.has(restore_item_id), "Registry ID removed from _registry_ids")
	
	# Idea map node should be removed
	var idea_nodes = (pw._project.get("idea_map", {}) as Dictionary).get("nodes", [])
	var has_idea_node = false
	for n in idea_nodes:
		if n is Dictionary and String(n.get("id", "")).ends_with(restore_item_id):
			has_idea_node = true
	_assert(not has_idea_node, "Idea map node removed")
	
	# Session focus should be cleared if it was this item
	# (not tested here since we didn't set focus)
	
	# Clean up the restored node (now owned by generative)
	if is_instance_valid(spawned_restore):
		spawned_restore.queue_free()
	await process_frame
	
	# TEST 4: Undo restore - hook returns false (node IS freed)
	print("\n--- TEST 4: Undo restore with hook returning false ---")
	ws_stub._restore_hook_should_succeed = false
	ws_stub._restore_called = false
	
	var test_item2 = {
		"id": "test_restore_2",
		"type": "3d",
		"title": "Restore Chair 2",
		"transform": {"pos": [-0.5, 1.3, -1.0], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		"open": true,
		"data": {
			"kind": "cube",
			"provenance": "procedural",
			"from_part_id": "orig_part_2",
		},
	}
	
	var spawned_restore2 = pw._spawn_3d_item(test_item2)
	_assert(spawned_restore2 != null and is_instance_valid(spawned_restore2), "Item spawned for restore test 2")
	var restore_item_id2 = "test_restore_2"
	# Manually add to _items_by_id since _spawn_3d_item doesn't do it
	pw._items_by_id[restore_item_id2] = test_item2
	
	var remove_res2 = pw._remove_custom_item(restore_item_id2, "")
	_assert(remove_res2 == true, "_remove_custom_item returns true")
	
	await process_frame
	
	_assert(ws_stub._restore_called == true, "Hook was called")
	# Node SHOULD be freed when hook returns false
	_assert(not is_instance_valid(spawned_restore2), "Node freed when hook returns false")
	
	# TEST 5: Non-3D items (web/pdf/dynui) unaffected by hook
	print("\n--- TEST 5: Non-3D items unaffected ---")
	var web_item = {
		"id": "test_web_1",
		"type": "web",
		"title": "Test Web",
		"transform": {"pos": [0, 1.3, -1.5], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		"open": true,
		"data": {"url": "https://example.com"},
	}
	
	var spawned_web = pw._spawn_item_panel(web_item)
	_assert(spawned_web != null and is_instance_valid(spawned_web), "Web panel spawned")
	
	ws_stub._restore_called = false
	var remove_web = pw._remove_custom_item("test_web_1", "")
	_assert(remove_web == true, "Web item removed")
	await process_frame
	_assert(ws_stub._restore_called == false, "Hook NOT called for non-3D item")
	_assert(not is_instance_valid(spawned_web), "Web panel freed normally")
	
	# TEST 6: Redo (via _append_custom_item -> _spawn_3d_item) works
	print("\n--- TEST 6: Redo via _append_custom_item works ---")
	var redo_item = {
		"id": "test_redo_1",
		"type": "3d",
		"title": "Redo Chair",
		"transform": {"pos": [0.2, 1.3, -1.3], "rot": [0, 0, 0], "scale": [1, 1, 1]},
		"open": true,
		"data": {
			"kind": "chair",
			"provenance": "procedural",
			"from_part_id": "orig_part_3",
			"scad_code": "cube([5,5,5]);",
		},
	}
	
	var redo_panel = pw._append_custom_item(redo_item)
	_assert(redo_panel != null and is_instance_valid(redo_panel), "Redo creates panel via _append_custom_item")
	_assert(pw._items_by_id.has("test_redo_1"), "Redo item in _items_by_id")
	_assert(pw._panels.has("test_redo_1"), "Redo panel in _panels")
	
	redo_panel.queue_free()
	await process_frame
	
	# Final cleanup
	pw.close_project()
	await process_frame
	pw.queue_free()
	await process_frame
	
	print("\n=== ANCHOR FIDELITY TEST COMPLETE ===")
	if _failures.is_empty():
		print("ANCHOR_FIDELITY_TEST_OK")
		quit(0)
	else:
		printerr("ANCHOR_FIDELITY_TEST_FAILED (%d failures)" % _failures.size())
		for f in _failures:
			printerr("  - ", f)
		quit(1)