class_name SpatialGuideOverlay
extends Node3D
## Ephemeral 3D Guide Mode annotations (arrow / box / circle / step).
##
## Rendered in a clean visionOS luminous sky-glass style: translucent emissive
## primitives, a floating billboard pill label and automatic fade-out after
## `duration_sec` (default 5 s). Guides never mutate the workspace; they anchor
## near a world position or follow a target Node3D.

signal guide_shown(primitive: String, label: String, duration_sec: float)
signal guide_expired(primitive: String, label: String)

const DEFAULT_DURATION_SEC := 5.0
const MIN_DURATION_SEC := 0.2
const MAX_DURATION_SEC := 120.0
const FADE_OUT_SEC := 0.7
const APPEAR_SEC := 0.18
const LABEL_HEIGHT := 0.18
const PILL_BACKDROP_COLOR := Color(0.06, 0.09, 0.16, 0.62)
const LABEL_COLOR := Color(0.96, 0.98, 1.0, 1.0)
const SKY_GLASS := Color(0.42, 0.78, 1.0, 0.62)
const SKY_GLASS_SOFT := Color(0.70, 0.89, 1.0, 0.28)
const SKY_EMISSION := Color(0.42, 0.80, 1.0)

var _guides: Array[Dictionary] = []


func _ready() -> void:
	if not is_in_group("spatial_guide_overlay"):
		add_to_group("spatial_guide_overlay")


func _process(delta: float) -> void:
	if _guides.is_empty():
		return
	var i: int = _guides.size() - 1
	while i >= 0:
		var entry: Dictionary = _guides[i]
		var elapsed: float = float(entry.get("elapsed", 0.0)) + delta
		entry["elapsed"] = elapsed
		var duration: float = float(entry.get("duration", DEFAULT_DURATION_SEC))
		var alive: bool = elapsed < duration
		if not alive:
			var root_v: Variant = entry.get("root", null)
			if root_v is Node3D and is_instance_valid(root_v as Node3D):
				(root_v as Node3D).queue_free()
			var prim: String = str(entry.get("primitive", ""))
			var lbl_text: String = str(entry.get("label", ""))
			_guides.remove_at(i)
			guide_expired.emit(prim, lbl_text)
			i -= 1
			continue
		var target_v: Variant = entry.get("target_node", null)
		if target_v is Node3D and is_instance_valid(target_v as Node3D):
			var target: Node3D = target_v as Node3D
			var root_node: Node3D = entry.get("root", null) as Node3D
			if root_node != null and is_instance_valid(root_node):
				_set_world_position(root_node, _node_world_pos(target))
		var appear: float = clampf(elapsed / APPEAR_SEC, 0.0, 1.0)
		var remaining: float = duration - elapsed
		var fade: float = clampf(remaining / FADE_OUT_SEC, 0.0, 1.0)
		var factor: float = minf(smoothstep(0.0, 1.0, appear), smoothstep(0.0, 1.0, fade))
		_apply_fade(entry, factor)
		var root_scale_v: Variant = entry.get("root", null)
		if root_scale_v is Node3D and is_instance_valid(root_scale_v as Node3D):
			var sc: float = lerpf(0.86, 1.0, appear)
			(root_scale_v as Node3D).scale = Vector3.ONE * sc
		i -= 1


# --- Public API -------------------------------------------------------------

## Shows a Guide annotation anchored at `target_pos` in world space.
## `primitive` is one of: arrow, box, circle, step.
func show_guide(
	target_pos: Vector3,
	primitive: String = "arrow",
	label: String = "",
	duration_sec: float = DEFAULT_DURATION_SEC
) -> Node3D:
	return _spawn_guide(target_pos, primitive, label, duration_sec, null)


## Shows a Guide annotation anchored to a target Node3D (follows it while alive).
func show_guide_for_node(
	target_node: Node3D,
	primitive: String = "arrow",
	label: String = "",
	duration_sec: float = DEFAULT_DURATION_SEC
) -> Node3D:
	if target_node == null or not is_instance_valid(target_node):
		return null
	return _spawn_guide(_node_world_pos(target_node), primitive, label, duration_sec, target_node)


func clear_guides() -> void:
	for entry in _guides:
		var root_v: Variant = entry.get("root", null)
		if root_v is Node3D and is_instance_valid(root_v as Node3D):
			(root_v as Node3D).queue_free()
	_guides.clear()


func get_active_guide_count() -> int:
	return _guides.size()


# --- Construction -----------------------------------------------------------

