extends "res://scripts/ui/spatial_window_3d.gd"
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
signal panel_focused(panel: Node3D)
signal panel_clicked(panel: Node3D)
signal dwell_state_changed(state_name: String)
signal detail_expanded_changed(expanded: bool, reason: String)
## Emitted when the panel moves between floating, dragging and surface-locked.
## [param surface_meta] carries the anchor record for surface states and is
## empty for the floating ones.
signal placement_state_changed(state: String, surface_meta: Dictionary)

## Placement state machine: a panel either floats facing the user, is being
## dragged, is welded to a room surface, or fell back to a plain anchor.
enum PlacementState { FLOATING_AUTO_FACE, DRAGGING, SURFACE_LOCKED, ANCHORED_FALLBACK }

const GRIP_MIN_DISTANCE := 0.05
const DIRECT_GRAB_MARGIN := 0.14
const BAR_PINCH_RADIUS := 0.09
const CORNER_HIT_RADIUS := 0.055
## Shared iteration order for the two hands: avoids allocating [0, 1] on every
## per-frame call.
const HANDS: Array[int] = [0, 1]

# Magnetic surface snap: capture radius, detach hysteresis, dwell time and the
# clearance left between the glass and the wall/table.
const SNAP_CAPTURE_DEFAULT_M := 0.10
const SNAP_DETACH_DEFAULT_M := 0.22
const SNAP_DETACH_ANGLE_DEG := 30.0
const SNAP_DWELL_SEC := 0.15
const WALL_SNAP_OFFSET_M := 0.04
const TABLE_SNAP_OFFSET_M := 0.015

# Bimanual deadzones: the first millimetre/degree of a two-hand gesture is
# noise, so scaling only unlocks after 1 cm (or 3%) and yaw after 3 degrees.
const BIMANUAL_SCALE_DEADZONE_M := 0.01
const BIMANUAL_SCALE_DEADZONE_RATIO := 0.03
const BIMANUAL_ROTATE_DEADZONE_DEG := 3.0

