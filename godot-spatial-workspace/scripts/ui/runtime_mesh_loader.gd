class_name RuntimeMeshLoader
extends RefCounted

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")


static func load_glb_from_buffer(bytes: PackedByteArray, base_path: String = "") -> Node3D:
	if bytes.is_empty():
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_buffer(bytes, base_path, state)
	if err != OK:
		push_error("RuntimeMeshLoader: GLTF append_from_buffer failed: " + str(err))
		return null
	var root: Node3D = doc.generate_scene(state) as Node3D
	if root == null:
		push_error("RuntimeMeshLoader: GLTF generate_scene returned null")
		return null
	return root


static func load_glb_from_file(path: String) -> Node3D:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("RuntimeMeshLoader: Cannot open GLB file: " + path)
		return null
	var bytes: PackedByteArray = file.get_buffer(file.get_length())
	file.close()
	return load_glb_from_buffer(bytes, path)


static func parse_stl_from_buffer(bytes: PackedByteArray) -> ArrayMesh:
	if bytes.size() < 84:
		return null
	
	var tri_count_u32 := 0
	var is_binary := false
	
	if bytes.size() >= 84:
		var peek := StreamPeerBuffer.new()
		peek.data_array = bytes
		peek.seek(80)
		var decoded_count: int = int(peek.decode_u32())
		var expected_size: int = 84 + decoded_count * 50
		if expected_size == bytes.size():
			is_binary = true
			tri_count_u32 = decoded_count
	
	if not is_binary and bytes.size() > 10:
		var text_utf8 := bytes.get_string_from_ascii()
		var lines := text_utf8.split("\n")
		if lines.size() > 0:
			var first := lines[0].strip_edges()
			if first.begins_with("solid"):
				var tri_test := 0
				for line in lines:
					var stripped := line.strip_edges()
					if stripped.begins_with("facet normal"):
						tri_test += 1
				if tri_test > 0:
					return _parse_stl_ascii(text_utf8)
		return null
	
	return _parse_stl_binary(bytes, tri_count_u32)


static func _parse_stl_binary(bytes: PackedByteArray, tri_count: int) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	
	var stream := StreamPeerBuffer.new()
	stream.data_array = bytes
	stream.seek(84)
	
	var idx: int = 0
	for _i in range(tri_count):
		if stream.data_array.size() - stream.get_position() < 50:
			break
		
		var nx: float = stream.decode_float()
		var ny: float = stream.decode_float()
		var nz: float = stream.decode_float()
		var normal := Vector3(nx, ny, nz)
		if normal.length_squared() < 0.0001:
			normal = Vector3.ZERO
		
		var v0 := Vector3(stream.decode_float(), stream.decode_float(), stream.decode_float())
		var v1 := Vector3(stream.decode_float(), stream.decode_float(), stream.decode_float())
		var v2 := Vector3(stream.decode_float(), stream.decode_float(), stream.decode_float())
		
		var attr_byte_count: int = int(stream.decode_u16())
		if attr_byte_count > 0 and stream.data_array.size() - stream.get_position() >= attr_byte_count:
			stream.get_data(attr_byte_count)
		
		vertices.push_back(v0)
		vertices.push_back(v1)
		vertices.push_back(v2)
		
		if normal == Vector3.ZERO:
			var edge1: Vector3 = v1 - v0
			var edge2: Vector3 = v2 - v0
			normal = edge1.cross(edge2).normalized()
		
		for _j in range(3):
			normals.push_back(normal)
		
		indices.push_back(idx)
		indices.push_back(idx + 1)
		indices.push_back(idx + 2)
		idx += 3
	
	if vertices.is_empty():
		return null
	
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _parse_stl_ascii(text: String) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var idx: int = 0
	
	var lines := text.split("\n")
	var line_idx: int = 0
	var line_count := lines.size()
	
	var pending_normal := Vector3.ZERO
	var tri_verts: Array[Vector3] = []
	
	while line_idx < line_count:
		var line: String = lines[line_idx].strip_edges()
		line_idx += 1
		
		if line.length() == 0:
			continue
		
		var tokens := line.split(" ", false)
		if tokens.is_empty():
			continue
		
		if tokens[0] == "facet" and tokens.size() >= 5 and tokens[1] == "normal":
			var nx: float = float(tokens[2]) if tokens.size() > 2 else 0.0
			var ny: float = float(tokens[3]) if tokens.size() > 3 else 0.0
			var nz: float = float(tokens[4]) if tokens.size() > 4 else 0.0
			pending_normal = Vector3(nx, ny, nz)
			if pending_normal.length_squared() < 0.0001:
				pending_normal = Vector3.ZERO
			tri_verts.clear()
			continue
		
		if tokens[0] == "vertex" and tokens.size() >= 4:
			var vx: float = float(tokens[1]) if tokens.size() > 1 else 0.0
			var vy: float = float(tokens[2]) if tokens.size() > 2 else 0.0
			var vz: float = float(tokens[3]) if tokens.size() > 3 else 0.0
			tri_verts.push_back(Vector3(vx, vy, vz))
			continue
		
		if tokens[0] == "endfacet":
			if tri_verts.size() >= 3:
				var v0 := tri_verts[0]
				var v1 := tri_verts[1]
				var v2 := tri_verts[2]
				vertices.push_back(v0)
				vertices.push_back(v1)
				vertices.push_back(v2)
				
				var normal := pending_normal
				if normal == Vector3.ZERO:
					var edge1: Vector3 = v1 - v0
					var edge2: Vector3 = v2 - v0
					normal = edge1.cross(edge2).normalized()
				
				for _j in range(3):
					normals.push_back(normal)
				
				indices.push_back(idx)
				indices.push_back(idx + 1)
				indices.push_back(idx + 2)
				idx += 3
			pending_normal = Vector3.ZERO
			tri_verts.clear()
			continue
	
	if vertices.is_empty():
		return null
	
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func load_stl_from_file(path: String) -> ArrayMesh:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("RuntimeMeshLoader: Cannot open STL file: " + path)
		return null
	var bytes: PackedByteArray = file.get_buffer(file.get_length())
	file.close()
	return parse_stl_from_buffer(bytes)


