extends Node3D
## Desktop visual test lab for the PICO spatial mesh visual modes.
##
## Recreates a pastel living room (passthrough backdrop) with a cyan wireframe
## spatial mesh overlay like the PICO docs screenshots, and lets you cycle the
## real `PicoSpatialMeshManager` modes: Salón real, Wireframe + sala, Wireframe
## solo, Semántico, Reskin neón and Solo colisión.
##
## Interactive: run `res://scenes/dev/spatial_mesh_showcase.tscn` on Desktop.
## Keys 1-6 switch modes, Espacio simulates provider stop/resume, C simulates a
## Room Capture result, P saves+reloads the mesh snapshot.
##
## Headless capture: `-- --showcase-capture` writes PNGs for every mode to
## `tools/pico-agentic-tools/out/mesh_showcase_*.png` and quits.

const PicoSpatialMeshManagerScript := preload("res://scripts/xr/pico_spatial_mesh_manager.gd")

const ROOM_FADE_COLOR := Color(0.93, 0.95, 1.0)
const BASE_BG := Color(0.82, 0.85, 0.96)
const CHAIR_LABEL := 9
const WALL_LABEL := 3
const FLOOR_LABEL := 1
const CHAIR_POS := Vector3(-0.62, 0.0, -1.02)
const CHAIR_YAW := -0.24

const MODES := [
	{
		"key": "real",
		"title": "Sala real",
		"desc": "Habitación sin overlay de malla (passthrough / referencia)",
		"mgr_mode": -1,
		"fade": 0.0,
	},
	{
		"key": "wireframe_overlay",
		"title": "Wireframe + sala",
		"desc": "Malla espacial en cian superpuesta sobre la sala real",
		"mgr_mode": 3,
		"fade": 0.0,
	},
	{
		"key": "wireframe_only",
		"title": "Wireframe solo",
		"desc": "Sala atenuada + malla espacial (lectura de cobertura)",
		"mgr_mode": 3,
		"fade": 0.66,
	},
	{
		"key": "semantic",
		"title": "Semántico",
		"desc": "Etiquetas semánticas por superficie: piso, pared, silla",
		"mgr_mode": 1,
		"fade": 0.32,
	},
	{
		"key": "reskin",
		"title": "Reskin neón",
		"desc": "Reemplazo visual de la habitación con shader neón",
		"mgr_mode": 2,
		"fade": 0.42,
	},
	{
		"key": "collision_only",
		"title": "Solo colisión",
		"desc": "Malla oculta · colliders activos para física y raycast",
		"mgr_mode": 4,
		"fade": 0.0,
	},
]

class MeshBuilder:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func tri(p0: Vector3, p1: Vector3, p2: Vector3, n0: Vector3, n1: Vector3, n2: Vector3, desired: Vector3, label_id: int) -> void:
		# Godot uses clockwise front faces; the cross product of a front-facing
		# triangle points opposite to the outward normal.
		if (p1 - p0).cross(p2 - p0).dot(desired) > 0.0:
			var tp := p1
			p1 = p2
			p2 = tp
			var tn := n1
			n1 = n2
			n2 = tn
		var base := verts.size()
		verts.append(p0)
		verts.append(p1)
		verts.append(p2)
		norms.append(n0)
		norms.append(n1)
		norms.append(n2)
		var col := Color(float(label_id) / 255.0, 0.0, 0.0, 1.0)
		colors.append(col)
		colors.append(col)
		colors.append(col)
		indices.append(base)
		indices.append(base + 1)
		indices.append(base + 2)

	func quad(p00: Vector3, p10: Vector3, p11: Vector3, p01: Vector3, desired: Vector3, label_id: int) -> void:
		var n := desired.normalized()
		tri(p00, p10, p11, n, n, n, desired, label_id)
		tri(p00, p11, p01, n, n, n, desired, label_id)

	func flat_quad(p00: Vector3, p10: Vector3, p11: Vector3, p01: Vector3, desired: Vector3, label_id: int) -> void:
		quad(p00, p10, p11, p01, desired, label_id)

	func ellipsoid(center: Vector3, radii: Vector3, seg: int, rings: int, label_id: int) -> void:
		for r in range(rings):
			var t0 := PI * float(r) / float(rings)
			var t1 := PI * float(r + 1) / float(rings)
			for s in range(seg):
				var f0 := TAU * float(s) / float(seg)
				var f1 := TAU * float(s + 1) / float(seg)
				var p00 := _pt(center, radii, t0, f0)
				var p10 := _pt(center, radii, t1, f0)
				var p11 := _pt(center, radii, t1, f1)
				var p01 := _pt(center, radii, t0, f1)
				var desired := ((p00 - center) + (p11 - center)).normalized()
				if desired.length_squared() < 0.001:
					desired = Vector3.UP
				quad(p00, p10, p11, p01, desired, label_id)

	func _pt(center: Vector3, radii: Vector3, theta: float, phi: float) -> Vector3:
		var st := sin(theta)
		return center + Vector3(cos(phi) * st * radii.x, cos(theta) * radii.y, sin(phi) * st * radii.z)

	func cylinder_between(a: Vector3, b: Vector3, radius: float, seg: int, label_id: int) -> void:
		var axis := b - a
		if axis.length_squared() < 0.000001:
			return
		var dir := axis.normalized()
		var helper := Vector3.RIGHT if absf(dir.dot(Vector3.RIGHT)) < 0.9 else Vector3.FORWARD
		var u := dir.cross(helper).normalized()
		var v := dir.cross(u).normalized()
		for i in range(seg):
			var f0 := TAU * float(i) / float(seg)
			var f1 := TAU * float(i + 1) / float(seg)
			var d0 := (u * cos(f0) + v * sin(f0)).normalized()
			var d1 := (u * cos(f1) + v * sin(f1)).normalized()
			var p00 := a + d0 * radius
			var p10 := b + d0 * radius
			var p11 := b + d1 * radius
			var p01 := a + d1 * radius
			var desired := (d0 + d1).normalized()
			quad(p00, p10, p11, p01, desired, label_id)
		# Caps (triangle fan around center).
		for i in range(seg):
			var f0 := TAU * float(i) / float(seg)
			var f1 := TAU * float(i + 1) / float(seg)
			var d0 := (u * cos(f0) + v * sin(f0)).normalized()
			var d1 := (u * cos(f1) + v * sin(f1)).normalized()
			tri(a, a + d0 * radius, a + d1 * radius, -dir, -dir, -dir, -dir, label_id)
			tri(b, b + d0 * radius, b + d1 * radius, dir, dir, dir, dir, label_id)

	func to_mesh() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

