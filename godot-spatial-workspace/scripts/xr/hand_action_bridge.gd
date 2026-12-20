class_name XRHandActionBridge
extends RefCounted
## Turns bare-hand gesture state into controller-style actions.
##
## Hand ids follow the project convention: 0 = left, 1 = right. The bridge
## keeps the previous and current frame per hand, so is_pressed(),
## just_pressed(), just_released(), get_strength(), get_stick() and
## get_button_mask() are pure reads. No nodes, no XRServer and no Input
## singleton mutation: fully deterministic and testable with direct calls.
##
## Mapping (one bit per Action in get_button_mask()/emit_events()):
##   TRIGGER        analog pinch value (0..1, ramped for UI/animation)
##   TRIGGER_CLICK  digital pinch press
##   GRIP           analog grip value (0..1, ramped for UI/animation)
##   GRIP_CLICK     digital grip press
##   STICK_CLICK    thumbstick click
##   AX / BY / MENU face and menu buttons
##
## The analog values ramp over [member strength_ramp_sec]; the pressed/edge
## queries are immediate and never wait for the ramp.

## Emitted by emit_events() once per action bit requested.
signal action_event(hand: int, action: int, pressed: bool, strength: float)

enum Action {
	TRIGGER,
	TRIGGER_CLICK,
	GRIP,
	GRIP_CLICK,
	STICK_CLICK,
	AX,
	BY,
	MENU,
}

const HAND_COUNT := 2
const ACTION_COUNT := 8
const DEFAULT_DEADZONE := 0.18
const MAX_DEADZONE := 0.95
const DEFAULT_STRENGTH_RAMP_SEC := 0.05
const MAX_DECIMALS := 6
const EVENT_LOG_LIMIT := 64

var deadzone: float = DEFAULT_DEADZONE
var strength_ramp_sec: float = DEFAULT_STRENGTH_RAMP_SEC
## Optional extra callback invoked by emit_events() with
## (hand: int, action: int, pressed: bool, strength: float).
var event_sink: Callable = Callable()

var _decimals: int = 3
var _pressed: Array[Dictionary] = []
var _previous: Array[Dictionary] = []
var _strength: Array[Dictionary] = []
var _stick: Array[Vector2] = []
var _stick_raw: Array[Vector2] = []
var _event_log: Array[Dictionary] = []


func _init() -> void:
	reset_all()


## Configures the stick deadzone, the analog strength ramp (seconds) and the
## decimal rounding applied to get_strength()/get_stick() outputs.
func configure(
	p_deadzone: float = DEFAULT_DEADZONE,
	p_strength_ramp_sec: float = DEFAULT_STRENGTH_RAMP_SEC,
	p_decimals: int = 3
) -> void:
	set_deadzone(p_deadzone)
	strength_ramp_sec = maxf(p_strength_ramp_sec, 0.0)
	_decimals = clampi(p_decimals, 0, MAX_DECIMALS)


func set_deadzone(value: float) -> void:
	deadzone = clampf(value, 0.0, MAX_DEADZONE)


## Feeds one frame of gesture state for a hand. Stick input is clamped to unit
## length, then deadzoned/rescaled by get_stick(). dt only drives the analog
## strength ramp.
func update_hand(
	hand: int,
	pinch_pressed: bool,
	grip_pressed: bool,
	stick: Vector2 = Vector2.ZERO,
	stick_click: bool = false,
	ax: bool = false,
	by: bool = false,
	menu: bool = false,
	dt: float = 0.016
) -> void:
	if not _is_valid_hand(hand):
		return
	var safe_dt: float = maxf(dt, 0.0)
	var current: Dictionary = {
		Action.TRIGGER: pinch_pressed,
		Action.TRIGGER_CLICK: pinch_pressed,
		Action.GRIP: grip_pressed,
		Action.GRIP_CLICK: grip_pressed,
		Action.STICK_CLICK: stick_click,
		Action.AX: ax,
		Action.BY: by,
		Action.MENU: menu,
	}
	_previous[hand] = _pressed[hand].duplicate()
	_pressed[hand] = current

	var raw_stick: Vector2 = stick
	if raw_stick.length() > 1.0:
		raw_stick = raw_stick.normalized()
	_stick_raw[hand] = raw_stick
	_stick[hand] = _apply_deadzone(raw_stick)

	var ramp_step: float = 1.0
	if strength_ramp_sec > 0.0001:
		ramp_step = safe_dt / strength_ramp_sec
	for action in range(ACTION_COUNT):
		var target: float = 1.0 if bool(current.get(action, false)) else 0.0
		var value: float = float(_strength[hand].get(action, 0.0))
		# Only the analog trigger/grip values ramp; click/button actions are
		# binary so edge consumers never see a half-pressed click.
		if action == Action.TRIGGER or action == Action.GRIP:
			_strength[hand][action] = move_toward(value, target, ramp_step)
		else:
			_strength[hand][action] = target