static func parse_obj_from_text(obj_text: String) -> ArrayMesh:
	var positions: Array[Vector3] = [Vector3.ZERO]
	var uvs: Array[Vector2] = [Vector2.ZERO]
	var normals: Array[Vector3] = [Vector3.ZERO]
	
	var out_vertices := PackedVector3Array()
	var out_uvs := PackedVector2Array()
	var out_normals := PackedVector3Array()
	var out_indices := PackedInt32Array()
	
	var out_idx: int = 0
	
	var lines := obj_text.split("\n")
	for line in lines:
		var stripped := line.strip_edges()
		if stripped.is_empty() or stripped.begins_with("#"):
			continue
		
		var tokens := stripped.split(" ", false)
		if tokens.is_empty():
			continue
		
		if tokens[0] == "v" and tokens.size() >= 4:
			var x: float = float(tokens[1]) if tokens.size() > 1 else 0.0
			var y: float = float(tokens[2]) if tokens.size() > 2 else 0.0
			var z: float = float(tokens[3]) if tokens.size() > 3 else 0.0
			positions.push_back(Vector3(x, y, z))
			continue
		
		if tokens[0] == "vt" and tokens.size() >= 3:
			var u: float = float(tokens[1]) if tokens.size() > 1 else 0.0
			var v: float = float(tokens[2]) if tokens.size() > 2 else 0.0
			uvs.push_back(Vector2(u, v))
			continue
		
		if tokens[0] == "vn" and tokens.size() >= 4:
			var nx: float = float(tokens[1]) if tokens.size() > 1 else 0.0
			var ny: float = float(tokens[2]) if tokens.size() > 2 else 0.0
			var nz: float = float(tokens[3]) if tokens.size() > 3 else 0.0
			normals.push_back(Vector3(nx, ny, nz).normalized())
			continue
		
		if tokens[0] == "f" and tokens.size() >= 4:
			var face_indices: Array[Dictionary] = []
			
			for token_idx in range(1, tokens.size()):
				var token := tokens[token_idx].strip_edges()
				if token.is_empty():
					continue
				
				var face_v := 0
				var face_vt := 0
				var face_vn := 0
				
				var slashes := token.split("/")
				var slash_count := slashes.size()
				
				if slash_count >= 1 and slashes[0].length() > 0:
					face_v = int(slashes[0])
					if face_v < 0:
						face_v = positions.size() + face_v
				if slash_count >= 2 and slashes[1].length() > 0:
					face_vt = int(slashes[1])
					if face_vt < 0:
						face_vt = uvs.size() + face_vt
				if slash_count >= 3 and slashes[2].length() > 0:
					face_vn = int(slashes[2])
					if face_vn < 0:
						face_vn = normals.size() + face_vn
				
				face_indices.push_back({
					"v": face_v,
					"vt": face_vt,
					"vn": face_vn
				})
			
			if face_indices.size() >= 3:
				var base_idx := out_idx
				for vert in face_indices:
					var p_idx: int = int(vert.get("v", 0))
					var vt_idx: int = int(vert.get("vt", 0))
					var vn_idx: int = int(vert.get("vn", 0))
					
					if p_idx >= 0 and p_idx < positions.size():
						out_vertices.push_back(positions[p_idx])
					else:
						out_vertices.push_back(Vector3.ZERO)
					
					if vt_idx >= 0 and vt_idx < uvs.size():
						out_uvs.push_back(uvs[vt_idx])
					else:
						out_uvs.push_back(Vector2.ZERO)
					
					if vn_idx >= 0 and vn_idx < normals.size():
						out_normals.push_back(normals[vn_idx])
					else:
						out_normals.push_back(Vector3.ZERO)
					
					out_idx += 1
				
				for poly_idx in range(1, face_indices.size() - 1):
					out_indices.push_back(base_idx)
					out_indices.push_back(base_idx + poly_idx)
					out_indices.push_back(base_idx + poly_idx + 1)
			continue
	
	if out_vertices.is_empty():
		return null
	
	var computed_normals := false
	if out_normals.size() > 0:
		var all_zero := true
		for n in out_normals:
			if n.length_squared() > 0.0001:
				all_zero = false
				break
		if all_zero:
			computed_normals = true
	
	if computed_normals:
		out_normals.clear()
		for i in range(out_vertices.size()):
			out_normals.push_back(Vector3.ZERO)
		
		for idx_i in range(0, out_indices.size(), 3):
			if idx_i + 2 >= out_indices.size():
				break
			var a_idx := out_indices[idx_i]
			var b_idx := out_indices[idx_i + 1]
			var c_idx := out_indices[idx_i + 2]
			if a_idx >= out_vertices.size() or b_idx >= out_vertices.size() or c_idx >= out_vertices.size():
				continue
			
			var va := out_vertices[a_idx]
			var vb := out_vertices[b_idx]
			var vc := out_vertices[c_idx]
			var edge1 := vb - va
			var edge2 := vc - va
			var face_normal := edge1.cross(edge2).normalized()
			
			out_normals[a_idx] += face_normal
			out_normals[b_idx] += face_normal
			out_normals[c_idx] += face_normal
		
		for idx_j in range(out_normals.size()):
			if out_normals[idx_j].length_squared() > 0.0001:
				out_normals[idx_j] = out_normals[idx_j].normalized()
			else:
				out_normals[idx_j] = Vector3.UP
	
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_vertices
	arrays[Mesh.ARRAY_NORMAL] = out_normals
	if not out_uvs.is_empty():
		arrays[Mesh.ARRAY_TEX_UV] = out_uvs
	arrays[Mesh.ARRAY_INDEX] = out_indices
	
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func load_obj_from_file(path: String) -> ArrayMesh:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("RuntimeMeshLoader: Cannot open OBJ file: " + path)
		return null
	var text := file.get_as_text()
	file.close()
	return parse_obj_from_text(text)


