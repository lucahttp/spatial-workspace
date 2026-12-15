class_name OnDeviceTensorDecoders
extends RefCounted
## Pure GDScript decoders for raw NPU readback tensors from PICO SecureMR:
##   - Depth-Anything-V2-Small float32 depth maps -> normalized Turbo RGB8 heatmap
##   - YOLOv11-Det float32 `[1, 8400, 84]` / `[1, 84, 8400]` -> COCO 2017 boxes + NMS

const COCO_LABELS := [
	"person", "bicycle", "car", "motorcycle", "airplane", "bus", "train", "truck",
	"boat", "traffic light", "fire hydrant", "stop sign", "parking meter", "bench", "bird", "cat",
	"dog", "horse", "sheep", "cow", "elephant", "bear", "zebra", "giraffe",
	"backpack", "umbrella", "handbag", "tie", "suitcase", "frisbee", "skis", "snowboard",
	"sports ball", "kite", "baseball bat", "baseball glove", "skateboard", "surfboard", "tennis racket", "bottle",
	"wine glass", "cup", "fork", "knife", "spoon", "bowl", "banana", "apple",
	"sandwich", "orange", "broccoli", "carrot", "hot dog", "pizza", "donut", "cake",
	"chair", "couch", "potted plant", "bed", "dining table", "toilet", "tv", "laptop",
	"mouse", "remote", "keyboard", "cell phone", "microwave", "oven", "toaster", "sink",
	"refrigerator", "book", "clock", "vase", "scissors", "teddy bear", "hair drier", "toothbrush",
]

static var _turbo_lut: PackedByteArray = PackedByteArray()


static func decode_depth_to_heatmap(data: PackedByteArray, meta: Dictionary, max_preview_dim: int = 160) -> Dictionary:
	if data.is_empty() or (data.size() % 4) != 0:
		return {"valid": false}
	var floats := data.to_float32_array()
	if floats.is_empty():
		return {"valid": false}

	var dims: PackedInt32Array = meta.get("dimensions", PackedInt32Array())
	var src_h := 0
	var src_w := 0
	if dims.size() >= 3 and dims[0] == 1 and dims[1] > 1 and dims[2] > 1:
		src_h = dims[1]
		src_w = dims[2]
	elif dims.size() >= 2 and dims[0] > 1 and dims[1] > 1:
		src_h = dims[0]
		src_w = dims[1]
	else:
		var side := int(round(sqrt(float(floats.size()))))
		src_h = side
		src_w = side

	if src_w <= 0 or src_h <= 0 or floats.size() < src_w * src_h:
		return {"valid": false}

	var step := maxi(1, int(ceil(float(maxi(src_w, src_h)) / float(maxi(32, max_preview_dim)))))
	var out_w := int((src_w + step - 1) / step)
	var out_h := int((src_h + step - 1) / step)

	var min_v := INF
	var max_v := -INF
	for oy in range(out_h):
		var sy := mini(src_h - 1, oy * step)
		var row_off := sy * src_w
		for ox in range(out_w):
			var sx := mini(src_w - 1, ox * step)
			var v := floats[row_off + sx]
			if is_finite(v):
				if v < min_v:
					min_v = v
				if v > max_v:
					max_v = v

	if not is_finite(min_v) or not is_finite(max_v):
		return {"valid": false}

	var span := max_v - min_v
	var degenerate := span <= 1e-6
	var inv_span := 0.0 if degenerate else 1.0 / span

	var center_idx := (src_h / 2) * src_w + (src_w / 2)
	var center_raw := floats[clampi(center_idx, 0, floats.size() - 1)]
	var center_v := min_v if not is_finite(center_raw) else center_raw

	var lut := _get_turbo_lut()
	var rgb := PackedByteArray()
	rgb.resize(out_w * out_h * 3)

	var write_idx := 0
	for oy in range(out_h):
		var sy := mini(src_h - 1, oy * step)
		var row_off := sy * src_w
		for ox in range(out_w):
			var sx := mini(src_w - 1, ox * step)
			var v := floats[row_off + sx]
			var t := 0.5
			if not degenerate and is_finite(v):
				t = clampf((v - min_v) * inv_span, 0.0, 1.0)
			var lut_idx := clampi(int(round(t * 255.0)), 0, 255) * 3
			rgb[write_idx] = lut[lut_idx]
			rgb[write_idx + 1] = lut[lut_idx + 1]
			rgb[write_idx + 2] = lut[lut_idx + 2]
			write_idx += 3

	var img := Image.create_from_data(out_w, out_h, false, Image.FORMAT_RGB8, rgb)
	if img == null or img.is_empty():
		return {"valid": false}

	return {
		"valid": true,
		"image": img,
		"width": out_w,
		"height": out_h,
		"src_width": src_w,
		"src_height": src_h,
		"min": min_v,
		"max": max_v,
		"center": center_v,
	}