func _spawn_guide(
	target_pos: Vector3,
	primitive: String,
	label: String,
	duration_sec: float,
	target_node: Node3D
) -> Node3D:
	var clean_prim: String = primitive.strip_edges().to_lower()
	if not (clean_prim in ["arrow", "box", "circle", "step"]):
		clean_prim = "arrow"
	var duration: float = clampf(duration_sec, MIN_DURATION_SEC, MAX_DURATION_SEC)
	if duration_sec <= 0.0:
		duration = DEFAULT_DURATION_SEC
	var pill_text: String = label.strip_edges()
	if pill_text.is_empty():
		pill_text = "Paso" if clean_prim == "step" else clean_prim.capitalize()

	var root := Node3D.new()
	root.name = "SpatialGuide_%s_%d" % [clean_prim, _guides.size() + 1]
	root.set_meta("guide_primitive", clean_prim)
	add_child(root)
	_set_world_position(root, target_pos)

	var materials: Array[StandardMaterial3D] = []
	match clean_prim:
		"box":
			_build_box(root, materials)
		"circle":
			_build_circle(root, materials)
		"step":
			_build_step(root, materials)
		_:
			_build_arrow(root, materials)

	var pill_mat := _make_glass_material(PILL_BACKDROP_COLOR, SKY_EMISSION, 0.0, false)
	pill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pill_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	pill_mat.no_depth_test = true
	pill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	materials.append(pill_mat)

	var pill_w: float = clampf(0.07 + float(pill_text.length()) * 0.017, 0.14, 0.72)
	var pill_h: float = 0.062
	var pill_mesh := MeshInstance3D.new()
	pill_mesh.name = "LabelPillBackdrop"
	var quad := QuadMesh.new()
	quad.size = Vector2(pill_w, pill_h)
	pill_mesh.mesh = quad
	pill_mesh.material_override = pill_mat
	pill_mesh.position = Vector3(0.0, LABEL_HEIGHT, 0.0)
	pill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(pill_mesh)

	var label_node := Label3D.new()
	label_node.name = "LabelPill"
	label_node.text = pill_text
	label_node.font_size = 40
	label_node.pixel_size = 0.00135
	label_node.modulate = LABEL_COLOR
	label_node.outline_size = 0
	label_node.outline_modulate = Color(0.03, 0.05, 0.10, 0.0)
	label_node.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label_node.no_depth_test = true
	label_node.shaded = false
	label_node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label_node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label_node.position = Vector3(0.0, LABEL_HEIGHT, 0.004)
	root.add_child(label_node)

	var entry: Dictionary = {
		"root": root,
		"primitive": clean_prim,
		"label": pill_text,
		"elapsed": 0.0,
		"duration": duration,
		"target_node": target_node,
		"materials": materials,
		"label_node": label_node,
	}
	_guides.append(entry)
	_apply_fade(entry, 0.0)
	guide_shown.emit(clean_prim, pill_text, duration)
	return root


func _build_arrow(root: Node3D, materials: Array[StandardMaterial3D]) -> void:
	var mat_shaft := _make_glass_material(SKY_GLASS, SKY_EMISSION, 1.15, true)
	var mat_tip := _make_glass_material(SKY_GLASS.lightened(0.15), SKY_EMISSION, 1.45, true)
	materials.append(mat_shaft)
	materials.append(mat_tip)

	var shaft := MeshInstance3D.new()
	shaft.name = "ArrowShaft"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.008
	cyl.bottom_radius = 0.008
	cyl.height = 0.20
	cyl.radial_segments = 20
	cyl.rings = 1
	shaft.mesh = cyl
	shaft.material_override = mat_shaft
	shaft.position = Vector3(0.0, 0.19, 0.0)
	shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(shaft)

	var tip := MeshInstance3D.new()
	tip.name = "ArrowTip"
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 0.030
	cone.height = 0.09
	cone.radial_segments = 24
	cone.rings = 1
	tip.mesh = cone
	tip.material_override = mat_tip
	tip.position = Vector3(0.0, 0.045, 0.0)
	tip.rotation_degrees = Vector3(180.0, 0.0, 0.0)
	tip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(tip)


func _build_box(root: Node3D, materials: Array[StandardMaterial3D]) -> void:
	var mat_fill := _make_glass_material(SKY_GLASS_SOFT, SKY_EMISSION, 0.85, true)
	var mat_border := _make_glass_material(SKY_GLASS.lightened(0.2), SKY_EMISSION, 1.4, true)
	materials.append(mat_fill)
	materials.append(mat_border)

	var size := Vector3(0.26, 0.16, 0.016)
	var box := MeshInstance3D.new()
	box.name = "GuideBox"
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	box.mesh = box_mesh
	box.material_override = mat_fill
	box.position = Vector3(0.0, size.y * 0.5 + 0.01, 0.0)
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(box)

	# Thin luminous frame bars around the glass box (clean sky highlight).
	var hw: float = size.x * 0.5
	var hh: float = size.y * 0.5
	var t: float = 0.005
	var edge_specs := [
		[Vector3(0.0, hh, 0.0), Vector3(size.x + t, t, t)],
		[Vector3(0.0, -hh, 0.0), Vector3(size.x + t, t, t)],
		[Vector3(-hw, 0.0, 0.0), Vector3(t, size.y + t, t)],
		[Vector3(hw, 0.0, 0.0), Vector3(t, size.y + t, t)],
	]
	for i in range(edge_specs.size()):
		var spec: Array = edge_specs[i]
		var bar := MeshInstance3D.new()
		bar.name = "BoxEdge%d" % i
		var bar_mesh := BoxMesh.new()
		bar_mesh.size = spec[1] as Vector3
		bar.mesh = bar_mesh
		bar.material_override = mat_border
		bar.position = Vector3(0.0, size.y * 0.5 + 0.01, 0.0) + (spec[0] as Vector3)
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(bar)


