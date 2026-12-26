extends Node3D
## Spatial affordance pill: a floating capsule that tells the user that an
## object can be moved.
##
## The pill appears ONLY when the user commits to the object:
##
##   1. DWELL      : the pointer hovers it continuously for DWELL_SECONDS
##   2. PROXIMITY  : a controller/hand comes closer than PROXIMITY_DISTANCE
##   3. GRIP       : the grip button is held while pointing at it
##
## The same rule applies to every spatial object (panels, orb, carousel
## cards), so the pill script owns the detection and the hosts only set the
## label / accent and the dragging state.
##
## Motion (visionOS style):
##
##   * showing   -> fade in + a small lift (VisionOSMotion.elevate)
##   * hiding    -> fade out, the pill settles back to its anchor
##   * hovering  -> the pill grows a bit and its border brightens
##
## The fade is applied to the 3D material and to the Label3D because
## VisionOSMotion.fade_in / fade_out work on CanvasItem and this pill is a
## pure Node3D; it keeps the same easing and the same reduced-motion budget.

const DWELL_SECONDS := 1.2
const PROXIMITY_DISTANCE := 0.38
const RAY_LENGTH := 10.0

# Preloaded (not referenced by global class name) so the script also parses in
# a headless run without the editor's class cache.
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")

## Height (meters) the pill rises while it is on screen.
const ELEVATION_AMOUNT := 0.012
## Duration (seconds) of the show / hide transitions.
const FADE_DURATION := 0.2
const ELEVATE_DURATION := 0.24
## Scale applied to the pill while the pointer rests on it.
const HOVER_SCALE := 1.02
const HOVER_DURATION := 0.28
## How much of the border is brightened while hovering.
const HOVER_BORDER_BOOST := 0.35
## Multiplier applied to the label while hovering.
const HOVER_LABEL_BOOST := 1.2
## Understated visionOS smoked-glass pill colors (idle -> hover -> dragging).
const IDLE_COLOR := Color(0.95, 0.97, 1.0, 0.55)
const HOVER_COLOR := Color(1.0, 1.0, 1.0, 0.88)
const DRAGGING_COLOR := Color(1.0, 1.0, 1.0, 1.0)
## Color used while the host is dragging the object.
const DRAG_COLOR := Color(1.0, 1.0, 1.0, 1.0)
## Reduced motion budget, same value VisionOSMotion uses.
const REDUCED_MOTION_DURATION := 0.12

# Internal meta key used by VisionOSMotion to remember the resting height.
const _ELEVATION_BASE_META := "_visionos_motion_base_y"
const _ELEVATION_TWEEN_META := "_visionos_motion_tween_elevate"

@export var label_text := "MOVER"
@export var target_path: NodePath
@export var hover_collider_path: NodePath
@export var accent_color := IDLE_COLOR

var _dwell := 0.0
var _hovered := false
var _near := false
var _gripping := false
var _dragging := false

# Motion state
var _shown := false
var _fade_alpha := 0.0
var _hover_mix := 0.0
var _base_y := 0.0

var _label: Label3D
var _background: MeshInstance3D
var _material: StandardMaterial3D
var _target: Node3D
var _collider: Area3D
var _xr: XRManagerScript
var _label_tint := Color(1.0, 1.0, 1.0, 1.0)
var _fade_tween: Tween
var _hover_tween: Tween

static var _capsule_texture: ImageTexture = null


func _ready() -> void:
	_label = get_node_or_null("Label") as Label3D
	_background = get_node_or_null("Background") as MeshInstance3D
	_target = get_node_or_null(target_path) as Node3D
	if _target == null:
		_target = get_parent() as Node3D
	_collider = get_node_or_null(hover_collider_path) as Area3D
	_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript

	_base_y = position.y

	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.albedo_texture = _get_capsule_texture()
	_material.albedo_color = accent_color
	if _background != null:
		_background.material_override = _material

	if _label != null:
		_label_tint = _label.modulate

	set_label(label_text)
	_fade_alpha = 0.0
	_apply_appearance()
	visible = false


