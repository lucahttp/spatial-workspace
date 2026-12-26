class_name SpatialVolumeRenderer3D
extends Node3D
## Native visionOS-style renderer for the `spatial-ui/v1` 3D schema.
##
## Builds a real Godot 3D scene from a normalized spec: primitives, connectors,
## graphs, charts, callouts, attached 2D UI, terrain, GLTF models and OpenSCAD
## parts. The renderer owns no third-party script directly: shared loaders are
## resolved at runtime so this file stays independent of other modules.

signal callout_clicked(part_id: String, callout_id: String, payload: Dictionary)
signal sub_action_triggered(part_id: String, action: Dictionary)

const RUNTIME_MESH_LOADER_PATH := "res://scripts/ui/runtime_mesh_loader.gd"
const SPATIAL_MAP_DIORAMA_PATH := "res://scripts/ui/spatial_map_diorama.gd"
const SPATIAL_VOLUME_3D_PATH := "res://scripts/ui/spatial_volume_3d.gd"

const DEFAULT_ACCENT := Color(0.62, 0.55, 0.98)
const DEFAULT_MINT := Color(0.45, 0.92, 0.72)
const DEFAULT_SKY := Color(0.42, 0.72, 1.0)
const DEFAULT_LAVENDER := Color(0.62, 0.55, 0.98)

var _part_id: String = ""
var _current_spec: Dictionary = {}
var _nodes_by_id: Dictionary = {}
var _pending_actions: Array[Dictionary] = []

var _content_root: Node3D = null
var _primitives: CSGCombiner3D = null
var _connectors: Node3D = null
var _graphs: Node3D = null
var _charts: Node3D = null
var _callouts: Node3D = null
var _ui_attachments: Node3D = null
var _terrain: Node3D = null
var _meshes: Node3D = null
var _scad: Node3D = null

var _volume: Node3D = null
var _mesh_loader_script: Object = null
var _mesh_loader_loaded: bool = false


func _ready() -> void:
	_ensure_content_root()


# --- Public API -------------------------------------------------------------

## Renders a normalized 3D spec. Returns false when nothing could be built.
func render_spec(spec: Dictionary) -> bool:
	if spec.is_empty():
		return false
	_current_spec = spec.duplicate(true)
	_part_id = str(spec.get("part_id", ""))
	_nodes_by_id.clear()
	_pending_actions.clear()
	_rebuild()

	var root_spec: Variant = spec.get("root", {})
	if not (root_spec is Dictionary):
		return false
	_build_node(root_spec as Dictionary, _content_root)
	_apply_bounds(spec.get("bounds_m", null))

	if _volume != null and is_instance_valid(_volume):
		_attach_to_volume()
	return get_rendered_node_count() > 0


## Returns the built node registered under an id.
func get_node_by_id(id: String) -> Node:
	var node: Variant = _nodes_by_id.get(id, null)
	if node is Node and is_instance_valid(node as Node):
		return node as Node
	return null


## Number of nodes currently rendered.
func get_rendered_node_count() -> int:
	return _nodes_by_id.size()


## The part id of the spec currently rendered.
func get_part_id() -> String:
	return _part_id


## The spec currently rendered.
func get_current_spec() -> Dictionary:
	return _current_spec


## Removes every rendered node.
func clear() -> void:
	_nodes_by_id.clear()
	_pending_actions.clear()
	if _content_root != null and is_instance_valid(_content_root):
		_content_root.get_parent().remove_child(_content_root)
		_content_root.queue_free()
	_content_root = null
	_ensure_content_root()


## Sets the spatial volume that should host the rendered content.
func set_volume(volume: Node3D) -> void:
	_volume = volume


## The spatial volume that hosts the rendered content, when any.
func get_volume() -> Node3D:
	return _volume


# --- Scene setup ------------------------------------------------------------