static func decode_yolo_detections(
	data: PackedByteArray,
	meta: Dictionary,
	input_width: int = 640,
	input_height: int = 640,
	conf_threshold: float = 0.35,
	iou_threshold: float = 0.45,
	max_detections: int = 16
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if data.is_empty() or (data.size() % 4) != 0:
		return results
	var floats := data.to_float32_array()
	if floats.is_empty():
		return results

	var channels := int(meta.get("channels", 1))
	var dims: PackedInt32Array = meta.get("dimensions", PackedInt32Array())
	var row_major := true
	var stride_c := 84
	var num_boxes := 0

	if channels >= 5:
		row_major = true
		stride_c = channels
		num_boxes = int(floats.size() / stride_c)
	else:
		var clean_dims: Array[int] = []
		for d in dims:
			if d > 1:
				clean_dims.append(d)
		if clean_dims.size() >= 2:
			var d0 := clean_dims[0]
			var d1 := clean_dims[1]
			if d0 <= 128 and d1 > 128:
				row_major = false
				stride_c = d0
				num_boxes = d1
			else:
				row_major = true
				num_boxes = d0
				stride_c = d1
		else:
			row_major = true
			stride_c = 84
			num_boxes = int(floats.size() / stride_c)

	if stride_c <= 4 or num_boxes <= 0 or floats.size() < num_boxes * stride_c:
		return results

	var num_classes := stride_c - 4
	var raw_candidates: Array[Dictionary] = []
	var max_coord := 0.0
	var stride_outer := stride_c if row_major else 1
	var stride_inner := 1 if row_major else num_boxes

	for i in range(num_boxes):
		var box_off := i * stride_outer
		var best_cls := -1
		var best_score := conf_threshold
		for c in range(num_classes):
			var sc := floats[box_off + (4 + c) * stride_inner]
			if sc >= best_score and sc <= 1.05:
				best_score = sc
				best_cls = c
		if best_cls >= 0:
			var cx := floats[box_off]
			var cy := floats[box_off + stride_inner]
			var bw := floats[box_off + 2 * stride_inner]
			var bh := floats[box_off + 3 * stride_inner]
			if is_finite(cx) and is_finite(cy) and is_finite(bw) and is_finite(bh) and bw > 0.0 and bh > 0.0:
				max_coord = maxf(max_coord, maxf(maxf(absf(cx), absf(cy)), maxf(bw, bh)))
				raw_candidates.append({
					"class_id": best_cls,
					"confidence": best_score,
					"cx": cx,
					"cy": cy,
					"bw": bw,
					"bh": bh,
				})

	if raw_candidates.is_empty():
		return results

	var already_normalized := max_coord <= 1.5
	var inv_w := 1.0 if already_normalized else 1.0 / float(maxi(1, input_width))
	var inv_h := 1.0 if already_normalized else 1.0 / float(maxi(1, input_height))

	raw_candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["confidence"]) > float(b["confidence"])
	)
	if raw_candidates.size() > 64:
		raw_candidates.resize(64)

	var kept: Array[Dictionary] = []
	for cand in raw_candidates:
		var cls_id := int(cand["class_id"])
		var cx := clampf(float(cand["cx"]) * inv_w, 0.0, 1.0)
		var cy := clampf(float(cand["cy"]) * inv_h, 0.0, 1.0)
		var bw := clampf(float(cand["bw"]) * inv_w, 0.0, 1.0)
		var bh := clampf(float(cand["bh"]) * inv_h, 0.0, 1.0)

		var x0 := clampf(cx - bw * 0.5, 0.0, 1.0)
		var y0 := clampf(cy - bh * 0.5, 0.0, 1.0)
		var x1 := clampf(cx + bw * 0.5, 0.0, 1.0)
		var y1 := clampf(cy + bh * 0.5, 0.0, 1.0)
		var rect := Rect2(x0, y0, maxf(0.0, x1 - x0), maxf(0.0, y1 - y0))

		var suppressed := false
		for prev in kept:
			if int(prev["class_id"]) == cls_id and _rect_iou(rect, prev["box_norm"]) > iou_threshold:
				suppressed = true
				break
		if suppressed:
			continue

		var label: String = String(COCO_LABELS[cls_id]) if cls_id >= 0 and cls_id < COCO_LABELS.size() else ("class_%d" % cls_id)
		kept.append({
			"class_id": cls_id,
			"label": label,
			"confidence": clampf(float(cand["confidence"]), 0.0, 1.0),
			"box_norm": rect,
			"center_norm": Vector2(cx, cy),
		})
		if kept.size() >= maxi(1, max_detections):
			break

	return kept


