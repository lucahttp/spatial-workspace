class_name SpatialSceneGraphRegistry
extends RefCounted

const VALID_KINDS := ["window", "volume", "note", "artifact", "web", "quick_look"]
const DEICTIC_TOKENS := ["this", "esto", "eso", "esa", "ese", "aca", "aqui", "pointed", "hovered", "gaze", "focused", "current", "ventana actual"]
const QUANTIFIER_ALL := ["all", "todo", "todas", "todos"]
const QUANTIFIER_WINDOWS := ["windows", "ventanas"]
const QUANTIFIER_VOLUMES := ["volumes", "volumenes"]
const QUANTIFIER_NOTES := ["notes", "notas"]
const QUANTIFIER_WEB := ["web"]

## T7 — Temporal multimodal deixis + hand-first arbitration.
const DEICTIC_HARD_WINDOW_MS := 350
const DEICTIC_EXTENDED_BEFORE_MS := 700
const DEICTIC_EXTENDED_AFTER_MS := 900
const POINTER_HISTORY_KEEP_MS := 1500
const CONE_RAY_ENTER_DEG := 6.0
const CONE_RAY_EXIT_DEG := 12.0
const CONE_GAZE_ENTER_DEG := 8.0
const CONE_GAZE_EXIT_DEG := 14.0
const DWELL_BONUS_MS := 120
const SCORE_AUTO_THRESHOLD := 0.72
const SCORE_PREVIEW_THRESHOLD := 0.45
const DIVERGENCE_THRESHOLD_DEG := 18.0
const COMPACT_CONTEXT_MAX_OBJECTS := 12
const COMPACT_CONTEXT_MAX_SURFACES := 6

const ALIAS_MAP := {
	"codigo": ["studio"],
	"code": ["studio"],
	"studio": ["codigo"],
	"preview": ["navegador", "browser"],
	"navegador": ["preview", "browser"],
	"browser": ["preview", "navegador"],
	"transcripcion": ["voz"],
	"voice": ["transcripcion"],
	"orquestador": ["hub"],
	"hub": ["orquestador"],
	"spatial lab": ["escaneo"],
	"escaneo": ["spatial lab"],
}

var _objects: Dictionary = {}
var _focused_id: String = ""
var _hovered_id: String = ""
var _grabbed_id: String = ""
var _pointer_samples: Array[Dictionary] = []


static func normalize_text(text: String) -> String:
	var s: String = text.strip_edges().to_lower()
	var pairs := [
		["á", "a"], ["à", "a"], ["ä", "a"], ["â", "a"],
		["é", "e"], ["è", "e"], ["ë", "e"], ["ê", "e"],
		["í", "i"], ["ì", "i"], ["ï", "i"], ["î", "i"],
		["ó", "o"], ["ò", "o"], ["ö", "o"], ["ô", "o"],
		["ú", "u"], ["ù", "u"], ["ü", "u"], ["û", "u"],
		["ñ", "n"],
		["¿", " "], ["?", " "], ["¡", " "], ["!", " "], [";", " "],
	]
	for p in pairs:
		s = s.replace(str(p[0]), str(p[1]))
	while s.contains("  "):
		s = s.replace("  ", " ")
	return s.strip_edges()


func _prune_freed() -> void:
	var to_remove: PackedStringArray = PackedStringArray()
	for id in _objects:
		var ent: Dictionary = _objects[id] as Dictionary
		var n: Node = ent.get("node", null)
		if not is_instance_valid(n):
			to_remove.append(id)
	for id in to_remove:
		_objects.erase(id)
		if _focused_id == id:
			_focused_id = ""
		if _hovered_id == id:
			_hovered_id = ""
		if _grabbed_id == id:
			_grabbed_id = ""


func register_object(id: String, node: Node3D, kind: String, title: String, aliases: Array = [], extra: Dictionary = {}) -> void:
	if not VALID_KINDS.has(kind):
		push_error("SpatialSceneGraphRegistry: invalid kind '%s'" % kind)
		return
	if not is_instance_valid(node):
		push_error("SpatialSceneGraphRegistry: invalid node for id '%s'" % id)
		return
	var safe_aliases: PackedStringArray = PackedStringArray()
	for a in aliases:
		var s: String = str(a)
		if not s.is_empty():
			safe_aliases.append(s)
	_objects[id] = {
		"id": id,
		"node": node,
		"kind": kind,
		"title": title,
		"aliases": safe_aliases,
		"extra": extra.duplicate(true),
	}


func unregister_object(id: String) -> void:
	if _focused_id == id:
		_focused_id = ""
	if _hovered_id == id:
		_hovered_id = ""
	if _grabbed_id == id:
		_grabbed_id = ""
	_objects.erase(id)


func get_object(id: String) -> Dictionary:
	_prune_freed()
	if _objects.has(id):
		return (_objects[id] as Dictionary).duplicate(true)
	return {}


func get_node_id(node: Node) -> String:
	if node == null:
		return ""
	_prune_freed()
	var curr: Node = node
	while curr != null:
		for id in _objects:
			var ent: Dictionary = _objects[id] as Dictionary
			if ent.get("node", null) == curr:
				return id
		curr = curr.get_parent()
	return ""


func has_object(id: String) -> bool:
	_prune_freed()
	return _objects.has(id)


