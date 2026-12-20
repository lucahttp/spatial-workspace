class_name XRHandActionBridge
extends RefCounted
## Maps bare-hand gestures onto a Godot-XR-AH style action set, without touching XRServer.
##
## Feed it every frame with update_hand(); it keeps previous/current state per hand,
## so is_pressed / just_pressed / just_released / get_strength / get_stick / get_button_mask
## are pure reads. Fully deterministic and testable with direct calls.
##
## Mapping:
##   TRIGGER        <- pinch
##   TRIGGER_CLICK  <- pinch while the thumbstick is inside the deadzone
##   GRIP           <- grip (fist)
##   GRIP_CLICK     <- grip while the thumbstick is inside the deadzone
##   STICK_CLICK    <- stick click, AX / BY / MENU <- their own flags
## Set `click_requires_centered_stick` to false to make the CLICK variants identical
## to their analog parents.

enum Action { TRIGGER, TRIGGER_CLICK, GRIP, GRIP_CLICK, STICK_CLICK, AX, BY, MENU }

const HAND_COUNT := 2
const ACTION_COUNT := 8
const DEFAULT_DEADZONE := 0.2
const DEFAULT_STRENGTH_RAMP_SEC := 0.05
const MAX_DEADZONE := 0.95

var deadzone: float = DEFAULT_DEADZONE
var strength_ramp_sec: float = DEFAULT_STRENGTH_RAMP_SEC
var click_requires_centered_stick: bool = true

var _pressed: Array[bool] = []
var _previous: Array[bool] = []
var _strength: Array[float] = []
var _stick: Array[Vector2] = []


func _init() -> void:
	reset_all()


## Applies a settings dictionary; unknown keys are ignored.
func configure(options: Dictionary = {}) -> void:
	if options.has("deadzone"):
		set_deadzone(float(options["deadzone"]))
	if options.has("strength_ramp_sec"):
		strength_ramp_sec = maxf(float(options["strength_ramp_sec"]), 0.0)
	if options.has("click_requires_centered_stick"):
		click_requires_centered_stick = bool(options["click_requires_centered_stick"])


func set_deadzone(value: float) -> void:
	deadzone = clampf(value, 0.0, MAX_DEADZONE)


func update_hand(hand: int, pinch_pressed: bool, grip_pressed: bool, stick: Vector2 = Vector2.ZERO, stick_click: bool = false, ax: bool = false, by: bool = false, menu: bool = false, dt: float = 0.016) -> void:
	var h: int = _normalize_hand(hand)
	if h < 0:
		return
	var base: int = h * ACTION_COUNT
	for i: int in range(ACTION_COUNT):
		_previous[base + i] = _pressed[base + i]

	var centered: bool = true
	if click_requires_centered_stick:
		centered = stick.length() <= deadzone

	_pressed[base + Action.TRIGGER] = pinch_pressed
	_pressed[base + Action.TRIGGER_CLICK] = pinch_pressed and centered
	_pressed[base + Action.GRIP] = grip_pressed
	_pressed[base + Action.GRIP_CLICK] = grip_pressed and centered
	_pressed[base + Action.STICK_CLICK] = stick_click
	_pressed[base + Action.AX] = ax
	_pressed[base + Action.BY] = by
	_pressed[base + Action.MENU] = menu
	_stick[h] = stick

	var step: float = 1.0
	if strength_ramp_sec > 0.0:
		step = maxf(dt, 0.0) / strength_ramp_sec
	for i: int in range(ACTION_COUNT):
		var target: float = 1.0 if _pressed[base + i] else 0.0
		_strength[base + i] = move_toward(_strength[base + i], target, step)


func is_pressed(hand: int, action: Action) -> bool:
	var idx: int = _index(hand, action)
	return false if idx < 0 else _pressed[idx]


func just_pressed(hand: int, action: Action) -> bool:
	var idx: int = _index(hand, action)
	return false if idx < 0 else (_pressed[idx] and not _previous[idx])


func just_released(hand: int, action: Action) -> bool:
	var idx: int = _index(hand, action)
	return false if idx < 0 else (_previous[idx] and not _pressed[idx])


## 0..1, ramping linearly over `strength_ramp_sec` in both directions.
func get_strength(hand: int, action: Action) -> float:
	var idx: int = _index(hand, action)
	return 0.0 if idx < 0 else _strength[idx]


## Deadzoned + renormalized stick, magnitude clamped to 1.0.
func get_stick(hand: int) -> Vector2:
	var h: int = _normalize_hand(hand)
	if h < 0:
		return Vector2.ZERO
	var raw: Vector2 = _stick[h]
	var magnitude: float = raw.length()
	if magnitude <= deadzone:
		return Vector2.ZERO
	var scaled: float = (magnitude - deadzone) / maxf(1.0 - deadzone, 0.0001)
	return raw / magnitude * clampf(scaled, 0.0, 1.0)


## Bit i is set when Action i is pressed.
func get_button_mask(hand: int) -> int:
	var h: int = _normalize_hand(hand)
	if h < 0:
		return 0
	var mask: int = 0
	var base: int = h * ACTION_COUNT
	for i: int in range(ACTION_COUNT):
		if _pressed[base + i]:
			mask |= 1 << i
	return mask


func reset_hand(hand: int) -> void:
	var h: int = _normalize_hand(hand)
	if h < 0:
		return
	var base: int = h * ACTION_COUNT
	for i: int in range(ACTION_COUNT):
		_pressed[base + i] = false
		_previous[base + i] = false
		_strength[base + i] = 0.0
	_stick[h] = Vector2.ZERO


func reset_all() -> void:
	_pressed.clear()
	_previous.clear()
	_strength.clear()
	_stick.clear()
	for i: int in range(HAND_COUNT * ACTION_COUNT):
		_pressed.append(false)
		_previous.append(false)
		_strength.append(0.0)
	for i: int in range(HAND_COUNT):
		_stick.append(Vector2.ZERO)


func _normalize_hand(hand: int) -> int:
	return hand if hand >= 0 and hand < HAND_COUNT else -1


func _index(hand: int, action: Action) -> int:
	var h: int = _normalize_hand(hand)
	if h < 0:
		return -1
	var a: int = int(action)
	if a < 0 or a >= ACTION_COUNT:
		return -1
	return h * ACTION_COUNT + a
