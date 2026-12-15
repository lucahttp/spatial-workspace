class_name SpatialDemoSimulator
extends RefCounted
## Deterministic offline generator used by the spatial XR demo mode.
##
## Everything produced here is synthetic but self-consistent: the semantic mesh,
## the RGB frames, the depth tensor and the YOLO tensor all describe the same
## room, so the on-device pipeline and the cloud refinement can be exercised on
## a Desktop build without a PICO headset, without the OpenXR PICO extensions
## and without network access.
##
## The generator is intentionally stateless and time driven: the same
## `time_sec` always produces the same frame, so recordings and tests stay
## reproducible.

# --- Semantic labels (PICO spatial mesh label ids) -------------------------

const LABEL_OTHER := 0
const LABEL_FLOOR := 1
const LABEL_CEILING := 2
const LABEL_WALL := 3
const LABEL_DOOR := 4
const LABEL_WINDOW := 5
const LABEL_TABLE := 7
const LABEL_SOFA := 8
const LABEL_CHAIR := 9
const LABEL_PLANT := 16
const LABEL_SCREEN := 17
# The desktop palette of `PicoSpatialMeshManager` groups 17/25/26/27 as
# screen/keyboard/mouse/laptop, so the ids below have to match it.
const LABEL_KEYBOARD := 25
const LABEL_MOUSE := 26
const LABEL_LAPTOP := 27

# --- Room geometry --------------------------------------------------------

const ROOM_MIN := Vector3(-2.3, 0.0, -2.2)
const ROOM_MAX := Vector3(2.3, 2.8, 2.2)
const ROOM_HEIGHT := 2.8
const WALL_THICKNESS := 0.12

# --- YOLO tensor layout ---------------------------------------------------

const YOLO_ROWS := 16
const YOLO_CHANNELS := 84
const YOLO_CLASS_COUNT := 80

const COCO_BOTTLE := 39
const COCO_CHAIR := 56
const COCO_COUCH := 57
const COCO_POTTED_PLANT := 58
const COCO_DINING_TABLE := 60
const COCO_TV := 62
const COCO_LAPTOP := 63
const COCO_KEYBOARD := 66

const DEPTH_TENSOR_SIZE := 64
const CAMERA_FRAME_WIDTH := 128
const CAMERA_FRAME_HEIGHT := 96
const CAMERA_FOCAL := Vector2(112.0, 112.0)

const _LIGHT_DIR := Vector3(-0.35, -0.82, -0.28)

static var _cached_boxes: Array[Dictionary] = []
static var _bg_color_cache: Dictionary = {}
static var _bg_depth_cache: Dictionary = {}


# --- Public API ------------------------------------------------------------

## Builds the procedural semantic mesh of the demo room.
## `lod` 0/1/2 selects the tessellation density (2/4/8 segments per face).
static func generate_demo_mesh_blocks(lod: int = 1) -> Array[Dictionary]:
	var blocks: Array[Dictionary] = []
	var segments := _lod_segments(lod)
	var boxes := _room_boxes()
	for i in range(boxes.size()):
		var box: Dictionary = boxes[i]
		var size: Vector3 = box["size"]
		var mesh := _build_box_mesh(size, int(box["label"]), segments)
		var basis := Basis(Vector3.UP, deg_to_rad(float(box.get("yaw_deg", 0.0))))
		var xform := Transform3D(basis, Vector3(box["center"]))
		blocks.append({
			"uuid": "demo-%04d-%s" % [i, String(box["name"])],
			"transform": xform,
			"mesh": mesh,
			"collision_faces": _box_collision_faces(size),
			"vertex_count": mesh.surface_get_array_len(0),
			"triangle_count": mesh.surface_get_array_index_len(0) / 3,
			"dominant_semantic_name": String(box["name"]),
			"semantic_label": int(box["label"]),
		})
	return blocks


## Renders a synthetic calibrated RGB frame of the demo room.
## The result carries both the raw RGBA8 bytes and an `Image` so that every
## consumer (preview panel, keyframe cache, NIM payload) can use it directly.
static func generate_demo_camera_frame(
	time_sec: float,
	width: int = CAMERA_FRAME_WIDTH,
	height: int = CAMERA_FRAME_HEIGHT
) -> Dictionary:
	var pose := _demo_camera_pose(time_sec)
	var cam_pos: Vector3 = pose["position"]
	var cam_basis: Basis = pose["basis"]
	var f_val: float = float(width) * 0.875
	var focal := Vector2(f_val, f_val)
	var principal := Vector2(float(width) * 0.5, float(height) * 0.5)

	var scene := _render_scene(width, height, cam_pos, cam_basis, focal, principal, _room_boxes())
	var rgba: PackedByteArray = scene["color"]
	_apply_scanline(rgba, width, height, time_sec)

	var image := Image.create_from_data(width, height, false, Image.FORMAT_RGBA8, rgba)
	return {
		"valid": true,
		"source": "demo_simulator",
		"image": image,
		"data": rgba,
		"format": "RGBA8",
		"width": width,
		"height": height,
		"timestamp": time_sec,
		"capture_time": int(time_sec * 1000.0),
		"focal_length": focal,
		"principal_point": principal,
		"fov": Vector2(
			2.0 * atan(float(width) / (2.0 * focal.x)),
			2.0 * atan(float(height) / (2.0 * focal.y))
		),
		"extrinsics": Transform3D(cam_basis, cam_pos),
		"position": cam_pos,
	}