func list_objects(only_visible: bool = false) -> Array[Dictionary]:
	_prune_freed()
	var out: Array[Dictionary] = []
	for id in _objects:
		var ent: Dictionary = (_objects[id] as Dictionary).duplicate(true)
		var n: Node = ent.get("node", null)
		if is_instance_valid(n):
			var visible: bool = true
			if n is CanvasItem:
				visible = bool(n.visible)
			elif n is Node3D:
				visible = bool(n.visible)
			if not only_visible or visible:
				ent["visible"] = visible
				out.append(ent)
	return out


func get_all_objects() -> Array[Dictionary]:
	return list_objects(false)


func set_focused(id: String) -> void:
	_focused_id = id


func get_focused_id() -> String:
	_prune_freed()
	if not _objects.has(_focused_id):
		_focused_id = ""
	return _focused_id


func set_hovered(id: String) -> void:
	_hovered_id = id


func get_hovered_id() -> String:
	_prune_freed()
	if not _objects.has(_hovered_id):
		_hovered_id = ""
	return _hovered_id


func set_grabbed(id: String) -> void:
	_grabbed_id = id


func get_grabbed_id() -> String:
	_prune_freed()
	if not _objects.has(_grabbed_id):
		_grabbed_id = ""
	return _grabbed_id


func _dot_angle(a: Vector3, b: Vector3) -> float:
	var dp: float = a.normalized().dot(b.normalized())
	return rad_to_deg(acos(clampf(dp, -1.0, 1.0)))


func compute_gaze_target(camera: Camera3D, cone_deg: float = 14.0) -> String:
	_prune_freed()
	if not is_instance_valid(camera):
		return ""
	var cam_pos: Vector3 = camera.global_position
	var forward: Vector3 = -camera.global_basis.z
	var best_id: String = ""
	var best_dist: float = INF
	for id in _objects:
		var ent: Dictionary = _objects[id] as Dictionary
		var n: Node = ent.get("node", null)
		if not (n is Node3D) or not n.visible:
			continue
		var n3d: Node3D = n as Node3D
		var to_obj: Vector3 = n3d.global_position - cam_pos
		var dist: float = to_obj.length()
		if dist < 0.001:
			continue
		var angle: float = _dot_angle(forward, to_obj)
		if angle > cone_deg:
			continue
		if dist < best_dist:
			best_dist = dist
			best_id = id
	return best_id


func resolve_deictic_id(camera: Camera3D = null) -> String:
	_prune_freed()
	var gid: String = get_grabbed_id()
	if not gid.is_empty():
		return gid
	var hid: String = get_hovered_id()
	if not hid.is_empty():
		return hid
	if is_instance_valid(camera):
		var gaze: String = compute_gaze_target(camera)
		if not gaze.is_empty():
			return gaze
	var fid: String = get_focused_id()
	if not fid.is_empty():
		return fid
	return ""


func _matches_token(id: String, ent: Dictionary, norm: String, depth: int = 0) -> bool:
	if id == norm:
		return true
	if id.contains(norm) or norm.contains(id):
		return true
	var title: String = normalize_text(str(ent.get("title", "")))
	if title == norm or title.contains(norm) or norm.contains(title):
		return true
	var aliases: PackedStringArray = ent.get("aliases", PackedStringArray())
	for a in aliases:
		var anorm: String = normalize_text(a)
		if anorm == norm or anorm.contains(norm) or norm.contains(anorm):
			return true
	# Alias expansion is bounded: `studio <-> codigo` (and friends) are mutual,
	# so unbounded recursion used to blow the GDScript stack on every lookup
	# that reached a non-matching object.
	if depth < 4 and ALIAS_MAP.has(norm):
		var expanded: PackedStringArray = ALIAS_MAP[norm]
		for x in expanded:
			if _matches_token(id, ent, normalize_text(x), depth + 1):
				return true
	if ALIAS_MAP.has(id):
		for x in ALIAS_MAP[id]:
			if normalize_text(x) == norm or normalize_text(x).contains(norm) or norm.contains(normalize_text(x)):
				return true
	return false


func _contains_token(haystack: String, needle: String) -> bool:
	if needle.is_empty() or haystack.is_empty():
		return false
	if haystack == needle:
		return true
	var idx: int = haystack.find(needle)
	while idx >= 0:
		var end_idx: int = idx + needle.length()
		var before_ok: bool = idx == 0 or haystack[idx - 1] == " "
		var after_ok: bool = end_idx >= haystack.length() or haystack[end_idx] == " "
		if before_ok and after_ok:
			return true
		idx = haystack.find(needle, idx + 1)
	return false