static func make_visionos_mesh_node(mesh: Mesh, accent: Color = Color(0.28, 0.82, 1.0), metallic: float = 0.18, roughness: float = 0.32) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.name = "VisionOSMeshNode"
	
	var mat := StandardMaterial3D.new()
	mat.albedo_color = accent
	mat.metallic = clampf(metallic, 0.0, 1.0)
	mat.roughness = clampf(roughness, 0.0, 1.0)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	inst.material_override = mat
	
	inst.mesh = mesh
	return inst


static func load_mesh_node_from_file(path: String, accent: Color = Color(0.28, 0.82, 1.0)) -> Node3D:
	var ext := path.get_extension().to_lower()
	
	if ext == "glb" or ext == "gltf":
		return load_glb_from_file(path)
	
	if ext == "stl":
		var mesh := load_stl_from_file(path)
		if mesh != null:
			return make_visionos_mesh_node(mesh, accent)
		return null
	
	if ext == "obj":
		var mesh := load_obj_from_file(path)
		if mesh != null:
			return make_visionos_mesh_node(mesh, accent)
		return null
	
	push_error("RuntimeMeshLoader: Unsupported mesh extension: " + ext)
	return null


static func load_mesh_node_from_buffer(filename: String, bytes: PackedByteArray, accent: Color = Color(0.28, 0.82, 1.0)) -> Node3D:
	var ext := filename.get_extension().to_lower()
	
	if ext == "glb" or ext == "gltf":
		return load_glb_from_buffer(bytes, "")
	
	if ext == "stl":
		var mesh := parse_stl_from_buffer(bytes)
		if mesh != null:
			return make_visionos_mesh_node(mesh, accent)
		return null
	
	if ext == "obj":
		var text := bytes.get_string_from_utf8()
		var mesh := parse_obj_from_text(text)
		if mesh != null:
			return make_visionos_mesh_node(mesh, accent)
		return null
	
	push_error("RuntimeMeshLoader: Unsupported mesh extension from buffer: " + ext)
	return null