## Builds the float32 depth tensor (Depth Anything style) of the demo room.
static func generate_demo_depth_tensor(
	time_sec: float,
	size: int = DEPTH_TENSOR_SIZE
) -> Dictionary:
	var pose := _demo_camera_pose(time_sec)
	var cam_pos: Vector3 = pose["position"]
	var cam_basis: Basis = pose["basis"]
	var f_val: float = float(size) * 1.09375
	var focal := Vector2(f_val, f_val)
	var principal := Vector2(float(size) * 0.5, float(size) * 0.5)

	var scene := _render_scene(size, size, cam_pos, cam_basis, focal, principal, _room_boxes())
	var depths: PackedFloat32Array = scene["depth"]

	var total := size * size
	var floats := PackedFloat32Array()
	floats.resize(total)
	var phase_off: float = 0.002 * sin(time_sec * 2.0)
	for i in range(total):
		var d: float = depths[i]
		if d > 900.0:
			d = 12.0
		d += phase_off + 0.0005 * float((i & 7) - 4)
		floats[i] = d

	return {
		"data": floats.to_byte_array(),
		"meta": {
			"dimensions": PackedInt32Array([size, size]),
			"channels": 1,
			"data_type": 6,   # FLOAT32
			"usage": 6,       # MAT
			"encoding": 1,    # FLOAT_32
			"source": "demo_simulator",
		},
		"depths": floats,
	}


## Builds the float32 YOLO detection tensor (YOLOv11 style) of the demo room.
## Rows are `[cx, cy, w, h, cls0 ... cls79]` with normalized coordinates.
static func generate_demo_yolo_tensor(time_sec: float) -> Dictionary:
	var pose := _demo_camera_pose(time_sec)
	var cam_pos: Vector3 = pose["position"]
	var cam_basis: Basis = pose["basis"]

	var floats := PackedFloat32Array()
	floats.resize(YOLO_ROWS * YOLO_CHANNELS)

	var detections: Array[Dictionary] = []
	var boxes := _room_boxes()
	var row := 0
	for i in range(boxes.size()):
		var box: Dictionary = boxes[i]
		var coco := int(box.get("coco", 0))
		if coco <= 0:
			continue
		if row >= YOLO_ROWS:
			break
		var rect := _project_box(box, cam_pos, cam_basis)
		if rect.is_empty():
			continue
		var wobble := 0.012 * sin(time_sec * 1.7 + float(i))
		var confidence: float = clampf(float(box.get("confidence", 0.8)) + wobble, 0.0, 1.0)
		var base := row * YOLO_CHANNELS
		floats[base + 0] = float(rect["cx"])
		floats[base + 1] = float(rect["cy"])
		floats[base + 2] = float(rect["w"])
		floats[base + 3] = float(rect["h"])
		floats[base + 4 + coco] = confidence
		detections.append({
			"class_id": coco,
			"label": String(box.get("coco_name", "object")),
			"confidence": confidence,
			"center_norm": Vector2(float(rect["cx"]), float(rect["cy"])),
			"bbox_norm": Rect2(
				float(rect["cx"]) - float(rect["w"]) * 0.5,
				float(rect["cy"]) - float(rect["h"]) * 0.5,
				float(rect["w"]),
				float(rect["h"])
			),
			"world_position": box["center"],
		})
		row += 1

	# Pad the tensor with low confidence rows so the row count matches the
	# advertised layout (the decoder skips them because the score is too low).
	while row < YOLO_ROWS:
		var pad := row * YOLO_CHANNELS
		floats[pad + 0] = 0.5
		floats[pad + 1] = 0.5
		floats[pad + 2] = 0.001
		floats[pad + 3] = 0.001
		row += 1

	return {
		"data": floats.to_byte_array(),
		"meta": {
			"dimensions": PackedInt32Array([1, YOLO_ROWS]),
			"channels": YOLO_CHANNELS,
			"data_type": 6,   # FLOAT32
			"usage": 6,       # MAT
			"encoding": 1,    # FLOAT_32
			"source": "demo_simulator",
		},
		"detections": detections,
	}