func resolve_target_ids(target_ref: String, camera: Camera3D = null) -> Array[String]:
	_prune_freed()
	var norm: String = normalize_text(target_ref)
	if norm.is_empty():
		var deictic: String = resolve_deictic_id(camera)
		if not deictic.is_empty():
			return [deictic]
		return []
	for tok in DEICTIC_TOKENS:
		if norm == tok or _contains_token(norm, tok):
			var deictic: String = resolve_deictic_id(camera)
			if not deictic.is_empty():
				return [deictic]
			return []
	for q in QUANTIFIER_ALL:
		if norm == q or _contains_token(norm, q):
			var out: Array[String] = []
			for id in _objects:
				var ent: Dictionary = _objects[id] as Dictionary
				var n: Node = ent.get("node", null)
				if is_instance_valid(n) and n is Node3D and bool(n.visible):
					out.append(id)
			return out
	for q in QUANTIFIER_WINDOWS:
		if norm == q or norm.contains(q):
			var out: Array[String] = []
			for id in _objects:
				var ent: Dictionary = _objects[id] as Dictionary
				var n: Node = ent.get("node", null)
				if is_instance_valid(n) and n is Node3D and bool(n.visible) and str(ent.get("kind", "")) == "window":
					out.append(id)
			return out
	for q in QUANTIFIER_VOLUMES:
		if norm == q or norm.contains(q):
			var out: Array[String] = []
			for id in _objects:
				var ent: Dictionary = _objects[id] as Dictionary
				var n: Node = ent.get("node", null)
				if is_instance_valid(n) and n is Node3D and bool(n.visible) and str(ent.get("kind", "")) == "volume":
					out.append(id)
			return out
	for q in QUANTIFIER_NOTES:
		if norm == q or norm.contains(q):
			var out: Array[String] = []
			for id in _objects:
				var ent: Dictionary = _objects[id] as Dictionary
				var n: Node = ent.get("node", null)
				if is_instance_valid(n) and n is Node3D and bool(n.visible) and str(ent.get("kind", "")) == "note":
					out.append(id)
			return out
	for q in QUANTIFIER_WEB:
		if norm == q or (norm.contains(q) and not norm.contains("except") and not norm.contains("menos")):
			var out: Array[String] = []
			for id in _objects:
				var ent: Dictionary = _objects[id] as Dictionary
				var n: Node = ent.get("node", null)
				if is_instance_valid(n) and n is Node3D and bool(n.visible) and str(ent.get("kind", "")) == "web":
					out.append(id)
			return out
	if norm.begins_with("all_except:") or norm.begins_with("todo menos:") or norm.begins_with("todas menos:"):
		var except_id: String = ""
		if norm.begins_with("all_except:"):
			except_id = normalize_text(norm.substr("all_except:".length()).strip_edges())
		else:
			var idx: int = norm.find(":")
			if idx >= 0:
				except_id = normalize_text(norm.substr(idx + 1).strip_edges())
		var resolved_except: Array[String] = resolve_target_ids(except_id, camera)
		var except_set: Dictionary = {}
		for eid in resolved_except:
			except_set[eid] = true
		var out: Array[String] = []
		for id in _objects:
			if except_set.has(id):
				continue
			var ent: Dictionary = _objects[id] as Dictionary
			var n: Node = ent.get("node", null)
			if is_instance_valid(n) and n is Node3D and bool(n.visible):
				out.append(id)
		return out
	var out: Array[String] = []
	for id in _objects:
		var ent: Dictionary = _objects[id] as Dictionary
		var n: Node = ent.get("node", null)
		if is_instance_valid(n) and n is Node3D and bool(n.visible) and _matches_token(normalize_text(id), ent, norm):
			out.append(id)
	return out


func _classify_slot(delta: Vector3, forward: Vector3, right: Vector3, up: Vector3 = Vector3.UP) -> String:
	var front: float = delta.dot(forward)
	var right_dot: float = delta.dot(right)
	var up_dot: float = delta.dot(up)
	if front < -0.2:
		return "behind"
	var raised: bool = up_dot > 0.35
	if abs(right_dot) < 0.5:
		if raised:
			return "upper_right" if right_dot >= 0.0 else "upper_left"
		return "front"
	if right_dot > 0.0:
		return "upper_right" if raised else "right"
	return "upper_left" if raised else "left"


func set_pinned(id: String, pinned: bool) -> void:
	_prune_freed()
	if not _objects.has(id):
		return
	var ent: Dictionary = _objects[id] as Dictionary
	var extra: Dictionary = ent.get("extra", {})
	extra["pinned"] = pinned
	ent["extra"] = extra
	_objects[id] = ent
	var n: Node = ent.get("node", null)
	if is_instance_valid(n) and n.has_meta("pinned"):
		n.set_meta("pinned", pinned)


func is_pinned(id: String) -> bool:
	_prune_freed()
	if not _objects.has(id):
		return false
	var ent: Dictionary = _objects[id] as Dictionary
	var extra: Dictionary = ent.get("extra", {})
	var pinned: bool = bool(extra.get("pinned", false))
	var n: Node = ent.get("node", null)
	if is_instance_valid(n) and n.has_meta("pinned"):
		pinned = bool(n.get_meta("pinned", false))
	return pinned


