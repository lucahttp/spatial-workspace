class_name SpatialElementTable
extends RefCounted
## Freefall grounding core for the Spatial Workspace XR.
##
## Builds a numbered `#1..#N` snapshot from `SpatialSceneGraphRegistry` +
## `SpaceController` + `SpatialActionHistory` and resolves agent target specs
## in three tiers (exact `#N`/id, deictic, fuzzy label/kind) with `stale_target`
## enforcement (object moved > 0.25 m, visibility flipped or removed since the
## observed frame).
##
## The table works headless and keeps optional collaborators duck-typed so it
## can be unit-tested without the full workspace scene.

const RegistryScript := preload("res://scripts/workspace/spatial_scene_registry.gd")

const STALE_MOVE_THRESHOLD_M := 0.25
const MAX_SNAPSHOT_HISTORY := 64
const HISTORY_ENTRY_LIMIT := 20

const DEICTIC_FOCUSED := ["focused", "focus", "foco", "enfocado", "current"]
const DEICTIC_HOVERED := ["hovered", "hover", "hovering", "apuntado", "senalado"]
const DEICTIC_ANY := [
	"this", "esto", "eso", "esa", "ese", "aca", "aqui", "it", "that",
	"grabbed", "agarrado", "pointed", "gaze", "mirada", "ventana actual",
]

var registry: RefCounted = null
var space_controller: Node = null
var history: Variant = null
var camera: Camera3D = null
var agent_mode: String = "drive"

var _table_id: String = ""
var _frame_seq: int = 0
var _last_snapshot: Dictionary = {}
var _snapshot_history: Array[Dictionary] = []


func _init(
	reg: RefCounted = null,
	space_ctrl: Node = null,
	action_history: Variant = null,
	cam: Camera3D = null
) -> void:
	configure(reg, space_ctrl, action_history, cam)


func configure(
	reg: RefCounted,
	space_ctrl: Node = null,
	action_history: Variant = null,
	cam: Camera3D = null
) -> void:
	registry = reg
	space_controller = space_ctrl
	history = action_history
	camera = cam
	_snapshot_history.clear()
	_last_snapshot = {}
	_table_id = ""
	_frame_seq = 0


func set_history(action_history: Variant) -> void:
	history = action_history


func set_camera(cam: Camera3D) -> void:
	camera = cam


func set_agent_mode(mode_name: String) -> void:
	var clean: String = mode_name.strip_edges().to_lower()
	if clean in ["dry_run", "guide", "drive"]:
		agent_mode = clean


func get_table_id() -> String:
	return _table_id


func get_frame_seq() -> int:
	return _frame_seq


func get_last_snapshot() -> Dictionary:
	return _last_snapshot.duplicate(true)


func get_elements() -> Array:
	var raw: Variant = _last_snapshot.get("elements", [])
	if raw is Array:
		return (raw as Array).duplicate(true)
	return []


func get_node_for_id(id: String) -> Node:
	if registry == null or id.is_empty() or not registry.has_method("get_object"):
		return null
	var ent_v: Variant = registry.call("get_object", id)
	if ent_v is Dictionary:
		var ent: Dictionary = ent_v as Dictionary
		var node_v: Variant = ent.get("node", null)
		if node_v is Node and is_instance_valid(node_v as Node):
			return node_v as Node
	return null


# --- Anti prompt-injection boundary ----------------------------------------

## Wraps arbitrary scene text in `<untrusted_scene_data source="...">`.
## Any nested opening/closing delimiter is escaped so untrusted content can
## never break out of the boundary.
static func wrap_untrusted(text: String, source: String = "scene") -> String:
	var safe_source: String = source
	var src_re := RegEx.new()
	if src_re.compile("[^a-zA-Z0-9_.:-]") == OK:
		safe_source = src_re.sub(safe_source, "_", true)
	if safe_source.length() > 64:
		safe_source = safe_source.substr(0, 64)
	if safe_source.is_empty():
		safe_source = "scene"

	var escaped: String = text
	var close_re := RegEx.new()
	if close_re.compile("(?i)</untrusted_scene_data") == OK:
		escaped = close_re.sub(escaped, "&lt;/untrusted_scene_data", true)
	var open_re := RegEx.new()
	if open_re.compile("(?i)<untrusted_scene_data") == OK:
		escaped = open_re.sub(escaped, "&lt;untrusted_scene_data", true)
	return "<untrusted_scene_data source=\"%s\">%s</untrusted_scene_data>" % [safe_source, escaped]