# Preloaded (not referenced by global class name) so the script also parses in
# a headless run without the editor's class cache.
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const VisionOSWindowControlsScript := preload("res://scripts/ui/window_controls.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const FaceUserScript := preload("res://scripts/xr/spatial_face_user.gd")
const ManipulationMathScript := preload("res://scripts/ui/spatial_manipulation_math.gd")
const HoverDwellScript := preload("res://scripts/ui/spatial_hover_dwell.gd")

## Accent shared by the panel buttons (unified VisionOSTheme brand accent).
const ACCENT_COLOR := Color(1.0, 0.1882, 0.2824, 1.0)
## Height (meters) the panel rises while a control is hovered or focused.
const HOVER_ELEVATION := 0.008
## Scale applied by the resize traffic light.
const RESIZE_SCALE := 1.12

const WINDOW_CONTROLS_MARGIN := 12.0
## Traffic light size in SubViewport pixels. The panel viewport maps 940 px to
## 0.94 m, so 60 px is a ~6 cm target (visionOS 60 pt / Meta 60 dp hand target).
const WINDOW_CONTROLS_BUTTON := 60.0
const WINDOW_CONTROLS_HEIGHT := 60.0
const WINDOW_CONTROLS_WIDTH := 196.0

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
@export var auto_face_user := true
@export var orbit_shell_drag: bool = true
@export var dynamic_angular_scaling: bool = true
@export var allow_horizontal_tilt: bool = false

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
var _grab_bar_enabled := true
var _panel_visible := true
var _bimanual_scale_enabled: bool = true
var _bimanual_rotate_enabled: bool = true
var _thumbstick_depth_speed: float = 1.6
var _panel_drag_yaw_follow_speed: float = 6.0
var _wall_snapped := false
var _face_orbit_timer := 0.0
var _panel_wall_snap_offset_m: float = 0.045
var _hover_elevation_m: float = HOVER_ELEVATION
var _focus_dim_alpha: float = 0.82
var _resize_base_scale := Vector3.ZERO
var _visionos_ui_ready := false

# MR Safeguard visual alpha (multiplied with focus_dim/hover_mix in shader via panel_alpha)
var _mr_safeguard_alpha: float = 1.0

# Viewport render gating: hidden panels never render, and visible idle panels
# only pulse the texture occasionally instead of every frame. Hover, drag,
# resize and live content keep the standard always-on path.
# 0.5 s (2 Hz): the 2D UI of an idle panel barely changes, and four visible
# project panels used to pulse ~1M px each at 10 Hz.
const IDLE_VIEWPORT_REFRESH_SEC := 0.5
var _viewport_shown_cached: bool = false
var _viewport_active_cached: bool = false
var _viewport_idle_timer: float = 0.0
var _continuous_panel_render: bool = false
## Set by SpatialVisibilityCuller while the panel is outside the camera frustum
## (or otherwise culled). Colliders and logical visibility stay untouched.
var _culling_suspended: bool = false
# Cached node references: `get_node_or_null(viewport_path)` used to run every
# frame per panel. Null means "not resolved yet"; a freed node is detected with
# is_instance_valid() so the lookup is retried exactly once after it dies.
var _panel_viewport_cache: SubViewport = null
var _bar_viewport_cache: SubViewport = null
var _bridge_cache: Node = null

# Magnetic snap + persistent surface lock.
var _placement_state: int = PlacementState.FLOATING_AUTO_FACE
var _snap_capture_m: float = SNAP_CAPTURE_DEFAULT_M
var _snap_detach_m: float = SNAP_DETACH_DEFAULT_M
var _snap_dwell_timer := 0.0
var _snap_sound_armed := true
var _locked_candidate := false
var _locked_surface_kind := ""
var _locked_surface_pos := Vector3.ZERO
var _locked_surface_normal := Vector3.UP
var _locked_surface_yaw := 0.0
var _locked_panel_pos := Vector3.ZERO
var _locked_grab_dir := Vector3.ZERO
var _locked_aim_dir := Vector3.ZERO
var _detach_pop_tween: Tween = null
var _snap_suppress_until_ms := 0
var _snap_preview_mesh: MeshInstance3D = null
var _snap_preview_active := false

# Scale composition: manual user resize (corner / bimanual / traffic light) is
# kept separate from the distance-driven dynamic angular multiplier so one
# never erases the other.
var _user_scale_mult: float = 1.0
var _dynamic_scale_mult: float = 1.0
var _detach_pop_mult: float = 1.0
var _resize_start_user_mult: float = 1.0
var _drag_start_hand_dist: float = 0.0
var _drag_start_view_distance: float = 1.25
var _reel_start_depth: float = 1.2
var _bimanual_rebaseline_needed: bool = false
var _bimanual_start_user_mult: float = 1.0

const SINGLE_DRAG_DEADZONE_M := 0.015

var _dragging := false
var _dragging_hand := -1
var _second_hand := -1
var _direct_grab_mode := false
var _pinch_bar_drag := false
var _second_use_pinch := false
var _single_drag_unlocked := false
var _single_drag_start_point := Vector3.ZERO

# Always-visible VisionOS bottom Grab Bar + Close Orb
var _grab_bar_root: Node3D = null
var _grab_bar_mesh: MeshInstance3D = null
var _grab_bar_mat: StandardMaterial3D = null
var _grab_bar_area: Area3D = null
var _grab_bar_half_w := 0.16
var _grab_bar_hovered := false
var _close_orb_mesh: MeshInstance3D = null
var _close_orb_mat: StandardMaterial3D = null
var _close_orb_area: Area3D = null
var _close_orb_hovered := false
var _close_trigger_consumed: Array[bool] = [false, false]

# VisionOS glass surface, SDF shadow, focus dimming & corner resizers
var _glass_material: ShaderMaterial = null
var _panel_shape: String = "window"
var _horizontal_flat: bool = false
var _tilt_tween: Tween = null
var _tilt_orb_mesh: MeshInstance3D = null
var _tilt_orb_mat: StandardMaterial3D = null
var _tilt_orb_area: Area3D = null
var _tilt_orb_hovered := false
var _tilt_consumed: Array[bool] = [false, false]
var _shadow_mesh: MeshInstance3D = null
var _panel_hovered := false
var _corner_handles: Array[MeshInstance3D] = []
var _corner_areas: Array[Area3D] = []
var _resizing_corner := false
var _hover_dwell = HoverDwellScript.new()
var _dwell_metadata: Dictionary = {}
var _resize_hand := -1
var _resize_use_trigger := false
var _resize_start_dist := 0.25
var _resize_start_scale := Vector3.ONE
var _hover_mix_tween: Tween = null
var _focus_tween: Tween = null

static var _shadow_texture: ImageTexture = null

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
var _bimanual_scale_unlocked := false
var _bimanual_rot_unlocked := false


func _ready() -> void:
	_surface = get_node_or_null(surface_path) as MeshInstance3D
	_collider = get_node_or_null(collider_path) as Area3D
	_bottom_bar = get_node_or_null(bottom_bar_path) as Node3D
	_xr_manager = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_affordance = get_node_or_null(affordance_path) as Node3D
	if _surface != null:
		_apply_surface_size()
		_bind_viewport_texture()
		_setup_drop_shadow()
		_setup_snap_preview()
		_setup_corner_resizers()
		_setup_grab_bar()
	if _bottom_bar != null and _grab_bar_root != null:
		_bottom_bar.visible = false
	if _affordance != null:
		_affordance.position.y = minf(_affordance.position.y, -panel_size.y * 0.5 - 0.092)
		_affordance.position.z = maxf(_affordance.position.z, 0.024)
	_build_content()
	if _bottom_bar != null:
		var close_btn := _bottom_bar.get_node_or_null("BarViewport/BarRoot/BarRow/CloseButton") as Button
		if close_btn != null:
			close_btn.pressed.connect(request_close)
	var bridge := get_node_or_null("Bridge")
	if bridge != null:
		if bridge.has_signal("hover_changed"):
			bridge.connect("hover_changed", _on_bridge_hover_changed)
		if bridge.has_signal("clicked"):
			bridge.connect("clicked", _on_bridge_clicked)
	if _hover_dwell != null:
		if not _hover_dwell.state_changed.is_connected(_on_dwell_state_changed):
			_hover_dwell.state_changed.connect(_on_dwell_state_changed)
		if not _hover_dwell.brief_hover_changed.is_connected(_on_brief_hover_changed):
			_hover_dwell.brief_hover_changed.connect(_on_brief_hover_changed)
		if not _hover_dwell.detail_expanded_changed.is_connected(_on_detail_expanded_changed):
			_hover_dwell.detail_expanded_changed.connect(_on_detail_expanded_changed)
	_setup_visionos_ui()
	_sync_viewport_update_mode()
	_sync_colliders_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_viewport_update_mode()
		_sync_colliders_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			if _hover_dwell != null:
				_hover_dwell.set_hovering(false)
				if _hover_dwell.is_detail_expanded():
					_hover_dwell.set_focused_detail(false, "hide")
			if _dragging:
				_end_drag()
			if _resizing_corner:
				if _resize_use_trigger and _xr_manager != null and _resize_hand >= 0:
					_xr_manager.release_pinch(_resize_hand, self)
				elif _xr_manager != null and _resize_hand >= 0:
					_xr_manager.release_grip(_resize_hand, self)
				_resizing_corner = false
				_resize_hand = -1
				_resize_use_trigger = false


func _sync_viewport_update_mode() -> void:
	_refresh_viewport_update_mode(0.0, true)


## Cached panel SubViewport. Resolved lazily because subclasses assign
## [member viewport_path] right before calling super._ready().
func _get_panel_viewport() -> SubViewport:
	if _panel_viewport_cache != null and is_instance_valid(_panel_viewport_cache):
		return _panel_viewport_cache
	_panel_viewport_cache = get_node_or_null(viewport_path) as SubViewport
	return _panel_viewport_cache


## Cached bottom bar SubViewport (the bar mirrors the panel render mode).
func _get_bar_viewport() -> SubViewport:
	if _bar_viewport_cache != null and is_instance_valid(_bar_viewport_cache):
		return _bar_viewport_cache
	_bar_viewport_cache = null
	if _bottom_bar != null and is_instance_valid(_bottom_bar):
		_bar_viewport_cache = _bottom_bar.get_node_or_null(^"BarViewport") as SubViewport
	return _bar_viewport_cache


## Cached "Bridge" child used by the hover dwell pointer queries.
func _get_bridge() -> Node:
	if _bridge_cache != null and is_instance_valid(_bridge_cache):
		return _bridge_cache
	_bridge_cache = get_node_or_null("Bridge")
	return _bridge_cache


func _refresh_viewport_update_mode(delta: float, force_apply: bool) -> void:
	var vp := _get_panel_viewport()
	if vp == null:
		return
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	if not vis:
		if force_apply or _viewport_shown_cached or _viewport_active_cached:
			_viewport_shown_cached = false
			_viewport_active_cached = false
			_viewport_idle_timer = 0.0
			_apply_viewport_update_mode(vp, SubViewport.UPDATE_DISABLED)
		return
	if _culling_suspended:
		if force_apply or _viewport_shown_cached or _viewport_active_cached:
			_viewport_shown_cached = false
			_viewport_active_cached = false
			_viewport_idle_timer = 0.0
			_apply_viewport_update_mode(vp, SubViewport.UPDATE_DISABLED)
		return
	var active: bool = _panel_needs_active_render()
	if force_apply or not _viewport_shown_cached or active != _viewport_active_cached:
		_viewport_shown_cached = true
		_viewport_active_cached = active
		_viewport_idle_timer = 0.0
		_apply_viewport_update_mode(vp, SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_ONCE)
		return
	if active:
		return
	# Idle pulse: UPDATE_ONCE renders a single frame, then the SubViewport
	# disables itself until the next pulse.
	_viewport_idle_timer += delta
	if _viewport_idle_timer >= IDLE_VIEWPORT_REFRESH_SEC:
		_viewport_idle_timer = 0.0
		_apply_viewport_update_mode(vp, SubViewport.UPDATE_ONCE)


func _apply_viewport_update_mode(vp: SubViewport, mode: SubViewport.UpdateMode) -> void:
	if vp != null and is_instance_valid(vp):
		vp.render_target_update_mode = mode
	var bar_vp := _get_bar_viewport()
	if bar_vp != null:
		bar_vp.render_target_update_mode = mode


func _panel_needs_active_render() -> bool:
	if _panel_requests_continuous_render():
		return true
	if _dragging or _resizing_corner or _second_hand >= 0:
		return true
	if _panel_hovered or not _hovered_buttons.is_empty():
		return true
	if _hover_dwell != null and (_hover_dwell.is_hovering() or _hover_dwell.is_detail_expanded()):
		return true
	# Typing (or any keyboard/trigger focus inside the panel) must stay smooth:
	# a focused LineEdit/TextEdit would otherwise only repaint at the idle pulse.
	var vp := _get_panel_viewport()
	if vp != null and vp.gui_get_focus_owner() != null:
		return true
	if _is_near_field_pointer_active():
		return true
	return false


## Overridden by live-content panels (video/WebGL/streaming previews) that
## cannot be throttled to the idle refresh pulse.
func _panel_requests_continuous_render() -> bool:
	return _continuous_panel_render


## Enables or disables unthrottled rendering for the panel while visible.
func set_continuous_panel_render(enabled: bool) -> void:
	if _continuous_panel_render == enabled:
		return
	_continuous_panel_render = enabled
	_sync_viewport_update_mode()


## Suspends/restores SubViewport rendering without changing colliders or
## logical `visible`. Called by SpatialVisibilityCuller at ~8 Hz.
func set_culling_suspended(suspended: bool) -> void:
	if _culling_suspended == suspended:
		return
	_culling_suspended = suspended
	if suspended:
		var vp := _get_panel_viewport()
		if vp != null:
			_viewport_shown_cached = false
			_viewport_active_cached = false
			_viewport_idle_timer = 0.0
			_apply_viewport_update_mode(vp, SubViewport.UPDATE_DISABLED)
	else:
		_sync_viewport_update_mode()


func is_culling_suspended() -> bool:
	return _culling_suspended


## Hovered, focused or dragging panels stay live even during a culling pass.
func is_culling_exempt() -> bool:
	return _dragging or _resizing_corner or _second_hand >= 0 \
		or _panel_hovered or not _hovered_buttons.is_empty()


## Local-space bounds used by SpatialVisibilityCuller (metres).
func get_culling_local_aabb() -> AABB:
	var w: float = maxf(panel_size.x, 0.1)
	var h: float = maxf(panel_size.y, 0.1)
	return AABB(Vector3(-w * 0.5, -h * 0.5, -0.07), Vector3(w, h, 0.14))


## Forces one fresh render of the panel texture (useful after content changes
## while the panel is visible and idle).
func request_panel_redraw() -> void:
	if _culling_suspended:
		return
	if not is_inside_tree() or not is_visible_in_tree():
		return
	var vp := _get_panel_viewport()
	if vp == null:
		return
	_viewport_idle_timer = 0.0
	var active: bool = _panel_needs_active_render()
	_viewport_active_cached = active
	_apply_viewport_update_mode(vp, SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_ONCE)


## Instantiates the 2D content inside the panel viewport when one is set.
func _build_content() -> void:
	if content_scene == null:
		return
	var viewport := _get_panel_viewport()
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
	var viewport := _get_panel_viewport()
	if viewport == null:
		return
	viewport.msaa_2d = Viewport.MSAA_DISABLED
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var mat := ShaderMaterial.new()
	mat.shader = VisionOSGlassShader
	mat.set_shader_parameter("content_tex", viewport.get_texture())
	mat.set_shader_parameter("aspect_ratio", panel_size.x / maxf(panel_size.y, 0.01))
	mat.set_shader_parameter("hover_mix", 0.0)
	mat.set_shader_parameter("focus_dim", 1.0)
	mat.set_shader_parameter("panel_alpha", 1.0)
	var is_pure_circle := _panel_shape == "circle"
	var is_round := is_pure_circle or _panel_shape == "oval"
	mat.set_shader_parameter("pure_content_circle", 1.0 if is_pure_circle else 0.0)
	mat.set_shader_parameter("circle_mask", 1.0 if is_round else 0.0)
	if is_pure_circle:
		mat.set_shader_parameter("border_width", 0.0)
		mat.set_shader_parameter("border_color", Color(0.0, 0.0, 0.0, 0.0))
	elif is_round:
		mat.set_shader_parameter("border_width", 0.008)
		mat.set_shader_parameter("border_color", Color(0.95, 0.94, 0.96, 0.28))
	_surface.material_override = mat
	_glass_material = mat


func set_panel_shape(shape: String) -> void:
	var norm := shape.strip_edges().to_lower()
	if norm.is_empty():
		norm = "window"
	_panel_shape = norm
	var is_pure_circle := norm == "circle"
	var is_round := is_pure_circle or norm == "oval"
	if _glass_material != null:
		_glass_material.set_shader_parameter("pure_content_circle", 1.0 if is_pure_circle else 0.0)
		_glass_material.set_shader_parameter("circle_mask", 1.0 if is_round else 0.0)
		if is_pure_circle:
			_glass_material.set_shader_parameter("border_width", 0.0)
			_glass_material.set_shader_parameter("border_color", Color(0.0, 0.0, 0.0, 0.0))
		else:
			_glass_material.set_shader_parameter("border_width", 0.008 if is_round else 0.004)
			_glass_material.set_shader_parameter("border_color", Color(0.95, 0.94, 0.96, 0.28) if is_round else Color(0.949, 0.941, 0.961, 0.14))
	if _shadow_mesh != null:
		_shadow_mesh.visible = not is_round
	if is_pure_circle:
		for h in _corner_handles:
			h.visible = false
	_sync_colliders_enabled()


func get_panel_shape() -> String:
	return _panel_shape


func set_allow_horizontal_tilt(enabled: bool) -> void:
	allow_horizontal_tilt = enabled
	if _tilt_orb_mesh != null:
		_tilt_orb_mesh.visible = enabled and _grab_bar_enabled
	_sync_colliders_enabled()


func is_horizontal_flat() -> bool:
	return _horizontal_flat


func set_horizontal_flat(flat: bool, animate: bool = true) -> void:
	_horizontal_flat = flat
	set_meta("horizontal_flat", flat)
	var target_x := -PI * 0.5 if flat else 0.0
	_animate_tilt_pitch(target_x, animate)
	_update_tilt_orb_visuals()
	drag_ended.emit()


func toggle_horizontal_flat(animate: bool = true) -> bool:
	set_horizontal_flat(not _horizontal_flat, animate)
	return _horizontal_flat


func set_tilt_pitch_deg(pitch_deg: float, animate: bool = true) -> void:
	var clamped := clampf(pitch_deg, -90.0, 0.0)
	_horizontal_flat = clamped <= -45.0
	set_meta("horizontal_flat", _horizontal_flat)
	_animate_tilt_pitch(deg_to_rad(clamped), animate)
	_update_tilt_orb_visuals()
	drag_ended.emit()


func _animate_tilt_pitch(target_x: float, animate: bool) -> void:
	if _tilt_tween != null and _tilt_tween.is_valid():
		_tilt_tween.kill()
		_tilt_tween = null
	rotation.z = 0.0
	if animate and is_inside_tree() and not VisionOSMotionScript.reduced_motion:
		_tilt_tween = create_tween()
		_tilt_tween.set_trans(Tween.TRANS_CUBIC)
		_tilt_tween.set_ease(Tween.EASE_OUT)
		_tilt_tween.tween_property(self, "rotation:x", target_x, 0.28)
	else:
		rotation.x = target_x


func _process(delta: float) -> void:
	_refresh_viewport_update_mode(delta, false)
	if not is_visible_in_tree():
		if _xr_manager != null and _dragging:
			_end_drag()
		return

	_update_idle_facing(delta)
	_update_hover_dwell(delta)

	if _xr_manager == null:
		return

	_update_grab_bar_and_close()

	if _resizing_corner:
		_update_corner_resize(delta)
		return

	if not _dragging:
		for hand: int in HANDS:
			if _try_start_corner_resize(hand):
				return
			var can_pinch_grab := _xr_manager.can_claim_pinch_press(hand, self)
			var can_grip_grab := _xr_manager.can_claim_grip_press(hand, self)
			if can_pinch_grab or can_grip_grab:
				var bar_hit := _hit_on_grab_bar(hand)
				if not bar_hit.is_empty():
					if can_pinch_grab and _xr_manager.claim_pinch(hand, self):
						_start_drag(hand, bar_hit, bool(bar_hit.get("direct", false)), true)
						return
					elif can_grip_grab and _xr_manager.claim_grip(hand, self):
						_start_drag(hand, bar_hit, bool(bar_hit.get("direct", false)), false)
						return
				# Physical PICO/XR controllers can also squeeze GRIP while aiming at the panel body.
				if can_grip_grab and _xr_manager.is_physical_controller_active(hand):
					var panel_hit := _hit_on_panel(hand)
					if not panel_hit.is_empty() and _xr_manager.claim_grip(hand, self):
						_start_drag(hand, panel_hit, false, false)
						return
		return

	if _second_hand >= 0:
		var primary_active := _is_hand_holding(_dragging_hand, _pinch_bar_drag)
		var secondary_active := _is_hand_holding(_second_hand, _second_use_pinch)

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
			_update_bimanual(delta)
			return

	# Single-hand dragging
	if not _is_hand_holding(_dragging_hand, _pinch_bar_drag):
		var other_hand: int = 1 - _dragging_hand
		if _xr_manager.can_claim_grip_press(other_hand, self):
			var hit := _hit_on_grab_bar(other_hand)
			if hit.is_empty() and _xr_manager.is_physical_controller_active(other_hand):
				hit = _hit_on_panel(other_hand)
			if not hit.is_empty() and _xr_manager.claim_grip(other_hand, self):
				_release_hand_claim(_dragging_hand, _pinch_bar_drag)
				_start_drag(other_hand, hit, bool(hit.get("direct", false)), false)
				return
		_end_drag()
		# Handoff only via the grab bar or a corner handle, never the panel body.
		if _try_start_corner_resize(other_hand):
			return
		return

	# Second hand joins for bimanual manipulation. Level-based (not rising-edge:
	# the second pinch may have started before or on the same frame as the first
	# grab) and allowed on the grab bar or the panel body.
	var candidate_second: int = 1 - _dragging_hand
	if _xr_manager.can_claim_grip(candidate_second, self):
		var sec_grip_hit := _hit_on_grab_bar(candidate_second)
		if sec_grip_hit.is_empty():
			sec_grip_hit = _hit_on_panel(candidate_second)
		if not sec_grip_hit.is_empty() and _xr_manager.claim_grip(candidate_second, self):
			_attach_second_hand(candidate_second, false, sec_grip_hit)
			return
	if _xr_manager.is_using_bare_hand(candidate_second) and _xr_manager.can_claim_pinch(candidate_second, self):
		var sec_pinch_hit := _hit_on_grab_bar(candidate_second)
		if sec_pinch_hit.is_empty():
			sec_pinch_hit = _hit_on_panel(candidate_second)
		if not sec_pinch_hit.is_empty() and _xr_manager.claim_pinch(candidate_second, self):
			_attach_second_hand(candidate_second, true, sec_pinch_hit)
			return

	_update_single(_dragging_hand, delta)


## Links the second hand to the current drag and starts bimanual tracking.
func _attach_second_hand(second_hand: int, use_pinch: bool, hit: Dictionary) -> void:
	_second_hand = second_hand
	_second_use_pinch = use_pinch
	_direct_grab_mode = false
	var hit_pos: Vector3 = hit.get("position", global_position) as Vector3
	var sec_depth: float = _xr_manager.get_aim_origin(second_hand).distance_to(hit_pos)
	_depth[second_hand] = maxf(sec_depth, 0.2)
	_offset[second_hand] = Vector3.ZERO
	_begin_bimanual()


# --- Dragging --------------------------------------------------------------

func _is_hand_holding(hand: int, use_pinch: bool) -> bool:
	if _xr_manager == null or hand < 0 or hand > 1:
		return false
	return _xr_manager.is_trigger_pressed(hand) if use_pinch else _xr_manager.is_grip_pressed(hand)


func _release_hand_claim(hand: int, use_pinch: bool) -> void:
	if _xr_manager == null or hand < 0 or hand > 1:
		return
	if use_pinch:
		_xr_manager.release_pinch(hand, self)
	else:
		_xr_manager.release_grip(hand, self)


func _start_drag(hand: int, hit: Dictionary = {}, direct: bool = false, pinch_bar: bool = false) -> void:
	if hit.is_empty():
		hit = _hit_on_panel(hand)
	if hit.is_empty():
		return
	_reset_detach_pop()
	_dynamic_scale_mult = 1.0
	_sync_user_scale_from_current()
	_apply_total_scale()
	_hide_snap_preview()
	# The grip/pinch owns the panel height while it is dragged. A panel welded
	# to a wall keeps its lock until the drag leaves the detach cone.
	if _placement_state == PlacementState.SURFACE_LOCKED:
		_locked_candidate = true
		_locked_grab_dir = (hit["position"] as Vector3) - global_position
		_locked_panel_pos = global_position
		_locked_aim_dir = _xr_manager.get_aim_direction(hand) if _xr_manager != null else Vector3.ZERO
		set_meta("surface_locked", true)
	else:
		_wall_snapped = false
		_locked_candidate = false
		_snap_dwell_timer = 0.0
		_snap_sound_armed = true
		_set_placement_state(PlacementState.DRAGGING)
	_cancel_elevation()
	var hit_position: Vector3 = hit["position"]
	_dragging = true
	_dragging_hand = hand
	_second_hand = -1
	_second_use_pinch = false
	_direct_grab_mode = direct
	_pinch_bar_drag = pinch_bar
	_depth[hand] = 0.0 if direct else maxf(_xr_manager.get_aim_origin(hand).distance_to(hit_position), 0.15)
	_reel_start_depth = float(_depth[hand])
	_drag_start_hand_dist = 0.0
	_drag_start_view_distance = 1.25
	var start_view_cam := FaceUserScript.camera_for(self)
	if start_view_cam == null and is_inside_tree():
		start_view_cam = get_viewport().get_camera_3d()
	if start_view_cam != null:
		_drag_start_view_distance = maxf(start_view_cam.global_position.distance_to(global_position), 0.42)
	if not direct and start_view_cam != null:
		_drag_start_hand_dist = start_view_cam.global_position.distance_to(_xr_manager.get_aim_origin(hand))
	_bimanual_rebaseline_needed = false
	_offset[hand] = global_position - hit_position
	_single_drag_unlocked = direct or _placement_state == PlacementState.SURFACE_LOCKED
	_single_drag_start_point = hit_position
	if not _single_drag_unlocked:
		var init_pt := _point_on_drag_plane(hand)
		if not init_pt.is_empty():
			_single_drag_start_point = init_pt.get("position", hit_position) as Vector3
	_set_affordance_dragging(true)
	_update_corner_visibility()
	panel_focused.emit(self)
	if _shadow_mesh != null:
		_shadow_mesh.position.z = -0.024
	if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", hand, 110.0, 0.28, 0.045)
	SpatialAudioScript.play_grab(get_tree(), global_position)


func _transition_to_single(surviving_hand: int) -> void:
	if _second_hand >= 0:
		if surviving_hand == _second_hand:
			_release_hand_claim(_dragging_hand, _pinch_bar_drag)
			_pinch_bar_drag = _second_use_pinch
		else:
			_release_hand_claim(_second_hand, _second_use_pinch)
	_dragging_hand = surviving_hand
	_second_hand = -1
	_second_use_pinch = false
	_direct_grab_mode = false
	var point := _point_on_drag_plane(surviving_hand)
	if not point.is_empty():
		var point_position: Vector3 = point["position"]
		_offset[surviving_hand] = global_position - point_position


func _end_drag() -> void:
	var ended_hand := _dragging_hand
	if _dragging_hand >= 0:
		_release_hand_claim(_dragging_hand, _pinch_bar_drag)
	if _second_hand >= 0:
		_release_hand_claim(_second_hand, _second_use_pinch)
	_dragging = false
	_dragging_hand = -1
	_second_hand = -1
	_direct_grab_mode = false
	_pinch_bar_drag = false
	_second_use_pinch = false
	_depth.clear()
	_offset.clear()
	_hide_snap_preview()
	_restore_user_scale_after_drag()
	_set_affordance_dragging(false)
	_update_corner_visibility()
	if _shadow_mesh != null:
		_shadow_mesh.position.z = -0.014
	if ended_hand >= 0 and _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", ended_hand, 110.0, 0.14, 0.028)
	SpatialAudioScript.play_release(get_tree(), global_position)
	if _locked_candidate or _wall_snapped:
		_lock_current_surface()
	else:
		_set_placement_state(PlacementState.FLOATING_AUTO_FACE)
	# A release always counts as explicit user intent: idle auto-face may be
	# deferred by the workspace for a short grace window.
	set_meta("last_explicit_intent_ms", Time.get_ticks_msec())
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
		var target_yaw := atan2(to_cam.x, to_cam.z)
		var target_basis := Basis(Vector3.UP, target_yaw)
		if VisionOSMotionScript.reduced_motion:
			transform.basis = target_basis
		else:
			var tween := create_tween()
			tween.tween_property(self, "basis", target_basis, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		SpatialAudioScript.play_chime(get_tree(), global_position)


## Idle "aimbot": keeps the panel turned toward the headset and, for panels
## spawned in the ambient arc, slides them back inside the field of view when
## the user turns away for a moment.
func _update_idle_facing(delta: float) -> void:
	if _horizontal_flat:
		if auto_face_user and not _dragging and not _wall_snapped:
			var flat_cam := FaceUserScript.camera_for(self)
			if flat_cam != null and not FaceUserScript.is_suspended(self):
				FaceUserScript.smooth_yaw(self, flat_cam, delta, FaceUserScript.DEFAULT_FOLLOW_SPEED)
		rotation.x = -PI * 0.5
		rotation.z = 0.0
		return
	if not auto_face_user or _dragging or _wall_snapped:
		return
	if _placement_state == PlacementState.SURFACE_LOCKED or _placement_state == PlacementState.ANCHORED_FALLBACK:
		return
	var cam := FaceUserScript.camera_for(self)
	if cam == null:
		return
	FaceUserScript.smooth_yaw(self, cam, delta, FaceUserScript.DEFAULT_FOLLOW_SPEED)
	_face_orbit_timer = FaceUserScript.keep_in_view(self, cam, delta, _face_orbit_timer, has_meta("face_orbit"))


## Tells the affordance pill whether the panel is being held.
func _set_affordance_dragging(value: bool) -> void:
	if _affordance != null and _affordance.has_method("set_dragging"):
		_affordance.set_dragging(value)


## Moves the panel so the grip keeps its relative position on the panel,
## while smoothly orienting around yaw so it faces the user.
func _update_single(hand: int, delta: float = 0.016) -> void:
	if not _direct_grab_mode and _xr_manager != null and _xr_manager.has_method("get_thumbstick"):
		var stick: Vector2 = _xr_manager.call("get_thumbstick", hand)
		if absf(stick.y) > 0.2:
			_depth[hand] = clampf(float(_depth.get(hand, 1.2)) + stick.y * delta * _thumbstick_depth_speed, 0.42, 3.6)
			_reel_start_depth = float(_depth[hand])
	if not _direct_grab_mode and _xr_manager != null and _xr_manager.is_using_bare_hand(hand) and _drag_start_hand_dist > 0.0:
		var reel_cam := FaceUserScript.camera_for(self)
		if reel_cam != null:
			var cur_hand_dist: float = reel_cam.global_position.distance_to(_xr_manager.get_aim_origin(hand))
			_depth[hand] = ManipulationMathScript.compute_nonlinear_reel_depth(_reel_start_depth, cur_hand_dist - _drag_start_hand_dist, 0.42, 3.2, 1.65)

	var point := Vector3.ZERO
	if _direct_grab_mode and _xr_manager != null and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			point = grab_info.get("position", Vector3.ZERO) as Vector3
	if point == Vector3.ZERO:
		var plane_hit := _point_on_drag_plane(hand)
		if plane_hit.is_empty():
			return
		point = plane_hit["position"] as Vector3
	if not _single_drag_unlocked:
		if point.distance_to(_single_drag_start_point) < SINGLE_DRAG_DEADZONE_M:
			return
		_single_drag_unlocked = true
		_offset[hand] = global_position - point
	var offset: Vector3 = _offset.get(hand, Vector3.ZERO)
	var target_pos: Vector3 = point + offset

	# A locked panel stays welded until the requested pose leaves the detach
	# cone (0.22 m off the plane or more than 30 degrees of rotation).
	if _placement_state == PlacementState.SURFACE_LOCKED:
		if not _should_detach_surface(target_pos):
			global_position = _locked_panel_pos
			rotation.y = _locked_surface_yaw
			_wall_snapped = _locked_surface_kind == "wall"
			_face_orbit_timer = 0.0
			return
		_detach_surface()

	var snapped_to_wall := false
	var shell_pose_applied := false
	var shell_pose_yaw := 0.0

	# Ergonomic spherical-shell orbit: free-dragged panels stay on a comfort
	# shell around the head so they never slide into the near dead zone.
	if orbit_shell_drag and not _direct_grab_mode and not _locked_candidate \
			and _placement_state != PlacementState.SURFACE_LOCKED:
		var shell_cam := FaceUserScript.camera_for(self)
		if shell_cam == null and is_inside_tree():
			shell_cam = get_viewport().get_camera_3d()
		if shell_cam != null:
			var head_pos: Vector3 = shell_cam.global_position
			var shell_radius: float = head_pos.distance_to(target_pos)
			var shell_pose: Dictionary = ManipulationMathScript.compute_spherical_orbit_pose(
				head_pos, target_pos, shell_radius, 0.42, 3.2)
			if shell_pose.has("position"):
				var shell_position: Vector3 = shell_pose.get("position", target_pos) as Vector3
				target_pos = shell_position
				shell_pose_yaw = float(shell_pose.get("yaw", 0.0))
				shell_pose_applied = true

	if snap_to_room_surfaces and _xr_manager != null and Time.get_ticks_msec() >= _snap_suppress_until_ms:
		var origin := _xr_manager.get_aim_origin(hand)
		var dir := _xr_manager.get_aim_direction(hand)
		var snap_eval: Dictionary = evaluate_space_wall_table_snap(
			origin,
			dir,
			target_pos,
			_snap_capture_m,
			WALL_SNAP_OFFSET_M,
			TABLE_SNAP_OFFSET_M
		)
		if bool(snap_eval.get("matched", false)):
			var hit_pos: Vector3 = snap_eval.get("hit_pos", target_pos) as Vector3
			var hit_normal: Vector3 = snap_eval.get("normal", Vector3.UP) as Vector3
			var surface_kind: String = String(snap_eval.get("kind", "wall"))
			var is_wall: bool = surface_kind == "wall"
			var snap_pos: Vector3 = snap_eval.get("snap_pos", target_pos) as Vector3
			var snap_yaw: float = float(snap_eval.get("yaw", rotation.y))
			_snap_dwell_timer += delta
			if _snap_dwell_timer >= SNAP_DWELL_SEC:
				_hide_snap_preview()
				_locked_candidate = true
				_locked_surface_kind = surface_kind
				_locked_surface_pos = hit_pos
				_locked_surface_normal = hit_normal
				target_pos = snap_pos
				if is_wall:
					_locked_surface_yaw = snap_yaw
					rotation.y = _locked_surface_yaw
					snapped_to_wall = true
				else:
					if allow_horizontal_tilt:
						_horizontal_flat = true
						set_meta("horizontal_flat", true)
						rotation.x = -PI * 0.5
						rotation.z = 0.0
						_update_tilt_orb_visuals()
					else:
						rotation.x = 0.0
						rotation.z = 0.0
				if _snap_sound_armed:
					_snap_sound_armed = false
					_play_snap_lock_sound(target_pos)
					var space_ctrl := get_space_controller()
					if space_ctrl != null and space_ctrl.has_method("notify_surface_snapped"):
						space_ctrl.call("notify_surface_snapped", name, surface_kind, target_pos)
			else:
				_show_snap_preview(snap_pos, snap_yaw if is_wall else rotation.y)
		else:
			_reset_snap_candidate()

	if shell_pose_applied and not snapped_to_wall and not _locked_candidate:
		rotation.y = lerp_angle(rotation.y, shell_pose_yaw, clampf(delta * _panel_drag_yaw_follow_speed, 0.0, 1.0))
		if dynamic_angular_scaling:
			var scale_cam := FaceUserScript.camera_for(self)
			if scale_cam == null and is_inside_tree():
				scale_cam = get_viewport().get_camera_3d()
			if scale_cam != null:
				var view_distance: float = scale_cam.global_position.distance_to(target_pos)
				_dynamic_scale_mult = ManipulationMathScript.compute_dynamic_angular_scale(
					view_distance, maxf(_drag_start_view_distance, 0.42), 0.68, 1.65)
				_apply_total_scale()

	if allow_horizontal_tilt and not snapped_to_wall and _xr_manager != null:
		var tilt_cam := FaceUserScript.camera_for(self)
		var aim_d: Vector3 = _xr_manager.get_aim_direction(hand)
		var drop_m: float = (tilt_cam.global_position.y - target_pos.y) if tilt_cam != null else 0.0
		if not _horizontal_flat and ((drop_m >= 0.44 and aim_d.y <= -0.50) or drop_m >= 0.56):
			_horizontal_flat = true
			set_meta("horizontal_flat", true)
			_update_tilt_orb_visuals()
		elif _horizontal_flat and drop_m <= 0.24 and aim_d.y >= -0.28:
			_horizontal_flat = false
			set_meta("horizontal_flat", false)
			_update_tilt_orb_visuals()
		var desired_pitch := -PI * 0.5 if _horizontal_flat else 0.0
		rotation.x = lerp_angle(rotation.x, desired_pitch, clampf(delta * 8.0, 0.0, 1.0))
		rotation.z = 0.0

	var step_dist: float = global_position.distance_to(target_pos)
	if _locked_candidate or snapped_to_wall or step_dist > 0.6:
		global_position = target_pos
	else:
		var follow_rate: float = lerpf(12.0, 28.0, clampf(step_dist / 0.08, 0.0, 1.0))
		global_position = global_position.lerp(target_pos, clampf(1.0 - exp(-follow_rate * delta), 0.0, 1.0))
	_wall_snapped = snapped_to_wall
	_face_orbit_timer = 0.0
	if _locked_candidate:
		_locked_panel_pos = target_pos
		_locked_surface_yaw = rotation.y

	if not snapped_to_wall and auto_face_user and not _wall_snapped:
		# Natural arc: panel smoothly turns towards user as you move it around your space
		var cam := FaceUserScript.camera_for(self)
		if cam != null:
			var to_cam := cam.global_position - global_position
			to_cam.y = 0.0
			if to_cam.length_squared() > 0.04:
				var target_yaw := atan2(to_cam.x, to_cam.z)
				rotation.y = lerp_angle(rotation.y, target_yaw, clampf(delta * _panel_drag_yaw_follow_speed, 0.0, 1.0))


## True once the dragged pose leaves the detach hysteresis of the locked
## surface: more than [member _snap_detach_m] off the plane, or more than
## [constant SNAP_DETACH_ANGLE_DEG] of rotation around it.
func _should_detach_surface(target_pos: Vector3) -> bool:
	var aim_now := Vector3.ZERO
	if _xr_manager != null and _dragging_hand >= 0:
		aim_now = _xr_manager.get_aim_direction(_dragging_hand)
	return should_detach_locked_surface(
		target_pos,
		_locked_surface_pos,
		_locked_surface_normal,
		_locked_panel_pos,
		_locked_grab_dir,
		_locked_aim_dir,
		aim_now,
		_snap_detach_m,
		SNAP_DETACH_ANGLE_DEG
	)


## Leaves the anchored surface with a short micro-pop and resumes free dragging.
func _detach_surface() -> void:
	_wall_snapped = false
	_locked_candidate = false
	_locked_surface_kind = ""
	_locked_aim_dir = Vector3.ZERO
	_snap_dwell_timer = 0.0
	_snap_sound_armed = true
	_hide_snap_preview()
	_snap_suppress_until_ms = Time.get_ticks_msec() + 400
	set_meta("surface_locked", false)
	_placement_state = PlacementState.DRAGGING
	_play_detach_pop()
	set_meta("last_explicit_intent_ms", Time.get_ticks_msec())
	placement_state_changed.emit(get_placement_state(), {})


## 0.3 s spring-like pop when the panel is pulled off a surface.
func _play_detach_pop() -> void:
	if not is_inside_tree():
		return
	if _detach_pop_tween != null and _detach_pop_tween.is_valid():
		_detach_pop_tween.kill()
	_sync_user_scale_from_current()
	_detach_pop_mult = 1.0
	_apply_total_scale()
	if VisionOSMotionScript.reduced_motion:
		return
	_detach_pop_tween = create_tween()
	_detach_pop_tween.tween_method(_set_detach_pop_mult, 1.0, 1.03, 0.10).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_detach_pop_tween.tween_method(_set_detach_pop_mult, 1.03, 1.0, 0.20).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


func _sync_user_scale_from_current() -> void:
	var divisor: float = maxf(_dynamic_scale_mult * _detach_pop_mult, 0.001)
	_user_scale_mult = clampf(scale.x / divisor, 0.05, 16.0)


func _apply_total_scale() -> void:
	var total: float = maxf(_user_scale_mult * _dynamic_scale_mult * _detach_pop_mult, 0.05)
	scale = Vector3(total, total, total)


func _set_detach_pop_mult(value: float) -> void:
	_detach_pop_mult = value
	_apply_total_scale()


func _reset_detach_pop() -> void:
	if _detach_pop_tween != null and _detach_pop_tween.is_valid():
		_detach_pop_tween.kill()
	_detach_pop_tween = null
	_detach_pop_mult = 1.0


func _restore_user_scale_after_drag() -> void:
	var needs_apply: bool = not is_equal_approx(_dynamic_scale_mult, 1.0) \
		or not is_equal_approx(_detach_pop_mult, 1.0)
	if not is_equal_approx(_dynamic_scale_mult, 1.0):
		_user_scale_mult = clampf(_user_scale_mult * _dynamic_scale_mult, 0.35, 3.0)
	_reset_detach_pop()
	_dynamic_scale_mult = 1.0
	if needs_apply:
		_apply_total_scale()


## Preview ghost at the candidate wall/table snap pose while the dwell timer
## is filling. Plays the preview cue once per fresh candidate.
func _show_snap_preview(at_pos: Vector3, yaw: float) -> void:
	if _snap_preview_mesh == null:
		_setup_snap_preview()
	if _snap_preview_mesh == null:
		return
	var xform := Transform3D(Basis(Vector3.UP, yaw), at_pos)
	if is_inside_tree():
		_snap_preview_mesh.global_transform = xform
	else:
		_snap_preview_mesh.transform = xform
	_snap_preview_mesh.visible = true
	if not _snap_preview_active:
		_snap_preview_active = true
		_play_snap_preview_sound(at_pos)


func _hide_snap_preview() -> void:
	_snap_preview_active = false
	if _snap_preview_mesh != null:
		_snap_preview_mesh.visible = false


func _play_snap_preview_sound(at_pos: Vector3) -> void:
	if not is_inside_tree():
		return
	var audio: Object = SpatialAudioScript.new()
	if audio != null and audio.has_method("play_snap_preview"):
		audio.call("play_snap_preview", get_tree(), at_pos)
		if audio is Node:
			(audio as Node).free()
		return
	if audio is Node:
		(audio as Node).free()


func _setup_snap_preview() -> void:
	if _snap_preview_mesh != null:
		return
	var ghost := MeshInstance3D.new()
	ghost.name = "SnapPreviewGhost"
	var quad := QuadMesh.new()
	quad.size = panel_size + Vector2(0.025, 0.025)
	ghost.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(0.92, 0.96, 1.0, 0.24)
	ghost.material_override = mat
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.top_level = true
	ghost.visible = false
	add_child(ghost)
	_snap_preview_mesh = ghost


func _lock_current_surface() -> void:
	_hide_snap_preview()
	if _locked_surface_kind.is_empty():
		_locked_surface_kind = "wall" if _wall_snapped else "table"
	var offset: float = WALL_SNAP_OFFSET_M if _locked_surface_kind == "wall" else TABLE_SNAP_OFFSET_M
	if _locked_surface_pos == Vector3.ZERO:
		_locked_surface_pos = global_position - _locked_surface_normal * offset
	_locked_panel_pos = global_position
	_locked_surface_yaw = rotation.y
	_wall_snapped = _locked_surface_kind == "wall"
	set_meta("surface_locked", true)
	set_meta("surface_locked_normal", _locked_surface_normal)
	_placement_state = PlacementState.SURFACE_LOCKED
	placement_state_changed.emit(get_placement_state(), get_surface_anchor_record())


func _reset_snap_candidate() -> void:
	_snap_dwell_timer = 0.0
	_locked_candidate = false
	_locked_surface_kind = ""
	_snap_sound_armed = true
	_hide_snap_preview()


func _play_snap_lock_sound(at_pos: Vector3) -> void:
	var audio: Object = SpatialAudioScript.new()
	if audio != null and audio.has_method("play_snap_lock"):
		audio.call("play_snap_lock", get_tree(), at_pos)
		if audio is Node:
			(audio as Node).free()
		return
	if audio is Node:
		(audio as Node).free()
	SpatialAudioScript.play_grab(get_tree(), at_pos)


func _set_placement_state(state: int, surface_meta: Dictionary = {}) -> void:
	var changed: bool = _placement_state != state
	_placement_state = state
	if changed:
		placement_state_changed.emit(get_placement_state(), surface_meta)


func get_placement_state() -> String:
	match _placement_state:
		PlacementState.DRAGGING:
			return "dragging"
		PlacementState.SURFACE_LOCKED:
			return "surface_locked"
		PlacementState.ANCHORED_FALLBACK:
			return "anchored_fallback"
		_:
			return "floating_auto_face"


## Releases a persistent surface lock so idle auto-facing resumes.
func unlock_surface() -> void:
	if _placement_state != PlacementState.SURFACE_LOCKED:
		return
	_wall_snapped = false
	_locked_candidate = false
	_locked_surface_kind = ""
	_snap_dwell_timer = 0.0
	_hide_snap_preview()
	set_meta("surface_locked", false)
	set_meta("last_explicit_intent_ms", Time.get_ticks_msec())
	_set_placement_state(PlacementState.DRAGGING if _dragging else PlacementState.FLOATING_AUTO_FACE, {})


## Persistent, serialisable description of the current surface anchor.
func get_surface_anchor_record() -> Dictionary:
	return {
		"placement_state": get_placement_state(),
		"surface_locked": _placement_state == PlacementState.SURFACE_LOCKED,
		"kind": _locked_surface_kind,
		"surface_position": _locked_surface_pos,
		"surface_normal": _locked_surface_normal,
		"panel_position": global_position,
		"panel_rotation_y": rotation.y,
		"offset_m": WALL_SNAP_OFFSET_M if _locked_surface_kind == "wall" else TABLE_SNAP_OFFSET_M,
		"capture_m": _snap_capture_m,
		"detach_m": _snap_detach_m,
	}


## Restores the pose and lock stored by [method get_surface_anchor_record].
func apply_surface_anchor_record(rec: Dictionary) -> void:
	if rec.is_empty():
		return
	var pos_value: Variant = rec.get("panel_position", null)
	if pos_value is Vector3:
		global_position = pos_value
	var yaw_value: Variant = rec.get("panel_rotation_y", null)
	if yaw_value is float or yaw_value is int:
		rotation.y = float(yaw_value)
	var normal_value: Variant = rec.get("surface_normal", null)
	if normal_value is Vector3:
		var normal: Vector3 = (normal_value as Vector3).normalized()
		if normal.length_squared() > 0.5:
			_locked_surface_normal = normal
	var surface_value: Variant = rec.get("surface_position", null)
	if surface_value is Vector3:
		_locked_surface_pos = surface_value
	var kind_value: Variant = rec.get("kind", null)
	if kind_value is String:
		_locked_surface_kind = kind_value
	var state_name: String = String(rec.get("placement_state", get_placement_state()))
	var locked: bool = bool(rec.get("surface_locked", state_name == "surface_locked"))
	if locked or state_name == "surface_locked":
		_locked_candidate = true
		_locked_panel_pos = global_position
		_locked_surface_yaw = rotation.y
		_wall_snapped = _locked_surface_kind == "wall"
		set_meta("surface_locked", true)
		set_meta("surface_locked_normal", _locked_surface_normal)
		_set_placement_state(PlacementState.SURFACE_LOCKED, get_surface_anchor_record())
	elif state_name == "anchored_fallback":
		_set_placement_state(PlacementState.ANCHORED_FALLBACK, get_surface_anchor_record())
	else:
		_wall_snapped = false
		_locked_candidate = false
		_locked_surface_kind = ""
		set_meta("surface_locked", false)
		_set_placement_state(PlacementState.FLOATING_AUTO_FACE, {})


# --- Bimanual manipulation -------------------------------------------------

func _bimanual_point(hand: int) -> Dictionary:
	var d: float = float(_depth.get(hand, 0.0))
	if d <= 0.0 and _xr_manager != null and _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return {"position": gp}
	return _point_on_drag_plane(hand)


func _begin_bimanual() -> void:
	var a := _bimanual_point(_dragging_hand)
	var b := _bimanual_point(_second_hand)
	if a.is_empty() or b.is_empty():
		return
	var pa: Vector3 = a["position"]
	var pb: Vector3 = b["position"]
	_bimanual_start_distance = maxf(pa.distance_to(pb), GRIP_MIN_DISTANCE)
	_bimanual_start_angle = _yaw_between(pa, pb)
	_bimanual_start_scale = scale
	_bimanual_start_user_mult = _user_scale_mult
	_bimanual_start_rotation = rotation.y
	_bimanual_mid_offset = global_position - (pa + pb) * 0.5
	_bimanual_scale_unlocked = false
	_bimanual_rot_unlocked = false
	_bimanual_rebaseline_needed = false
	_reset_detach_pop()
	if _xr_manager != null and _xr_manager.has_method("pulse_haptic"):
		_xr_manager.call("pulse_haptic", _dragging_hand, 120.0, 0.22, 0.04)
		_xr_manager.call("pulse_haptic", _second_hand, 120.0, 0.22, 0.04)


func _update_bimanual(delta: float = 0.016) -> void:
	var a := _bimanual_point(_dragging_hand)
	var b := _bimanual_point(_second_hand)
	if a.is_empty() or b.is_empty():
		return
	var pa: Vector3 = a["position"]
	var pb: Vector3 = b["position"]
	var span_m: float = pa.distance_to(pb)
	if span_m < 0.13:
		_bimanual_rebaseline_needed = true
		return
	if _bimanual_rebaseline_needed:
		if span_m < 0.15:
			return
		_bimanual_rebaseline_needed = false
		_begin_bimanual()
		return
	if _bimanual_scale_enabled:
		var distance := span_m
		var ratio := distance / maxf(_bimanual_start_distance, GRIP_MIN_DISTANCE)
		if not _bimanual_scale_unlocked:
			_bimanual_scale_unlocked = absf(distance - _bimanual_start_distance) >= BIMANUAL_SCALE_DEADZONE_M \
				or absf(ratio - 1.0) >= BIMANUAL_SCALE_DEADZONE_RATIO
		if _bimanual_scale_unlocked:
			var clamped_ratio: float = clampf(ratio, 0.45, 2.5)
			scale = _bimanual_start_scale * clamped_ratio
			_user_scale_mult = maxf(_bimanual_start_user_mult * clamped_ratio, 0.05)
	if _bimanual_rotate_enabled:
		var angle := _yaw_between(pa, pb)
		var angle_delta: float = wrapf(angle - _bimanual_start_angle, -PI, PI)
		if not _bimanual_rot_unlocked:
			_bimanual_rot_unlocked = absf(angle_delta) >= deg_to_rad(BIMANUAL_ROTATE_DEADZONE_DEG)
		if _bimanual_rot_unlocked:
			rotation.y = _bimanual_start_rotation + angle_delta
	# The panel follows the midpoint of both grips smoothly without popping.
	var mid_target: Vector3 = ((pa + pb) * 0.5) + _bimanual_mid_offset
	global_position = global_position.lerp(mid_target, clampf(1.0 - exp(-18.0 * delta), 0.0, 1.0))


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
	if _grab_bar_root != null:
		_bottom_bar.visible = false
		_sync_colliders_enabled()
		return
	if value:
		_bottom_bar.visible = true
		if _bar_root != null:
			_bar_root.visible = true
			VisionOSMotionScript.fade_in(_bar_root)
		_sync_colliders_enabled()
		return
	if _bar_root == null:
		_bottom_bar.visible = false
		_sync_colliders_enabled()
		return
	var tween := VisionOSMotionScript.fade_out(_bar_root)
	if tween == null:
		_bottom_bar.visible = false
		_sync_colliders_enabled()
		return
	tween.finished.connect(_on_bottom_bar_fade_out_finished)


func _on_bottom_bar_fade_out_finished() -> void:
	if _bottom_bar_visible:
		return
	if _bottom_bar != null:
		_bottom_bar.visible = false
	_sync_colliders_enabled()


## Emits close_requested; the workspace decides what to do with it.
func request_close() -> void:
	SpatialAudioScript.play_chime(get_tree(), global_position)
	close_requested.emit()


func _apply_surface_size() -> void:
	if _surface != null and _surface.mesh is QuadMesh:
		if not _surface.mesh.has_meta("_spatial_unique"):
			var dup_mesh: QuadMesh = (_surface.mesh as QuadMesh).duplicate() as QuadMesh
			dup_mesh.set_meta("_spatial_unique", true)
			_surface.mesh = dup_mesh
		(_surface.mesh as QuadMesh).size = panel_size
	if _collider != null and is_instance_valid(_collider):
		for child in _collider.get_children():
			if child is CollisionShape3D:
				var cshape := child as CollisionShape3D
				if cshape.shape is BoxShape3D:
					if not cshape.shape.has_meta("_spatial_unique"):
						var dup_box: BoxShape3D = (cshape.shape as BoxShape3D).duplicate() as BoxShape3D
						dup_box.set_meta("_spatial_unique", true)
						cshape.shape = dup_box
					(cshape.shape as BoxShape3D).size = Vector3(panel_size.x, panel_size.y, 0.02)
				break


## True while the panel is being dragged with grip or pinch.
func is_dragging() -> bool:
	return _dragging


## True while a corner handle is actively resizing the panel.
func is_resizing() -> bool:
	return _resizing_corner


# --- visionOS integration ---------------------------------------------------

## Wires the visionOS helpers into the panel: button theme, hover elevation,
## fades and the window traffic lights. Safe to call when the scene has no
## SubViewport: every step is optional.
func _setup_visionos_ui() -> void:
	if _visionos_ui_ready:
		return
	_visionos_ui_ready = true
	var panel_viewport := _get_panel_viewport()
	if panel_viewport != null:
		# Embedded popup menus (overflow "." buttons, selects) must draw inside
		# the spatial panel SubViewport instead of spawning host OS windows.
		panel_viewport.gui_embed_subwindows = true
	_panel_root = _find_viewport_root()
	_content_root = _find_content_root()
	_bar_root = _find_bar_root()
	_apply_visionos_theme()
	_bind_control_feedback()
	# Minimal visionOS chrome: GrabBar + CloseOrb (+ hover-only resize corners).
	# The legacy traffic lights at the top-right duplicated close and exposed a
	# no-op minimize button, so every window now owns only its content controls.


## Root Control of the panel SubViewport, when the scene exposes one.
func _find_viewport_root() -> Control:
	var viewport := _get_panel_viewport()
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
	var viewport := _get_panel_viewport()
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
	# A welded panel must not drift off its plane, and direct near-field (finger
	# poke) interactions must not move the surface under the fingertip.
	if _placement_state == PlacementState.SURFACE_LOCKED or _is_near_field_pointer_active():
		if not is_zero_approx(_elevation_amount):
			_set_elevation(0.0)
		return
	var target := 0.0
	if not _hovered_buttons.is_empty() or not _focused_buttons.is_empty():
		target = _hover_elevation_m
	if is_equal_approx(target, _elevation_amount):
		return
	_set_elevation(target)


## True while any hand is driving a direct near-field interaction on a panel.
func _is_near_field_pointer_active() -> bool:
	if _xr_manager == null or not _xr_manager.has_method("is_near_field_interaction"):
		return false
	for hand: int in HANDS:
		if bool(_xr_manager.call("is_near_field_interaction", hand)):
			return true
	return false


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
	if has_meta(_ELEVATION_TWEEN_META):
		var tween := get_meta(_ELEVATION_TWEEN_META) as Tween
		if tween != null and tween.is_valid():
			tween.kill()
		remove_meta(_ELEVATION_TWEEN_META)
	if has_meta(_ELEVATION_BASE_META):
		var stored: Variant = get_meta(_ELEVATION_BASE_META)
		if stored is float or stored is int:
			position.y = float(stored)
		remove_meta(_ELEVATION_BASE_META)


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
	controls.apply_styles()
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


## Shows or hides the quad, grab bar and colliders together.
func _set_surface_shown(value: bool) -> void:
	if _surface != null:
		_surface.visible = value
	if _shadow_mesh != null:
		_shadow_mesh.visible = value
	if _grab_bar_root != null:
		_grab_bar_root.visible = value and _grab_bar_enabled
	if _collider != null:
		_collider.visible = value
	if not value:
		for h in _corner_handles:
			h.visible = false
		_hide_snap_preview()
	_sync_colliders_enabled()


func _set_area_enabled(area: Area3D, active: bool) -> void:
	if area == null or not is_instance_valid(area):
		return
	area.collision_layer = 2 if active else 0
	area.monitorable = active


func _sync_colliders_enabled() -> void:
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	var active: bool = vis and _panel_visible
	if _grab_bar_root != null and _bottom_bar != null:
		_bottom_bar.visible = false
	_set_area_enabled(_collider, active)
	_set_area_enabled(_grab_bar_area, active and _grab_bar_enabled)
	_set_area_enabled(_close_orb_area, active and _grab_bar_enabled)
	_set_area_enabled(_tilt_orb_area, active and _grab_bar_enabled and allow_horizontal_tilt)
	if _tilt_orb_mesh != null:
		_tilt_orb_mesh.visible = active and _grab_bar_enabled and allow_horizontal_tilt
	var bottom_bar_collider: Area3D = null
	if _bottom_bar != null:
		bottom_bar_collider = _bottom_bar.get_node_or_null("BarCollider") as Area3D
		if bottom_bar_collider == null:
			bottom_bar_collider = _bottom_bar.find_child("BarCollider", true, false) as Area3D
	var bottom_bar_active: bool = active and _bottom_bar != null and _bottom_bar.visible and _bottom_bar_visible
	_set_area_enabled(bottom_bar_collider, bottom_bar_active)
	var corners_active := active and (_panel_shape != "circle") and (_panel_hovered or _resizing_corner) and not _dragging
	for area: Area3D in _corner_areas:
		_set_area_enabled(area, corners_active)


func set_grab_bar_visible(show: bool) -> void:
	_grab_bar_enabled = show
	if _grab_bar_root != null:
		_grab_bar_root.visible = show and _panel_visible
	_sync_colliders_enabled()


func apply_spatial_settings(settings: Dictionary) -> void:
	if settings.has("panel_wall_snap"):
		snap_to_room_surfaces = bool(settings.get("panel_wall_snap", true))
	if settings.has("panel_auto_face_user"):
		auto_face_user = bool(settings.get("panel_auto_face_user", true))
	if settings.has("grab_bar_visible"):
		set_grab_bar_visible(bool(settings.get("grab_bar_visible", true)))
	apply_interaction_rules(settings)


func apply_interaction_rules(rules: Dictionary) -> void:
	if rules.has("bimanual_scale_enabled"):
		_bimanual_scale_enabled = bool(rules.get("bimanual_scale_enabled", true))
	if rules.has("bimanual_rotate_enabled"):
		_bimanual_rotate_enabled = bool(rules.get("bimanual_rotate_enabled", true))
	if rules.has("thumbstick_depth_speed"):
		_thumbstick_depth_speed = clampf(float(rules.get("thumbstick_depth_speed", 1.6)), 0.4, 4.0)
	if rules.has("panel_drag_yaw_follow_speed"):
		_panel_drag_yaw_follow_speed = clampf(float(rules.get("panel_drag_yaw_follow_speed", 6.0)), 1.0, 14.0)
	if rules.has("panel_wall_snap_offset_cm"):
		_panel_wall_snap_offset_m = clampf(float(rules.get("panel_wall_snap_offset_cm", 4.5)) * 0.01, 0.015, 0.12)
	if rules.has("snap_capture_cm"):
		_snap_capture_m = clampf(float(rules.get("snap_capture_cm", SNAP_CAPTURE_DEFAULT_M * 100.0)) * 0.01, 0.05, 0.18)
	if rules.has("snap_detach_cm"):
		_snap_detach_m = clampf(float(rules.get("snap_detach_cm", SNAP_DETACH_DEFAULT_M * 100.0)) * 0.01, 0.14, 0.35)
	if rules.has("hover_elevation_mm"):
		_hover_elevation_m = clampf(float(rules.get("hover_elevation_mm", 8.0)) * 0.001, 0.0, 0.020)
	if rules.has("hover_dwell_detail_sec") and _hover_dwell != null:
		_hover_dwell.set_detail_delay_sec(float(rules.get("hover_dwell_detail_sec", 8.0)))
	if rules.has("focus_dim_alpha"):
		_focus_dim_alpha = clampf(float(rules.get("focus_dim_alpha", 0.82)), 0.45, 1.0)
	if rules.has("orbit_shell_windows"):
		orbit_shell_drag = bool(rules.get("orbit_shell_windows", true))
	if rules.has("dynamic_angular_scaling"):
		dynamic_angular_scaling = bool(rules.get("dynamic_angular_scaling", true))


# --- VisionOS Glass Surface, SDF Shadow, Near-Field Grab & Corner Resize ---

func set_focus_dim(dimmed: bool) -> void:
	if _glass_material == null:
		return
	var target := _focus_dim_alpha if dimmed else 1.0
	if _focus_tween != null and _focus_tween.is_valid():
		_focus_tween.kill()
	if not is_inside_tree() or VisionOSMotionScript.reduced_motion:
		_glass_material.set_shader_parameter("focus_dim", target)
		return
	var cur: float = float(_glass_material.get_shader_parameter("focus_dim"))
	_focus_tween = create_tween()
	_focus_tween.tween_method(
		func(v: float) -> void:
			if _glass_material != null:
				_glass_material.set_shader_parameter("focus_dim", v),
		cur,
		target,
		0.18
	)


func get_glass_material() -> ShaderMaterial:
	return _glass_material


## MR Safeguard visual alpha (clamped 0.05..1.0)
## Applies to the glass shader's panel_alpha uniform, preserving focus_dim/hover_mix behavior.
func set_mr_safeguard_alpha(alpha: float) -> void:
	var clamped := clampf(alpha, 0.05, 1.0)
	if is_equal_approx(_mr_safeguard_alpha, clamped):
		return
	_mr_safeguard_alpha = clamped
	if _glass_material != null:
		_glass_material.set_shader_parameter("panel_alpha", clamped)


func get_mr_safeguard_alpha() -> float:
	return _mr_safeguard_alpha


func _on_bridge_hover_changed(hovering: bool) -> void:
	_panel_hovered = hovering
	if _hover_dwell != null:
		var ptr_px: Vector2 = _current_bridge_pointer_px()
		_hover_dwell.set_hovering(hovering, ptr_px)
	_update_corner_visibility()
	if hovering:
		panel_focused.emit(self)
	# Hover is an interaction: switch to the always-on path (or back to a
	# single idle pulse) on the same event instead of waiting for _process.
	_sync_viewport_update_mode()
	if _glass_material == null:
		return
	var target := 1.0 if hovering else 0.0
	if _hover_mix_tween != null and _hover_mix_tween.is_valid():
		_hover_mix_tween.kill()
	if _shadow_mesh != null:
		_shadow_mesh.position.z = -0.022 if (hovering or _dragging) else -0.014
	if not is_inside_tree() or VisionOSMotionScript.reduced_motion:
		_glass_material.set_shader_parameter("hover_mix", target)
		return
	var cur: float = float(_glass_material.get_shader_parameter("hover_mix"))
	_hover_mix_tween = create_tween()
	_hover_mix_tween.tween_method(
		func(v: float) -> void:
			if _glass_material != null:
				_glass_material.set_shader_parameter("hover_mix", v),
		cur,
		target,
		0.16
	)


func _current_bridge_pointer_px() -> Vector2:
	var bridge := _get_bridge()
	if bridge != null and bridge.has_method("get_pointer_position"):
		var pv: Variant = bridge.call("get_pointer_position")
		if pv is Vector2:
			return pv as Vector2
	return Vector2(-1.0, -1.0)


func _update_hover_dwell(delta: float) -> void:
	if _hover_dwell == null or not _panel_hovered or _dragging or _resizing_corner:
		return
	_hover_dwell.step(delta, _current_bridge_pointer_px())


func _on_dwell_state_changed(_new_state: int, _prev_state: int) -> void:
	if _hover_dwell != null:
		dwell_state_changed.emit(_hover_dwell.get_state_name())


func _on_brief_hover_changed(_active: bool) -> void:
	pass


func _on_detail_expanded_changed(expanded: bool, reason: String) -> void:
	if _content_root != null and is_instance_valid(_content_root):
		for child in _content_root.get_children():
			if child != null and is_instance_valid(child) and child.has_method("set_detail_expanded"):
				child.call("set_detail_expanded", expanded)
	detail_expanded_changed.emit(expanded, reason)


func get_hover_dwell():
	return _hover_dwell


func get_dwell_state() -> String:
	return _hover_dwell.get_state_name() if _hover_dwell != null else "rest"


func is_detail_expanded() -> bool:
	return _hover_dwell.is_detail_expanded() if _hover_dwell != null else false


func get_dwell_progress() -> float:
	return _hover_dwell.get_dwell_progress() if _hover_dwell != null else 0.0


func set_detail_expanded(expanded: bool, reason: String = "api") -> void:
	if _hover_dwell != null:
		_hover_dwell.set_focused_detail(expanded, reason)


func set_dwell_metadata(meta: Dictionary) -> void:
	_dwell_metadata = meta.duplicate(true)


func get_dwell_metadata() -> Dictionary:
	return _dwell_metadata.duplicate(true)


func advance_dwell_for_test(delta: float, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> String:
	if _hover_dwell == null:
		return "rest"
	_panel_hovered = true
	if not _hover_dwell.is_hovering():
		_hover_dwell.set_hovering(true, pointer_px)
	_hover_dwell.step(delta, pointer_px)
	return _hover_dwell.get_state_name()


func _on_bridge_clicked() -> void:
	panel_clicked.emit(self)
	panel_focused.emit(self)


func _setup_drop_shadow() -> void:
	if _surface == null or _shadow_mesh != null:
		return
	var shadow := MeshInstance3D.new()
	shadow.name = "DropShadow"
	var q := QuadMesh.new()
	q.size = panel_size + Vector2(0.08, 0.08)
	shadow.mesh = q
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = _get_shadow_texture()
	mat.albedo_color = Color(0.0, 0.02, 0.06, 0.42)
	shadow.material_override = mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.position = Vector3(0.0, -0.008, -0.014)
	add_child(shadow)
	_shadow_mesh = shadow


static func _get_shadow_texture() -> ImageTexture:
	if _shadow_texture != null:
		return _shadow_texture
	var sz := 64
	var img := Image.create_empty(sz, sz, false, Image.FORMAT_RGBA8)
	var half := Vector2(float(sz) * 0.5, float(sz) * 0.5)
	var inner := half * 0.68
	var rad := float(sz) * 0.14
	for y in sz:
		for x in sz:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - half
			var q := Vector2(maxf(absf(p.x) - (inner.x - rad), 0.0), maxf(absf(p.y) - (inner.y - rad), 0.0))
			var d := q.length() + minf(maxf(absf(p.x) - (inner.x - rad), absf(p.y) - (inner.y - rad)), 0.0) - rad
			var t := clampf(1.0 - (d / (float(sz) * 0.28)), 0.0, 1.0)
			var alpha := t * t * 0.85
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_shadow_texture = ImageTexture.create_from_image(img)
	return _shadow_texture


func _setup_corner_resizers() -> void:
	if not _corner_handles.is_empty():
		return
	var positions := [
		Vector3(-panel_size.x * 0.5, -panel_size.y * 0.5, 0.016),
		Vector3(panel_size.x * 0.5, -panel_size.y * 0.5, 0.016),
	]
	for idx in positions.size():
		var dot := MeshInstance3D.new()
		dot.name = "CornerResizer%d" % idx
		var sp := SphereMesh.new()
		sp.radius = 0.012
		sp.height = 0.024
		sp.radial_segments = 12
		sp.rings = 6
		dot.mesh = sp
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.75, 0.92, 1.0, 0.85)
		dot.material_override = mat
		dot.position = positions[idx]
		dot.visible = false
		add_child(dot)
		_corner_handles.append(dot)

		var area := Area3D.new()
		area.name = "CornerArea%d" % idx
		area.collision_layer = 2
		area.collision_mask = 0
		area.monitorable = true
		var sh := CollisionShape3D.new()
		var bx := BoxShape3D.new()
		bx.size = Vector3(0.055, 0.055, 0.025)
		sh.shape = bx
		area.add_child(sh)
		dot.add_child(area)
		_corner_areas.append(area)


func _update_corner_visibility() -> void:
	var show_handles := (_panel_shape != "circle") and (_panel_hovered or _resizing_corner) and not _dragging and _panel_visible
	for h in _corner_handles:
		h.visible = show_handles
	_sync_colliders_enabled()


func _setup_grab_bar() -> void:
	if _grab_bar_root != null:
		return
	var bar_w := clampf(panel_size.x * 0.34, 0.18, 0.34)
	_grab_bar_half_w = clampf(panel_size.x * 0.24, 0.14, 0.23)
	var col_w := maxf(bar_w + 0.06, clampf(panel_size.x * 0.50, 0.28, 0.48))
	var chrome := get_surface_chrome()
	chrome.attach(self, Vector3(0.0, -panel_size.y * 0.5 - 0.044, 0.016), bar_w, col_w, true, 0.0075, 0.042)
	chrome.half_width = _grab_bar_half_w
	_grab_bar_root = chrome.root
	_grab_bar_root.name = "GrabBar"
	_grab_bar_mesh = chrome.grab_bar_mesh
	_grab_bar_mat = chrome.grab_bar_mat
	_grab_bar_area = chrome.grab_bar_area
	_close_orb_mesh = chrome.close_orb_mesh
	_close_orb_mat = chrome.close_orb_mat
	_close_orb_area = chrome.close_orb_area
	_setup_tilt_orb(bar_w)


func _setup_tilt_orb(bar_w: float) -> void:
	if _grab_bar_root == null or _tilt_orb_mesh != null:
		return
	var orb := MeshInstance3D.new()
	orb.name = "TiltOrb"
	var sp := SphereMesh.new()
	sp.radius = 0.013
	sp.height = 0.026
	sp.radial_segments = 16
	sp.rings = 8
	orb.mesh = sp
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.95, 0.94, 0.96, 0.50)
	orb.material_override = mat
	orb.position = Vector3(bar_w * 0.5 + 0.042, 0.0, 0.0)
	orb.visible = allow_horizontal_tilt and _grab_bar_enabled
	_grab_bar_root.add_child(orb)
	_tilt_orb_mesh = orb
	_tilt_orb_mat = mat

	var area := Area3D.new()
	area.name = "TiltOrbCollider"
	area.collision_layer = 2 if orb.visible else 0
	area.collision_mask = 0
	area.monitorable = orb.visible
	var sh := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(0.056, 0.056, 0.036)
	sh.shape = b
	area.add_child(sh)
	orb.add_child(area)
	_tilt_orb_area = area
	_update_tilt_orb_visuals()


func _update_tilt_orb_visuals() -> void:
	if _tilt_orb_mat == null:
		return
	if _horizontal_flat:
		_tilt_orb_mat.albedo_color = Color(0.38, 0.88, 0.78, 1.0 if _tilt_orb_hovered else 0.90)
	else:
		_tilt_orb_mat.albedo_color = Color(0.95, 0.94, 0.96, 0.95 if _tilt_orb_hovered else 0.50)


func _update_grab_bar_and_close() -> void:
	if _grab_bar_root == null or _xr_manager == null:
		return
	var state: Dictionary = get_surface_chrome().update_interaction(_xr_manager, self, _dragging, true)
	_grab_bar_hovered = bool(state.get("hovered_bar", false))
	_close_orb_hovered = bool(state.get("hovered_close", false))
	if bool(state.get("close_requested", false)):
		request_close()
		return
	if not allow_horizontal_tilt or _tilt_orb_area == null or _tilt_orb_area.collision_layer == 0:
		return
	var hovered := false
	for hand: int in HANDS:
		if not _xr_manager.is_trigger_pressed(hand):
			_tilt_consumed[hand] = false
		var hit_orb := false
		var origin := _xr_manager.get_aim_origin(hand)
		var dir := _xr_manager.get_aim_direction(hand)
		if dir.length_squared() > 0.0001 and get_world_3d() != null:
			var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			var res: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if not res.is_empty() and res.get("collider") == _tilt_orb_area:
				hit_orb = true
		if not hit_orb and _xr_manager.has_method("get_hand_index_tip_position"):
			var tip_i: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
			if bool(tip_i.get("active", false)):
				var tp: Vector3 = tip_i.get("position", Vector3.ZERO) as Vector3
				if tp.distance_to(_tilt_orb_mesh.global_position) <= 0.036:
					hit_orb = true
		if hit_orb:
			hovered = true
			if _xr_manager.is_trigger_just_pressed(hand) and not _tilt_consumed[hand]:
				_tilt_consumed[hand] = true
				toggle_horizontal_flat(true)
				SpatialAudioScript.play_mode_switch(get_tree(), global_position)
	if hovered != _tilt_orb_hovered:
		_tilt_orb_hovered = hovered
		_update_tilt_orb_visuals()


func _hit_on_grab_bar(hand: int) -> Dictionary:
	return get_surface_chrome().hit_grab_bar(_xr_manager, hand, self, true, 0.032, 0.055, 0.070)


func _hit_on_close_orb(hand: int) -> bool:
	return get_surface_chrome().hit_close_orb(_xr_manager, hand, self)


func _near_hand_grab_hit(hand: int) -> Dictionary:
	if _xr_manager == null or not _xr_manager.has_method("get_hand_grab_point"):
		return {}
	var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
	if not bool(grab_info.get("active", false)):
		return {}
	var margin: float = DIRECT_GRAB_MARGIN
	if _xr_manager.has_method("get_direct_grab_radius_m"):
		margin = float(_xr_manager.call("get_direct_grab_radius_m"))
	var world_pos: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
	var local := to_local(world_pos)
	var half_x := (panel_size.x * 0.5) + margin
	var half_y := (panel_size.y * 0.5) + margin
	if absf(local.x) <= half_x and absf(local.y) <= half_y and absf(local.z) <= margin:
		return {"position": world_pos, "direct": true}
	return {}


func _is_pinch_on_bottom_bar(_hand: int) -> Dictionary:
	return {}


func _try_start_corner_resize(hand: int) -> bool:
	if _corner_handles.is_empty():
		return false
	var use_grip := _xr_manager.can_claim_grip_press(hand, self)
	var use_trigger := (not use_grip) and _xr_manager.has_method("is_using_bare_hand") and bool(_xr_manager.call("is_using_bare_hand", hand)) and _xr_manager.can_claim_pinch_press(hand, self)
	if not use_grip and not use_trigger:
		return false

	var matched := false
	if _xr_manager.has_method("get_hand_grab_point"):
		var pt_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand) if use_trigger else _xr_manager.call("get_hand_grab_point", hand)
		if bool(pt_info.get("active", false)):
			var wp: Vector3 = pt_info.get("position", Vector3.ZERO) as Vector3
			for h in _corner_handles:
				if h.visible and wp.distance_to(h.global_position) <= CORNER_HIT_RADIUS:
					matched = true
					break
	if not matched and get_world_3d() != null:
		var origin := _xr_manager.get_aim_origin(hand)
		var dir := _xr_manager.get_aim_direction(hand)
		if dir.length_squared() > 0.0001:
			var q := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * 10.0, 0x0002)
			q.collide_with_areas = true
			q.collide_with_bodies = false
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				var col: Object = hit.get("collider")
				for area in _corner_areas:
					if area == col:
						matched = true
						break
	if not matched:
		return false
	if use_grip and not _xr_manager.claim_grip(hand, self):
		return false
	if use_trigger and not _xr_manager.claim_pinch(hand, self):
		return false
	_resizing_corner = true
	_resize_hand = hand
	_resize_use_trigger = use_trigger
	var p_world := _resize_pointer_point(hand)
	_resize_start_dist = maxf(global_position.distance_to(p_world), 0.12)
	_resize_start_scale = scale
	_sync_user_scale_from_current()
	_resize_start_user_mult = _user_scale_mult
	_update_corner_visibility()
	panel_focused.emit(self)
	SpatialAudioScript.play_grab(get_tree(), global_position)
	return true


