class_name IdeaMapTetherLayer
extends Node3D
## Pointer-only dashed 3D tethers between an Idea Map node and its linked
## project surfaces. The workspace calls `show_tethers` only while a node is
## hovered or locked; otherwise the layer is hidden.

const COLOR_TETHER := Color(0.42, 0.94, 0.84, 0.92)
const DASH_LEN := 0.036
const GAP_LEN := 0.024
const CURVE_RESOLUTION := 72

var _mesh_instance: MeshInstance3D = null
var _immediate: ImmediateMesh = null
var _material: StandardMaterial3D = null
var _showing: bool = false
var _last_target_count: int = 0


func _ready() -> void:
	_ensure_setup()


func _ensure_setup() -> void:
	if _mesh_instance != null and is_instance_valid(_mesh_instance):
		return
	_immediate = ImmediateMesh.new()
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "TetherMesh"
	_mesh_instance.mesh = _immediate
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.albedo_color = COLOR_TETHER
	_material.no_depth_test = false
	_mesh_instance.material_override = _material
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_instance.visible = false
	add_child(_mesh_instance)


static func quadratic_bezier(p0: Vector3, p1: Vector3, p2: Vector3, t: float) -> Vector3:
	var tt: float = clampf(t, 0.0, 1.0)
	var one: float = 1.0 - tt
	return p0 * (one * one) + p1 * (2.0 * one * tt) + p2 * (tt * tt)


static func control_point_for(from_world: Vector3, to_world: Vector3) -> Vector3:
	var mid: Vector3 = (from_world + to_world) * 0.5
	var dist: float = from_world.distance_to(to_world)
	mid.y += clampf(dist * 0.20, 0.025, 0.11)
	return mid


## Returns line-list vertex pairs (p0,p1, p0,p1, ...) forming dashes along a
## quadratic Bezier. Pure function, unit-testable without a scene tree.
static func build_dashed_segments(
	p0: Vector3,
	p1: Vector3,
	p2: Vector3,
	dash_len: float = DASH_LEN,
	gap_len: float = GAP_LEN,
	resolution: int = CURVE_RESOLUTION
) -> PackedVector3Array:
	var out: PackedVector3Array = PackedVector3Array()
	var res: int = maxi(resolution, 4)
	var dash: float = maxf(dash_len, 0.001)
	var period: float = dash + maxf(gap_len, 0.0001)
	var pts: Array[Vector3] = []
	var cum: PackedFloat32Array = PackedFloat32Array()
	pts.resize(res + 1)
	cum.resize(res + 1)
	for i in range(res + 1):
		var t: float = float(i) / float(res)
		pts[i] = quadratic_bezier(p0, p1, p2, t)
	cum[0] = 0.0
	for i in range(1, res + 1):
		cum[i] = cum[i - 1] + pts[i].distance_to(pts[i - 1])
	for i in range(res):
		var mid_s: float = (cum[i] + cum[i + 1]) * 0.5
		var phase: float = fmod(mid_s, period)
		if phase < dash:
			out.append(pts[i])
			out.append(pts[i + 1])
	return out


func show_tethers(from_world: Vector3, targets_world: Array) -> void:
	_ensure_setup()
	_immediate.clear_surfaces()
	_last_target_count = 0
	if targets_world.is_empty():
		_showing = false
		_mesh_instance.visible = false
		return
	var inv: Transform3D = global_transform.affine_inverse()
	var added_vertices: int = 0
	var started: bool = false
	for t_v in targets_world:
		if not (t_v is Vector3):
			continue
		var to_world: Vector3 = t_v as Vector3
		if from_world.distance_to(to_world) < 0.02:
			continue
		var ctrl: Vector3 = control_point_for(from_world, to_world)
		var segs: PackedVector3Array = build_dashed_segments(from_world, ctrl, to_world)
		if segs.is_empty():
			continue
		if not started:
			_immediate.surface_begin(Mesh.PRIMITIVE_LINES)
			started = true
		for i in range(0, segs.size() - 1, 2):
			_immediate.surface_add_vertex(inv * segs[i])
			_immediate.surface_add_vertex(inv * segs[i + 1])
			added_vertices += 2
		_last_target_count += 1
	if started:
		_immediate.surface_end()
	_showing = added_vertices > 0
	_mesh_instance.visible = _showing


func clear_tethers() -> void:
	_showing = false
	_last_target_count = 0
	if _immediate != null:
		_immediate.clear_surfaces()
	if _mesh_instance != null:
		_mesh_instance.visible = false


func is_showing() -> bool:
	return _showing


func get_active_target_count() -> int:
	return _last_target_count