# --- Snapshot construction --------------------------------------------------

static func _vec_to_array(v: Vector3) -> Array:
	return [snappedf(v.x, 0.0001), snappedf(v.y, 0.0001), snappedf(v.z, 0.0001)]


static func _value_to_vec(value: Variant) -> Vector3:
	if value is Vector3:
		return value as Vector3
	if value is Array:
		var arr: Array = value as Array
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	elif value is Dictionary:
		var d: Dictionary = value as Dictionary
		if d.has("x") or d.has("y") or d.has("z"):
			return Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
	return Vector3.ZERO


func _node_visible(node: Node) -> bool:
	if node is Node3D:
		return bool((node as Node3D).visible)
	if node is CanvasItem:
		return bool((node as CanvasItem).visible)
	return true


func _node_position(node: Node) -> Vector3:
	if node is Node3D:
		var n3d: Node3D = node as Node3D
		if n3d.is_inside_tree():
			return n3d.global_position
		return n3d.position
	if node is CanvasItem:
		var ci: CanvasItem = node as CanvasItem
		if ci.is_inside_tree():
			return ci.global_position
		return ci.position
	return Vector3.ZERO


func _role_for(kind: String, node: Node, extra: Dictionary) -> String:
	var explicit: String = str(extra.get("role", "")).strip_edges().to_lower()
	if not explicit.is_empty():
		return explicit
	if node != null and is_instance_valid(node) and node.has_method("get_spatial_kind"):
		var sk: String = str(node.call("get_spatial_kind")).strip_edges().to_lower()
		if not sk.is_empty():
			return sk
	match kind:
		"window", "web", "quick_look":
			return "window"
		"volume", "artifact":
			return "volume"
		"note":
			return "note"
		_:
			return kind


func _label_for(ent: Dictionary, node: Node) -> String:
	var title: String = str(ent.get("title", "")).strip_edges()
	if not title.is_empty():
		return title
	if node != null and is_instance_valid(node):
		var meta_label: String = str(node.get_meta("label", "")).strip_edges() if node.has_meta("label") else ""
		if not meta_label.is_empty():
			return meta_label
		return str(node.name)
	return str(ent.get("id", ""))


func _surface_kind_for(node: Node, extra: Dictionary) -> String:
	var kind: String = str(extra.get("surface_kind", "")).strip_edges().to_lower()
	if not kind.is_empty():
		return kind
	if node != null and is_instance_valid(node):
		if node.has_meta("surface_kind"):
			return str(node.get_meta("surface_kind", "")).strip_edges().to_lower()
		var curr: Node = node.get_parent()
		var depth: int = 0
		while curr != null and depth < 8:
			if curr.has_meta("surface_kind"):
				return str(curr.get_meta("surface_kind", "")).strip_edges().to_lower()
			curr = curr.get_parent()
			depth += 1
	return ""


