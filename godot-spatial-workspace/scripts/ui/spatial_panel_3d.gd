extends Node3D
## A spatial panel: a QuadMesh textured with a SubViewport, plus the
## visionOS-style floating bottom bar.
##
## Interaction model (same contract as the WebXR port):
##
##   GRIP    -> grab the panel and move it in 3D
##   TRIGGER -> activate the 2D Controls inside the SubViewport
##
## Bimanual manipulation: when a second controller grips the same panel, the
## distance between both grips drives the scale and the angle between them
## drives the yaw, exactly like the two-handed handle in the web version.
##
## The drag uses a stable drag plane: the depth of the grip along the ray is
## recorded on grab, so moving the panel never makes the grip "fall off".
##
## The panel also wears the visionOS look and feel:
##
##   * its buttons use VisionOSTheme
##   * hovering or focusing one of them lifts the panel a few millimetres
##   * showing and hiding fades the content in and out
##   * the window traffic lights live in the panel's own SubViewport

signal close_requested()
signal drag_ended()

const GRIP_MIN_DISTANCE := 0.05

# Preloaded (not referenced by global class name) so the script also parses in
# a headless run without the editor's class cache.
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const VisionOSWindowControlsScript := preload("res://scripts/ui/window_controls.gd")

## Accent shared by the buttons and the window traffic lights.
const ACCENT_COLOR := Color("#0ea5e9")
## Height (meters) the panel rises while a control is hovered or focused.
const HOVER_ELEVATION := 0.008
## Scale applied by the resize traffic light.
const RESIZE_SCALE := 1.12

const WINDOW_CONTROLS_MARGIN := 12.0
## Traffic light size in SubViewport pixels. The panel viewport maps 940 px to
## 0.94 m, so 56 px is a ~5.6 cm target: safe to hit with a controller.
const WINDOW_CONTROLS_BUTTON := 56.0
const WINDOW_CONTROLS_HEIGHT := 56.0
const WINDOW_CONTROLS_WIDTH := 184.0

# Internal meta keys used by VisionOSMotion to remember the resting height.
const _ELEVATION_BASE_META := "_visionos_motion_base_y"
const _ELEVATION_TWEEN_META := "_visionos_motion_tween_elevate"

@export var panel_size := Vector2(0.94, 0.58)
@export var surface_path: NodePath
@export var collider_path: NodePath
@export var bottom_bar_path: NodePath
@export var affordance_path: NodePath
@export var viewport_path: NodePath = ^"PanelViewport"
## 2D scene rendered inside the panel. Empty keeps the built-in demo content.
@export var content_scene: PackedScene
## When set, the content shows only that view (used by detached panels).
@export var content_solo_view := ""
@export var snap_to_room_surfaces := true

var _surface: MeshInstance3D
var _collider: Area3D
var _bottom_bar: Node3D
var _xr_manager: XRManagerScript
var _affordance: Node3D

# visionOS integration
var _panel_root: Control
var _content_root: Control
var _bar_root: Control
var _window_controls: VisionOSWindowControlsScript
var _hovered_buttons: Array[Button] = []
var _focused_buttons: Array[Button] = []
var _bound_buttons: Array[Button] = []
var _elevation_amount := 0.0
var _bottom_bar_visible := true
var _panel_visible := true
var _resize_base_scale := Vector3.ZERO
var _visionos_ui_ready := false

var _dragging := false
var _dragging_hand := -1
var _second_hand := -1

# Grab frame: for each gripping hand we keep the depth along the ray and the
# offset between the grip point and the panel origin.
var _depth := {}
var _offset := {}

# Bimanual reference frame
var _bimanual_start_distance := 0.0
var _bimanual_start_angle := 0.0
var _bimanual_start_scale := Vector3.ONE
var _bimanual_start_rotation := 0.0
var _bimanual_mid_offset := Vector3.ZERO


func _ready() -> void:
	_surface = get_node_or_null(surface_path) as MeshInstance3D
	_collider = get_node_or_null(collider_path) as Area3D
	_bottom_bar = get_node_or_null(bottom_bar_path) as Node3D
	_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_affordance = get_node_or_null(affordance_path) as Node3D
	if _surface != null:
		_apply_surface_size()
		_bind_viewport_texture()
	_build_content()
	if _bottom_bar != null:
		var close_btn := _bottom_bar.get_node_or_null("BarViewport/BarRoot/BarRow/CloseButton") as Button
		if close_btn != null:
			close_btn.pressed.connect(request_close)
	_setup_visionos_ui()
	_sync_viewport_update_mode()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_viewport_update_mode()