var _mgr: Node3D
var _room_root: Node3D
var _env: Environment
var _room_materials: Array[Dictionary] = []
var _mode_index := 0
var _provider_state := 1
var _last_snapshot_text := "Snapshot: —"
var _last_capture_text := "Captura: lista"
var _hud_title: Label
var _hud_desc: Label
var _hud_metrics: Label
var _hud_scan: Label
var _hud_provider: Label
var _mode_buttons: Array[Button] = []
var _capture_mode := false
var _out_dir := ""


func _ready() -> void:
	_parse_args()
	var window := get_window()
	if window != null:
		window.size = Vector2i(1600, 900)
	_build_environment_and_light()
	_room_root = Node3D.new()
	_room_root.name = "ShowcaseRoom"
	add_child(_room_root)
	_build_room()
	_build_camera()
	_build_mesh_manager()
	_build_hud()
	if _mgr != null:
		if _mgr.has_signal("mesh_provider_state_changed"):
			_mgr.connect("mesh_provider_state_changed", _on_provider_state_changed)
		if _mgr.has_signal("room_capture_finished"):
			_mgr.connect("room_capture_finished", _on_room_capture_finished)
		if _mgr.has_signal("scan_snapshot_saved"):
			_mgr.connect("scan_snapshot_saved", _on_snapshot_saved)
		if _mgr.has_signal("scan_snapshot_restored"):
			_mgr.connect("scan_snapshot_restored", _on_snapshot_restored)
	_apply_mode(0)
	if _capture_mode:
		call_deferred("_run_capture_sequence")


func _parse_args() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--showcase-capture":
			_capture_mode = true
		elif arg.begins_with("--out="):
			_out_dir = arg.substr(6)
	if OS.get_environment("SPATIAL_SHOWCASE_CAPTURE") == "1":
		_capture_mode = true
	if _out_dir.is_empty():
		_out_dir = ProjectSettings.globalize_path("res://").path_join("../tools/pico-agentic-tools/out").simplify_path()


func _build_environment_and_light() -> void:
	var world_env := WorldEnvironment.new()
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = BASE_BG
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.86, 0.89, 0.99)
	_env.ambient_light_energy = 1.05
	_env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_env.tonemap_exposure = 1.0
	world_env.environment = _env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-38.0, -28.0, 0.0)
	sun.light_color = Color(1.0, 0.97, 0.93)
	sun.light_energy = 0.65
	sun.shadow_enabled = false
	add_child(sun)