func build_egocentric_snapshot(camera: Camera3D = null) -> Dictionary:
	_prune_freed()
	var head_pos: Vector3
	var head_basis: Basis
	if is_instance_valid(camera):
		head_pos = camera.global_position
		head_basis = camera.global_basis
	else:
		head_pos = Vector3(0, 1.4, 0)
		head_basis = Basis.IDENTITY
	var forward: Vector3 = -head_basis.z
	var right: Vector3 = head_basis.x
	var objects: Array[Dictionary] = []
	for id in _objects:
		var ent: Dictionary = (_objects[id] as Dictionary).duplicate(true)
		var n: Node = ent.get("node", null)
		if n == null:
			continue
		var visible: bool = true
		var scale: float = 1.0
		var distance_m: float = INF
		var slot: String = "unknown"
		var extra: Dictionary = ent.get("extra", {})
		var pinned: bool = bool(extra.get("pinned", false))
		if n.has_meta("pinned"):
			pinned = bool(n.get_meta("pinned", false))
		if n is Node3D:
			var n3d: Node3D = n as Node3D
			visible = bool(n3d.visible)
			scale = n3d.scale.length() / sqrt(3.0)
			var delta: Vector3 = n3d.global_position - head_pos
			distance_m = delta.length()
			slot = _classify_slot(delta, forward, right, head_basis.y)
		elif n is CanvasItem:
			var ci: CanvasItem = n as CanvasItem
			visible = bool(ci.visible)
			scale = ci.scale.length() / sqrt(2.0)
		objects.append({
			"id": id,
			"kind": ent.get("kind", ""),
			"title": ent.get("title", ""),
			"visible": visible,
			"pinned": pinned,
			"slot": slot,
			"distance_m": distance_m,
			"scale": scale,
		})
	return {
		"focused_id": get_focused_id(),
		"hovered_id": get_hovered_id(),
		"grabbed_id": get_grabbed_id(),
		"gaze_id": compute_gaze_target(camera) if is_instance_valid(camera) else "",
		"count": objects.size(),
		"objects": objects,
	}


# --- T7: temporal pointer buffer -------------------------------------------

func get_pointer_sample_count() -> int:
	_prune_pointer_samples(Time.get_ticks_msec())
	return _pointer_samples.size()


func clear_pointer_samples() -> void:
	_pointer_samples.clear()


## Records one pointer sample. Objects registered in the graph become
## `object`, room surfaces become `surface` and anything else stays a `point`.
func record_pointer_sample(hand: int, collider: Object, hit_pos: Vector3, hit_normal: Vector3, timestamp_ms: int = -1, surface_kind: String = "") -> void:
	var ts: int = timestamp_ms
	if ts < 0:
		ts = Time.get_ticks_msec()
	_prune_freed()
	var kind: String = surface_kind.strip_edges().to_lower()
	var target_type: String = "point"
	var target_id: String = ""
	var collider_instance_id: int = 0
	var node: Node = collider as Node
	if node != null and is_instance_valid(node):
		collider_instance_id = int(node.get_instance_id())
		var object_id: String = get_node_id(node)
		if not object_id.is_empty():
			target_type = "object"
			target_id = object_id
			kind = ""
		else:
			var resolved_kind: String = _surface_kind_of(node)
			if not resolved_kind.is_empty():
				target_type = "surface"
				if kind.is_empty():
					kind = resolved_kind
			elif node is CollisionObject3D:
				target_type = "surface"
				if kind.is_empty():
					kind = "physical_room_mesh"
	_pointer_samples.append({
		"ts_ms": ts,
		"hand": hand,
		"target_type": target_type,
		"id": target_id,
		"collider_id": collider_instance_id,
		"world_point": hit_pos,
		"normal": hit_normal,
		"surface_kind": kind,
	})
	_prune_pointer_samples(ts)


func _surface_kind_of(node: Node) -> String:
	var curr: Node = node
	var depth: int = 0
	while curr != null and depth < 12:
		var meta_kind: String = ""
		if curr.has_meta("surface_kind"):
			meta_kind = str(curr.get_meta("surface_kind", "")).strip_edges().to_lower()
		var meta_label: String = ""
		if curr.has_meta("semantic_label"):
			meta_label = str(curr.get_meta("semantic_label", "")).strip_edges().to_lower()
		if meta_label.is_empty() and curr.has_meta("semantic_name"):
			meta_label = str(curr.get_meta("semantic_name", "")).strip_edges().to_lower()
		if not meta_label.is_empty() and (meta_kind.is_empty() or meta_kind == "scene" or meta_kind == "unknown" or meta_kind == "keep_out"):
			return meta_label
		if not meta_kind.is_empty():
			return meta_kind
		if curr.is_in_group("semantic_room_surface"):
			return "semantic_room_surface"
		if curr.is_in_group("physical_room_mesh"):
			return "physical_room_mesh"
		curr = curr.get_parent()
		depth += 1
	return ""


func _prune_pointer_samples(now_ms: int) -> void:
	if _pointer_samples.is_empty():
		return
	var cutoff: int = now_ms - POINTER_HISTORY_KEEP_MS
	var kept: Array[Dictionary] = []
	for sample in _pointer_samples:
		if int(sample.get("ts_ms", 0)) >= cutoff:
			kept.append(sample)
	_pointer_samples = kept


func _sample_entity_key(sample: Dictionary) -> String:
	var target_id: String = str(sample.get("id", ""))
	if not target_id.is_empty():
		return "object:" + target_id
	var target_type: String = str(sample.get("target_type", "point"))
	if target_type == "surface":
		var cid: int = int(sample.get("collider_id", 0))
		if cid != 0:
			return "surface:%d" % cid
		return "surface:" + str(sample.get("surface_kind", ""))
	var wp_raw: Variant = sample.get("world_point", Vector3.ZERO)
	var wp: Vector3 = Vector3.ZERO
	if wp_raw is Vector3:
		wp = wp_raw as Vector3
	return "point:%d_%d_%d" % [int(round(wp.x * 20.0)), int(round(wp.y * 20.0)), int(round(wp.z * 20.0))]


