class_name SpatialXRManager
extends Node
## XR runtime detection, session lifecycle and AR passthrough.
##
## Platform adapters
## --------------------
## The Core (workspace, panels, orb) never talks to a runtime directly: it asks
## this node for controller state. Two adapters feed that state:
##
##   - OPENXR     : Godot's built-in OpenXR module. Vision Pro (visionOS) and
##                  Pico 4 Ultra (Android, via the OpenXR Vendors plugin) both
##                  expose controllers through the same XRController3D API.
##   - REALITYKIT : Apple's RealityKit plugin for Godot registers its own
##                  XRInterface. It is discovered by name and falls back to the
##                  OpenXR controller API, which the plugin also implements.
##
## The separation between GRIP and TRIGGER is the core of the interaction model
## and mirrors the WebXR port:
##
##   GRIP    -> grab and move a spatial object
##   TRIGGER -> activate a control

signal runtime_detected(runtime: int)
signal session_started(runtime: int)
signal session_stopped()
signal passthrough_changed(enabled: bool)
signal passthrough_backend_changed(backend: String, chroma_hex: String)
signal grip_changed(hand: int, pressed: bool)
signal trigger_changed(hand: int, pressed: bool)
signal voice_trigger_pressed()
signal controller_menu_toggled(hand: int)
signal controller_recenter_requested()
signal hand_pose_changed(hand: int, pose_name: String, active: bool)
signal palm_menu_toggled(hand: int, active: bool, palm_transform: Transform3D)
signal bimanual_gesture_triggered(gesture_name: String)
## Emitted when a hand crosses the direct / indirect interaction boundary.
signal interaction_mode_changed(hand: int, mode: String)
signal spatial_settings_changed(changed_keys: PackedStringArray, snapshot: Dictionary)
signal live_json_reloaded(changed_keys: PackedStringArray, document: Dictionary, actor: String)
signal microgesture_triggered(hand: int, event_name: String, world_pos: Vector3)
signal microgesture_scroll(hand: int, scroll_rate: Vector2)
## Template pose catalogue (res://gestures/default_hand_poses.json + user captures).
signal hand_template_pose_changed(hand: int, template_name: String, confidence: float)
## Body-relative poses (shoulder->hand direction + wrist orientation).
signal hand_body_pose_event(hand: int, pose_name: String, phase: String, info: Dictionary)

enum Runtime { NONE, OPENXR, REALITYKIT }
enum Hand { LEFT = 0, RIGHT = 1 }

const INTERFACE_OPENXR := "OpenXR"
const INTERFACE_REALITYKIT := "RealityKit"

## OpenXR action names. Godot's default action map exposes the grip and the
## trigger as float axes; the runtime converts the digital button for us.
const ACTION_GRIP := "grip"
const ACTION_TRIGGER := "trigger"
const ACTION_PRIMARY := "primary"
const ACTION_HAPTIC := "haptic"

## Tracker path used by the OpenXR runtime for the tracked hands.
const HAND_TRACKER_PATH := "/user/hand_tracker/"
const HandVisualsScript := preload("res://scripts/xr/hand_visuals.gd")
const SpatialEnvironmentScript := preload("res://scripts/xr/spatial_environment.gd")
const OneEuroFilterScript := preload("res://scripts/xr/one_euro_filter.gd")
const HandPoseEngineScript := preload("res://scripts/xr/hand_pose_engine.gd")
const HandAimStabilizerScript := preload("res://scripts/xr/hand_aim_stabilizer.gd")
const HandMicrogestureEngineScript := preload("res://scripts/xr/hand_microgesture_engine.gd")
const HandPoseLibraryScript := preload("res://scripts/xr/hand_pose_library.gd")
const HandPoseTemplateScript := preload("res://scripts/xr/hand_pose_template.gd")
const HandBodyPoseDetectorScript := preload("res://scripts/xr/hand_body_pose_detector.gd")
const HandActionBridgeScript := preload("res://scripts/xr/hand_action_bridge.gd")
const InteractionRouterScript := preload("res://scripts/xr/interaction_router.gd")
const XRSessionControllerScript := preload("res://scripts/xr/xr_session_controller.gd")
const XRHandInputProcessorScript := preload("res://scripts/xr/xr_hand_input_processor.gd")
const WebcamHandBridgeScript := preload("res://scripts/xr/webcam_hand_bridge.gd")
const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")

const PCVR_CHROMA_PRESETS := {
	"green": Color(0.0, 1.0, 0.0, 1.0),
	"black": Color(0.0, 0.0, 0.0, 1.0),
	"blue": Color(0.0, 0.0, 1.0, 1.0),
}
const PCVR_CHROMA_ORDER := ["green", "black", "blue"]

## Analog inputs above this threshold count as pressed.
const GRIP_THRESHOLD := 0.55
const TRIGGER_THRESHOLD := 0.55
const PINCH_PRESS_DIST := 0.024
const PINCH_RELEASE_DIST := 0.034
const MIDDLE_PINCH_PRESS_DIST := 0.028
const MIDDLE_PINCH_RELEASE_DIST := 0.038

## Hybrid interaction arbitration: below the direct radius the hand works
## directly on the content, above the indirect radius it aims a remote ray.
## The band between both thresholds is pure hysteresis, nothing flips there.
const DIRECT_MODE_MAX_M := 0.55
const INDIRECT_MODE_MIN_M := 0.80
## Aim cone hysteresis in degrees (enter narrow, exit wide).
const AIM_CONE_ENTER_DEG := 7.0
const AIM_CONE_EXIT_DEG := 13.0

## Rest-zone guard (hands lowered by user's sides or outside forward view).
const REST_ZONE_DROP_Y_M := 0.48
const REST_ZONE_MIN_FWD_DOT := 0.12
## Keep the bare-hand input mode alive across a brief tracker dropout so
## pointer/hand visuals and held drags do not flicker off. PICO hand tracking
## can drop a hand for a few hundred ms (occlusion / fast motion / edge of FOV);
## 0.45 s covers typical recovery gaps while a sustained loss still releases
## cleanly. Hover/ray stays frozen at the last valid pose during the grace.
const BARE_HAND_MODE_HOLD_SEC := 0.45

## Two-hand overlap / line-of-sight self-occlusion arbitration.
const OVERLAP_PROXIMITY_ENTER_M := 0.12
const OVERLAP_PROXIMITY_EXIT_M := 0.165
const OVERLAP_CONE_ENTER_DEG := 13.0
const OVERLAP_CONE_EXIT_DEG := 18.0
const OVERLAP_DEPTH_WINDOW_M := 0.38
## One hand only occludes the other when it is clearly in front/behind it.
## Side-by-side hands (same depth) are bimanual work, not self-occlusion.
const OVERLAP_DEPTH_SEPARATION_M := 0.09
const OVERLAP_HOLD_GRACE_SEC := 0.25
const OVERLAP_SPIKE_MAX_JUMP_M := 0.15
const OVERLAP_RECOVERY_SEC := 0.14
## Bare-hand pointer: the ray only activates after holding a pointing pose
## (index extended, rest curled) briefly, then pinch clicks. Losing the pose
## disarms after a short grace once the pinch is released.
const HAND_POINTER_ARM_DWELL_SEC := 0.05
const HAND_POINTER_DISARM_GRACE_SEC := 0.55

@export var auto_start_session := false
@export var start_in_ar := false
## Builds the spatial stack with the offline demo pipeline when no XR runtime
## is available, so the whole pipeline can be rehearsed on Desktop.
@export var enable_spatial_demo_on_desktop := true
## Desktop only: auto-attach the UDP webcam hand bridge (tools/hand_webcam_bridge).
## Disable with env SPATIAL_WEBCAM_HAND=0.
@export var enable_webcam_hand_bridge_on_desktop := true
@export var allow_pcvr_chroma_passthrough := true
@export var force_pcvr_chroma_passthrough := false
@export var pcvr_chroma_color: Color = Color(0.0, 1.0, 0.0, 1.0)

var runtime: Runtime = Runtime.NONE
var xr_interface: XRInterface = null
var _passthrough_enabled := false
var _passthrough_backend: String = "off"
var _pcvr_chroma_preset: String = "green"
var _auto_demo_in_xr: bool = false

var _controllers: Array = [null, null]
var _grip_down: Array[bool] = [false, false]
var _trigger_down: Array[bool] = [false, false]
var _grip_just_pressed: Array[bool] = [false, false]
var _trigger_just_pressed: Array[bool] = [false, false]
var _hand_index_extended: Array[bool] = [false, false]
var _hand_pointer_armed: Array[bool] = [false, false]
var _hand_pointer_arm_timer: Array[float] = [0.0, 0.0]
var _hand_pointer_disarm_timer: Array[float] = [0.0, 0.0]
var _hand_pointer_pointing: Array[bool] = [false, false]
var _hand_index_aim_blend: Array[float] = [0.0, 0.0]
var _hand_thumb_tap_pulse_timer: Array[float] = [0.0, 0.0]
var _hand_cached_index_ray_dir: Array[Vector3] = [Vector3.FORWARD, Vector3.FORWARD]
var _hand_cached_index_ray_origin: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _primary_down: Array[bool] = [false, false]
var _secondary_down: Array[bool] = [false, false]
var _stick_click_down: Array[bool] = [false, false]
var _grip_owners: Array = [null, null]
var _pinch_owners: Array = [null, null]
var _poke_owners: Array = [null, null]

# Cached WorldEnvironment settings for clean MR <-> VR restoration
var _saved_env_valid: bool = false
var _saved_bg_mode: int = Environment.BG_COLOR
var _saved_bg_color: Color = Color(0.023, 0.031, 0.062, 1.0)
var _saved_ambient_source: int = Environment.AMBIENT_SOURCE_COLOR
var _saved_tonemap_mode: int = Environment.TONE_MAPPER_ACES

# Adaptive aim smoothing per hand (One-Euro filter + pose state)
var _smooth_origin: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _smooth_dir: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _smooth_init: Array[bool] = [false, false]
var _prev_raw_origin: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _origin_filters: Array = []
var _dir_filters: Array = []
var _pose_engine: HandPoseEngineScript = HandPoseEngineScript.new()
var _aim_stabilizer: HandAimStabilizerScript = HandAimStabilizerScript.new()
var _microgesture_engine: HandMicrogestureEngineScript = HandMicrogestureEngineScript.new()
var _pose_library: HandPoseLibraryScript = null
var _body_pose_detector: HandBodyPoseDetectorScript = HandBodyPoseDetectorScript.new()
var _action_bridge: HandActionBridgeScript = HandActionBridgeScript.new()
var _interaction_router: InteractionRouterScript = InteractionRouterScript.new()
var _session_ctrl: XRSessionControllerScript = XRSessionControllerScript.new()
var _hand_input: XRHandInputProcessorScript = XRHandInputProcessorScript.new()
var _gesture_modules_initialized: bool = false
var _pose_library_enabled: bool = true
var _body_poses_enabled: bool = true
var _last_template_poses: Array[String] = ["", ""]
var _last_template_confidence: Array[float] = [0.0, 0.0]
var _last_body_poses: Array = [[], []]
var _settings_manager: SpatialSettingsManagerScript = null
var _hand_pinch_gap_m: Array[float] = [0.10, 0.10]
var _hand_pre_pinch_factor: Array[float] = [0.0, 0.0]
var _aim_latched: Array[bool] = [false, false]
var _last_microgesture_scroll: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO]
var _pinch_aim_latch_enabled: bool = true
var _indirect_aim_mode: String = "hand_ray"
var _microgestures_enabled: bool = true
var _grip_threshold: float = GRIP_THRESHOLD
var _trigger_threshold: float = TRIGGER_THRESHOLD
var _pinch_lock_primary_cutoff: float = 0.14
var _pinch_lock_secondary_cutoff: float = 0.45
var _palm_menu_enabled: bool = true
var _system_gesture_active: bool = false
var _ray_visible: bool = true
var _reticle_visible: bool = true
var _near_field_enabled: bool = true
var _near_field_poke_depth_m: float = 0.012
var _hand_skeleton_opacity: float = 1.0
var _pinch_drag_threshold_m: float = 0.022
var _direct_grab_radius_m: float = 0.14
var _haptic_strength: float = 1.0
var _direct_poke_priority: bool = true
var _palm_menu_grace_sec: float = 0.35
var _live_json_poll_timer: float = 0.0
var _gauge_menu: Node3D = null
var _hand_pose_names: Array[String] = ["idle", "idle"]
var _hand_pinch_strength: Array[float] = [0.0, 0.0]
var _hand_grab_points: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _hand_palm_transforms: Array[Transform3D] = [Transform3D.IDENTITY, Transform3D.IDENTITY]
var _hand_palm_menu_active: Array[bool] = [false, false]
var _near_field_active: Array[bool] = [false, false]
var _last_logged_mode: Array[String] = ["", ""]
var _xr_origin_cached: XROrigin3D = null
var _xr_camera_cached: XRCamera3D = null
var _hovered_colliders: Array[Object] = []
var _hovered_hits: Array[Dictionary] = [{}, {}]