func _sync_viewport_update_mode() -> void:
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	var mode: SubViewport.UpdateMode = SubViewport.UPDATE_ALWAYS if vis else SubViewport.UPDATE_DISABLED
	var vp := get_node_or_null(viewport_path) as SubViewport
	if vp != null:
		vp.render_target_update_mode = mode
	if _bottom_bar != null:
		var bar_vp := _bottom_bar.get_node_or_null(^"BarViewport") as SubViewport
		if bar_vp != null:
			bar_vp.render_target_update_mode = mode


## Instantiates the 2D content inside the panel viewport when one is set.
func _build_content() -> void:
	if content_scene == null:
		return
	var viewport := get_node_or_null(viewport_path) as SubViewport
	if viewport == null:
		return
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return
	var demo := viewport.get_node_or_null("Demo")
	if demo != null:
		demo.visible = false
	var content := content_scene.instantiate()
	host.add_child(content)
	if content_solo_view != "" and content.has_method("set_solo_view"):
		content.set_solo_view(content_solo_view)


## The ViewportTexture of a hand written .tscn cannot resolve its viewport
## at runtime, so the live texture is bound here.
func _bind_viewport_texture() -> void:
	var viewport := get_node_or_null(viewport_path) as SubViewport
	if viewport == null:
		return
	viewport.msaa_2d = Viewport.MSAA_2X
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var material := _surface.material_override as StandardMaterial3D
	if material == null:
		material = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_surface.material_override = material
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	material.albedo_texture = viewport.get_texture()


func _process(delta: float) -> void:
	if _xr_manager == null:
		return

	if not _dragging:
		# Check if either hand starts gripping the panel
		for hand: int in [0, 1]:
			if _xr_manager.can_claim_grip(hand, self):
				var hit := _hit_on_panel(hand)
				if not hit.is_empty():
					if _xr_manager.claim_grip(hand, self):
						_start_drag(hand, hit)
						break
		return

	# We are dragging. Check active grip states for each hand.
	var hand0_active: bool = _xr_manager.is_grip_pressed(0)
	var hand1_active: bool = _xr_manager.is_grip_pressed(1)

	if _second_hand >= 0:
		# Both hands were engaged.
		var primary_active: bool = hand0_active if _dragging_hand == 0 else hand1_active
		var secondary_active: bool = hand0_active if _second_hand == 0 else hand1_active

		if not primary_active and not secondary_active:
			_end_drag()
			return
		elif not primary_active and secondary_active:
			_transition_to_single(_second_hand)
			_update_single(_dragging_hand, delta)
			return
		elif primary_active and not secondary_active:
			_transition_to_single(_dragging_hand)
			_update_single(_dragging_hand, delta)
			return
		else:
			_update_bimanual()
			return

	# Single-hand dragging
	var dragging_active: bool = hand0_active if _dragging_hand == 0 else hand1_active
	if not dragging_active:
		# Dragging hand was released. Check if the other hand is gripping the panel.
		var other_hand: int = 1 - _dragging_hand
		var other_active: bool = hand0_active if other_hand == 0 else hand1_active
		if other_active and _xr_manager.can_claim_grip(other_hand, self):
			var hit := _hit_on_panel(other_hand)
			if not hit.is_empty() and _xr_manager.claim_grip(other_hand, self):
				_start_drag(other_hand, hit)
				return
		_end_drag()
		return

	# Primary hand is still gripping. Check if other hand grips anywhere in space to engage bimanual manipulation.
	var candidate_second: int = 1 - _dragging_hand
	var candidate_active: bool = hand0_active if candidate_second == 0 else hand1_active
	if candidate_active and _xr_manager.can_claim_grip(candidate_second, self):
		if _xr_manager.claim_grip(candidate_second, self):
			_second_hand = candidate_second
			_depth[candidate_second] = _depth.get(_dragging_hand, 1.2)
			_offset[candidate_second] = Vector3.ZERO
			_begin_bimanual()
			return

	_update_single(_dragging_hand, delta)


# --- Dragging --------------------------------------------------------------