func _build_circle(root: Node3D, materials: Array[StandardMaterial3D]) -> void:
	var mat_ring := _make_glass_material(SKY_GLASS, SKY_EMISSION, 1.35, true)
	var mat_disc := _make_glass_material(SKY_GLASS_SOFT, SKY_EMISSION, 0.6, true)
	materials.append(mat_ring)
	materials.append(mat_disc)

	var ring := MeshInstance3D.new()
	ring.name = "GuideCircle"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.074
	torus.outer_radius = 0.090
	torus.rings = 40
	torus.ring_segments = 14
	ring.mesh = torus
	ring.material_override = mat_ring
	ring.position = Vector3(0.0, 0.04, 0.0)
	ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)

	var disc := MeshInstance3D.new()
	disc.name = "GuideCircleGlass"
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.072
	cyl.bottom_radius = 0.072
	cyl.height = 0.003
	cyl.radial_segments = 36
	cyl.rings = 1
	disc.mesh = cyl
	disc.material_override = mat_disc
	disc.position = Vector3(0.0, 0.04, 0.0)
	disc.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(disc)


func _build_step(root: Node3D, materials: Array[StandardMaterial3D]) -> void:
	var mat_ring := _make_glass_material(SKY_GLASS, SKY_EMISSION, 1.35, true)
	var mat_dot := _make_glass_material(SKY_GLASS.lightened(0.25), SKY_EMISSION, 1.6, true)
	materials.append(mat_ring)
	materials.append(mat_dot)

	var ring := MeshInstance3D.new()
	ring.name = "GuideStepRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.070
	torus.outer_radius = 0.084
	torus.rings = 36
	torus.ring_segments = 12
	ring.mesh = torus
	ring.material_override = mat_ring
	ring.position = Vector3(0.0, 0.04, 0.0)
	ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)

	var dot := MeshInstance3D.new()
	dot.name = "GuideStepDot"
	var sphere := SphereMesh.new()
	sphere.radius = 0.022
	sphere.height = 0.044
	sphere.radial_segments = 20
	sphere.rings = 10
	dot.mesh = sphere
	dot.material_override = mat_dot
	dot.position = Vector3(0.0, 0.04, 0.0)
	dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(dot)


# --- Materials / fade helpers ----------------------------------------------

func _make_glass_material(
	base_color: Color,
	emission_color: Color,
	emission_energy: float,
	use_emission: bool
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.albedo_color = base_color
	mat.metallic = 0.05
	mat.roughness = 0.18
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.rim_enabled = true
	mat.rim = 0.65
	mat.rim_tint = 0.35
	if use_emission:
		mat.emission_enabled = true
		mat.emission = emission_color
		mat.emission_energy_multiplier = emission_energy
	mat.set_meta("guide_base_alpha", base_color.a)
	mat.set_meta("guide_base_emission", emission_energy if use_emission else 0.0)
	return mat


func _apply_fade(entry: Dictionary, factor: float) -> void:
	var clamped: float = clampf(factor, 0.0, 1.0)
	var mats_v: Variant = entry.get("materials", [])
	if mats_v is Array:
		for raw in (mats_v as Array):
			if raw is StandardMaterial3D:
				var mat: StandardMaterial3D = raw as StandardMaterial3D
				var base_alpha: float = float(mat.get_meta("guide_base_alpha", mat.albedo_color.a))
				var color: Color = mat.albedo_color
				color.a = base_alpha * clamped
				mat.albedo_color = color
				if mat.emission_enabled:
					var base_em: float = float(mat.get_meta("guide_base_emission", 1.0))
					mat.emission_energy_multiplier = base_em * (0.30 + 0.70 * clamped)
	var label_v: Variant = entry.get("label_node", null)
	if label_v is Label3D and is_instance_valid(label_v as Label3D):
		var label_node: Label3D = label_v as Label3D
		var lc: Color = LABEL_COLOR
		lc.a = clamped
		label_node.modulate = lc
		var oc: Color = label_node.outline_modulate
		oc.a = clamped * 0.6
		label_node.outline_modulate = oc


func _node_world_pos(node: Node3D) -> Vector3:
	if node == null or not is_instance_valid(node):
		return Vector3.ZERO
	if node.is_inside_tree():
		return node.global_position
	return node.position


func _set_world_position(node: Node3D, world_pos: Vector3) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.is_inside_tree() and is_inside_tree():
		node.global_position = world_pos
	else:
		node.position = world_pos
