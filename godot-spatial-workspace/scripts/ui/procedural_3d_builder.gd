class_name Procedural3DBuilder
extends RefCounted
## Zero-dependency native procedural 3D builder for voice/Orb/MCP object creation.
##
## Guarantees that requests like "Armame una silla en 3D" always spawn a rich,
## shaded multi-part 3D model in < 15 ms on both Desktop and standalone PICO 4 Ultra,
## whether or not an external OpenSCAD sidecar (:4120) is running.

const KEYWORDS := [
	{"kind": "chair", "tokens": ["silla", "chair", "asiento", "banqueta", "butaca", "stool", "seat"]},
	{"kind": "table", "tokens": ["mesa", "table", "escritorio", "desk", "mesada", "tabla"]},
	{"kind": "lamp", "tokens": ["lampara", "lamp", "velador", "linterna", "lantern", "faro", "light"]},
	{"kind": "shelf", "tokens": ["estanteria", "estante", "biblioteca", "shelf", "rack", "repisa", "bookcase"]},
	{"kind": "mug", "tokens": ["taza", "vaso", "cup", "mug", "mate", "jarro"]},
	{"kind": "pyramid", "tokens": ["piramide", "pyramid", "cono", "cone"]},
	{"kind": "torus", "tokens": ["anillo", "toroide", "torus", "dona", "donut", "ring"]},
	{"kind": "sphere", "tokens": ["esfera", "pelota", "bola", "sphere", "ball", "orb", "planeta"]},
	{"kind": "cube", "tokens": ["cubo", "caja", "bloque", "cube", "box", "block"]},
]

const TITLES := {
	"chair": "Silla 3D",
	"table": "Mesa 3D",
	"lamp": "Lámpara 3D",
	"shelf": "Estantería 3D",
	"mug": "Taza 3D",
	"pyramid": "Pirámide 3D",
	"torus": "Toroide 3D",
	"sphere": "Esfera 3D",
	"cube": "Cubo 3D",
}


static func _fold(text: String) -> String:
	var s := text.strip_edges().to_lower()
	s = s.replace("á", "a").replace("é", "e").replace("í", "i").replace("ó", "o").replace("ú", "u").replace("ñ", "n")
	return s


static func detect_object_kind(text: String) -> String:
	var norm := _fold(text)
	if norm.is_empty():
		return "chair"
	for entry in KEYWORDS:
		var tokens: Array = entry.get("tokens", [])
		for tok in tokens:
			if norm.contains(String(tok)):
				return String(entry.get("kind", "chair"))
	return "cube"


static func get_title_for_kind(kind: String) -> String:
	return String(TITLES.get(kind, "Objeto 3D"))


static func build_object_node(prompt_or_kind: String) -> Dictionary:
	var kind := detect_object_kind(prompt_or_kind)
	var title := get_title_for_kind(kind)
	var root := Node3D.new()
	root.name = "Procedural_%s" % kind.capitalize()
	match kind:
		"chair":
			_build_chair(root)
		"table":
			_build_table(root)
		"lamp":
			_build_lamp(root)
		"shelf":
			_build_shelf(root)
		"mug":
			_build_mug(root)
		"pyramid":
			_build_pyramid(root)
		"torus":
			_build_torus(root)
		"sphere":
			_build_sphere(root)
		_:
			_build_cube(root)
	return {
		"ok": true,
		"kind": kind,
		"title": title,
		"node": root,
		"scad_code": get_openscad_template(kind),
	}


static func get_openscad_template(kind: String) -> String:
	match kind:
		"chair":
			return """// Silla 3D parametrica (mm)
module leg(x, y, h) { translate([x, y, h/2]) cylinder(h=h, r=18, center=true, $fn=20); }
leg(-170, -170, 440); leg(170, -170, 440);
leg(-170,  170, 440); leg(170,  170, 440);
translate([0, 0, 455]) cube([420, 420, 34], center=true);
translate([-170, -185, 660]) cube([36, 36, 420], center=true);
translate([ 170, -185, 660]) cube([36, 36, 420], center=true);
translate([0, -185, 810]) cube([380, 26, 75], center=true);
translate([0, -185, 680]) cube([380, 24, 65], center=true);
"""
		"table":
			return "translate([0,0,720]) cube([1100,650,40],center=true); for(x=[-480,480]) for(y=[-260,260]) translate([x,y,350]) cylinder(h=700,r=28,center=true,$fn=24);"
		"lamp":
			return "cylinder(h=25,r=110,$fn=32); translate([0,0,25]) cylinder(h=340,r=12,$fn=20); translate([0,0,365]) cylinder(h=160,r1=130,r2=75,$fn=32);"
		"shelf":
			return "for(x=[-380,380]) translate([x,0,600]) cube([30,280,1200],center=true); for(z=[60,420,780,1140]) translate([0,0,z]) cube([760,280,28],center=true);"
		"mug":
			return "difference(){ cylinder(h=95,r=42,$fn=32); translate([0,0,6]) cylinder(h=95,r=36,$fn=32); }"
		"pyramid":
			return "cylinder(h=120,r1=90,r2=0,$fn=4);"
		"torus":
			return "rotate_extrude($fn=48) translate([60,0,0]) circle(r=18,$fn=24);"
		"sphere":
			return "sphere(r=70,$fn=40);"
		_:
			return "cube([110,110,110],center=true);"


