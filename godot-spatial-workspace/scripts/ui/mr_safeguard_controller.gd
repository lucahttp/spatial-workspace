extends RefCounted
class_name MRSafeguardController

## MR Safeguard controller for PICO PXRC compliance
## Keeps passthrough always visible; makes scene translucent when user moves >1m from origin

const DEFAULT_AUDIO_VOLUME: float = 0.5

## Configuration
var threshold_move_m: float = 1.0
var restore_hysteresis_m: float = 0.85
var restore_delay_sec: float = 1.0
var translucent_alpha: float = 0.35
var normal_alpha: float = 1.0
var transition_speed: float = 8.0  # lerp speed per second

## Internal state
var origin_pos: Vector3 = Vector3.ZERO
var _last_pos: Vector3 = Vector3.ZERO
var _current_alpha: float = 1.0
var _target_alpha: float = 1.0
var _translucent: bool = false
var _enabled: bool = true
var _restore_timer: float = 0.0

func reset(origin: Vector3 = Vector3.ZERO) -> void:
	origin_pos = origin
	_last_pos = origin
	_current_alpha = normal_alpha
	_target_alpha = normal_alpha
	_translucent = false
	_restore_timer = 0.0

func set_enabled(enabled: bool) -> void:
	_enabled = enabled
	if not enabled:
		_target_alpha = normal_alpha
		_translucent = false

func is_enabled() -> bool:
	return _enabled

func force_origin(pos: Vector3) -> void:
	origin_pos = pos
	_last_pos = pos

## Update position and return state dictionary
## delta = 0 is allowed for tests (uses internal accumulator)
func update_position(pos: Vector3, delta: float) -> Dictionary:
	if not _enabled:
		return get_state()
	
	_last_pos = pos
	var distance = origin_pos.distance_to(pos)
	var moved_beyond = distance > threshold_move_m
	var within_hysteresis = distance <= restore_hysteresis_m
	
	if moved_beyond:
		## Immediate translucency, reset restore countdown.
		_translucent = true
		_target_alpha = translucent_alpha
		_restore_timer = 0.0
	elif _translucent:
		if within_hysteresis:
			## Accumulate time inside the hysteresis band before restoring.
			_restore_timer += maxf(delta, 0.0)
			if _restore_timer >= restore_delay_sec:
				_translucent = false
				_target_alpha = normal_alpha
				_restore_timer = 0.0
		else:
			## Between hysteresis and threshold: keep translucent, restart countdown.
			_restore_timer = 0.0
			_target_alpha = translucent_alpha
	
	## Smooth alpha transition (delta = 0 keeps current alpha, for tests).
	if delta > 0.0:
		_current_alpha = lerpf(_current_alpha, _target_alpha, minf(1.0, transition_speed * delta))
	
	return get_state()

func get_scene_alpha() -> float:
	return _current_alpha

func is_translucent() -> bool:
	return _translucent

func is_passthrough_visible() -> bool:
	return true  # Never disable passthrough per PXRC MR Safeguard

func get_state() -> Dictionary:
	var distance = origin_pos.distance_to(_last_pos)
	return {
		"translucent": _translucent,
		"scene_alpha": _current_alpha,
		"distance_m": distance,
		"moved_beyond_threshold": distance > threshold_move_m,
		"passthrough_visible": true,
		"reason": _get_reason(distance)
	}

func get_default_audio_volume() -> float:
	return DEFAULT_AUDIO_VOLUME

func _get_reason(distance: float) -> String:
	if not _enabled:
		return "disabled"
	if distance > threshold_move_m:
		return "moved_beyond_threshold"
	if _translucent and distance <= restore_hysteresis_m:
		return "restoring_after_delay"
	if _translucent:
		return "within_hysteresis_waiting"
	return "at_origin"
