class_name VisionOSMotion extends RefCounted
## Motion utilities for the spatial UI.
##
## Every animation in the workspace goes through this class so a single
## switch (reduced_motion) can calm the whole interface down for users who
## ask the OS for less motion. Uses only Godot 4 Tween.
##
## Usage:
##   VisionOSMotion.reduced_motion = true
##   var tween := VisionOSMotion.spring_to(card, "position:y", 1.2)

static var reduced_motion: bool = false

# --- PICO motion duration tokens (ms) ---------------------------------------
## Small feedback/reminder animations: < 300 ms (fast easing).
const PICO_FEEDBACK_MS: int = 300
## Large/framework transitions: 300–800 ms (gentle easing).
const PICO_TRANSITION_MIN_MS: int = 300
const PICO_TRANSITION_MAX_MS: int = 800
## Reduced-motion override for large transitions (short or zero).
const PICO_REDUCED_MS: int = 120
## Asymmetric hover timing (Meta Horizon OS eyes guidance): fast in, slower out.
const HOVER_IN_SEC: float = 0.07
const HOVER_OUT_SEC: float = 0.14

const _META_BASE_Y := "_visionos_motion_base_y"
const _META_TWEEN_PREFIX := "_visionos_motion_tween_"


static func _duration(standard: float) -> float:
	## Respects reduced_motion: short durations (PICO_REDUCED_MS ≈ 120 ms) for feedback,
	## zero/near-zero for large transitions to avoid vestibular discomfort.
	if reduced_motion:
		# If standard is a large transition (≥ 300 ms), use reduced token; else use short feedback.
		return PICO_REDUCED_MS / 1000.0 if standard >= 0.3 else 0.12
	return standard


## Public helper for UI code that creates its own tween: returns the duration to
## use, or 0.0 when reduced motion asks for an instant state change.
static func anim_sec(standard: float) -> float:
	if reduced_motion:
		return 0.0
	return maxf(standard, 0.0)


## Returns a duration in seconds for a PICO motion kind.
## kind: "feedback" (small, <300 ms), "transition" (large, 300–800 ms), "reduced" (accessibility).
static func pico_duration_sec(kind: String) -> float:
	match kind.to_lower():
		"feedback": return PICO_FEEDBACK_MS / 1000.0
		"transition": return PICO_TRANSITION_MAX_MS / 1000.0
		"reduced": return PICO_REDUCED_MS / 1000.0
		_: return PICO_FEEDBACK_MS / 1000.0


static func _kill_previous_tween(node: Node, key: String) -> void:
	if node == null:
		return
	var meta_key := _META_TWEEN_PREFIX + key
	if node.has_meta(meta_key):
		var old_tween: Tween = node.get_meta(meta_key, null) as Tween
		if old_tween != null and old_tween.is_valid():
			old_tween.kill()
		node.remove_meta(meta_key)


static func spring_to(node: Node, property: String, target: Variant, duration: float = 0.28) -> Tween:
	if node == null or property.is_empty():
		return null
	if not node.is_inside_tree():
		node.set(property, target)
		return null
	_kill_previous_tween(node, "spring_" + property)
	if reduced_motion:
		# Comfort first: reduced motion snaps to the target instead of moving.
		node.set(property, target)
		return null
	var t := node.create_tween()
	node.set_meta(_META_TWEEN_PREFIX + "spring_" + property, t)
	# No overshoot: visionOS / Meta / PICO guidance favors calm, predictable UI
	# motion (TRANS_BACK overshoot can feel jarring in the headset).
	t.set_trans(Tween.TRANS_CUBIC)
	t.set_ease(Tween.EASE_OUT)
	t.tween_property(node, NodePath(property), target, duration)
	return t


static func fade_in(node: CanvasItem, duration: float = 0.2) -> Tween:
	if node == null:
		return null
	if not node.is_inside_tree():
		node.modulate.a = 1.0
		return null
	_kill_previous_tween(node, "fade")
	var target_alpha := 1.0
	node.modulate.a = 0.0
	node.visible = true
	var d := _duration(duration)
	var t := node.create_tween()
	node.set_meta(_META_TWEEN_PREFIX + "fade", t)
	t.set_trans(Tween.TRANS_CUBIC)
	t.set_ease(Tween.EASE_OUT)
	t.tween_property(node, "modulate:a", target_alpha, d)
	return t


static func fade_out(node: CanvasItem, duration: float = 0.2) -> Tween:
	if node == null:
		return null
	if not node.is_inside_tree():
		node.modulate.a = 0.0
		return null
	_kill_previous_tween(node, "fade")
	var d := _duration(duration)
	var t := node.create_tween()
	node.set_meta(_META_TWEEN_PREFIX + "fade", t)
	t.set_trans(Tween.TRANS_CUBIC)
	t.set_ease(Tween.EASE_OUT)
	t.tween_property(node, "modulate:a", 0.0, d)
	return t


static func elevate(node: Node3D, amount: float, duration: float = 0.2) -> Tween:
	if node == null:
		return null
	if not node.is_inside_tree():
		var base: float = float(node.get_meta(_META_BASE_Y)) if node.has_meta(_META_BASE_Y) else node.position.y
		node.position.y = base + amount
		if amount == 0.0:
			if node.has_meta(_META_BASE_Y):
				node.remove_meta(_META_BASE_Y)
		else:
			node.set_meta(_META_BASE_Y, base)
		return null
	if reduced_motion:
		# Do not translate surfaces under reduced motion; restore resting height.
		if node.has_meta(_META_BASE_Y):
			node.position.y = float(node.get_meta(_META_BASE_Y))
			node.remove_meta(_META_BASE_Y)
		return null
	var base: float = float(node.get_meta(_META_BASE_Y)) if node.has_meta(_META_BASE_Y) else node.position.y
	node.set_meta(_META_BASE_Y, base)
	_kill_previous_tween(node, "elevate")
	var target_y: float = base + amount
	var d := _duration(duration)
	var t := node.create_tween()
	node.set_meta(_META_TWEEN_PREFIX + "elevate", t)
	t.set_trans(Tween.TRANS_CUBIC)
	t.set_ease(Tween.EASE_OUT)
	t.tween_property(node, "position:y", target_y, d)
	if amount == 0.0:
		t.tween_callback(func():
			if is_instance_valid(node) and node.has_meta(_META_BASE_Y):
				node.remove_meta(_META_BASE_Y)
		)
	return t