## Creates the container hierarchy used by the builders.
func _ensure_content_root() -> void:
	if _content_root != null and is_instance_valid(_content_root):
		return
	_content_root = Node3D.new()
	_content_root.name = "SpatialUiContent"
	add_child(_content_root)

	_primitives = CSGCombiner3D.new()
	_primitives.name = "Primitives"
	_content_root.add_child(_primitives)

	_connectors = Node3D.new()
	_connectors.name = "Connectors"
	_content_root.add_child(_connectors)

	_graphs = Node3D.new()
	_graphs.name = "Graphs"
	_content_root.add_child(_graphs)

	_charts = Node3D.new()
	_charts.name = "Charts"
	_content_root.add_child(_charts)

	_callouts = Node3D.new()
	_callouts.name = "Callouts"
	_content_root.add_child(_callouts)

	_ui_attachments = Node3D.new()
	_ui_attachments.name = "UiAttachments"
	_content_root.add_child(_ui_attachments)

	_terrain = Node3D.new()
	_terrain.name = "Terrain"
	_content_root.add_child(_terrain)

	_meshes = Node3D.new()
	_meshes.name = "Meshes"
	_content_root.add_child(_meshes)

	_scad = Node3D.new()
	_scad.name = "OpenScad"
	_content_root.add_child(_scad)


## Wipes the scene and recreates the containers.
func _rebuild() -> void:
	if _content_root != null and is_instance_valid(_content_root):
		_content_root.get_parent().remove_child(_content_root)
		_content_root.queue_free()
	_content_root = null
	_ensure_content_root()


## Hands the built content over to the attached spatial volume.
func _attach_to_volume() -> void:
	if _volume == null or not is_instance_valid(_volume):
		return
	if not _volume.has_method("set_content_node"):
		return
	_volume.call("set_content_node", _content_root, true)


# --- Node dispatch ----------------------------------------------------------

## Builds one node into `parent` and registers it by id.
func _build_node(node: Dictionary, parent: Node3D) -> Node3D:
	var node_type: String = str(node.get("type", "")).to_lower()
	var built: Node3D = null
	match node_type:
		"group", "node3d", "transform", "anchor":
			built = _build_group(node, parent)
		"box", "sphere", "cylinder", "cone", "torus", "capsule", "plane", "primitive":
			built = _build_primitive(node, parent)
		"connector", "edge", "line":
			built = _build_connector(node, parent)
		"graph":
			built = _build_graph(node, parent)
		"chart", "bar_chart_3d":
			built = _build_chart(node, parent)
		"callout", "label", "annotation":
			built = _build_callout(node, parent)
		"ui_attachment", "panel", "html", "web":
			built = _build_ui_attachment(node, parent)
		"terrain", "map":
			built = _build_terrain(node, parent)
		"gltf", "model", "mesh":
			built = _build_model(node, parent)
		"openscad", "scad":
			built = _build_openscad(node, parent)
		"light":
			built = _build_light(node, parent)
		_:
			built = _build_group(node, parent)

	if built == null:
		return null
	_apply_transform(node, built)
	var id: String = str(node.get("id", ""))
	if not id.is_empty():
		_nodes_by_id[id] = built
	_register_sub_actions(node, built)
	return built


## Builds a plain transform group and recurses into its children.
func _build_group(node: Dictionary, parent: Node3D) -> Node3D:
	var group: Node3D = Node3D.new()
	group.name = str(node.get("name", node.get("id", "Group")))
	parent.add_child(group)
	_build_children(node, group)
	return group


## Builds a CSG primitive inside the shared combiner.
func _build_primitive(node: Dictionary, parent: Node3D) -> Node3D:
	var node_type: String = str(node.get("type", "box")).to_lower()
	var size: Vector3 = _size_of(node)
	var accent: Color = _accent_of(node)

	var primitive: CSGShape3D = null
	match node_type:
		"sphere", "capsule":
			primitive = CSGSphere3D.new()
			primitive.radius = maxf(size.x, size.y) * 0.5
			if node_type == "capsule":
				primitive.height = size.y
		"cylinder", "cone":
			primitive = CSGCylinder3D.new()
			primitive.radius = maxf(size.x, size.z) * 0.5
			primitive.height = maxf(size.y, 0.01)
			if node_type == "cone":
				primitive.top_radius = 0.0
		"torus":
			primitive = CSGTorus3D.new()
			primitive.inner_radius = maxf(size.x, size.z) * 0.25
			primitive.outer_radius = maxf(size.x, size.z) * 0.5
		"plane":
			primitive = CSGBox3D.new()
			primitive.size = Vector3(maxf(size.x, 0.01), maxf(size.y, 0.01), maxf(size.z, 0.01))
		_:
			primitive = CSGBox3D.new()
			primitive.size = Vector3(maxf(size.x, 0.01), maxf(size.y, 0.01), maxf(size.z, 0.01))

	primitive.name = str(node.get("name", node.get("id", "Primitive")))
	primitive.use_collision = false
	primitive.material = _material_for(accent, node)
	_primitive_container(parent).add_child(primitive)
	return primitive


