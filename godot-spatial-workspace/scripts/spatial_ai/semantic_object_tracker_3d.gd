class_name SemanticObjectTracker3D
extends RefCounted
## Local 3D semantic object tracker for XR detections.
##
## Pipeline:
##   1. `lift_2d_detections_to_3d`: back-projects 2D boxes through pinhole
##      intrinsics, sampling metric depth with a caller-provided Callable
##      (world physics raycast, NPU depth map, ...) or a class-size heuristic.
##   2. `update_tracks`: AB3DMOT-style 3D tracking with 3D IoU + centroid
##      distance + normalized label similarity, greedy bipartite association,
##      exponential state updates and class-aware expiration.
##   3. `reconcile_external_objects`: fuses semantic labels/relations coming
##      from OS scene capture, LAN VLM (Qwen3-VL), SpatialLM or Gemini ER 2
##      while keeping the local metric geometry authoritative.
##   4. `build_scene_graph`: object-centric spatial graph with geometric
##      relations (`on_top_of`, `under`, `next_to`, `in_front_of`).

const DEFAULT_MIN_HITS := 2
const DEFAULT_MAX_AGE_SEC := 8.0
const STATIC_MAX_AGE_SEC := 30.0

const DEFAULT_IMAGE_WIDTH: int = 640
const DEFAULT_IMAGE_HEIGHT: int = 480
const DEFAULT_FOV_DEG: float = 90.0

const ASSOC_IOU_WEIGHT: float = 0.55
const ASSOC_DIST_WEIGHT: float = 0.25
const ASSOC_LABEL_WEIGHT: float = 0.20
const ASSOC_MIN_SCORE: float = 0.22
const GATE_MIN_IOU: float = 0.04

const CENTER_GAIN_BASE: float = 0.5
const CENTER_GAIN_CONF: float = 0.25
const SIZE_GAIN: float = 0.45
const CONFIDENCE_GAIN: float = 0.65
const YAW_GAIN: float = 0.5
const VELOCITY_GAIN: float = 0.35

const STATIC_LABELS := [
	"desk", "chair", "table", "sofa", "tv", "monitor", "door", "window",
	"couch", "bed", "cabinet", "shelf", "bookshelf", "wardrobe", "dresser",
	"refrigerator", "oven", "sink", "toilet", "bench", "screen", "television",
	"dining table", "potted plant", "counter", "nightstand", "drawer",
]

const LABEL_ALIASES := {
	"dining table": "table",
	"coffee table": "table",
	"desk": "table",
	"work table": "table",
	"worktable": "table",
	"couch": "sofa",
	"settee": "sofa",
	"tv": "monitor",
	"television": "monitor",
	"screen": "monitor",
	"display": "monitor",
	"potted plant": "plant",
	"houseplant": "plant",
	"cell phone": "phone",
	"mobile phone": "phone",
	"smartphone": "phone",
	"notebook": "laptop",
	"notebook computer": "laptop",
	"bookshelf": "shelf",
	"bookcase": "shelf",
	"fridge": "refrigerator",
	"armchair": "chair",
	"stool": "chair",
	"trousers": "pants",
	"sports ball": "ball",
	"hair drier": "hair dryer",
}

const LABEL_CATEGORIES := {
	"table": "furniture", "chair": "furniture", "sofa": "furniture",
	"bed": "furniture", "cabinet": "furniture", "shelf": "furniture",
	"wardrobe": "furniture", "dresser": "furniture", "bench": "furniture",
	"counter": "furniture", "nightstand": "furniture", "drawer": "furniture",
	"door": "structure", "window": "structure", "wall": "structure", "floor": "structure",
	"monitor": "electronics", "laptop": "electronics", "keyboard": "electronics",
	"mouse": "electronics", "phone": "electronics", "remote": "electronics",
	"microwave": "electronics", "oven": "electronics", "toaster": "electronics",
	"refrigerator": "electronics", "clock": "electronics", "tv": "electronics",
	"bottle": "container", "cup": "container", "wine glass": "container",
	"bowl": "container", "vase": "container", "sink": "container", "toilet": "container",
	"person": "person", "plant": "plant",
}

const CLASS_PRIORS := {
	"person": [0.50, 1.70, 0.35],
	"chair": [0.55, 0.90, 0.55],
	"table": [1.30, 0.75, 0.80],
	"sofa": [1.80, 0.85, 0.85],
	"bed": [1.60, 0.55, 2.00],
	"monitor": [0.90, 0.55, 0.08],
	"laptop": [0.36, 0.25, 0.25],
	"keyboard": [0.45, 0.04, 0.16],
	"mouse": [0.07, 0.04, 0.11],
	"phone": [0.08, 0.16, 0.02],
	"bottle": [0.09, 0.24, 0.09],
	"cup": [0.09, 0.11, 0.09],
	"wine glass": [0.08, 0.18, 0.08],
	"bowl": [0.18, 0.09, 0.18],
	"vase": [0.16, 0.30, 0.16],
	"plant": [0.45, 0.70, 0.45],
	"backpack": [0.35, 0.45, 0.20],
	"book": [0.16, 0.23, 0.04],
	"remote": [0.05, 0.03, 0.16],
	"door": [0.95, 2.00, 0.08],
	"window": [1.30, 1.10, 0.08],
	"shelf": [0.90, 1.20, 0.35],
	"cabinet": [0.80, 0.90, 0.45],
	"refrigerator": [0.70, 1.80, 0.70],
	"vase_other": [0.20, 0.25, 0.20],
}

var min_hits: int = DEFAULT_MIN_HITS
var max_age_sec: float = DEFAULT_MAX_AGE_SEC
var static_max_age_sec: float = STATIC_MAX_AGE_SEC

var _tracks: Dictionary = {}
var _next_track_id: int = 1
var _graph_version: int = 0
var _last_camera_transform: Transform3D = Transform3D.IDENTITY
var _has_last_camera: bool = false


# --- 2D -> 3D lifting -------------------------------------------------------

