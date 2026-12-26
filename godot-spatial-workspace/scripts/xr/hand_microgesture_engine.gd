class_name XRHandMicrogestureEngine
extends RefCounted
## Portable low-fatigue thumb-to-index-side microgesture engine.
##
## Works on the standard 26-joint OpenXR hand skeleton (no vendor
## XR_META_hand_tracking_microgestures extension required):
##   - Thumb tap / double tap against the radial side of the index finger
##   - Four-direction thumb swipes along the index side
##   - Continuous CHI 2026 Drag_Rate style scroll_rate while sliding in contact
##   - Optional lightweight linear / MLP weight table over 8 normalized features
##
## Feature vector (all normalized by palm_span):
##   0: thumb-tip -> index proximal distance
##   1: thumb-tip -> index intermediate distance
##   2: thumb-tip -> index distal distance
##   3: lateral slide coordinate along index proximal->distal axis
##   4: orthogonal tap gap from thumb tip to index axis
##   5: thumb curl (0..1)
##   6: index curl (0..1)
##   7: thumb velocity/projection along index axis

const JOINT_COUNT := 26
const FEATURE_COUNT := 8
const DEFAULT_PALM_SPAN := 0.088

const CONTACT_ENTER_M := 0.012
const CONTACT_EXIT_M := 0.022
const TAP_MIN_SEC := 0.012
const TAP_MAX_SEC := 0.22
const TAP_MAX_TRAVEL_M := 0.025
const DOUBLE_TAP_WINDOW_SEC := 0.32
const DOUBLE_TAP_MIN_GAP_SEC := 0.04
const SWIPE_DIST_M := 0.016
const SWIPE_MAX_SEC := 0.40
const SWIPE_MIN_SPEED_MPS := 0.07
const TAP_COOLDOWN_SEC := 0.14
const DOUBLE_TAP_COOLDOWN_SEC := 0.24
const SWIPE_COOLDOWN_SEC := 0.18
const ML_CONFIDENCE_MIN := 0.55
const ML_COOLDOWN_SEC := 0.18
const VELOCITY_TAU_SEC := 0.05
const SCROLL_TAU_SEC := 0.06
const HISTORY_SIZE := 5

const _VALID_EVENTS: Array[String] = [
	"",
	"thumb_tap",
	"thumb_double_tap",
	"thumb_swipe_left",
	"thumb_swipe_right",
	"thumb_swipe_up",
	"thumb_swipe_down",
]

# --- Per-hand temporal gesture state ---
var _time: Array[float] = [0.0, 0.0]
var _prev_thumb: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _has_prev_thumb: Array[bool] = [false, false]
var _thumb_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _contact: Array[bool] = [false, false]
var _contact_time: Array[float] = [0.0, 0.0]
var _contact_start_thumb: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _contact_travel_max: Array[float] = [0.0, 0.0]
var _swipe_fired: Array[bool] = [false, false]
var _scroll_rate: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _cooldown: Array[float] = [0.0, 0.0]
var _last_tap_time: Array[float] = [-10.0, -10.0]
var _feature_history: Array = [[], []]
var _ml_prev_label: Array[String] = ["", ""]

# --- Optional lightweight neural / linear classifier ---
var _ml_loaded: bool = false
var _ml_layers: Array = []
var _ml_labels: PackedStringArray = PackedStringArray()
var _ml_mean: PackedFloat32Array = PackedFloat32Array()
var _ml_std: PackedFloat32Array = PackedFloat32Array()


func _default_labels_for_outputs(out_dim: int) -> PackedStringArray:
	var labels: PackedStringArray = PackedStringArray()
	if out_dim == 7:
		for e in _VALID_EVENTS:
			labels.append(e)
	elif out_dim == 6:
		for i in range(1, _VALID_EVENTS.size()):
			labels.append(_VALID_EVENTS[i])
	else:
		for i in range(out_dim):
			labels.append("class_%d" % i)
	return labels