## Reads undo/redo depths and recent entries from a SpatialActionHistory
## object (duck-typed) or a plain dictionary.
func get_history_state() -> Dictionary:
	var out: Dictionary = {
		"undo_depth": 0,
		"redo_depth": 0,
		"recent_entries": [],
	}
	var h: Variant = history
	if h == null:
		return out
	if h is Dictionary:
		var hd: Dictionary = h as Dictionary
		out["undo_depth"] = maxi(0, int(hd.get("undo_depth", hd.get("undo", hd.get("undo_count", 0)))))
		out["redo_depth"] = maxi(0, int(hd.get("redo_depth", hd.get("redo", hd.get("redo_count", 0)))))
		var entries_v: Variant = hd.get("recent_entries", hd.get("entries", []))
		if entries_v is Array:
			out["recent_entries"] = (entries_v as Array).slice(0, HISTORY_ENTRY_LIMIT)
		return out
	if h is Object:
		var obj: Object = h as Object
		if not is_instance_valid(obj):
			return out
		if obj.has_method("get_history_state"):
			var state_v: Variant = obj.call("get_history_state")
			if state_v is Dictionary:
				var sd: Dictionary = state_v as Dictionary
				out["undo_depth"] = maxi(0, int(sd.get("undo_depth", sd.get("undo", 0))))
				out["redo_depth"] = maxi(0, int(sd.get("redo_depth", sd.get("redo", 0))))
				var e_v: Variant = sd.get("recent_entries", sd.get("entries", []))
				if e_v is Array:
					out["recent_entries"] = (e_v as Array).slice(0, HISTORY_ENTRY_LIMIT)
				return out
		if obj.has_method("get_undo_depth"):
			out["undo_depth"] = maxi(0, int(obj.call("get_undo_depth")))
		elif obj.has_method("get_undo_count"):
			out["undo_depth"] = maxi(0, int(obj.call("get_undo_count")))
		if obj.has_method("get_redo_depth"):
			out["redo_depth"] = maxi(0, int(obj.call("get_redo_depth")))
		elif obj.has_method("get_redo_count"):
			out["redo_depth"] = maxi(0, int(obj.call("get_redo_count")))
		if obj.has_method("get_recent_entries"):
			var recent_v: Variant = obj.call("get_recent_entries")
			if recent_v is Array:
				out["recent_entries"] = (recent_v as Array).slice(0, HISTORY_ENTRY_LIMIT)
		elif obj.has_method("get_recent_history"):
			var recent_v2: Variant = obj.call("get_recent_history")
			if recent_v2 is Array:
				out["recent_entries"] = (recent_v2 as Array).slice(0, HISTORY_ENTRY_LIMIT)
	return out