func _recent_pointer_key(ref_ms: int) -> String:
	var best_ts: int = -1000000000
	var key: String = ""
	for sample in _pointer_samples:
		var ts: int = int(sample.get("ts_ms", 0))
		var delta: int = ts - ref_ms
		if delta < -DEICTIC_EXTENDED_BEFORE_MS or delta > DEICTIC_EXTENDED_AFTER_MS:
			continue
		if ts > best_ts:
			best_ts = ts
			key = _sample_entity_key(sample)
	return key


func _dwell_ms_for_key(key: String, ref_ms: int) -> int:
	if key.is_empty() or _pointer_samples.is_empty():
		return 0
	var stamps: Array[int] = []
	for sample in _pointer_samples:
		var ts: int = int(sample.get("ts_ms", 0))
		if ts < ref_ms - DEICTIC_EXTENDED_BEFORE_MS or ts > ref_ms + DEICTIC_HARD_WINDOW_MS:
			continue
		if _sample_entity_key(sample) != key:
			continue
		stamps.append(ts)
	if stamps.is_empty():
		return 0
	stamps.sort()
	var best: int = 0
	var run_start: int = stamps[0]
	var prev: int = stamps[0]
	for i in range(1, stamps.size()):
		var ts2: int = stamps[i]
		if ts2 - prev > 250:
			best = maxi(best, prev - run_start)
			run_start = ts2
		prev = ts2
	return maxi(best, prev - run_start)


# --- T7: multimodal deictic fusion -----------------------------------------

func _entity_record(records: Dictionary, key: String) -> Dictionary:
	if records.has(key):
		var existing: Dictionary = records[key] as Dictionary
		return existing
	var rec: Dictionary = {
		"key": key,
		"target_type": "point",
		"id": "",
		"node": null,
		"world_point": Vector3.ZERO,
		"normal": Vector3.ZERO,
		"surface_kind": "",
		"has_point": false,
		"hand_score": 0.0,
		"gaze_score": 0.0,
		"context_score": 0.0,
	}
	records[key] = rec
	return rec


func _merge_sample_into(records: Dictionary, sample: Dictionary, window_weight: float, ref_ms: int) -> void:
	var key: String = _sample_entity_key(sample)
	if key.is_empty():
		return
	var rec: Dictionary = _entity_record(records, key)
	var target_id: String = str(sample.get("id", ""))
	rec["target_type"] = str(sample.get("target_type", "point"))
	if not target_id.is_empty():
		rec["id"] = target_id
	var node: Node = null
	if not target_id.is_empty():
		var ent: Dictionary = _objects.get(target_id, {}) as Dictionary
		var raw_node: Variant = ent.get("node", null)
		if raw_node is Node:
			node = raw_node as Node
	else:
		var cid: int = int(sample.get("collider_id", 0))
		if cid != 0:
			var obj: Object = instance_from_id(cid)
			if obj is Node and is_instance_valid(obj):
				node = obj as Node
	if node != null and is_instance_valid(node):
		rec["node"] = node
	var wp_raw: Variant = sample.get("world_point", Vector3.ZERO)
	if wp_raw is Vector3:
		var wp: Vector3 = wp_raw as Vector3
		if wp.length_squared() > 0.000001:
			rec["world_point"] = wp
			rec["has_point"] = true
	var nb_raw: Variant = sample.get("normal", Vector3.ZERO)
	if nb_raw is Vector3:
		var nb: Vector3 = nb_raw as Vector3
		if nb.length_squared() > 0.000001:
			rec["normal"] = nb
	var kind: String = str(sample.get("surface_kind", ""))
	if not kind.is_empty():
		rec["surface_kind"] = kind
	var ts: int = int(sample.get("ts_ms", ref_ms))
	var dt: float = absf(float(ts - ref_ms))
	var recency: float = clampf(1.0 - dt / float(DEICTIC_EXTENDED_AFTER_MS), 0.2, 1.0)
	var candidate_hand: float = clampf(window_weight * recency, 0.0, 1.0)
	var prev_hand: float = float(rec.get("hand_score", 0.0))
	if candidate_hand >= prev_hand:
		rec["hand_score"] = candidate_hand
	else:
		rec["hand_score"] = clampf(prev_hand + 0.05, 0.0, 1.0)