# Hybrid direct/indirect arbitration per hand + touch limiting + aim cones
var _interaction_modes: Array[String] = ["indirect", "indirect"]
var _touch_limits: Array[Dictionary] = [{}, {}]
var _hovered_distances: Array[float] = [99.0, 99.0]
var _aim_cone_active: Array[bool] = [false, false]
var _dominant_hand: String = "right"
var _one_handed_mode: bool = false
var _targeting_priority: String = "hybrid"

# Rest-zone & hand-overlap / self-occlusion guard
var _hand_in_rest_zone: Array[bool] = [false, false]
var _hands_overlapping: bool = false
var _hand_occluded_by_other: Array[bool] = [false, false]
var _hand_overlap_dist_m: float = 99.0
var _overlap_recovery_timer: Array[float] = [0.0, 0.0]
var _overlap_hold_timer: Array[float] = [0.0, 0.0]
var _last_clean_grab_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _has_clean_hand_pos: Array[bool] = [false, false]
var _hand_reacquire_frames: Array[int] = [0, 0]
var _hand_tracking_valid: Array[bool] = [false, false]
var _bare_hand_mode_hold: Array[float] = [0.0, 0.0]
var _aim_spike_frames: Array[int] = [0, 0]
var _palm_up_pending: Array[bool] = [false, false]

# Deterministic XR test override seam (used only by SpatialXrTestHarness)
var _test_override: Dictionary = {}
var _test_trigger_pending: Array[bool] = [false, false]
var _test_grip_pending: Array[bool] = [false, false]

# Desktop simulation properties
var _desktop_camera: Camera3D = null
var _desktop_grip: bool = false
var _desktop_trigger: bool = false
var _prev_desktop_trigger: bool = false
var _mouse_look_active: bool = false
var _initial_cam_transform: Transform3D = Transform3D.IDENTITY
var _cam_initialized: bool = false


func _ready() -> void:
	process_priority = -100
	_hovered_colliders.resize(2)
	for _i in range(2):
		var o_filter := OneEuroFilterScript.new()
		o_filter.min_cutoff = 2.2
		o_filter.beta = 0.12
		_origin_filters.append(o_filter)
		var d_filter := OneEuroFilterScript.new()
		d_filter.min_cutoff = 1.4
		d_filter.beta = 0.09
		_dir_filters.append(d_filter)
	if _settings_manager == null:
		_settings_manager = SpatialSettingsManagerScript.new(true)
	if not _settings_manager.settings_changed.is_connected(_on_settings_manager_changed):
		_settings_manager.settings_changed.connect(_on_settings_manager_changed)
	if not _settings_manager.live_json_updated.is_connected(_on_settings_live_json_updated):
		_settings_manager.live_json_updated.connect(_on_settings_live_json_updated)
	var boot_settings: Dictionary = _settings_manager.get_all_settings().duplicate(true)
	boot_settings.merge(_settings_manager.get_all_rules(), false)
	apply_spatial_settings(boot_settings)
	_apply_launch_env_overrides()
	# The runtime has to be detected before the session starts, otherwise the
	# controllers are never bound to the right interface.
	runtime = _detect_runtime()
	runtime_detected.emit(runtime)
	_collect_controllers()
	if runtime == Runtime.NONE:
		_ensure_webcam_hand_bridge()
	if runtime == Runtime.NONE and enable_spatial_demo_on_desktop:
		# No headset: bring the spatial stack up in offline demo mode.
		_setup_spatial_environment(true)
	if auto_start_session:
		start_session()


func _ensure_webcam_hand_bridge() -> void:
	if not enable_webcam_hand_bridge_on_desktop or not is_inside_tree():
		return
	var env: String = OS.get_environment("SPATIAL_WEBCAM_HAND").strip_edges().to_lower()
	if env == "0" or env == "false":
		return
	var os_name: String = OS.get_name()
	if os_name != "Windows" and os_name != "macOS" and os_name != "Linux":
		return
	if get_node_or_null("WebcamHandBridge") != null:
		return
	var bridge := WebcamHandBridgeScript.new()
	bridge.name = "WebcamHandBridge"
	add_child(bridge)


func _apply_launch_env_overrides() -> void:
	var start_mr_env := OS.get_environment("SPATIAL_START_MR").strip_edges().to_lower()
	if start_mr_env == "1" or start_mr_env == "true":
		start_in_ar = true
	elif start_mr_env == "0" or start_mr_env == "false":
		start_in_ar = false

	var chroma_env := OS.get_environment("SPATIAL_PCVR_CHROMA").strip_edges().to_lower()
	if chroma_env == "1" or chroma_env == "true":
		force_pcvr_chroma_passthrough = true

	var chroma_color_env := OS.get_environment("SPATIAL_MR_CHROMA_COLOR").strip_edges()
	if not chroma_color_env.is_empty():
		set_pcvr_chroma_preset(chroma_color_env)

	var auto_demo_env := OS.get_environment("SPATIAL_AUTO_DEMO").strip_edges().to_lower()
	if auto_demo_env == "1" or auto_demo_env == "true":
		_auto_demo_in_xr = true


func _process(delta: float) -> void:
	_live_json_poll_timer += delta
	if _live_json_poll_timer >= 0.5:
		_live_json_poll_timer = 0.0
		if _settings_manager != null:
			_settings_manager.poll_external_live_json()
	if runtime == Runtime.NONE:
		_process_desktop_controls(delta)
		return
	if _controllers[0] == null and _controllers[1] == null:
		_collect_controllers()
	_process_xr_controllers(delta)
	_update_aim_smoothing(delta)


func _process_xr_controllers(delta: float) -> void:
	_update_input_mode_grace(delta)
	_update_hand_overlap_state(delta)
	for hand: int in [Hand.LEFT, Hand.RIGHT]:
		var prev_grip: bool = _grip_down[hand]
		var prev_trigger: bool = _trigger_down[hand]
		var bare: bool = is_using_bare_hand(hand)
		var phys: bool = is_physical_controller_active(hand)
		_log_input_mode_if_changed(hand, bare, phys)
		if bare:
			_process_bare_hand_pinch(hand, delta)
		elif phys:
			var controller := _controllers[hand] as XRController3D
			_reset_bare_hand_state(hand)
			var grip := _read_grip(controller)
			if grip != _grip_down[hand]:
				_grip_down[hand] = grip
				if not grip:
					_grip_owners[hand] = null
				grip_changed.emit(hand, grip)
			var trigger := _read_trigger(controller)
			if trigger != _trigger_down[hand]:
				_trigger_down[hand] = trigger
				if not trigger:
					_pinch_owners[hand] = null
				trigger_changed.emit(hand, trigger)
			var primary := controller.is_button_pressed("ax_button")
			if primary != _primary_down[hand]:
				_primary_down[hand] = primary
				if primary:
					voice_trigger_pressed.emit()
			var menu_btn := controller.is_button_pressed("by_button") or controller.is_button_pressed("menu_button")
			if menu_btn != _secondary_down[hand]:
				_secondary_down[hand] = menu_btn
				if menu_btn:
					controller_menu_toggled.emit(hand)
			var stick_click := controller.is_button_pressed("primary_click")
			if stick_click != _stick_click_down[hand]:
				_stick_click_down[hand] = stick_click
				if stick_click:
					controller_recenter_requested.emit()
		else:
			# No bare-hand data and no controller this frame. Route through the
			# bare-hand loss path so the 75 ms freeze window is respected and a
			# held object survives 1-2 dropped tracking frames.
			_process_bare_hand_pinch(hand, delta)
			if _primary_down[hand]:
				_primary_down[hand] = false
			if _secondary_down[hand]:
				_secondary_down[hand] = false
			if _stick_click_down[hand]:
				_stick_click_down[hand] = false
			if not _trigger_down[hand] and not _grip_down[hand]:
				set_hovered_collider_node(hand, null, Vector3.ZERO, Vector3.UP)

		if _has_test_override(hand):
			_grip_just_pressed[hand] = _test_grip_pending[hand]
			_trigger_just_pressed[hand] = _test_trigger_pending[hand]
			_test_grip_pending[hand] = false
			_test_trigger_pending[hand] = false
		else:
			_grip_just_pressed[hand] = _grip_down[hand] and not prev_grip
			_trigger_just_pressed[hand] = _trigger_down[hand] and not prev_trigger
		var holding_now: bool = (_grip_owners[hand] != null) or (_pinch_owners[hand] != null)
		_interaction_router.evaluate_hand_intent(
			hand,
			_hand_in_rest_zone[hand],
			_hand_occluded_by_other[hand],
			holding_now,
			bare,
			is_hand_pointer_armed(hand),
			phys
		)

	var bimanual_gesture: String = _pose_engine.update_bimanual(delta)
	if not bimanual_gesture.is_empty():
		bimanual_gesture_triggered.emit(bimanual_gesture)


func _ensure_hand_gesture_modules() -> void:
	_hand_input.ensure_hand_gesture_modules(self)


func _read_hand_joints(origin_xf: Transform3D, tracker: XRHandTracker) -> Array[Vector3]:
	return _hand_input.read_hand_joints(self, origin_xf, tracker)


func _clear_template_pose(hand: int) -> void:
	_hand_input.clear_template_pose(self, hand)


func _process_hand_gesture_modules(hand: int, joints: Array[Vector3], origin_xf: Transform3D, tracker: XRHandTracker, delta: float, in_rest: bool, occluded: bool, next_trigger: bool, next_grip: bool) -> void:
	_hand_input.process_hand_gesture_modules(self, hand, joints, origin_xf, tracker, delta, in_rest, occluded, next_trigger, next_grip)


func _reset_bare_hand_state(hand: int) -> void:
	_hand_input.reset_bare_hand_state(self, hand)
	if hand >= 0 and hand <= 1:
		_poke_owners[hand] = null


func _process_bare_hand_pinch(hand: int, delta: float) -> void:
	_hand_input.process_bare_hand_pinch(self, hand, delta)