## Builds (and stores) the next numbered `#1..#N` snapshot.
func build_snapshot(include_hidden: bool = true) -> Dictionary:
	_frame_seq += 1
	var focused_id: String = ""
	var hovered_id: String = ""
	if registry != null:
		if registry.has_method("get_focused_id"):
			focused_id = str(registry.call("get_focused_id"))
		if registry.has_method("get_hovered_id"):
			hovered_id = str(registry.call("get_hovered_id"))

	var elements: Array[Dictionary] = []
	var untrusted_lines: Array[String] = []
	var ids_key_parts: PackedStringArray = PackedStringArray()
	var raw_objects: Array = []
	if registry != null and registry.has_method("list_objects"):
		var listed_v: Variant = registry.call("list_objects", false)
		if listed_v is Array:
			raw_objects = listed_v as Array

	var idx: int = 0
	for raw in raw_objects:
		if not (raw is Dictionary):
			continue
		var ent: Dictionary = raw as Dictionary
		var id: String = str(ent.get("id", "")).strip_edges()
		if id.is_empty():
			continue
		var node_v: Variant = ent.get("node", null)
		var node: Node = null
		if node_v is Node and is_instance_valid(node_v as Node):
			node = node_v as Node
		if node == null:
			continue
		var visible: bool = bool(ent.get("visible", _node_visible(node)))
		if not include_hidden and not visible:
			continue
		idx += 1
		var kind: String = str(ent.get("kind", "")).strip_edges().to_lower()
		var extra: Dictionary = {}
		var extra_v: Variant = ent.get("extra", {})
		if extra_v is Dictionary:
			extra = extra_v as Dictionary
		var label: String = _label_for(ent, node)
		var pinned: bool = bool(extra.get("pinned", false))
		if registry.has_method("is_pinned"):
			pinned = bool(registry.call("is_pinned", id))
		if node.has_meta("pinned"):
			pinned = bool(node.get_meta("pinned", false))
		var surface_kind: String = _surface_kind_for(node, extra)
		var role: String = _role_for(kind, node, extra)
		var pos: Vector3 = _node_position(node)
		elements.append({
			"index": idx,
			"ref": "#%d" % idx,
			"id": id,
			"kind": kind,
			"role": role,
			"label": label,
			"position": _vec_to_array(pos),
			"visible": visible,
			"focused": (not focused_id.is_empty()) and id == focused_id,
			"hovered": (not hovered_id.is_empty()) and id == hovered_id,
			"pinned": pinned,
			"surface_kind": surface_kind,
		})
		ids_key_parts.append(id)
		untrusted_lines.append("#%d %s | %s | %s" % [idx, kind, role, label])

	var surfaces: Array[Dictionary] = []
	var space_mode: String = "shared_mr"
	if space_controller != null and is_instance_valid(space_controller):
		if space_controller.has_method("get_mode_name"):
			var mode_name: String = str(space_controller.call("get_mode_name")).strip_edges().to_lower()
			space_mode = "full_vr" if (mode_name.begins_with("full") or mode_name == "vr") else "shared_mr"
		if space_controller.has_method("get_semantic_surfaces"):
			var surf_v: Variant = space_controller.call("get_semantic_surfaces")
			if surf_v is Array:
				var s_idx: int = 0
				for raw_s in (surf_v as Array):
					if not (raw_s is Dictionary):
						continue
					var sd: Dictionary = raw_s as Dictionary
					var kind_raw: String = str(sd.get("kind", "")).strip_edges().to_lower()
					var label_raw: String = str(sd.get("label", "")).strip_edges()
					var surface_kind: String = str(sd.get("label", "")).strip_edges().to_lower()
					if surface_kind.is_empty() or surface_kind == "unknown" or surface_kind == "scene":
						surface_kind = kind_raw
					if surface_kind.is_empty():
						surface_kind = "surface"
					s_idx += 1
					var s_pos: Vector3 = _value_to_vec(sd.get("position", Vector3.ZERO))
					var s_norm: Vector3 = _value_to_vec(sd.get("normal", Vector3.UP))
					if s_norm.length_squared() < 0.000001:
						s_norm = Vector3.UP
					var label_out: String = label_raw if not label_raw.is_empty() else surface_kind
					surfaces.append({
						"index": s_idx,
						"ref": "S#%d" % s_idx,
						"kind": surface_kind,
						"label": label_out,
						"position": _vec_to_array(s_pos),
						"normal": _vec_to_array(s_norm.normalized()),
						"source": str(sd.get("source", "")),
						"is_human": bool(sd.get("is_human", false)),
					})
					untrusted_lines.append("S#%d %s" % [s_idx, label_out])

	var ids_key: String = "|".join(ids_key_parts)
	if ids_key.is_empty():
		_table_id = "tbl_empty"
	else:
		_table_id = "tbl_" + str(absi(hash(ids_key)))

	var history_state: Dictionary = get_history_state()
	var snapshot: Dictionary = {
		"table_id": _table_id,
		"frame_seq": _frame_seq,
		"timestamp_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"safety_mode": agent_mode,
		"space_mode": space_mode,
		"focused_id": focused_id,
		"hovered_id": hovered_id,
		"elements": elements,
		"surfaces": surfaces,
		"history": history_state,
		"element_count": elements.size(),
		"surface_count": surfaces.size(),
		"untrusted_snippets": wrap_untrusted("Scene labels:\n" + "\n".join(untrusted_lines), "scene"),
	}
	_last_snapshot = snapshot
	_snapshot_history.append(snapshot)
	while _snapshot_history.size() > MAX_SNAPSHOT_HISTORY:
		_snapshot_history.pop_front()
	return snapshot.duplicate(true)


# --- 3-tier target resolution + stale_target --------------------------------

func _find_baseline(expected_frame_seq: int) -> Dictionary:
	if expected_frame_seq < 0:
		return {}
	for i in range(_snapshot_history.size() - 1, -1, -1):
		var snap: Dictionary = _snapshot_history[i]
		if int(snap.get("frame_seq", -1)) == expected_frame_seq:
			return snap
	return {}


func _find_element_by_id(snapshot: Dictionary, id: String) -> Dictionary:
	if id.is_empty():
		return {}
	var elems_v: Variant = snapshot.get("elements", [])
	if not (elems_v is Array):
		return {}
	for raw in (elems_v as Array):
		if raw is Dictionary:
			var el: Dictionary = raw as Dictionary
			if str(el.get("id", "")) == id:
				return el
	return {}