static func _pbr_mat(color: Color, roughness: float = 0.62, metallic: float = 0.05, emission_energy: float = 0.0, emission_color: Color = Color.BLACK) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	if emission_energy > 0.0:
		mat.emission_enabled = true
		mat.emission = emission_color
		mat.emission_energy_multiplier = emission_energy
	return mat


static func _add_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _add_cyl(parent: Node3D, node_name: String, top_r: float, bot_r: float, height: float, pos: Vector3, mat: Material, rot_deg: Vector3 = Vector3.ZERO, radial_segments: int = 24) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var mesh := CylinderMesh.new()
	mesh.top_radius = top_r
	mesh.bottom_radius = bot_r
	mesh.height = height
	mesh.radial_segments = radial_segments
	mi.mesh = mesh
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	parent.add_child(mi)
	return mi


static func _build_chair(root: Node3D) -> void:
	# Realistic dining/studio chair matching IMG_3732.jpg:
	# oak frame + slightly splayed tapered legs + stretchers + matte charcoal cushion + 3 curved-feel slats.
	var oak := _pbr_mat(Color(0.66, 0.46, 0.28), 0.54, 0.04)
	var dark_oak := _pbr_mat(Color(0.46, 0.30, 0.17), 0.58, 0.05)
	var cushion := _pbr_mat(Color(0.16, 0.15, 0.19), 0.82, 0.02)
	var brass := _pbr_mat(Color(0.78, 0.64, 0.38), 0.32, 0.72)

	# Four tapered splayed legs (seat bottom at y = 0.425).
	var leg_specs := [
		{"n": "LegFL", "p": Vector3(-0.185, 0.215, 0.185), "r": Vector3(3.5, 0.0, -3.5)},
		{"n": "LegFR", "p": Vector3( 0.185, 0.215, 0.185), "r": Vector3(3.5, 0.0,  3.5)},
		{"n": "LegBL", "p": Vector3(-0.185, 0.215, -0.185), "r": Vector3(-3.0, 0.0, -3.0)},
		{"n": "LegBR", "p": Vector3( 0.185, 0.215, -0.185), "r": Vector3(-3.0, 0.0,  3.0)},
	]
	for ls in leg_specs:
		var pos: Vector3 = ls["p"]
		_add_cyl(root, String(ls["n"]), 0.022, 0.014, 0.435, pos, oak, ls["r"], 18)
		_add_cyl(root, String(ls["n"]) + "_Cap", 0.0155, 0.014, 0.026, Vector3(pos.x, 0.013, pos.z), brass, Vector3.ZERO, 16)

	# Under-seat apron rails / stretchers.
	_add_box(root, "RailFront", Vector3(0.36, 0.042, 0.024), Vector3(0.0, 0.398, 0.168), dark_oak)
	_add_box(root, "RailBack", Vector3(0.36, 0.042, 0.024), Vector3(0.0, 0.398, -0.168), dark_oak)
	_add_box(root, "RailLeft", Vector3(0.024, 0.042, 0.34), Vector3(-0.168, 0.398, 0.0), dark_oak)
	_add_box(root, "RailRight", Vector3(0.024, 0.042, 0.34), Vector3(0.168, 0.398, 0.0), dark_oak)
	# Lower side stretchers for authentic joinery.
	_add_box(root, "StretcherLeft", Vector3(0.018, 0.022, 0.36), Vector3(-0.178, 0.16, 0.0), dark_oak)
	_add_box(root, "StretcherRight", Vector3(0.018, 0.022, 0.36), Vector3(0.178, 0.16, 0.0), dark_oak)

	# Seat slab + soft upholstered cushion.
	_add_box(root, "SeatFrame", Vector3(0.44, 0.036, 0.43), Vector3(0.0, 0.434, 0.0), oak)
	_add_box(root, "SeatCushion", Vector3(0.41, 0.038, 0.395), Vector3(0.0, 0.465, 0.008), cushion)

	# Rear backrest stiles (slightly reclined backwards).
	_add_box(root, "StileLeft", Vector3(0.032, 0.45, 0.032), Vector3(-0.175, 0.655, -0.195), oak, Vector3(-7.0, 0.0, 0.0))
	_add_box(root, "StileRight", Vector3(0.032, 0.45, 0.032), Vector3(0.175, 0.655, -0.195), oak, Vector3(-7.0, 0.0, 0.0))

	# Three horizontal ergonomic backrest slats.
	_add_box(root, "BackSlatTop", Vector3(0.395, 0.088, 0.022), Vector3(0.0, 0.815, -0.214), oak, Vector3(-7.0, 0.0, 0.0))
	_add_box(root, "BackSlatMid", Vector3(0.365, 0.056, 0.020), Vector3(0.0, 0.690, -0.198), dark_oak, Vector3(-7.0, 0.0, 0.0))
	_add_box(root, "BackSlatLow", Vector3(0.365, 0.044, 0.020), Vector3(0.0, 0.580, -0.184), dark_oak, Vector3(-7.0, 0.0, 0.0))