func lift_2d_detections_to_3d(
	detections_2d: Array,
	camera_transform: Transform3D,
	intrinsics: Dictionary,
	depth_sampler: Callable = Callable(),
	max_depth_m: float = 5.0
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	_last_camera_transform = camera_transform
	_has_last_camera = true
	var safe_max_depth: float = maxf(0.25, max_depth_m)
	var intr: Dictionary = _parse_intrinsics(intrinsics)
	var width: int = int(intr["width"])
	var height: int = int(intr["height"])
	var fx: float = maxf(0.001, float(intr["fx"]))
	var fy: float = maxf(0.001, float(intr["fy"]))
	var cx: float = float(intr["cx"])
	var cy: float = float(intr["cy"])
	var now_ms: int = Time.get_ticks_msec()
	var origin: Vector3 = camera_transform.origin

	for item in detections_2d:
		if not (item is Dictionary):
			continue
		var det: Dictionary = item
		var bbox: Array[float] = _extract_bbox(det)
		var x1: float = bbox[0]
		var y1: float = bbox[1]
		var x2: float = bbox[2]
		var y2: float = bbox[3]

		var u_norm: float = (x1 + x2) * 0.5
		var v_norm: float = (y1 + y2) * 0.5
		var uv: Vector2 = Vector2(u_norm, v_norm)
		var px: float = u_norm * float(width)
		var py: float = v_norm * float(height)

		var dir_local: Vector3 = Vector3(
			(px - cx) / fx,
			-(py - cy) / fy,
			-1.0
		).normalized()
		var ray_dir: Vector3 = (camera_transform.basis * dir_local).normalized()
		if ray_dir.length_squared() < 0.000001:
			ray_dir = -camera_transform.basis.z.normalized()

		var depth: float = _sample_depth(depth_sampler, origin, ray_dir, uv, safe_max_depth)
		if depth <= 0.0 or not is_finite(depth):
			depth = _estimate_depth_from_prior(det, bbox, intr, safe_max_depth)
		depth = clampf(depth, 0.1, safe_max_depth)

		var center: Vector3 = origin + ray_dir * depth

		var label_raw: String = String(det.get("label", det.get("class_name", "object"))).strip_edges()
		if label_raw.is_empty():
			label_raw = "object"
		var canon: String = _canonical_label(label_raw)
		var prior: Vector3 = _get_class_prior(canon)

		var bbox_px_w: float = maxf((x2 - x1) * float(width), 1.0)
		var bbox_px_h: float = maxf((y2 - y1) * float(height), 1.0)
		var measured_w: float = bbox_px_w * depth / fx
		var measured_h: float = bbox_px_h * depth / fy
		var size_x: float = clampf(measured_w, 0.03, 4.0)
		var size_y: float = clampf(measured_h, 0.03, 4.0)
		if measured_w < 0.02:
			size_x = clampf(prior.x, 0.03, 4.0)
		if measured_h < 0.02:
			size_y = clampf(prior.y, 0.03, 4.0)
		var size_z: float = clampf(prior.z, 0.03, 3.0)
		var size: Vector3 = Vector3(size_x, size_y, size_z)

		var yaw: float = 0.0
		if det.has("yaw"):
			yaw = float(det.get("yaw", 0.0))
		elif det.has("yaw_deg"):
			yaw = deg_to_rad(float(det.get("yaw_deg", 0.0)))
		else:
			yaw = atan2(ray_dir.x, ray_dir.z)
		yaw = wrapf(yaw, -PI, PI)

		var confidence: float = clampf(float(det.get("confidence", 0.5)), 0.0, 1.0)
		var source: String = String(det.get("source", "local_yolo"))
		if source.strip_edges().is_empty():
			source = "local_yolo"
		var timestamp_ms: int = int(det.get("timestamp_ms", now_ms))

		var lifted: Dictionary = {
			"label": label_raw,
			"confidence": confidence,
			"source": source,
			"center": center,
			"position": center,
			"size": size,
			"extent": size,
			"yaw": yaw,
			"yaw_deg": rad_to_deg(yaw),
			"timestamp_ms": timestamp_ms,
			"depth": depth,
			"bbox_norm": [x1, y1, x2, y2],
			"uv": uv,
			"ray_dir": ray_dir,
			"geometry_source": "local_3d",
		}
		results.append(lifted)
	return results


# --- 3D tracking (AB3DMOT-style) -------------------------------------------

func update_tracks(observations_3d: Array, dt: float = 0.1) -> Array[Dictionary]:
	var step_dt: float = maxf(dt, 0.0)
	var now_ms: int = Time.get_ticks_msec()
	var observations: Array[Dictionary] = []
	for item in observations_3d:
		if not (item is Dictionary):
			continue
		var obs_dict: Dictionary = item
		if obs_dict.has("center") or obs_dict.has("position") or obs_dict.has("world_position"):
			observations.append(obs_dict)

	var track_ids: Array[int] = _sorted_track_ids()
	var pairs: Array[Dictionary] = []

	for oi in range(observations.size()):
		var obs: Dictionary = observations[oi]
		var obs_center: Vector3 = _obs_center(obs)
		var obs_size: Vector3 = _obs_size(obs)
		var obs_label: String = String(obs.get("label", "object"))
		for tid in track_ids:
			if not _tracks.has(tid):
				continue
			var tr: Dictionary = _tracks[tid]
			var score: float = _association_score(obs_center, obs_size, obs_label, tr)
			if score > 0.0:
				pairs.append({"oi": oi, "tid": tid, "score": score})

	pairs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: float = float(a["score"])
		var sb: float = float(b["score"])
		if absf(sa - sb) > 0.000001:
			return sa > sb
		return int(a["tid"]) < int(b["tid"])
	)

	var obs_matched: Dictionary = {}
	var track_matched: Dictionary = {}

	for pair in pairs:
		var oi: int = int(pair["oi"])
		var tid: int = int(pair["tid"])
		if obs_matched.has(oi) or track_matched.has(tid):
			continue
		if not _tracks.has(tid):
			continue
		obs_matched[oi] = tid
		track_matched[tid] = oi
		var obs: Dictionary = observations[oi]
		var tr: Dictionary = _tracks[tid]
		_apply_observation_to_track(tr, obs, step_dt, now_ms)

	for oi in range(observations.size()):
		if obs_matched.has(oi):
			continue
		var obs: Dictionary = observations[oi]
		_create_track(obs, now_ms)

	var expired: Array[int] = []
	for tid in _sorted_track_ids():
		if not _tracks.has(tid):
			continue
		var tr: Dictionary = _tracks[tid]
		if track_matched.has(tid):
			tr["age_sec"] = maxf(0.0, float(tr.get("age_sec", 0.0)) + step_dt)
			continue
		var unseen: float = maxf(0.0, float(tr.get("time_since_update", 0.0)) + step_dt)
		tr["time_since_update"] = unseen
		tr["misses"] = int(tr.get("misses", 0)) + 1
		tr["age_sec"] = maxf(0.0, float(tr.get("age_sec", 0.0)) + step_dt)
		var label: String = String(tr.get("label", "object"))
		var limit: float = static_max_age_sec if _is_static_label(label) else max_age_sec
		if unseen > limit:
			expired.append(tid)

	for tid in expired:
		_tracks.erase(tid)

	return get_confirmed_tracks()


# --- External semantic reconciliation --------------------------------------