## The SpatialLM style room layout of the demo room.
static func generate_demo_room_layout() -> Dictionary:
	return {
		"room_type": "office",
		"summary": "Escritorio rectangular con mesa de trabajo, monitor, sillón, silla y una planta en la esquina.",
		"walls": [
			{
				"start": [-2.3, 0.0, -2.2],
				"end": [2.3, 0.0, -2.2],
				"height": ROOM_HEIGHT,
				"thickness": WALL_THICKNESS,
			},
			{
				"start": [2.3, 0.0, 2.2],
				"end": [-2.3, 0.0, 2.2],
				"height": ROOM_HEIGHT,
				"thickness": WALL_THICKNESS,
			},
			{
				"start": [-2.3, 0.0, 2.2],
				"end": [-2.3, 0.0, -2.2],
				"height": ROOM_HEIGHT,
				"thickness": WALL_THICKNESS,
			},
			{
				"start": [2.3, 0.0, -2.2],
				"end": [2.3, 0.0, 2.2],
				"height": ROOM_HEIGHT,
				"thickness": WALL_THICKNESS,
			},
		],
		"doors": [
			{
				"center": [1.35, 1.0, 2.2],
				"size": [0.95, 2.0, 0.08],
				"yaw_deg": 0.0,
			},
		],
		"windows": [
			{
				"center": [-0.7, 1.55, -2.2],
				"size": [1.5, 1.1, 0.08],
				"yaw_deg": 0.0,
			},
			{
				"center": [2.3, 1.55, 0.3],
				"size": [1.3, 1.1, 0.08],
				"yaw_deg": 90.0,
			},
		],
		"objects": [
			{
				"label": "table",
				"center": [1.45, 0.38, -0.5],
				"size": [1.7, 0.76, 0.85],
				"yaw_deg": 0.0,
			},
			{
				"label": "monitor",
				"center": [1.45, 1.12, -0.82],
				"size": [1.1, 0.62, 0.06],
				"yaw_deg": 0.0,
			},
			{
				"label": "laptop",
				"center": [1.1, 0.8, -0.35],
				"size": [0.38, 0.05, 0.28],
				"yaw_deg": 0.0,
			},
			{
				"label": "keyboard",
				"center": [1.45, 0.785, -0.3],
				"size": [0.46, 0.04, 0.16],
				"yaw_deg": 0.0,
			},
			{
				"label": "bottle",
				"center": [1.9, 0.87, -0.3],
				"size": [0.09, 0.22, 0.09],
				"yaw_deg": 0.0,
			},
			{
				"label": "sofa",
				"center": [0.0, 0.42, 1.75],
				"size": [1.9, 0.84, 0.8],
				"yaw_deg": 0.0,
			},
			{
				"label": "chair",
				"center": [-1.6, 0.46, 0.55],
				"size": [0.56, 0.92, 0.56],
				"yaw_deg": 90.0,
			},
			{
				"label": "plant",
				"center": [2.0, 0.45, 1.7],
				"size": [0.5, 0.9, 0.5],
				"yaw_deg": 0.0,
			},
		],
		"source": "demo_simulator",
	}


## The NVIDIA NIM style scene analysis of the demo room.
static func generate_demo_nim_analysis() -> String:
	return (
		"La vista muestra una habitacion rectangular de aproximadamente 4,6 x 4,4 metros "
		+ "con piso gris y paredes claras. En la zona de la derecha hay un escritorio con "
		+ "monitor, teclado, notebook y una botella; por detras del escritorio se "
		+ "observan un sillón, una silla y una planta en la esquina. Hay una puerta de "
		+ "madera en la pared del fondo y dos ventanas que aportan luz natural. "
		+ "No se detectan personas ni objetos en movimiento. Se recomienda despejar el "
		+ "pasillo entre la silla y la mesa para mejorar la navegacion y el alcance del "
		+ "raycast de las detecciones."
	)


## Hybrid LAN demo grounding payload returned by `CloudSpatialApiClient` when
## `demo_mode` is enabled. Structured as an `xr.observation.v1` /
## `xr.grounding.v1`-style response consistent with the demo room frames.
static func generate_demo_spatial_grounding() -> Dictionary:
	var boxes: Array[Dictionary] = _room_boxes()
	var pose: Dictionary = _demo_camera_pose(0.0)
	var cam_pos: Vector3 = pose["position"]
	var cam_basis: Basis = pose["basis"]

	var detections_2d: Array[Dictionary] = []
	var objects_3d: Array[Dictionary] = []
	var points: Array[Dictionary] = []
	var labels_present: Dictionary = {}
	var obj_index: int = 0
	for i in range(boxes.size()):
		var box: Dictionary = boxes[i]
		var coco: int = int(box.get("coco", 0))
		if coco <= 0:
			continue
		var label: String = String(box.get("coco_name", coco_class_name(coco)))
		labels_present[label] = true
		var center: Vector3 = box["center"]
		var size: Vector3 = box["size"]
		var conf: float = clampf(float(box.get("confidence", 0.85)), 0.0, 1.0)
		var yaw_deg: float = float(box.get("yaw_deg", 0.0))
		var rect: Dictionary = _project_box(box, cam_pos, cam_basis)
		var cx: float = 0.5
		var cy: float = 0.5
		var w: float = 0.12
		var h: float = 0.12
		if not rect.is_empty():
			cx = clampf(float(rect.get("cx", 0.5)), 0.0, 1.0)
			cy = clampf(float(rect.get("cy", 0.5)), 0.0, 1.0)
			w = clampf(float(rect.get("w", 0.12)), 0.01, 1.0)
			h = clampf(float(rect.get("h", 0.12)), 0.01, 1.0)
		else:
			cx = clampf(0.18 + 0.12 * float(obj_index % 5), 0.05, 0.95)
			cy = clampf(0.30 + 0.08 * float(obj_index % 4), 0.05, 0.95)
		var x1: float = clampf(cx - w * 0.5, 0.0, 1.0)
		var y1: float = clampf(cy - h * 0.5, 0.0, 1.0)
		var x2: float = clampf(cx + w * 0.5, 0.0, 1.0)
		var y2: float = clampf(cy + h * 0.5, 0.0, 1.0)
		var object_id: String = "demo-%s-%d" % [label.replace(" ", "_"), obj_index]
		detections_2d.append({
			"id": object_id,
			"label": label,
			"bbox_norm": [x1, y1, x2, y2],
			"bbox_1000": [
				int(round(x1 * 1000.0)),
				int(round(y1 * 1000.0)),
				int(round(x2 * 1000.0)),
				int(round(y2 * 1000.0)),
			],
			"point_norm": [cx, cy],
			"confidence": conf,
		})
		objects_3d.append({
			"id": object_id,
			"label": label,
			"center": [center.x, center.y, center.z],
			"size": [size.x, size.y, size.z],
			"yaw": deg_to_rad(yaw_deg),
			"confidence": conf,
			"source": "demo://hybrid-lan",
		})
		points.append({
			"id": "pt_" + object_id,
			"label": label,
			"position": [center.x, center.y + size.y * 0.5, center.z],
			"confidence": conf,
		})
		obj_index += 1

	points.append({
		"id": "pt_floor_center",
		"label": "floor",
		"position": [0.0, 0.0, 0.0],
		"confidence": 0.99,
	})

	var relations: Array[Dictionary] = []
	if labels_present.has("bottle") and labels_present.has("dining table"):
		relations.append({"subject": "bottle", "relation": "on", "object": "dining table", "confidence": 0.90})
	if labels_present.has("keyboard") and labels_present.has("dining table"):
		relations.append({"subject": "keyboard", "relation": "on", "object": "dining table", "confidence": 0.88})
	if labels_present.has("laptop") and labels_present.has("dining table"):
		relations.append({"subject": "laptop", "relation": "on", "object": "dining table", "confidence": 0.86})
	if labels_present.has("tv") and labels_present.has("dining table"):
		relations.append({"subject": "tv", "relation": "on", "object": "dining table", "confidence": 0.90})
	if labels_present.has("chair") and labels_present.has("dining table"):
		relations.append({"subject": "chair", "relation": "near", "object": "dining table", "confidence": 0.72})
	if labels_present.has("couch") and labels_present.has("dining table"):
		relations.append({"subject": "couch", "relation": "near", "object": "dining table", "confidence": 0.68})
	if labels_present.has("potted plant") and labels_present.has("couch"):
		relations.append({"subject": "potted plant", "relation": "near", "object": "couch", "confidence": 0.70})

	return {
		"ok": true,
		"schema": "xr.observation.v1",
		"result_schema": "xr.grounding.v1",
		"source": "demo://hybrid-lan",
		"provider": "demo_simulator",
		"timestamp_ms": 0,
		"scene_graph_version": 1,
		"detections_2d": detections_2d,
		"objects_3d": objects_3d,
		"points": points,
		"relations": relations,
	}


