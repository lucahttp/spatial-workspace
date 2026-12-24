class_name XRHandAimStabilizer
extends RefCounted
## Stabilizes hand-aim rays for indirect XR pointing.
##
## Features:
##   - Per-hand One-Euro filtering of origin and aim direction with angular
##     velocity estimation and stillness parking.
##   - Progressive damping as the pinch approaches contact, plus an optional
##     pinch-onset direction latch that removes the Heisenberg pinch-dip jump.
##   - Hysteretic cone target selection with dwell confirmation and priority
##     tie-breaking for candidates at similar ray distance.
##   - T2IRay / MAGIC-style head-coarse + hand-fine indirect ray for
##     eye-tracking-free headsets (e.g. PICO 4 Ultra).

const FC_MIN_HZ := 1.5
const BETA_OMEGA := 0.10
const STILL_DEG_PER_SEC := 0.15
const PRE_PINCH_GAP_M := 0.062
const RELEASE_BLEND_SEC := 0.10
const CONE_ENTER_DEG := 10.0
const CONE_EXIT_DEG := 20.0
const DWELL_SEC := 0.08
const EQUAL_DIST_WINDOW_M := 0.01
const MAX_HEAD_OFFSET_DEG := 30.0

const OneEuroFilterScript := preload("res://scripts/xr/one_euro_filter.gd")

## Internal floor used to map pinch gap to a 0..1 pre-pinch ramp.
const _PRE_PINCH_FLOOR_M := 0.022
## Angular speed (deg/s) above which stillness parking releases.
const _STILL_RELEASE_DEG_PER_SEC := 0.50
## Smoothing time constant for angular velocity estimation.
const _OMEGA_TAU_SEC := 0.12

var _pinch_latch_enabled: bool = true

# --- Per-hand aim stabilization state ---
var _origin_filters: Array[OneEuroFilter3D] = []
var _dir_filters: Array[OneEuroFilter3D] = []
var _initialized: Array[bool] = [false, false]
var _has_output: Array[bool] = [false, false]
var _live_dir: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -1.0)]
var _prev_live_dir: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -1.0)]
var _prev_raw_dir: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -1.0)]
var _prev_output_dir: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -1.0)]
var _omega_deg: Array[float] = [0.0, 0.0]
var _parked: Array[bool] = [false, false]
var _parked_dir: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -1.0)]
var _pre_pinch_damp: Array[float] = [0.0, 0.0]

var _was_pinching: Array[bool] = [false, false]
var _latch_active: Array[bool] = [false, false]
var _latched: Array[bool] = [false, false]
var _latch_dir: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -1.0)]
var _latch_origin: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _latch_broken: Array[bool] = [false, false]
var _has_early_pre_latch: Array[bool] = [false, false]
var _early_pre_latch_dir: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -1.0)]
var _release_active: Array[bool] = [false, false]
var _release_elapsed: Array[float] = [0.0, 0.0]
var _release_from_dir: Array[Vector3] = [Vector3(0.0, 0.0, -1.0), Vector3(0.0, 0.0, -1.0)]

# --- Per-hand target selection state ---
var _selected_ids: Array = [null, null]
var _pending_ids: Array = [null, null]
var _pending_timer: Array[float] = [0.0, 0.0]
var _last_angle_deg: Array[float] = [180.0, 180.0]
var _last_locked: Array[bool] = [false, false]

# --- Per-hand head+hand ray state ---
var _ray_hand_filters: Array[OneEuroFilter3D] = []
var _ray_has_dir: Array[bool] = [false, false]


func _init() -> void:
	for i in range(2):
		var origin_f: OneEuroFilter3D = OneEuroFilterScript.new()
		origin_f.min_cutoff = FC_MIN_HZ
		origin_f.beta = BETA_OMEGA
		origin_f.d_cutoff = 1.0
		_origin_filters.append(origin_f)

		var dir_f: OneEuroFilter3D = OneEuroFilterScript.new()
		dir_f.min_cutoff = FC_MIN_HZ
		dir_f.beta = BETA_OMEGA * 2.0
		dir_f.d_cutoff = 1.0
		_dir_filters.append(dir_f)

		var ray_f: OneEuroFilter3D = OneEuroFilterScript.new()
		ray_f.min_cutoff = FC_MIN_HZ
		ray_f.beta = BETA_OMEGA * 2.0
		ray_f.d_cutoff = 1.0
		_ray_hand_filters.append(ray_f)