## Top level primitives live in the shared CSG combiner so they merge cleanly.
func _primitive_container(parent: Node3D) -> Node3D:
	if parent == _content_root:
		return _primitives
	return parent


## Builds a connector between two registered node ids.
func _build_connector(node: Dictionary, parent: Node3D) -> Node3D:
	var from_id: String = str(node.get("from", node.get("source", "")))
	var to_id: String = str(node.get("to", node.get("target", "")))
	var from_node: Node3D = _node_3d_of(from_id)
	var to_node: Node3D = _node_3d_of(to_id)
	if from_node == null or to_node == null:
		return null

	var accent: Color = _accent_of(node)
	var connector: MeshInstance3D = MeshInstance3D.new()
	connector.name = str(node.get("name", node.get("id", "Connector")))
	var cylinder: CylinderMesh = CylinderMesh.new()
	cylinder.top_radius = 0.012
	cylinder.bottom_radius = 0.012
	cylinder.height = 1.0
	cylinder.radial_segments = 12
	connector.mesh = cylinder
	connector.material_override = _material_for(accent, node)
	parent.add_child(connector)

	var start: Vector3 = from_node.global_position
	var end: Vector3 = to_node.global_position
	var delta: Vector3 = end - start
	connector.global_position = start + delta * 0.5
	if delta.length() > 0.0001:
		var up: Vector3 = Vector3.UP
		if absf(delta.normalized().dot(up)) > 0.99:
			up = Vector3.RIGHT
		connector.look_at(end, up)
	connector.rotate_object_local(Vector3.RIGHT, PI * 0.5)
	return connector


## Builds a node/edge graph.
func _build_graph(node: Dictionary, parent: Node3D) -> Node3D:
	var graph: Node3D = Node3D.new()
	graph.name = str(node.get("name", node.get("id", "Graph")))
	parent.add_child(graph)

	var nodes_v: Variant = node.get("nodes", [])
	var node_entries: Array = []
	if nodes_v is Array:
		node_entries = nodes_v as Array
	var index: int = 0
	for entry_v in node_entries:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v as Dictionary
		var entry_type: String = str(entry.get("type", "box")).to_lower()
		var sphere: CSGSphere3D = CSGSphere3D.new()
		sphere.name = str(entry.get("name", entry.get("id", "Node%d" % index)))
		sphere.radius = 0.12
		sphere.use_collision = false
		sphere.material = _material_for(_accent_of(entry), entry)
		graph.add_child(sphere)
		_apply_transform(entry, sphere)
		var entry_id: String = str(entry.get("id", ""))
		if not entry_id.is_empty():
			_nodes_by_id[entry_id] = sphere
		index += 1

	var edges_v: Variant = node.get("edges", [])
	if edges_v is Array:
		for edge_v in edges_v as Array:
			if not (edge_v is Dictionary):
				continue
			var edge: Dictionary = edge_v as Dictionary
			var edge_node: Dictionary = {
				"type": "connector",
				"from": str(edge.get("from", "")),
				"to": str(edge.get("to", "")),
				"accent": edge.get("accent", DEFAULT_LAVENDER),
			}
			_build_connector(edge_node, graph)
	return graph