func reconcile_external_objects(external_objects: Array, source_priority: String = "lan_vlm") -> Dictionary:
	var reconciled_count: int = 0
	var added_count: int = 0
	var updated_count: int = 0
	var used_tracks: Dictionary = {}
	var now_ms: int = Time.get_ticks_msec()

	for item in external_objects:
		if not (item is Dictionary):
			continue
		var ext: Dictionary = item
		var label_raw: String = String(ext.get("label", ext.get("semantic_label", ext.get("name", "object")))).strip_edges()
		if label_raw.is_empty():
			label_raw = "object"
		var confidence: float = clampf(float(ext.get("confidence", 0.75)), 0.0, 1.0)
		var has_pos: bool = ext.has("center") or ext.has("position") or ext.has("world_position") or ext.has("location")
		var pos: Vector3 = Vector3.ZERO
		if has_pos:
			pos = _extract_vec3(ext, ["center", "position", "world_position", "location"], Vector3.ZERO)
		var canon: String = _canonical_label(label_raw)
		var prior_size: Vector3 = _get_class_prior(canon)
		var has_size: bool = ext.has("size") or ext.has("extent") or ext.has("dimensions")
		var size: Vector3 = prior_size
		if has_size:
			size = _extract_vec3(ext, ["size", "extent", "dimensions"], prior_size)
			if size.x <= 0.005:
				size.x = prior_size.x
			if size.y <= 0.005:
				size.y = prior_size.y
			if size.z <= 0.005:
				size.z = prior_size.z
		size.x = clampf(size.x, 0.02, 8.0)
		size.y = clampf(size.y, 0.02, 6.0)
		size.z = clampf(size.z, 0.02, 8.0)

		var ext_yaw: float = 0.0
		if ext.has("yaw"):
			ext_yaw = float(ext.get("yaw", 0.0))
		elif ext.has("yaw_deg"):
			ext_yaw = deg_to_rad(float(ext.get("yaw_deg", 0.0)))
		ext_yaw = wrapf(ext_yaw, -PI, PI)

		var matched_tid: int = _find_reconcile_match(ext, label_raw, pos, has_pos, used_tracks)
		if matched_tid > 0 and _tracks.has(matched_tid):
			var tr: Dictionary = _tracks[matched_tid]
			_reconcile_track_semantics(tr, ext, label_raw, confidence, source_priority, now_ms)
			used_tracks[matched_tid] = true
			reconciled_count += 1
			updated_count += 1
		elif has_pos:
			var id: int = _next_track_id
			_next_track_id += 1
			var src: String = String(ext.get("source", source_priority))
			if src.strip_edges().is_empty():
				src = source_priority
			var track: Dictionary = {
				"id": id,
				"track_id": id,
				"label": label_raw,
				"center": pos,
				"size": size,
				"yaw": ext_yaw,
				"confidence": confidence,
				"source": src,
				"velocity": Vector3.ZERO,
				"hits": maxi(1, min_hits),
				"misses": 0,
				"time_since_update": 0.0,
				"age_sec": 0.0,
				"first_seen_ms": now_ms,
				"last_seen_ms": now_ms,
				"timestamp_ms": int(ext.get("timestamp_ms", now_ms)),
				"confirmed": true,
				"static": _is_static_label(label_raw),
				"geometry_source": source_priority,
				"label_source": source_priority,
				"label_priority": _source_priority_rank(source_priority),
			}
			var rel_v: Variant = ext.get("relations", ext.get("relationships", null))
			if rel_v is Array:
				track["external_relations"] = (rel_v as Array).duplicate(true)
			elif rel_v is Dictionary:
				track["external_relations"] = [(rel_v as Dictionary).duplicate(true)]
			var attrs_v: Variant = ext.get("attributes", null)
			if attrs_v is Dictionary:
				track["attributes"] = (attrs_v as Dictionary).duplicate(true)
			_tracks[id] = track
			used_tracks[id] = true
			reconciled_count += 1
			added_count += 1

	return {
		"reconciled_count": reconciled_count,
		"added_count": added_count,
		"updated_count": updated_count,
		"source_priority": source_priority,
	}


func _find_reconcile_match(
	ext: Dictionary,
	label_raw: String,
	pos: Vector3,
	has_pos: bool,
	used_tracks: Dictionary
) -> int:
	var ext_id: int = int(ext.get("track_id", ext.get("id", -1)))
	if ext_id > 0 and _tracks.has(ext_id) and not used_tracks.has(ext_id):
		return ext_id

	var best_id: int = -1
	var best_score: float = -1.0
	for tid in _sorted_track_ids():
		if used_tracks.has(tid):
			continue
		if not _tracks.has(tid):
			continue
		var tr: Dictionary = _tracks[tid]
		var tr_center: Vector3 = tr.get("center", Vector3.ZERO)
		var tr_size: Vector3 = tr.get("size", Vector3.ONE * 0.2)
		var sim: float = _label_similarity(label_raw, String(tr.get("label", "object")))
		if has_pos:
			var dist: float = pos.distance_to(tr_center)
			var diag: float = tr_size.length()
			var max_dist: float = maxf(0.9, diag * 1.25)
			if dist > max_dist:
				continue
			if sim <= 0.0 and dist > maxf(0.35, diag * 0.4):
				continue
			var dist_score: float = clampf(1.0 - dist / max_dist, 0.0, 1.0)
			var score: float = dist_score * 0.75 + sim * 0.25
			if score > best_score:
				best_score = score
				best_id = tid
		else:
			if sim >= 0.5 and sim > best_score:
				best_score = sim
				best_id = tid
	return best_id


func _reconcile_track_semantics(
	tr: Dictionary,
	ext: Dictionary,
	label_raw: String,
	confidence: float,
	source_priority: String,
	now_ms: int
) -> void:
	var incoming_rank: int = _source_priority_rank(source_priority)
	var existing_source: String = String(tr.get("label_source", "local"))
	var existing_rank: int = int(tr.get("label_priority", 0))
	if existing_rank <= 0 and (existing_source == "local" or existing_source.begins_with("local")):
		existing_rank = 1
	if incoming_rank <= 0:
		incoming_rank = 2

	tr["external_label"] = label_raw
	if incoming_rank >= existing_rank:
		var new_label: String = label_raw.strip_edges()
		if not new_label.is_empty():
			tr["label"] = new_label
			tr["label_source"] = source_priority
			tr["label_priority"] = incoming_rank
			tr["static"] = _is_static_label(new_label)

	var rel_v: Variant = ext.get("relations", ext.get("relationships", null))
	if rel_v != null:
		var merged: Array = []
		var old_rel_v: Variant = tr.get("external_relations", null)
		if old_rel_v is Array:
			for old_rel in (old_rel_v as Array):
				if old_rel is Dictionary:
					merged.append((old_rel as Dictionary).duplicate(true))
				else:
					merged.append(old_rel)
		if rel_v is Array:
			for rel_item in (rel_v as Array):
				if rel_item is Dictionary:
					merged.append((rel_item as Dictionary).duplicate(true))
				else:
					merged.append(rel_item)
		elif rel_v is Dictionary:
			merged.append((rel_v as Dictionary).duplicate(true))
		tr["external_relations"] = merged

	var attrs_v: Variant = ext.get("attributes", null)
	if attrs_v is Dictionary:
		var attrs: Dictionary = {}
		var old_attrs_v: Variant = tr.get("attributes", null)
		if old_attrs_v is Dictionary:
			var old_attrs: Dictionary = old_attrs_v
			attrs = old_attrs.duplicate(true)
		var new_attrs: Dictionary = attrs_v
		for key in new_attrs.keys():
			attrs[key] = new_attrs[key]
		tr["attributes"] = attrs

	var tr_conf: float = clampf(float(tr.get("confidence", 0.5)), 0.0, 1.0)
	if confidence > tr_conf:
		tr["confidence"] = clampf(lerpf(tr_conf, confidence, 0.3), 0.0, 1.0)
	tr["reconciled_ms"] = now_ms
	# Metric geometry (center/size/yaw) is intentionally left untouched:
	# local 3D geometry stays authoritative after reconciliation.


# --- Object-centric scene graph --------------------------------------------