func set_enabled(pinch_latch: bool) -> void:
	_pinch_latch_enabled = pinch_latch
	if not _pinch_latch_enabled:
		for i in range(2):
			_latch_active[i] = false
			_latched[i] = false
			_release_active[i] = false
			_release_elapsed[i] = 0.0


func is_pinch_latch_enabled() -> bool:
	return _pinch_latch_enabled


func reset_hand(hand: int) -> void:
	if hand < 0 or hand > 1:
		return
	_origin_filters[hand].reset()
	_dir_filters[hand].reset()
	_initialized[hand] = false
	_has_output[hand] = false
	_live_dir[hand] = Vector3(0.0, 0.0, -1.0)
	_prev_live_dir[hand] = Vector3(0.0, 0.0, -1.0)
	_prev_raw_dir[hand] = Vector3(0.0, 0.0, -1.0)
	_prev_output_dir[hand] = Vector3(0.0, 0.0, -1.0)
	_omega_deg[hand] = 0.0
	_parked[hand] = false
	_parked_dir[hand] = Vector3(0.0, 0.0, -1.0)
	_pre_pinch_damp[hand] = 0.0
	_was_pinching[hand] = false
	_latch_active[hand] = false
	_latched[hand] = false
	_latch_dir[hand] = Vector3(0.0, 0.0, -1.0)
	_latch_origin[hand] = Vector3.ZERO
	_latch_broken[hand] = false
	_has_early_pre_latch[hand] = false
	_early_pre_latch_dir[hand] = Vector3(0.0, 0.0, -1.0)
	_release_active[hand] = false
	_release_elapsed[hand] = 0.0
	_release_from_dir[hand] = Vector3(0.0, 0.0, -1.0)
	_selected_ids[hand] = null
	_pending_ids[hand] = null
	_pending_timer[hand] = 0.0
	_last_angle_deg[hand] = 180.0
	_last_locked[hand] = false
	_ray_hand_filters[hand].reset()
	_ray_has_dir[hand] = false


func lock_pre_pinch_direction(hand: int, active: bool) -> void:
	if hand < 0 or hand > 1:
		return
	if active and _has_output[hand]:
		_early_pre_latch_dir[hand] = _prev_output_dir[hand]
		_has_early_pre_latch[hand] = true
	else:
		_has_early_pre_latch[hand] = false


func get_angular_speed_deg(hand: int) -> float:
	if hand < 0 or hand > 1:
		return 0.0
	return _omega_deg[hand]


static func _safe_direction(dir_in: Vector3, fallback: Vector3) -> Vector3:
	var fallback_dir: Vector3 = fallback
	if fallback_dir.length_squared() < 1e-8 or not fallback_dir.is_finite():
		fallback_dir = Vector3(0.0, 0.0, -1.0)
	if not dir_in.is_finite() or dir_in.length_squared() < 1e-8:
		return fallback_dir.normalized()
	return dir_in.normalized()