## Builds a 3D bar chart.
func _build_chart(node: Dictionary, parent: Node3D) -> Node3D:
	var chart: Node3D = Node3D.new()
	chart.name = str(node.get("name", node.get("id", "Chart")))
	parent.add_child(chart)

	var bars_v: Variant = node.get("bars", [])
	var bars: Array = []
	if bars_v is Array:
		bars = bars_v as Array
	if bars.is_empty():
		return chart

	var accent: Color = _accent_of(node)
	var max_value: float = 0.0
	for bar_v in bars:
		max_value = maxf(max_value, _to_float(_value_of(bar_v)))
	if max_value <= 0.0:
		max_value = 1.0

	var gap: float = 0.04
	var bar_width: float = 0.16
	var spacing: float = bar_width + gap
	var index: int = 0
	for bar_v in bars:
		var box: CSGBox3D = CSGBox3D.new()
		box.name = "Bar%d" % index
		var ratio: float = clampf(_to_float(_value_of(bar_v)) / max_value, 0.05, 1.0)
		var height: float = 0.6 * ratio
		box.size = Vector3(bar_width, height, bar_width)
		box.use_collision = false
		box.material = _material_for(accent, node)
		chart.add_child(box)
		var offset: float = float(index) * spacing - spacing * float(bars.size() - 1) * 0.5
		box.position = Vector3(offset, height * 0.5, 0.0)
		index += 1
	return chart


## Builds a clickable callout anchored in space.
func _build_callout(node: Dictionary, parent: Node3D) -> Node3D:
	var anchor: Node3D = Node3D.new()
	anchor.name = str(node.get("name", node.get("id", "Callout")))
	parent.add_child(anchor)

	var label: Label3D = Label3D.new()
	label.text = str(node.get("text", node.get("label", "")))
	label.font_size = 48
	label.pixel_size = 0.0022
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = _accent_of(node)
	label.no_depth_test = false
	label.outline_size = 8
	label.outline_modulate = Color(0.05, 0.06, 0.12, 0.85)
	anchor.add_child(label)

	var area: Area3D = Area3D.new()
	area.name = "CalloutArea"
	area.input_ray_pickable = true
	anchor.add_child(area)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	var text_size: Vector2 = label.get_size()
	box.size = Vector3(maxf(text_size.x, 0.2) * 0.0022, maxf(text_size.y, 0.1) * 0.0022, 0.05)
	shape.shape = box
	area.add_child(shape)

	var callout_id: String = str(node.get("id", ""))
	area.input_event.connect(_on_callout_input.bind(callout_id, node))
	_register_sub_actions(node, anchor)
	return anchor


## Builds a 2D panel rendered into the 3D scene.
func _build_ui_attachment(node: Dictionary, parent: Node3D) -> Node3D:
	var holder: Node3D = Node3D.new()
	holder.name = str(node.get("name", node.get("id", "UiAttachment")))
	parent.add_child(holder)

	var width: int = maxi(64, int(node.get("width", 512)))
	var height: int = maxi(64, int(node.get("height", 320)))
	var viewport: SubViewport = SubViewport.new()
	viewport.name = "Viewport"
	viewport.size = Vector2i(width, height)
	viewport.transparent_bg = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.disable_3d = true
	holder.add_child(viewport)

	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.10, 0.18, 0.72)
	style.set_corner_radius_all(22)
	style.border_width_left = 1
	style.border_width_right = 1
	style.border_width_top = 1
	style.border_width_bottom = 1
	style.border_color = Color(1, 1, 1, 0.18)
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	style.content_margin_top = 14.0
	style.content_margin_bottom = 14.0
	panel.add_theme_stylebox_override("panel", style)
	viewport.add_child(panel)

	var inner: VBoxContainer = VBoxContainer.new()
	inner.add_theme_constant_override("separation", 6)
	panel.add_child(inner)

	var title: String = str(node.get("title", ""))
	if not title.is_empty():
		var title_label: Label = Label.new()
		title_label.text = title
		title_label.add_theme_font_size_override("font_size", 20)
		title_label.add_theme_color_override("font_color", Color(0.95, 0.95, 1.0))
		inner.add_child(title_label)

	var body: String = str(node.get("text", node.get("body", "")))
	if not body.is_empty():
		var body_label: Label = Label.new()
		body_label.text = body
		body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_label.add_theme_font_size_override("font_size", 15)
		body_label.add_theme_color_override("font_color", Color(0.82, 0.84, 0.92))
		inner.add_child(body_label)

	var url: String = str(node.get("url", node.get("html", "")))
	if not url.is_empty():
		var link: Label = Label.new()
		link.text = url
		link.add_theme_font_size_override("font_size", 13)
		link.add_theme_color_override("font_color", _accent_of(node))
		inner.add_child(link)

	var sprite: Sprite3D = Sprite3D.new()
	sprite.texture = viewport.get_texture()
	sprite.pixel_size = 0.002
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	holder.add_child(sprite)
	return holder