func _make_mat(color: Color, roughness: float = 0.95, metallic: float = 0.0, double_sided: bool = false, emission: Variant = null, emission_energy: float = 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	if double_sided:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	if emission is Color:
		mat.emission_enabled = true
		mat.emission = emission
		mat.emission_energy_multiplier = emission_energy
	_room_materials.append({"mat": mat, "base": color})
	return mat


func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_sphere(parent: Node3D, node_name: String, radius: float, height: float, pos: Vector3, scale_v: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 28
	mesh.rings = 14
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scale_v
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node3D, node_name: String, top_radius: float, bottom_radius: float, height: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, segments: int = 24) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_radius
	mesh.bottom_radius = bottom_radius
	mesh.height = height
	mesh.radial_segments = segments
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _add_rod(parent: Node3D, node_name: String, from: Vector3, to: Vector3, radius: float, mat: Material, segments: int = 12) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = from.distance_to(to)
	mesh.radial_segments = segments
	mi.mesh = mesh
	mi.material_override = mat
	var dir := (to - from).normalized()
	var up := Vector3.UP
	var basis := Basis.IDENTITY
	if absf(dir.dot(up)) > 0.9999:
		if dir.y < 0.0:
			basis = Basis(Vector3.RIGHT, PI)
	else:
		var axis := up.cross(dir).normalized()
		basis = Basis(axis, up.angle_to(dir))
	mi.transform = Transform3D(basis, (from + to) * 0.5)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_room() -> void:
	var m_floor := _make_mat(Color(0.73, 0.77, 0.89), 1.0)
	var m_wall := _make_mat(Color(0.77, 0.81, 0.93), 1.0)
	var m_wall_left := _make_mat(Color(0.72, 0.76, 0.89), 1.0)
	var m_wall_right := _make_mat(Color(0.75, 0.79, 0.91), 1.0)
	var m_ceiling := _make_mat(Color(0.85, 0.88, 0.96), 1.0)
	var m_trim := _make_mat(Color(0.9, 0.92, 0.97), 0.85)
	var m_rug := _make_mat(Color(0.83, 0.85, 0.92), 1.0)
	var m_rug_inner := _make_mat(Color(0.86, 0.88, 0.94), 1.0)
	var m_frame := _make_mat(Color(0.88, 0.9, 0.95), 0.5, 0.15)
	var m_fabric := _make_mat(Color(0.72, 0.76, 0.86), 1.0, 0.0, true)
	var m_wood := _make_mat(Color(0.28, 0.27, 0.27), 0.7)
	var m_metal := _make_mat(Color(0.22, 0.24, 0.28), 0.5, 0.35)
	var m_shade := _make_mat(Color(0.98, 0.95, 0.86), 0.8, 0.0, false, Color(1.0, 0.88, 0.68), 1.35)
	var m_pot := _make_mat(Color(0.78, 0.8, 0.86), 0.9)
	var m_soil := _make_mat(Color(0.25, 0.21, 0.19), 1.0)
	var m_stem := _make_mat(Color(0.55, 0.62, 0.6), 1.0)
	var m_leaf := _make_mat(Color(0.87, 0.89, 0.93), 1.0, 0.0, true)
	var m_paint_bg := _make_mat(Color(0.18, 0.15, 0.18), 0.95)
	var m_paint_blue := _make_mat(Color(0.27, 0.36, 0.7), 0.95)
	var m_paint_hat := _make_mat(Color(0.22, 0.3, 0.65), 0.95)
	var m_paint_cream := _make_mat(Color(0.95, 0.91, 0.82), 0.95)
	var m_paint_tan := _make_mat(Color(0.82, 0.72, 0.43), 0.95)
	var m_paint_pink := _make_mat(Color(0.94, 0.62, 0.69), 0.95)
	var m_paint_brown := _make_mat(Color(0.5, 0.4, 0.32), 0.95)
	var m_paint_white := _make_mat(Color(0.93, 0.94, 0.97), 0.95)

	_add_box(_room_root, "Floor", Vector3(6.2, 0.12, 5.8), Vector3(0.0, -0.06, -0.1), m_floor)
	_add_box(_room_root, "BackWall", Vector3(6.2, 3.3, 0.12), Vector3(0.0, 1.65, -1.76), m_wall)
	_add_box(_room_root, "LeftWall", Vector3(0.12, 3.3, 5.8), Vector3(-2.25, 1.65, -0.1), m_wall_left)
	_add_box(_room_root, "RightWall", Vector3(0.12, 3.3, 5.8), Vector3(2.55, 1.65, -0.1), m_wall_right)
	_add_box(_room_root, "Ceiling", Vector3(6.2, 0.12, 5.8), Vector3(0.0, 3.36, -0.1), m_ceiling)
	_add_box(_room_root, "BackBaseboard", Vector3(6.0, 0.11, 0.035), Vector3(0.0, 0.055, -1.692), m_trim)
	_add_box(_room_root, "LeftBaseboard", Vector3(0.035, 0.11, 5.4), Vector3(-2.172, 0.055, -0.1), m_trim)
	_add_box(_room_root, "RugOuter", Vector3(2.9, 0.018, 1.35), Vector3(0.05, 0.009, 0.42), m_rug)
	_add_box(_room_root, "RugInner", Vector3(2.68, 0.02, 1.14), Vector3(0.05, 0.016, 0.42), m_rug_inner)

	# Framed cat painting (Girl with a Pearl Earring parody, like the reference).
	var painting := Node3D.new()
	painting.name = "CatPainting"
	_room_root.add_child(painting)
	_add_box(painting, "Frame", Vector3(1.1, 1.34, 0.055), Vector3(0.55, 1.58, -1.672), m_frame)
	_add_box(painting, "CanvasBg", Vector3(0.98, 1.22, 0.02), Vector3(0.55, 1.58, -1.642), m_paint_bg)
	_add_box(painting, "CanvasBlue", Vector3(0.46, 1.2, 0.012), Vector3(0.34, 1.58, -1.628), m_paint_blue)
	_add_sphere(painting, "Cloud1", 0.11, 0.22, Vector3(0.82, 1.98, -1.615), Vector3(1.2, 0.62, 0.2), m_paint_pink)
	_add_sphere(painting, "Cloud2", 0.09, 0.18, Vector3(0.96, 1.94, -1.615), Vector3(1.0, 0.68, 0.2), m_paint_pink)
	_add_sphere(painting, "Cloud3", 0.075, 0.15, Vector3(0.72, 2.0, -1.615), Vector3(1.0, 0.7, 0.2), m_paint_pink)
	_add_sphere(painting, "Bust", 0.22, 0.44, Vector3(0.66, 1.2, -1.612), Vector3(1.25, 0.8, 0.2), m_paint_brown)
	_add_sphere(painting, "Collar", 0.13, 0.26, Vector3(0.59, 1.34, -1.602), Vector3(1.25, 0.55, 0.2), m_paint_white)
	_add_sphere(painting, "CatHead", 0.15, 0.3, Vector3(0.63, 1.53, -1.60), Vector3(1.0, 0.95, 0.24), m_paint_cream)
	_add_cylinder(painting, "EarL", 0.0, 0.07, 0.14, Vector3(0.52, 1.68, -1.605), m_paint_cream, Vector3(0, 0, 22))
	_add_cylinder(painting, "EarR", 0.0, 0.07, 0.14, Vector3(0.74, 1.68, -1.605), m_paint_cream, Vector3(0, 0, -22))
	_add_sphere(painting, "Turban", 0.17, 0.34, Vector3(0.63, 1.74, -1.59), Vector3(1.18, 0.72, 0.24), m_paint_hat)
	_add_box(painting, "TurbanBand", Vector3(0.4, 0.075, 0.02), Vector3(0.63, 1.69, -1.58), m_paint_hat)
	_add_box(painting, "TurbanTail", Vector3(0.14, 0.45, 0.02), Vector3(0.87, 1.56, -1.58), m_paint_tan, Vector3(0, 0, 12))
	_add_sphere(painting, "TurbanTailTip", 0.11, 0.22, Vector3(0.93, 1.76, -1.58), Vector3(0.75, 1.05, 0.2), m_paint_tan)
	_add_box(painting, "StarA", Vector3(0.16, 0.05, 0.012), Vector3(0.36, 1.42, -1.62), m_paint_blue, Vector3(0, 0, 35))
	_add_box(painting, "StarB", Vector3(0.16, 0.05, 0.012), Vector3(0.36, 1.42, -1.62), m_paint_blue, Vector3(0, 0, -35))
	_add_sphere(painting, "EyeL", 0.017, 0.034, Vector3(0.57, 1.56, -1.576), Vector3(1, 1, 0.4), m_paint_bg)
	_add_sphere(painting, "EyeR", 0.017, 0.034, Vector3(0.69, 1.56, -1.576), Vector3(1, 1, 0.4), m_paint_bg)

	# Tripod floor lamp on the left.
	var lamp := Node3D.new()
	lamp.name = "FloorLamp"
	_room_root.add_child(lamp)
	var apex := Vector3(-1.16, 1.43, -1.0)
	_add_rod(lamp, "LegA", apex, Vector3(-1.4, 0.0, -0.82), 0.018, m_metal)
	_add_rod(lamp, "LegB", apex, Vector3(-1.15, 0.0, -1.24), 0.018, m_metal)
	_add_rod(lamp, "LegC", apex, Vector3(-0.94, 0.0, -0.88), 0.018, m_metal)
	_add_cylinder(lamp, "Shade", 0.15, 0.21, 0.3, Vector3(-1.16, 1.57, -1.0), m_shade)
	_add_cylinder(lamp, "ShadeTop", 0.155, 0.155, 0.015, Vector3(-1.16, 1.724, -1.0), m_shade)
	var lamp_light := OmniLight3D.new()
	lamp_light.name = "LampGlow"
	lamp_light.position = Vector3(-1.16, 1.56, -1.0)
	lamp_light.light_color = Color(1.0, 0.9, 0.74)
	lamp_light.light_energy = 0.45
	lamp_light.omni_range = 2.2
	lamp.add_child(lamp_light)

	# Barrel armchair in the center-left.
	var chair := Node3D.new()
	chair.name = "Armchair"
	chair.position = CHAIR_POS
	chair.rotation.y = CHAIR_YAW
	_room_root.add_child(chair)
	var chair_mesh := MeshInstance3D.new()
	chair_mesh.name = "ChairBody"
	chair_mesh.mesh = _make_chair_mesh(false)
	chair_mesh.material_override = m_fabric
	chair_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chair.add_child(chair_mesh)
	for leg_i in range(4):
		var lx := 0.26 if (leg_i % 2) == 0 else -0.26
		var lz := 0.2 if leg_i < 2 else -0.2
		_add_rod(chair, "Leg%d" % leg_i, Vector3(lx * 1.08, 0.0, lz * 1.08), Vector3(lx * 0.92, 0.43, lz * 0.92), 0.022, m_wood)

	# Potted plant on the right.
	var plant := Node3D.new()
	plant.name = "PottedPlant"
	_room_root.add_child(plant)
	_add_cylinder(plant, "Pot", 0.17, 0.13, 0.32, Vector3(1.38, 0.16, -1.08), m_pot)
	_add_cylinder(plant, "Soil", 0.15, 0.15, 0.02, Vector3(1.38, 0.325, -1.08), m_soil)
	_add_rod(plant, "StandA", Vector3(1.26, 0.0, -1.08), Vector3(1.28, 0.13, -1.08), 0.014, m_metal)
	_add_rod(plant, "StandB", Vector3(1.5, 0.0, -1.08), Vector3(1.48, 0.13, -1.08), 0.014, m_metal)
	_add_rod(plant, "StandC", Vector3(1.38, 0.0, -0.96), Vector3(1.38, 0.13, -0.98), 0.014, m_metal)
	var stem_tops := [
		Vector3(1.16, 0.86, -1.02),
		Vector3(1.26, 1.12, -1.12),
		Vector3(1.42, 1.28, -1.18),
		Vector3(1.56, 1.06, -1.02),
		Vector3(1.68, 0.9, -1.12),
		Vector3(1.32, 0.98, -0.94),
	]
	for i in range(stem_tops.size()):
		var top: Vector3 = stem_tops[i]
		_add_rod(plant, "Stem%d" % i, Vector3(1.38, 0.33, -1.08), top, 0.012, m_stem, 8)
		var leaf_scale := Vector3(1.15, 0.26, 0.56) if i % 2 == 0 else Vector3(1.0, 0.22, 0.48)
		var rot := Vector3(0.0, 25.0 * float(i - 2), 18.0 if i % 2 == 0 else -16.0)
		_add_sphere(plant, "Leaf%d" % i, 0.16, 0.32, top + Vector3(0.1 if i % 2 == 0 else -0.1, 0.08, 0.02), leaf_scale, m_leaf, rot)
	# A couple of foreground leaves to frame the plant like the reference.
	_add_sphere(plant, "LeafFrontA", 0.18, 0.36, Vector3(1.2, 0.82, -0.9), Vector3(1.2, 0.24, 0.6), m_leaf, Vector3(0, 35, 24))
	_add_sphere(plant, "LeafFrontB", 0.16, 0.32, Vector3(1.62, 1.12, -0.94), Vector3(1.1, 0.22, 0.55), m_leaf, Vector3(0, -30, -20))

	# Wall thermostat on the left wall.
	_add_box(_room_root, "Thermostat", Vector3(0.055, 0.22, 0.11), Vector3(-2.18, 1.62, -0.36), m_frame)
	_add_box(_room_root, "ThermostatScreen", Vector3(0.012, 0.08, 0.055), Vector3(-2.15, 1.65, -0.36), m_paint_bg)


func _build_camera() -> void:
	var cam := Camera3D.new()
	cam.name = "ShowcaseCamera"
	cam.fov = 42.0
	cam.near = 0.05
	cam.far = 50.0
	add_child(cam)
	cam.position = Vector3(0.1, 1.48, 2.55)
	cam.look_at(Vector3(0.1, 1.2, -1.72), Vector3.UP)
	cam.current = true


func _build_mesh_manager() -> void:
	_mgr = PicoSpatialMeshManagerScript.new()
	_mgr.name = "PicoSpatialMeshManager"
	_mgr.set("auto_start", false)
	_mgr.set("auto_save_snapshot", false)
	_mgr.set("auto_restore_snapshot", false)
	add_child(_mgr)
	var blocks := _build_showcase_blocks()
	_mgr.call("start_demo_blocks", blocks)


func _make_chair_mesh(with_legs: bool) -> ArrayMesh:
	var b := MeshBuilder.new()
	# Seat cushion.
	b.ellipsoid(Vector3(0.0, 0.47, 0.02), Vector3(0.36, 0.09, 0.32), 18, 8, CHAIR_LABEL)
	# Curved barrel back/arms shell (open toward +Z).
	var phi_min := -2.18
	var phi_max := 2.18
	var seg_phi := 22
	var seg_y := 6
	for j in range(seg_y):
		var fy0 := float(j) / float(seg_y)
		var fy1 := float(j + 1) / float(seg_y)
		var y0 := lerpf(0.43, 1.04, fy0)
		var y1 := lerpf(0.43, 1.04, fy1)
		var r_out0 := lerpf(0.40, 0.44, fy0)
		var r_out1 := lerpf(0.40, 0.44, fy1)
		var r_in0 := lerpf(0.32, 0.34, fy0)
		var r_in1 := lerpf(0.32, 0.34, fy1)
		for i in range(seg_phi):
			var fp0 := float(i) / float(seg_phi)
			var fp1 := float(i + 1) / float(seg_phi)
			var a0 := lerpf(phi_min, phi_max, fp0)
			var a1 := lerpf(phi_min, phi_max, fp1)
			var d0 := Vector3(sin(a0), 0.0, -cos(a0))
			var d1 := Vector3(sin(a1), 0.0, -cos(a1))
			var desired := (d0 + d1).normalized()
			# Outer skin.
			b.quad(
				Vector3(d0.x * r_out0, y0, d0.z * r_out0),
				Vector3(d0.x * r_out1, y1, d0.z * r_out1),
				Vector3(d1.x * r_out1, y1, d1.z * r_out1),
				Vector3(d1.x * r_out0, y0, d1.z * r_out0),
				desired, CHAIR_LABEL
			)
			# Inner skin (visible from inside the chair).
			b.quad(
				Vector3(d0.x * r_in0, y0, d0.z * r_in0),
				Vector3(d0.x * r_in1, y1, d0.z * r_in1),
				Vector3(d1.x * r_in1, y1, d1.z * r_in1),
				Vector3(d1.x * r_in0, y0, d1.z * r_in0),
				-desired, CHAIR_LABEL
			)
		# Top rim.
		for i in range(seg_phi):
			var a0 := lerpf(phi_min, phi_max, float(i) / float(seg_phi))
			var a1 := lerpf(phi_min, phi_max, float(i + 1) / float(seg_phi))
			var d0 := Vector3(sin(a0), 0.0, -cos(a0))
			var d1 := Vector3(sin(a1), 0.0, -cos(a1))
			b.quad(
				Vector3(d0.x * r_out1, y1, d0.z * r_out1),
				Vector3(d0.x * r_in1, y1, d0.z * r_in1),
				Vector3(d1.x * r_in1, y1, d1.z * r_in1),
				Vector3(d1.x * r_out1, y1, d1.z * r_out1),
				Vector3.UP, CHAIR_LABEL
			)
	if with_legs:
		for leg_i in range(4):
			var lx := 0.26 if (leg_i % 2) == 0 else -0.26
			var lz := 0.2 if leg_i < 2 else -0.2
			b.cylinder_between(
				Vector3(lx * 1.08, 0.0, lz * 1.08),
				Vector3(lx * 0.92, 0.43, lz * 0.92),
				0.018, 6, CHAIR_LABEL
			)
	return b.to_mesh()


func _build_showcase_blocks() -> Array[Dictionary]:
	var blocks: Array[Dictionary] = []
	# Stepped wall patch above the chair / left of the painting.
	var wall_mask := [
		true, true, true, false, false, false, false,
		true, true, true, true, false, false, false,
		true, true, true, true, false, false, false,
		true, true, true, true, true, true, false,
		true, true, true, true, true, true, true,
		true, true, true, true, true, true, false,
		false, true, true, true, true, false, false,
	]
	blocks.append(_make_patch_block(
		"showcase-wall", "wall", WALL_LABEL,
		Vector3(-1.78, 0.06, -1.688), Vector3(1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1),
		7, 7, 0.30, 0.30, wall_mask
	))
	# Stepped floor patch in front of the chair.
	var floor_mask := []
	for r in range(6):
		for c in range(7):
			var on := true
			if r == 0 and c >= 5:
				on = false
			if r >= 4 and c >= 6:
				on = false
			if r == 5 and c >= 5:
				on = false
			floor_mask.append(on)
	blocks.append(_make_patch_block(
		"showcase-floor", "floor", FLOOR_LABEL,
		Vector3(-1.55, 0.016, -1.45), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0),
		7, 6, 0.30, 0.30, floor_mask
	))
	# Narrow strip on the left wall.
	var left_mask := []
	for _r in range(5):
		for _c in range(4):
			left_mask.append(true)
	blocks.append(_make_patch_block(
		"showcase-left-wall", "wall", WALL_LABEL,
		Vector3(-2.182, 0.35, -1.3), Vector3(0, 0, 1), Vector3(0, 1, 0), Vector3(1, 0, 0),
		4, 5, 0.36, 0.36, left_mask
	))
	# Chair wireframe matches the solid armchair exactly.
	var chair_mesh := _make_chair_mesh(true)
	# Build a collision soup from the chair mesh triangles (local space).
	var arrays := chair_mesh.surface_get_arrays(0)
	var c_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var c_idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var collision := PackedVector3Array()
	for idx in c_idx:
		collision.append(c_verts[idx])
	var chair_xf := Transform3D(Basis(Vector3.UP, CHAIR_YAW), CHAIR_POS)
	var chair_block := {
		"uuid": "showcase-chair",
		"transform": chair_xf,
		"mesh": chair_mesh,
		"collision_faces": collision,
		"vertex_count": c_verts.size(),
		"triangle_count": c_idx.size() / 3,
		"dominant_semantic_name": "chair",
		"semantic_label": CHAIR_LABEL,
		"semantic_labels": PackedInt32Array([CHAIR_LABEL]),
		"dominant_semantic_label": CHAIR_LABEL,
		"last_update_time": int(Time.get_ticks_msec()),
		"bounding_box_center": Transform3D(Basis.IDENTITY, CHAIR_POS + Vector3(0.0, 0.55, 0.0)),
		"bounding_box_extents": Vector3(0.86, 1.08, 0.82),
	}
	blocks.append(chair_block)
	return blocks