## World positions of the detectable demo objects, keyed by COCO class id.
static func demo_object_world_positions() -> Dictionary:
	var out: Dictionary = {}
	var boxes := _room_boxes()
	for i in range(boxes.size()):
		var box: Dictionary = boxes[i]
		var coco := int(box.get("coco", 0))
		if coco <= 0:
			continue
		if not out.has(coco):
			out[coco] = box["center"]
	return out


## Human readable names for the COCO classes used by the demo room.
static func coco_class_name(class_id: int) -> String:
	match class_id:
		COCO_BOTTLE:
			return "bottle"
		COCO_CHAIR:
			return "chair"
		COCO_COUCH:
			return "couch"
		COCO_POTTED_PLANT:
			return "potted plant"
		COCO_DINING_TABLE:
			return "dining table"
		COCO_TV:
			return "tv"
		COCO_LAPTOP:
			return "laptop"
		COCO_KEYBOARD:
			return "keyboard"
		_:
			return "object"


# --- Room description ------------------------------------------------------

static func _room_boxes() -> Array[Dictionary]:
	if not _cached_boxes.is_empty():
		return _cached_boxes
	var boxes: Array[Dictionary] = []
	boxes.append({
		"name": "floor",
		"label": LABEL_FLOOR,
		"center": Vector3(0.0, -0.05, 0.0),
		"size": Vector3(4.72, 0.1, 4.52),
		"yaw_deg": 0.0,
		"color": Color(0.40, 0.42, 0.46),
		"coco": 0,
	})
	boxes.append({
		"name": "ceiling",
		"label": LABEL_CEILING,
		"center": Vector3(0.0, 2.85, 0.0),
		"size": Vector3(4.72, 0.1, 4.52),
		"yaw_deg": 0.0,
		"color": Color(0.58, 0.60, 0.64),
		"coco": 0,
	})
	boxes.append({
		"name": "wall_north",
		"label": LABEL_WALL,
		"center": Vector3(0.0, 1.4, -2.26),
		"size": Vector3(4.72, 2.8, WALL_THICKNESS),
		"yaw_deg": 0.0,
		"color": Color(0.72, 0.74, 0.78),
		"coco": 0,
	})
	boxes.append({
		"name": "wall_south",
		"label": LABEL_WALL,
		"center": Vector3(0.0, 1.4, 2.26),
		"size": Vector3(4.72, 2.8, WALL_THICKNESS),
		"yaw_deg": 0.0,
		"color": Color(0.70, 0.72, 0.76),
		"coco": 0,
	})
	boxes.append({
		"name": "wall_west",
		"label": LABEL_WALL,
		"center": Vector3(-2.36, 1.4, 0.0),
		"size": Vector3(WALL_THICKNESS, 2.8, 4.4),
		"yaw_deg": 0.0,
		"color": Color(0.68, 0.70, 0.75),
		"coco": 0,
	})
	boxes.append({
		"name": "wall_east",
		"label": LABEL_WALL,
		"center": Vector3(2.36, 1.4, 0.0),
		"size": Vector3(WALL_THICKNESS, 2.8, 4.4),
		"yaw_deg": 0.0,
		"color": Color(0.71, 0.73, 0.77),
		"coco": 0,
	})
	boxes.append({
		"name": "door",
		"label": LABEL_DOOR,
		"center": Vector3(1.35, 1.0, 2.18),
		"size": Vector3(0.95, 2.0, 0.1),
		"yaw_deg": 0.0,
		"color": Color(0.46, 0.31, 0.20),
		"coco": 0,
	})
	boxes.append({
		"name": "window_north",
		"label": LABEL_WINDOW,
		"center": Vector3(-0.7, 1.55, -2.18),
		"size": Vector3(1.5, 1.1, 0.1),
		"yaw_deg": 0.0,
		"color": Color(0.62, 0.82, 0.95),
		"coco": 0,
	})
	boxes.append({
		"name": "window_east",
		"label": LABEL_WINDOW,
		"center": Vector3(2.28, 1.55, 0.3),
		"size": Vector3(1.3, 1.1, 0.1),
		"yaw_deg": 90.0,
		"color": Color(0.62, 0.82, 0.95),
		"coco": 0,
	})
	boxes.append({
		"name": "table",
		"label": LABEL_TABLE,
		"center": Vector3(1.45, 0.38, -0.5),
		"size": Vector3(1.7, 0.76, 0.85),
		"yaw_deg": 0.0,
		"color": Color(0.55, 0.38, 0.24),
		"coco": COCO_DINING_TABLE,
		"coco_name": "dining table",
		"confidence": 0.94,
	})
	boxes.append({
		"name": "monitor",
		"label": LABEL_SCREEN,
		"center": Vector3(1.45, 1.12, -0.82),
		"size": Vector3(1.1, 0.62, 0.06),
		"yaw_deg": 0.0,
		"color": Color(0.30, 0.80, 0.95),
		"coco": COCO_TV,
		"coco_name": "tv",
		"confidence": 0.92,
	})
	boxes.append({
		"name": "laptop",
		"label": LABEL_LAPTOP,
		"center": Vector3(1.1, 0.8, -0.35),
		"size": Vector3(0.38, 0.05, 0.28),
		"yaw_deg": 0.0,
		"color": Color(0.28, 0.30, 0.34),
		"coco": COCO_LAPTOP,
		"coco_name": "laptop",
		"confidence": 0.87,
	})
	boxes.append({
		"name": "keyboard",
		"label": LABEL_KEYBOARD,
		"center": Vector3(1.45, 0.785, -0.3),
		"size": Vector3(0.46, 0.04, 0.16),
		"yaw_deg": 0.0,
		"color": Color(0.22, 0.24, 0.28),
		"coco": COCO_KEYBOARD,
		"coco_name": "keyboard",
		"confidence": 0.84,
	})
	boxes.append({
		"name": "bottle",
		"label": LABEL_OTHER,
		"center": Vector3(1.9, 0.87, -0.3),
		"size": Vector3(0.09, 0.22, 0.09),
		"yaw_deg": 0.0,
		"color": Color(0.35, 0.62, 0.75),
		"coco": COCO_BOTTLE,
		"coco_name": "bottle",
		"confidence": 0.78,
	})
	boxes.append({
		"name": "sofa",
		"label": LABEL_SOFA,
		"center": Vector3(0.0, 0.42, 1.75),
		"size": Vector3(1.9, 0.84, 0.8),
		"yaw_deg": 0.0,
		"color": Color(0.32, 0.36, 0.52),
		"coco": COCO_COUCH,
		"coco_name": "couch",
		"confidence": 0.93,
	})
	boxes.append({
		"name": "chair",
		"label": LABEL_CHAIR,
		"center": Vector3(-1.6, 0.46, 0.55),
		"size": Vector3(0.56, 0.92, 0.56),
		"yaw_deg": 90.0,
		"color": Color(0.30, 0.34, 0.48),
		"coco": COCO_CHAIR,
		"coco_name": "chair",
		"confidence": 0.89,
	})
	boxes.append({
		"name": "plant",
		"label": LABEL_PLANT,
		"center": Vector3(2.0, 0.45, 1.7),
		"size": Vector3(0.5, 0.9, 0.5),
		"yaw_deg": 0.0,
		"color": Color(0.25, 0.55, 0.28),
		"coco": COCO_POTTED_PLANT,
		"coco_name": "potted plant",
		"confidence": 0.90,
	})
	_cached_boxes = boxes
	return _cached_boxes


