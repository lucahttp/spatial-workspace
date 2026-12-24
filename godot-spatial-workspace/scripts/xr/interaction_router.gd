class_name SpatialInteractionRouter
extends RefCounted
## Single per-frame interaction & gesture intent router for the visionOS
## spatial desktop.
##
## Centralizes:
##   1. Bare-hand vs controller pointer/grab eligibility (point-to-arm pointer,
##      rest-zone and overlap gating, user-input-wins tracking).
##   2. Translation of confirmed hand template poses (XRHandPoseLibrary) and
##      body-relative poses (XRHandBodyPoseDetector) into high-level desktop
##      intents with confidence thresholds, drag suppression, and cooldowns.
##
## Pure RefCounted logic so it can be unit-tested headless without an XR runtime.

const DEFAULT_MIN_CONFIDENCE := 0.78
const DEFAULT_COOLDOWN_MS := 1600

## PICO OS 6 InteractionKind parity (Godot/OpenXR on PICO 4 Ultra / OS 5):
## describes HOW an interaction was triggered, so the same gesture can mean
## "pinch to move" vs "poke to rotate" without duplicating detectors.
enum InteractionKind {
	UNKNOWN,
	DIRECT_PINCH,
	POKE,
	GAZE_PINCH,
	RAY_BASED_PINCH,
	POINTER,
}

const INTERACTION_KIND_NAMES := {
	InteractionKind.UNKNOWN: "unknown",
	InteractionKind.DIRECT_PINCH: "direct_pinch",
	InteractionKind.POKE: "poke",
	InteractionKind.GAZE_PINCH: "gaze_pinch",
	InteractionKind.RAY_BASED_PINCH: "ray_based_pinch",
	InteractionKind.POINTER: "pointer",
}


static func interaction_kind_name(kind: int) -> String:
	return String(INTERACTION_KIND_NAMES.get(kind, "unknown"))


## Resolves the active InteractionKind from per-hand state. PICO 4 Ultra has no
## eye tracking, so GazePinch is never produced in runtime (kept in the enum
## for PICO OS 6 API parity / desktop mouse if ever mapped).
static func resolve_interaction_kind(
	pinch_pressed: bool,
	index_extended: bool,
	direct_mode: bool,
	near_field_active: bool,
	controller_active: bool
) -> int:
	if controller_active:
		return InteractionKind.RAY_BASED_PINCH
	if pinch_pressed:
		return InteractionKind.DIRECT_PINCH if direct_mode else InteractionKind.RAY_BASED_PINCH
	if index_extended or near_field_active:
		return InteractionKind.POKE
	return InteractionKind.UNKNOWN

## Template pose name -> desktop intent action id.
const DEFAULT_TEMPLATE_BINDINGS := {
	"victory": "toggle_voice",
	"thumbs_up": "confirm_action",
	"thumbs_down": "undo_spatial",
	"stop": "pause_or_dismiss",
}

## Body-relative pose name (on phase == "started") -> desktop intent action id.
const DEFAULT_BODY_POSE_BINDINGS := {
	"hand_up": "toggle_launcher",
}

var enabled: bool = true
var min_confidence: float = DEFAULT_MIN_CONFIDENCE
var cooldown_ms: int = DEFAULT_COOLDOWN_MS
var template_bindings: Dictionary = DEFAULT_TEMPLATE_BINDINGS.duplicate()
var body_pose_bindings: Dictionary = DEFAULT_BODY_POSE_BINDINGS.duplicate()

var _last_intent_time_ms: Dictionary = {}
var _last_intent: Dictionary = {}
var _user_manipulating: bool = false
var _last_user_input_ms: int = 0
var _active_hand_intent: Array[String] = ["idle", "idle"]
var _palm_menu_active: Array[bool] = [false, false]


## Tracks whether a hand currently has an open palm menu above it. While true,
## the "stop" template pose is suppressed so an open palm-up never fires a
## false pause_or_dismiss abort.
func set_palm_menu_active(hand: int, active: bool) -> void:
	if hand < 0 or hand > 1:
		return
	_palm_menu_active[hand] = active