func _make_patch_block(uuid: String, semantic_name: String, label_id: int, origin: Vector3, u_axis: Vector3, v_axis: Vector3, normal: Vector3, cols: int, rows: int, cell_w: float, cell_h: float, mask: Array) -> Dictionary:
	var b := MeshBuilder.new()
	var min_p := origin
	var max_p := origin
	var first := true
	for r in range(rows):
		for c in range(cols):
			var idx := r * cols + c
			if idx >= mask.size() or not bool(mask[idx]):
				continue
			var p00 := origin + u_axis * (float(c) * cell_w) + v_axis * (float(r) * cell_h)
			var p10 := p00 + u_axis * cell_w
			var p01 := p00 + v_axis * cell_h
			var p11 := p10 + v_axis * cell_h
			b.flat_quad(p00, p10, p11, p01, normal, label_id)
			for p in [p00, p10, p11, p01]:
				if first:
					min_p = p
					max_p = p
					first = false
				else:
					min_p = Vector3(minf(min_p.x, p.x), minf(min_p.y, p.y), minf(min_p.z, p.z))
					max_p = Vector3(maxf(max_p.x, p.x), maxf(max_p.y, p.y), maxf(max_p.z, p.z))
	var mesh := b.to_mesh()
	var collision := PackedVector3Array()
	var verts: PackedVector3Array = b.verts
	var indices: PackedInt32Array = b.indices
	for idx in indices:
		collision.append(verts[idx])
	var center := (min_p + max_p) * 0.5
	var extents := (max_p - min_p) * 0.5
	return {
		"uuid": uuid,
		"transform": Transform3D.IDENTITY,
		"mesh": mesh,
		"collision_faces": collision,
		"vertex_count": verts.size(),
		"triangle_count": indices.size() / 3,
		"dominant_semantic_name": semantic_name,
		"semantic_label": label_id,
		"semantic_labels": PackedInt32Array([label_id]),
		"dominant_semantic_label": label_id,
		"last_update_time": int(Time.get_ticks_msec()),
		"bounding_box_center": Transform3D(Basis.IDENTITY, center),
		"bounding_box_extents": extents,
	}