func _seed_hand_ray_candidates(records: Dictionary, origin: Vector3, forward: Vector3, ref_ms: int) -> void:
	var recent_key: String = _recent_pointer_key(ref_ms)
	for id in _objects:
		var ent: Dictionary = _objects[id] as Dictionary
		var n: Node = ent.get("node", null)
		if not (n is Node3D):
			continue
		var n3d: Node3D = n as Node3D
		if not n3d.visible or not n3d.is_inside_tree():
			continue
		var to_obj: Vector3 = n3d.global_position - origin
		if to_obj.length_squared() < 0.0001:
			continue
		var key: String = "object:" + str(id)
		var limit: float = CONE_RAY_EXIT_DEG if key == recent_key else CONE_RAY_ENTER_DEG
		var angle: float = _dot_angle(forward, to_obj)
		if angle > limit:
			continue
		var rec: Dictionary = _entity_record(records, key)
		rec["target_type"] = "object"
		rec["id"] = str(id)
		rec["node"] = n
		rec["world_point"] = n3d.global_position
		rec["has_point"] = true
		var hit_score: float = 1.0 if angle <= CONE_RAY_ENTER_DEG else 0.7
		if hit_score > float(rec.get("hand_score", 0.0)):
			rec["hand_score"] = hit_score
	for key2 in records.keys():
		var rec2: Dictionary = records[key2] as Dictionary
		if str(rec2.get("target_type", "")) == "object":
			continue
		var wp_raw: Variant = rec2.get("world_point", Vector3.ZERO)
		if not (wp_raw is Vector3):
			continue
		var to_pt: Vector3 = (wp_raw as Vector3) - origin
		if to_pt.length_squared() < 0.0001:
			continue
		var limit2: float = CONE_RAY_EXIT_DEG if key2 == recent_key else CONE_RAY_ENTER_DEG
		var angle2: float = _dot_angle(forward, to_pt)
		if angle2 > limit2:
			continue
		var hit2: float = 1.0 if angle2 <= CONE_RAY_ENTER_DEG else 0.7
		if hit2 > float(rec2.get("hand_score", 0.0)):
			rec2["hand_score"] = hit2


func _seed_gaze_candidates(records: Dictionary, origin: Vector3, forward: Vector3, ref_ms: int) -> void:
	var recent_key: String = _recent_pointer_key(ref_ms)
	for id in _objects:
		var ent: Dictionary = _objects[id] as Dictionary
		var n: Node = ent.get("node", null)
		if not (n is Node3D):
			continue
		var n3d: Node3D = n as Node3D
		if not n3d.visible or not n3d.is_inside_tree():
			continue
		var to_obj: Vector3 = n3d.global_position - origin
		if to_obj.length_squared() < 0.0001:
			continue
		var key: String = "object:" + str(id)
		var limit: float = CONE_GAZE_EXIT_DEG if key == recent_key else CONE_GAZE_ENTER_DEG
		var angle: float = _dot_angle(forward, to_obj)
		if angle > limit:
			continue
		var rec: Dictionary = _entity_record(records, key)
		rec["target_type"] = "object"
		rec["id"] = str(id)
		rec["node"] = n
		rec["world_point"] = n3d.global_position
		rec["has_point"] = true
		var gaze_hit: float = 1.0 if angle <= CONE_GAZE_ENTER_DEG else 0.6
		if gaze_hit > float(rec.get("gaze_score", 0.0)):
			rec["gaze_score"] = gaze_hit
	for key2 in records.keys():
		var rec2: Dictionary = records[key2] as Dictionary
		if str(rec2.get("target_type", "")) == "object":
			continue
		var wp_raw: Variant = rec2.get("world_point", Vector3.ZERO)
		if not (wp_raw is Vector3):
			continue
		var to_pt: Vector3 = (wp_raw as Vector3) - origin
		if to_pt.length_squared() < 0.0001:
			continue
		var limit2: float = CONE_GAZE_EXIT_DEG if key2 == recent_key else CONE_GAZE_ENTER_DEG
		var angle2: float = _dot_angle(forward, to_pt)
		if angle2 > limit2:
			continue
		var gaze_hit2: float = 1.0 if angle2 <= CONE_GAZE_ENTER_DEG else 0.6
		if gaze_hit2 > float(rec2.get("gaze_score", 0.0)):
			rec2["gaze_score"] = gaze_hit2


func _apply_context_score(records: Dictionary, id: String, value: float) -> void:
	if id.is_empty() or not _objects.has(id):
		return
	var key: String = "object:" + id
	var rec: Dictionary = _entity_record(records, key)
	rec["target_type"] = "object"
	rec["id"] = id
	var ent: Dictionary = _objects[id] as Dictionary
	var n: Node = ent.get("node", null)
	if n != null and is_instance_valid(n):
		rec["node"] = n
		if n is Node3D:
			rec["world_point"] = (n as Node3D).global_position
			rec["has_point"] = true
	if value > float(rec.get("context_score", 0.0)):
		rec["context_score"] = value


func _seed_context_candidates(records: Dictionary) -> void:
	_apply_context_score(records, get_grabbed_id(), 1.0)
	_apply_context_score(records, get_hovered_id(), 0.9)
	_apply_context_score(records, get_focused_id(), 0.7)


func _score_tier(score: float) -> String:
	if score >= SCORE_AUTO_THRESHOLD:
		return "auto"
	if score >= SCORE_PREVIEW_THRESHOLD:
		return "preview"
	return "ask"


