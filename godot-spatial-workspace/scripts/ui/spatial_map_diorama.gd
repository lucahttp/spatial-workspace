class_name SpatialMapDiorama
extends Node3D
## VisionOS-style terrain diorama.
##
## Drapes an OpenStreetMap raster tile over an AWS Terrarium elevation mesh,
## framed by a stone base, red pins and billboard labels. When the network is
## unavailable the diorama degrades gracefully to a procedural offline demo.

signal map_loaded(place_name: String, latitude: float, longitude: float)
signal map_error(reason: String)

const NOMINATIM_ENDPOINT := "https://nominatim.openstreetmap.org/search"
const IMAGERY_ENDPOINT := "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile"
const TERRARIUM_ENDPOINT := "https://s3.amazonaws.com/elevation-tiles-prod/terrarium"
const USER_AGENT := "SpatialWorkspaceXR/1.0 (Godot XR diorama)"

const GRID_RESOLUTION := 65
const DEFAULT_ZOOM := 13
const DEFAULT_MAP_WIDTH := 0.65
const DEFAULT_MAP_DEPTH := 0.65
const DEFAULT_RELIEF_HEIGHT := 0.085
const DEFAULT_BASE_HEIGHT := 0.05
const DEFAULT_PLACE := "Bariloche"
const DEFAULT_LATITUDE := -41.1335
const DEFAULT_LONGITUDE := -71.3103
const TILE_PIXELS := 256
const PIN_COLOR := Color(0.88, 0.24, 0.24)
const LABEL_COLOR := Color(0.94, 0.97, 0.94)

@export var place_name: String = DEFAULT_PLACE
@export var latitude: float = DEFAULT_LATITUDE
@export var longitude: float = DEFAULT_LONGITUDE
@export var zoom: int = DEFAULT_ZOOM
@export var map_width: float = DEFAULT_MAP_WIDTH
@export var map_depth: float = DEFAULT_MAP_DEPTH
@export var relief_height: float = DEFAULT_RELIEF_HEIGHT
@export var base_height: float = DEFAULT_BASE_HEIGHT
@export var auto_load_on_ready: bool = true
@export var allow_network: bool = true

var _terrain_root: Node3D
var _terrain_mesh: MeshInstance3D
var _pins_root: Node3D
var _nominatim_request: HTTPRequest
var _imagery_request: HTTPRequest
var _terrain_request: HTTPRequest
var _top_material: StandardMaterial3D
var _base_material: StandardMaterial3D
var _elevations: PackedFloat32Array
var _imagery_texture: Texture2D
var _pins: Array[Node3D] = []
var _loading: bool = false


func _ready() -> void:
	_terrain_root = Node3D.new()
	_terrain_root.name = "TerrainRoot"
	add_child(_terrain_root)

	_pins_root = Node3D.new()
	_pins_root.name = "Pins"
	add_child(_pins_root)

	_top_material = StandardMaterial3D.new()
	_top_material.resource_name = "TerrainTopMaterial"
	_top_material.roughness = 0.92
	_top_material.metallic = 0.0
	_top_material.vertex_color_use_as_albedo = true
	_top_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	_base_material = StandardMaterial3D.new()
	_base_material.resource_name = "TerrainBaseMaterial"
	_base_material.albedo_color = Color(0.44, 0.41, 0.37)
	_base_material.roughness = 0.95
	_base_material.metallic = 0.0

	_terrain_mesh = MeshInstance3D.new()
	_terrain_mesh.name = "TerrainMesh"
	_terrain_mesh.material_override = null
	_terrain_root.add_child(_terrain_mesh)

	_nominatim_request = _make_http_request("NominatimRequest")
	_imagery_request = _make_http_request("ImageryRequest")
	_terrain_request = _make_http_request("TerrainRequest")

	if auto_load_on_ready:
		if allow_network:
			load_coordinates(latitude, longitude, place_name)
		else:
			build_offline_demo_diorama()


func _make_http_request(node_name: String) -> HTTPRequest:
	var request := HTTPRequest.new()
	request.name = node_name
	request.timeout = 12.0
	request.use_threads = false
	add_child(request)
	return request