func _apply_mode(index: int) -> void:
	_mode_index = clampi(index, 0, MODES.size() - 1)
	var mode: Dictionary = MODES[_mode_index]
	var mgr_mode := int(mode.get("mgr_mode", -1))
	if _mgr != null:
		if mgr_mode < 0:
			_mgr.visible = false
		else:
			_mgr.visible = true
			_mgr.call("set_visual_mode", mgr_mode)
	_apply_room_fade(float(mode.get("fade", 0.0)))
	_update_hud()
	_update_mode_buttons()


func _apply_room_fade(amount: float) -> void:
	var a := clampf(amount, 0.0, 1.0)
	for item in _room_materials:
		var mat: StandardMaterial3D = item["mat"]
		var base: Color = item["base"]
		mat.albedo_color = base.lerp(ROOM_FADE_COLOR, a)
	if _env != null:
		_env.background_color = BASE_BG.lerp(Color(0.95, 0.97, 1.0), a * 0.75)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ShowcaseHUD"
	add_child(layer)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(top_row)

	var title_panel := PanelContainer.new()
	title_panel.add_theme_stylebox_override("panel", _make_glass_style(Color(0.07, 0.09, 0.15, 0.72), Color(1, 1, 1, 0.16), 20))
	top_row.add_child(title_panel)
	var title_margin := MarginContainer.new()
	title_margin.add_theme_constant_override("margin_left", 22)
	title_margin.add_theme_constant_override("margin_right", 22)
	title_margin.add_theme_constant_override("margin_top", 16)
	title_margin.add_theme_constant_override("margin_bottom", 16)
	title_panel.add_child(title_margin)
	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", 4)
	title_margin.add_child(title_col)
	var overline := Label.new()
	overline.text = "SPATIAL MESH · MODO TEST"
	overline.add_theme_font_size_override("font_size", 12)
	overline.add_theme_color_override("font_color", Color(0.62, 0.95, 0.9, 0.95))
	title_col.add_child(overline)
	_hud_title = Label.new()
	_hud_title.text = "Wireframe + sala"
	_hud_title.add_theme_font_size_override("font_size", 28)
	_hud_title.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
	title_col.add_child(_hud_title)
	_hud_desc = Label.new()
	_hud_desc.add_theme_font_size_override("font_size", 14)
	_hud_desc.add_theme_color_override("font_color", Color(0.82, 0.86, 0.96))
	title_col.add_child(_hud_desc)
	_hud_metrics = Label.new()
	_hud_metrics.add_theme_font_size_override("font_size", 12)
	_hud_metrics.add_theme_color_override("font_color", Color(0.7, 0.78, 0.92))
	title_col.add_child(_hud_metrics)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(spacer)

	var status_panel := PanelContainer.new()
	status_panel.add_theme_stylebox_override("panel", _make_glass_style(Color(0.07, 0.09, 0.15, 0.68), Color(1, 1, 1, 0.14), 18))
	top_row.add_child(status_panel)
	var status_margin := MarginContainer.new()
	status_margin.add_theme_constant_override("margin_left", 18)
	status_margin.add_theme_constant_override("margin_right", 18)
	status_margin.add_theme_constant_override("margin_top", 12)
	status_margin.add_theme_constant_override("margin_bottom", 12)
	status_panel.add_child(status_margin)
	var status_col := VBoxContainer.new()
	status_col.add_theme_constant_override("separation", 2)
	status_margin.add_child(status_col)
	_hud_scan = Label.new()
	_hud_scan.add_theme_font_size_override("font_size", 13)
	_hud_scan.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0))
	status_col.add_child(_hud_scan)
	_hud_provider = Label.new()
	_hud_provider.add_theme_font_size_override("font_size", 12)
	_hud_provider.add_theme_color_override("font_color", Color(0.72, 0.92, 0.9))
	status_col.add_child(_hud_provider)

	var v_spacer := Control.new()
	v_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(v_spacer)

	var bottom_center := CenterContainer.new()
	bottom_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(bottom_center)
	var bottom_col := VBoxContainer.new()
	bottom_col.add_theme_constant_override("separation", 10)
	bottom_center.add_child(bottom_col)
	var buttons_panel := PanelContainer.new()
	buttons_panel.add_theme_stylebox_override("panel", _make_glass_style(Color(0.07, 0.09, 0.15, 0.72), Color(1, 1, 1, 0.16), 22))
	bottom_col.add_child(buttons_panel)
	var buttons_margin := MarginContainer.new()
	buttons_margin.add_theme_constant_override("margin_left", 12)
	buttons_margin.add_theme_constant_override("margin_right", 12)
	buttons_margin.add_theme_constant_override("margin_top", 10)
	buttons_margin.add_theme_constant_override("margin_bottom", 10)
	buttons_panel.add_child(buttons_margin)
	var buttons_row := HBoxContainer.new()
	buttons_row.add_theme_constant_override("separation", 8)
	buttons_margin.add_child(buttons_row)
	for i in range(MODES.size()):
		var btn := Button.new()
		btn.text = "%d · %s" % [i + 1, String(MODES[i]["title"])]
		btn.custom_minimum_size = Vector2(150, 40)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 13)
		btn.pressed.connect(_apply_mode.bind(i))
		buttons_row.add_child(btn)
		_mode_buttons.append(btn)
	var hint := Label.new()
	hint.text = "1–6 / clic: cambiar modo  ·  Espacio: simular stop/resume del provider  ·  C: simular Room Capture  ·  P: guardar/recuperar snapshot"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0, 0.88))
	hint.add_theme_color_override("font_shadow_color", Color(0.05, 0.07, 0.12, 0.55))
	hint.add_theme_constant_override("shadow_offset_x", 1)
	hint.add_theme_constant_override("shadow_offset_y", 1)
	bottom_col.add_child(hint)
	_update_mode_buttons()


