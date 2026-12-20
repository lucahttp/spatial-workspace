class_name SpatialActionHistory
extends RefCounted
## Bounded undo/redo history for spatial workspace actions.
##
## Entries carry lightweight UI-safe summaries plus undo/redo callbacks and
## before/after snapshots so hand, voice, OpenCode MCP and system actions can
## all share one reliable history stack.

signal history_changed(undo_depth: int, redo_depth: int, recent_entries: Array)

const MAX_HISTORY := 40
const VALID_ACTORS: Array[String] = ["hand", "voice", "opencode_mcp", "system"]

var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _next_id: int = 1


## Records a completed action on top of the undo stack, clears the redo stack
## and returns the new entry id. [param meta] may carry before_snapshot,
## after_snapshot and any extra feedback fields.
func record_action(
	actor: String,
	label: String,
	undo_cb: Callable,
	redo_cb: Callable = Callable(),
	meta: Dictionary = {}
) -> int:
	var entry_id: int = _next_id
	_next_id += 1
	var normalized_actor: String = actor.strip_edges().to_lower()
	if not VALID_ACTORS.has(normalized_actor):
		normalized_actor = "system"
	var entry: Dictionary = meta.duplicate()
	entry["id"] = entry_id
	entry["timestamp_ms"] = Time.get_ticks_msec()
	entry["actor"] = normalized_actor
	entry["label"] = label
	entry["undo_cb"] = undo_cb
	entry["redo_cb"] = redo_cb
	var before_var: Variant = meta.get("before_snapshot", null)
	var before_snapshot: Dictionary = {}
	if before_var is Dictionary:
		before_snapshot = (before_var as Dictionary).duplicate(true)
	entry["before_snapshot"] = before_snapshot
	var after_var: Variant = meta.get("after_snapshot", null)
	var after_snapshot: Dictionary = {}
	if after_var is Dictionary:
		after_snapshot = (after_var as Dictionary).duplicate(true)
	entry["after_snapshot"] = after_snapshot
	_undo_stack.append(entry)
	while _undo_stack.size() > MAX_HISTORY:
		_undo_stack.pop_front()
	_redo_stack.clear()
	_emit_changed()
	return entry_id


## Pops the newest undo entry, invokes its undo callback when valid, moves it
## onto the redo stack and notifies listeners.
func undo() -> Dictionary:
	if _undo_stack.is_empty():
		return {"ok": false, "entry": {}, "label": "", "actor": ""}
	var entry: Dictionary = _undo_stack.pop_back()
	_invoke_callback(entry, "undo_cb")
	_redo_stack.append(entry)
	while _redo_stack.size() > MAX_HISTORY:
		_redo_stack.pop_front()
	_emit_changed()
	return {
		"ok": true,
		"entry": entry.duplicate(),
		"label": String(entry.get("label", "")),
		"actor": String(entry.get("actor", "")),
	}


## Pops the newest redo entry, invokes its redo callback when valid, moves it
## back onto the undo stack and notifies listeners.
func redo() -> Dictionary:
	if _redo_stack.is_empty():
		return {"ok": false, "entry": {}, "label": "", "actor": ""}
	var entry: Dictionary = _redo_stack.pop_back()
	_invoke_callback(entry, "redo_cb")
	_undo_stack.append(entry)
	while _undo_stack.size() > MAX_HISTORY:
		_undo_stack.pop_front()
	_emit_changed()
	return {
		"ok": true,
		"entry": entry.duplicate(),
		"label": String(entry.get("label", "")),
		"actor": String(entry.get("actor", "")),
	}


## Clears both stacks and broadcasts an empty history snapshot.
func clear() -> void:
	_undo_stack.clear()
	_redo_stack.clear()
	_emit_changed()


func get_undo_depth() -> int:
	return _undo_stack.size()


func get_redo_depth() -> int:
	return _redo_stack.size()


## Lightweight UI-safe summaries ordered newest first.
func get_recent_entries(limit: int = 5) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if limit <= 0:
		return out
	var combined: Array[Dictionary] = []
	for i in range(_undo_stack.size() - 1, -1, -1):
		combined.append(_make_summary(_undo_stack[i], "undo"))
	for i in range(_redo_stack.size() - 1, -1, -1):
		combined.append(_make_summary(_redo_stack[i], "redo"))
	combined.sort_custom(_summary_newer_first)
	var take: int = mini(limit, combined.size())
	for i in range(take):
		out.append(combined[i])
	return out


func get_status() -> Dictionary:
	var recent: Array[Dictionary] = get_recent_entries(5)
	return {
		"undo_depth": _undo_stack.size(),
		"redo_depth": _redo_stack.size(),
		"can_undo": not _undo_stack.is_empty(),
		"can_redo": not _redo_stack.is_empty(),
		"max_history": MAX_HISTORY,
		"recent_entries": recent,
	}


func _emit_changed() -> void:
	history_changed.emit(get_undo_depth(), get_redo_depth(), get_recent_entries(5))


func _invoke_callback(entry: Dictionary, callback_key: String) -> void:
	var cb_var: Variant = entry.get(callback_key, null)
	if not (cb_var is Callable):
		return
	var cb: Callable = cb_var
	if cb.is_valid():
		cb.call()


func _make_summary(entry: Dictionary, stack_name: String) -> Dictionary:
	return {
		"id": int(entry.get("id", 0)),
		"actor": String(entry.get("actor", "system")),
		"label": String(entry.get("label", "")),
		"timestamp_ms": int(entry.get("timestamp_ms", 0)),
		"stack": stack_name,
	}


static func _summary_newer_first(a: Dictionary, b: Dictionary) -> bool:
	var ts_a: int = int(a.get("timestamp_ms", 0))
	var ts_b: int = int(b.get("timestamp_ms", 0))
	if ts_a != ts_b:
		return ts_a > ts_b
	return int(a.get("id", 0)) > int(b.get("id", 0))
