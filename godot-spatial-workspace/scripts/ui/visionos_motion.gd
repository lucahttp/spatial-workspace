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

const _META_BASE_Y := "_visionos_motion_base_y"
const _META_TWEEN_PREFIX := "_visionos_motion_tween_"


static func _duration(standard: float) -> float:
	return 0.12 if reduced_motion else standard


static func _kill_previous_tween(node: Node, key: String) -> void:
	if node == null:
		return
	var meta_key := _META_TWEEN_PREFIX + key
	if node.has_meta(meta_key):
		var old_tween: Tween = node.get_meta(meta_key) as Tween
		if old_tween != null and old_tween.is_valid():
			old_tween.kill()
		node.set_meta(meta_key, null)


static func spring_to(node: Node, property: String, target: Variant, duration: float = 0.28) -> Tween:
	if node == null or property.is_empty():
		return null
	if not node.is_inside_tree():
		node.set(property, target)
		return null
	_kill_previous_tween(node, "spring_" + property)
	var t := node.create_tween()
	node.set_meta(_META_TWEEN_PREFIX + "spring_" + property, t)
	if reduced_motion:
		t.set_trans(Tween.TRANS_LINEAR)
		t.set_ease(Tween.EASE_IN_OUT)
		t.tween_property(node, NodePath(property), target, 0.12)
	else:
		t.set_trans(Tween.TRANS_BACK)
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
		var base: float = node.get_meta(_META_BASE_Y, node.position.y)
		node.position.y = base + amount
		if amount == 0.0:
			node.set_meta(_META_BASE_Y, null)
		else:
			node.set_meta(_META_BASE_Y, base)
		return null
	var base: float = node.get_meta(_META_BASE_Y, node.position.y)
	node.set_meta(_META_BASE_Y, base)
	_kill_previous_tween(node, "elevate")
	var target_y: float = base + amount
	var d := _duration(duration)
	var t := node.create_tween()
	node.set_meta(_META_TWEEN_PREFIX + "elevate", t)
	if reduced_motion:
		t.set_trans(Tween.TRANS_LINEAR)
		t.set_ease(Tween.EASE_IN_OUT)
	else:
		t.set_trans(Tween.TRANS_CUBIC)
		t.set_ease(Tween.EASE_OUT)
	t.tween_property(node, "position:y", target_y, d)
	if amount == 0.0:
		t.tween_callback(func():
			node.set_meta(_META_BASE_Y, null)
		)
	return t
