class_name SpatialVisibilityCuller
extends Node3D
## Group-level visibility culler inspired by low-end PC spatial optimizations.
##
## Heavy UI surfaces (SpatialPanel3D, WebPanel, OrganizerShelf, ...) render
## into SubViewports (and sometimes native composition layers). Godot already
## frustum-culls their scene quads, but their 2D render targets keep pulsing
## even when the surface is behind the user or off to the side.
##
## Targets opt in by joining TARGET_GROUP and exposing:
##   - `set_culling_suspended(bool)`
##   - optional `is_culling_exempt() -> bool`
##   - optional `get_culling_local_aabb() -> AABB`
##
## The culler refreshes at ~8 Hz, expands the frustum by a small margin and
## delays culling by CULL_EXIT_HOLD_SEC so head turns do not produce visible
## pop/flicker. Colliders, transforms and logical visibility are never changed.
##
## F4 in the workspace toggles a live debug overlay: yellow camera frustum
## rays + green/red wireframe bounds for active/culled targets.

const TARGET_GROUP := &"spatial_cull_target"
const REFRESH_INTERVAL_SEC := 0.12
## Keep a recently off-screen target rendering briefly before suspending it.
const CULL_EXIT_HOLD_SEC := 0.35
## Bounds padding (metres) so panels just outside the edge stay warm.
const FRUSTUM_MARGIN_M := 0.28
## Visual length of the yellow debug frustum rays (metres).
const DEBUG_FRUSTUM_DIST_M := 2.4
const DEBUG_FRUSTUM_NEAR_M := 0.14
const DEBUG_COLOR_FRUSTUM := Color(1.0, 0.84, 0.18, 0.95)
const DEBUG_COLOR_ACTIVE := Color(0.3, 1.0, 0.55, 0.9)
const DEBUG_COLOR_CULLED := Color(1.0, 0.32, 0.32, 0.9)

const _BOX_EDGES: Array[Vector2i] = [
	Vector2i(0, 1), Vector2i(1, 3), Vector2i(3, 2), Vector2i(2, 0),
	Vector2i(4, 5), Vector2i(5, 7), Vector2i(7, 6), Vector2i(6, 4),
	Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7),
]

var _target_states: Dictionary = {}
var _accum_sec: float = REFRESH_INTERVAL_SEC
var _camera_provider: Callable = Callable()
var _debug_enabled: bool = false
var _debug_mesh: MeshInstance3D = null
var _debug_im: ImmediateMesh = null
var _last_active_count: int = 0
var _last_culled_count: int = 0
var _last_camera: Camera3D = null
var _last_planes: Array[Plane] = []


func _ready() -> void:
	_ensure_debug_overlay()


func _process(delta: float) -> void:
	_accum_sec += delta
	if _accum_sec < REFRESH_INTERVAL_SEC:
		return
	var step: float = _accum_sec
	_accum_sec = 0.0
	update_culling(null, step)


func set_camera_provider(provider: Callable) -> void:
	_camera_provider = provider