func _update_corner_resize(_delta: float) -> void:
	var still_held := _xr_manager.is_trigger_pressed(_resize_hand) if _resize_use_trigger else _xr_manager.is_grip_pressed(_resize_hand)
	if not still_held:
		if _resize_use_trigger and _resize_hand >= 0:
			_xr_manager.release_pinch(_resize_hand, self)
		elif _resize_hand >= 0:
			_xr_manager.release_grip(_resize_hand, self)
		_resizing_corner = false
		_resize_hand = -1
		_resize_use_trigger = false
		_update_corner_visibility()
		drag_ended.emit()
		return
	var p_world := _resize_pointer_point(_resize_hand)
	var cur_dist := maxf(global_position.distance_to(p_world), 0.12)
	var ratio := clampf(cur_dist / _resize_start_dist, 0.55, 2.0)
	scale = _resize_start_scale * ratio
	_user_scale_mult = maxf(_resize_start_user_mult * ratio, 0.05)


func _resize_pointer_point(hand: int) -> Vector3:
	if _resize_use_trigger and _xr_manager.has_method("get_hand_index_tip_position"):
		var tip_info: Dictionary = _xr_manager.call("get_hand_index_tip_position", hand)
		if bool(tip_info.get("active", false)):
			return tip_info.get("position", Vector3.ZERO) as Vector3
	if _xr_manager.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr_manager.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp.distance_to(global_position) < 0.7:
				return gp
	var origin := _xr_manager.get_aim_origin(hand)
	var dir := _xr_manager.get_aim_direction(hand)
	var depth := maxf(origin.distance_to(global_position), 0.4)
	return origin + dir.normalized() * depth if dir.length_squared() > 0.0001 else global_position