func _make_glass_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0.02, 0.03, 0.08, 0.25)
	sb.shadow_size = 12
	sb.content_margin_left = 4
	sb.content_margin_right = 4
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _update_mode_buttons() -> void:
	for i in range(_mode_buttons.size()):
		var btn := _mode_buttons[i]
		var active := i == _mode_index
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(14)
		sb.content_margin_left = 14
		sb.content_margin_right = 14
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		if active:
			sb.bg_color = Color(0.56, 0.95, 0.9, 0.92)
			sb.border_color = Color(0.85, 1.0, 0.98, 0.9)
			btn.add_theme_color_override("font_color", Color(0.05, 0.12, 0.14))
			btn.add_theme_color_override("font_hover_color", Color(0.05, 0.12, 0.14))
			btn.add_theme_color_override("font_pressed_color", Color(0.05, 0.12, 0.14))
		else:
			sb.bg_color = Color(1, 1, 1, 0.06)
			sb.border_color = Color(1, 1, 1, 0.12)
			btn.add_theme_color_override("font_color", Color(0.86, 0.9, 0.97))
			btn.add_theme_color_override("font_hover_color", Color(1, 1, 1))
			btn.add_theme_color_override("font_pressed_color", Color(1, 1, 1))
		sb.set_border_width_all(1)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_stylebox_override("focus", sb)