## Builds terrain through the shared diorama builder when it is available.
func _build_terrain(node: Dictionary, parent: Node3D) -> Node3D:
	var holder: Node3D = Node3D.new()
	holder.name = str(node.get("name", node.get("id", "Terrain")))
	parent.add_child(holder)

	if ResourceLoader.exists(SPATIAL_MAP_DIORAMA_PATH):
		var diorama_script: Resource = load(SPATIAL_MAP_DIORAMA_PATH)
		if diorama_script != null and diorama_script.has_method("new"):
			var instance: Object = diorama_script.new()
			if instance is Node3D:
				var diorama: Node3D = instance as Node3D
				holder.add_child(diorama)
				if diorama.has_method("render_spec"):
					diorama.call("render_spec", node)
				return diorama

	var size: Vector3 = _size_of(node)
	if size.x <= 0.0:
		size = Vector3(4.0, 0.2, 4.0)
	var plate: CSGBox3D = CSGBox3D.new()
	plate.name = "TerrainPlate"
	plate.size = Vector3(maxf(size.x, 0.01), maxf(size.y, 0.01), maxf(size.z, 0.01))
	plate.use_collision = false
	plate.material = _material_for(_accent_of(node), node)
	holder.add_child(plate)
	return holder


## Builds a GLTF model through the shared runtime mesh loader.
func _build_model(node: Dictionary, _parent: Node3D) -> Node3D:
	var path: String = str(node.get("path", node.get("src", node.get("url", ""))))
	if path.is_empty():
		return null
	if not _ensure_mesh_loader():
		return null
	if not _script_has_method(_mesh_loader_script, "load_mesh_node_from_file"):
		return null
	var built: Variant = _mesh_loader_script.call("load_mesh_node_from_file", path, _accent_of(node))
	if not (built is Node3D):
		return null
	var model: Node3D = built as Node3D
	_meshes.add_child(model)
	return model


## Builds an OpenSCAD part through the shared runtime mesh loader.
func _build_openscad(node: Dictionary, _parent: Node3D) -> Node3D:
	var code: String = str(node.get("scad", node.get("code", "")))
	if code.is_empty():
		return null
	if not _ensure_mesh_loader():
		return null
	if not _script_has_method(_mesh_loader_script, "request_openscad_compile"):
		return null
	var host: Node3D = Node3D.new()
	host.name = str(node.get("name", node.get("id", "OpenScad")))
	_scad.add_child(host)
	_add_openscad_loading_placeholder(host)
	var sidecar: String = str(node.get("sidecar_url", ""))
	var callback: Callable = _on_openscad_ready.bind(node, host)
	_mesh_loader_script.call("request_openscad_compile", host, code, sidecar, callback)
	return host


## Builds a light source.
func _build_light(node: Dictionary, parent: Node3D) -> Node3D:
	var light: OmniLight3D = OmniLight3D.new()
	light.name = str(node.get("name", node.get("id", "Light")))
	light.light_color = _accent_of(node)
	light.light_energy = _to_float(node.get("intensity", 1.5))
	light.omni_range = maxf(0.5, _to_float(node.get("range", 6.0)))
	parent.add_child(light)
	return light


# --- Handlers ---------------------------------------------------------------

func _on_callout_input(event: InputEvent, callout_id: String, node: Dictionary) -> void:
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.pressed and mouse_event.button_index == MOUSE_BUTTON_LEFT:
			callout_clicked.emit(_part_id, callout_id, _payload_of(node))


func _add_openscad_loading_placeholder(host: Node3D) -> void:
	if host == null or not is_instance_valid(host):
		return
	if host.get_node_or_null("OpenScadLoadingPlaceholder") != null:
		return
	var label := Label3D.new()
	label.name = "OpenScadLoadingPlaceholder"
	label.text = "Compilando OpenSCAD..."
	label.font_size = 32
	label.pixel_size = 0.0018
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color(0.62, 0.55, 0.98, 0.95)
	label.outline_size = 6
	label.outline_modulate = Color(0.04, 0.05, 0.10, 0.80)
	label.position = Vector3(0.0, 0.12, 0.0)
	label.set_meta("openscad_placeholder", true)
	host.add_child(label)