func stabilize_aim(hand: int, raw_origin: Vector3, raw_dir: Vector3, is_pinching: bool, pinch_gap_m: float, dt: float, grip_locked: bool = false) -> Dictionary:
	var safe_dt: float = maxf(dt, 0.0001)
	if hand < 0 or hand > 1:
		var fallback: Vector3 = _safe_direction(raw_dir, Vector3(0.0, 0.0, -1.0))
		var safe_origin_fallback: Vector3 = raw_origin if raw_origin.is_finite() else Vector3.ZERO
		return {
			"origin": safe_origin_fallback,
			"direction": fallback,
			"latched": false,
			"pre_pinch_damp": 0.0,
		}

	var filter_fallback: Vector3 = _live_dir[hand] if _initialized[hand] else Vector3(0.0, 0.0, -1.0)
	var dir_in: Vector3 = _safe_direction(raw_dir, filter_fallback)
	var origin_in: Vector3 = raw_origin if raw_origin.is_finite() else Vector3.ZERO
	var gap: float = maxf(pinch_gap_m, 0.0)

	# Progressive pre-pinch damping ramps from PRE_PINCH_GAP_M to press floor.
	var damp: float = 0.0
	if gap < PRE_PINCH_GAP_M:
		var gap_span: float = maxf(PRE_PINCH_GAP_M - _PRE_PINCH_FLOOR_M, 0.001)
		damp = clampf((PRE_PINCH_GAP_M - gap) / gap_span, 0.0, 1.0)
	_pre_pinch_damp[hand] = damp

	# Origin + direction One-Euro filtering. Damp cutoff near pinch and on grip.
	var dir_cutoff_scale: float = lerpf(1.0, 0.14, damp)
	var origin_cutoff_scale: float = lerpf(1.0, 0.35, damp)
	if grip_locked:
		dir_cutoff_scale = minf(dir_cutoff_scale, 0.12)
		origin_cutoff_scale = minf(origin_cutoff_scale, 0.30)

	var filtered_origin: Vector3 = _origin_filters[hand].filter(origin_in, safe_dt, origin_cutoff_scale)
	var was_initialized: bool = _initialized[hand]
	if not was_initialized:
		_initialized[hand] = true
		_prev_raw_dir[hand] = dir_in
		_omega_deg[hand] = _STILL_RELEASE_DEG_PER_SEC + 1.0
	else:
		# Angular velocity from raw direction deltas, smoothed in deg/s.
		var raw_angle_deg: float = rad_to_deg(_prev_raw_dir[hand].angle_to(dir_in))
		var raw_speed_deg: float = raw_angle_deg / safe_dt
		var omega_alpha: float = 1.0 - exp(-safe_dt / _OMEGA_TAU_SEC)
		_omega_deg[hand] = lerpf(_omega_deg[hand], raw_speed_deg, omega_alpha)
		_prev_raw_dir[hand] = dir_in

	var filtered_dir: Vector3 = _safe_direction(_dir_filters[hand].filter(dir_in, safe_dt, dir_cutoff_scale), dir_in)

	# Stillness parking with hysteresis: never park on frame 1; below
	# STILL_DEG_PER_SEC park the aim direction; release once speed clearly rises.
	if was_initialized and _omega_deg[hand] < STILL_DEG_PER_SEC:
		if not _parked[hand]:
			_parked[hand] = true
			_parked_dir[hand] = filtered_dir
	elif _omega_deg[hand] > _STILL_RELEASE_DEG_PER_SEC:
		_parked[hand] = false

	var base_dir: Vector3 = filtered_dir
	if _parked[hand] and not grip_locked:
		base_dir = _parked_dir[hand]
	_live_dir[hand] = filtered_dir
	_prev_live_dir[hand] = filtered_dir

	# Grip lock applies extra output damping without permanently latching.
	if grip_locked and not _latch_active[hand] and not _release_active[hand]:
		var grip_alpha: float = 1.0 - exp(-safe_dt / 0.09)
		base_dir = _safe_direction(_prev_output_dir[hand].slerp(base_dir, grip_alpha), base_dir)

	# Pinch-onset latch: capture the aim direction as the pinch starts and
	# hold it while pinching. Escape automatically if the hand physically moves
	# >= 1.6 cm so pinch-drag never locks windows in place.
	var out_dir: Vector3 = base_dir
	var latched_out: bool = false
	if _pinch_latch_enabled and is_pinching:
		if not _latch_active[hand] and not _latch_broken[hand]:
			_latch_active[hand] = true
			if _has_early_pre_latch[hand]:
				_latch_dir[hand] = _early_pre_latch_dir[hand]
				_has_early_pre_latch[hand] = false
			else:
				_latch_dir[hand] = _prev_output_dir[hand] if _has_output[hand] else base_dir
			_latch_origin[hand] = origin_in
			_release_active[hand] = false
			_release_elapsed[hand] = 0.0
		if _latch_active[hand] and origin_in.distance_to(_latch_origin[hand]) >= 0.06:
			_latch_active[hand] = false
			_latched[hand] = false
			_latch_broken[hand] = true
			_release_active[hand] = true
			_release_elapsed[hand] = 0.0
			_release_from_dir[hand] = _latch_dir[hand]
		if _latch_active[hand]:
			_latched[hand] = true
			out_dir = _latch_dir[hand]
			latched_out = true
		elif _release_active[hand]:
			_release_elapsed[hand] += safe_dt
			var release_t_d: float = clampf(_release_elapsed[hand] / maxf(RELEASE_BLEND_SEC, 0.0001), 0.0, 1.0)
			var smooth_t_d: float = smoothstep(0.0, 1.0, release_t_d)
			out_dir = _safe_direction(_release_from_dir[hand].slerp(base_dir, smooth_t_d), base_dir)
			if release_t_d >= 1.0:
				_release_active[hand] = false
				_release_elapsed[hand] = 0.0
			_latched[hand] = false
		else:
			out_dir = base_dir
			_latched[hand] = false
	else:
		_latch_broken[hand] = false
		if _latch_active[hand]:
			# Released: start the blend back to live aim.
			_latch_active[hand] = false
			_latched[hand] = false
			_release_active[hand] = true
			_release_elapsed[hand] = 0.0
			_release_from_dir[hand] = _latch_dir[hand]
		if _release_active[hand]:
			_release_elapsed[hand] += safe_dt
			var release_t: float = clampf(_release_elapsed[hand] / maxf(RELEASE_BLEND_SEC, 0.0001), 0.0, 1.0)
			var smooth_t: float = smoothstep(0.0, 1.0, release_t)
			out_dir = _safe_direction(_release_from_dir[hand].slerp(base_dir, smooth_t), base_dir)
			if release_t >= 1.0:
				_release_active[hand] = false
				_release_elapsed[hand] = 0.0
		else:
			out_dir = base_dir
		_latched[hand] = false
		latched_out = false
		if damp > 0.55 and _omega_deg[hand] < 18.0 and _has_output[hand]:
			if not _has_early_pre_latch[hand]:
				_early_pre_latch_dir[hand] = _prev_output_dir[hand]
				_has_early_pre_latch[hand] = true
		elif damp < 0.20:
			_has_early_pre_latch[hand] = false

	out_dir = _safe_direction(out_dir, base_dir)
	_prev_output_dir[hand] = out_dir
	_has_output[hand] = true
	_was_pinching[hand] = is_pinching

	return {
		"origin": filtered_origin,
		"direction": out_dir,
		"latched": latched_out,
		"pre_pinch_damp": damp,
	}