static func _zeros_features() -> PackedFloat32Array:
	var zeros: PackedFloat32Array = PackedFloat32Array()
	zeros.resize(FEATURE_COUNT)
	return zeros


static func _parse_float_vector(vec_var: Variant, expected_len: int = -1) -> PackedFloat32Array:
	var out: PackedFloat32Array = PackedFloat32Array()
	if vec_var is PackedFloat32Array:
		var pf: PackedFloat32Array = vec_var
		out = pf.duplicate()
	elif vec_var is Array:
		var arr: Array = vec_var
		for v in arr:
			if not (v is int or v is float):
				return PackedFloat32Array()
			var fv: float = float(v)
			if not is_finite(fv):
				return PackedFloat32Array()
			out.append(fv)
	else:
		return PackedFloat32Array()
	if expected_len >= 0 and out.size() != expected_len:
		return PackedFloat32Array()
	return out


func load_classifier_weights(weights: Dictionary) -> bool:
	_clear_ml()
	if weights.is_empty():
		return false

	var mean_vec: PackedFloat32Array = _parse_float_vector(weights.get("mean", weights.get("input_mean", null)), FEATURE_COUNT)
	var std_vec: PackedFloat32Array = _parse_float_vector(weights.get("std", weights.get("input_std", null)), FEATURE_COUNT)
	if mean_vec.is_empty():
		if weights.has("mean") or weights.has("input_mean"):
			return false
		mean_vec = _zeros_features()
	if std_vec.is_empty():
		if weights.has("std") or weights.has("input_std"):
			return false
		std_vec = PackedFloat32Array()
		std_vec.resize(FEATURE_COUNT)
		for i in range(FEATURE_COUNT):
			std_vec[i] = 1.0

	var raw_layers: Array = []
	var layers_var: Variant = weights.get("layers", null)
	if layers_var is Array:
		var l_arr: Array = layers_var
		if l_arr.is_empty():
			return false
		raw_layers = l_arr
	elif weights.has("weights"):
		var single_layer: Dictionary = {
			"weights": weights.get("weights", []),
			"bias": weights.get("bias", []),
			"activation": weights.get("activation", "linear"),
		}
		raw_layers.append(single_layer)
	else:
		return false

	var parsed_layers: Array = []
	var prev_out_dim: int = FEATURE_COUNT
	var first_layer: bool = true
	for layer_var in raw_layers:
		if not (layer_var is Dictionary):
			_clear_ml()
			return false
		var layer_dict: Dictionary = layer_var
		var w_var: Variant = layer_dict.get("weights", null)
		if not (w_var is Array) and not (w_var is PackedFloat32Array):
			_clear_ml()
			return false
		var w_arr: Array = []
		if w_var is Array:
			var tmp: Array = w_var
			w_arr = tmp
		elif w_var is PackedFloat32Array:
			var pf_flat: PackedFloat32Array = w_var
			w_arr.append(pf_flat)
		if w_arr.is_empty():
			_clear_ml()
			return false

		var rows: Array = []
		var first_elem: Variant = w_arr[0]
		if first_elem is Array or first_elem is PackedFloat32Array:
			for row_var in w_arr:
				var row: PackedFloat32Array = _parse_float_vector(row_var)
				if row.is_empty():
					_clear_ml()
					return false
				rows.append(row)
		else:
			# Flat vector: treat as a single output row.
			var flat_row: PackedFloat32Array = _parse_float_vector(w_arr)
			if flat_row.is_empty():
				_clear_ml()
				return false
			rows.append(flat_row)

		var in_dim: int = 0
		var first_row: PackedFloat32Array = rows[0]
		in_dim = first_row.size()
		if in_dim <= 0:
			_clear_ml()
			return false
		if first_layer:
			if in_dim != FEATURE_COUNT:
				_clear_ml()
				return false
		elif in_dim != prev_out_dim:
			_clear_ml()
			return false

		var out_dim: int = rows.size()
		for row_var in rows:
			var row_check: PackedFloat32Array = row_var
			if row_check.size() != in_dim:
				_clear_ml()
				return false

		var bias_vec: PackedFloat32Array = PackedFloat32Array()
		if layer_dict.has("bias"):
			bias_vec = _parse_float_vector(layer_dict.get("bias", null), out_dim)
			if bias_vec.is_empty():
				_clear_ml()
				return false
		else:
			bias_vec.resize(out_dim)
			for bi in range(out_dim):
				bias_vec[bi] = 0.0

		var activation: String = String(layer_dict.get("activation", "linear")).strip_edges().to_lower()
		if activation == "none":
			activation = "linear"
		if not (activation in ["linear", "relu", "tanh", "sigmoid", "softmax"]):
			_clear_ml()
			return false

		parsed_layers.append({
			"weights": rows,
			"bias": bias_vec,
			"activation": activation,
		})
		prev_out_dim = out_dim
		first_layer = false

	if parsed_layers.is_empty():
		_clear_ml()
		return false

	var labels: PackedStringArray = PackedStringArray()
	if weights.has("labels"):
		var labels_var: Variant = weights.get("labels", null)
		if labels_var is PackedStringArray:
			var pl: PackedStringArray = labels_var
			labels = pl.duplicate()
		elif labels_var is Array:
			var l_arr2: Array = labels_var
			for lv in l_arr2:
				labels.append(String(lv))
		else:
			_clear_ml()
			return false
	if labels.is_empty():
		labels = _default_labels_for_outputs(prev_out_dim)
	if prev_out_dim > 1 and labels.size() < prev_out_dim:
		for i in range(labels.size(), prev_out_dim):
			labels.append("class_%d" % i)

	_ml_layers = parsed_layers
	_ml_labels = labels
	_ml_mean = mean_vec
	_ml_std = std_vec
	_ml_loaded = true
	return true