func _clear_openscad_placeholders(host: Node3D) -> void:
	if host == null or not is_instance_valid(host):
		return
	for child in host.get_children():
		if child is HTTPRequest:
			continue
		var lname: String = str(child.name).to_lower()
		if child.has_meta("openscad_placeholder") or lname.contains("placeholder") or lname.contains("loading"):
			host.remove_child(child)
			child.queue_free()


func _set_openscad_placeholder_text(host: Node3D, text: String) -> void:
	if host == null or not is_instance_valid(host):
		return
	var ph := host.get_node_or_null("OpenScadLoadingPlaceholder") as Label3D
	if ph == null or not is_instance_valid(ph):
		_add_openscad_loading_placeholder(host)
		ph = host.get_node_or_null("OpenScadLoadingPlaceholder") as Label3D
	if ph != null and is_instance_valid(ph):
		ph.text = text
		ph.modulate = Color(1.0, 0.55, 0.58, 0.95)


func _on_openscad_ready(result: Variant = null, node: Dictionary = {}, host_hint: Node3D = null) -> void:
	var id: String = str(node.get("id", ""))
	var host: Node3D = null
	if host_hint != null and is_instance_valid(host_hint):
		host = host_hint
	if host == null and not id.is_empty():
		var by_id: Node = get_node_by_id(id)
		if by_id is Node3D and is_instance_valid(by_id):
			host = by_id as Node3D
	if host == null or not is_instance_valid(host):
		return

	var res: Dictionary = {}
	if result is Dictionary:
		res = result as Dictionary
	if not bool(res.get("ok", false)):
		_set_openscad_placeholder_text(host, "OpenSCAD: %s" % str(res.get("error", "error")))
		host.set_meta("openscad_ready", false)
		return

	var mesh_v: Variant = res.get("node", null)
	if not (mesh_v is Node3D) or not is_instance_valid(mesh_v as Node3D):
		_set_openscad_placeholder_text(host, "OpenSCAD: malla vacia")
		host.set_meta("openscad_ready", false)
		return

	var mesh_node: Node3D = mesh_v as Node3D
	_clear_openscad_placeholders(host)
	if mesh_node.get_parent() != null:
		mesh_node.get_parent().remove_child(mesh_node)
	host.add_child(mesh_node)
	_fit_openscad_mesh_to_host(mesh_node, node)
	host.set_meta("openscad_ready", true)


func _fit_openscad_mesh_to_host(mesh_node: Node3D, node: Dictionary) -> void:
	if mesh_node == null or not is_instance_valid(mesh_node):
		return
	var bounds: Dictionary = _subtree_relative_aabb(mesh_node)
	if not bool(bounds.get("valid", false)):
		return
	var box: AABB = bounds.get("aabb", AABB())
	var size: Vector3 = box.size
	var longest: float = maxf(size.x, maxf(size.y, size.z))
	if longest <= 0.0001:
		return
	var target_extent: float = clampf(_to_float(node.get("fit_size", 0.42)), 0.05, 5.0)
	var fit_scale: float = clampf(target_extent / longest, 0.0001, 10000.0)
	mesh_node.scale = Vector3.ONE * fit_scale
	var center: Vector3 = box.position + size * 0.5
	mesh_node.position = Vector3(
		-center.x * fit_scale,
		-box.position.y * fit_scale,
		-center.z * fit_scale
	)