## Fuses pointer history, active hand ray, gaze and focus into one target.
## Returns `{ok, target_type, id, node, world_point, normal, surface_kind,
## score, confidence_tier, divergent, ...}`.
func resolve_deictic_target(camera: Camera3D, hand_origin: Vector3 = Vector3.ZERO, hand_dir: Vector3 = Vector3.ZERO, utterance_ms: int = -1, preferred_type: String = "any") -> Dictionary:
	_prune_freed()
	var now_ms: int = Time.get_ticks_msec()
	_prune_pointer_samples(now_ms)
	var ref_ms: int = utterance_ms
	if ref_ms < 0:
		ref_ms = now_ms
	var records: Dictionary = {}
	var hard_hits: int = 0
	for sample in _pointer_samples:
		var ts: int = int(sample.get("ts_ms", 0))
		if absi(ts - ref_ms) <= DEICTIC_HARD_WINDOW_MS:
			_merge_sample_into(records, sample, 1.0, ref_ms)
			hard_hits += 1
	var used_extended: bool = false
	if hard_hits == 0:
		for sample in _pointer_samples:
			var ts2: int = int(sample.get("ts_ms", 0))
			var delta: int = ts2 - ref_ms
			if delta >= -DEICTIC_EXTENDED_BEFORE_MS and delta <= DEICTIC_EXTENDED_AFTER_MS:
				_merge_sample_into(records, sample, 0.8, ref_ms)
				used_extended = true
	var hand_forward: Vector3 = Vector3.ZERO
	var hand_valid: bool = hand_dir.length_squared() > 0.000001
	if hand_valid:
		hand_forward = hand_dir.normalized()
		_seed_hand_ray_candidates(records, hand_origin, hand_forward, ref_ms)
	var gaze_forward: Vector3 = Vector3.ZERO
	var gaze_valid: bool = is_instance_valid(camera)
	if gaze_valid:
		var cam_basis: Basis = camera.global_basis
		gaze_forward = (-cam_basis.z).normalized()
		_seed_gaze_candidates(records, camera.global_position, gaze_forward, ref_ms)
	_seed_context_candidates(records)
	var preferred: String = preferred_type.strip_edges().to_lower()
	var best_key: String = ""
	var best_score: float = -1.0
	var pref_key: String = ""
	var pref_score: float = -1.0
	for key in records:
		var rec: Dictionary = records[key] as Dictionary
		var hand_s: float = clampf(float(rec.get("hand_score", 0.0)), 0.0, 1.0)
		var gaze_s: float = clampf(float(rec.get("gaze_score", 0.0)), 0.0, 1.0)
		var ctx_s: float = clampf(float(rec.get("context_score", 0.0)), 0.0, 1.0)
		var score: float = clampf(0.50 * hand_s + 0.30 * gaze_s + 0.20 * ctx_s, 0.0, 1.0)
		var dwell: int = _dwell_ms_for_key(key, ref_ms)
		if dwell >= DWELL_BONUS_MS:
			score = clampf(score + 0.08, 0.0, 1.0)
		rec["dwell_ms"] = dwell
		rec["score"] = score
		if score > best_score:
			best_score = score
			best_key = key
		if not preferred.is_empty() and preferred != "any" and str(rec.get("target_type", "")) == preferred:
			if score > pref_score:
				pref_score = score
				pref_key = key
	var chosen_key: String = best_key
	if not pref_key.is_empty() and pref_score > 0.0001:
		chosen_key = pref_key
	var best_type: String = "point"
	var best_id: String = ""
	var best_node: Node = null
	var best_pos: Vector3 = Vector3.ZERO
	var best_normal: Vector3 = Vector3.ZERO
	var best_surf_kind: String = ""
	var chosen_score: float = 0.0
	var dwell_ms: int = 0
	if not chosen_key.is_empty() and records.has(chosen_key):
		var chosen: Dictionary = records[chosen_key] as Dictionary
		best_type = str(chosen.get("target_type", "point"))
		best_id = str(chosen.get("id", ""))
		var raw_node: Variant = chosen.get("node", null)
		if raw_node is Node and is_instance_valid(raw_node):
			best_node = raw_node as Node
		var raw_pos: Variant = chosen.get("world_point", Vector3.ZERO)
		if raw_pos is Vector3:
			best_pos = raw_pos as Vector3
		var raw_normal: Variant = chosen.get("normal", Vector3.ZERO)
		if raw_normal is Vector3:
			best_normal = raw_normal as Vector3
		best_surf_kind = str(chosen.get("surface_kind", ""))
		chosen_score = clampf(float(chosen.get("score", 0.0)), 0.0, 1.0)
		dwell_ms = int(chosen.get("dwell_ms", 0))
	if best_pos.length_squared() < 0.000001 and best_node is Node3D:
		best_pos = (best_node as Node3D).global_position
	var best_has_point: bool = best_pos.length_squared() > 0.000001
	var divergent: bool = false
	if hand_valid and gaze_valid:
		divergent = _dot_angle(hand_forward, gaze_forward) > DIVERGENCE_THRESHOLD_DEG
	return {
		"ok": (not best_id.is_empty()) or best_has_point,
		"target_type": best_type,
		"id": best_id,
		"node": best_node,
		"world_point": best_pos,
		"normal": best_normal,
		"surface_kind": best_surf_kind,
		"score": chosen_score,
		"confidence_tier": _score_tier(chosen_score),
		"divergent": divergent,
		"dwell_ms": dwell_ms,
		"extended_window": used_extended,
		"entity_key": chosen_key,
	}


# --- T7: compact LLM context (per event, never per frame) ------------------