func build_scene_graph() -> Dictionary:
	_graph_version += 1
	var now_ms: int = Time.get_ticks_msec()
	var confirmed: Array[Dictionary] = get_confirmed_tracks()
	var nodes: Array[Dictionary] = []
	for tr in confirmed:
		var id: int = int(tr.get("id", tr.get("track_id", 0)))
		var c: Vector3 = tr.get("center", Vector3.ZERO)
		var s: Vector3 = tr.get("size", Vector3.ONE * 0.2)
		var node: Dictionary = {
			"id": id,
			"track_id": id,
			"label": String(tr.get("label", "object")),
			"semantic_label": String(tr.get("external_label", tr.get("label", "object"))),
			"center": c,
			"position": c,
			"size": s,
			"yaw": float(tr.get("yaw", 0.0)),
			"confidence": float(tr.get("confidence", 0.5)),
			"source": String(tr.get("source", "local_yolo")),
			"hits": int(tr.get("hits", 0)),
			"static": bool(tr.get("static", false)),
		}
		nodes.append(node)

	var relations: Array[Dictionary] = []
	for i in range(nodes.size()):
		for j in range(i + 1, nodes.size()):
			var a: Dictionary = nodes[i]
			var b: Dictionary = nodes[j]
			_append_pair_relations(a, b, relations)

	return {
		"version": _graph_version,
		"nodes": nodes,
		"relations": relations,
		"timestamp_ms": now_ms,
	}


func _append_pair_relations(a: Dictionary, b: Dictionary, relations: Array[Dictionary]) -> void:
	var ca: Vector3 = a["center"]
	var sa: Vector3 = a["size"]
	var cb: Vector3 = b["center"]
	var sb: Vector3 = b["size"]
	var a_id: int = int(a["id"])
	var b_id: int = int(b["id"])
	var a_label: String = String(a["label"])
	var b_label: String = String(b["label"])

	var a_bottom: float = ca.y - sa.y * 0.5
	var a_top: float = ca.y + sa.y * 0.5
	var b_bottom: float = cb.y - sb.y * 0.5
	var b_top: float = cb.y + sb.y * 0.5

	var tol_y: float = maxf(0.12, minf(0.25, 0.08 * maxf(sa.y, sb.y) + 0.1))
	var overlap_x: float = minf(ca.x + sa.x * 0.5, cb.x + sb.x * 0.5) - maxf(ca.x - sa.x * 0.5, cb.x - sb.x * 0.5)
	var overlap_z: float = minf(ca.z + sa.z * 0.5, cb.z + sb.z * 0.5) - maxf(ca.z - sa.z * 0.5, cb.z - sb.z * 0.5)
	var horiz_overlap: bool = overlap_x > -0.05 and overlap_z > -0.05

	var a_on_b: bool = a_bottom >= b_top - tol_y and a_bottom <= b_top + tol_y * 1.6 and horiz_overlap and ca.y >= cb.y
	var b_on_a: bool = b_bottom >= a_top - tol_y and b_bottom <= a_top + tol_y * 1.6 and horiz_overlap and cb.y >= ca.y

	var stacked: bool = false
	if a_on_b and not b_on_a:
		stacked = true
		var gap: float = absf(a_bottom - b_top)
		var conf: float = clampf(1.0 - gap / maxf(tol_y * 2.5, 0.1), 0.55, 1.0)
		_add_relation(relations, a_id, a_label, b_id, b_label, "on_top_of", conf, gap)
		_add_relation(relations, b_id, b_label, a_id, a_label, "under", conf, gap)
	elif b_on_a and not a_on_b:
		stacked = true
		var gap2: float = absf(b_bottom - a_top)
		var conf2: float = clampf(1.0 - gap2 / maxf(tol_y * 2.5, 0.1), 0.55, 1.0)
		_add_relation(relations, b_id, b_label, a_id, a_label, "on_top_of", conf2, gap2)
		_add_relation(relations, a_id, a_label, b_id, b_label, "under", conf2, gap2)

	if not stacked:
		var vert_overlap: float = minf(a_top, b_top) - maxf(a_bottom, b_bottom)
		var min_h: float = maxf(minf(sa.y, sb.y), 0.05)
		if vert_overlap >= 0.15 * min_h:
			var gap_x: float = maxf(0.0, maxf(ca.x - sa.x * 0.5, cb.x - sb.x * 0.5) - minf(ca.x + sa.x * 0.5, cb.x + sb.x * 0.5))
			var gap_z: float = maxf(0.0, maxf(ca.z - sa.z * 0.5, cb.z - sb.z * 0.5) - minf(ca.z + sa.z * 0.5, cb.z + sb.z * 0.5))
			var gap_xz: float = sqrt(gap_x * gap_x + gap_z * gap_z)
			var max_extent: float = maxf(maxf(sa.x, sa.z), maxf(sb.x, sb.z))
			var next_tol: float = clampf(0.35 + max_extent * 0.2, 0.35, 0.9)
			var center_dist: float = Vector2(ca.x - cb.x, ca.z - cb.z).length()
			if gap_xz <= next_tol or center_dist <= next_tol:
				var next_conf: float = clampf(1.0 - minf(gap_xz, center_dist) / maxf(next_tol * 1.5, 0.1), 0.45, 1.0)
				var next_dist: float = center_dist
				_add_relation(relations, a_id, a_label, b_id, b_label, "next_to", next_conf, next_dist)
				_add_relation(relations, b_id, b_label, a_id, a_label, "next_to", next_conf, next_dist)

	# `in_front_of` is viewer-relative when a camera is known, otherwise it
	# falls back to the default Godot camera looking along -Z from +Z.
	if not stacked:
		var cam_pos: Vector3 = Vector3(0.0, 1.5, 5.0)
		var view_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
		if _has_last_camera:
			cam_pos = _last_camera_transform.origin
			var cam_forward: Vector3 = -_last_camera_transform.basis.z
			if cam_forward.length_squared() > 0.000001:
				view_dir = cam_forward.normalized()
		var da: float = (ca - cam_pos).dot(view_dir)
		var db: float = (cb - cam_pos).dot(view_dir)
		var margin: float = maxf(0.15, 0.15 * minf(sa.z, sb.z) + 0.05)
		if absf(da - db) > margin:
			var diff: Vector3 = ca - cb
			var along: float = diff.dot(view_dir)
			var lateral_vec: Vector3 = diff - view_dir * along
			var lateral: float = lateral_vec.length()
			var lateral_limit: float = maxf(0.5, maxf(minf(sa.x, sb.x), minf(sa.z, sb.z)) + 0.35)
			if lateral <= lateral_limit:
				var front_conf: float = clampf(1.0 - lateral / maxf(lateral_limit * 1.5, 0.1), 0.45, 1.0)
				var front_dist: float = absf(da - db)
				if da < db:
					_add_relation(relations, a_id, a_label, b_id, b_label, "in_front_of", front_conf, front_dist)
				else:
					_add_relation(relations, b_id, b_label, a_id, a_label, "in_front_of", front_conf, front_dist)


func _add_relation(
	relations: Array[Dictionary],
	subject_id: int,
	subject_label: String,
	object_id: int,
	object_label: String,
	predicate: String,
	confidence: float,
	distance: float
) -> void:
	relations.append({
		"subject": subject_id,
		"subject_id": subject_id,
		"subject_label": subject_label,
		"object": object_id,
		"object_id": object_id,
		"object_label": object_label,
		"predicate": predicate,
		"relation": predicate,
		"confidence": clampf(confidence, 0.0, 1.0),
		"distance": distance,
	})


# --- Queries & serialization ------------------------------------------------