func _update_hud() -> void:
	if _hud_title == null:
		return
	var mode: Dictionary = MODES[_mode_index]
	_hud_title.text = String(mode["title"])
	_hud_desc.text = String(mode["desc"])
	var stats: Dictionary = {}
	if _mgr != null:
		stats = _mgr.call("get_stats")
	var blocks := int(stats.get("active_blocks", 0))
	var tris := int(stats.get("triangles", 0))
	var verts := int(stats.get("vertices", 0))
	var scan_state := String(stats.get("scan_state", "frozen"))
	var scan_labels := {
		"idle": "inactivo",
		"scanning": "escaneando",
		"frozen": "congelado",
		"partial": "parcial",
		"degraded": "degradado",
	}
	var scan_label := String(scan_labels.get(scan_state, scan_state))
	var mode_name := String(stats.get("visual_mode_name", ""))
	_hud_metrics.text = "Bloques %d · Triángulos %d · Vértices %d · Estado %s" % [blocks, tris, verts, scan_label]
	if _hud_scan != null:
		if int(mode.get("mgr_mode", -1)) < 0:
			_hud_scan.text = "Overlay de malla: desactivado"
		elif String(mode.get("key", "")) == "collision_only":
			_hud_scan.text = "Colliders activos: %d bloques · malla oculta" % blocks
		else:
			_hud_scan.text = "Modo manager: %s · LOD %d" % [mode_name if not mode_name.is_empty() else "—", int(stats.get("lod", 0))]
	if _hud_provider != null:
		var pstate := "activo" if _provider_state == 1 else ("detenido" if _provider_state == 2 else "inactivo")
		_hud_provider.text = "Provider: %s · %s · %s" % [pstate, _last_capture_text, _last_snapshot_text]


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key_event := event as InputEventKey
	var key: int = int(key_event.keycode)
	if key >= KEY_1 and key <= KEY_6:
		_apply_mode(int(key - KEY_1))
	elif key == KEY_SPACE:
		_provider_state = 2 if _provider_state == 1 else 1
		if _mgr != null:
			_mgr.call("simulate_provider_state_change", "mesh", _provider_state)
	elif key == KEY_C:
		if _mgr != null:
			_mgr.call("trigger_room_capture")
	elif key == KEY_P:
		if _mgr != null:
			if bool(_mgr.call("load_mesh_snapshot")):
				_last_snapshot_text = "Snapshot: recuperado"
			elif bool(_mgr.call("save_mesh_snapshot")):
				_last_snapshot_text = "Snapshot: guardado"
			else:
				_last_snapshot_text = "Snapshot: sin datos"
			_update_hud()