func _clear_ml() -> void:
	_ml_layers.clear()
	_ml_labels = PackedStringArray()
	_ml_mean = PackedFloat32Array()
	_ml_std = PackedFloat32Array()
	_ml_loaded = false


func has_ml_weights() -> bool:
	return _ml_loaded and not _ml_layers.is_empty()


static func _activate_layer(values: PackedFloat32Array, activation: String) -> PackedFloat32Array:
	var out: PackedFloat32Array = values.duplicate()
	if activation == "relu":
		for i in range(out.size()):
			out[i] = maxf(out[i], 0.0)
	elif activation == "tanh":
		for i in range(out.size()):
			out[i] = tanh(out[i])
	elif activation == "sigmoid":
		for i in range(out.size()):
			out[i] = 1.0 / (1.0 + exp(-clampf(out[i], -30.0, 30.0)))
	elif activation == "softmax":
		if out.size() > 0:
			var max_v: float = out[0]
			for i in range(1, out.size()):
				if out[i] > max_v:
					max_v = out[i]
			var sum_v: float = 0.0
			for i in range(out.size()):
				out[i] = exp(clampf(out[i] - max_v, -30.0, 0.0))
				sum_v += out[i]
			if sum_v > 1e-8:
				for i in range(out.size()):
					out[i] = out[i] / sum_v
	return out