static func _rect_iou(a: Rect2, b: Rect2) -> float:
	var ix0 := maxf(a.position.x, b.position.x)
	var iy0 := maxf(a.position.y, b.position.y)
	var ix1 := minf(a.end.x, b.end.x)
	var iy1 := minf(a.end.y, b.end.y)
	var iw := maxf(0.0, ix1 - ix0)
	var ih := maxf(0.0, iy1 - iy0)
	var inter := iw * ih
	if inter <= 0.0:
		return 0.0
	var union_area := a.get_area() + b.get_area() - inter
	return 0.0 if union_area <= 1e-6 else inter / union_area


## Dequantizes an int8/uint8 quantized tensor buffer into dequantized float32 values:
## `value = (q - zero_point) * scale`.
static func dequantize_tensor_to_floats(
	data: PackedByteArray,
	scale: float,
	zero_point: int,
	signed_int8: bool = true
) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	if data.is_empty():
		return out
	var count: int = data.size()
	out.resize(count)
	var safe_scale: float = scale if is_finite(scale) else 0.0
	for i in range(count):
		var raw: int = int(data[i])
		var q: int = raw - 256 if (signed_int8 and raw >= 128) else raw
		out[i] = float(q - zero_point) * safe_scale
	return out


## Extracts a normalized bbox, centroid and foreground area ratio from a
## float segmentation mask (e.g. sigmoid/probability mask layout `width * height`).
static func decode_mask_centroid_and_bbox(
	mask_floats: PackedFloat32Array,
	width: int,
	height: int,
	threshold: float = 0.5
) -> Dictionary:
	var invalid: Dictionary = {
		"valid": false,
		"bbox_norm": [],
		"centroid_norm": Vector2.ZERO,
		"area_ratio": 0.0,
	}
	if width <= 0 or height <= 0:
		return invalid
	var pixel_count: int = width * height
	if mask_floats.size() < pixel_count:
		return invalid

	var min_x: int = width
	var min_y: int = height
	var max_x: int = -1
	var max_y: int = -1
	var fg_count: int = 0
	var sum_x: float = 0.0
	var sum_y: float = 0.0

	for y in range(height):
		var row_off: int = y * width
		for x in range(width):
			var v: float = mask_floats[row_off + x]
			if not is_finite(v):
				continue
			if v >= threshold:
				fg_count += 1
				sum_x += float(x) + 0.5
				sum_y += float(y) + 0.5
				if x < min_x:
					min_x = x
				if x > max_x:
					max_x = x
				if y < min_y:
					min_y = y
				if y > max_y:
					max_y = y

	if fg_count <= 0:
		return invalid

	var inv_w: float = 1.0 / float(width)
	var inv_h: float = 1.0 / float(height)
	var x1: float = clampf(float(min_x) * inv_w, 0.0, 1.0)
	var y1: float = clampf(float(min_y) * inv_h, 0.0, 1.0)
	var x2: float = clampf(float(max_x + 1) * inv_w, 0.0, 1.0)
	var y2: float = clampf(float(max_y + 1) * inv_h, 0.0, 1.0)
	var centroid: Vector2 = Vector2(
		clampf((sum_x / float(fg_count)) * inv_w, 0.0, 1.0),
		clampf((sum_y / float(fg_count)) * inv_h, 0.0, 1.0)
	)
	var bbox_norm: Array[float] = [x1, y1, x2, y2]
	return {
		"valid": true,
		"bbox_norm": bbox_norm,
		"centroid_norm": centroid,
		"area_ratio": clampf(float(fg_count) / float(pixel_count), 0.0, 1.0),
	}


static func _get_turbo_lut() -> PackedByteArray:
	if not _turbo_lut.is_empty():
		return _turbo_lut
	_turbo_lut.resize(256 * 3)
	for i in range(256):
		var x := float(i) / 255.0
		var r := clampf(0.13572138 + x * (4.61539260 + x * (-42.66032258 + x * (132.13108234 + x * (-152.94239396 + x * 59.28637943)))), 0.0, 1.0)
		var g := clampf(0.09140261 + x * (2.19418839 + x * (4.84296658 + x * (-14.18503333 + x * (4.27729857 + x * 2.82956604)))), 0.0, 1.0)
		var b := clampf(0.10667330 + x * (12.64194608 + x * (-60.58204836 + x * (110.36276771 + x * (-89.90310912 + x * 27.34824973)))), 0.0, 1.0)
		var off := i * 3
		_turbo_lut[off] = clampi(int(round(r * 255.0)), 0, 255)
		_turbo_lut[off + 1] = clampi(int(round(g * 255.0)), 0, 255)
		_turbo_lut[off + 2] = clampi(int(round(b * 255.0)), 0, 255)
	return _turbo_lut