func query_objects(query: String) -> Array[Dictionary]:
	var confirmed: Array[Dictionary] = get_confirmed_tracks()
	var q: String = query.strip_edges().to_lower()
	if q.is_empty():
		return confirmed

	var stop_words: Array[String] = [
		"where", "is", "are", "the", "a", "an", "find", "show", "me",
		"what", "which", "on", "in", "of", "my", "to", "for", "at",
		"de", "la", "el", "los", "las", "que", "hay", "donde", "esta",
	]
	var cleaned: String = q.replace(",", " ").replace("?", " ").replace(".", " ").replace("!", " ")
	var tokens: PackedStringArray = cleaned.split(" ", false)
	var meaningful: Array[String] = []
	for tok in tokens:
		var ts: String = tok.strip_edges().to_lower()
		if ts.is_empty():
			continue
		if ts in stop_words:
			continue
		meaningful.append(ts)
	var q_canon: String = _canonical_label(q)
	var out: Array[Dictionary] = []

	for tr in confirmed:
		var label: String = String(tr.get("label", "object")).to_lower()
		var canon: String = _canonical_label(label)
		var ext_label: String = String(tr.get("external_label", "")).to_lower()
		var matched: bool = false
		if label.contains(q) or q.contains(label) or canon == q_canon or canon.contains(q) or q.contains(canon):
			matched = true
		if not matched and not ext_label.is_empty():
			var ext_canon: String = _canonical_label(ext_label)
			if ext_label.contains(q) or q.contains(ext_label) or ext_canon == q_canon:
				matched = true
		if not matched and not meaningful.is_empty():
			for tok in meaningful:
				var tok_canon: String = _canonical_label(tok)
				if tok_canon == canon or canon.contains(tok_canon) or tok_canon.contains(canon):
					matched = true
					break
				if label.contains(tok) or tok.contains(label):
					matched = true
					break
				if not ext_label.is_empty():
					var ext_canon2: String = _canonical_label(ext_label)
					if ext_canon2 == tok_canon or ext_label.contains(tok):
						matched = true
						break
		if matched:
			out.append(tr)
	return out


func get_confirmed_tracks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var confirm_hits: int = maxi(1, min_hits)
	for tid in _sorted_track_ids():
		if not _tracks.has(tid):
			continue
		var tr: Dictionary = _tracks[tid]
		var hits: int = int(tr.get("hits", 0))
		var confirmed: bool = bool(tr.get("confirmed", hits >= confirm_hits))
		if confirmed and hits >= confirm_hits:
			out.append(_export_track(tr))
	return out


func get_all_tracks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for tid in _sorted_track_ids():
		if not _tracks.has(tid):
			continue
		var tr: Dictionary = _tracks[tid]
		out.append(_export_track(tr))
	return out


func serialize_tracks() -> Dictionary:
	var track_list: Array[Dictionary] = []
	for tid in _sorted_track_ids():
		if not _tracks.has(tid):
			continue
		var tr: Dictionary = _tracks[tid]
		var c: Vector3 = tr.get("center", Vector3.ZERO)
		var s: Vector3 = tr.get("size", Vector3.ONE * 0.2)
		var v: Vector3 = tr.get("velocity", Vector3.ZERO)
		var entry: Dictionary = tr.duplicate(true)
		entry["center"] = [c.x, c.y, c.z]
		entry["position"] = [c.x, c.y, c.z]
		entry["size"] = [s.x, s.y, s.z]
		entry["extent"] = [s.x, s.y, s.z]
		entry["velocity"] = [v.x, v.y, v.z]
		track_list.append(entry)
	return {
		"version": 1,
		"next_track_id": _next_track_id,
		"tracks": track_list,
		"timestamp_ms": Time.get_ticks_msec(),
	}


func deserialize_tracks(data: Dictionary) -> void:
	clear()
	var tracks_v: Variant = data.get("tracks", null)
	if not (tracks_v is Array):
		return
	var arr: Array = tracks_v
	var max_id: int = 0
	for item in arr:
		if not (item is Dictionary):
			continue
		var src: Dictionary = item
		var id: int = int(src.get("id", src.get("track_id", 0)))
		if id <= 0:
			id = _next_track_id
		if id >= _next_track_id:
			_next_track_id = id + 1
		if id > max_id:
			max_id = id
		var center: Vector3 = _to_vec3(src.get("center", src.get("position", Vector3.ZERO)), Vector3.ZERO)
		var size: Vector3 = _to_vec3(src.get("size", src.get("extent", Vector3.ONE * 0.2)), Vector3.ONE * 0.2)
		if size.x <= 0.001:
			size.x = 0.2
		if size.y <= 0.001:
			size.y = 0.2
		if size.z <= 0.001:
			size.z = 0.2
		var velocity: Vector3 = _to_vec3(src.get("velocity", Vector3.ZERO), Vector3.ZERO)
		var label: String = String(src.get("label", "object"))
		var hits: int = int(src.get("hits", 1))
		var confirmed_v: Variant = src.get("confirmed", hits >= maxi(1, min_hits))
		var tr: Dictionary = {
			"id": id,
			"track_id": id,
			"label": label,
			"center": center,
			"size": size,
			"yaw": float(src.get("yaw", 0.0)),
			"confidence": clampf(float(src.get("confidence", 0.5)), 0.0, 1.0),
			"source": String(src.get("source", "local_yolo")),
			"velocity": velocity,
			"hits": hits,
			"misses": int(src.get("misses", 0)),
			"time_since_update": maxf(0.0, float(src.get("time_since_update", 0.0))),
			"age_sec": maxf(0.0, float(src.get("age_sec", 0.0))),
			"first_seen_ms": int(src.get("first_seen_ms", 0)),
			"last_seen_ms": int(src.get("last_seen_ms", 0)),
			"timestamp_ms": int(src.get("timestamp_ms", 0)),
			"confirmed": bool(confirmed_v),
			"static": bool(src.get("static", _is_static_label(label))),
			"geometry_source": String(src.get("geometry_source", "local_3d")),
		}
		var extra_keys: Array[String] = [
			"external_label", "label_source", "label_priority",
			"external_relations", "attributes", "reconciled_ms",
		]
		for key in extra_keys:
			if src.has(key):
				tr[key] = src[key]
		_tracks[id] = tr
	var next_id: int = int(data.get("next_track_id", 0))
	if next_id > _next_track_id:
		_next_track_id = next_id
	if _next_track_id <= max_id:
		_next_track_id = max_id + 1


func clear() -> void:
	_tracks.clear()
	_next_track_id = 1
	_graph_version = 0
	_has_last_camera = false
	_last_camera_transform = Transform3D.IDENTITY


# --- Internal helpers -------------------------------------------------------

func _sorted_track_ids() -> Array[int]:
	var ids: Array[int] = []
	for key in _tracks.keys():
		ids.append(int(key))
	ids.sort()
	return ids