func _process_desktop_controls(delta: float) -> void:
	var cam := _get_desktop_camera()
	if cam == null:
		return
	
	# WASD Navigation
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): move.z -= 1.0
	if Input.is_key_pressed(KEY_S): move.z += 1.0
	if Input.is_key_pressed(KEY_A): move.x -= 1.0
	if Input.is_key_pressed(KEY_D): move.x += 1.0
	if Input.is_key_pressed(KEY_E): move.y += 1.0
	if Input.is_key_pressed(KEY_Q): move.y -= 1.0
	
	if move != Vector3.ZERO:
		cam.translate(move.normalized() * 2.0 * delta)
	
	# Desktop Grip detection (G key or Middle Mouse) & rising-edge book-keeping
	var prev_desktop_grip: bool = _desktop_grip
	var is_gripping := Input.is_key_pressed(KEY_G) or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	if is_gripping != _desktop_grip:
		_desktop_grip = is_gripping
		_grip_down[Hand.RIGHT] = is_gripping
		if not is_gripping:
			_grip_owners[Hand.RIGHT] = null
		grip_changed.emit(Hand.RIGHT, is_gripping)
	if _has_test_override(Hand.LEFT):
		_grip_just_pressed[Hand.LEFT] = _test_grip_pending[Hand.LEFT]
		_trigger_just_pressed[Hand.LEFT] = _test_trigger_pending[Hand.LEFT]
		_test_grip_pending[Hand.LEFT] = false
		_test_trigger_pending[Hand.LEFT] = false
	else:
		_grip_just_pressed[Hand.LEFT] = false
		_trigger_just_pressed[Hand.LEFT] = false
	if _has_test_override(Hand.RIGHT):
		_grip_just_pressed[Hand.RIGHT] = _test_grip_pending[Hand.RIGHT]
		_trigger_just_pressed[Hand.RIGHT] = _test_trigger_pending[Hand.RIGHT]
		_test_grip_pending[Hand.RIGHT] = false
		_test_trigger_pending[Hand.RIGHT] = false
	else:
		_grip_just_pressed[Hand.RIGHT] = _desktop_grip and not prev_desktop_grip
		_trigger_just_pressed[Hand.RIGHT] = _desktop_trigger and not _prev_desktop_trigger
	_prev_desktop_trigger = _desktop_trigger


func _unhandled_input(event: InputEvent) -> void:
	if runtime != Runtime.NONE:
		return
	
	# Desktop Mouse Look (Hold Right Mouse Button)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		_mouse_look_active = event.pressed
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if event.pressed else Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseMotion and _mouse_look_active:
		var cam := _get_desktop_camera()
		if cam != null:
			cam.rotate_y(-event.relative.x * 0.003)
			cam.rotate_object_local(Vector3.RIGHT, -event.relative.y * 0.003)
	
	# Desktop Left Click Trigger
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_desktop_trigger = event.pressed
		_trigger_down[Hand.RIGHT] = event.pressed
		if not event.pressed:
			_pinch_owners[Hand.RIGHT] = null
		trigger_changed.emit(Hand.RIGHT, event.pressed)
	
	# Desktop Keyboard Shortcuts: V or Space for Voice, R for Recenter
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_V or event.keycode == KEY_SPACE:
			voice_trigger_pressed.emit()
		elif event.keycode == KEY_R:
			_reset_desktop_camera()


func _get_desktop_camera() -> Camera3D:
	if _desktop_camera != null and is_instance_valid(_desktop_camera):
		return _desktop_camera
	_desktop_camera = get_viewport().get_camera_3d()
	if _desktop_camera == null:
		var cam_node := get_tree().get_first_node_in_group("xr_camera")
		_desktop_camera = cam_node as Camera3D
	if _desktop_camera != null and not _cam_initialized:
		_initial_cam_transform = _desktop_camera.transform
		_cam_initialized = true
	return _desktop_camera


func _reset_desktop_camera() -> void:
	if _desktop_camera != null and _cam_initialized:
		_desktop_camera.transform = _initial_cam_transform


# --- Runtime detection -----------------------------------------------------

func _detect_runtime() -> Runtime:
	return _session_ctrl.detect_runtime(self) as Runtime


func _collect_controllers() -> void:
	_controllers = [null, null]
	for node in get_tree().get_nodes_in_group("xr_controller"):
		var controller := node as XRController3D
		if controller == null:
			continue
		var hand := _hand_of(controller)
		if hand >= 0:
			_controllers[hand] = controller


func _hand_of(controller: XRController3D) -> int:
	match controller.get_tracker_hand():
		XRPositionalTracker.TRACKER_HAND_LEFT:
			return Hand.LEFT
		XRPositionalTracker.TRACKER_HAND_RIGHT:
			return Hand.RIGHT
		_:
			# Without a runtime the hand is unknown, so the tracker name is the
			# fallback: Godot defines "left_hand" and "right_hand".
			var tracker := String(controller.get_tracker())
			if tracker == "left_hand":
				return Hand.LEFT
			if tracker == "right_hand":
				return Hand.RIGHT
			return -1


# --- Session ---------------------------------------------------------------

## Starts the XR session. Returns false when no runtime is usable, in which
## case the scene keeps running on the desktop (mouse fallback).
func start_session() -> bool:
	return _session_ctrl.start_session(self)


func _setup_hand_visuals() -> void:
	var origin := get_tree().root.find_child("XROrigin3D", true, false)
	if origin == null:
		return
	if not origin.has_node("XRHandVisuals"):
		var visuals := HandVisualsScript.new()
		visuals.name = "XRHandVisuals"
		origin.add_child(visuals)
	if not origin.has_node("HandPalmMenu3D"):
		var palm_menu_script: GDScript = load("res://scripts/xr/hand_palm_menu.gd") as GDScript
		if palm_menu_script != null:
			var palm_menu := palm_menu_script.new() as Node3D
			palm_menu.name = "HandPalmMenu3D"
			origin.add_child(palm_menu)
			palm_menu_toggled.connect(func(h: int, active: bool, xf: Transform3D) -> void:
				if h == Hand.LEFT:
					palm_menu.set_menu_open(active, xf)
					if _hand_input != null and _hand_input.has_method("set_palm_menu_open"):
						_hand_input.call("set_palm_menu_open", Hand.LEFT, active)
					if _interaction_router != null and _interaction_router.has_method("set_palm_menu_active"):
						_interaction_router.call("set_palm_menu_active", Hand.LEFT, active)
			)
	if not origin.has_node("HandGaugeMenu3D"):
		var gauge_script: GDScript = load("res://scripts/xr/hand_gauge_menu.gd") as GDScript
		if gauge_script != null:
			var gauge_menu := gauge_script.new() as Node3D
			gauge_menu.name = "HandGaugeMenu3D"
			origin.add_child(gauge_menu)
			_gauge_menu = gauge_menu
			if gauge_menu.has_method("bind_settings_manager"):
				gauge_menu.call("bind_settings_manager", get_settings_manager())
			palm_menu_toggled.connect(func(h: int, active: bool, xf: Transform3D) -> void:
				if h == Hand.RIGHT:
					gauge_menu.call("set_menu_open", active, xf)
					if _hand_input != null and _hand_input.has_method("set_palm_menu_open"):
						_hand_input.call("set_palm_menu_open", Hand.RIGHT, active)
					if _interaction_router != null and _interaction_router.has_method("set_palm_menu_active"):
						_interaction_router.call("set_palm_menu_active", Hand.RIGHT, active)
			)


func _setup_spatial_environment(demo: bool = false) -> Node3D:
	var origin := get_tree().root.find_child("XROrigin3D", true, false)
	if origin == null:
		return null
	var environment_manager := origin.get_node_or_null("SpatialEnvironment") as Node3D
	if environment_manager == null:
		environment_manager = SpatialEnvironmentScript.new()
		environment_manager.name = "SpatialEnvironment"
		origin.add_child(environment_manager)
	if demo and environment_manager.has_method("enable_demo_mode"):
		environment_manager.call("enable_demo_mode", true)
	_setup_hand_visuals()
	return environment_manager


## Turns the offline demo pipeline on or off at runtime. Returns true when the
## spatial stack accepted the change.
func set_spatial_demo(enabled: bool) -> bool:
	var origin := get_tree().root.find_child("XROrigin3D", true, false)
	if origin == null:
		return false
	var environment_manager := origin.get_node_or_null("SpatialEnvironment") as Node3D
	if environment_manager == null:
		if not enabled:
			# There is nothing to switch off yet, so the stack is not built here.
			return false
		environment_manager = _setup_spatial_environment(true)
	if environment_manager == null or not environment_manager.has_method("enable_demo_mode"):
		return false
	if bool(environment_manager.call("is_demo_mode")) != enabled:
		environment_manager.call("enable_demo_mode", enabled)
	return true


## True while the spatial stack serves the offline demo room.
func is_spatial_demo_enabled() -> bool:
	var origin := get_tree().root.find_child("XROrigin3D", true, false)
	if origin == null:
		return false
	var environment_manager := origin.get_node_or_null("SpatialEnvironment") as Node3D
	if environment_manager == null or not environment_manager.has_method("is_demo_mode"):
		return false
	return bool(environment_manager.call("is_demo_mode"))


func stop_session() -> void:
	_session_ctrl.stop_session(self)


func is_session_active() -> bool:
	return xr_interface != null and xr_interface.is_initialized()


func _active_interface() -> XRInterface:
	return _session_ctrl.active_interface(self)


# --- Passthrough -----------------------------------------------------------

func set_passthrough(enabled: bool) -> bool:
	return _session_ctrl.set_passthrough(self, enabled)


func apply_pcvr_chroma_passthrough(enabled: bool) -> bool:
	return _session_ctrl.apply_pcvr_chroma_passthrough(self, enabled)


func get_passthrough_backend() -> String:
	return _passthrough_backend


func get_pcvr_chroma_preset() -> String:
	return _pcvr_chroma_preset


func get_pcvr_chroma_hex() -> String:
	return _session_ctrl.get_pcvr_chroma_hex(self)


func set_pcvr_chroma_preset(preset_or_hex: String) -> bool:
	return _session_ctrl.set_pcvr_chroma_preset(self, preset_or_hex)


func cycle_pcvr_chroma_preset() -> String:
	return _session_ctrl.cycle_pcvr_chroma_preset(self)


func is_passthrough_enabled() -> bool:
	return _passthrough_enabled


func _set_floor_visible(is_visible: bool) -> void:
	_session_ctrl.set_floor_visible(self, is_visible)


func _active_xr_environment() -> Environment:
	return _session_ctrl.active_xr_environment(self)


func _clear_environment(bg_color: Color = Color(0, 0, 0, 0), linear_tonemap: bool = false) -> void:
	_session_ctrl.clear_environment(self, bg_color, linear_tonemap)


func _restore_environment() -> void:
	_session_ctrl.restore_environment(self)


# --- Origin / play space ---------------------------------------------------

func reset_origin_to_camera(origin: XROrigin3D, camera: XRCamera3D) -> void:
	_session_ctrl.reset_origin_to_camera(self, origin, camera)


# --- Hand tracking ---------------------------------------------------------

## True while the runtime streams tracked data for the given hand.
func is_hand_tracking_active(hand: String = "left") -> bool:
	var tracker := _hand_tracker(hand)
	if tracker == null:
		return false
	return tracker.has_tracking_data


## Where the pose of the given hand comes from: the runtime hand tracking, the
## emulated controllers or nothing at all. Returns -1 when the runtime does
## not report it.
func hand_tracking_source(hand: String = "left") -> int:
	var tracker := _hand_tracker(hand)
	if tracker == null:
		return -1
	return tracker.hand_tracking_source


