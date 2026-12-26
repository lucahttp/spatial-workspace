class_name SpatialHoverState
extends RefCounted
## Shared hover state contract inspired by PICO OS 6 HoverEffectComponent.
##
## Deterministic enter/keep hysteresis + occlusion grace + fade timing so every
## interactable (volumes, panels, map, pearls, orb) can share the same feel:
##   - enter: score >= 0.55 for 2 consecutive frames
##   - keep:  score >= 0.35
##   - grace: 0.12 s below keep threshold before dropping (hides tracker jitter)
##   - fade:  70 ms in, 140 ms out
## Pure RefCounted math: no nodes, unit-testable headless.

const ENTER_THRESHOLD := 0.55
const KEEP_THRESHOLD := 0.35
const ENTER_FRAMES_REQUIRED := 2
const GRACE_SEC := 0.12
const FADE_IN_SEC := 0.07
const FADE_OUT_SEC := 0.14

var _active: bool = false
var _enter_frames: int = 0
var _grace_left: float = 0.0
var _mix: float = 0.0


## Feeds the current hover score (0..1) and frame delta, returns fade mix 0..1.
func update(score: float, delta: float) -> float:
	var safe_dt: float = clampf(delta, 0.0, 0.1)
	var s: float = clampf(score, 0.0, 1.0) if is_finite(score) else 0.0
	if not _active:
		if s >= ENTER_THRESHOLD:
			_enter_frames += 1
			if _enter_frames >= ENTER_FRAMES_REQUIRED:
				_active = true
				_enter_frames = 0
				_grace_left = 0.0
		else:
			_enter_frames = 0
	else:
		if s >= KEEP_THRESHOLD:
			_grace_left = 0.0
		else:
			_grace_left += safe_dt
			if _grace_left >= GRACE_SEC:
				_active = false
				_grace_left = 0.0
				_enter_frames = 0
	var target: float = 1.0 if _active else 0.0
	var duration: float = FADE_IN_SEC if target > _mix else FADE_OUT_SEC
	_mix = move_toward(_mix, target, safe_dt / maxf(duration, 0.001))
	return _mix


func is_active() -> bool:
	return _active


func get_mix() -> float:
	return _mix


func get_grace_left() -> float:
	return _grace_left


func reset() -> void:
	_active = false
	_enter_frames = 0
	_grace_left = 0.0
	_mix = 0.0


func force_active(active: bool) -> void:
	_active = active
	_enter_frames = 0
	_grace_left = 0.0
	if not active:
		_mix = 0.0