func _summarize_surfaces(raw_surfaces: Array, camera: Camera3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var head_pos: Vector3 = Vector3(0.0, 1.4, 0.0)
	if is_instance_valid(camera):
		head_pos = camera.global_position
	for raw in raw_surfaces:
		if out.size() >= COMPACT_CONTEXT_MAX_SURFACES:
			break
		if raw is Dictionary:
			var d: Dictionary = raw as Dictionary
			var kind_raw: Variant = d.get("kind", d.get("semantic_name", d.get("name", "")))
			var kind: String = str(kind_raw).strip_edges().to_lower()
			if kind.is_empty():
				continue
			var dist: float = -1.0
			var dist_raw: Variant = d.get("distance_m", -1.0)
			if dist_raw is float or dist_raw is int:
				dist = float(dist_raw)
			if dist < 0.0:
				var pos_raw: Variant = d.get("position", d.get("center", null))
				if pos_raw is Vector3:
					dist = (pos_raw as Vector3).distance_to(head_pos)
			out.append({"kind": kind, "dist_m": snappedf(dist, 0.01)})
		elif raw != null:
			var s: String = str(raw).strip_edges().to_lower()
			if not s.is_empty():
				out.append({"kind": s, "dist_m": -1.0})
	return out


## Compact snapshot for the LLM: max 12 visible objects, max 6 semantic
## surfaces, focus/hover ids and one summarized deictic target.
func build_compact_llm_context(camera: Camera3D = null, semantic_surfaces: Array = []) -> Dictionary:
	_prune_freed()
	var snap: Dictionary = build_egocentric_snapshot(camera)
	var collected: Array[Dictionary] = []
	var raw_objects: Array = snap.get("objects", [])
	for raw_entry in raw_objects:
		var ent: Dictionary = raw_entry as Dictionary
		if not bool(ent.get("visible", true)):
			continue
		var dist: float = -1.0
		var dist_raw: Variant = ent.get("distance_m", -1.0)
		if dist_raw is float or dist_raw is int:
			dist = float(dist_raw)
		if is_inf(dist) or is_nan(dist) or dist < 0.0:
			dist = -1.0
		collected.append({
			"id": str(ent.get("id", "")),
			"kind": str(ent.get("kind", "")),
			"slot": str(ent.get("slot", "")),
			"dist_m": snappedf(dist, 0.01),
			"pinned": bool(ent.get("pinned", false)),
			"sort_key": dist if dist >= 0.0 else 999.0,
		})
	collected.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ka: float = float(a.get("sort_key", 999.0))
		var kb: float = float(b.get("sort_key", 999.0))
		if is_equal_approx(ka, kb):
			return str(a.get("id", "")) < str(b.get("id", ""))
		return ka < kb
	)
	var objects_out: Array[Dictionary] = []
	for entry in collected:
		if objects_out.size() >= COMPACT_CONTEXT_MAX_OBJECTS:
			break
		objects_out.append({
			"id": str(entry.get("id", "")),
			"kind": str(entry.get("kind", "")),
			"slot": str(entry.get("slot", "")),
			"dist_m": float(entry.get("dist_m", -1.0)),
			"pinned": bool(entry.get("pinned", false)),
		})
	var surfaces_out: Array[Dictionary] = _summarize_surfaces(semantic_surfaces, camera)
	var deictic_raw: Dictionary = resolve_deictic_target(camera)
	var deictic: Dictionary = {
		"ok": bool(deictic_raw.get("ok", false)),
		"type": str(deictic_raw.get("target_type", "")),
		"id": str(deictic_raw.get("id", "")),
		"score": snappedf(float(deictic_raw.get("score", 0.0)), 0.01),
		"tier": str(deictic_raw.get("confidence_tier", "")),
		"divergent": bool(deictic_raw.get("divergent", false)),
	}
	var focused_id: String = str(snap.get("focused_id", ""))
	var hovered_id: String = str(snap.get("hovered_id", ""))
	var grabbed_id: String = str(snap.get("grabbed_id", ""))
	var parts: PackedStringArray = PackedStringArray()
	parts.append("objetos=%d" % objects_out.size())
	for entry in objects_out:
		parts.append("%s:%s/%s/%.2fm%s" % [
			str(entry.get("id", "")),
			str(entry.get("kind", "")),
			str(entry.get("slot", "")),
			float(entry.get("dist_m", -1.0)),
			"*" if bool(entry.get("pinned", false)) else "",
		])
	parts.append("superficies=%d" % surfaces_out.size())
	for surf in surfaces_out:
		parts.append("%s/%.2fm" % [str(surf.get("kind", "")), float(surf.get("dist_m", -1.0))])
	parts.append("foco=%s" % (focused_id if not focused_id.is_empty() else "-"))
	parts.append("hover=%s" % (hovered_id if not hovered_id.is_empty() else "-"))
	parts.append("deictic=%s/%s/%.2f/%s" % [
		str(deictic.get("type", "")),
		str(deictic.get("id", "")),
		float(deictic.get("score", 0.0)),
		str(deictic.get("tier", "")),
	])
	parts.append("divergente=%s" % ("si" if bool(deictic.get("divergent", false)) else "no"))
	return {
		"objects": objects_out,
		"surfaces": surfaces_out,
		"object_count": objects_out.size(),
		"surface_count": surfaces_out.size(),
		"focused_id": focused_id,
		"hovered_id": hovered_id,
		"grabbed_id": grabbed_id,
		"deictic": deictic,
		"text": " ".join(parts),
	}