## The hand tracker of the given hand, or null when the runtime does not
## expose hand tracking for it.
func _hand_tracker(hand: String) -> XRHandTracker:
	var hand_name := hand.strip_edges().to_lower()
	if hand_name != "left" and hand_name != "right":
		return null
	var tracker := XRServer.get_tracker(HAND_TRACKER_PATH + hand_name)
	return tracker as XRHandTracker


# --- Controller state ------------------------------------------------------

func get_controller(hand: int) -> XRController3D:
	if hand < 0 or hand >= _controllers.size():
		return null
	return _controllers[hand] as XRController3D


func is_controller_active(hand: int) -> bool:
	if _has_test_override(hand):
		return true
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT
	if is_using_bare_hand(hand):
		return true
	return is_physical_controller_active(hand)


func is_physical_controller_active(hand: int) -> bool:
	if _has_test_override(hand):
		return String(_get_test_override(hand).get("mode", "bare_hand")) == "controller"
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT
	if hand < 0 or hand > 1:
		return false
	return _classify_hand_input_mode(hand) == "controller"


## Raw per-frame input mode without the bare-hand hold grace.
func _classify_hand_input_mode(hand: int) -> String:
	if hand < 0 or hand > 1:
		return "none"
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var tracker := _hand_tracker(hand_name)
	var hand_source: int = tracker.hand_tracking_source if tracker != null else 0
	return classify_input_mode(
		_controller_tracker_profile(hand),
		_controller_has_valid_pose(get_controller(hand)),
		_hand_tracker_has_valid_pose(hand),
		hand_source
	)


## True while the bare-hand mode is held alive only by the loss grace (the
## runtime stopped reporting a valid hand pose this frame).
func is_hand_tracking_grace_active(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	return _bare_hand_mode_hold[hand] > 0.0 and _classify_hand_input_mode(hand) != "bare_hand"


## Keeps bare-hand mode latched across brief tracker dropouts. Physical
## controllers always win immediately.
func _update_input_mode_grace(delta: float) -> void:
	var dt: float = maxf(delta, 0.001)
	for hand: int in [Hand.LEFT, Hand.RIGHT]:
		if _has_test_override(hand):
			_bare_hand_mode_hold[hand] = 0.0
			continue
		var mode: String = _classify_hand_input_mode(hand)
		if mode == "bare_hand":
			_bare_hand_mode_hold[hand] = BARE_HAND_MODE_HOLD_SEC
		elif mode == "controller":
			_bare_hand_mode_hold[hand] = 0.0
		else:
			var prev_hold: float = _bare_hand_mode_hold[hand]
			_bare_hand_mode_hold[hand] = maxf(0.0, prev_hold - dt)
			if prev_hold > 0.0 and _bare_hand_mode_hold[hand] <= 0.0:
				# The loss grace just expired: release any frozen trigger/grip
				# cleanly and reset per-hand state before the generic loss path
				# (which can otherwise be skipped when a hand_interaction
				# controller profile stays active without joints).
				if _trigger_down[hand]:
					_trigger_down[hand] = false
					_pinch_owners[hand] = null
					trigger_changed.emit(hand, false)
				if _grip_down[hand]:
					_grip_down[hand] = false
					_grip_owners[hand] = null
					grip_changed.emit(hand, false)
				_reset_bare_hand_state(hand)
				set_hovered_collider_node(hand, null, Vector3.ZERO, Vector3.UP)


## Pure classifier separating physical controllers, bare hands and untracked
## hands so stale/untracked hand_interaction_ext profiles never show a ray.
static func classify_input_mode(profile: String, ctrl_tracked: bool, hand_tracked: bool, hand_source: int) -> String:
	var p := profile.strip_edges().to_lower()
	var is_hand_profile := p.contains("hand_interaction") or p.contains("/hand")
	var is_phys_profile := (not p.is_empty()) and (not is_hand_profile)
	if ctrl_tracked and is_phys_profile:
		return "controller"
	if hand_tracked and hand_source == XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER and ctrl_tracked:
		return "controller"
	if hand_tracked and (hand_source != XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER):
		return "bare_hand"
	if ctrl_tracked and (not is_hand_profile):
		return "controller"
	return "none"


func _controller_has_valid_pose(controller: XRController3D) -> bool:
	if controller == null or not controller.get_is_active():
		return false
	if not controller.get_has_tracking_data():
		return false
	var pose: XRPose = controller.get_pose()
	if pose != null:
		if not pose.has_tracking_data or pose.tracking_confidence == XRPose.XR_TRACKING_CONFIDENCE_NONE:
			return false
	var pos := controller.global_position
	var fwd_col := controller.global_basis.z
	if not pos.is_finite() or not fwd_col.is_finite():
		return false
	if fwd_col.length_squared() <= 1e-6 or pos.length_squared() <= 1e-6:
		return false
	return true


func _hand_tracker_has_valid_pose(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var tracker := _hand_tracker(hand_name)
	if tracker == null or not tracker.has_tracking_data:
		return false
	# PICO can drop individual joint flags (e.g. POSITION_TRACKED or
	# ORIENTATION_TRACKED) while the hand itself is still tracked. Accept a
	# palm with POSITION_VALID or POSITION_TRACKED (or unknown flags == 0) and
	# only reject explicitly untracked poses, otherwise the whole hand mode
	# flaps to "none" and hands/pointers vanish mid-interaction.
	var palm_flags: int = int(tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_PALM))
	var pos_mask: int = XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID | XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
	if palm_flags != 0 and (palm_flags & pos_mask) == 0:
		return false
	var origin_xf := _world_origin_transform()
	var palm_pos: Vector3 = _hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_PALM).origin
	if not palm_pos.is_finite() or palm_pos.length_squared() <= 1e-6:
		return false
	var cam := _xr_camera()
	if cam != null:
		var d_cam := palm_pos.distance_to(cam.global_position)
		if d_cam < 0.02 or d_cam > 3.0:
			return false
	return true


func has_valid_aim(hand: int) -> bool:
	if _has_test_override(hand):
		var ov := _get_test_override(hand)
		return bool(ov.get("active", true)) and bool(ov.get("has_valid_aim", true))
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT
	if hand < 0 or hand > 1:
		return false
	if is_physical_controller_active(hand):
		return _smooth_init[hand] and _smooth_dir[hand].length_squared() > 0.0001 and _smooth_origin[hand].is_finite() and _smooth_origin[hand].length_squared() > 1e-6
	if is_using_bare_hand(hand):
		var holding: bool = (_pinch_owners[hand] != null) or (_grip_owners[hand] != null)
		if (not holding) and (_hand_in_rest_zone[hand] or _hand_occluded_by_other[hand]):
			return false
		var tracking_ok: bool = _hand_tracker_has_valid_pose(hand) or (_bare_hand_mode_hold[hand] > 0.0 and _smooth_init[hand])
		return tracking_ok and _smooth_init[hand] and _smooth_dir[hand].length_squared() > 0.0001 and _smooth_origin[hand].is_finite() and _smooth_origin[hand].length_squared() > 1e-6
	return false


func is_grip_pressed(hand: int) -> bool:
	if _has_test_override(hand):
		return bool(_get_test_override(hand).get("grip", false))
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT and _desktop_grip
	if not is_controller_active(hand):
		return false
	return hand >= 0 and hand < _grip_down.size() and _grip_down[hand]


## Attempts to claim exclusive grip ownership of the given hand for an object.
## Returns true if claimed successfully or if already owned by this object.
func claim_grip(hand: int, owner: Object) -> bool:
	if hand < 0 or hand >= _grip_owners.size() or owner == null or not is_instance_valid(owner):
		return false
	var current: Object = get_grip_owner(hand)
	if current == null or current == owner:
		_grip_owners[hand] = owner
		return true
	return false


## Releases grip ownership of the given hand if owned by the caller.
func release_grip(hand: int, owner: Object) -> void:
	if hand >= 0 and hand < _grip_owners.size():
		var current: Variant = _grip_owners[hand]
		if not is_instance_valid(current):
			_grip_owners[hand] = null
		elif current == owner:
			_grip_owners[hand] = null


## Returns the current owner of the grip on the given hand, or null.
func get_grip_owner(hand: int) -> Object:
	if hand >= 0 and hand < _grip_owners.size():
		var current: Variant = _grip_owners[hand]
		if not is_instance_valid(current):
			_grip_owners[hand] = null
			return null
		return current as Object
	return null


## True when the given hand is directly hovering a known UI surface collider.
func is_hand_over_ui_surface(hand: int) -> bool:
	if hand < 0 or hand >= _hovered_colliders.size():
		return false
	var collider: Variant = _hovered_colliders[hand]
	if collider == null or not (collider is Object):
		return false
	if not is_instance_valid(collider):
		_hovered_colliders[hand] = null
		if hand < _hovered_hits.size():
			_hovered_hits[hand] = {}
		return false
	if not (collider is Node):
		return false
	match String((collider as Node).name):
		"Collider", "PanelCollider", "SensorLabCollider", "TopCollider", "DockCollider", "MenuCollider", "OrnamentCollider", "BarCollider", "GrabBarCollider", "CloseOrbCollider":
			return true
	return false


## Returns true if the grip is pressed AND not claimed by another object.
func can_claim_grip(hand: int, claimant: Object) -> bool:
	if not is_grip_pressed(hand):
		return false
	var owner: Object = get_grip_owner(hand)
	return owner == null or owner == claimant


## Returns true only on the rising edge when grip is pressed AND unclaimed.
func can_claim_grip_press(hand: int, claimant: Object) -> bool:
	if not is_grip_just_pressed(hand):
		return false
	var owner: Object = get_grip_owner(hand)
	return owner == null or owner == claimant


## Returns true only on the frame when grip transitions false -> true.
func is_grip_just_pressed(hand: int) -> bool:
	if hand < 0 or hand >= _grip_just_pressed.size():
		return false
	if runtime != Runtime.NONE and not is_controller_active(hand):
		return false
	return _grip_just_pressed[hand]


## Attempts to claim exclusive pinch ownership of the given hand for an object.
func claim_pinch(hand: int, owner: Object) -> bool:
	if hand < 0 or hand >= _pinch_owners.size() or owner == null or not is_instance_valid(owner):
		return false
	var current: Object = get_pinch_owner(hand)
	if current == null or current == owner:
		_pinch_owners[hand] = owner
		return true
	return false


## Releases pinch ownership of the given hand if owned by the caller.
func release_pinch(hand: int, owner: Object) -> void:
	if hand >= 0 and hand < _pinch_owners.size():
		var current: Variant = _pinch_owners[hand]
		if not is_instance_valid(current):
			_pinch_owners[hand] = null
		elif current == owner:
			_pinch_owners[hand] = null


## Returns the current owner of the pinch on the given hand, or null.
func get_pinch_owner(hand: int) -> Object:
	if hand >= 0 and hand < _pinch_owners.size():
		var current: Variant = _pinch_owners[hand]
		if not is_instance_valid(current):
			_pinch_owners[hand] = null
			return null
		return current as Object
	return null


## Attempts to claim exclusive poke (momentum rotation) ownership of a hand so
## two entities never react to the same finger poke (PICO TargetEntity style).
func claim_poke(hand: int, owner: Object) -> bool:
	if hand < 0 or hand >= _poke_owners.size() or owner == null or not is_instance_valid(owner):
		return false
	var current: Object = get_poke_owner(hand)
	if current == null or current == owner:
		_poke_owners[hand] = owner
		return true
	return false


## Releases poke ownership of the given hand if owned by the caller.
func release_poke(hand: int, owner: Object) -> void:
	if hand >= 0 and hand < _poke_owners.size():
		var current: Variant = _poke_owners[hand]
		if not is_instance_valid(current):
			_poke_owners[hand] = null
		elif current == owner:
			_poke_owners[hand] = null