func classify_features(features: PackedFloat32Array) -> Dictionary:
	var empty_scores: PackedFloat32Array = PackedFloat32Array()
	if not has_ml_weights() or features.size() != FEATURE_COUNT:
		return {"label": "", "confidence": 0.0, "scores": empty_scores}

	var x: PackedFloat32Array = PackedFloat32Array()
	x.resize(FEATURE_COUNT)
	for i in range(FEATURE_COUNT):
		var std_v: float = _ml_std[i]
		if std_v < 1e-4:
			std_v = 1.0
		x[i] = (features[i] - _ml_mean[i]) / std_v

	var has_softmax_final: bool = false
	for li in range(_ml_layers.size()):
		var layer: Dictionary = _ml_layers[li]
		var rows: Array = layer.get("weights", [])
		var bias_vec: PackedFloat32Array = layer.get("bias", PackedFloat32Array())
		var out_dim: int = rows.size()
		var y: PackedFloat32Array = PackedFloat32Array()
		y.resize(out_dim)
		for r in range(out_dim):
			var row: PackedFloat32Array = rows[r]
			var acc: float = bias_vec[r]
			for c in range(row.size()):
				acc += row[c] * x[c]
			y[r] = acc
		var activation: String = String(layer.get("activation", "linear"))
		if li == _ml_layers.size() - 1 and activation == "softmax":
			has_softmax_final = true
		x = _activate_layer(y, activation)

	var scores: PackedFloat32Array = x.duplicate()
	var label: String = ""
	var confidence: float = 0.0

	if scores.size() == 1:
		var raw_score: float = scores[0]
		var prob: float = raw_score
		if not has_softmax_final:
			prob = 1.0 / (1.0 + exp(-clampf(raw_score, -30.0, 30.0)))
		if _ml_labels.size() >= 2:
			if prob >= 0.5:
				label = _ml_labels[1]
				confidence = prob
			else:
				label = _ml_labels[0]
				confidence = 1.0 - prob
		elif _ml_labels.size() == 1:
			label = _ml_labels[0] if prob >= 0.5 else ""
			confidence = prob if prob >= 0.5 else 1.0 - prob
		scores[0] = prob
	elif scores.size() > 1:
		var probs: PackedFloat32Array = scores
		if not has_softmax_final:
			probs = _activate_layer(scores, "softmax")
		var best_idx: int = 0
		var best_val: float = probs[0]
		for i in range(1, probs.size()):
			if probs[i] > best_val:
				best_val = probs[i]
				best_idx = i
		confidence = best_val
		if best_idx < _ml_labels.size():
			label = _ml_labels[best_idx]
		scores = probs

	return {"label": label, "confidence": confidence, "scores": scores}


static func _finger_curl(joints: Array[Vector3], meta: int, prox: int, inter: int, distal: int, tip: int) -> float:
	return XRHandGeometry.compute_finger_curl_chain(joints, meta, prox, inter, distal, tip)


static func _thumb_curl(joints: Array[Vector3]) -> float:
	return XRHandGeometry.compute_thumb_curl(joints)


static func _compute_geometry(joints: Array[Vector3], palm_span: float) -> Dictionary:
	return XRHandGeometry.compute_feature_geometry(joints, palm_span)


static func extract_features(joints: Array[Vector3], palm_span: float = 0.088) -> PackedFloat32Array:
	var geo: Dictionary = _compute_geometry(joints, palm_span)
	if not bool(geo.get("valid", false)):
		return _zeros_features()
	var f_var: Variant = geo.get("features", null)
	if f_var is PackedFloat32Array:
		var feats: PackedFloat32Array = f_var
		if feats.size() == FEATURE_COUNT:
			return feats
	return _zeros_features()


func reset_hand(hand: int) -> void:
	if hand < 0 or hand > 1:
		return
	_time[hand] = 0.0
	_prev_thumb[hand] = Vector3.ZERO
	_has_prev_thumb[hand] = false
	_thumb_vel[hand] = Vector3.ZERO
	_contact[hand] = false
	_contact_time[hand] = 0.0
	_contact_start_thumb[hand] = Vector3.ZERO
	_contact_travel_max[hand] = 0.0
	_swipe_fired[hand] = false
	_scroll_rate[hand] = Vector2.ZERO
	_cooldown[hand] = 0.0
	_last_tap_time[hand] = -10.0
	_feature_history[hand] = []
	_ml_prev_label[hand] = ""


func _neutral_result() -> Dictionary:
	return {
		"event": "",
		"scroll_rate": Vector2.ZERO,
		"contact_active": false,
		"features": _zeros_features(),
		"tracking_valid": false,
	}


static func _is_valid_event(label: String) -> bool:
	return _VALID_EVENTS.has(label)