static func request_openscad_compile(host_node: Node, scad_code: String, sidecar_url: String, callback: Callable) -> HTTPRequest:
	var http := HTTPRequest.new()
	host_node.add_child(http)
	
	var base_url := sidecar_url.rstrip("/")
	var compile_url := base_url + "/compile"
	
	var headers := PackedStringArray([
		"Content-Type: text/plain",
		"User-Agent: SpatialWorkspaceXR/1.0",
	])
	
	var err: Error = http.request(compile_url, headers, HTTPClient.METHOD_POST, scad_code)
	if err != OK:
		push_error("RuntimeMeshLoader: OpenSCAD HTTP request failed to start: " + str(err))
		http.queue_free()
		var err_result := {
			"ok": false,
			"node": null,
			"error": "HTTP request failed to start: " + str(err),
			"format": ""
		}
		callback.call(err_result)
		return null
	
	http.request_completed.connect(
		func(result: int, response_code: int, headers: PackedStringArray, body: PackedByteArray) -> void:
			http.queue_free()
			if result != HTTPRequest.RESULT_SUCCESS:
				var fail_result := {
					"ok": false,
					"node": null,
					"error": "OpenSCAD sidecar request failed, result=" + str(result),
					"format": ""
				}
				callback.call(fail_result)
				return
			
			if response_code < 200 or response_code >= 300:
				var code_fail := {
					"ok": false,
					"node": null,
					"error": "OpenSCAD sidecar returned HTTP " + str(response_code),
					"format": ""
				}
				callback.call(code_fail)
				return
			
			var format := "stl"
			var loaded_node: Node3D = null
			
			if body.size() >= 4:
				var magic_u32 := int(body.decode_u32(0))
				if magic_u32 == 0x46546C67:
					format = "glb"
					loaded_node = load_glb_from_buffer(body, "")
			
			if loaded_node == null and format == "stl":
				var mesh := parse_stl_from_buffer(body)
				if mesh != null:
					loaded_node = make_visionos_mesh_node(mesh)
			
			if loaded_node == null:
				var empty_fail := {
					"ok": false,
					"node": null,
					"error": "OpenSCAD output could not be parsed as mesh",
					"format": format
				}
				callback.call(empty_fail)
				return
			
			var success_result := {
				"ok": true,
				"node": loaded_node,
				"error": "",
				"format": format
			}
			callback.call(success_result)
	)
	
	return http