## Returns the current owner of the poke on the given hand, or null.
func get_poke_owner(hand: int) -> Object:
	if hand >= 0 and hand < _poke_owners.size():
		var current: Variant = _poke_owners[hand]
		if not is_instance_valid(current):
			_poke_owners[hand] = null
			return null
		return current as Object
	return null


## PICO OS 6-style InteractionKind resolved for the current hand state
## (DirectPinch / Poke / RayBasedPinch; GazePinch unused on PICO 4 Ultra).
func get_active_interaction_kind(hand: int) -> int:
	if hand < 0 or hand > 1:
		return InteractionRouterScript.InteractionKind.UNKNOWN
	if _has_test_override(hand):
		var ov := _get_test_override(hand)
		if ov.has("interaction_kind"):
			return int(ov.get("interaction_kind", 0))
		var controller_ov: bool = String(ov.get("mode", "bare_hand")) == "controller"
		return InteractionRouterScript.resolve_interaction_kind(
			bool(ov.get("pinch", false)),
			bool(ov.get("pointing", false)) or bool(ov.get("index_extended", false)),
			_interaction_modes[hand] == "direct" or bool(ov.get("direct", false)),
			bool(ov.get("near_field", false)),
			controller_ov
		)
	if is_physical_controller_active(hand):
		return InteractionRouterScript.InteractionKind.RAY_BASED_PINCH
	if is_using_bare_hand(hand):
		return InteractionRouterScript.resolve_interaction_kind(
			is_trigger_pressed(hand),
			bool(_hand_index_extended[hand]) or bool(_hand_pointer_pointing[hand]),
			_interaction_modes[hand] == "direct",
			bool(_near_field_active[hand]),
			false
		)
	return InteractionRouterScript.InteractionKind.UNKNOWN


func get_interaction_kind_name(hand: int) -> String:
	return InteractionRouterScript.interaction_kind_name(get_active_interaction_kind(hand))


func is_poke_interaction(hand: int) -> bool:
	return get_active_interaction_kind(hand) == InteractionRouterScript.InteractionKind.POKE


## Returns true if trigger/pinch is pressed AND not claimed by another object.
func can_claim_pinch(hand: int, claimant: Object) -> bool:
	if not is_trigger_pressed(hand):
		return false
	var owner: Object = get_pinch_owner(hand)
	return owner == null or owner == claimant


## Returns true only on the rising edge when trigger/pinch is pressed AND unclaimed.
func can_claim_pinch_press(hand: int, claimant: Object) -> bool:
	if not is_trigger_just_pressed(hand):
		return false
	var owner: Object = get_pinch_owner(hand)
	return owner == null or owner == claimant


## Returns true only on the frame when trigger/pinch transitions false -> true.
func is_trigger_just_pressed(hand: int) -> bool:
	if hand < 0 or hand >= _trigger_just_pressed.size():
		return false
	if runtime != Runtime.NONE and not is_controller_active(hand):
		return false
	return _trigger_just_pressed[hand]


## Returns true when the hand's index finger is cleanly extended (pointing/poking).
func is_index_extended(hand: int) -> bool:
	if hand < 0 or hand >= _hand_index_extended.size():
		return false
	if _has_test_override(hand):
		var ov := _get_test_override(hand)
		if ov.has("pointing"):
			return bool(ov.get("pointing", false))
		if ov.has("index_extended"):
			return bool(ov.get("index_extended", false))
	return _hand_index_extended[hand]


func _update_hand_pointer_state(hand: int, point_pose: bool, pinch_held: bool, blocked: bool, delta: float) -> void:
	if hand < 0 or hand > 1:
		return
	var dt := maxf(delta, 0.001)
	if blocked:
		_hand_pointer_armed[hand] = false
		_hand_pointer_arm_timer[hand] = 0.0
		_hand_pointer_disarm_timer[hand] = 0.0
		_hand_pointer_pointing[hand] = false
		return
	_hand_pointer_pointing[hand] = point_pose
	if point_pose:
		_hand_pointer_arm_timer[hand] += dt
		_hand_pointer_disarm_timer[hand] = 0.0
		if _hand_pointer_arm_timer[hand] >= HAND_POINTER_ARM_DWELL_SEC:
			_hand_pointer_armed[hand] = true
		return
	_hand_pointer_arm_timer[hand] = 0.0
	if not _hand_pointer_armed[hand]:
		return
	if pinch_held:
		# Keep the pointer alive for the whole click (and its release).
		_hand_pointer_disarm_timer[hand] = 0.0
		return
	_hand_pointer_disarm_timer[hand] += dt
	if _hand_pointer_disarm_timer[hand] >= HAND_POINTER_DISARM_GRACE_SEC:
		_hand_pointer_armed[hand] = false
		_hand_pointer_disarm_timer[hand] = 0.0


## True when the hand (or controller) currently owns an active pointer.
## Bare hands must first make the pointing gesture; physical controllers and
## the desktop fallback always point.
func is_hand_pointer_armed(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	if _has_test_override(hand):
		return bool(_get_test_override(hand).get("pointer_armed", true))
	if runtime == Runtime.NONE:
		return true
	if is_physical_controller_active(hand):
		return true
	if is_using_bare_hand(hand):
		return _hand_pointer_armed[hand]
	return false


## True only while the bare hand holds the pointing pose (diagnostics/tests).
func is_hand_pointing_pose(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	if _has_test_override(hand):
		var ov := _get_test_override(hand)
		return bool(ov.get("pointing", false)) or bool(ov.get("index_extended", false))
	return _hand_pointer_pointing[hand]


func is_trigger_pressed(hand: int) -> bool:
	if _has_test_override(hand):
		return bool(_get_test_override(hand).get("pinch", false))
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT and _desktop_trigger
	if not is_controller_active(hand):
		return false
	return hand >= 0 and hand < _trigger_down.size() and _trigger_down[hand]


## World space origin of the aim ray for the given hand.
func get_aim_origin(hand: int) -> Vector3:
	if _has_test_override(hand):
		var ov := _get_test_override(hand)
		if ov.has("aim_origin") and ov["aim_origin"] is Vector3:
			return ov["aim_origin"] as Vector3
	if runtime == Runtime.NONE:
		if hand == Hand.RIGHT:
			var cam := _get_desktop_camera()
			if cam != null:
				return cam.project_ray_origin(get_viewport().get_mouse_position())
		return Vector3.ZERO
	if hand >= 0 and hand < 2 and _smooth_init[hand]:
		return _smooth_origin[hand]
	var raw := _raw_aim_ray(hand)
	return raw.get("origin", Vector3.ZERO) as Vector3


## World space direction of the aim ray for the given hand.
func get_aim_direction(hand: int) -> Vector3:
	if _has_test_override(hand):
		var ov := _get_test_override(hand)
		if ov.has("aim_direction") and ov["aim_direction"] is Vector3:
			var d := ov["aim_direction"] as Vector3
			return d.normalized() if d.length_squared() > 1e-6 else Vector3.FORWARD
	if runtime == Runtime.NONE:
		if hand == Hand.RIGHT:
			var cam := _get_desktop_camera()
			if cam != null:
				return cam.project_ray_normal(get_viewport().get_mouse_position())
		return Vector3.ZERO
	if hand >= 0 and hand < 2 and _smooth_init[hand]:
		return _smooth_dir[hand]
	var raw := _raw_aim_ray(hand)
	return raw.get("direction", Vector3.ZERO) as Vector3


## Thumbstick vector on the given XR controller (`Vector2.ZERO` when inactive).
func get_thumbstick(hand: int) -> Vector2:
	if runtime == Runtime.NONE or is_using_bare_hand(hand):
		return Vector2.ZERO
	var controller := get_controller(hand)
	if controller == null or not controller.get_is_active():
		return Vector2.ZERO
	return controller.get_vector2(ACTION_PRIMARY)


## Triggers a short haptic pulse on an active XR controller (no-op for bare hands).
func pulse_haptic(hand: int, frequency: float = 120.0, amplitude: float = 0.2, duration_sec: float = 0.035) -> void:
	if runtime == Runtime.NONE or is_using_bare_hand(hand) or _haptic_strength <= 0.001:
		return
	var controller := get_controller(hand)
	if controller == null or not controller.get_is_active():
		return
	var scaled_amp: float = clampf(amplitude * _haptic_strength, 0.0, 1.0)
	controller.trigger_haptic_pulse(ACTION_HAPTIC, frequency, scaled_amp, duration_sec, 0.0)


## World-space index tip position from OpenXR hand tracking (when active).
func get_hand_index_tip_position(hand: int) -> Dictionary:
	if _has_test_override(hand):
		var ov := _get_test_override(hand)
		if ov.has("index_tip") and ov["index_tip"] is Vector3:
			return {"active": true, "position": ov["index_tip"] as Vector3}
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var tracker := _hand_tracker(hand_name)
	if tracker == null or not tracker.has_tracking_data:
		return {"active": false, "position": Vector3.ZERO}
	var origin_xf := _world_origin_transform()
	var checked := _hand_joint_world_xf_checked(origin_xf, tracker, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP)
	if not bool(checked.get("valid", false)):
		return {"active": false, "position": Vector3.ZERO}
	return {"active": true, "position": (checked["xf"] as Transform3D).origin}


func _controller_tracker_profile(hand: int) -> String:
	var tracker_name := "left_hand" if hand == Hand.LEFT else "right_hand"
	var tracker := XRServer.get_tracker(tracker_name) as XRControllerTracker
	if tracker == null:
		return ""
	return String(tracker.profile).to_lower()


func _log_input_mode_if_changed(hand: int, bare: bool, phys: bool) -> void:
	var mode_str := "bare_hand" if bare else ("controller" if phys else "none")
	if _last_logged_mode[hand] == mode_str:
		return
	_last_logged_mode[hand] = mode_str
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var src := hand_tracking_source(hand_name)
	print("XR: hand=%d mode=%s profile='%s' src=%d" % [
		hand,
		mode_str,
		_controller_tracker_profile(hand),
		src,
	])


func is_using_bare_hand(hand: int) -> bool:
	if _has_test_override(hand):
		return String(_get_test_override(hand).get("mode", "bare_hand")) == "bare_hand"
	if runtime == Runtime.NONE or hand < 0 or hand > 1:
		return false
	var mode: String = _classify_hand_input_mode(hand)
	if mode == "bare_hand":
		return true
	if mode == "controller":
		return false
	return _bare_hand_mode_hold[hand] > 0.0


func get_hand_grab_point(hand: int) -> Dictionary:
	if _has_test_override(hand):
		var ov := _get_test_override(hand)
		if ov.has("grab_point") and ov["grab_point"] is Vector3:
			return {"active": true, "position": ov["grab_point"] as Vector3, "basis": Basis.IDENTITY, "bare_hand": true}
		if ov.has("aim_origin") and ov["aim_origin"] is Vector3:
			return {"active": true, "position": ov["aim_origin"] as Vector3, "basis": Basis.IDENTITY, "bare_hand": true}
	if hand < 0 or hand > 1 or runtime == Runtime.NONE:
		return {"active": false, "position": Vector3.ZERO, "basis": Basis.IDENTITY, "bare_hand": false}
	var controller := get_controller(hand)
	if is_using_bare_hand(hand):
		var hand_name := "left" if hand == Hand.LEFT else "right"
		var tracker := _hand_tracker(hand_name)
		if tracker != null and tracker.has_tracking_data:
			var pos := _hand_grab_points[hand]
			if pos == Vector3.ZERO:
				var origin_xf := _world_origin_transform()
				var palm_pos: Vector3 = _hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_PALM).origin
				var thumb_pos: Vector3 = _hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_THUMB_TIP).origin
				var index_pos: Vector3 = _hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin
				pos = palm_pos.lerp((thumb_pos + index_pos) * 0.5, 0.55)
			return {
				"active": true,
				"position": pos,
				"basis": _hand_palm_transforms[hand].basis,
				"bare_hand": true,
			}
		if controller != null and controller.get_is_active():
			return {
				"active": true,
				"position": controller.global_position,
				"basis": controller.global_basis,
				"bare_hand": true,
			}
	if is_physical_controller_active(hand) and controller != null:
		return {
			"active": true,
			"position": controller.global_position,
			"basis": controller.global_basis,
			"bare_hand": false,
		}
	return {"active": false, "position": Vector3.ZERO, "basis": Basis.IDENTITY, "bare_hand": false}


