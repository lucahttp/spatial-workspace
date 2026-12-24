class_name PicoSystemGestureGuard
extends RefCounted
## PICO OS 6 system gesture guard + palm invocation policy.
##
## This module has two independent parts:
##   1. PalmInvocationPolicy  - decides when a palm menu may open/close based on
##      height, orientation, hold time, cooldown, and system-gesture conflicts.
##   2. SystemGestureGuard    - tracks the PICO system gesture (palm + pinch) and
##      provides pause/suppress signals so the app can freeze content while the
##      system UI takes over.
##
## Both are RefCounted, no node dependencies, and fully testable headless.

const DEFAULT_HOLD_SEC := 0.38
const DEFAULT_MIN_HEIGHT_MARGIN_M := 0.45
const DEFAULT_FACING_CAMERA_DOT := 0.25
const DEFAULT_COOLDOWN_SEC := 0.8
const DEFAULT_GRACE_SEC := 0.35
const DEFAULT_RESUME_GRACE_MS := 350

## Configuration for the palm invocation policy.
class PalmInvocationPolicy:
	## Minimum hold time with open palm before menu may open (seconds).
	## Default 0.38, configurable 0.2..1.5.
	var hold_sec: float = DEFAULT_HOLD_SEC
	
	## Minimum height margin: palm must be at least this far above the head
	## (palm.y >= head.y - min_height_margin_m). Default 0.45 m.
	var min_height_margin_m: float = DEFAULT_MIN_HEIGHT_MARGIN_M
	
	## Palm normal must face camera enough: palm_normal.dot(head_forward) >= this.
	## Default 0.25.
	var require_facing_camera_dot: float = DEFAULT_FACING_CAMERA_DOT
	
	## Cooldown after menu close or system gesture before reopen allowed (seconds).
	var cooldown_sec: float = DEFAULT_COOLDOWN_SEC
	
	## Grace period while menu is open: palm may drop slightly and still keep menu.
	## Default 0.35 s.
	var grace_sec: float = DEFAULT_GRACE_SEC
	
	## Internal per-hand state.
	var _hold_elapsed: Array[float] = [0.0, 0.0]
	var _was_open: Array[bool] = [false, false]
	var _cooldown_until: Array[int] = [0, 0]
	var _grace_timer: Array[float] = [0.0, 0.0]
	var _last_now_ms: Array[int] = [0, 0]
	
	func _init() -> void:
		reset_all()
	
	## Evaluates whether the palm menu should open, stay open, or close.
	##
	## input: Dictionary with keys (per hand, 0=left, 1=right):
	##   - tracking_valid: bool
	##   - palm_pos: Vector3
	##   - head_pos: Vector3
	##   - head_forward: Vector3 (normalized, pointing from head to front)
	##   - palm_normal: Vector3 (normalized, pointing out of palm)
	##     NOTE: the policy compares palm_normal.dot(head_forward) >= dot, matching
	##     the PICO camera-facing convention; integrations whose engine palm normal
	##     points toward the head (e.g. our hand_pose_engine) must pass -palm_normal.
	##   - palm_up: bool (open palm facing upward counts as a valid orientation too)
	##   - open_palm: bool
	##   - pinch_or_grip: bool
	##   - system_gesture_active: bool
	##   - controller_active: bool
	##   - menu_open: bool (current menu state for this hand)
	##   - now_ms: int (optional, milliseconds since boot)
	##
	## dt: frame delta time in seconds
	##
	## Returns: Dictionary with:
	##   - open: bool (menu should open this frame)
	##   - keep_open: bool (menu should stay open)
	##   - close: bool (menu should close)
	##   - reason: String (why: "hold_met", "cooldown", "height", "orientation",
	##     "system_gesture", "pinch", "tracking", "controller", "grace")
	##   - hold_elapsed: float (seconds held so far)
	##   - deliberate: bool (true if all deliberate criteria met)
	func evaluate(input: Dictionary, dt: float) -> Dictionary:
		var hand: int = int(input.get("hand", 0))
		hand = clampi(hand, 0, 1)
		
		var tracking_valid: bool = bool(input.get("tracking_valid", false))
		var palm_pos: Vector3 = input.get("palm_pos", Vector3.ZERO)
		var head_pos: Vector3 = input.get("head_pos", Vector3.ZERO)
		var head_forward: Vector3 = input.get("head_forward", Vector3.FORWARD)
		var palm_normal: Vector3 = input.get("palm_normal", Vector3.UP)
		var palm_up: bool = bool(input.get("palm_up", false))
		var open_palm: bool = bool(input.get("open_palm", false))
		var pinch_or_grip: bool = bool(input.get("pinch_or_grip", false))
		var system_gesture_active: bool = bool(input.get("system_gesture_active", false))
		var controller_active: bool = bool(input.get("controller_active", false))
		var menu_open: bool = bool(input.get("menu_open", false))
		var now_ms: int = int(input.get("now_ms", Time.get_ticks_msec()))
		_last_now_ms[hand] = now_ms
		# Track menu ownership whether it was opened by this policy or by the
		# integrator (menu_open input), so closing always arms the cooldown.
		_was_open[hand] = _was_open[hand] or menu_open
		
		var result := {
			"open": false,
			"keep_open": false,
			"close": false,
			"reason": "idle",
			"hold_elapsed": _hold_elapsed[hand],
			"deliberate": false,
		}
		
		# Hard blocks: system gesture, pinch/grip, invalid tracking, controller active
		if system_gesture_active:
			result.reason = "system_gesture"
			if menu_open:
				result.close = true
			_reset_hand(hand)
			return result
		
		if pinch_or_grip:
			result.reason = "pinch"
			if menu_open:
				result.close = true
			_reset_hand(hand)
			return result
		
		if not tracking_valid:
			result.reason = "tracking"
			if menu_open:
				result.close = true
			_reset_hand(hand)
			return result
		
		if controller_active:
			result.reason = "controller"
			if menu_open:
				result.close = true
			_reset_hand(hand)
			return result
		
		# Check cooldown
		if now_ms < _cooldown_until[hand]:
			result.reason = "cooldown"
			result.hold_elapsed = 0.0
			_hold_elapsed[hand] = 0.0
			if menu_open:
				result.close = true
			return result
		
		# Height check: palm.y >= head.y - min_height_margin_m
		var height_ok: bool = palm_pos.y >= (head_pos.y - min_height_margin_m)
		if not height_ok:
			result.reason = "height"
			if menu_open:
				# Grace period while menu already open
				if _grace_timer[hand] > 0.0:
					_grace_timer[hand] = maxf(0.0, _grace_timer[hand] - dt)
					result.keep_open = true
					result.reason = "grace"
					return result
				result.close = true
			_reset_hand(hand)
			return result
		
		# Orientation check: palm_normal.dot(head_forward) >= require_facing_camera_dot,
		# or an open palm held flat upward (same as PICO/Meta palm-tray posture).
		var facing_dot: float = palm_normal.dot(head_forward)
		var facing_ok: bool = facing_dot >= require_facing_camera_dot or palm_up
		if not facing_ok:
			result.reason = "orientation"
			if menu_open:
				if _grace_timer[hand] > 0.0:
					_grace_timer[hand] = maxf(0.0, _grace_timer[hand] - dt)
					result.keep_open = true
					result.reason = "grace"
					return result
				result.close = true
			_reset_hand(hand)
			return result
		
		# Open palm is the base requirement. Losing it resets the hold at once:
		# the grace window only covers height/orientation drift, not a closed hand.
		if not open_palm:
			result.reason = "not_open_palm"
			if menu_open:
				result.close = true
			_reset_hand(hand)
			return result
		
		# All deliberate criteria met - accumulate hold time
		_hold_elapsed[hand] += dt
		result.hold_elapsed = _hold_elapsed[hand]
		result.deliberate = true
		
		if menu_open:
			# Menu already open: keep it open with grace
			_grace_timer[hand] = grace_sec
			result.keep_open = true
			result.reason = "hold_met"
			return result
		
		# Menu not yet open: check if hold threshold reached (clamped to the
		# documented 0.2..1.5 s configuration range).
		if _hold_elapsed[hand] >= clampf(hold_sec, 0.2, 1.5):
			result.open = true
			result.reason = "hold_met"
			_grace_timer[hand] = grace_sec
			_was_open[hand] = true
			return result
		
		result.reason = "holding"
		return result
	
	func _reset_hand(hand: int) -> void:
		_hold_elapsed[hand] = 0.0
		_grace_timer[hand] = 0.0
		if _was_open[hand]:
			# Menu was open, now closing - start cooldown on the caller's clock
			# (now_ms from evaluate) so headless tests and replays stay deterministic.
			_cooldown_until[hand] = _last_now_ms[hand] + int(maxf(cooldown_sec, 0.0) * 1000.0)
			_was_open[hand] = false
	
	## Resets state for a specific hand (-1 = both).
	func reset(hand: int = -1) -> void:
		if hand == -1:
			reset_all()
			return
		hand = clampi(hand, 0, 1)
		_hold_elapsed[hand] = 0.0
		_grace_timer[hand] = 0.0
		_cooldown_until[hand] = 0
		_was_open[hand] = false
		_last_now_ms[hand] = 0
	
	## Resets all hands.
	func reset_all() -> void:
		_hold_elapsed = [0.0, 0.0]
		_grace_timer = [0.0, 0.0]
		_cooldown_until = [0, 0]
		_was_open = [false, false]
		_last_now_ms = [0, 0]