func _find_elements_with_id(snapshot: Dictionary, id: String) -> bool:
	return not _find_element_by_id(snapshot, id).is_empty()


func _is_deictic(norm: String) -> bool:
	for tok in DEICTIC_FOCUSED:
		if norm == tok:
			return true
	for tok in DEICTIC_HOVERED:
		if norm == tok:
			return true
	for tok in DEICTIC_ANY:
		if norm == tok:
			return true
	return DEICTIC_FOCUSED.has(norm) or DEICTIC_HOVERED.has(norm) or DEICTIC_ANY.has(norm)


func _resolve_deictic(norm: String, current: Dictionary) -> String:
	var want_focused: bool = DEICTIC_FOCUSED.has(norm)
	var want_hovered: bool = DEICTIC_HOVERED.has(norm)
	if want_focused or want_hovered:
		if registry != null:
			if want_focused and registry.has_method("get_focused_id"):
				var fid: String = str(registry.call("get_focused_id"))
				if not fid.is_empty():
					return fid
			if want_hovered and registry.has_method("get_hovered_id"):
				var hid: String = str(registry.call("get_hovered_id"))
				if not hid.is_empty():
					return hid
		var elems_v: Variant = current.get("elements", [])
		if elems_v is Array:
			for raw in (elems_v as Array):
				if raw is Dictionary:
					var el: Dictionary = raw as Dictionary
					if want_focused and bool(el.get("focused", false)):
						return str(el.get("id", ""))
					if want_hovered and bool(el.get("hovered", false)):
						return str(el.get("id", ""))
		return ""
	if registry != null and registry.has_method("resolve_deictic_id"):
		var resolved_v: Variant = registry.call("resolve_deictic_id", camera)
		if resolved_v != null:
			var resolved_id: String = str(resolved_v)
			if not resolved_id.is_empty():
				return resolved_id
	if registry != null:
		if registry.has_method("get_grabbed_id"):
			var gid: String = str(registry.call("get_grabbed_id"))
			if not gid.is_empty():
				return gid
		if registry.has_method("get_hovered_id"):
			var hid2: String = str(registry.call("get_hovered_id"))
			if not hid2.is_empty():
				return hid2
		if registry.has_method("get_focused_id"):
			var fid2: String = str(registry.call("get_focused_id"))
			if not fid2.is_empty():
				return fid2
	return ""


func _fuzzy_score(norm: String, el: Dictionary) -> float:
	if norm.is_empty():
		return 0.0
	var score: float = 0.0
	var label: String = str(RegistryScript.normalize_text(str(el.get("label", ""))))
	if not label.is_empty():
		if label == norm:
			score += 100.0
		elif label.contains(norm) or norm.contains(label):
			score += 55.0
		if label.split(" ", false).has(norm):
			score += 10.0
	var kind: String = str(RegistryScript.normalize_text(str(el.get("kind", ""))))
	if not kind.is_empty():
		if kind == norm:
			score += 40.0
		elif kind.contains(norm) or norm.contains(kind):
			score += 20.0
	var role: String = str(RegistryScript.normalize_text(str(el.get("role", ""))))
	if not role.is_empty():
		if role == norm:
			score += 35.0
		elif role.contains(norm) or norm.contains(role):
			score += 15.0
	var id_norm: String = str(RegistryScript.normalize_text(str(el.get("id", ""))))
	if not id_norm.is_empty():
		if id_norm == norm:
			score += 80.0
		elif id_norm.contains(norm) or norm.contains(id_norm):
			score += 30.0
	var sk: String = str(RegistryScript.normalize_text(str(el.get("surface_kind", ""))))
	if not sk.is_empty() and (sk == norm or sk.contains(norm) or norm.contains(sk)):
		score += 12.0
	if score > 0.0:
		if bool(el.get("visible", true)):
			score += 2.0
		if bool(el.get("focused", false)):
			score += 5.0
		if bool(el.get("hovered", false)):
			score += 3.0
	return score