## Tile that contains the given coordinates at the given zoom level.
static func lat_lon_to_tile(lat: float, lon: float, tile_zoom: int) -> Vector2i:
	var lat_rad: float = deg_to_rad(lat)
	var scale: float = pow(2.0, float(tile_zoom))
	var x: int = int(floor((lon + 180.0) / 360.0 * scale))
	var y: int = int(floor((1.0 - log(tan(lat_rad) + 1.0 / cos(lat_rad)) / PI) / 2.0 * scale))
	return Vector2i(x, y)


## Geographic center of a tile, as Vector2(lat, lon).
static func tile_to_lat_lon(tile_x: int, tile_y: int, tile_zoom: int) -> Vector2:
	var scale: float = pow(2.0, float(tile_zoom))
	var lon: float = float(tile_x) / scale * 360.0 - 180.0
	var lat_rad: float = atan(sinh(PI * (1.0 - 2.0 * float(tile_y) / scale)))
	return Vector2(rad_to_deg(lat_rad), lon)


## Decodes one AWS Terrarium RGB pixel into meters above sea level.
static func decode_terrarium_height(r: float, g: float, b: float) -> float:
	var red: float = r * 255.0
	var green: float = g * 255.0
	var blue: float = b * 255.0
	return (red * 256.0 + green + blue / 256.0) - 32768.0


## Builds the diorama relief: surface 0 is the textured terrain top, surface 1
## is the stone skirt and bottom cap that give the map its tabletop body.
static func build_relief_mesh(
	heights: PackedFloat32Array,
	texture: Texture2D,
	width: float,
	depth: float,
	max_height: float,
	skirt_depth: float
) -> ArrayMesh:
	var n: int = GRID_RESOLUTION
	if heights.size() < n * n:
		return null

	var min_raw_h: float = _min_of(heights)
	var max_raw_h: float = _max_of(heights)
	var span: float = max_raw_h - min_raw_h

	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	for j in range(n):
		for i in range(n):
			var raw: float = heights[j * n + i]
			var t: float = 0.0
			if span > 0.0001:
				t = clampf((raw - min_raw_h) / span, 0.0, 1.0)
			var x: float = (float(i) / float(n - 1) - 0.5) * width
			var z: float = -(float(j) / float(n - 1) - 0.5) * depth
			verts.push_back(Vector3(x, t * max_height, z))
			uvs.push_back(Vector2(float(i) / float(n - 1), 1.0 - float(j) / float(n - 1)))
			var shade: float = lerpf(0.62, 1.0, t)
			colors.push_back(Color(shade, shade * 0.99, shade * 0.96))

	for j in range(n - 1):
		for i in range(n - 1):
			var a: int = j * n + i
			var b: int = a + 1
			var c: int = a + n
			var d: int = c + 1
			indices.push_back(a)
			indices.push_back(b)
			indices.push_back(d)
			indices.push_back(a)
			indices.push_back(d)
			indices.push_back(c)

	var top_arrays := []
	top_arrays.resize(Mesh.ARRAY_MAX)
	top_arrays[Mesh.ARRAY_VERTEX] = verts
	top_arrays[Mesh.ARRAY_TEX_UV] = uvs
	top_arrays[Mesh.ARRAY_COLOR] = colors
	top_arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, top_arrays)

	var skirt := _build_skirt_surface(verts, width, depth, skirt_depth)
	if not skirt.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, skirt)
	return mesh