## System gesture guard - detects and manages PICO system gesture (palm + pinch -> Home).
class SystemGestureGuard:
	var _active: bool = false
	var _paused: bool = false
	var _since_ms: int = 0
	var _reason: String = ""
	var _resume_grace_ms: int = DEFAULT_RESUME_GRACE_MS
	
	func _init() -> void:
		reset()
	
	## Notifies the guard that system gesture is active/inactive.
	func notify_system_gesture(active: bool, now_ms: int = -1) -> void:
		if now_ms < 0:
			now_ms = Time.get_ticks_msec()
		
		if active and not _active:
			_active = true
			_paused = true
			_since_ms = now_ms
			_reason = "system_gesture"
		elif not active and _active:
			_active = false
			# Keep paused for resume_grace_ms after the gesture ends: restart
			# the clock at the release edge, not at the gesture onset.
			_since_ms = now_ms
	
	## Alternative update interface using current state + timestamp.
	func update(system_gesture_active: bool, now_ms: int = -1) -> void:
		notify_system_gesture(system_gesture_active, now_ms)
	
	## Returns true while system gesture is active OR during resume grace period.
	func is_paused(now_ms: int = -1) -> bool:
		if now_ms < 0:
			now_ms = Time.get_ticks_msec()
		
		if _active:
			return true
		
		if _paused:
			var elapsed: int = now_ms - _since_ms
			if elapsed >= _resume_grace_ms:
				_paused = false
				_reason = ""
			else:
				return true
		return false
	
	## Returns true if palm menu should be suppressed right now.
	func should_suppress_palm_menu(now_ms: int = -1) -> bool:
		return is_paused(now_ms)
	
	## Returns true if app interaction (pointer, grab, etc.) should be paused.
	func should_pause_app_interaction(now_ms: int = -1) -> bool:
		return is_paused(now_ms)
	
	## Returns current state dictionary.
	func get_state(now_ms: int = -1) -> Dictionary:
		if now_ms < 0:
			now_ms = Time.get_ticks_msec()
		
		var paused_now: bool = is_paused(now_ms)
		return {
			"active": _active,
			"paused": paused_now,
			"reason": _reason if (paused_now or _active) else "",
			"since_ms": _since_ms,
		}
	
	## Resets the guard.
	func reset() -> void:
		_active = false
		_paused = false
		_since_ms = 0
		_reason = ""
	
	## Sets the resume grace period in milliseconds.
	func set_resume_grace_ms(ms: int) -> void:
		_resume_grace_ms = maxi(ms, 0)