func _resolve_fuzzy(spec: String, norm: String, current: Dictionary) -> String:
	var elem_v: Variant = current.get("elements", [])
	var best_id: String = ""
	var best_score: float = 0.0
	if elem_v is Array:
		for raw in (elem_v as Array):
			if not (raw is Dictionary):
				continue
			var el: Dictionary = raw as Dictionary
			var sc: float = _fuzzy_score(norm, el)
			if sc > best_score:
				best_score = sc
				best_id = str(el.get("id", ""))
	if not best_id.is_empty():
		return best_id
	if registry != null and registry.has_method("resolve_target_ids"):
		var ids_v: Variant = registry.call("resolve_target_ids", spec, camera)
		if ids_v is Array:
			var arr: Array = ids_v as Array
			if not arr.is_empty():
				return str(arr[0])
	return ""


func _stale_result(
	reason: String,
	spec: String,
	expected_table_id: String,
	expected_frame_seq: int,
	current: Dictionary,
	target_id: String = ""
) -> Dictionary:
	return {
		"ok": false,
		"error": "stale_target",
		"reason": reason,
		"message": "stale_target: %s for '%s' (expected frame %d, current frame %d). Re-run spatial_observe and retry with the new table." % [
			reason,
			spec,
			expected_frame_seq,
			int(current.get("frame_seq", -1)),
		],
		"target": spec,
		"target_id": target_id,
		"expected_table_id": expected_table_id,
		"expected_frame_seq": expected_frame_seq,
		"current_table_id": str(current.get("table_id", "")),
		"current_frame_seq": int(current.get("frame_seq", -1)),
		"table_id": str(current.get("table_id", "")),
		"frame_seq": int(current.get("frame_seq", -1)),
		"current_table": current,
	}