## Side walls plus bottom cap so the relief reads as a solid tabletop slab.
static func _build_skirt_surface(verts: PackedVector3Array, width: float, depth: float, skirt_depth: float) -> Array:
	var n: int = GRID_RESOLUTION
	var skirt_verts := PackedVector3Array()
	var skirt_indices := PackedInt32Array()

	var border: Array[PackedVector3Array] = []
	var row_a := PackedVector3Array()
	var row_b := PackedVector3Array()
	for i in range(n):
		row_a.append(verts[i])
		row_b.append(verts[(n - 1) * n + i])
	border.append(row_a)
	border.append(row_b)

	for i in range(n):
		var col_a := PackedVector3Array()
		var col_b := PackedVector3Array()
		for j in range(n):
			col_a.append(verts[j * n + i])
			col_b.append(verts[j * n + (n - 1 - i)])
		border.append(col_a)
		border.append(col_b)

	var segments: Array[Array] = []
	for entry in border:
		var points: PackedVector3Array = entry
		for k in range(points.size() - 1):
			segments.append([points[k], points[k + 1]])

	for segment in segments:
		var pair: Array = segment
		var p0: Vector3 = pair[0]
		var p1: Vector3 = pair[1]
		var base_idx: int = skirt_verts.size()
		skirt_verts.push_back(p0)
		skirt_verts.push_back(p1)
		skirt_verts.push_back(Vector3(p1.x, -skirt_depth, p1.z))
		skirt_verts.push_back(Vector3(p0.x, -skirt_depth, p0.z))
		skirt_indices.push_back(base_idx)
		skirt_indices.push_back(base_idx + 1)
		skirt_indices.push_back(base_idx + 2)
		skirt_indices.push_back(base_idx)
		skirt_indices.push_back(base_idx + 2)
		skirt_indices.push_back(base_idx + 3)

	var half_w: float = width * 0.5
	var half_d: float = depth * 0.5
	var cap_idx: int = skirt_verts.size()
	skirt_verts.push_back(Vector3(half_w, -skirt_depth, half_d))
	skirt_verts.push_back(Vector3(half_w, -skirt_depth, -half_d))
	skirt_verts.push_back(Vector3(-half_w, -skirt_depth, -half_d))
	skirt_verts.push_back(Vector3(-half_w, -skirt_depth, half_d))
	skirt_indices.push_back(cap_idx)
	skirt_indices.push_back(cap_idx + 2)
	skirt_indices.push_back(cap_idx + 1)
	skirt_indices.push_back(cap_idx)
	skirt_indices.push_back(cap_idx + 3)
	skirt_indices.push_back(cap_idx + 2)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = skirt_verts
	arrays[Mesh.ARRAY_INDEX] = skirt_indices
	return arrays


static func _min_of(values: PackedFloat32Array) -> float:
	if values.is_empty():
		return 0.0
	var result: float = values[0]
	for value in values:
		if value < result:
			result = value
	return result


static func _max_of(values: PackedFloat32Array) -> float:
	if values.is_empty():
		return 0.0
	var result: float = values[0]
	for value in values:
		if value > result:
			result = value
	return result


## Resolves a place name through Nominatim and loads its terrain.
func load_place(query: String) -> void:
	var clean_query: String = query.strip_edges()
	if clean_query.is_empty():
		map_error.emit("Nombre de lugar vacio")
		return
	if not allow_network:
		build_offline_demo_diorama()
		return
	if _loading:
		return
	_loading = true
	place_name = clean_query
	var url: String = NOMINATIM_ENDPOINT + "?q=" + clean_query.uri_encode() + "&format=json&limit=1"
	var headers := PackedStringArray(["User-Agent: " + USER_AGENT])
	if not _nominatim_request.request_completed.is_connected(_on_nominatim_completed):
		_nominatim_request.request_completed.connect(_on_nominatim_completed)
	var err: Error = _nominatim_request.request(url, headers, HTTPClient.METHOD_GET)
	if err != OK:
		_loading = false
		map_error.emit("No se pudo consultar Nominatim: " + str(err))
		build_offline_demo_diorama()


## Loads imagery and elevation for an explicit coordinate pair.
func load_coordinates(lat: float, lon: float, label: String = "") -> void:
	if not allow_network:
		build_offline_demo_diorama()
		return
	latitude = lat
	longitude = lon
	if not label.strip_edges().is_empty():
		place_name = label.strip_edges()
	_loading = true
	_elevations = PackedFloat32Array()
	_imagery_texture = null

	var tile: Vector2i = lat_lon_to_tile(lat, lon, zoom)
	var imagery_url: String = IMAGERY_ENDPOINT + "/" + str(zoom) + "/" + str(tile.y) + "/" + str(tile.x)
	var terrain_url: String = TERRARIUM_ENDPOINT + "/" + str(zoom) + "/" + str(tile.x) + "/" + str(tile.y) + ".png"
	var headers := PackedStringArray(["User-Agent: " + USER_AGENT])

	if not _imagery_request.request_completed.is_connected(_on_imagery_completed):
		_imagery_request.request_completed.connect(_on_imagery_completed)
	if not _terrain_request.request_completed.is_connected(_on_terrain_completed):
		_terrain_request.request_completed.connect(_on_terrain_completed)

	var imagery_err: Error = _imagery_request.request(imagery_url, headers, HTTPClient.METHOD_GET)
	if imagery_err != OK:
		map_error.emit("No se pudo solicitar la imagen del mapa: " + str(imagery_err))
	var terrain_err: Error = _terrain_request.request(terrain_url, headers, HTTPClient.METHOD_GET)
	if terrain_err != OK:
		map_error.emit("No se pudo solicitar la elevacion: " + str(terrain_err))
		_loading = false
		build_offline_demo_diorama()


