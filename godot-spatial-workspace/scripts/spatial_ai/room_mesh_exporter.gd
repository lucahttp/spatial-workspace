class_name RoomMeshExporter
extends RefCounted
## Exports live `PicoSpatialMeshManager` blocks into a lightweight ASCII PLY
## point cloud (for SpatialLM) and serializes calibrated camera keyframes into
## JSON payloads (for MapAnything / Depth-Anything-3 / NVIDIA NIM).

const SEMANTIC_COLORS := {
	0: Vector3i(150, 150, 150), # unknown
	1: Vector3i(46, 184, 122),  # floor
	2: Vector3i(82, 143, 235),  # ceiling
	3: Vector3i(64, 107, 217),  # wall
	4: Vector3i(242, 184, 56),  # door
	5: Vector3i(250, 210, 90),  # window
	6: Vector3i(220, 160, 60),  # opening
	7: Vector3i(235, 117, 46),  # table
	8: Vector3i(209, 82, 199),  # sofa
	9: Vector3i(180, 70, 210),  # chair
	17: Vector3i(51, 230, 242), # screen
}


static func export_blocks_to_ply(blocks: Array[Dictionary], max_points: int = 50000) -> PackedByteArray:
	var total_vertices := 0
	for block in blocks:
		var m := block.get("mesh", null) as Mesh
		if m == null or m.get_surface_count() == 0:
			continue
		var arrays := m.surface_get_arrays(0)
		if arrays.size() <= Mesh.ARRAY_VERTEX or not (arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		total_vertices += verts.size()

	if total_vertices == 0:
		return PackedByteArray()

	var stride := 1
	if max_points > 0 and total_vertices > max_points:
		stride = maxi(1, int(ceil(float(total_vertices) / float(max_points))))

	var lines := PackedStringArray()
	var written_points := 0

	for block in blocks:
		var m := block.get("mesh", null) as Mesh
		if m == null or m.get_surface_count() == 0:
			continue
		var xform: Transform3D = block.get("transform", Transform3D.IDENTITY)
		var nrm_basis := xform.basis.orthonormalized()
		var arrays := m.surface_get_arrays(0)
		if arrays.size() <= Mesh.ARRAY_VERTEX or not (arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array):
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if (arrays.size() > Mesh.ARRAY_NORMAL and arrays[Mesh.ARRAY_NORMAL] is PackedVector3Array) else PackedVector3Array()
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if (arrays.size() > Mesh.ARRAY_COLOR and arrays[Mesh.ARRAY_COLOR] is PackedColorArray) else PackedColorArray()

		var i := 0
		while i < verts.size():
			var wp := xform * verts[i]
			var wn := Vector3.UP
			if i < normals.size():
				wn = (nrm_basis * normals[i]).normalized()
			var label_id := 0
			if i < colors.size():
				label_id = int(round(colors[i].r * 255.0))
			var col: Vector3i = SEMANTIC_COLORS.get(label_id, SEMANTIC_COLORS[0])
			lines.append("%.4f %.4f %.4f %.4f %.4f %.4f %d %d %d" % [
				wp.x, wp.y, wp.z, wn.x, wn.y, wn.z, col.x, col.y, col.z
			])
			written_points += 1
			i += stride

	if written_points == 0:
		return PackedByteArray()

	var header := "\n".join(PackedStringArray([
		"ply",
		"format ascii 1.0",
		"element vertex %d" % written_points,
		"property float x",
		"property float y",
		"property float z",
		"property float nx",
		"property float ny",
		"property float nz",
		"property uchar red",
		"property uchar green",
		"property uchar blue",
		"end_header",
	]))

	var body := "\n".join(lines)
	return (header + "\n" + body + "\n").to_utf8_buffer()


static func build_keyframes_payload(keyframes: Array[Dictionary], jpeg_quality: float = 0.80) -> Dictionary:
	var encoded_frames: Array[Dictionary] = []
	for kf in keyframes:
		var img := kf.get("image", null) as Image
		if img == null or img.is_empty():
			continue
		var jpg_bytes := img.save_jpg_to_buffer(clampf(jpeg_quality, 0.1, 1.0))
		if jpg_bytes.is_empty():
			continue
		var xf: Transform3D = kf.get("extrinsics", Transform3D.IDENTITY)
		var focal: Vector2 = kf.get("focal_length", Vector2.ZERO)
		var principal: Vector2 = kf.get("principal_point", Vector2.ZERO)
		var fov: Vector2 = kf.get("fov", Vector2.ZERO)

		var matrix_4x4 := [
			xf.basis.x.x, xf.basis.y.x, xf.basis.z.x, xf.origin.x,
			xf.basis.x.y, xf.basis.y.y, xf.basis.z.y, xf.origin.y,
			xf.basis.x.z, xf.basis.y.z, xf.basis.z.z, xf.origin.z,
			0.0, 0.0, 0.0, 1.0,
		]

		encoded_frames.append({
			"image_jpg_base64": Marshalls.raw_to_base64(jpg_bytes),
			"width": int(kf.get("width", img.get_width())),
			"height": int(kf.get("height", img.get_height())),
			"capture_time": int(kf.get("capture_time", 0)),
			"focal_length": [focal.x, focal.y],
			"principal_point": [principal.x, principal.y],
			"fov": [fov.x, fov.y],
			"extrinsics_row_major": matrix_4x4,
		})

	return {
		"inputs": {
			"task": "mapanything_reconstruct",
			"keyframes": encoded_frames,
		}
	}
