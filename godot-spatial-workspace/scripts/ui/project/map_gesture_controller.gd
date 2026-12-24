class_name MapGestureController
extends RefCounted
## Shared map gesture math and limits for the native and WebView map surfaces.
##
## Gestures (documented for both hands and pointer):
##   Pan   : single pinch/pointer drag over the map content.
##   Zoom  : two-hand pinch (distance between both contact points) or wheel.
##   Pitch : two-hand pair rotation (clockwise on screen tilts up) or, with a
##           pointer, right-button vertical drag / Shift+wheel.
##   Reset : right-click, quick double pinch/tap on the map, toolbar 2D/3D
##           button, or rotating the two-hand pair back to flat (pitch snaps to
##           0 below [constant PITCH_SNAP_TO_FLAT_DEG]).
##
## The controller also owns pan inertia and the two-hand deadzones so hand
## tracking jitter never produces micro-zoom or micro-tilt.

const MIN_ZOOM := 3.0
const MAX_ZOOM := 19.5
const MIN_PITCH := 0.0
const MAX_PITCH := 65.0
const PITCH_SNAP_TO_FLAT_DEG := 2.5
const MIN_LAT := -85.0
const MAX_LAT := 85.0
const MIN_LON := -180.0
const MAX_LON := 180.0

const ZOOM_PER_LOG2_DISTANCE := 1.0
const PITCH_DEG_PER_RADIAN := 60.0
const TWO_HAND_MIN_DISTANCE_PX := 18.0
const TWO_HAND_REBASE_DISTANCE_PX := 26.0
const ZOOM_DEADZONE_RATIO := 0.03
const PITCH_DEADZONE_DEG := 2.5

const POINTER_PITCH_DEG_PER_PX := 0.35
const PAN_VELOCITY_SMOOTH := 0.35
const PAN_INERTIA_DECAY := 6.0
const PAN_INERTIA_MIN_SPEED_PX := 14.0
const PAN_INERTIA_MAX_SPEED_PX := 2400.0

var _two_active: bool = false
var _start_distance: float = 0.0
var _start_angle: float = 0.0
var _prev_center: Vector2 = Vector2.ZERO
var _rebaseline_needed: bool = false
var _zoom_unlocked: bool = false
var _pitch_unlocked: bool = false
var _last_emitted_zoom: float = 0.0
var _last_emitted_pitch_deg: float = 0.0

var _pan_velocity_px: Vector2 = Vector2.ZERO
var _inertia_active: bool = false


# --- Limits -----------------------------------------------------------------

static func clamp_zoom(value: float) -> float:
	return clampf(value, MIN_ZOOM, MAX_ZOOM)


static func clamp_pitch(value: float) -> float:
	return clampf(value, MIN_PITCH, MAX_PITCH)


static func snap_pitch(value: float) -> float:
	var clamped: float = clamp_pitch(value)
	if clamped <= PITCH_SNAP_TO_FLAT_DEG:
		return 0.0
	return clamped


static func clamp_lat(value: float) -> float:
	return clampf(value, MIN_LAT, MAX_LAT)


static func clamp_lon(value: float) -> float:
	return clampf(value, MIN_LON, MAX_LON)


static func pointer_pitch_delta(relative_y_px: float) -> float:
	return -relative_y_px * POINTER_PITCH_DEG_PER_PX


## Frame-rate independent exponential smoothing factor in [0, 1].
static func smooth_factor(delta: float, rate: float = 16.0) -> float:
	return clampf(1.0 - exp(-maxf(rate, 0.001) * maxf(delta, 0.0)), 0.0, 1.0)


# --- Two-hand gestures ------------------------------------------------------

func begin_two_hand(point_a: Vector2, point_b: Vector2) -> void:
	_two_active = true
	_cancel_pan_inertia()
	_reset_two_hand_baseline(point_a, point_b)


func _reset_two_hand_baseline(point_a: Vector2, point_b: Vector2) -> void:
	_prev_center = (point_a + point_b) * 0.5
	_start_distance = point_a.distance_to(point_b)
	_start_angle = atan2(point_b.y - point_a.y, point_b.x - point_a.x)
	_zoom_unlocked = false
	_pitch_unlocked = false
	_last_emitted_zoom = 0.0
	_last_emitted_pitch_deg = 0.0
	_rebaseline_needed = _start_distance < TWO_HAND_MIN_DISTANCE_PX