func _on_nominatim_completed(result: int, response_code: int, _resp_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		map_error.emit("Nominatim respondio con codigo " + str(response_code))
		_loading = false
		build_offline_demo_diorama()
		return
	var text: String = body.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Array):
		map_error.emit("Nominatim devolvio una respuesta inesperada")
		_loading = false
		build_offline_demo_diorama()
		return
	var entries: Array = parsed as Array
	if entries.is_empty():
		map_error.emit("No se encontro el lugar '" + place_name + "'")
		_loading = false
		build_offline_demo_diorama()
		return
	var entry: Dictionary = entries[0] as Dictionary
	var found_lat: float = float(entry.get("lat", latitude))
	var found_lon: float = float(entry.get("lon", longitude))
	var display_name: String = str(entry.get("display_name", place_name))
	place_name = display_name
	load_coordinates(found_lat, found_lon, display_name)


func _on_imagery_completed(result: int, response_code: int, _resp_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		map_error.emit("No se pudo descargar la imagen del mapa (HTTP " + str(response_code) + ")")
		_loading = false
		build_offline_demo_diorama()
		return
	var image := Image.new()
	var err: Error = image.load_jpg_from_buffer(body)
	if err != OK:
		err = image.load_png_from_buffer(body)
	if err != OK:
		err = image.load_webp_from_buffer(body)
	if err != OK:
		map_error.emit("La imagen del mapa es ilegible: " + str(err))
		_loading = false
		build_offline_demo_diorama()
		return
	_imagery_texture = ImageTexture.create_from_image(image)
	_try_build_terrain()


func _on_terrain_completed(result: int, response_code: int, _resp_headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		map_error.emit("No se pudo descargar la elevacion (HTTP " + str(response_code) + ")")
		_loading = false
		build_offline_demo_diorama()
		return
	var image := Image.new()
	var err: Error = image.load_jpg_from_buffer(body)
	if err != OK:
		err = image.load_png_from_buffer(body)
	if err != OK:
		err = image.load_webp_from_buffer(body)
	if err != OK:
		map_error.emit("La elevacion es ilegible: " + str(err))
		_loading = false
		build_offline_demo_diorama()
		return
	_elevations = _sample_elevations(image)
	_try_build_terrain()


## Samples the elevation tile into a GRID_RESOLUTION square grid of meters.
func _sample_elevations(image: Image) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	var n: int = GRID_RESOLUTION
	var img_w: int = maxi(image.get_width(), 1)
	var img_h: int = maxi(image.get_height(), 1)
	for j in range(n):
		for i in range(n):
			var x: int = clampi(int(round(float(i) / float(n - 1) * float(img_w - 1))), 0, img_w - 1)
			var y: int = clampi(int(round(float(j) / float(n - 1) * float(img_h - 1))), 0, img_h - 1)
			var color: Color = image.get_pixel(x, y)
			values.push_back(decode_terrarium_height(color.r, color.g, color.b))
	return values


func _try_build_terrain() -> void:
	if _elevations.is_empty() or _imagery_texture == null:
		return
	_apply_terrain(_elevations, _imagery_texture)
	_loading = false
	map_loaded.emit(place_name, latitude, longitude)


func _apply_terrain(heights: PackedFloat32Array, texture: Texture2D) -> void:
	var mesh: ArrayMesh = build_relief_mesh(heights, texture, map_width, map_depth, relief_height, base_height)
	if mesh == null:
		map_error.emit("No se pudo construir la malla del terreno")
		return
	_top_material.albedo_texture = texture
	mesh.surface_set_material(0, _top_material)
	if mesh.get_surface_count() > 1:
		mesh.surface_set_material(1, _base_material)
	_terrain_mesh.mesh = mesh


## Builds a procedural relief so the diorama works without any network access.
func build_offline_demo_diorama() -> void:
	var heights := PackedFloat32Array()
	var n: int = GRID_RESOLUTION
	for j in range(n):
		for i in range(n):
			var u: float = float(i) / float(n - 1) * 2.0 - 1.0
			var v: float = float(j) / float(n - 1) * 2.0 - 1.0
			var hill: float = exp(-(u * u + v * v) * 1.6)
			var ridge: float = sin(u * 3.2) * cos(v * 2.4) * 0.16
			heights.push_back(hill + ridge)
	_apply_terrain(heights, _make_demo_texture())
	_loading = false
	map_loaded.emit("Terreno de demostracion", latitude, longitude)


func _make_demo_texture() -> Texture2D:
	var size: int = 128
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGB8)
	for y in range(size):
		for x in range(size):
			var u: float = float(x) / float(size - 1) * 2.0 - 1.0
			var v: float = float(y) / float(size - 1) * 2.0 - 1.0
			var hill: float = exp(-(u * u + v * v) * 1.6)
			var color: Color = Color(0.22, 0.40, 0.27).lerp(Color(0.68, 0.60, 0.44), clampf(hill, 0.0, 1.0))
			image.set_pixel(x, y, color)
	return ImageTexture.create_from_image(image)


## Places a pin with a billboard label at a local position of the relief.
func add_pin(local_position: Vector3, label: String, color: Color = PIN_COLOR) -> Node3D:
	var pin := Node3D.new()
	pin.name = "Pin"
	pin.position = local_position

	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.55
	material.metallic = 0.05

	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.0035
	stem_mesh.bottom_radius = 0.0035
	stem_mesh.height = 0.03
	stem_mesh.radial_segments = 12
	var stem := MeshInstance3D.new()
	stem.name = "Stem"
	stem.mesh = stem_mesh
	stem.material_override = material
	stem.position = Vector3(0.0, 0.015, 0.0)
	pin.add_child(stem)

	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.008
	head_mesh.height = 0.016
	head_mesh.radial_segments = 12
	head_mesh.rings = 6
	var head := MeshInstance3D.new()
	head.name = "Head"
	head.mesh = head_mesh
	head.material_override = material
	head.position = Vector3(0.0, 0.038, 0.0)
	pin.add_child(head)

	var tag := Label3D.new()
	tag.name = "Tag"
	tag.text = label
	tag.font_size = 44
	tag.pixel_size = 0.0007
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.modulate = LABEL_COLOR
	tag.outline_size = 10
	tag.outline_modulate = Color(0.05, 0.07, 0.06, 0.85)
	tag.position = Vector3(0.0, 0.075, 0.0)
	pin.add_child(tag)

	_pins_root.add_child(pin)
	_pins.append(pin)
	return pin


func clear_pins() -> void:
	for pin in _pins:
		if is_instance_valid(pin):
			pin.queue_free()
	_pins.clear()


func set_map_size(new_width: float, new_depth: float) -> void:
	map_width = maxf(new_width, 0.05)
	map_depth = maxf(new_depth, 0.05)
	if not _elevations.is_empty() and _imagery_texture != null:
		_apply_terrain(_elevations, _imagery_texture)


func get_map_size() -> Vector2:
	return Vector2(map_width, map_depth)


## Height of the relief at a local XZ position, in meters above the base.
func sample_elevation_at(local_x: float, local_z: float) -> float:
	if _elevations.is_empty():
		return 0.0
	var n: int = GRID_RESOLUTION
	var u: float = clampf(local_x / map_width + 0.5, 0.0, 1.0) * float(n - 1)
	var v: float = clampf(-local_z / map_depth + 0.5, 0.0, 1.0) * float(n - 1)
	var i0: int = clampi(int(floor(u)), 0, n - 1)
	var j0: int = clampi(int(floor(v)), 0, n - 1)
	var i1: int = clampi(i0 + 1, 0, n - 1)
	var j1: int = clampi(j0 + 1, 0, n - 1)
	var fx: float = u - float(i0)
	var fy: float = v - float(j0)
	var h00: float = _elevations[j0 * n + i0]
	var h10: float = _elevations[j0 * n + i1]
	var h01: float = _elevations[j1 * n + i0]
	var h11: float = _elevations[j1 * n + i1]
	var top: float = lerpf(h00, h10, fx)
	var bottom: float = lerpf(h01, h11, fx)
	var raw: float = lerpf(top, bottom, fy)
	var min_height: float = _min_of(_elevations)
	var max_height: float = _max_of(_elevations)
	var span: float = max_height - min_height
	if span <= 0.0001:
		return 0.0
	return clampf((raw - min_height) / span, 0.0, 1.0) * relief_height