static func _candidate_better(a: Dictionary, b: Dictionary) -> bool:
	var miss_a: float = float(a.get("miss_m", 0.0))
	var miss_b: float = float(b.get("miss_m", 0.0))
	var pri_a: float = float(a.get("priority", 0.0))
	var pri_b: float = float(b.get("priority", 0.0))
	var dist_a: float = float(a.get("dist_m", 0.0))
	var dist_b: float = float(b.get("dist_m", 0.0))

	# Priority tie-break when two candidates are within EQUAL_DIST_WINDOW_M
	# of each other in ray-distance terms.
	if absf(miss_a - miss_b) <= EQUAL_DIST_WINDOW_M:
		if not is_equal_approx(pri_a, pri_b):
			return pri_a > pri_b
		if not is_equal_approx(miss_a, miss_b):
			return miss_a < miss_b
		if not is_equal_approx(dist_a, dist_b):
			return dist_a < dist_b
		return false
	if not is_equal_approx(miss_a, miss_b):
		return miss_a < miss_b
	if not is_equal_approx(pri_a, pri_b):
		return pri_a > pri_b
	if not is_equal_approx(dist_a, dist_b):
		return dist_a < dist_b
	return false


func score_and_select_target(hand: int, origin: Vector3, dir: Vector3, candidates: Array, dt: float) -> Dictionary:
	var safe_dt: float = maxf(dt, 0.0001)
	if hand < 0 or hand > 1:
		return {
			"selected_id": null,
			"angle_deg": 180.0,
			"locked_by_hysteresis": false,
		}

	var aim_dir: Vector3 = _safe_direction(dir, Vector3(0.0, 0.0, -1.0))
	var prev_selected: Variant = _selected_ids[hand]

	var infos: Array = []
	for c_var in candidates:
		if not (c_var is Dictionary):
			continue
		var cand: Dictionary = c_var
		if not cand.has("id"):
			continue
		var pos_var: Variant = cand.get("position", null)
		if not (pos_var is Vector3):
			continue
		var cand_pos: Vector3 = pos_var
		if not cand_pos.is_finite():
			continue
		var to_cand: Vector3 = cand_pos - origin
		var dist: float = to_cand.length()
		if dist < 0.0001:
			continue
		var cand_dir: Vector3 = to_cand / dist
		var dot_val: float = clampf(aim_dir.dot(cand_dir), -1.0, 1.0)
		var angle_deg: float = rad_to_deg(acos(dot_val))
		var radius: float = maxf(float(cand.get("radius", 0.0)), 0.0)
		var ray_dist: float = dist * sin(deg_to_rad(angle_deg))
		var effective_miss: float = maxf(0.0, ray_dist - radius)
		infos.append({
			"id": cand.get("id", null),
			"angle_deg": angle_deg,
			"miss_m": effective_miss,
			"ray_dist_m": ray_dist,
			"dist_m": dist,
			"priority": float(cand.get("priority", 0.0)),
		})

	# Eligibility: previous selected id uses the wider exit cone; all other
	# candidates must be inside the enter cone.
	var eligible: Array = []
	var selected_eligible: bool = false
	var selected_info: Dictionary = {}
	for info_var in infos:
		var info: Dictionary = info_var
		var info_id: Variant = info.get("id", null)
		var is_prev: bool = prev_selected != null and info_id == prev_selected
		var threshold: float = CONE_EXIT_DEG if is_prev else CONE_ENTER_DEG
		var angle: float = float(info.get("angle_deg", 180.0))
		if angle <= threshold:
			eligible.append(info)
			if is_prev:
				selected_eligible = true
				selected_info = info

	# Find best eligible candidate.
	var best_info: Dictionary = {}
	for info_var in eligible:
		var info: Dictionary = info_var
		if best_info.is_empty():
			best_info = info
		elif _candidate_better(info, best_info):
			best_info = info

	var locked: bool = false
	if prev_selected == null:
		if best_info.is_empty():
			_selected_ids[hand] = null
			_last_angle_deg[hand] = 180.0
			_last_locked[hand] = false
		else:
			_selected_ids[hand] = best_info.get("id", null)
			_pending_ids[hand] = null
			_pending_timer[hand] = 0.0
			_last_angle_deg[hand] = float(best_info.get("angle_deg", 180.0))
			_last_locked[hand] = false
	elif best_info.is_empty():
		# No target is inside the allowed cones: drop the selection cleanly.
		_selected_ids[hand] = null
		_pending_ids[hand] = null
		_pending_timer[hand] = 0.0
		_last_angle_deg[hand] = 180.0
		_last_locked[hand] = false
	else:
		var best_id: Variant = best_info.get("id", null)
		var prev_angle: float = float(selected_info.get("angle_deg", 180.0)) if not selected_info.is_empty() else 180.0
		if best_id == prev_selected and selected_eligible:
			_pending_ids[hand] = null
			_pending_timer[hand] = 0.0
			# Held in the hysteresis band (inside exit cone but beyond enter).
			locked = prev_angle > CONE_ENTER_DEG
			_last_angle_deg[hand] = prev_angle
			_last_locked[hand] = locked
		else:
			# Candidate switch requires DWELL_SEC confirmation (even if the old
			# candidate disappeared or left the exit cone).
			if _pending_ids[hand] != null and _pending_ids[hand] == best_id:
				_pending_timer[hand] += safe_dt
			else:
				_pending_ids[hand] = best_id
				_pending_timer[hand] = safe_dt
			if _pending_timer[hand] >= DWELL_SEC:
				_selected_ids[hand] = best_id
				_pending_ids[hand] = null
				_pending_timer[hand] = 0.0
				_last_angle_deg[hand] = float(best_info.get("angle_deg", 180.0))
				locked = false
				_last_locked[hand] = false
			else:
				# Still dwell-confirming the switch: keep previous target locked.
				locked = true
				_last_angle_deg[hand] = prev_angle
				_last_locked[hand] = true

	return {
		"selected_id": _selected_ids[hand],
		"angle_deg": _last_angle_deg[hand],
		"locked_by_hysteresis": locked,
	}