## Returns incremental deltas for this frame:
##   "pan": Vector2 px (content follows the midpoint of both hands)
##   "zoom": float zoom levels (positive when hands spread apart)
##   "pitch_deg": float degrees (positive when the pair rotates clockwise)
func update_two_hand(point_a: Vector2, point_b: Vector2) -> Dictionary:
	var result: Dictionary = {
		"active": _two_active,
		"pan": Vector2.ZERO,
		"zoom": 0.0,
		"pitch_deg": 0.0,
	}
	if not _two_active:
		return result
	var center: Vector2 = (point_a + point_b) * 0.5
	var distance: float = point_a.distance_to(point_b)
	if distance < TWO_HAND_MIN_DISTANCE_PX:
		_rebaseline_needed = true
		return result
	if _rebaseline_needed:
		if distance < TWO_HAND_REBASE_DISTANCE_PX:
			_prev_center = center
			return result
		_reset_two_hand_baseline(point_a, point_b)
		return result

	var pan_delta: Vector2 = center - _prev_center
	_prev_center = center
	result["pan"] = pan_delta

	var ratio: float = distance / maxf(_start_distance, 0.001)
	if not _zoom_unlocked:
		_zoom_unlocked = absf(ratio - 1.0) >= ZOOM_DEADZONE_RATIO
	var zoom_total: float = 0.0
	if _zoom_unlocked:
		zoom_total = (log(maxf(ratio, 0.001)) / log(2.0)) * ZOOM_PER_LOG2_DISTANCE
	var zoom_delta: float = zoom_total - _last_emitted_zoom
	_last_emitted_zoom = zoom_total
	result["zoom"] = zoom_delta

	var angle: float = atan2(point_b.y - point_a.y, point_b.x - point_a.x)
	var angle_delta: float = wrapf(angle - _start_angle, -PI, PI)
	var angle_delta_deg: float = rad_to_deg(angle_delta)
	if not _pitch_unlocked:
		_pitch_unlocked = absf(angle_delta_deg) >= PITCH_DEADZONE_DEG
	var pitch_total: float = 0.0
	if _pitch_unlocked:
		pitch_total = angle_delta * PITCH_DEG_PER_RADIAN
	var pitch_delta: float = pitch_total - _last_emitted_pitch_deg
	_last_emitted_pitch_deg = pitch_total
	result["pitch_deg"] = pitch_delta
	return result


func end_two_hand() -> void:
	_two_active = false
	_rebaseline_needed = false


func is_two_hand_active() -> bool:
	return _two_active


# --- Pan inertia ------------------------------------------------------------

func begin_pointer_pan() -> void:
	_cancel_pan_inertia()
	_pan_velocity_px = Vector2.ZERO


func update_pointer_drag(delta_px: Vector2, delta_time: float) -> void:
	var dt: float = maxf(delta_time, 0.001)
	var instant: Vector2 = delta_px / dt
	var speed: float = instant.length()
	if speed > PAN_INERTIA_MAX_SPEED_PX:
		instant = instant.normalized() * PAN_INERTIA_MAX_SPEED_PX
	_pan_velocity_px = _pan_velocity_px.lerp(instant, PAN_VELOCITY_SMOOTH)


func end_pointer_pan() -> void:
	if _pan_velocity_px.length() < PAN_INERTIA_MIN_SPEED_PX:
		_pan_velocity_px = Vector2.ZERO
		_inertia_active = false
		return
	_inertia_active = true


## Pans left to apply this frame, in pixels. Call every frame after release.
func step_pan_inertia(delta: float) -> Vector2:
	if not _inertia_active:
		return Vector2.ZERO
	var dt: float = maxf(delta, 0.0)
	var step: Vector2 = _pan_velocity_px * dt
	_pan_velocity_px *= exp(-PAN_INERTIA_DECAY * dt)
	if _pan_velocity_px.length() < PAN_INERTIA_MIN_SPEED_PX:
		_pan_velocity_px = Vector2.ZERO
		_inertia_active = false
	return step


func cancel_pan_inertia() -> void:
	_cancel_pan_inertia()


func _cancel_pan_inertia() -> void:
	_pan_velocity_px = Vector2.ZERO
	_inertia_active = false


func has_pan_inertia() -> bool:
	return _inertia_active


func reset() -> void:
	_two_active = false
	_rebaseline_needed = false
	_zoom_unlocked = false
	_pitch_unlocked = false
	_last_emitted_zoom = 0.0
	_last_emitted_pitch_deg = 0.0
	_cancel_pan_inertia()