func _process(delta: float) -> void:
	var interaction := _check_pointer_interaction()
	var hovering: bool = bool(interaction["hovering"])
	var gripping: bool = bool(interaction["gripping"])

	if hovering != _hovered:
		_hovered = hovering
		_apply_hover()

	_gripping = gripping

	if _hovered:
		_dwell += delta
	else:
		_dwell = 0.0

	_near = _is_near()

	var dwell_done := _dwell >= DWELL_SECONDS
	var should_show := dwell_done or _near or _gripping or _dragging
	if should_show != _shown:
		_shown = should_show
		if should_show:
			_show_pill()
		else:
			_hide_pill()

	if visible and _label != null:
		_label.text = label_text


# --- Detection -------------------------------------------------------------

## Checks hover and grip in a single pass to minimize physics raycasts per frame.
func _check_pointer_interaction() -> Dictionary:
	if _collider == null or _xr == null:
		return {"hovering": false, "gripping": false}
	var hovering := false
	var gripping := false
	for hand: int in [0, 1]:
		var ray := _controller_ray(hand)
		if ray.is_empty():
			continue
		if not XRManagerScript.ray_hit(get_world_3d(), ray["from"], ray["to"], _collider).is_empty():
			hovering = true
			if _xr.is_grip_pressed(hand):
				gripping = true
			break
	return {"hovering": hovering, "gripping": gripping}


func _is_hovering() -> bool:
	return _hovered


func _is_near() -> bool:
	if _target == null or _xr == null:
		return false
	var target_pos := _target.global_position
	var threshold_sq := PROXIMITY_DISTANCE * PROXIMITY_DISTANCE
	for hand: int in [0, 1]:
		var origin := _xr.get_aim_origin(hand)
		if origin == Vector3.ZERO:
			continue
		if origin.distance_squared_to(target_pos) < threshold_sq:
			return true
	return false


func _is_gripping() -> bool:
	return _gripping


## Aim ray of a hand, or an empty Dictionary when that hand has no pose yet.
func _controller_ray(hand: int) -> Dictionary:
	if _xr == null:
		return {}
	var origin := _xr.get_aim_origin(hand)
	var direction := _xr.get_aim_direction(hand)
	if origin == Vector3.ZERO or direction == Vector3.ZERO:
		return {}
	return {"from": origin, "to": origin + direction * RAY_LENGTH}


# --- Motion ----------------------------------------------------------------

## Shows the pill: sets visible, starts a fade-in and lifts it.
func _show_pill() -> void:
	visible = true
	_start_fade(1.0)
	set_meta(_ELEVATION_BASE_META, _base_y)
	VisionOSMotionScript.elevate(self, ELEVATION_AMOUNT, ELEVATE_DURATION)


## Hides the pill: starts a fade-out and settles the pill back down.
func _hide_pill() -> void:
	_start_fade(0.0)
	set_meta(_ELEVATION_BASE_META, _base_y)
	VisionOSMotionScript.elevate(self, 0.0, ELEVATE_DURATION)


## Applies the hover state: scale spring and tint animation.
func _apply_hover() -> void:
	var target_scale := Vector3.ONE * (HOVER_SCALE if _hovered else 1.0)
	VisionOSMotionScript.spring_to(self, "scale", target_scale, HOVER_DURATION)
	_start_hover_mix(1.0 if _hovered else 0.0)


## Starts a fade toward the given alpha (0..1).
func _start_fade(target_alpha: float) -> void:
	if _fade_tween != null and _fade_tween.is_valid():
		_fade_tween.kill()
	_fade_tween = null

	if not is_inside_tree():
		_set_fade_alpha(target_alpha)
		return

	var duration := REDUCED_MOTION_DURATION if VisionOSMotionScript.reduced_motion else FADE_DURATION
	var tween := create_tween()
	_fade_tween = tween

	if VisionOSMotionScript.reduced_motion:
		tween.set_trans(Tween.TRANS_LINEAR)
		tween.set_ease(Tween.EASE_IN_OUT)
	else:
		tween.set_trans(Tween.TRANS_CUBIC)
		tween.set_ease(Tween.EASE_OUT)

	tween.tween_method(Callable(self, "_set_fade_alpha"), _fade_alpha, target_alpha, duration)

	if target_alpha <= 0.0:
		tween.tween_callback(Callable(self, "_on_fade_out_finished"))


