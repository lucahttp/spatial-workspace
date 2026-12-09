class_name OneEuroFilter3D
extends RefCounted
## One-Euro adaptive low-pass filter for 3D XR aim origins, rays, and hand joints.
##
## Inspired by Godot XR Kit's smoothing pipeline: suppresses low-speed micro-jitter
## (crucial during index/thumb pinch selection) while keeping fast wrist motions lag-free.

@export var min_cutoff: float = 1.4
@export var beta: float = 0.08
@export var d_cutoff: float = 1.0

var _initialized: bool = false
var _x_prev: Vector3 = Vector3.ZERO
var _dx_prev: Vector3 = Vector3.ZERO


static func _alpha(cutoff: float, dt: float) -> float:
	var tau := 1.0 / (TAU * maxf(cutoff, 0.001))
	return 1.0 / (1.0 + tau / maxf(dt, 0.0001))


func filter(sample: Vector3, dt: float, cutoff_scale: float = 1.0) -> Vector3:
	if not _initialized:
		_initialized = true
		_x_prev = sample
		_dx_prev = Vector3.ZERO
		return sample

	var safe_dt := maxf(dt, 0.0001)
	var dx := (sample - _x_prev) / safe_dt
	var alpha_d := _alpha(d_cutoff, safe_dt)
	_dx_prev = _dx_prev.lerp(dx, alpha_d)

	var base_cutoff := min_cutoff * clampf(cutoff_scale, 0.1, 2.0)
	var adaptive_cutoff := maxf(0.15, base_cutoff + beta * _dx_prev.length())
	var alpha_x := _alpha(adaptive_cutoff, safe_dt)
	_x_prev = _x_prev.lerp(sample, alpha_x)
	return _x_prev


func reset() -> void:
	_initialized = false
	_x_prev = Vector3.ZERO
	_dx_prev = Vector3.ZERO