func get_hand_pose_name(hand: int) -> String:
	if hand < 0 or hand > 1:
		return "idle"
	return _hand_pose_names[hand]


func get_hand_pinch_strength(hand: int) -> float:
	if hand < 0 or hand > 1:
		return 0.0
	return _hand_pinch_strength[hand]


func get_hand_palm_transform(hand: int) -> Dictionary:
	if hand < 0 or hand > 1:
		return {"active": false, "transform": Transform3D.IDENTITY}
	return {"active": is_using_bare_hand(hand), "transform": _hand_palm_transforms[hand]}


func is_near_field_interaction(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	return _near_field_active[hand]


func set_near_field_interaction(hand: int, active: bool) -> void:
	if hand < 0 or hand > 1:
		return
	_near_field_active[hand] = active


func get_hand_debug_summary() -> String:
	if runtime == Runtime.NONE:
		return "Escritorio"
	var l_bare := is_using_bare_hand(Hand.LEFT)
	var r_bare := is_using_bare_hand(Hand.RIGHT)
	if l_bare or r_bare:
		var l_txt := "%s(%.1f)" % [_hand_pose_names[0], _hand_pinch_strength[0]] if l_bare else "-"
		var r_txt := "%s(%.1f)" % [_hand_pose_names[1], _hand_pinch_strength[1]] if r_bare else "-"
		var tags := ""
		if _hands_overlapping:
			tags += " [OVL]"
		if _hand_in_rest_zone[0] or _hand_in_rest_zone[1]:
			tags += " [REP]"
		return "MANOS | I:%s D:%s%s" % [l_txt, r_txt, tags]
	var l_phys := is_physical_controller_active(Hand.LEFT)
	var r_phys := is_physical_controller_active(Hand.RIGHT)
	if l_phys or r_phys:
		var l_c := "ON" if l_phys else "-"
		var r_c := "ON" if r_phys else "-"
		return "MANDOS | I:%s D:%s" % [l_c, r_c]
	return "ESPERANDO MANOS / MANDOS"


# --- Hybrid interaction / touch limiting -----------------------------------

## Updates the distance from the hand to its current target. The mode only
## changes while the hand is idle (no pinch/grip/near-field contact); the
## 0.55-0.80 m band is pure hysteresis so a hover jitter cannot flip it.
func update_hand_target_distance(hand: int, dist_m: float) -> void:
	if hand < 0 or hand > 1:
		return
	_hovered_distances[hand] = dist_m
	var current: String = _interaction_modes[hand]
	if is_trigger_pressed(hand) or is_grip_pressed(hand) or _near_field_active[hand]:
		return
	var next_mode: String = current
	if current != "direct" and dist_m <= DIRECT_MODE_MAX_M:
		next_mode = "direct"
	elif current != "indirect" and dist_m >= INDIRECT_MODE_MIN_M:
		next_mode = "indirect"
	if next_mode != current:
		_interaction_modes[hand] = next_mode
		interaction_mode_changed.emit(hand, next_mode)


## "direct" (hand works on nearby content) or "indirect" (aimed far ray).
func get_interaction_mode(hand: int) -> String:
	if hand < 0 or hand > 1:
		return "indirect"
	return _interaction_modes[hand]


## Aim cone thresholds in degrees: x = enter, y = exit.
func get_aim_cone_thresholds() -> Vector2:
	return Vector2(AIM_CONE_ENTER_DEG, AIM_CONE_EXIT_DEG)


## Snapshot of everything the reticle needs for one hand.
func get_hand_aim_state(hand: int) -> Dictionary:
	if hand < 0 or hand > 1:
		return {
			"mode": "indirect",
			"origin": Vector3.ZERO,
			"direction": Vector3.ZERO,
			"hovered_collider": null,
			"distance_m": 99.0,
			"tracking_valid": false,
			"cone_active": false,
		}
	var mode: String = _interaction_modes[hand]
	var origin: Vector3 = get_aim_origin(hand)
	var direction: Vector3 = get_aim_direction(hand)
	var hovered: Object = get_hovered_collider_node(hand)
	var distance_m: float = _hovered_distances[hand]
	var cone_active: bool = _aim_cone_active[hand]
	if hovered is Node3D and direction.length_squared() > 1e-6:
		var target_pos: Vector3 = (hovered as Node3D).global_position
		var to_target := target_pos - origin
		if to_target.length_squared() > 1e-6:
			distance_m = to_target.length()
			var angle_deg: float = rad_to_deg(direction.normalized().angle_to(to_target.normalized()))
			if cone_active:
				if angle_deg > AIM_CONE_EXIT_DEG:
					cone_active = false
			elif angle_deg <= AIM_CONE_ENTER_DEG:
				cone_active = true
	else:
		cone_active = false
	_aim_cone_active[hand] = cone_active
	_hovered_distances[hand] = distance_m
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var tracking_valid: bool = true if runtime == Runtime.NONE else is_hand_tracking_active(hand_name)
	return {
		"mode": mode,
		"origin": origin,
		"direction": direction,
		"hovered_collider": hovered,
		"distance_m": distance_m,
		"tracking_valid": tracking_valid,
		"cone_active": cone_active,
	}


## Declares whether the hand is touching a surface and where. The hand visuals
## use it to clamp fingertip penetration and park the poke ring on the surface.
func set_hand_touch_limit(hand: int, active: bool, contact_point: Vector3 = Vector3.ZERO, contact_normal: Vector3 = Vector3.UP) -> void:
	if hand < 0 or hand > 1:
		return
	var normal := contact_normal
	if normal.length_squared() < 1e-6:
		normal = Vector3.UP
	_touch_limits[hand] = {
		"active": active,
		"contact_point": contact_point,
		"contact_normal": normal.normalized(),
		"hand": hand,
	}


## Current touch limit for the given hand (inactive defaults when unset).
func get_hand_touch_limit(hand: int) -> Dictionary:
	if hand < 0 or hand > 1:
		return {
			"active": false,
			"contact_point": Vector3.ZERO,
			"contact_normal": Vector3.UP,
			"hand": -1,
		}
	var limits: Dictionary = _touch_limits[hand]
	if limits.is_empty():
		return {
			"active": false,
			"contact_point": Vector3.ZERO,
			"contact_normal": Vector3.UP,
			"hand": hand,
		}
	return limits


## Extensions advertised by the active OpenXR interface. Never crashes on
## desktop/headless where no OpenXR interface is registered.
func get_available_openxr_extensions() -> PackedStringArray:
	var result := PackedStringArray()
	var interface: XRInterface = _active_interface()
	if interface == null:
		interface = XRServer.find_interface(INTERFACE_OPENXR)
	if interface == null or not interface.is_initialized() or not interface.has_method("get_available_extensions"):
		return result
	var ext_var: Variant = interface.call("get_available_extensions")
	if ext_var is PackedStringArray:
		var packed: PackedStringArray = ext_var
		return packed
	if ext_var is Array:
		for ext in (ext_var as Array):
			result.append(String(ext))
	return result


func _world_origin_transform() -> Transform3D:
	if _xr_origin_cached == null or not is_instance_valid(_xr_origin_cached):
		_xr_origin_cached = get_tree().root.find_child("XROrigin3D", true, false) as XROrigin3D
	if _xr_origin_cached != null:
		return _xr_origin_cached.global_transform
	return Transform3D.IDENTITY


## Converts a raw hand joint pose (play space, as exposed by XRHandTracker) to
## world space applying the same world scale and XRServer reference frame that
## XRPose.get_adjusted_transform() applies to XRNode3D/XRCamera3D. Recenter
## (XRServer.center_on_hmd) therefore moves hands, controllers and rays together.
func _hand_joint_world_xf(origin_xf: Transform3D, tracker: XRHandTracker, joint: int) -> Transform3D:
	if tracker == null:
		return origin_xf
	var xf := tracker.get_hand_joint_transform(joint)
	if xf.origin.is_finite() and xf.basis.x.is_finite() and xf.basis.y.is_finite() and xf.basis.z.is_finite():
		xf.origin *= float(XRServer.get_world_scale())
		return origin_xf * (XRServer.get_reference_frame() * xf)
	return origin_xf


## Returns {"valid": bool, "xf": Transform3D} validating that the joint has a
## usable tracked position and rejecting zeroed/NaN joint poses that would
## otherwise map to the world floor origin. Accepts POSITION_VALID or
## POSITION_TRACKED (and unknown flags == 0) so a single dropped flag never
## kills the whole hand.
func _hand_joint_world_xf_checked(origin_xf: Transform3D, tracker: XRHandTracker, joint: int) -> Dictionary:
	if tracker == null or not tracker.has_tracking_data:
		return {"valid": false, "xf": origin_xf}
	var pos_mask: int = XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID | XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
	var jflags: int = int(tracker.get_hand_joint_flags(joint))
	if jflags != 0 and (jflags & pos_mask) == 0:
		return {"valid": false, "xf": origin_xf}
	var xf := tracker.get_hand_joint_transform(joint)
	if not xf.origin.is_finite() or xf.origin.length_squared() <= 1e-6:
		return {"valid": false, "xf": origin_xf}
	if not (xf.basis.x.is_finite() and xf.basis.y.is_finite() and xf.basis.z.is_finite()):
		return {"valid": false, "xf": origin_xf}
	xf.origin *= float(XRServer.get_world_scale())
	var world_xf := origin_xf * (XRServer.get_reference_frame() * xf)
	if not world_xf.origin.is_finite() or world_xf.origin.length_squared() <= 1e-6:
		return {"valid": false, "xf": origin_xf}
	return {"valid": true, "xf": world_xf}


func _xr_camera() -> XRCamera3D:
	if _xr_camera_cached == null or not is_instance_valid(_xr_camera_cached):
		_xr_camera_cached = get_tree().root.find_child("XRCamera3D", true, false) as XRCamera3D
	return _xr_camera_cached


func _raw_aim_ray(hand: int) -> Dictionary:
	return _hand_input.raw_aim_ray(self, hand)


func _update_aim_smoothing(delta: float) -> void:
	_hand_input.update_aim_smoothing(self, delta)


func _read_grip(controller: XRController3D) -> bool:
	if not controller.get_is_active():
		return false
	if controller.get_float(ACTION_GRIP) > _grip_threshold:
		return true
	if controller.is_button_pressed("grip_click") or controller.is_button_pressed("grip"):
		return true
	return false


func _read_trigger(controller: XRController3D) -> bool:
	if not controller.get_is_active():
		return false
	if controller.get_float(ACTION_TRIGGER) > _trigger_threshold:
		return true
	if controller.is_button_pressed("trigger_click") or controller.is_button_pressed("trigger") or controller.is_button_pressed("select_button"):
		return true
	return false


# --- Dynamic Spatial Settings ---------------------------------------------

func get_settings_manager() -> SpatialSettingsManagerScript:
	if _settings_manager == null:
		_settings_manager = SpatialSettingsManagerScript.new(true)
	return _settings_manager


func _on_settings_manager_changed(changed_keys: PackedStringArray, snapshot: Dictionary) -> void:
	apply_spatial_settings(snapshot)
	spatial_settings_changed.emit(changed_keys, snapshot)


func _on_settings_live_json_updated(changed_keys: PackedStringArray, document: Dictionary, actor: String) -> void:
	var rules_var: Variant = document.get("interaction_rules", null)
	if rules_var is Dictionary:
		var rules_d: Dictionary = rules_var
		if rules_d.has("direct_poke_priority"):
			_direct_poke_priority = bool(rules_d.get("direct_poke_priority", true))
		if rules_d.has("palm_menu_grace_sec"):
			_palm_menu_grace_sec = clampf(float(rules_d.get("palm_menu_grace_sec", 0.35)), 0.10, 1.50)
	live_json_reloaded.emit(changed_keys, document, actor)


func apply_spatial_settings(settings: Dictionary) -> void:
	var dominant: String = String(settings.get("dominant_hand", _dominant_hand)).strip_edges().to_lower()
	if dominant != "left" and dominant != "right":
		dominant = _dominant_hand
	_dominant_hand = dominant
	_one_handed_mode = bool(settings.get("one_handed_mode", _one_handed_mode))
	var priority: String = String(settings.get("targeting_priority", _targeting_priority)).strip_edges().to_lower()
	if not priority.is_empty():
		_targeting_priority = priority

	if _pose_engine != null:
		_pose_engine.apply_settings(settings)

	var pinch_sens: float = clampf(float(settings.get("pinch_sensitivity", 1.0)), 0.30, 2.00)
	var grip_sens: float = clampf(float(settings.get("grip_sensitivity", 1.0)), 0.30, 2.00)
	_trigger_threshold = clampf(TRIGGER_THRESHOLD / clampf(pinch_sens, 0.50, 1.80), 0.25, 0.85)
	_grip_threshold = clampf(GRIP_THRESHOLD / clampf(grip_sens, 0.50, 1.80), 0.25, 0.85)

	var s: float = clampf(float(settings.get("pointer_smoothing", 0.50)), 0.0, 1.0)
	var orig_min_cut: float
	var orig_beta: float
	var dir_min_cut: float
	var dir_beta: float
	if s < 0.5:
		var t_low: float = s / 0.5
		orig_min_cut = lerpf(5.0, 2.2, t_low)
		orig_beta = lerpf(0.35, 0.12, t_low)
		dir_min_cut = lerpf(3.6, 1.4, t_low)
		dir_beta = lerpf(0.25, 0.09, t_low)
	else:
		var t_high: float = (s - 0.5) / 0.5
		orig_min_cut = lerpf(2.2, 0.7, t_high)
		orig_beta = lerpf(0.12, 0.02, t_high)
		dir_min_cut = lerpf(1.4, 0.5, t_high)
		dir_beta = lerpf(0.09, 0.015, t_high)

	for f_orig in _origin_filters:
		if f_orig is OneEuroFilterScript:
			(f_orig as OneEuroFilterScript).min_cutoff = orig_min_cut
			(f_orig as OneEuroFilterScript).beta = orig_beta
	for f_dir in _dir_filters:
		if f_dir is OneEuroFilterScript:
			(f_dir as OneEuroFilterScript).min_cutoff = dir_min_cut
			(f_dir as OneEuroFilterScript).beta = dir_beta

	var lock_s: float = clampf(float(settings.get("pinch_lock_strength", 0.70)), 0.0, 1.0)
	if lock_s < 0.70:
		var t_l: float = lock_s / 0.70
		_pinch_lock_primary_cutoff = lerpf(1.0, 0.14, t_l)
		_pinch_lock_secondary_cutoff = lerpf(1.0, 0.45, t_l)
	else:
		var t_h: float = (lock_s - 0.70) / 0.30
		_pinch_lock_primary_cutoff = lerpf(0.14, 0.05, t_h)
		_pinch_lock_secondary_cutoff = lerpf(0.45, 0.25, t_h)

	_palm_menu_enabled = bool(settings.get("palm_menu_enabled", true))
	# The PICO hand-interaction extension is still bare-hand tracking; only a
	# physical controller should block the palm menu.
	var palm_policy: RefCounted = get_pico_palm_policy()
	if palm_policy != null:
		palm_policy.set("hold_sec", clampf(float(settings.get("palm_menu_hold_sec", 0.24)), 0.20, 1.50))
	_ray_visible = bool(settings.get("ray_visible", true))
	_reticle_visible = bool(settings.get("reticle_visible", true))
	_near_field_enabled = bool(settings.get("near_field_enabled", true))
	_near_field_poke_depth_m = clampf(float(settings.get("near_field_poke_cm", 1.2)) * 0.01, 0.005, 0.035)
	_hand_skeleton_opacity = clampf(float(settings.get("hand_skeleton_opacity", 1.0)), 0.0, 1.5)
	_pinch_drag_threshold_m = clampf(float(settings.get("pinch_drag_threshold_cm", 2.2)) * 0.01, 0.008, 0.060)
	_direct_grab_radius_m = clampf(float(settings.get("direct_grab_radius_cm", 14.0)) * 0.01, 0.06, 0.28)
	_haptic_strength = clampf(float(settings.get("haptic_strength", 1.0)), 0.0, 1.5)
	_pinch_aim_latch_enabled = bool(settings.get("pinch_aim_latch_enabled", true))
	if _aim_stabilizer != null:
		_aim_stabilizer.set_enabled(_pinch_aim_latch_enabled)
	var aim_mode: String = String(settings.get("indirect_aim_mode", _indirect_aim_mode)).strip_edges().to_lower()
	if aim_mode != "head_hand_t2i":
		aim_mode = "hand_ray"
	_indirect_aim_mode = aim_mode
	_microgestures_enabled = bool(settings.get("microgestures_enabled", true))
	if settings.has("pose_library_enabled"):
		_pose_library_enabled = bool(settings.get("pose_library_enabled", _pose_library_enabled))
	if settings.has("body_poses_enabled"):
		_body_poses_enabled = bool(settings.get("body_poses_enabled", _body_poses_enabled))
	if not _pose_library_enabled:
		for h_lib: int in [Hand.LEFT, Hand.RIGHT]:
			_clear_template_pose(h_lib)
	if not _body_poses_enabled:
		for h_body: int in [Hand.LEFT, Hand.RIGHT]:
			if _body_pose_detector != null:
				_body_pose_detector.reset_hand(h_body)
			_last_body_poses[h_body] = []
	if _settings_manager != null:
		_direct_poke_priority = _settings_manager.get_rule_bool("direct_poke_priority")
		_palm_menu_grace_sec = _settings_manager.get_rule_float("palm_menu_grace_sec")
	elif settings.has("direct_poke_priority"):
		_direct_poke_priority = bool(settings.get("direct_poke_priority", true))

	if not _palm_menu_enabled:
		for h_idx: int in [Hand.LEFT, Hand.RIGHT]:
			if _hand_palm_menu_active[h_idx]:
				_hand_palm_menu_active[h_idx] = false
				palm_menu_toggled.emit(h_idx, false, _hand_palm_transforms[h_idx])


func get_pinch_drag_threshold_m() -> float:
	return _pinch_drag_threshold_m


func get_aim_stabilizer() -> HandAimStabilizerScript:
	return _aim_stabilizer


func get_microgesture_engine() -> HandMicrogestureEngineScript:
	return _microgesture_engine


func get_pose_library() -> HandPoseLibraryScript:
	_ensure_hand_gesture_modules()
	return _pose_library


func get_body_pose_detector() -> HandBodyPoseDetectorScript:
	return _body_pose_detector


func get_action_bridge() -> HandActionBridgeScript:
	return _action_bridge


func get_interaction_router() -> InteractionRouterScript:
	return _interaction_router


func get_template_pose_name(hand: int) -> String:
	if hand < 0 or hand > 1:
		return ""
	return _last_template_poses[hand]


func get_template_pose_confidence(hand: int) -> float:
	if hand < 0 or hand > 1:
		return 0.0
	return _last_template_confidence[hand]


func get_last_body_poses(hand: int) -> Array:
	if hand < 0 or hand > 1:
		return []
	return _last_body_poses[hand]


func is_pose_library_enabled() -> bool:
	return _pose_library_enabled


func is_body_poses_enabled() -> bool:
	return _body_poses_enabled


func get_indirect_aim_mode() -> String:
	return _indirect_aim_mode


func is_pinch_aim_latch_enabled() -> bool:
	return _pinch_aim_latch_enabled


func is_microgestures_enabled() -> bool:
	return _microgestures_enabled


func get_hand_pre_pinch_factor(hand: int) -> float:
	if hand < 0 or hand > 1:
		return 0.0
	return _hand_pre_pinch_factor[hand]


func is_aim_latched(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	return _aim_latched[hand]


func get_last_microgesture_scroll(hand: int) -> Vector2:
	if hand < 0 or hand > 1:
		return Vector2.ZERO
	return _last_microgesture_scroll[hand]


func get_dominant_hand() -> String:
	return _dominant_hand


func is_one_handed_mode() -> bool:
	return _one_handed_mode


func get_targeting_priority() -> String:
	return _targeting_priority


func get_direct_grab_radius_m() -> float:
	return _direct_grab_radius_m


func is_near_field_enabled() -> bool:
	return _near_field_enabled


func get_near_field_poke_depth_m() -> float:
	return _near_field_poke_depth_m


func is_ray_visible() -> bool:
	return _ray_visible


func is_reticle_visible() -> bool:
	return _reticle_visible


func get_hand_skeleton_opacity() -> float:
	return _hand_skeleton_opacity


func is_palm_menu_enabled() -> bool:
	return _palm_menu_enabled


func is_direct_poke_priority() -> bool:
	return _direct_poke_priority


func get_palm_menu_grace_sec() -> float:
	return _palm_menu_grace_sec


func get_live_interaction_document() -> Dictionary:
	return get_settings_manager().get_live_document()


func get_right_hand_gauge_menu() -> Node3D:
	return _gauge_menu


func notify_palm_menu_open(hand: int, open: bool) -> void:
	if _hand_input != null and _hand_input.has_method("set_palm_menu_open"):
		_hand_input.call("set_palm_menu_open", hand, open)
	if _interaction_router != null and _interaction_router.has_method("set_palm_menu_active"):
		_interaction_router.call("set_palm_menu_active", hand, open)


func sync_palm_menu_open_state(hand: int, actual_open: bool) -> void:
	notify_palm_menu_open(hand, actual_open)


## PICO OS 6 system gesture (look at palm + pinch = Home) hook. While active
## (and during the resume grace) app hand interactions and palm menus pause.
func set_system_gesture_active(active: bool) -> void:
	_system_gesture_active = active
	if _hand_input != null and _hand_input.has_method("set_system_gesture_active"):
		_hand_input.call("set_system_gesture_active", active)
	if active:
		for hand_idx in [0, 1]:
			if _hand_palm_menu_active[hand_idx]:
				_hand_palm_menu_active[hand_idx] = false
				palm_menu_toggled.emit(hand_idx, false, _hand_palm_transforms[hand_idx])


func is_system_gesture_active() -> bool:
	if _system_gesture_active:
		return true
	if _hand_input != null and _hand_input.has_method("is_system_gesture_active"):
		return bool(_hand_input.call("is_system_gesture_active"))
	return false


func is_app_interaction_paused_by_system_gesture() -> bool:
	if _hand_input != null and _hand_input.has_method("is_app_interaction_paused_by_system_gesture"):
		return bool(_hand_input.call("is_app_interaction_paused_by_system_gesture"))
	return _system_gesture_active


func get_pico_palm_policy() -> RefCounted:
	if _hand_input != null and _hand_input.has_method("get_pico_palm_policy"):
		return _hand_input.call("get_pico_palm_policy") as RefCounted
	return null


func get_pico_system_guard() -> RefCounted:
	if _hand_input != null and _hand_input.has_method("get_pico_system_guard"):
		return _hand_input.call("get_pico_system_guard") as RefCounted
	return null


func is_palm_up_pending(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	return _palm_up_pending[hand]


## Rich per-hand diagnostics exposed by the XR test harness and the in-headset
## diagnostics panels (why is the pointer hidden? is the hand in rest? did the
## tracker drop flags? is tracking held by the loss grace?).
func get_hand_tracking_diagnostics(hand: int) -> Dictionary:
	if hand < 0 or hand > 1:
		return {}
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var tracker: XRHandTracker = _hand_tracker(hand_name)
	var controller: XRController3D = get_controller(hand)
	var override_active: bool = _has_test_override(hand)
	var palm_flags: int = -1
	var wrist_flags: int = -1
	var index_tip_flags: int = -1
	var palm_pos := Vector3.ZERO
	var dist_cam := -1.0
	if tracker != null and tracker.has_tracking_data:
		palm_flags = int(tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_PALM))
		wrist_flags = int(tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST))
		index_tip_flags = int(tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP))
		var origin_xf := _world_origin_transform()
		palm_pos = _hand_joint_world_xf(origin_xf, tracker, XRHandTracker.HAND_JOINT_PALM).origin
		var cam_diag := _xr_camera()
		if cam_diag != null and palm_pos.is_finite():
			dist_cam = palm_pos.distance_to(cam_diag.global_position)
	var raw_mode: String = _classify_hand_input_mode(hand) if runtime != Runtime.NONE and not override_active else String(_get_test_override(hand).get("mode", "bare_hand"))
	return {
		"hand": hand,
		"side": hand_name,
		"runtime": runtime,
		"profile": _controller_tracker_profile(hand),
		"test_override": override_active,
		"tracker_present": tracker != null,
		"tracker_has_data": tracker != null and tracker.has_tracking_data,
		"tracker_source": hand_tracking_source(hand_name),
		"raw_mode": raw_mode,
		"mode": "bare_hand" if is_using_bare_hand(hand) else ("controller" if is_physical_controller_active(hand) else "none"),
		"tracking_grace_active": is_hand_tracking_grace_active(hand),
		"tracking_grace_remaining": _bare_hand_mode_hold[hand],
		"tracking_valid": is_hand_tracking_valid(hand),
		"valid_pose": override_active or _hand_tracker_has_valid_pose(hand),
		"controller_active": is_physical_controller_active(hand),
		"controller_has_pose": _controller_has_valid_pose(controller),
		"palm_flags": palm_flags,
		"wrist_flags": wrist_flags,
		"index_tip_flags": index_tip_flags,
		"palm_distance_cam_m": dist_cam,
		"rest_zone": _hand_in_rest_zone[hand],
		"occluded_by_other": _hand_occluded_by_other[hand],
		"hands_overlapping": _hands_overlapping,
		"pointer_armed": is_hand_pointer_armed(hand),
		"pointer_pointing": is_hand_pointing_pose(hand),
		"has_valid_aim": has_valid_aim(hand),
		"trigger": is_trigger_pressed(hand),
		"grip": is_grip_pressed(hand),
		"pose": get_hand_pose_name(hand),
		"pinch_strength": get_hand_pinch_strength(hand),
		"pre_pinch_factor": get_hand_pre_pinch_factor(hand),
		"interaction_kind": get_interaction_kind_name(hand),
		"pinch_owner": String((get_pinch_owner(hand) as Node).name) if get_pinch_owner(hand) is Node else "",
		"grip_owner": String((get_grip_owner(hand) as Node).name) if get_grip_owner(hand) is Node else "",
		"reacquire_frames": _hand_reacquire_frames[hand],
	}