func _export_track(tr: Dictionary) -> Dictionary:
	var out: Dictionary = tr.duplicate(true)
	var id: int = int(tr.get("id", tr.get("track_id", 0)))
	out["id"] = id
	out["track_id"] = id
	var center: Vector3 = tr.get("center", Vector3.ZERO)
	var size: Vector3 = tr.get("size", Vector3.ONE * 0.2)
	out["center"] = center
	out["position"] = center
	out["world_position"] = center
	out["size"] = size
	out["extent"] = size
	out["label"] = String(tr.get("label", "object"))
	out["yaw"] = float(tr.get("yaw", 0.0))
	out["confidence"] = float(tr.get("confidence", 0.5))
	out["source"] = String(tr.get("source", "local_yolo"))
	out["hits"] = int(tr.get("hits", 0))
	out["misses"] = int(tr.get("misses", 0))
	out["velocity"] = tr.get("velocity", Vector3.ZERO)
	return out


func _create_track(obs: Dictionary, now_ms: int) -> void:
	var id: int = _next_track_id
	_next_track_id += 1
	var center: Vector3 = _obs_center(obs)
	var size: Vector3 = _obs_size(obs)
	var label_raw: String = String(obs.get("label", "object")).strip_edges()
	if label_raw.is_empty():
		label_raw = "object"
	var conf: float = clampf(float(obs.get("confidence", 0.5)), 0.0, 1.0)
	var yaw: float = float(obs.get("yaw", 0.0))
	var timestamp_ms: int = int(obs.get("timestamp_ms", now_ms))
	var hits: int = 1
	var source: String = String(obs.get("source", "local_yolo"))
	if source.strip_edges().is_empty():
		source = "local_yolo"
	var track: Dictionary = {
		"id": id,
		"track_id": id,
		"label": label_raw,
		"center": center,
		"size": size,
		"yaw": yaw,
		"confidence": conf,
		"source": source,
		"velocity": Vector3.ZERO,
		"hits": hits,
		"misses": 0,
		"time_since_update": 0.0,
		"age_sec": 0.0,
		"first_seen_ms": now_ms,
		"last_seen_ms": timestamp_ms,
		"timestamp_ms": timestamp_ms,
		"confirmed": hits >= maxi(1, min_hits),
		"static": _is_static_label(label_raw),
		"geometry_source": String(obs.get("geometry_source", "local_3d")),
		"label_source": source,
		"label_priority": 1,
	}
	_tracks[id] = track


func _apply_observation_to_track(tr: Dictionary, obs: Dictionary, step_dt: float, now_ms: int) -> void:
	var old_center: Vector3 = tr.get("center", Vector3.ZERO)
	var old_size: Vector3 = tr.get("size", Vector3.ONE * 0.2)
	var obs_center: Vector3 = _obs_center(obs)
	var obs_size: Vector3 = _obs_size(obs)
	var obs_conf: float = clampf(float(obs.get("confidence", 0.5)), 0.0, 1.0)
	var tr_conf: float = clampf(float(tr.get("confidence", 0.5)), 0.0, 1.0)

	var center_gain: float = clampf(CENTER_GAIN_BASE + CENTER_GAIN_CONF * obs_conf, 0.5, 0.8)
	var new_center: Vector3 = old_center.lerp(obs_center, center_gain)
	var new_size: Vector3 = Vector3(
		lerpf(old_size.x, obs_size.x, SIZE_GAIN),
		lerpf(old_size.y, obs_size.y, SIZE_GAIN),
		lerpf(old_size.z, obs_size.z, SIZE_GAIN)
	)
	new_size.x = maxf(0.02, new_size.x)
	new_size.y = maxf(0.02, new_size.y)
	new_size.z = maxf(0.02, new_size.z)

	tr["center"] = new_center
	tr["size"] = new_size
	tr["confidence"] = clampf(lerpf(tr_conf, obs_conf, CONFIDENCE_GAIN), 0.0, 1.0)

	var old_yaw: float = float(tr.get("yaw", 0.0))
	var obs_yaw: float = float(obs.get("yaw", old_yaw))
	var delta_yaw: float = wrapf(obs_yaw - old_yaw, -PI, PI)
	tr["yaw"] = wrapf(old_yaw + delta_yaw * YAW_GAIN, -PI, PI)

	if step_dt > 0.0001:
		var measured_v: Vector3 = (obs_center - old_center) / step_dt
		var old_v: Vector3 = tr.get("velocity", Vector3.ZERO)
		var new_v: Vector3 = old_v.lerp(measured_v, VELOCITY_GAIN)
		if new_v.length() > 8.0:
			new_v = new_v.normalized() * 8.0
		tr["velocity"] = new_v

	var obs_label: String = String(obs.get("label", tr.get("label", "object"))).strip_edges()
	if not obs_label.is_empty():
		var current_label: String = String(tr.get("label", "object"))
		var sim: float = _label_similarity(obs_label, current_label)
		var geometry_source: String = String(tr.get("geometry_source", "local_3d"))
		if sim < 0.999 and obs_conf > tr_conf + 0.05 and geometry_source == "local_3d" and not tr.has("label_priority"):
			tr["label"] = obs_label
			tr["static"] = _is_static_label(obs_label)

	tr["hits"] = int(tr.get("hits", 0)) + 1
	tr["misses"] = 0
	tr["time_since_update"] = 0.0
	var timestamp_ms: int = int(obs.get("timestamp_ms", now_ms))
	tr["last_seen_ms"] = timestamp_ms
	tr["timestamp_ms"] = timestamp_ms
	tr["confirmed"] = int(tr["hits"]) >= maxi(1, min_hits)

	var obs_source: String = String(obs.get("source", "")).strip_edges()
	if not obs_source.is_empty():
		tr["source"] = obs_source
	tr["static"] = _is_static_label(String(tr.get("label", "object")))


func _association_score(obs_center: Vector3, obs_size: Vector3, obs_label: String, tr: Dictionary) -> float:
	var tr_label: String = String(tr.get("label", "object"))
	var label_sim: float = _label_similarity(obs_label, tr_label)
	if label_sim <= 0.0:
		return 0.0
	var tr_center: Vector3 = tr.get("center", Vector3.ZERO)
	var tr_size: Vector3 = tr.get("size", Vector3.ONE * 0.2)
	var iou: float = _box3d_iou(obs_center, obs_size, tr_center, tr_size)
	var dist: float = obs_center.distance_to(tr_center)
	var diag: float = maxf(maxf(obs_size.length(), tr_size.length()), 0.3)
	var gate_dist: float = maxf(0.75, diag * 1.25)
	if iou < GATE_MIN_IOU and dist > gate_dist:
		return 0.0
	var centroid_sim: float = clampf(1.0 - dist / maxf(gate_dist * 1.5, 0.5), 0.0, 1.0)
	var score: float = ASSOC_IOU_WEIGHT * iou + ASSOC_DIST_WEIGHT * centroid_sim + ASSOC_LABEL_WEIGHT * label_sim
	if score < ASSOC_MIN_SCORE and iou < 0.15:
		return 0.0
	return score