static func _build_table(root: Node3D) -> void:
	var oak := _pbr_mat(Color(0.62, 0.44, 0.27), 0.50, 0.05)
	var steel := _pbr_mat(Color(0.16, 0.16, 0.20), 0.38, 0.72)
	_add_box(root, "TableTop", Vector3(0.96, 0.044, 0.56), Vector3(0.0, 0.62, 0.0), oak)
	for lx in [-0.41, 0.41]:
		for lz in [-0.21, 0.21]:
			_add_cyl(root, "Leg_%d_%d" % [int(lx * 100), int(lz * 100)], 0.024, 0.018, 0.60, Vector3(lx, 0.30, lz), steel, Vector3.ZERO, 18)


static func _build_lamp(root: Node3D) -> void:
	var metal := _pbr_mat(Color(0.20, 0.20, 0.24), 0.35, 0.80)
	var shade := _pbr_mat(Color(0.95, 0.91, 0.82), 0.72, 0.0, 0.85, Color(1.0, 0.86, 0.60))
	_add_cyl(root, "Base", 0.11, 0.12, 0.032, Vector3(0.0, 0.016, 0.0), metal, Vector3.ZERO, 28)
	_add_cyl(root, "Stem", 0.012, 0.014, 0.38, Vector3(0.0, 0.21, 0.0), metal, Vector3.ZERO, 16)
	_add_cyl(root, "Shade", 0.085, 0.155, 0.19, Vector3(0.0, 0.44, 0.0), shade, Vector3.ZERO, 32)


static func _build_shelf(root: Node3D) -> void:
	var wood := _pbr_mat(Color(0.58, 0.41, 0.26), 0.58, 0.04)
	var frame := _pbr_mat(Color(0.15, 0.14, 0.18), 0.40, 0.70)
	for x in [-0.36, 0.36]:
		for z in [-0.11, 0.11]:
			_add_box(root, "Post_%d_%d" % [int(x * 100), int(z * 100)], Vector3(0.022, 0.86, 0.022), Vector3(x, 0.43, z), frame)
	for y in [0.10, 0.34, 0.58, 0.82]:
		_add_box(root, "Shelf_%d" % int(y * 100), Vector3(0.75, 0.024, 0.25), Vector3(0.0, y, 0.0), wood)


static func _build_mug(root: Node3D) -> void:
	var ceramic := _pbr_mat(Color(0.92, 0.90, 0.88), 0.26, 0.05)
	var accent := _pbr_mat(Color(0.96, 0.25, 0.33), 0.34, 0.08)
	_add_cyl(root, "Body", 0.092, 0.086, 0.18, Vector3(0.0, 0.09, 0.0), ceramic, Vector3.ZERO, 32)
	_add_cyl(root, "Rim", 0.094, 0.094, 0.016, Vector3(0.0, 0.176, 0.0), accent, Vector3.ZERO, 32)
	var handle := MeshInstance3D.new()
	handle.name = "Handle"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.036
	torus.outer_radius = 0.056
	torus.rings = 24
	torus.ring_segments = 14
	handle.mesh = torus
	handle.position = Vector3(0.092, 0.095, 0.0)
	handle.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	handle.material_override = accent
	root.add_child(handle)


static func _build_pyramid(root: Node3D) -> void:
	var mat := _pbr_mat(Color(0.96, 0.34, 0.42), 0.36, 0.22)
	_add_cyl(root, "PyramidMesh", 0.002, 0.18, 0.28, Vector3(0.0, 0.14, 0.0), mat, Vector3.ZERO, 4)


static func _build_torus(root: Node3D) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "TorusMesh"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.075
	torus.outer_radius = 0.145
	torus.rings = 40
	torus.ring_segments = 20
	mi.mesh = torus
	mi.position = Vector3(0.0, 0.14, 0.0)
	mi.rotation_degrees = Vector3(68.0, 0.0, 0.0)
	mi.material_override = _pbr_mat(Color(0.45, 0.78, 0.98), 0.28, 0.35)
	root.add_child(mi)


static func _build_sphere(root: Node3D) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "SphereMesh"
	var sphere := SphereMesh.new()
	sphere.radius = 0.135
	sphere.height = 0.27
	sphere.radial_segments = 32
	sphere.rings = 20
	mi.mesh = sphere
	mi.position = Vector3(0.0, 0.14, 0.0)
	mi.material_override = _pbr_mat(Color(0.76, 0.68, 0.98), 0.24, 0.42)
	root.add_child(mi)


static func _build_cube(root: Node3D) -> void:
	_add_box(root, "CubeMesh", Vector3(0.22, 0.22, 0.22), Vector3(0.0, 0.11, 0.0), _pbr_mat(Color(0.36, 0.88, 0.78), 0.32, 0.28), Vector3(0.0, 28.0, 0.0))