## Computes the AABB of a subtree relative to `root` (ignoring root transform).
func _subtree_relative_aabb(root: Node3D) -> Dictionary:
	var result := AABB()
	var has_result: bool = false
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var current: Node = item[0] as Node
		var xf: Transform3D = item[1] as Transform3D
		if current is VisualInstance3D:
			var local_box: AABB = (current as VisualInstance3D).get_aabb()
			if local_box.size.length_squared() > 0.0000001:
				var p: Vector3 = local_box.position
				var s: Vector3 = local_box.size
				var corners: Array[Vector3] = [
					p,
					p + Vector3(s.x, 0.0, 0.0),
					p + Vector3(0.0, s.y, 0.0),
					p + Vector3(0.0, 0.0, s.z),
					p + Vector3(s.x, s.y, 0.0),
					p + Vector3(s.x, 0.0, s.z),
					p + Vector3(0.0, s.y, s.z),
					p + s,
				]
				for corner in corners:
					var pt: Vector3 = xf * corner
					if not has_result:
						result = AABB(pt, Vector3.ZERO)
						has_result = true
					else:
						result = result.expand(pt)
		for child in current.get_children():
			if child is Node3D:
				stack.append([child, xf * (child as Node3D).transform])
	if not has_result:
		return {"valid": false, "aabb": AABB()}
	return {"valid": true, "aabb": result}


# --- Helpers ----------------------------------------------------------------

## Builds the children of a node into `parent`.
func _build_children(node: Dictionary, parent: Node3D) -> void:
	var children_v: Variant = node.get("children", [])
	if not (children_v is Array):
		return
	for child_v in children_v as Array:
		if child_v is Dictionary:
			_build_node(child_v as Dictionary, parent)


## Applies position, rotation and scale of a spec node to a built node.
func _apply_transform(node: Dictionary, built: Node3D) -> void:
	var position: Vector3 = _vector_of(node.get("position", node.get("pos", [0, 0, 0])))
	built.position = position
	var rotation: Vector3 = _vector_of(node.get("rotation", [0, 0, 0]))
	built.rotation_degrees = rotation
	var scale: Vector3 = _vector_of(node.get("scale", [1, 1, 1]))
	if scale.x == 0.0 and scale.y == 0.0 and scale.z == 0.0:
		scale = Vector3.ONE
	built.scale = scale


## Scales the whole content so it fits the requested bounds.
func _apply_bounds(bounds: Variant) -> void:
	if _content_root == null or not is_instance_valid(_content_root):
		return
	if not (bounds is Vector3):
		return
	var box: Vector3 = bounds as Vector3
	var longest: float = maxf(box.x, maxf(box.y, box.z))
	if longest <= 0.01:
		return
	var combined: AABB = _compute_aabb(_content_root)
	var size: Vector3 = combined.size
	var extent: float = maxf(size.x, maxf(size.y, size.z))
	if extent <= 0.0001:
		return
	_content_root.scale = Vector3.ONE * clampf(longest / extent, 0.05, 20.0)


## Computes the combined bounding box of a subtree.
func _compute_aabb(node: Node) -> AABB:
	var result: AABB = AABB()
	var has_result: bool = false
	for child in node.get_children():
		var child_box: AABB = _compute_aabb(child)
		if child_box.size.length_squared() <= 0.000001:
			continue
		if not has_result:
			result = child_box
			has_result = true
		else:
			result = result.merge(child_box)
	return result


## Resolves a registered id to its built node.
func _node_3d_of(id: String) -> Node3D:
	var node: Node = get_node_by_id(id)
	if node is Node3D:
		return node as Node3D
	return null


## Creates a translucent standard material.
func _material_for(color: Color, node: Dictionary) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	var alpha: float = clampf(_to_float(node.get("opacity", 0.85)), 0.0, 1.0)
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.roughness = 0.28
	material.metallic = 0.05
	if bool(node.get("emissive", false)):
		material.emission_enabled = true
		material.emission = Color(color.r, color.g, color.b)
		material.emission_energy_multiplier = 0.6
	return material


## Resolves the accent colour of a node.
func _accent_of(node: Dictionary) -> Color:
	var accent: Variant = node.get("accent", node.get("color", null))
	if accent is Color:
		return accent as Color
	if accent is String:
		return _color_from_string(str(accent))
	return DEFAULT_LAVENDER