# --- Mesh helpers ----------------------------------------------------------

static func _lod_segments(lod: int) -> int:
	match clampi(lod, 0, 2):
		0:
			return 2
		1:
			return 4
		_:
			return 8


## Builds a subdivided box mesh. Every vertex carries the semantic label in
## the red channel so the semantic debug shader can read it back.
static func _build_box_mesh(size: Vector3, label_id: int, segments: int) -> ArrayMesh:
	var sx := size.x
	var sy := size.y
	var sz := size.z
	var n: int = maxi(1, segments)

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var vertex_color := Color(float(label_id) / 255.0, 0.0, 0.0, 1.0)

	# Face description: origin, u axis, v axis, normal. `u x v == normal` so
	# the triangle winding is counter clockwise when seen from outside.
	var faces := [
		{"o": Vector3(sx * 0.5, -sy * 0.5, -sz * 0.5), "u": Vector3(0.0, sy, 0.0), "v": Vector3(0.0, 0.0, sz), "n": Vector3(1.0, 0.0, 0.0)},
		{"o": Vector3(-sx * 0.5, -sy * 0.5, sz * 0.5), "u": Vector3(0.0, sy, 0.0), "v": Vector3(0.0, 0.0, -sz), "n": Vector3(-1.0, 0.0, 0.0)},
		{"o": Vector3(-sx * 0.5, sy * 0.5, sz * 0.5), "u": Vector3(sx, 0.0, 0.0), "v": Vector3(0.0, 0.0, -sz), "n": Vector3(0.0, 1.0, 0.0)},
		{"o": Vector3(-sx * 0.5, -sy * 0.5, -sz * 0.5), "u": Vector3(sx, 0.0, 0.0), "v": Vector3(0.0, 0.0, sz), "n": Vector3(0.0, -1.0, 0.0)},
		{"o": Vector3(-sx * 0.5, -sy * 0.5, sz * 0.5), "u": Vector3(sx, 0.0, 0.0), "v": Vector3(0.0, sy, 0.0), "n": Vector3(0.0, 0.0, 1.0)},
		{"o": Vector3(sx * 0.5, -sy * 0.5, -sz * 0.5), "u": Vector3(-sx, 0.0, 0.0), "v": Vector3(0.0, sy, 0.0), "n": Vector3(0.0, 0.0, -1.0)},
	]

	for face in faces:
		var origin: Vector3 = face["o"]
		var u_axis: Vector3 = face["u"]
		var v_axis: Vector3 = face["v"]
		var normal: Vector3 = face["n"]
		var base := verts.size()
		for j in range(n + 1):
			for i in range(n + 1):
				var fu := float(i) / float(n)
				var fv := float(j) / float(n)
				verts.append(origin + u_axis * fu + v_axis * fv)
				norms.append(normal)
				colors.append(vertex_color)
		for j in range(n):
			for i in range(n):
				var a := base + j * (n + 1) + i
				var b := a + 1
				var c := a + (n + 1)
				var d := c + 1
				indices.append(a)
				indices.append(b)
				indices.append(d)
				indices.append(a)
				indices.append(d)
				indices.append(c)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = norms
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Triangle soup of the plain box, used for the concave collision shape.
static func _box_collision_faces(size: Vector3) -> PackedVector3Array:
	var sx := size.x * 0.5
	var sy := size.y * 0.5
	var sz := size.z * 0.5
	var c := [
		Vector3(-sx, -sy, -sz), Vector3(sx, -sy, -sz), Vector3(sx, sy, -sz), Vector3(-sx, sy, -sz),
		Vector3(-sx, -sy, sz), Vector3(sx, -sy, sz), Vector3(sx, sy, sz), Vector3(-sx, sy, sz),
	]
	var quads := [
		[0, 1, 2, 3], [4, 5, 6, 7], [0, 4, 7, 3], [1, 5, 6, 2], [3, 2, 6, 7], [0, 1, 5, 4],
	]
	var faces := PackedVector3Array()
	for quad in quads:
		var a: Vector3 = c[quad[0]]
		var b: Vector3 = c[quad[1]]
		var cc: Vector3 = c[quad[2]]
		var d: Vector3 = c[quad[3]]
		faces.append(a)
		faces.append(b)
		faces.append(cc)
		faces.append(a)
		faces.append(cc)
		faces.append(d)
	return faces