func _box3d_iou(ca: Vector3, sa: Vector3, cb: Vector3, sb: Vector3) -> float:
	var ha: Vector3 = Vector3(maxf(sa.x, 0.001), maxf(sa.y, 0.001), maxf(sa.z, 0.001)) * 0.5
	var hb: Vector3 = Vector3(maxf(sb.x, 0.001), maxf(sb.y, 0.001), maxf(sb.z, 0.001)) * 0.5
	var ix: float = maxf(0.0, minf(ca.x + ha.x, cb.x + hb.x) - maxf(ca.x - ha.x, cb.x - hb.x))
	var iy: float = maxf(0.0, minf(ca.y + ha.y, cb.y + hb.y) - maxf(ca.y - ha.y, cb.y - hb.y))
	var iz: float = maxf(0.0, minf(ca.z + ha.z, cb.z + hb.z) - maxf(ca.z - ha.z, cb.z - hb.z))
	var inter: float = ix * iy * iz
	if inter <= 0.000001:
		return 0.0
	var va: float = ha.x * ha.y * ha.z * 8.0
	var vb: float = hb.x * hb.y * hb.z * 8.0
	var union: float = va + vb - inter
	if union <= 0.000001:
		return 0.0
	return clampf(inter / union, 0.0, 1.0)


func _obs_center(obs: Dictionary) -> Vector3:
	var c_v: Variant = obs.get("center", null)
	if c_v == null:
		c_v = obs.get("position", null)
	if c_v == null:
		c_v = obs.get("world_position", null)
	return _to_vec3(c_v, Vector3.ZERO)


func _obs_size(obs: Dictionary) -> Vector3:
	var s_v: Variant = obs.get("size", null)
	if s_v == null:
		s_v = obs.get("extent", null)
	var s: Vector3 = _to_vec3(s_v, Vector3.ZERO)
	if s.x <= 0.001:
		s.x = 0.25
	if s.y <= 0.001:
		s.y = 0.25
	if s.z <= 0.001:
		s.z = 0.25
	return s


func _extract_vec3(d: Dictionary, keys: Array, fallback: Vector3) -> Vector3:
	for key in keys:
		if d.has(key):
			return _to_vec3(d[key], fallback)
	return fallback