func is_hand_tracking_valid(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	if _has_test_override(hand):
		return bool(_get_test_override(hand).get("active", true))
	return _hand_tracking_valid[hand]


func set_test_override(hand: int, cfg: Dictionary) -> void:
	if hand < 0 or hand > 1:
		return
	var merged := cfg.duplicate(true)
	if not merged.has("active"):
		merged["active"] = true
	var prev_pinch := bool(_get_test_override(hand).get("pinch", false)) if _has_test_override(hand) else false
	var prev_grip := bool(_get_test_override(hand).get("grip", false)) if _has_test_override(hand) else false
	_test_override[hand] = merged
	var next_pinch := bool(merged.get("pinch", false))
	var next_grip := bool(merged.get("grip", false))
	var trig_edge := next_pinch and not prev_pinch
	var grip_edge := next_grip and not prev_grip
	_trigger_down[hand] = next_pinch
	_trigger_just_pressed[hand] = trig_edge
	_test_trigger_pending[hand] = _test_trigger_pending[hand] or trig_edge
	_grip_down[hand] = next_grip
	_grip_just_pressed[hand] = grip_edge
	_test_grip_pending[hand] = _test_grip_pending[hand] or grip_edge
	if not next_pinch:
		_pinch_owners[hand] = null
	if not next_grip:
		_grip_owners[hand] = null
	if next_pinch != prev_pinch:
		trigger_changed.emit(hand, next_pinch)
	if next_grip != prev_grip:
		grip_changed.emit(hand, next_grip)


func clear_test_overrides() -> void:
	for hand: int in [0, 1]:
		if _test_override.has(hand):
			_trigger_down[hand] = false
			_trigger_just_pressed[hand] = false
			_test_trigger_pending[hand] = false
			_grip_down[hand] = false
			_grip_just_pressed[hand] = false
			_test_grip_pending[hand] = false
			_pinch_owners[hand] = null
			_grip_owners[hand] = null
	_poke_owners[0] = null
	_poke_owners[1] = null
	_test_override.clear()


func _has_test_override(hand: int) -> bool:
	return not _test_override.is_empty() and _test_override.has(hand)


func _get_test_override(hand: int) -> Dictionary:
	var v: Variant = _test_override.get(hand, {})
	return v as Dictionary if v is Dictionary else {}


## Pure evaluator: true when a hand is hanging down or outside the user's
## forward interaction zone. Never marks an actively-held, engaged, pointing
## or UI-hovering hand as resting; [param was_in_rest] applies hysteresis so a
## hand reaching the bottom chrome does not flicker in and out of rest.
static func evaluate_hand_rest_zone(
	palm_pos: Vector3,
	head_pos: Vector3,
	head_fwd: Vector3,
	is_holding: bool = false,
	was_in_rest: bool = false,
	engaged: bool = false
) -> bool:
	return XRHandInputProcessorScript.evaluate_hand_rest_zone(palm_pos, head_pos, head_fwd, is_holding, was_in_rest, engaged)


static func evaluate_hand_overlap(
	palm_left: Vector3,
	palm_right: Vector3,
	head_pos: Vector3,
	was_overlapping: bool,
	held_left: bool = false,
	held_right: bool = false,
	dominant_hand: int = 1
) -> Dictionary:
	return XRHandInputProcessorScript.evaluate_hand_overlap(
		palm_left,
		palm_right,
		head_pos,
		was_overlapping,
		held_left,
		held_right,
		dominant_hand
	)


func _update_hand_overlap_state(delta: float) -> void:
	_hand_input.update_hand_overlap_state(self, delta)


func is_hands_overlapping() -> bool:
	return _hands_overlapping


func is_hand_occluded_by_other(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	return _hand_occluded_by_other[hand]


func is_hand_in_rest_zone(hand: int) -> bool:
	if hand < 0 or hand > 1:
		return false
	return _hand_in_rest_zone[hand]


func get_hand_overlap_distance_m() -> float:
	return _hand_overlap_dist_m


## Sets the hovered collider node (and optional world hit point/normal) for the
## given hand. Used by ray/poke checks and multimodal deixis sampling.
func set_hovered_collider_node(hand: int, node: Object, hit_pos: Vector3 = Vector3.ZERO, hit_normal: Vector3 = Vector3.UP) -> void:
	if hand < 0 or hand >= _hovered_colliders.size():
		return
	var valid_node: Object = node if is_instance_valid(node) else null
	_hovered_colliders[hand] = valid_node
	if hand < _hovered_hits.size():
		if valid_node != null:
			_hovered_hits[hand] = {
				"collider": valid_node,
				"position": hit_pos,
				"normal": hit_normal,
			}
			if hit_pos != Vector3.ZERO:
				update_hand_target_distance(hand, get_aim_origin(hand).distance_to(hit_pos))
		else:
			_hovered_hits[hand] = {}
			if not is_trigger_pressed(hand) and not is_grip_pressed(hand) and not _near_field_active[hand]:
				update_hand_target_distance(hand, 99.0)


## Returns the currently hovered collider node for the given hand, or null.
func get_hovered_collider_node(hand: int) -> Object:
	if hand < 0 or hand >= _hovered_colliders.size():
		return null
	var node: Variant = _hovered_colliders[hand]
	if not is_instance_valid(node):
		_hovered_colliders[hand] = null
		if hand < _hovered_hits.size():
			_hovered_hits[hand] = {}
		return null
	return node as Object


## Returns the structured hover hit ({hand, collider, position, normal}) for `hand`, or {}.
func get_hovered_hit(hand: int) -> Dictionary:
	if hand < 0 or hand >= _hovered_hits.size():
		return {}
	var info: Dictionary = _hovered_hits[hand]
	if info.is_empty():
		return {}
	var col: Variant = info.get("collider", null)
	if not is_instance_valid(col):
		_hovered_hits[hand] = {}
		if hand < _hovered_colliders.size():
			_hovered_colliders[hand] = null
		return {}
	var out: Dictionary = info.duplicate()
	out["hand"] = hand
	return out


## Returns the primary hovered collider across both hands (right hand first, then left).
func get_primary_hovered_collider() -> Object:
	var right_node: Object = get_hovered_collider_node(Hand.RIGHT)
	if right_node != null:
		return right_node
	return get_hovered_collider_node(Hand.LEFT)


## Returns the primary hovered hit dictionary across both hands, checking dominant hand first.
func get_primary_hovered_hit() -> Dictionary:
	var order: Array[int] = [Hand.RIGHT, Hand.LEFT]
	if get_dominant_hand() == "left":
		order = [Hand.LEFT, Hand.RIGHT]
	for h in order:
		var hit: Dictionary = get_hovered_hit(h)
		if not hit.is_empty():
			return hit
	return {}


## Returns true when running on Android with OpenXRCompositionLayerQuad support
## for hardware-composited Android Surface layers (WebView / MediaPlayer / PdfRenderer).
func is_android_surface_supported() -> bool:
	return OS.get_name() == "Android" and ClassDB.class_exists("OpenXRCompositionLayerQuad")


# --- Shared raycast helper ------------------------------------------------

## Raycasts against the whole physics world and returns the hit when it
## belongs to `target` (usually an Area3D), or an empty Dictionary otherwise.
## Shared by the viewport bridge, the panel and the affordance pill so the
## GRIP/TRIGGER split stays consistent everywhere.
static func ray_hit(world: World3D, from: Vector3, to: Vector3, target: Object) -> Dictionary:
	if world == null or target == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	# intersect_ray returns the hit as a Dictionary (empty when nothing was hit).
	var hit: Dictionary = world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	if hit["collider"] != target:
		return {}
	return hit
