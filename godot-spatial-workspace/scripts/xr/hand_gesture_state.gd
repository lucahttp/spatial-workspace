class_name XRHandGestureState
extends RefCounted
## Hysteresis-backed gesture state machine for one XR hand.
##
## State flow:
##   IDLE -> DETECTING -> READY -> HOLD -> RESET -> IDLE
##
## Both incoming confidences are smoothed with XRHandConfidenceBuffer before
## thresholds are evaluated, so a single noisy frame can neither start nor end
## a gesture. The machine never blocks: update() always returns the full event
## record and callers decide what to do with it.


## Fixed-window moving average of a 0..1 confidence signal.
class XRHandConfidenceBuffer:
	extends RefCounted

	var window: int = 3
	var _samples: PackedFloat32Array = PackedFloat32Array()

	func _init(p_window: int = 3) -> void:
		set_window(p_window)

	func set_window(p_window: int) -> void:
		window = maxi(p_window, 1)
		while _samples.size() > window:
			_samples.remove_at(0)

	func get_window() -> int:
		return window

	## Appends a sample (trimming the oldest) and returns the current average.
	func push(sample: float) -> float:
		_samples.append(sample)
		while _samples.size() > window:
			_samples.remove_at(0)
		return get_average()

	func get_average() -> float:
		if _samples.is_empty():
			return 0.0
		var total: float = 0.0
		for sample in _samples:
			total += sample
		return total / float(_samples.size())

	func reset() -> void:
		_samples.clear()


enum State {
	IDLE,
	DETECTING,
	READY,
	HOLD,
	RESET,
}

const STATE_NAMES: Dictionary = {
	State.IDLE: "idle",
	State.DETECTING: "detecting",
	State.READY: "ready",
	State.HOLD: "hold",
	State.RESET: "reset",
}

var ready_threshold: float = 0.35
var trigger_threshold: float = 0.6
var release_factor: float = 0.8
var window: int = 3

var _enabled: bool = true
var _state: int = State.IDLE
var _ready_buffer := XRHandConfidenceBuffer.new(3)
var _gesture_buffer := XRHandConfidenceBuffer.new(3)
var _pending_cancelled: bool = false
var _hold_time: float = 0.0


## Accepts either a configuration Dictionary or positional values:
## configure({...}) or configure(ready, trigger, release, window).
func configure(p_ready_threshold: Variant = 0.35, p_trigger_threshold: float = 0.6, p_release_factor: float = 0.8, p_window: int = 3) -> void:
	var next_ready: float = ready_threshold
	var next_trigger: float = trigger_threshold
	var next_release: float = release_factor
	var next_window: int = window
	if p_ready_threshold is Dictionary:
		var cfg: Dictionary = p_ready_threshold
		next_ready = float(cfg.get("ready_threshold", next_ready))
		next_trigger = float(cfg.get("trigger_threshold", next_trigger))
		next_release = float(cfg.get("release_factor", next_release))
		next_window = int(cfg.get("window", next_window))
	else:
		next_ready = float(p_ready_threshold)
		next_trigger = p_trigger_threshold
		next_release = p_release_factor
		next_window = p_window
	ready_threshold = clampf(next_ready, 0.0, 1.0)
	trigger_threshold = clampf(next_trigger, ready_threshold, 1.0)
	release_factor = clampf(next_release, 0.05, 1.0)
	window = maxi(next_window, 1)
	_ready_buffer.set_window(window)
	_gesture_buffer.set_window(window)


## Full reset: clears smoothing and returns to IDLE. An active gesture is
## reported as cancelled by the next update().
func reset() -> void:
	var was_active: bool = _is_active()
	_ready_buffer.reset()
	_gesture_buffer.reset()
	_state = State.IDLE
	_hold_time = 0.0
	if was_active:
		_pending_cancelled = true


## Cancels the current gesture and enters RESET until confidences fall back.
## Does not clear the smoothing buffers so the exit condition remains stable.
func force_reset() -> void:
	if _is_active():
		_pending_cancelled = true
	_state = State.RESET
	_hold_time = 0.0


func set_enabled(enabled: bool) -> void:
	if _enabled == enabled:
		return
	_enabled = enabled
	if not enabled:
		force_reset()


func is_enabled() -> bool:
	return _enabled


func get_state() -> int:
	return _state


func get_state_name() -> String:
	return String(STATE_NAMES.get(_state, "idle"))


func is_holding() -> bool:
	return _state == State.HOLD


## Feeds one frame of confidences. Returns the transition record:
## started on entering HOLD, held while HOLD, ended when HOLD is left because
## gesture confidence fell below trigger*release_factor, cancelled after a
## reset/force_reset.
func update(ready_confidence: float, gesture_confidence: float, dt: float) -> Dictionary:
	var ready_value: float = clampf(ready_confidence, 0.0, 1.0)
	var gesture_value: float = clampf(gesture_confidence, 0.0, 1.0)
	var ready_avg: float = _ready_buffer.push(ready_value)
	var gesture_avg: float = _gesture_buffer.push(gesture_value)
	var safe_dt: float = maxf(dt, 0.0)

	var started: bool = false
	var ended: bool = false
	var cancelled: bool = false

	if _pending_cancelled:
		_pending_cancelled = false
		cancelled = true

	if not _enabled:
		_state = State.IDLE
		_hold_time = 0.0
		return _make_result(started, false, ended, cancelled, gesture_avg, ready_avg)

	match _state:
		State.IDLE:
			if ready_avg >= ready_threshold:
				_state = State.DETECTING
		State.DETECTING:
			if gesture_avg >= trigger_threshold:
				_state = State.HOLD
				_hold_time = 0.0
				started = true
			elif ready_avg < ready_threshold * release_factor:
				_state = State.IDLE
			elif gesture_avg >= ready_threshold:
				_state = State.READY
		State.READY:
			if gesture_avg >= trigger_threshold:
				_state = State.HOLD
				_hold_time = 0.0
				started = true
			elif gesture_avg < ready_threshold * release_factor:
				_state = State.DETECTING
			elif ready_avg < ready_threshold * release_factor:
				_state = State.IDLE
		State.HOLD:
			_hold_time += safe_dt
			if gesture_avg < trigger_threshold * release_factor:
				_state = State.RESET
				ended = true
		State.RESET:
			if gesture_avg < ready_threshold * release_factor:
				_state = State.IDLE

	var held: bool = _state == State.HOLD
	return _make_result(started, held, ended, cancelled, gesture_avg, ready_avg)


func _is_active() -> bool:
	return _state == State.DETECTING or _state == State.READY or _state == State.HOLD


func _make_result(started: bool, held: bool, ended: bool, cancelled: bool, confidence: float, ready_confidence: float) -> Dictionary:
	return {
		"state": _state,
		"started": started,
		"held": held,
		"ended": ended,
		"cancelled": cancelled,
		"confidence": confidence,
		"ready_confidence": ready_confidence,
	}