# --- Camera ---------------------------------------------------------------

static func _demo_camera_pose(time_sec: float) -> Dictionary:
	var t := maxf(0.0, time_sec)
	var pos := Vector3(
		-0.35 + 0.28 * sin(t * 0.35),
		1.52 + 0.06 * sin(t * 0.23),
		0.95 + 0.24 * cos(t * 0.31)
	)
	var look := Vector3(
		1.20 + 0.25 * sin(t * 0.25),
		0.95 + 0.05 * cos(t * 0.19),
		-0.55 + 0.28 * sin(t * 0.17)
	)
	return {"position": pos, "basis": _look_at_basis(pos, look)}


## Builds a camera basis (-Z forward, +Y up) looking from `pos` towards `look`.
static func _look_at_basis(pos: Vector3, look: Vector3) -> Basis:
	var forward := (look - pos)
	if forward.length_squared() < 0.000001:
		forward = Vector3.FORWARD
	forward = forward.normalized()
	var right := forward.cross(Vector3.UP)
	if right.length_squared() < 0.000001:
		right = Vector3.RIGHT
	right = right.normalized()
	var up := right.cross(forward).normalized()
	return Basis(right, up, -forward)


# --- Software renderer -----------------------------------------------------

## Rasterizes the room boxes into a color buffer (RGBA8) and a depth buffer
## (metric distance along the optical axis).
##
## The buffers are created and filled here on purpose: packed arrays are
## copy-on-write, so keeping every write inside the owning function avoids
## surprising copies.
static func _render_scene(
	width: int,
	height: int,
	cam_pos: Vector3,
	cam_basis: Basis,
	focal: Vector2,
	principal: Vector2,
	boxes: Array[Dictionary]
) -> Dictionary:
	var w: int = maxi(1, width)
	var h: int = maxi(1, height)
	var pixel_count: int = w * h

	if not _bg_color_cache.has(pixel_count):
		var init_c := PackedByteArray()
		init_c.resize(pixel_count * 4)
		var init_d := PackedFloat32Array()
		init_d.resize(pixel_count)
		init_d.fill(1000.0)
		for idx_bg in range(pixel_count):
			var off_bg: int = idx_bg * 4
			init_c[off_bg + 0] = 16
			init_c[off_bg + 1] = 18
			init_c[off_bg + 2] = 24
			init_c[off_bg + 3] = 255
		_bg_color_cache[pixel_count] = init_c
		_bg_depth_cache[pixel_count] = init_d

	var color: PackedByteArray = (_bg_color_cache[pixel_count] as PackedByteArray).duplicate()
	var depth: PackedFloat32Array = (_bg_depth_cache[pixel_count] as PackedFloat32Array).duplicate()

	var inv_basis := cam_basis.transposed()
	var light_dir := _LIGHT_DIR.normalized()

	var sx: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var sy: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var invz: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var awx: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var awz: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var corners: Array[Vector3] = [
		Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO,
		Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO,
	]

	for bi in range(boxes.size()):
		var box: Dictionary = boxes[bi]
		var center: Vector3 = box["center"]
		var size: Vector3 = box["size"]
		var yaw := deg_to_rad(float(box.get("yaw_deg", 0.0)))
		var rot := Basis(Vector3.UP, yaw)
		var label_id := int(box.get("label", LABEL_OTHER))
		var is_floor := label_id == LABEL_FLOOR
		var base_color: Color = box.get("color", Color(0.6, 0.6, 0.6))
		var emissive := label_id == LABEL_WINDOW or label_id == LABEL_SCREEN

		for ci_box in range(8):
			var local_corner: Vector3 = _UNIT_CORNERS[ci_box]
			corners[ci_box] = center + rot * (local_corner * size)

		for face in _BOX_FACES:
			var face_idx: Array = face
			var c0: Vector3 = corners[face_idx[0]]
			var c1: Vector3 = corners[face_idx[1]]
			var c2: Vector3 = corners[face_idx[2]]
			var normal := (c1 - c0).cross(c2 - c0).normalized()
			if normal.dot(cam_pos - c0) > 0.0:
				continue

			var visible := true
			for ci in range(4):
				var world_p: Vector3 = corners[face_idx[ci]]
				var local_p := inv_basis * (world_p - cam_pos)
				var z_depth := -local_p.z
				if z_depth < 0.05:
					visible = false
					break
				var inv_z := 1.0 / z_depth
				sx[ci] = principal.x + focal.x * local_p.x * inv_z
				sy[ci] = principal.y - focal.y * local_p.y * inv_z
				invz[ci] = inv_z
				if is_floor:
					awx[ci] = world_p.x * inv_z
					awz[ci] = world_p.z * inv_z
			if not visible:
				continue

			var min_y := minf(minf(sy[0], sy[1]), minf(sy[2], sy[3]))
			var max_y := maxf(maxf(sy[0], sy[1]), maxf(sy[2], sy[3]))
			var y0: int = maxi(0, int(floor(min_y)))
			var y1: int = mini(h - 1, int(ceil(max_y)))
			if y0 > y1:
				continue

			var lit_r := 0.0
			var lit_g := 0.0
			var lit_b := 0.0
			if emissive:
				lit_r = minf(1.0, base_color.r * 1.25) * 255.0
				lit_g = minf(1.0, base_color.g * 1.25) * 255.0
				lit_b = minf(1.0, base_color.b * 1.25) * 255.0
			else:
				var diffuse := maxf(0.0, -normal.dot(light_dir))
				var shade := (0.34 + 0.66 * diffuse) * 255.0
				lit_r = base_color.r * shade
				lit_g = base_color.g * shade
				lit_b = base_color.b * shade

			for y in range(y0, y1 + 1):
				var yc := float(y) + 0.5
				var hit_count := 0
				var xa := 0.0
				var xb := 0.0
				var inv_a := 0.0
				var inv_b := 0.0
				var wxa := 0.0
				var wxb := 0.0
				var wza := 0.0
				var wzb := 0.0

				for e in range(4):
					var i0 := e
					var i1 := (e + 1) & 3
					var y_i0: float = sy[i0]
					var y_i1: float = sy[i1]
					if (y_i0 <= yc and y_i1 > yc) or (y_i1 <= yc and y_i0 > yc):
						var t_edge := (yc - y_i0) / (y_i1 - y_i0)
						var x_val: float = sx[i0] + t_edge * (sx[i1] - sx[i0])
						var inv_val: float = invz[i0] + t_edge * (invz[i1] - invz[i0])
						var wx_val: float = 0.0
						var wz_val: float = 0.0
						if is_floor:
							wx_val = awx[i0] + t_edge * (awx[i1] - awx[i0])
							wz_val = awz[i0] + t_edge * (awz[i1] - awz[i0])
						if hit_count == 0:
							xa = x_val
							inv_a = inv_val
							wxa = wx_val
							wza = wz_val
							hit_count = 1
						else:
							xb = x_val
							inv_b = inv_val
							wxb = wx_val
							wzb = wz_val
							hit_count = 2
							break

				if hit_count < 2:
					continue

				if xb < xa:
					var tx := xa; xa = xb; xb = tx
					var ti := inv_a; inv_a = inv_b; inv_b = ti
					if is_floor:
						var twx := wxa; wxa = wxb; wxb = twx
						var twz := wza; wza = wzb; wzb = twz

				var x_start: int = maxi(0, int(ceil(xa - 0.5)))
				var x_end: int = mini(w - 1, int(floor(xb - 0.5)))
				if x_end < x_start:
					continue
				var span := xb - xa
				var inv_span := 0.0 if absf(span) <= 0.000001 else 1.0 / span
				var row_base := y * w

				for x in range(x_start, x_end + 1):
					var t_span := clampf((float(x) + 0.5 - xa) * inv_span, 0.0, 1.0)
					var inv_p := inv_a + t_span * (inv_b - inv_a)
					if inv_p <= 0.000001:
						continue
					var z_p := 1.0 / inv_p
					var idx := row_base + x
					if z_p >= depth[idx]:
						continue
					depth[idx] = z_p

					var px_r := lit_r
					var px_g := lit_g
					var px_b := lit_b
					if is_floor:
						var world_x := (wxa + t_span * (wxb - wxa)) * z_p
						var world_z := (wza + t_span * (wzb - wza)) * z_p
						var grid := maxf(_grid_line(world_x, 0.5), _grid_line(world_z, 0.5)) * 0.30
						var inv_g := 1.0 - grid
						px_r = px_r * inv_g + 219.3 * grid
						px_g = px_g * inv_g + 229.5 * grid
						px_b = px_b * inv_g + 249.9 * grid

					var fog := minf(z_p * 0.07142857, 0.42)
					var inv_f := 1.0 - fog
					var idx4 := idx * 4
					color[idx4 + 0] = int(px_r * inv_f + 25.5 * fog)
					color[idx4 + 1] = int(px_g * inv_f + 30.6 * fog)
					color[idx4 + 2] = int(px_b * inv_f + 43.35 * fog)
					color[idx4 + 3] = 255

	return {"color": color, "depth": depth}