func _start_drag(hand: int, hit: Dictionary = {}) -> void:
	if hit.is_empty():
		hit = _hit_on_panel(hand)
	if hit.is_empty():
		return
	# The grip owns the panel height while it is dragged.
	_cancel_elevation()
	var position: Vector3 = hit["position"]
	_dragging = true
	_dragging_hand = hand
	_second_hand = -1
	_depth[hand] = _ray_depth(hand)
	_offset[hand] = global_position - position
	_set_affordance_dragging(true)
	if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", hand, 110.0, 0.28, 0.045)
	SpatialAudioScript.play_grab(get_tree(), global_position)


func _transition_to_single(hand: int) -> void:
	if _second_hand >= 0:
		var released_hand: int = _second_hand if hand == _dragging_hand else _dragging_hand
		_xr_manager.release_grip(released_hand, self)
	_dragging_hand = hand
	_second_hand = -1
	var point := _point_on_drag_plane(hand)
	if not point.is_empty():
		var point_position: Vector3 = point["position"]
		_offset[hand] = global_position - point_position


func _end_drag() -> void:
	var ended_hand := _dragging_hand
	if _dragging_hand >= 0:
		_xr_manager.release_grip(_dragging_hand, self)
	if _second_hand >= 0:
		_xr_manager.release_grip(_second_hand, self)
	_dragging = false
	_dragging_hand = -1
	_second_hand = -1
	_depth.clear()
	_offset.clear()
	_set_affordance_dragging(false)
	if ended_hand >= 0 and _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", ended_hand, 110.0, 0.14, 0.028)
	SpatialAudioScript.play_release(get_tree(), global_position)
	# The pointer may still rest on a control: lift the panel again.
	_update_elevation()
	drag_ended.emit()