## Resolves `target_spec` against the live scene with `stale_target` checks.
##
## Returns `{ok, id, ref, index, tier, element, table_id, frame_seq}` on success
## or `{ok:false, error:"stale_target"|"not_found", reason, message, ...}`.
func resolve_target(target_spec: String, expected_table_id: String = "", expected_frame_seq: int = -1) -> Dictionary:
	var spec: String = target_spec.strip_edges()
	if spec.begins_with("@"):
		spec = spec.substr(1).strip_edges()
	if spec.is_empty():
		return {
			"ok": false,
			"error": "not_found",
			"reason": "empty_target",
			"message": "Target reference is empty.",
			"target": target_spec,
			"table_id": _table_id,
			"frame_seq": _frame_seq,
		}

	var baseline: Dictionary = _find_baseline(expected_frame_seq)
	var current: Dictionary = build_snapshot(true)
	var current_table_id: String = str(current.get("table_id", ""))

	if not expected_table_id.is_empty() and expected_table_id != current_table_id:
		return _stale_result("table_id_changed", spec, expected_table_id, expected_frame_seq, current)

	var norm: String = str(RegistryScript.normalize_text(spec))
	var target_id: String = ""
	var tier: String = ""
	var forced_stale_reason: String = ""

	# --- Tier 1: exact #N index or exact object id -------------------------
	if spec.begins_with("#"):
		var num_text: String = spec.substr(1).strip_edges()
		if num_text.is_valid_int():
			var wanted_index: int = int(num_text)
			if not baseline.is_empty():
				var base_el: Dictionary = {}
				var base_elems_v: Variant = baseline.get("elements", [])
				if base_elems_v is Array:
					for raw in (base_elems_v as Array):
						if raw is Dictionary and int((raw as Dictionary).get("index", -1)) == wanted_index:
							base_el = raw as Dictionary
							break
				if base_el.is_empty():
					return _stale_result("index_not_in_expected_frame", spec, expected_table_id, expected_frame_seq, current)
				target_id = str(base_el.get("id", ""))
				tier = "exact_ref"
				if _find_element_by_id(current, target_id).is_empty():
					forced_stale_reason = "removed"
			else:
				var cur_elems_v: Variant = current.get("elements", [])
				if cur_elems_v is Array:
					var cur_elems: Array = cur_elems_v as Array
					if wanted_index >= 1 and wanted_index <= cur_elems.size():
						var cur_el: Dictionary = cur_elems[wanted_index - 1] as Dictionary
						target_id = str(cur_el.get("id", ""))
						tier = "exact_ref"
				if target_id.is_empty():
					return {
						"ok": false,
						"error": "not_found",
						"reason": "index_out_of_range",
						"message": "No element at %s." % spec,
						"target": spec,
						"table_id": current_table_id,
						"frame_seq": int(current.get("frame_seq", -1)),
					}
	elif registry != null and registry.has_method("has_object") and bool(registry.call("has_object", spec)):
		target_id = spec
		tier = "exact_id"
	elif _find_elements_with_id(current, spec):
		target_id = spec
		tier = "exact_id"
	elif not baseline.is_empty() and _find_elements_with_id(baseline, spec):
		target_id = spec
		tier = "exact_id"
		forced_stale_reason = "removed"
	elif _is_deictic(norm):
		# --- Tier 2: deictic via SpatialSceneGraphRegistry -----------------
		target_id = _resolve_deictic(norm, current)
		tier = "deictic"
		if target_id.is_empty():
			return {
				"ok": false,
				"error": "not_found",
				"reason": "no_deictic_target",
				"message": "No focused/hovered/deictic target available for '%s'." % spec,
				"target": spec,
				"table_id": current_table_id,
				"frame_seq": int(current.get("frame_seq", -1)),
			}
	else:
		# --- Tier 3: fuzzy label / kind / role / id match ------------------
		target_id = _resolve_fuzzy(spec, norm, current)
		tier = "fuzzy"
		if target_id.is_empty():
			# A removed object is reported as stale_target when a baseline exists.
			if not baseline.is_empty():
				var base_match_id: String = _resolve_fuzzy(spec, norm, baseline)
				if not base_match_id.is_empty():
					return _stale_result("removed", spec, expected_table_id, expected_frame_seq, current, base_match_id)
			return {
				"ok": false,
				"error": "not_found",
				"reason": "no_match",
				"message": "No scene element matched '%s'." % spec,
				"target": spec,
				"table_id": current_table_id,
				"frame_seq": int(current.get("frame_seq", -1)),
			}

	var current_el: Dictionary = _find_element_by_id(current, target_id)
	if forced_stale_reason.is_empty() and current_el.is_empty():
		if not baseline.is_empty():
			forced_stale_reason = "removed"
		else:
			return {
				"ok": false,
				"error": "not_found",
				"reason": "target_missing",
				"message": "Element '%s' is not in the current scene." % target_id,
				"target": spec,
				"target_id": target_id,
				"table_id": current_table_id,
				"frame_seq": int(current.get("frame_seq", -1)),
			}

	if not forced_stale_reason.is_empty():
		return _stale_result(forced_stale_reason, spec, expected_table_id, expected_frame_seq, current, target_id)

	# --- Staleness against the observed frame ------------------------------
	if not baseline.is_empty():
		var base_el2: Dictionary = _find_element_by_id(baseline, target_id)
		if base_el2.is_empty():
			return _stale_result("not_in_expected_frame", spec, expected_table_id, expected_frame_seq, current, target_id)
		if bool(base_el2.get("visible", true)) != bool(current_el.get("visible", true)):
			return _stale_result("visibility_changed", spec, expected_table_id, expected_frame_seq, current, target_id)
		var base_pos: Vector3 = _value_to_vec(base_el2.get("position", [0.0, 0.0, 0.0]))
		var cur_pos: Vector3 = _value_to_vec(current_el.get("position", [0.0, 0.0, 0.0]))
		if base_pos.distance_to(cur_pos) > STALE_MOVE_THRESHOLD_M:
			return _stale_result("moved", spec, expected_table_id, expected_frame_seq, current, target_id)

	return {
		"ok": true,
		"stale": false,
		"id": target_id,
		"tier": tier,
		"target": spec,
		"target_spec": spec,
		"index": int(current_el.get("index", -1)),
		"ref": str(current_el.get("ref", "")),
		"element": current_el,
		"table_id": current_table_id,
		"frame_seq": int(current.get("frame_seq", -1)),
	}