## Unit cube corners and the matching quad faces (counter clockwise outwards).
const _UNIT_CORNERS := [
	Vector3(-0.5, -0.5, -0.5),
	Vector3(0.5, -0.5, -0.5),
	Vector3(0.5, 0.5, -0.5),
	Vector3(-0.5, 0.5, -0.5),
	Vector3(-0.5, -0.5, 0.5),
	Vector3(0.5, -0.5, 0.5),
	Vector3(0.5, 0.5, 0.5),
	Vector3(-0.5, 0.5, 0.5),
]

const _BOX_FACES: Array = [
	[0, 3, 2, 1],
	[4, 5, 6, 7],
	[0, 4, 7, 3],
	[1, 2, 6, 5],
	[3, 7, 6, 2],
	[0, 1, 5, 4],
]


## Strength of a grid line at the given world coordinate (0..1).
static func _grid_line(value: float, spacing: float) -> float:
	var m := fposmod(value, spacing)
	var d := minf(m, spacing - m)
	return 1.0 - clampf(d / 0.014, 0.0, 1.0)


## Sweeping scanline overlay that makes the demo frames read as "live".
static func _apply_scanline(color: PackedByteArray, width: int, height: int, time_sec: float) -> void:
	var band_center := fposmod(time_sec * 0.35, 1.0) * float(height)
	var band_height := maxf(4.0, float(height) * 0.04)
	for y in range(height):
		var d := absf(float(y) + 0.5 - band_center)
		if d > band_height:
			continue
		var strength := (1.0 - d / band_height) * 0.30
		for x in range(width):
			var idx := (y * width + x) * 4
			color[idx + 0] = int(clampf(float(color[idx + 0]) + 40.0 * strength, 0.0, 255.0))
			color[idx + 1] = int(clampf(float(color[idx + 1]) + 150.0 * strength, 0.0, 255.0))
			color[idx + 2] = int(clampf(float(color[idx + 2]) + 170.0 * strength, 0.0, 255.0))