func _to_vec3(v: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if v is Vector3:
		var vec: Vector3 = v
		return vec
	if v is Array:
		var arr: Array = v
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	if v is PackedFloat32Array:
		var pf: PackedFloat32Array = v
		if pf.size() >= 3:
			return Vector3(float(pf[0]), float(pf[1]), float(pf[2]))
	if v is PackedFloat64Array:
		var pd: PackedFloat64Array = v
		if pd.size() >= 3:
			return Vector3(float(pd[0]), float(pd[1]), float(pd[2]))
	if v is Dictionary:
		var dv: Dictionary = v
		if dv.has("x") and dv.has("y") and dv.has("z"):
			return Vector3(float(dv["x"]), float(dv["y"]), float(dv["z"]))
	return fallback


func _to_vec2(v: Variant, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if v is Vector2:
		var vec: Vector2 = v
		return vec
	if v is Array:
		var arr: Array = v
		if arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	if v is PackedFloat32Array:
		var pf: PackedFloat32Array = v
		if pf.size() >= 2:
			return Vector2(float(pf[0]), float(pf[1]))
	return fallback


func _extract_bbox(det: Dictionary) -> Array[float]:
	var raw: Variant = null
	if det.has("bbox_norm"):
		raw = det["bbox_norm"]
	elif det.has("box_norm"):
		raw = det["box_norm"]
	elif det.has("bbox"):
		raw = det["bbox"]
	elif det.has("center_norm"):
		var c_v: Variant = det["center_norm"]
		var center: Vector2 = _to_vec2(c_v, Vector2(0.5, 0.5))
		var half_w: float = 0.10
		var half_h: float = 0.15
		if det.has("bbox_size_norm"):
			var s_v: Vector2 = _to_vec2(det["bbox_size_norm"], Vector2(0.2, 0.3))
			half_w = s_v.x * 0.5
			half_h = s_v.y * 0.5
		return _finalize_bbox(center.x - half_w, center.y - half_h, center.x + half_w, center.y + half_h)

	var x1: float = 0.35
	var y1: float = 0.35
	var x2: float = 0.65
	var y2: float = 0.65
	if raw is Rect2:
		var rect: Rect2 = raw
		x1 = rect.position.x
		y1 = rect.position.y
		x2 = rect.end.x
		y2 = rect.end.y
	elif raw is Array:
		var arr: Array = raw
		if arr.size() >= 4:
			x1 = float(arr[0])
			y1 = float(arr[1])
			x2 = float(arr[2])
			y2 = float(arr[3])
	elif raw is PackedFloat32Array:
		var pf: PackedFloat32Array = raw
		if pf.size() >= 4:
			x1 = float(pf[0])
			y1 = float(pf[1])
			x2 = float(pf[2])
			y2 = float(pf[3])
	elif raw is PackedFloat64Array:
		var pd: PackedFloat64Array = raw
		if pd.size() >= 4:
			x1 = float(pd[0])
			y1 = float(pd[1])
			x2 = float(pd[2])
			y2 = float(pd[3])
	elif raw is Dictionary:
		var rd: Dictionary = raw
		if rd.has("x1") and rd.has("y1") and rd.has("x2") and rd.has("y2"):
			x1 = float(rd["x1"])
			y1 = float(rd["y1"])
			x2 = float(rd["x2"])
			y2 = float(rd["y2"])
		elif rd.has("x") and rd.has("y") and rd.has("w") and rd.has("h"):
			x1 = float(rd["x"])
			y1 = float(rd["y"])
			x2 = x1 + float(rd["w"])
			y2 = y1 + float(rd["h"])

	var max_coord: float = maxf(maxf(x1, y1), maxf(x2, y2))
	if max_coord > 1.5:
		var inv: float = 1.0 / 1000.0
		x1 *= inv
		y1 *= inv
		x2 *= inv
		y2 *= inv
	return _finalize_bbox(x1, y1, x2, y2)


func _finalize_bbox(x1: float, y1: float, x2: float, y2: float) -> Array[float]:
	var min_x: float = clampf(minf(x1, x2), 0.0, 1.0)
	var min_y: float = clampf(minf(y1, y2), 0.0, 1.0)
	var max_x: float = clampf(maxf(x1, x2), 0.0, 1.0)
	var max_y: float = clampf(maxf(y1, y2), 0.0, 1.0)
	if max_x - min_x < 0.002:
		max_x = minf(1.0, min_x + 0.002)
	if max_y - min_y < 0.002:
		max_y = minf(1.0, min_y + 0.002)
	var out: Array[float] = [min_x, min_y, max_x, max_y]
	return out


func _parse_intrinsics(intrinsics: Dictionary) -> Dictionary:
	var width: int = int(intrinsics.get("width", intrinsics.get("image_width", DEFAULT_IMAGE_WIDTH)))
	var height: int = int(intrinsics.get("height", intrinsics.get("image_height", DEFAULT_IMAGE_HEIGHT)))
	if width <= 0:
		width = DEFAULT_IMAGE_WIDTH
	if height <= 0:
		height = DEFAULT_IMAGE_HEIGHT

	var fx: float = float(intrinsics.get("fx", 0.0))
	var fy: float = float(intrinsics.get("fy", 0.0))
	var cx: float = float(intrinsics.get("cx", 0.0))
	var cy: float = float(intrinsics.get("cy", 0.0))

	if fx <= 0.0 or fy <= 0.0:
		if intrinsics.has("focal_length"):
			var focal: Vector2 = _to_vec2(intrinsics["focal_length"], Vector2.ZERO)
			if fx <= 0.0:
				fx = focal.x
			if fy <= 0.0:
				fy = focal.y
	if cx <= 0.0 or cy <= 0.0:
		if intrinsics.has("principal_point"):
			var principal: Vector2 = _to_vec2(intrinsics["principal_point"], Vector2.ZERO)
			if cx <= 0.0:
				cx = principal.x
			if cy <= 0.0:
				cy = principal.y

	if fx <= 0.0 or fy <= 0.0:
		var fov_deg: float = float(intrinsics.get("fov_deg", DEFAULT_FOV_DEG))
		if fov_deg <= 1.0 or fov_deg >= 179.0:
			fov_deg = DEFAULT_FOV_DEG
		var default_f: float = 0.5 * float(width) / maxf(tan(deg_to_rad(fov_deg) * 0.5), 0.0001)
		if fx <= 0.0:
			fx = default_f
		if fy <= 0.0:
			fy = default_f
	if cx <= 0.0:
		cx = float(width) * 0.5
	if cy <= 0.0:
		cy = float(height) * 0.5

	return {
		"fx": fx,
		"fy": fy,
		"cx": cx,
		"cy": cy,
		"width": width,
		"height": height,
	}


func _sample_depth(
	depth_sampler: Callable,
	origin: Vector3,
	ray_dir: Vector3,
	uv: Vector2,
	max_depth_m: float
) -> float:
	if not depth_sampler.is_valid():
		return -1.0
	var argc: int = depth_sampler.get_argument_count()
	var result: Variant = null
	if argc <= 0:
		result = depth_sampler.call()
	elif argc == 1:
		result = depth_sampler.call(uv)
	elif argc == 2:
		result = depth_sampler.call(origin, ray_dir)
	elif argc == 3:
		result = depth_sampler.call(origin, ray_dir, uv)
	else:
		result = depth_sampler.call(origin, ray_dir, uv, max_depth_m)
	return _interpret_depth_result(result, origin)


func _interpret_depth_result(result: Variant, origin: Vector3) -> float:
	if result is float or result is int:
		var scalar: float = float(result)
		if is_finite(scalar) and scalar > 0.05:
			return scalar
		return -1.0
	if result is Vector3:
		var pos: Vector3 = result
		var dist: float = origin.distance_to(pos)
		if is_finite(dist) and dist > 0.05:
			return dist
		return -1.0
	if result is Dictionary:
		var rd: Dictionary = result
		if rd.is_empty():
			return -1.0
		if rd.has("hit") and not bool(rd["hit"]):
			return -1.0
		if rd.has("valid") and not bool(rd["valid"]):
			return -1.0
		if rd.has("distance"):
			var d1: float = float(rd["distance"])
			if is_finite(d1) and d1 > 0.05:
				return d1
		if rd.has("depth"):
			var d2: float = float(rd["depth"])
			if is_finite(d2) and d2 > 0.05:
				return d2
		if rd.has("position"):
			var p: Vector3 = _to_vec3(rd["position"], Vector3.ZERO)
			var d3: float = origin.distance_to(p)
			if is_finite(d3) and d3 > 0.05:
				return d3
		return -1.0
	return -1.0


func _estimate_depth_from_prior(
	det: Dictionary,
	bbox: Array[float],
	intrinsics: Dictionary,
	max_depth_m: float
) -> float:
	var label_raw: String = String(det.get("label", det.get("class_name", "object")))
	var canon: String = _canonical_label(label_raw)
	var prior: Vector3 = _get_class_prior(canon)
	var width: float = float(int(intrinsics["width"]))
	var height: float = float(int(intrinsics["height"]))
	var fx: float = maxf(1.0, float(intrinsics["fx"]))
	var fy: float = maxf(1.0, float(intrinsics["fy"]))
	var bbox_px_w: float = maxf((bbox[2] - bbox[0]) * width, 1.0)
	var bbox_px_h: float = maxf((bbox[3] - bbox[1]) * height, 1.0)
	var depth_w: float = fx * maxf(prior.x, 0.03) / bbox_px_w
	var depth_h: float = fy * maxf(prior.y, 0.03) / bbox_px_h
	var depth: float = 0.0
	if depth_w > 0.05 and depth_h > 0.05:
		depth = sqrt(depth_w * depth_h)
	elif depth_h > 0.05:
		depth = depth_h
	elif depth_w > 0.05:
		depth = depth_w
	else:
		depth = 1.5
	return clampf(depth, 0.25, max_depth_m)


func _get_class_prior(canon_label: String) -> Vector3:
	if CLASS_PRIORS.has(canon_label):
		var arr: Array = CLASS_PRIORS[canon_label]
		if arr.size() >= 3:
			return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	if LABEL_CATEGORIES.has(canon_label):
		var category: String = String(LABEL_CATEGORIES[canon_label])
		if category == "furniture":
			return Vector3(0.60, 0.65, 0.60)
		if category == "electronics":
			return Vector3(0.30, 0.25, 0.12)
		if category == "container":
			return Vector3(0.12, 0.18, 0.12)
		if category == "structure":
			return Vector3(0.90, 1.20, 0.10)
		if category == "plant":
			return Vector3(0.45, 0.70, 0.45)
		if category == "person":
			return Vector3(0.50, 1.70, 0.35)
	return Vector3(0.35, 0.35, 0.35)


func _canonical_label(raw: String) -> String:
	var s: String = raw.strip_edges().to_lower()
	if s.is_empty():
		return "object"
	if LABEL_ALIASES.has(s):
		return String(LABEL_ALIASES[s])
	var normalized: String = s.replace("_", " ").replace("-", " ")
	var parts: PackedStringArray = normalized.split(" ", false)
	var collapsed: String = " ".join(parts)
	if LABEL_ALIASES.has(collapsed):
		return String(LABEL_ALIASES[collapsed])
	if LABEL_ALIASES.has(normalized):
		return String(LABEL_ALIASES[normalized])
	return normalized


func _label_similarity(label_a: String, label_b: String) -> float:
	var ca: String = _canonical_label(label_a)
	var cb: String = _canonical_label(label_b)
	if ca == cb:
		return 1.0
	if ca == "object" or cb == "object":
		return 0.5
	if ca.begins_with("class_") or cb.begins_with("class_"):
		return 0.5
	if ca.length() >= 3 and cb.length() >= 3 and (ca.contains(cb) or cb.contains(ca)):
		return 0.7
	var cat_a: String = String(LABEL_CATEGORIES.get(ca, "other"))
	var cat_b: String = String(LABEL_CATEGORIES.get(cb, "other"))
	if cat_a == cat_b and cat_a != "other":
		return 0.35
	return 0.0


func _is_static_label(label: String) -> bool:
	var canon: String = _canonical_label(label)
	if canon in STATIC_LABELS:
		return true
	var lowered: String = label.strip_edges().to_lower()
	if lowered in STATIC_LABELS:
		return true
	return false


func _source_priority_rank(source_priority: String) -> int:
	var key: String = source_priority.strip_edges().to_lower()
	match key:
		"os_scene_capture", "os_scene", "scene_capture":
			return 4
		"spatiallm", "spatiallm_layout", "gemini_er_2", "gemini_er":
			return 3
		"lan_vlm", "qwen3_vl", "qwen3-vl", "vlm", "cloud_vlm":
			return 2
		"local", "local_3d", "local_yolo":
			return 1
		_:
			return 2