func is_palm_menu_active(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	return _palm_menu_active[hand]


## Classifies one hand's current interaction intent for UI/agents/diagnostics.
## Possible intents: "rest", "occluded", "grabbing", "pointing", "idle".
func evaluate_hand_intent(
	hand: int,
	in_rest_zone: bool,
	occluded: bool,
	holding_object: bool,
	bare_hand: bool,
	pointer_armed: bool,
	controller_active: bool
) -> String:
	var intent := "idle"
	if occluded:
		intent = "occluded"
	elif holding_object:
		intent = "grabbing"
	elif in_rest_zone:
		intent = "rest"
	elif (bare_hand and pointer_armed) or (not bare_hand and controller_active):
		intent = "pointing"
	if hand >= 0 and hand < _active_hand_intent.size():
		_active_hand_intent[hand] = intent
	_user_manipulating = (_active_hand_intent[0] == "grabbing") or (_active_hand_intent[1] == "grabbing")
	if intent == "grabbing" or intent == "pointing":
		_last_user_input_ms = Time.get_ticks_msec()
	return intent


## Returns true when [param hand] is allowed to trigger a pointer click
## (bare hand requires armed pointing pose; rest-zone and occluded hands cannot click).
func can_trigger_pointer_click(
	bare_hand: bool,
	pointer_armed: bool,
	in_rest_zone: bool,
	occluded: bool,
	has_valid_aim: bool
) -> bool:
	if not has_valid_aim or in_rest_zone or occluded:
		return false
	if bare_hand:
		return pointer_armed
	return true


## Returns true when [param hand] is eligible to claim a grab (rest-zone and
## occluded hands are rejected; bare-hand GrabBar grab does NOT require pointing).
func can_claim_grab(in_rest_zone: bool, occluded: bool, has_valid_aim: bool) -> bool:
	return has_valid_aim and not in_rest_zone and not occluded


## Routes a confirmed template pose from XRHandPoseLibrary into a workspace
## intent dictionary: {"acted": bool, "intent": String, "source": "template", ...}.
func route_template_pose(
	hand: int,
	template_name: String,
	confidence: float,
	is_manipulating: bool = false,
	now_ms: int = -1
) -> Dictionary:
	if not enabled or template_name.is_empty():
		return {"acted": false, "reason": "disabled_or_empty"}
	if template_name == "stop" and is_palm_menu_active(hand):
		return {"acted": false, "reason": "palm_menu_active", "intent": "pause_or_dismiss"}
	if is_manipulating or _user_manipulating:
		return {"acted": false, "reason": "manipulating"}
	if confidence < min_confidence:
		return {"acted": false, "reason": "low_confidence"}
	var intent: String = String(template_bindings.get(template_name, ""))
	if intent.is_empty():
		return {"acted": false, "reason": "unmapped"}
	return _try_emit_intent(intent, "template", hand, template_name, confidence, now_ms)


## Routes a body-relative pose event from XRHandBodyPoseDetector into a
## workspace intent dictionary. Only triggers on phase == "started".
func route_body_pose(
	hand: int,
	pose_name: String,
	phase: String,
	info: Dictionary = {},
	is_manipulating: bool = false,
	now_ms: int = -1
) -> Dictionary:
	if not enabled or pose_name.is_empty():
		return {"acted": false, "reason": "disabled_or_empty"}
	if phase != "started":
		return {"acted": false, "reason": "phase_ignored"}
	if pose_name == "hand_up" and is_palm_menu_active(hand):
		return {"acted": false, "reason": "palm_menu_active", "intent": "toggle_launcher"}
	if is_manipulating or _user_manipulating:
		return {"acted": false, "reason": "manipulating"}
	var intent: String = String(body_pose_bindings.get(pose_name, ""))
	if intent.is_empty():
		return {"acted": false, "reason": "unmapped"}
	var conf: float = float(info.get("confidence", 1.0))
	if conf < 0.65:
		return {"acted": false, "reason": "low_confidence"}
	return _try_emit_intent(intent, "body_pose", hand, pose_name, conf, now_ms)


func _try_emit_intent(
	intent: String,
	source: String,
	hand: int,
	gesture_name: String,
	confidence: float,
	now_ms: int
) -> Dictionary:
	var t_ms: int = now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var prev_ms: int = int(_last_intent_time_ms.get(intent, -1000000))
	if t_ms - prev_ms < cooldown_ms:
		return {"acted": false, "reason": "cooldown", "intent": intent}
	_last_intent_time_ms[intent] = t_ms
	_last_user_input_ms = t_ms
	var rec := {
		"acted": true,
		"intent": intent,
		"source": source,
		"hand": hand,
		"gesture": gesture_name,
		"confidence": confidence,
		"timestamp_ms": t_ms,
	}
	_last_intent = rec
	return rec


func set_user_manipulating(active: bool) -> void:
	_user_manipulating = active
	if active:
		_last_user_input_ms = Time.get_ticks_msec()


## True while the user is actively grabbing/manipulating an object (used by
## agents/safety gates so user input always wins over autonomous actions).
func is_user_manipulating() -> bool:
	return _user_manipulating


func get_last_user_input_ms() -> int:
	return _last_user_input_ms


func get_hand_intent(hand: int) -> String:
	if hand < 0 or hand >= _active_hand_intent.size():
		return "idle"
	return _active_hand_intent[hand]


func get_last_intent() -> Dictionary:
	return _last_intent.duplicate()


func reset_cooldowns() -> void:
	_last_intent_time_ms.clear()
	_last_intent.clear()
