class_name PicoCaptionCard
extends Node3D
## PICO Caption Card: spatial, non-interactive 3D subtitle card.
##
## Spec (PICO UX guidelines for spatial captions):
##   - ~0.56 m x 0.135 m physical size (PANEL_SIZE);
##   - positioned ~1.35-1.5 m in front of camera, slightly below FOV center;
##   - faces camera (billboard), no collider (no ray blocking);
##   - uses SubViewport + QuadMesh + StandardMaterial3D unshaded;
##   - contains PicoCaptionOverlay inside the viewport;
##   - viewport UPDATE_DISABLED when hidden, UPDATE_ALWAYS when visible;
##   - no input handling (handle_input_locally = false).
##
## The integrator (workspace.gd) instantiates this card, optionally calls
## set_anchor(camera) to specify the tracking camera, and calls show_caption()
## when transcript/STT produces text.

const PANEL_SIZE := Vector2(0.56, 0.135)
const PIXEL_SIZE := Vector2i(1120, 270)
const ANCHOR_DISTANCE_M := 1.4
const ANCHOR_DOWN_OFFSET_M := 0.16
const ANCHOR_TO_CAM_OFFSET_M := 0.0

var _anchor: Camera3D = null
var _viewport: SubViewport = null
var _surface: MeshInstance3D = null
var _overlay: Control = null
var _built: bool = false


func _init() -> void:
	name = "PicoCaptionCard"
	visible = false
	set_process(false)
	process_mode = Node.PROCESS_MODE_INHERIT


func set_anchor(camera: Camera3D) -> void:
	_anchor = camera


func _ready() -> void:
	_build()
	visible = false
	_sync_active(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _built:
		_sync_active(is_visible_in_tree())


func _build() -> void:
	if _built:
		return
	_built = true

	# SubViewport for 2D caption rendering
	_viewport = SubViewport.new()
	_viewport.name = "CaptionViewport"
	_viewport.size = PIXEL_SIZE
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = false
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	# PicoCaptionOverlay inside the viewport
	const OverlayScript = preload("res://scripts/ui/pico_caption_overlay.gd")
	_overlay = OverlayScript.new()
	_overlay.name = "CaptionOverlay"
	_viewport.add_child(_overlay)

	# 3D surface: QuadMesh with viewport texture
	_surface = MeshInstance3D.new()
	_surface.name = "CaptionSurface"
	var quad := QuadMesh.new()
	quad.size = PANEL_SIZE
	_surface.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _viewport.get_texture()
	_surface.material_override = mat
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_surface)

	# No collider - captions must not block rays/pokes


# --- Public API --------------------------------------------------------------

## Shows caption text via the internal overlay.
## options: same as PicoCaptionOverlay.show_caption()
func show_caption(text: String, options: Dictionary = {}) -> void:
	_build()
	if _overlay != null:
		_overlay.show_caption(text, options)
	visible = true
	_sync_active(true)
	_update_pose()


## Hides the caption card and its overlay.
func dismiss() -> void:
	if _overlay != null:
		_overlay.dismiss()
	visible = false
	_sync_active(false)


func is_showing() -> bool:
	return visible and _overlay != null and _overlay.is_caption_visible()


func set_captions_enabled(enabled: bool) -> void:
	if _overlay != null:
		_overlay.set_captions_enabled(enabled)
	if not enabled:
		dismiss()


func is_captions_enabled() -> bool:
	return _overlay != null and _overlay.is_captions_enabled()


func set_font_scale(scale: float) -> void:
	if _overlay != null:
		_overlay.set_font_scale(scale)


func get_overlay() -> Control:
	return _overlay


## Test hook: advances the overlay timer without waiting real time.
## If the overlay closes, hides this card and disables viewport.
func advance_for_test(delta: float) -> void:
	if _overlay != null:
		_overlay.advance_for_test(delta)
	if not is_showing():
		visible = false
		_sync_active(false)


# --- Internals ---------------------------------------------------------------

func _process(_delta: float) -> void:
	if not visible:
		return
	_update_pose()


func _update_pose() -> void:
	if not is_inside_tree():
		return

	var cam: Camera3D = _anchor
	if cam == null or not is_instance_valid(cam):
		cam = get_viewport().get_camera_3d() if get_viewport() != null else null

	if cam == null or not is_instance_valid(cam):
		# Fallback: place in front of world origin
		global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.4, -ANCHOR_DISTANCE_M))
		return

	var cam_pos: Vector3 = cam.global_position
	var cam_basis: Basis = cam.global_basis

	# Position: slightly below camera center, at comfortable distance
	var flat_forward: Vector3 = Vector3(cam_basis.z.x, 0.0, cam_basis.z.z)
	if flat_forward.length_squared() < 0.0001:
		flat_forward = Vector3(0.0, 0.0, -1.0)
	flat_forward = flat_forward.normalized()

	var card_pos: Vector3 = cam_pos + flat_forward * ANCHOR_DISTANCE_M + Vector3(0.0, -ANCHOR_DOWN_OFFSET_M, 0.0)

	# Face camera (billboard)
	var look_dir: Vector3 = card_pos - cam_pos
	if look_dir.length_squared() < 0.0001:
		look_dir = flat_forward
	var facing_basis := Basis.looking_at(look_dir.normalized(), Vector3.UP)
	global_transform = Transform3D(facing_basis, card_pos)


func _sync_active(active: bool) -> void:
	set_process(active)
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _surface != null and is_instance_valid(_surface):
		_surface.visible = active