## Projects an axis aligned (optionally yawed) box into normalized image space.
static func _project_box(box: Dictionary, cam_pos: Vector3, cam_basis: Basis) -> Dictionary:
	var center: Vector3 = box["center"]
	var size: Vector3 = box["size"]
	var yaw := deg_to_rad(float(box.get("yaw_deg", 0.0)))
	var rot := Basis(Vector3.UP, yaw)
	var inv_basis := cam_basis.transposed()
	var focal := Vector2(320.0, 240.0)
	var principal := Vector2(160.0, 120.0)

	var min_x := INF
	var max_x := -INF
	var min_y := INF
	var max_y := -INF
	for corner in _UNIT_CORNERS:
		var local_corner: Vector3 = corner
		var world_p: Vector3 = center + rot * (local_corner * size)
		var local_p := inv_basis * (world_p - cam_pos)
		var z_depth := -local_p.z
		if z_depth < 0.05:
			return {}
		var inv_z := 1.0 / z_depth
		var px := principal.x + focal.x * local_p.x * inv_z
		var py := principal.y - focal.y * local_p.y * inv_z
		min_x = minf(min_x, px)
		max_x = maxf(max_x, px)
		min_y = minf(min_y, py)
		max_y = maxf(max_y, py)

	var x0 := clampf(_to_norm_x(min_x, focal.x, principal.x), 0.0, 1.0)
	var x1 := clampf(_to_norm_x(max_x, focal.x, principal.x), 0.0, 1.0)
	var y0 := clampf(_to_norm_y(min_y, focal.y, principal.y), 0.0, 1.0)
	var y1 := clampf(_to_norm_y(max_y, focal.y, principal.y), 0.0, 1.0)
	return {
		"cx": (x0 + x1) * 0.5,
		"cy": (y0 + y1) * 0.5,
		"w": maxf(0.005, x1 - x0),
		"h": maxf(0.005, y1 - y0),
	}


static func _to_norm_x(pixel_x: float, focal_x: float, principal_x: float) -> float:
	return 0.5 + (pixel_x - principal_x) / (2.0 * focal_x)


static func _to_norm_y(pixel_y: float, focal_y: float, principal_y: float) -> float:
	return 0.5 + (pixel_y - principal_y) / (2.0 * focal_y)