## Smoothly rotates the panel so its normal faces directly toward the user's headset.
func face_user() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var to_cam := cam.global_position - global_position
	to_cam.y = 0.0
	if to_cam.length_squared() > 0.001:
		var target_yaw := atan2(to_cam.x, to_cam.z) + PI
		var target_basis := Basis(Vector3.UP, target_yaw)
		var tween := create_tween()
		tween.tween_property(self, "basis", target_basis, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		SpatialAudioScript.play_chime(get_tree(), global_position)


## Tells the affordance pill whether the panel is being held.
func _set_affordance_dragging(value: bool) -> void:
	if _affordance != null and _affordance.has_method("set_dragging"):
		_affordance.set_dragging(value)


## Moves the panel so the grip keeps its relative position on the panel,
## while smoothly orienting around yaw so it faces the user.
func _update_single(hand: int, delta: float = 0.016) -> void:
	if _xr_manager != null and _xr_manager.has_method("get_thumbstick"):
		var stick: Vector2 = _xr_manager.call("get_thumbstick", hand)
		if absf(stick.y) > 0.2:
			_depth[hand] = clampf(float(_depth.get(hand, 1.2)) + stick.y * delta * 1.6, 0.42, 3.6)

	var point := _point_on_drag_plane(hand)
	if point.is_empty():
		return
	var offset: Vector3 = _offset.get(hand, Vector3.ZERO)
	var point_position: Vector3 = point["position"]
	var target_pos: Vector3 = point_position + offset
	var snapped_to_wall := false

	if snap_to_room_surfaces and _xr_manager != null:
		var origin := _xr_manager.get_aim_origin(hand)
		var dir := _xr_manager.get_aim_direction(hand)
		if dir.length_squared() > 0.0001 and get_world_3d() != null:
			var room_q := PhysicsRayQueryParameters3D.create(origin, target_pos + dir.normalized() * 0.06, 0x0001)
			room_q.collide_with_bodies = true
			room_q.collide_with_areas = false
			var room_hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(room_q)
			if not room_hit.is_empty():
				var hit_pos: Vector3 = room_hit["position"]
				var hit_normal: Vector3 = (room_hit["normal"] as Vector3).normalized()
				if origin.distance_to(hit_pos) <= origin.distance_to(target_pos) + 0.04:
					target_pos = hit_pos + hit_normal * 0.045
					if absf(hit_normal.y) < 0.35 and (hit_normal.x * hit_normal.x + hit_normal.z * hit_normal.z) > 0.01:
						var wall_yaw := atan2(hit_normal.x, hit_normal.z)
						rotation.y = lerp_angle(rotation.y, wall_yaw, delta * 8.0)
						snapped_to_wall = true

	global_position = target_pos

	if not snapped_to_wall:
		# Natural arc: panel smoothly turns towards user as you move it around your space
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var to_cam := cam.global_position - global_position
			to_cam.y = 0.0
			if to_cam.length_squared() > 0.04:
				var target_yaw := atan2(to_cam.x, to_cam.z) + PI
				rotation.y = lerp_angle(rotation.y, target_yaw, delta * 6.0)


# --- Bimanual manipulation -------------------------------------------------

func _begin_bimanual() -> void:
	var a := _point_on_drag_plane(_dragging_hand)
	var b := _point_on_drag_plane(_second_hand)
	if a.is_empty() or b.is_empty():
		return
	var pa: Vector3 = a["position"]
	var pb: Vector3 = b["position"]
	_bimanual_start_distance = maxf(pa.distance_to(pb), GRIP_MIN_DISTANCE)
	_bimanual_start_angle = _yaw_between(pa, pb)
	_bimanual_start_scale = scale
	_bimanual_start_rotation = rotation.y
	_bimanual_mid_offset = global_position - (pa + pb) * 0.5
	if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", _dragging_hand, 120.0, 0.22, 0.04)
		_xr_manager.call("pulse_haptic", _second_hand, 120.0, 0.22, 0.04)


func _update_bimanual() -> void:
	var a := _point_on_drag_plane(_dragging_hand)
	var b := _point_on_drag_plane(_second_hand)
	if a.is_empty() or b.is_empty():
		return
	var pa: Vector3 = a["position"]
	var pb: Vector3 = b["position"]
	var distance := pa.distance_to(pb)
	var angle := _yaw_between(pa, pb)
	var ratio := distance / maxf(_bimanual_start_distance, GRIP_MIN_DISTANCE)
	scale = _bimanual_start_scale * clampf(ratio, 0.45, 2.5)
	rotation.y = _bimanual_start_rotation + (angle - _bimanual_start_angle)
	# The panel follows the midpoint of both grips seamlessly without popping.
	global_position = ((pa + pb) * 0.5) + _bimanual_mid_offset


## Signed yaw angle of the vector between two grip points.
func _yaw_between(a: Vector3, b: Vector3) -> float:
	return atan2(a.x - b.x, a.z - b.z)


# --- Grip geometry ---------------------------------------------------------

## Raycast against this panel's collider. Returns an empty Dictionary on a miss.
func _hit_on_panel(hand: int) -> Dictionary:
	var origin := _xr_manager.get_aim_origin(hand)
	var direction := _xr_manager.get_aim_direction(hand)
	if direction == Vector3.ZERO:
		return {}
	var query := PhysicsRayQueryParameters3D.create(origin, origin + direction * 10.0, 0x0002)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	# intersect_ray returns the hit as a Dictionary (empty when nothing was hit).
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	if hit["collider"] != _collider:
		return {}
	return hit


## Distance from the controller origin to the panel along the ray.
func _ray_depth(hand: int) -> float:
	var hit := _hit_on_panel(hand)
	if hit.is_empty():
		return 0.0
	var position: Vector3 = hit["position"]
	return _xr_manager.get_aim_origin(hand).distance_to(position)


## Point where the ray crosses the drag plane at the recorded depth.
func _point_on_drag_plane(hand: int) -> Dictionary:
	var origin := _xr_manager.get_aim_origin(hand)
	var direction := _xr_manager.get_aim_direction(hand)
	if direction.length_squared() < 0.0001:
		return {}
	var depth: float = _depth.get(hand, 0.0)
	if depth <= 0.0:
		return _hit_on_panel(hand)
	return {"position": origin + direction.normalized() * depth}


# --- Bottom bar ------------------------------------------------------------

## Shows or hides the floating bottom bar (visionOS style).
func set_bottom_bar_visible(value: bool) -> void:
	if _bottom_bar == null:
		return
	_bottom_bar_visible = value
	if value:
		_bottom_bar.visible = true
		if _bar_root != null:
			_bar_root.visible = true
			VisionOSMotionScript.fade_in(_bar_root)
		return
	if _bar_root == null:
		_bottom_bar.visible = false
		return
	var tween := VisionOSMotionScript.fade_out(_bar_root)
	if tween == null:
		_bottom_bar.visible = false
		return
	tween.finished.connect(_on_bottom_bar_fade_out_finished)


func _on_bottom_bar_fade_out_finished() -> void:
	if _bottom_bar_visible:
		return
	if _bottom_bar != null:
		_bottom_bar.visible = false


## Emits close_requested; the workspace decides what to do with it.
func request_close() -> void:
	SpatialAudioScript.play_chime(get_tree(), global_position)
	close_requested.emit()


func _apply_surface_size() -> void:
	var mesh := _surface.mesh
	if mesh is QuadMesh:
		(mesh as QuadMesh).size = panel_size


## True while the panel is being dragged with the grip.
func is_dragging() -> bool:
	return _dragging


# --- visionOS integration ---------------------------------------------------

## Wires the visionOS helpers into the panel: button theme, hover elevation,
## fades and the window traffic lights. Safe to call when the scene has no
## SubViewport: every step is optional.
func _setup_visionos_ui() -> void:
	if _visionos_ui_ready:
		return
	_visionos_ui_ready = true
	_panel_root = _find_viewport_root()
	_content_root = _find_content_root()
	_bar_root = _find_bar_root()
	_apply_visionos_theme()
	_bind_control_feedback()
	_mount_window_controls()


## Root Control of the panel SubViewport, when the scene exposes one.
func _find_viewport_root() -> Control:
	var viewport := get_node_or_null(viewport_path) as SubViewport
	if viewport == null:
		return null
	var named := viewport.get_node_or_null("PanelRoot") as Control
	if named != null:
		return named
	for child in viewport.get_children():
		if child is Control:
			return child as Control
	return null


## Host of the 2D content inside the panel SubViewport, when one is used.
func _find_content_root() -> Control:
	var viewport := get_node_or_null(viewport_path) as SubViewport
	if viewport == null:
		return null
	return viewport.get_node_or_null("Content") as Control


## Root Control of the bottom bar SubViewport, when the scene exposes one.
func _find_bar_root() -> Control:
	if _bottom_bar == null:
		return null
	var viewport := _bottom_bar.get_node_or_null("BarViewport") as SubViewport
	if viewport == null:
		return null
	var named := viewport.get_node_or_null("BarRoot") as Control
	if named != null:
		return named
	for child in viewport.get_children():
		if child is Control:
			return child as Control
	return null


## Gives every button of the panel and of the bottom bar the visionOS theme.
func _apply_visionos_theme() -> void:
	var theme := VisionOSThemeScript.make_button_theme(ACCENT_COLOR)
	if theme == null:
		return
	for button in _panel_buttons():
		button.theme = theme


## Every button of the panel and of the bottom bar.
func _panel_buttons() -> Array[Button]:
	var out: Array[Button] = []
	_collect_buttons(_panel_root, out)
	_collect_buttons(_bar_root, out)
	return out


## Every button rendered inside the panel: the panel chrome and the optional
## content scene.
func _viewport_buttons() -> Array[Button]:
	var out: Array[Button] = []
	_collect_buttons(_panel_root, out)
	_collect_buttons(_content_root, out)
	_collect_buttons(_bar_root, out)
	return out


## Collects the buttons under a node. The window controls are skipped: they
## carry their own traffic light styling.
func _collect_buttons(node: Node, out: Array[Button]) -> void:
	if node == null or node == _window_controls:
		return
	for child in node.get_children():
		if child is Button:
			out.append(child as Button)
		_collect_buttons(child, out)


## Hovering or focusing any panel control lifts the panel a little.
func _bind_control_feedback() -> void:
	for button in _viewport_buttons():
		_bind_button_feedback(button)


func _bind_button_feedback(button: Button) -> void:
	if button == null or _bound_buttons.has(button):
		return
	_bound_buttons.append(button)
	button.mouse_entered.connect(_on_control_hover_entered.bind(button))
	button.mouse_exited.connect(_on_control_hover_exited.bind(button))
	button.focus_entered.connect(_on_control_focus_entered.bind(button))
	button.focus_exited.connect(_on_control_focus_exited.bind(button))


func _on_control_hover_entered(button: Button) -> void:
	if button == null or _hovered_buttons.has(button):
		return
	_hovered_buttons.append(button)
	_update_elevation()


func _on_control_hover_exited(button: Button) -> void:
	_hovered_buttons.erase(button)
	_update_elevation()


func _on_control_focus_entered(button: Button) -> void:
	if button == null or _focused_buttons.has(button):
		return
	_focused_buttons.append(button)
	_update_elevation()


func _on_control_focus_exited(button: Button) -> void:
	_focused_buttons.erase(button)
	_update_elevation()


## Raises the panel while a control is hovered or focused, lowers it again
## when the interaction ends. VisionOSMotion keeps the animation calm when
## reduced motion is requested.
func _update_elevation() -> void:
	if _dragging:
		return
	var target := 0.0
	if not _hovered_buttons.is_empty() or not _focused_buttons.is_empty():
		target = HOVER_ELEVATION
	if is_equal_approx(target, _elevation_amount):
		return
	_set_elevation(target)


func _set_elevation(amount: float) -> void:
	_elevation_amount = amount
	if amount > 0.0:
		# Keep the resting height in sync with the panel after a drag.
		var base := position.y
		if has_meta(_ELEVATION_BASE_META):
			var stored: Variant = get_meta(_ELEVATION_BASE_META)
			if stored is float or stored is int:
				base = float(stored)
		set_meta(_ELEVATION_BASE_META, base)
	VisionOSMotionScript.elevate(self, amount)


## Drops the lift immediately: while the panel is dragged the grip owns its
## height and no animation may fight with it.
func _cancel_elevation() -> void:
	_elevation_amount = 0.0
	var tween := get_meta(_ELEVATION_TWEEN_META, null) as Tween
	if tween != null and tween.is_valid():
		tween.kill()
	if has_meta(_ELEVATION_BASE_META):
		var stored: Variant = get_meta(_ELEVATION_BASE_META)
		if stored is float or stored is int:
			position.y = float(stored)
	if has_meta(_ELEVATION_BASE_META):
		remove_meta(_ELEVATION_BASE_META)
	if has_meta(_ELEVATION_TWEEN_META):
		remove_meta(_ELEVATION_TWEEN_META)


## Mounts the visionOS traffic lights on top of the panel content and wires
## them to the panel actions.
func _mount_window_controls() -> void:
	if _panel_root == null:
		return
	if _window_controls != null and is_instance_valid(_window_controls):
		return
	var controls: VisionOSWindowControlsScript = VisionOSWindowControlsScript.new()
	if controls == null:
		return
	controls.name = "WindowControls"
	controls.set_accent(ACCENT_COLOR)
	controls.button_size = Vector2(WINDOW_CONTROLS_BUTTON, WINDOW_CONTROLS_BUTTON)
	controls.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel_root.add_child(controls)
	var width := controls.get_combined_minimum_size().x
	if width <= 0.0:
		width = WINDOW_CONTROLS_WIDTH
	controls.offset_left = -width - WINDOW_CONTROLS_MARGIN
	controls.offset_right = -WINDOW_CONTROLS_MARGIN
	controls.offset_top = WINDOW_CONTROLS_MARGIN
	controls.offset_bottom = WINDOW_CONTROLS_MARGIN + WINDOW_CONTROLS_HEIGHT
	controls.z_index = 100
	_window_controls = controls
	controls.close_pressed.connect(_on_window_close_pressed)
	controls.minimize_pressed.connect(_on_window_minimize_pressed)
	controls.resize_started.connect(_begin_resize)
	# The traffic lights lift the panel too when the pointer reaches them.
	_bind_button_feedback(controls.get_close_button())
	_bind_button_feedback(controls.get_minimize_button())
	_bind_button_feedback(controls.get_resize_button())


func _on_window_close_pressed() -> void:
	request_close()


## The panel has no separate window: minimizing folds its floating bar away.
## Pressing it again brings the bar back.
func _on_window_minimize_pressed() -> void:
	set_bottom_bar_visible(not _bottom_bar_visible)


## Simple resize: the traffic light grows (or restores) the panel.
func _begin_resize() -> void:
	if _resize_base_scale == Vector3.ZERO:
		_resize_base_scale = scale
	var grown := _resize_base_scale * RESIZE_SCALE
	var target := _resize_base_scale
	if not scale.is_equal_approx(grown):
		target = grown
	VisionOSMotionScript.spring_to(self, "scale", target, 0.28)


## Shows or hides the whole panel with a soft fade.
func set_panel_visible(value: bool) -> void:
	_panel_visible = value
	if value:
		_set_surface_shown(true)
		if _panel_root != null:
			_panel_root.visible = true
			VisionOSMotionScript.fade_in(_panel_root)
		return
	if _panel_root == null:
		_set_surface_shown(false)
		return
	var tween := VisionOSMotionScript.fade_out(_panel_root)
	if tween == null:
		_set_surface_shown(false)
		return
	tween.finished.connect(_on_panel_fade_out_finished)


func _on_panel_fade_out_finished() -> void:
	if _panel_visible:
		return
	_set_surface_shown(false)


## Shows or hides the quad and the collider together.
func _set_surface_shown(value: bool) -> void:
	if _surface != null:
		_surface.visible = value
	if _collider != null:
		_collider.visible = value