func is_pressed(hand: int, action: int) -> bool:
	if not _is_valid_hand(hand) or not _is_valid_action(action):
		return false
	return bool(_pressed[hand].get(action, false))


func just_pressed(hand: int, action: int) -> bool:
	if not _is_valid_hand(hand) or not _is_valid_action(action):
		return false
	return bool(_pressed[hand].get(action, false)) and not bool(_previous[hand].get(action, false))


func just_released(hand: int, action: int) -> bool:
	if not _is_valid_hand(hand) or not _is_valid_action(action):
		return false
	return not bool(_pressed[hand].get(action, false)) and bool(_previous[hand].get(action, false))


## Ramped 0..1 strength for the action (pinch/grip ramp over
## [member strength_ramp_sec]; digital buttons simply follow their state).
func get_strength(hand: int, action: int) -> float:
	if not _is_valid_hand(hand) or not _is_valid_action(action):
		return 0.0
	return _round(float(_strength[hand].get(action, 0.0)))


## Deadzoned and renormalized stick, magnitude 0..1.
func get_stick(hand: int) -> Vector2:
	if not _is_valid_hand(hand):
		return Vector2.ZERO
	var value: Vector2 = _stick[hand]
	return Vector2(_round(value.x), _round(value.y))


## Raw stick after unit-length clamping (before the deadzone).
func get_stick_raw(hand: int) -> Vector2:
	if not _is_valid_hand(hand):
		return Vector2.ZERO
	var value: Vector2 = _stick_raw[hand]
	return Vector2(_round(value.x), _round(value.y))


## Bit i is set when Action i is pressed.
func get_button_mask(hand: int) -> int:
	if not _is_valid_hand(hand):
		return 0
	var mask: int = 0
	for action in range(ACTION_COUNT):
		if is_pressed(hand, action):
			mask |= 1 << action
	return mask


## Emits action_event for every bit set in [param actions] and records the
## event in the bounded event log. Also forwards to [member event_sink] when
## it is a valid Callable. Nothing is emitted for invalid hands or empty masks.
func emit_events(hand: int, actions: int) -> void:
	if not _is_valid_hand(hand) or actions == 0:
		return
	for action in range(ACTION_COUNT):
		if (actions & (1 << action)) == 0:
			continue
		if not _is_valid_action(action):
			continue
		var pressed: bool = is_pressed(hand, action)
		var strength: float = get_strength(hand, action)
		action_event.emit(hand, action, pressed, strength)
		_event_log.append({
			"hand": hand,
			"action": action,
			"pressed": pressed,
			"strength": strength,
		})
		if event_sink.is_valid():
			event_sink.call(hand, action, pressed, strength)
	while _event_log.size() > EVENT_LOG_LIMIT:
		_event_log.pop_front()


func get_event_log() -> Array[Dictionary]:
	var copy: Array[Dictionary] = []
	for event in _event_log:
		copy.append(event)
	return copy


func clear_event_log() -> void:
	_event_log.clear()


func reset_hand(hand: int) -> void:
	if not _is_valid_hand(hand):
		return
	_init_hand(hand)


func reset_all() -> void:
	_pressed.clear()
	_previous.clear()
	_strength.clear()
	_stick.clear()
	_stick_raw.clear()
	_event_log.clear()
	for hand in range(HAND_COUNT):
		_init_hand(hand)


func _init_hand(hand: int) -> void:
	var pressed: Dictionary = {}
	var previous: Dictionary = {}
	var strength: Dictionary = {}
	for action in range(ACTION_COUNT):
		pressed[action] = false
		previous[action] = false
		strength[action] = 0.0
	if hand < _pressed.size():
		_pressed[hand] = pressed
		_previous[hand] = previous
		_strength[hand] = strength
		_stick[hand] = Vector2.ZERO
		_stick_raw[hand] = Vector2.ZERO
	else:
		_pressed.append(pressed)
		_previous.append(previous)
		_strength.append(strength)
		_stick.append(Vector2.ZERO)
		_stick_raw.append(Vector2.ZERO)


func _apply_deadzone(raw: Vector2) -> Vector2:
	var magnitude: float = raw.length()
	if magnitude <= deadzone or magnitude < 1e-6:
		return Vector2.ZERO
	var scaled: float = (magnitude - deadzone) / maxf(1.0 - deadzone, 0.0001)
	return (raw / magnitude) * clampf(scaled, 0.0, 1.0)


func _round(value: float) -> float:
	var step: float = pow(10.0, -float(_decimals))
	return snappedf(value, step)


static func _is_valid_hand(hand: int) -> bool:
	return hand >= 0 and hand < HAND_COUNT


static func _is_valid_action(action: int) -> bool:
	return action >= 0 and action < ACTION_COUNT