func _on_provider_state_changed(new_state: int) -> void:
	_provider_state = new_state
	_update_hud()


func _on_room_capture_finished(success: bool, xr_result: int) -> void:
	_last_capture_text = "Captura: OK" if success else "Captura: falló (%d)" % xr_result
	_update_hud()


func _on_snapshot_saved(blocks: int) -> void:
	_last_snapshot_text = "Snapshot: guardado (%d)" % blocks
	_update_hud()


func _on_snapshot_restored(blocks: int) -> void:
	_last_snapshot_text = "Snapshot: recuperado (%d)" % blocks
	_update_hud()


func _run_capture_sequence() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)
	for _i in range(4):
		await get_tree().process_frame
	for i in range(MODES.size()):
		_apply_mode(i)
		for _f in range(3):
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		if img == null or img.is_empty():
			printerr("SHOWCASE_CAPTURE empty image for mode %d" % i)
			continue
		var file_name := "mesh_showcase_%02d_%s.png" % [i, String(MODES[i]["key"])]
		var path := _out_dir.path_join(file_name)
		var err := img.save_png(path)
		print("SHOWCASE_CAPTURE %s err=%d size=%dx%d" % [path, err, img.get_width(), img.get_height()])
	print("SHOWCASE_CAPTURE_DONE")
	get_tree().quit(0)