## Maps a colour name to a palette colour.
func _color_from_string(name: String) -> Color:
	var key: String = name.to_lower()
	match key:
		"mint", "green":
			return DEFAULT_MINT
		"lavender", "purple":
			return DEFAULT_LAVENDER
		"sky", "blue":
			return DEFAULT_SKY
		"accent":
			return DEFAULT_ACCENT
		"red", "danger":
			return Color(1.0, 0.36, 0.42)
		"orange", "warn":
			return Color(1.0, 0.62, 0.25)
		"yellow":
			return Color(0.98, 0.85, 0.30)
		"white":
			return Color(1, 1, 1)
		"black":
			return Color(0.05, 0.05, 0.07)
		_:
			return DEFAULT_LAVENDER


## Reads the size of a node, defaulting to one metre cube.
func _size_of(node: Dictionary) -> Vector3:
	var size: Variant = node.get("size", node.get("dimensions", null))
	if size is Vector3:
		return size as Vector3
	if size is Array and (size as Array).size() >= 3:
		var values: Array = size as Array
		return Vector3(_to_float(values[0]), _to_float(values[1]), _to_float(values[2]))
	return Vector3(0.4, 0.4, 0.4)


## Reads a vector from a Vector3 or a three element array.
func _vector_of(value: Variant) -> Vector3:
	if value is Vector3:
		return value as Vector3
	if value is Array and (value as Array).size() >= 3:
		var values: Array = value as Array
		return Vector3(_to_float(values[0]), _to_float(values[1]), _to_float(values[2]))
	return Vector3.ZERO


## Converts a value to float safely.
func _to_float(value: Variant) -> float:
	if value is float or value is int:
		return float(value)
	if value is String:
		return float(value.to_float())
	return 0.0


## Returns the numeric value of a chart entry.
func _value_of(entry: Variant) -> Variant:
	if entry is Dictionary:
		return (entry as Dictionary).get("value", 0.0)
	return entry


## Builds the payload sent with a callout click.
func _payload_of(node: Dictionary) -> Dictionary:
	var payload: Dictionary = {"id": str(node.get("id", ""))}
	for key in ["text", "label", "title", "value", "url"]:
		if node.has(key):
			payload[key] = node[key]
	var action: Variant = node.get("action", null)
	if action is Dictionary:
		payload["action"] = action
	return payload


## Registers the sub actions of a node so they can be triggered later.
func _register_sub_actions(node: Dictionary, built: Node3D) -> void:
	var actions_v: Variant = node.get("actions", node.get("subActions", []))
	if not (actions_v is Array):
		return
	for action_v in actions_v as Array:
		if not (action_v is Dictionary):
			continue
		var action: Dictionary = action_v as Dictionary
		var action_id: String = str(action.get("id", ""))
		if action_id.is_empty():
			action_id = "action_%d" % _pending_actions.size()
		_pending_actions.append({
			"id": action_id,
			"action": action,
			"node": built,
			"part_id": str(node.get("id", "")),
		})


## Triggers a registered sub action by id. Returns false when unknown.
func trigger_action(action_id: String) -> bool:
	for entry_v in _pending_actions:
		if not (entry_v is Dictionary):
			continue
		var entry: Dictionary = entry_v as Dictionary
		if str(entry.get("id", "")) == action_id:
			var action: Dictionary = entry.get("action", {})
			sub_action_triggered.emit(_part_id, action.duplicate(true))
			return true
	return false


## All registered sub action ids.
func get_action_ids() -> Array:
	var ids: Array = []
	for entry_v in _pending_actions:
		if entry_v is Dictionary:
			ids.append(str((entry_v as Dictionary).get("id", "")))
	return ids


## Loads the shared runtime mesh loader on first use.
func _ensure_mesh_loader() -> bool:
	if _mesh_loader_loaded:
		return _mesh_loader_script != null
	_mesh_loader_loaded = true
	if not ResourceLoader.exists(RUNTIME_MESH_LOADER_PATH):
		return false
	var script: Resource = load(RUNTIME_MESH_LOADER_PATH)
	if script == null:
		return false
	_mesh_loader_script = script
	return true


## Checks a script resource for a method, including static ones.
func _script_has_method(script: Resource, method_name: String) -> bool:
	if script == null:
		return false
	if not (script is Object and (script as Object).has_method("get_script_method_list")):
		return false
	for method_v in (script as Object).call("get_script_method_list"):
		if method_v is Dictionary:
			if str((method_v as Dictionary).get("name", "")) == method_name:
				return true
	return false