func register_target(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not node.is_in_group(TARGET_GROUP):
		node.add_to_group(TARGET_GROUP)


## Runs one culling pass immediately. `delta` is the time elapsed since the
## previous pass; pass > 0 in tests for deterministic hysteresis.
func update_culling(camera: Camera3D = null, delta: float = REFRESH_INTERVAL_SEC) -> void:
	var cam: Camera3D = camera
	if cam == null or not is_instance_valid(cam):
		if _camera_provider.is_valid():
			var provided: Variant = _camera_provider.call()
			if provided is Camera3D and is_instance_valid(provided as Camera3D):
				cam = provided as Camera3D
		if cam == null:
			cam = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or not is_instance_valid(cam) or not cam.is_inside_tree():
		return
	var planes: Array[Plane] = _oriented_frustum_planes(cam)
	if planes.is_empty():
		return
	_last_camera = cam
	_last_planes = planes

	var candidates: Array[Node] = []
	if is_inside_tree():
		for n in get_tree().get_nodes_in_group(TARGET_GROUP):
			if n is Node3D and is_instance_valid(n):
				candidates.append(n)

	var seen: Dictionary = {}
	var visible_records: Array[Dictionary] = []
	var active_count: int = 0
	var culled_count: int = 0
	for node_v in candidates:
		var node: Node3D = node_v as Node3D
		var key: int = node.get_instance_id()
		seen[key] = true
		var state: Dictionary = _target_states.get(key, {})
		if state.is_empty():
			state = {
				"node": node,
				"local_aabb": AABB(),
				"has_local_aabb": false,
				"out_sec": 0.0,
				"suspended": false,
			}
			_target_states[key] = state
		if not node.has_method("set_culling_suspended"):
			continue

		var visible_in_tree: bool = node.is_visible_in_tree() if node.is_inside_tree() else node.visible
		if not visible_in_tree:
			_apply_suspended(node, state, false)
			state["out_sec"] = 0.0
			continue

		var exempt: bool = false
		if node.has_method("is_culling_exempt"):
			exempt = bool(node.call("is_culling_exempt"))
		var local_aabb: AABB = _resolve_local_aabb(node, state)
		var has_bounds: bool = state.get("has_local_aabb", false)
		var world_aabb: AABB = _transform_aabb(node.global_transform, local_aabb)
		var in_frustum: bool = true
		if has_bounds and not exempt:
			in_frustum = _aabb_intersects_frustum(world_aabb, planes, FRUSTUM_MARGIN_M)

		var should_suspend: bool = false
		if exempt or in_frustum or not has_bounds:
			state["out_sec"] = 0.0
		else:
			var out_sec: float = float(state.get("out_sec", 0.0)) + maxf(delta, 0.0)
			state["out_sec"] = out_sec
			should_suspend = out_sec >= CULL_EXIT_HOLD_SEC
		_apply_suspended(node, state, should_suspend)
		if bool(state.get("suspended", false)):
			culled_count += 1
		else:
			active_count += 1
		visible_records.append({
			"node": node,
			"aabb": world_aabb,
			"has_bounds": has_bounds,
			"suspended": bool(state.get("suspended", false)),
		})

	# Drop stale states for freed/removed targets.
	for key_v in _target_states.keys():
		if not seen.has(key_v):
			_target_states.erase(key_v)

	_last_active_count = active_count
	_last_culled_count = culled_count
	if _debug_enabled:
		_rebuild_debug_overlay(cam, planes, visible_records)


func _resolve_local_aabb(node: Node3D, state: Dictionary) -> AABB:
	if node.has_method("get_culling_local_aabb"):
		var custom_v: Variant = node.call("get_culling_local_aabb")
		if custom_v is AABB:
			var custom: AABB = custom_v as AABB
			state["local_aabb"] = custom
			state["has_local_aabb"] = true
			return custom
	if bool(state.get("has_local_aabb", false)):
		return state.get("local_aabb", AABB()) as AABB
	var bounds: AABB = _compute_local_aabb(node)
	if bounds.size.length_squared() > 1e-8:
		state["local_aabb"] = bounds
		state["has_local_aabb"] = true
	return bounds


func _compute_local_aabb(root_node: Node3D) -> AABB:
	var inv: Transform3D = root_node.global_transform.affine_inverse()
	var out: AABB = AABB()
	var has_any: bool = false
	var stack: Array[Node] = []
	for child in root_node.get_children():
		stack.append(child)
	while not stack.is_empty():
		var current: Node = stack.pop_back()
		if current == _debug_mesh:
			continue
		if current is VisualInstance3D and current.has_method("get_aabb"):
			var visual: VisualInstance3D = current as VisualInstance3D
			var lv: Variant = visual.call("get_aabb")
			if lv is AABB:
				var l: AABB = lv as AABB
				if l.size.length_squared() > 1e-10:
					var rel: Transform3D = inv * visual.global_transform
					var w: AABB = _transform_aabb(rel, l)
					out = w if not has_any else out.merge(w)
					has_any = true
		for sub in current.get_children():
			stack.append(sub)
	return out


func _apply_suspended(node: Node3D, state: Dictionary, suspended: bool) -> void:
	var prev: bool = bool(state.get("suspended", false))
	if prev == suspended:
		return
	state["suspended"] = suspended
	node.call("set_culling_suspended", suspended)


static func _oriented_frustum_planes(camera: Camera3D) -> Array[Plane]:
	var raw: Array[Plane] = camera.get_frustum()
	var out: Array[Plane] = []
	if raw.is_empty():
		return out
	var front_point: Vector3 = camera.global_position - camera.global_basis.z * 2.0
	for plane_v in raw:
		var p: Plane = plane_v
		# Camera3D planes point outward in current Godot; normalise defensively
		# so the inside of the frustum is always negative distance.
		if p.distance_to(front_point) > 0.0:
			p = Plane(-p.normal, -p.d)
		var n_len: float = p.normal.length()
		if n_len > 1e-6:
			p = Plane(p.normal / n_len, p.d / n_len)
		out.append(p)
	return out


static func _aabb_intersects_frustum(aabb: AABB, planes: Array[Plane], margin: float = 0.0) -> bool:
	if aabb.size.length_squared() <= 1e-10:
		return true
	var center: Vector3 = aabb.get_center()
	var ext: Vector3 = aabb.size * 0.5 + Vector3(margin, margin, margin)
	for plane_v in planes:
		var plane: Plane = plane_v
		var radius: float = absf(plane.normal.x) * ext.x + absf(plane.normal.y) * ext.y + absf(plane.normal.z) * ext.z
		if plane.distance_to(center) - radius > 0.0:
			return false
	return true


static func _transform_aabb(xf: Transform3D, aabb: AABB) -> AABB:
	var min_p: Vector3 = aabb.position
	var max_p: Vector3 = aabb.position + aabb.size
	var corners: Array[Vector3] = [
		Vector3(min_p.x, min_p.y, min_p.z),
		Vector3(max_p.x, min_p.y, min_p.z),
		Vector3(min_p.x, max_p.y, min_p.z),
		Vector3(max_p.x, max_p.y, min_p.z),
		Vector3(min_p.x, min_p.y, max_p.z),
		Vector3(max_p.x, min_p.y, max_p.z),
		Vector3(min_p.x, max_p.y, max_p.z),
		Vector3(max_p.x, max_p.y, max_p.z),
	]
	var first: Vector3 = xf * corners[0]
	var out: AABB = AABB(first, Vector3.ZERO)
	for i in range(1, corners.size()):
		out = out.expand(xf * corners[i])
	return out


# --- Debug overlay ----------------------------------------------------------

func _ensure_debug_overlay() -> void:
	if _debug_mesh != null and is_instance_valid(_debug_mesh):
		return
	_debug_im = ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color.WHITE
	_debug_mesh = MeshInstance3D.new()
	_debug_mesh.name = "CullingDebugOverlay"
	_debug_mesh.mesh = _debug_im
	_debug_mesh.material_override = mat
	_debug_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_debug_mesh.set("custom_aabb", AABB(Vector3(-50.0, -50.0, -50.0), Vector3(100.0, 100.0, 100.0)))
	_debug_mesh.top_level = true
	_debug_mesh.visible = false
	add_child(_debug_mesh)
	_debug_mesh.global_transform = Transform3D.IDENTITY


func set_debug_overlay_enabled(enabled: bool) -> void:
	_debug_enabled = enabled
	_ensure_debug_overlay()
	if _debug_mesh != null and is_instance_valid(_debug_mesh):
		_debug_mesh.visible = enabled
		if not enabled and _debug_im != null:
			_debug_im.clear_surfaces()
	if enabled:
		_accum_sec = REFRESH_INTERVAL_SEC


func is_debug_overlay_enabled() -> bool:
	return _debug_enabled


func toggle_debug_overlay() -> bool:
	set_debug_overlay_enabled(not _debug_enabled)
	return _debug_enabled


func get_debug_summary() -> String:
	return "Culling: %d activos · %d pausados" % [_last_active_count, _last_culled_count]


func get_state_snapshot() -> Dictionary:
	var targets: Array[Dictionary] = []
	for key_v in _target_states.keys():
		var state: Dictionary = _target_states[key_v]
		var node_v: Variant = state.get("node", null)
		var n: Node3D = node_v as Node3D if node_v is Node3D and is_instance_valid(node_v as Node3D) else null
		if n == null:
			continue
		targets.append({
			"name": String(n.name),
			"suspended": bool(state.get("suspended", false)),
			"out_sec": snappedf(float(state.get("out_sec", 0.0)), 0.01),
			"in_tree_visible": n.is_visible_in_tree() if n.is_inside_tree() else n.visible,
		})
	return {
		"enabled": true,
		"debug_overlay": _debug_enabled,
		"refresh_interval_sec": REFRESH_INTERVAL_SEC,
		"exit_hold_sec": CULL_EXIT_HOLD_SEC,
		"frustum_margin_m": FRUSTUM_MARGIN_M,
		"active_count": _last_active_count,
		"culled_count": _last_culled_count,
		"targets": targets,
	}


func _rebuild_debug_overlay(camera: Camera3D, _planes: Array[Plane], records: Array[Dictionary]) -> void:
	_ensure_debug_overlay()
	if _debug_mesh == null or _debug_im == null:
		return
	_debug_im.clear_surfaces()
	_debug_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var cam_pos: Vector3 = camera.global_position
	var ndc_corners: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	var near_pts: Array[Vector3] = []
	var far_pts: Array[Vector3] = []
	for ndc in ndc_corners:
		var dir: Vector3 = camera.project_ray_normal(ndc)
		if not dir.is_finite() or dir.length_squared() < 1e-8:
			dir = -camera.global_basis.z
		near_pts.append(cam_pos + dir * DEBUG_FRUSTUM_NEAR_M)
		far_pts.append(cam_pos + dir * DEBUG_FRUSTUM_DIST_M)
	for i in range(4):
		_add_line(cam_pos, far_pts[i], DEBUG_COLOR_FRUSTUM)
		_add_line(near_pts[i], far_pts[i], DEBUG_COLOR_FRUSTUM)
		_add_line(near_pts[i], near_pts[(i + 1) % 4], DEBUG_COLOR_FRUSTUM)
		_add_line(far_pts[i], far_pts[(i + 1) % 4], DEBUG_COLOR_FRUSTUM)
	for rec in records:
		if not bool(rec.get("has_bounds", false)):
			continue
		var col: Color = DEBUG_COLOR_CULLED if bool(rec.get("suspended", false)) else DEBUG_COLOR_ACTIVE
		_add_aabb_wireframe(rec.get("aabb", AABB()) as AABB, col)
	_debug_im.surface_end()


func _add_line(a: Vector3, b: Vector3, color: Color) -> void:
	_debug_im.surface_set_color(color)
	_debug_im.surface_add_vertex(a)
	_debug_im.surface_set_color(color)
	_debug_im.surface_add_vertex(b)


func _add_aabb_wireframe(aabb: AABB, color: Color) -> void:
	var min_p: Vector3 = aabb.position
	var max_p: Vector3 = aabb.position + aabb.size
	var corners: Array[Vector3] = [
		Vector3(min_p.x, min_p.y, min_p.z),
		Vector3(max_p.x, min_p.y, min_p.z),
		Vector3(min_p.x, max_p.y, min_p.z),
		Vector3(max_p.x, max_p.y, min_p.z),
		Vector3(min_p.x, min_p.y, max_p.z),
		Vector3(max_p.x, min_p.y, max_p.z),
		Vector3(min_p.x, max_p.y, max_p.z),
		Vector3(max_p.x, max_p.y, max_p.z),
	]
	for edge in _BOX_EDGES:
		_add_line(corners[edge.x], corners[edge.y], color)