## Callback that hides the pill once it is fully faded out.
func _on_fade_out_finished() -> void:
	if not _shown:
		visible = false


## Animation setter for the fade alpha.
func _set_fade_alpha(value: float) -> void:
	_fade_alpha = clampf(value, 0.0, 1.0)
	_apply_appearance()


## Starts an animation for the hover mix (brightness) factor.
func _start_hover_mix(target: float) -> void:
	if _hover_tween != null and _hover_tween.is_valid():
		_hover_tween.kill()
	_hover_tween = null

	if not is_inside_tree():
		_set_hover_mix(target)
		return

	var duration := REDUCED_MOTION_DURATION if VisionOSMotionScript.reduced_motion else HOVER_DURATION
	var tween := create_tween()
	_hover_tween = tween

	tween.set_trans(Tween.TRANS_CUBIC)
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_method(Callable(self, "_set_hover_mix"), _hover_mix, target, duration)


## Animation setter for the hover brighten mix.
func _set_hover_mix(value: float) -> void:
	_hover_mix = clampf(value, 0.0, 1.0)
	_apply_appearance()


## Applies the current appearance: drag/accent color, fade alpha and hover
## brighten to the material and to the label. Single source of truth.
func _apply_appearance() -> void:
	if _material != null:
		var base: Color = DRAG_COLOR if _dragging else accent_color
		var hover_target: Color = DRAGGING_COLOR if _dragging else HOVER_COLOR
		var lit: Color = base.lerp(hover_target, clampf(_hover_mix, 0.0, 1.0))
		_material.albedo_color = Color(lit.r, lit.g, lit.b, lit.a * _fade_alpha)

	if _label != null:
		var boost := lerpf(1.0, HOVER_LABEL_BOOST, _hover_mix)
		_label.modulate = Color(
			_label_tint.r * boost,
			_label_tint.g * boost,
			_label_tint.b * boost,
			_label_tint.a * _fade_alpha
		)


# --- Public API ------------------------------------------------------------

func set_label(text: String) -> void:
	label_text = text
	if _label != null:
		_label.text = text


func set_accent(color: Color) -> void:
	accent_color = color
	_apply_appearance()


## True while the pill is on screen.
func is_affordance_visible() -> bool:
	return visible


## 0..1 progress of the hover dwell.
func get_dwell_progress() -> float:
	return clampf(_dwell / DWELL_SECONDS, 0.0, 1.0)


func set_dragging(value: bool) -> void:
	_dragging = value
	_apply_appearance()


# --- Capsule texture -------------------------------------------------------

## A rounded capsule (pill) mask: white border, dark fill, transparent
## outside. Built once and shared by every pill.
static func _get_capsule_texture() -> ImageTexture:
	if _capsule_texture != null:
		return _capsule_texture
	var width := 256
	var height := 64
	var img := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	var radius := float(height) * 0.5
	var half := Vector2(float(width) * 0.5, float(height) * 0.5)
	var inner := half - Vector2(radius, radius)
	for y in height:
		for x in width:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - half
			var d := Vector2(maxf(absf(p.x) - inner.x, 0.0), maxf(absf(p.y) - inner.y, 0.0)).length() - radius
			var alpha := clampf(0.5 - d, 0.0, 1.0)
			var border := absf(d) < 2.0
			var rgb := Color(1.0, 1.0, 1.0) if border else Color(0.10, 0.11, 0.14)
			img.set_pixel(x, y, Color(rgb.r, rgb.g, rgb.b, alpha))
	_capsule_texture = ImageTexture.create_from_image(img)
	return _capsule_texture