func _average_features(hand: int) -> PackedFloat32Array:
	var avg: PackedFloat32Array = _zeros_features()
	var hist_var: Variant = _feature_history[hand]
	if not (hist_var is Array):
		return avg
	var hist: Array = hist_var
	if hist.is_empty():
		return avg
	var count: int = 0
	for f_var in hist:
		if not (f_var is PackedFloat32Array):
			continue
		var f: PackedFloat32Array = f_var
		if f.size() != FEATURE_COUNT:
			continue
		for i in range(FEATURE_COUNT):
			avg[i] += f[i]
		count += 1
	if count > 0:
		for i in range(FEATURE_COUNT):
			avg[i] = avg[i] / float(count)
	return avg


func update_hand(hand: int, joints: Array[Vector3], dt: float, tracking_valid: bool = true, palm_span: float = 0.088) -> Dictionary:
	if hand < 0 or hand > 1:
		return _neutral_result()
	if not tracking_valid:
		reset_hand(hand)
		return _neutral_result()

	var geo: Dictionary = _compute_geometry(joints, palm_span)
	if not bool(geo.get("valid", false)):
		reset_hand(hand)
		return _neutral_result()

	var safe_dt: float = clampf(dt, 0.0001, 0.10)
	_time[hand] += safe_dt
	if _cooldown[hand] > 0.0:
		_cooldown[hand] = maxf(0.0, _cooldown[hand] - safe_dt)

	var features: PackedFloat32Array = _zeros_features()
	var f_var: Variant = geo.get("features", null)
	if f_var is PackedFloat32Array:
		features = f_var
	var thumb: Vector3 = geo.get("thumb_tip", Vector3.ZERO)
	var axis: Vector3 = geo.get("index_axis", Vector3(0.0, 0.0, -1.0))
	var lateral_dir: Vector3 = geo.get("lateral_dir", Vector3.RIGHT)
	var span: float = maxf(float(geo.get("span", DEFAULT_PALM_SPAN)), 0.01)
	var along_norm: float = float(geo.get("along_norm", 0.0))
	var ortho_gap: float = float(geo.get("ortho_gap_m", 1.0))
	var lateral_m: float = float(geo.get("lateral_m", 0.0))
	var hand_sign: float = 1.0 if hand == 1 else -1.0

	# Smooth thumb-tip velocity and project it into the index frame.
	if _has_prev_thumb[hand]:
		var inst_vel: Vector3 = (thumb - _prev_thumb[hand]) / safe_dt
		var vel_alpha: float = 1.0 - exp(-safe_dt / VELOCITY_TAU_SEC)
		_thumb_vel[hand] = _thumb_vel[hand].lerp(inst_vel, vel_alpha)
	else:
		_thumb_vel[hand] = Vector3.ZERO
		_has_prev_thumb[hand] = true
	_prev_thumb[hand] = thumb
	var vel_along: float = _thumb_vel[hand].dot(axis)
	var vel_lat: float = _thumb_vel[hand].dot(lateral_dir) * hand_sign
	if features.size() == FEATURE_COUNT:
		features[7] = clampf(vel_along / span, -5.0, 5.0)

	# Short temporal feature window (used by classifier smoothing).
	var copy_feat: PackedFloat32Array = features.duplicate()
	var hist: Array = _feature_history[hand]
	hist.append(copy_feat)
	while hist.size() > HISTORY_SIZE:
		hist.pop_front()
	_feature_history[hand] = hist

	var event: String = ""
	var in_along_range: bool = along_norm >= -0.5 and along_norm <= 1.8

	# Contact state with hysteresis on orthogonal gap.
	if not _contact[hand]:
		if ortho_gap <= CONTACT_ENTER_M and in_along_range:
			_contact[hand] = true
			_contact_time[hand] = 0.0
			_contact_start_thumb[hand] = thumb
			_contact_travel_max[hand] = 0.0
			_swipe_fired[hand] = false
	else:
		_contact_time[hand] += safe_dt
		var travel: float = thumb.distance_to(_contact_start_thumb[hand])
		if travel > _contact_travel_max[hand]:
			_contact_travel_max[hand] = travel
		if ortho_gap > CONTACT_EXIT_M or not in_along_range:
			# Contact release: classify tap / double-tap.
			var was_swipe: bool = _swipe_fired[hand]
			var dur: float = _contact_time[hand]
			var max_travel: float = _contact_travel_max[hand]
			_contact[hand] = false
			_swipe_fired[hand] = false
			if not was_swipe and _cooldown[hand] <= 0.0 and dur >= TAP_MIN_SEC and dur <= TAP_MAX_SEC and max_travel <= TAP_MAX_TRAVEL_M:
				var gap_since_tap: float = _time[hand] - _last_tap_time[hand]
				if gap_since_tap >= DOUBLE_TAP_MIN_GAP_SEC and gap_since_tap <= DOUBLE_TAP_WINDOW_SEC:
					event = "thumb_double_tap"
					_last_tap_time[hand] = -10.0
					_cooldown[hand] = DOUBLE_TAP_COOLDOWN_SEC
				else:
					event = "thumb_tap"
					_last_tap_time[hand] = _time[hand]
					_cooldown[hand] = TAP_COOLDOWN_SEC

	# Swipe detection while in contact: dominant local displacement.
	if _contact[hand] and not _swipe_fired[hand] and _cooldown[hand] <= 0.0:
		var delta_along: float = (thumb - _contact_start_thumb[hand]).dot(axis)
		var delta_lat: float = (thumb - _contact_start_thumb[hand]).dot(lateral_dir) * hand_sign
		var abs_along: float = absf(delta_along)
		var abs_lat: float = absf(delta_lat)
		var max_disp: float = maxf(abs_along, abs_lat)
		var speed: float = _thumb_vel[hand].length()
		if max_disp >= SWIPE_DIST_M and _contact_time[hand] <= SWIPE_MAX_SEC and speed >= SWIPE_MIN_SPEED_MPS:
			if abs_along >= abs_lat:
				event = "thumb_swipe_up" if delta_along > 0.0 else "thumb_swipe_down"
			else:
				event = "thumb_swipe_right" if delta_lat > 0.0 else "thumb_swipe_left"
			_swipe_fired[hand] = true
			_cooldown[hand] = SWIPE_COOLDOWN_SEC

	# Continuous CHI 2026 Drag_Rate style scroll rate while sliding in contact.
	var target_rate: Vector2 = Vector2(vel_lat / span, vel_along / span)
	if _contact[hand]:
		if target_rate.length() < 0.03:
			target_rate = Vector2.ZERO
		var rate_alpha: float = 1.0 - exp(-safe_dt / SCROLL_TAU_SEC)
		_scroll_rate[hand] = _scroll_rate[hand].lerp(target_rate, rate_alpha)
	else:
		var decay_alpha: float = 1.0 - exp(-safe_dt / 0.08)
		_scroll_rate[hand] = _scroll_rate[hand].lerp(Vector2.ZERO, decay_alpha)
		if _scroll_rate[hand].length() < 0.002:
			_scroll_rate[hand] = Vector2.ZERO

	# Optional lightweight ML classifier edge-triggered on smoothed features.
	if event.is_empty() and has_ml_weights():
		var avg_feat: PackedFloat32Array = _average_features(hand)
		var pred: Dictionary = classify_features(avg_feat)
		var pred_label: String = String(pred.get("label", ""))
		var pred_conf: float = float(pred.get("confidence", 0.0))
		var accepted_label: String = pred_label if (pred_conf >= ML_CONFIDENCE_MIN and _is_valid_event(pred_label)) else ""
		if not accepted_label.is_empty() and accepted_label != _ml_prev_label[hand] and _cooldown[hand] <= 0.0:
			event = accepted_label
			_cooldown[hand] = ML_COOLDOWN_SEC
		_ml_prev_label[hand] = accepted_label

	return {
		"event": event,
		"scroll_rate": _scroll_rate[hand],
		"contact_active": _contact[hand],
		"features": features,
		"tracking_valid": true,
	}