func compute_head_hand_ray(hand: int, head_pos: Vector3, head_fwd: Vector3, hand_pos: Vector3, hand_dir: Vector3, dt: float) -> Dictionary:
	var safe_dt: float = maxf(dt, 0.0001)
	var head_forward: Vector3 = _safe_direction(head_fwd, Vector3(0.0, 0.0, -1.0))

	var fallback_hand: Vector3 = Vector3(0.0, 0.0, -1.0)
	var used_hand_pos: bool = hand_pos.is_finite()
	if used_hand_pos:
		var head_to_hand: Vector3 = hand_pos - head_pos
		if head_to_hand.length_squared() > 1e-8:
			fallback_hand = head_to_hand.normalized()
	var hand_aim: Vector3 = _safe_direction(hand_dir, fallback_hand)

	var origin: Vector3 = head_pos if head_pos.is_finite() else Vector3.ZERO

	# Filter the fine hand direction, then map the deviation from head_fwd
	# through a smooth saturating logistic curve capped at MAX_HEAD_OFFSET_DEG.
	var fine_dir: Vector3 = hand_aim
	if hand >= 0 and hand <= 1:
		var filtered_hand: Vector3 = _ray_hand_filters[hand].filter(hand_aim, safe_dt, 1.0)
		_ray_has_dir[hand] = true
		fine_dir = _safe_direction(filtered_hand, hand_aim)

	var raw_angle_rad: float = head_forward.angle_to(fine_dir)
	var max_offset_rad: float = deg_to_rad(MAX_HEAD_OFFSET_DEG)
	var mapped_rad: float = 0.0
	if raw_angle_rad > 0.0 and max_offset_rad > 0.0001:
		# tanh(theta / max) is the smooth logistic saturation: near-identity
		# for small hand deviations and asymptotically capped at 30 deg.
		mapped_rad = max_offset_rad * tanh(raw_angle_rad / max_offset_rad)

	var out_dir: Vector3 = head_forward
	if raw_angle_rad > 1e-6 and mapped_rad > 1e-6:
		var axis: Vector3 = head_forward.cross(fine_dir)
		if axis.length_squared() < 1e-8:
			axis = head_forward.cross(Vector3.UP)
			if axis.length_squared() < 1e-8:
				axis = head_forward.cross(Vector3.RIGHT)
		if axis.length_squared() > 1e-8:
			out_dir = head_forward.rotated(axis.normalized(), mapped_rad).normalized()
	out_dir = _safe_direction(out_dir, head_forward)

	var head_offset_deg: float = rad_to_deg(head_forward.angle_to(out_dir))
	if head_offset_deg > MAX_HEAD_OFFSET_DEG:
		head_offset_deg = MAX_HEAD_OFFSET_DEG
	return {
		"origin": origin,
		"direction": out_dir,
		"head_offset_deg": head_offset_deg,
	}
