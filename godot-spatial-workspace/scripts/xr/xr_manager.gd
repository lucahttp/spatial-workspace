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
signal hand_pose_changed(hand: int, pose_name: String, active: bool)
signal palm_menu_toggled(hand: int, active: bool, palm_transform: Transform3D)
signal bimanual_gesture_triggered(gesture_name: String)
signal spatial_settings_changed(changed_keys: PackedStringArray, snapshot: Dictionary)
signal live_json_reloaded(changed_keys: PackedStringArray, document: Dictionary, actor: String)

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

@export var auto_start_session := false
@export var start_in_ar := false
## Builds the spatial stack with the offline demo pipeline when no XR runtime
## is available, so the whole pipeline can be rehearsed on Desktop.
@export var enable_spatial_demo_on_desktop := true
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
var _primary_down: Array[bool] = [false, false]
var _grip_owners: Array = [null, null]
var _pinch_owners: Array = [null, null]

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
var _settings_manager: SpatialSettingsManagerScript = null
var _grip_threshold: float = GRIP_THRESHOLD
var _trigger_threshold: float = TRIGGER_THRESHOLD
var _pinch_lock_primary_cutoff: float = 0.14
var _pinch_lock_secondary_cutoff: float = 0.45
var _palm_menu_enabled: bool = true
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

# Desktop simulation properties
var _desktop_camera: Camera3D = null
var _desktop_grip: bool = false
var _desktop_trigger: bool = false
var _mouse_look_active: bool = false
var _initial_cam_transform: Transform3D = Transform3D.IDENTITY
var _cam_initialized: bool = false


func _ready() -> void:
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
	apply_spatial_settings(_settings_manager.get_all_settings())
	_apply_launch_env_overrides()
	# The runtime has to be detected before the session starts, otherwise the
	# controllers are never bound to the right interface.
	runtime = _detect_runtime()
	runtime_detected.emit(runtime)
	_collect_controllers()
	if runtime == Runtime.NONE and enable_spatial_demo_on_desktop:
		# No headset: bring the spatial stack up in offline demo mode.
		_setup_spatial_environment(true)
	if auto_start_session:
		start_session()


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
	for hand: int in [Hand.LEFT, Hand.RIGHT]:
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
			var primary := controller.is_button_pressed("ax_button") or controller.is_button_pressed("primary_click")
			if primary != _primary_down[hand]:
				_primary_down[hand] = primary
				if primary:
					voice_trigger_pressed.emit()
		else:
			_reset_bare_hand_state(hand)
			if _grip_down[hand]:
				_grip_down[hand] = false
				_grip_owners[hand] = null
				grip_changed.emit(hand, false)
			if _trigger_down[hand]:
				_trigger_down[hand] = false
				_pinch_owners[hand] = null
				trigger_changed.emit(hand, false)
			if _primary_down[hand]:
				_primary_down[hand] = false

	var bimanual_gesture: String = _pose_engine.update_bimanual(delta)
	if not bimanual_gesture.is_empty():
		bimanual_gesture_triggered.emit(bimanual_gesture)


func _reset_bare_hand_state(hand: int) -> void:
	_pose_engine.reset_hand(hand)
	_hand_pinch_strength[hand] = 0.0
	_hand_grab_points[hand] = Vector3.ZERO
	if _hand_pose_names[hand] != "idle":
		_hand_pose_names[hand] = "idle"
		hand_pose_changed.emit(hand, "idle", false)
	if _hand_palm_menu_active[hand]:
		_hand_palm_menu_active[hand] = false
		palm_menu_toggled.emit(hand, false, _hand_palm_transforms[hand])


func _process_bare_hand_pinch(hand: int, delta: float) -> void:
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var tracker := _hand_tracker(hand_name)
	var controller := get_controller(hand)
	var profile := _controller_tracker_profile(hand)
	var is_hand_profile := profile.contains("hand_interaction") or profile.contains("/hand")
	var has_hand_ext := controller != null and controller.get_is_active() and is_hand_profile

	var native_pinch := 0.0
	var native_grasp := 0.0
	var native_trigger_down := false
	var native_grip_down := false
	if has_hand_ext:
		native_pinch = controller.get_float(ACTION_TRIGGER)
		native_grasp = controller.get_float(ACTION_GRIP)
		native_trigger_down = native_pinch > _trigger_threshold or controller.is_button_pressed("trigger_click") or controller.is_button_pressed("trigger")
		native_grip_down = native_grasp > _grip_threshold or controller.is_button_pressed("grip_click") or controller.is_button_pressed("grip")

	if tracker != null and tracker.has_tracking_data:
		var origin_xf := _world_origin_transform()
		var joints: Array[Vector3] = []
		joints.resize(HandPoseEngineScript.JOINT_COUNT)
		for j in range(HandPoseEngineScript.JOINT_COUNT):
			joints[j] = origin_xf * tracker.get_hand_joint_transform(j).origin

		var cam := _xr_camera()
		var head_pos := cam.global_position if cam != null else Vector3.ZERO
		var res: Dictionary = _pose_engine.update_hand(hand, joints, head_pos, delta)

		var next_trigger := bool(res.get("trigger", false)) or native_trigger_down
		if next_trigger != _trigger_down[hand]:
			_trigger_down[hand] = next_trigger
			if not next_trigger:
				_pinch_owners[hand] = null
			trigger_changed.emit(hand, next_trigger)

		var next_grip := bool(res.get("grip", false)) or native_grip_down
		if next_grip != _grip_down[hand]:
			_grip_down[hand] = next_grip
			if not next_grip:
				_grip_owners[hand] = null
			grip_changed.emit(hand, next_grip)

		_hand_pinch_strength[hand] = maxf(float(res.get("pinch_strength", 0.0)), native_pinch)
		_hand_grab_points[hand] = res.get("grab_point", Vector3.ZERO) as Vector3
		var palm_xf := origin_xf * tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_PALM)
		var palm_normal: Vector3 = res.get("palm_normal", Vector3.UP) as Vector3
		palm_xf.origin += palm_normal.normalized() * 0.08
		_hand_palm_transforms[hand] = palm_xf

		var next_pose: String = String(res.get("pose_name", "idle"))
		if next_trigger:
			next_pose = "pinch"
		elif next_grip:
			next_pose = "grip"
		if next_pose != _hand_pose_names[hand]:
			_hand_pose_names[hand] = next_pose
			hand_pose_changed.emit(hand, next_pose, next_pose != "idle")

		var next_palm_menu := _palm_menu_enabled and bool(res.get("palm_up_held", false))
		if next_palm_menu != _hand_palm_menu_active[hand] or next_palm_menu:
			_hand_palm_menu_active[hand] = next_palm_menu
			palm_menu_toggled.emit(hand, next_palm_menu, palm_xf)
		return

	if has_hand_ext:
		if native_trigger_down != _trigger_down[hand]:
			_trigger_down[hand] = native_trigger_down
			if not native_trigger_down:
				_pinch_owners[hand] = null
			trigger_changed.emit(hand, native_trigger_down)
		if native_grip_down != _grip_down[hand]:
			_grip_down[hand] = native_grip_down
			if not native_grip_down:
				_grip_owners[hand] = null
			grip_changed.emit(hand, native_grip_down)
		_hand_pinch_strength[hand] = native_pinch
		_hand_grab_points[hand] = controller.global_position
		var ext_pose := "pinch" if native_trigger_down else ("grip" if native_grip_down else "idle")
		if ext_pose != _hand_pose_names[hand]:
			_hand_pose_names[hand] = ext_pose
			hand_pose_changed.emit(hand, ext_pose, ext_pose != "idle")
		return

	_reset_bare_hand_state(hand)
	if _grip_down[hand]:
		_grip_down[hand] = false
		_grip_owners[hand] = null
		grip_changed.emit(hand, false)
	if _trigger_down[hand]:
		_trigger_down[hand] = false
		_pinch_owners[hand] = null
		trigger_changed.emit(hand, false)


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
	
	# Desktop Grip detection (G key or Middle Mouse)
	var is_gripping := Input.is_key_pressed(KEY_G) or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	if is_gripping != _desktop_grip:
		_desktop_grip = is_gripping
		_grip_down[Hand.RIGHT] = is_gripping
		if not is_gripping:
			_grip_owners[Hand.RIGHT] = null
		grip_changed.emit(Hand.RIGHT, is_gripping)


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
	# RealityKit is checked first: when the Apple plugin is installed it is the
	# runtime that owns the session, and OpenXR may not even be registered.
	var realitykit := XRServer.find_interface(INTERFACE_REALITYKIT)
	if realitykit != null:
		return Runtime.REALITYKIT
	var openxr := XRServer.find_interface(INTERFACE_OPENXR)
	if openxr != null:
		return Runtime.OPENXR
	return Runtime.NONE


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
	if xr_interface == null:
		xr_interface = XRServer.find_interface(INTERFACE_REALITYKIT)
		if xr_interface == null:
			xr_interface = XRServer.find_interface(INTERFACE_OPENXR)
	if xr_interface == null:
		push_warning("XR: no interface available (OpenXR or RealityKit).")
		runtime = Runtime.NONE
		runtime_detected.emit(runtime)
		if enable_spatial_demo_on_desktop:
			call_deferred("_setup_spatial_environment", true)
		return false
	if not xr_interface.is_initialized():
		if not xr_interface.initialize():
			push_warning("XR: interface failed to initialize.")
			runtime = Runtime.NONE
			runtime_detected.emit(runtime)
			if enable_spatial_demo_on_desktop:
				call_deferred("_setup_spatial_environment", true)
			return false
	# OpenXR drives the frame timing on the headset, so the desktop v-sync has
	# to go or the compositor stutters.
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	get_viewport().use_xr = true
	_collect_controllers()
	_setup_hand_visuals()
	var spatial_env := _setup_spatial_environment()
	if spatial_env != null and spatial_env.has_method("enable_demo_mode"):
		# Keep the procedural Demo Room off during live XR sessions (both
		# standalone PICO and PCVR MR) so it does not block real passthrough.
		spatial_env.call("enable_demo_mode", _auto_demo_in_xr)
	if start_in_ar:
		set_passthrough(true)
	print("XR: session active (%s) | passthrough=%s (%s) | demo_room=%s | L_profile=%s | R_profile=%s | L_hand=%s | R_hand=%s" % [
		xr_interface.get_name(),
		str(_passthrough_enabled),
		_passthrough_backend,
		str(_auto_demo_in_xr),
		_controller_tracker_profile(Hand.LEFT),
		_controller_tracker_profile(Hand.RIGHT),
		str(is_hand_tracking_active("left")),
		str(is_hand_tracking_active("right")),
	])
	session_started.emit(runtime)
	return true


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
	if xr_interface == null or not xr_interface.is_initialized():
		return
	set_passthrough(false)
	get_viewport().use_xr = false
	xr_interface.uninitialize()
	session_stopped.emit()


func is_session_active() -> bool:
	return xr_interface != null and xr_interface.is_initialized()


## The interface that owns the running session. OpenXR registers itself as
## the primary interface when it initializes, but the RealityKit plugin only
## exposes its own interface, so the cached one is kept as a fallback.
func _active_interface() -> XRInterface:
	var primary := XRServer.primary_interface
	if primary != null and primary.is_initialized():
		return primary
	if xr_interface != null and xr_interface.is_initialized():
		return xr_interface
	return null


# --- Passthrough -----------------------------------------------------------

## Enables AR passthrough when the runtime supports it.
## Opaque -> VR. Additive -> AR on see-through optics. Alpha -> AR with
## video passthrough (needs a transparent viewport background). On desktop PCVR
## runtimes without alpha/additive blend (e.g. SteamVR + PICO Connect Chroma Key),
## falls back cleanly to a Linear-tonemapped Chroma Key background.
func set_passthrough(enabled: bool) -> bool:
	var interface := _active_interface()
	if interface == null:
		return false
	var viewport := get_viewport()
	if viewport == null:
		return false
	var modes := interface.get_supported_environment_blend_modes()
	var next_backend := "off"
	if enabled:
		var native_alpha := XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in modes
		var native_additive := XRInterface.XR_ENV_BLEND_MODE_ADDITIVE in modes
		if not force_pcvr_chroma_passthrough and native_alpha:
			interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
			viewport.transparent_bg = true
			next_backend = "alpha_blend"
			_clear_environment(Color(0, 0, 0, 0), false)
		elif not force_pcvr_chroma_passthrough and native_additive:
			interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ADDITIVE
			viewport.transparent_bg = false
			next_backend = "additive"
			_clear_environment(Color(0, 0, 0, 0), false)
		elif allow_pcvr_chroma_passthrough and OS.get_name() != "Android":
			if XRInterface.XR_ENV_BLEND_MODE_OPAQUE in modes:
				interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
			viewport.transparent_bg = false
			next_backend = "pcvr_chroma"
			_clear_environment(pcvr_chroma_color, true)
		else:
			push_warning("XR: no passthrough blend mode supported.")
			return false
	else:
		if XRInterface.XR_ENV_BLEND_MODE_OPAQUE in modes:
			interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
		viewport.transparent_bg = false
		_restore_environment()
	_set_floor_visible(not enabled)
	_passthrough_enabled = enabled
	_passthrough_backend = next_backend
	passthrough_changed.emit(enabled)
	passthrough_backend_changed.emit(_passthrough_backend, get_pcvr_chroma_hex())
	return true


## Applies or restores the PCVR Chroma Key passthrough environment directly.
## Works both during a PCVR OpenXR session and in desktop/headless preview.
func apply_pcvr_chroma_passthrough(enabled: bool) -> bool:
	var interface := _active_interface()
	if interface != null:
		var modes := interface.get_supported_environment_blend_modes()
		if XRInterface.XR_ENV_BLEND_MODE_OPAQUE in modes:
			interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	var viewport := get_viewport()
	if viewport != null:
		viewport.transparent_bg = false
	if enabled:
		_clear_environment(pcvr_chroma_color, true)
		_passthrough_backend = "pcvr_chroma"
	else:
		_restore_environment()
		_passthrough_backend = "off"
	_set_floor_visible(not enabled)
	_passthrough_enabled = enabled
	passthrough_changed.emit(enabled)
	passthrough_backend_changed.emit(_passthrough_backend, get_pcvr_chroma_hex())
	return true


## Active passthrough backend identifier: "alpha_blend", "additive", "pcvr_chroma", or "off".
func get_passthrough_backend() -> String:
	return _passthrough_backend


func get_pcvr_chroma_preset() -> String:
	return _pcvr_chroma_preset


func get_pcvr_chroma_hex() -> String:
	return "#%s" % pcvr_chroma_color.to_html(false).to_upper()


## Sets the PCVR Chroma Key background color by preset ("green", "black", "blue")
## or valid HTML hex string ("#00FF00"). Updates live when pcvr_chroma is active.
func set_pcvr_chroma_preset(preset_or_hex: String) -> bool:
	var key := preset_or_hex.strip_edges().to_lower()
	if PCVR_CHROMA_PRESETS.has(key):
		var preset_color: Color = PCVR_CHROMA_PRESETS[key]
		pcvr_chroma_color = preset_color
		_pcvr_chroma_preset = key
	elif Color.html_is_valid(key):
		pcvr_chroma_color = Color.html(key)
		pcvr_chroma_color.a = 1.0
		_pcvr_chroma_preset = "custom"
	else:
		return false

	if _passthrough_enabled and _passthrough_backend == "pcvr_chroma":
		var env := _active_xr_environment()
		if env != null:
			env.background_color = pcvr_chroma_color
		passthrough_backend_changed.emit(_passthrough_backend, get_pcvr_chroma_hex())
	return true


## Cycles the PCVR Chroma Key color through green -> black -> blue and returns the preset name.
func cycle_pcvr_chroma_preset() -> String:
	var idx := PCVR_CHROMA_ORDER.find(_pcvr_chroma_preset)
	var next_idx := (idx + 1) % PCVR_CHROMA_ORDER.size()
	var next_preset: String = PCVR_CHROMA_ORDER[next_idx]
	set_pcvr_chroma_preset(next_preset)
	return next_preset


## True while the session shows the real world (MR) instead of a void (VR).
func is_passthrough_enabled() -> bool:
	return _passthrough_enabled


func _set_floor_visible(is_visible: bool) -> void:
	if not is_inside_tree() or get_tree().root == null:
		return
	var floor_node := get_tree().root.find_child("FloorHorizon", true, false) as Node3D
	if floor_node != null:
		floor_node.visible = is_visible


func _active_xr_environment() -> Environment:
	if not is_inside_tree():
		return null
	var node := get_tree().get_first_node_in_group("xr_environment")
	var world_environment := node as WorldEnvironment
	if world_environment == null:
		return null
	return world_environment.environment


func _clear_environment(bg_color: Color = Color(0, 0, 0, 0), linear_tonemap: bool = false) -> void:
	var env := _active_xr_environment()
	if env == null:
		return
	if not _saved_env_valid:
		_saved_bg_mode = env.background_mode
		_saved_bg_color = env.background_color
		_saved_ambient_source = env.ambient_light_source
		_saved_tonemap_mode = env.tonemap_mode
		_saved_env_valid = true
	env.background_mode = Environment.BG_COLOR
	env.background_color = bg_color
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if linear_tonemap else _saved_tonemap_mode


func _restore_environment() -> void:
	if not _saved_env_valid:
		return
	var env := _active_xr_environment()
	if env == null:
		return
	env.background_mode = _saved_bg_mode
	env.background_color = _saved_bg_color
	env.ambient_light_source = _saved_ambient_source
	env.tonemap_mode = _saved_tonemap_mode


# --- Origin / play space ---------------------------------------------------

## Room-scale recenter: adjusts the play space so the user's head ends up
## centered on the XZ axis, like the "reset view" of a headset. The height
## is preserved, so the eye level relative to the floor does not move and the
## panels keep their vertical placement.
##
## In Godot 4.3 the runtime applies the head pose through the reference frame,
## not through the camera node's transform. Moving the origin does not recenter
## the content relative to the user because both the view and the content move
## together. The only way to truly recenter is `center_on_hmd`, which re-anchors
## the reference frame. The `origin` and `camera` parameters are kept for API
## compatibility and for desktop simulation.
func reset_origin_to_camera(origin: XROrigin3D, camera: XRCamera3D) -> void:
	var interface := _active_interface()
	if interface != null:
		XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
	else:
		# Desktop simulation: use the camera node's transform.
		if origin != null and camera != null and is_instance_valid(origin) and is_instance_valid(camera):
			var offset := origin.to_local(camera.global_position)
			var correction := origin.global_basis * Vector3(offset.x, 0.0, offset.z)
			origin.global_position = origin.global_position - correction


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
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT
	if is_using_bare_hand(hand):
		return true
	return is_physical_controller_active(hand)


func is_physical_controller_active(hand: int) -> bool:
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT
	if is_using_bare_hand(hand):
		return false
	var controller := get_controller(hand)
	return controller != null and controller.get_is_active()


func is_grip_pressed(hand: int) -> bool:
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT and _desktop_grip
	if not is_controller_active(hand):
		return false
	return hand >= 0 and hand < _grip_down.size() and _grip_down[hand]


## Attempts to claim exclusive grip ownership of the given hand for an object.
## Returns true if claimed successfully or if already owned by this object.
func claim_grip(hand: int, owner: Object) -> bool:
	if hand < 0 or hand >= _grip_owners.size() or owner == null:
		return false
	if _grip_owners[hand] == null or _grip_owners[hand] == owner:
		_grip_owners[hand] = owner
		return true
	return false


## Releases grip ownership of the given hand if owned by the caller.
func release_grip(hand: int, owner: Object) -> void:
	if hand >= 0 and hand < _grip_owners.size() and _grip_owners[hand] == owner:
		_grip_owners[hand] = null


## Returns the current owner of the grip on the given hand, or null.
func get_grip_owner(hand: int) -> Object:
	if hand >= 0 and hand < _grip_owners.size():
		return _grip_owners[hand]
	return null


## Returns true if the grip is pressed AND not claimed by another object.
func can_claim_grip(hand: int, claimant: Object) -> bool:
	if not is_grip_pressed(hand):
		return false
	var owner: Object = get_grip_owner(hand)
	return owner == null or owner == claimant


## Attempts to claim exclusive pinch ownership of the given hand for an object.
func claim_pinch(hand: int, owner: Object) -> bool:
	if hand < 0 or hand >= _pinch_owners.size() or owner == null:
		return false
	if _pinch_owners[hand] == null or _pinch_owners[hand] == owner:
		_pinch_owners[hand] = owner
		return true
	return false


## Releases pinch ownership of the given hand if owned by the caller.
func release_pinch(hand: int, owner: Object) -> void:
	if hand >= 0 and hand < _pinch_owners.size() and _pinch_owners[hand] == owner:
		_pinch_owners[hand] = null


## Returns the current owner of the pinch on the given hand, or null.
func get_pinch_owner(hand: int) -> Object:
	if hand >= 0 and hand < _pinch_owners.size():
		return _pinch_owners[hand]
	return null


## Returns true if trigger/pinch is pressed AND not claimed by another object.
func can_claim_pinch(hand: int, claimant: Object) -> bool:
	if not is_trigger_pressed(hand):
		return false
	var owner: Object = get_pinch_owner(hand)
	return owner == null or owner == claimant


func is_trigger_pressed(hand: int) -> bool:
	if runtime == Runtime.NONE:
		return hand == Hand.RIGHT and _desktop_trigger
	if not is_controller_active(hand):
		return false
	return hand >= 0 and hand < _trigger_down.size() and _trigger_down[hand]


## World space origin of the aim ray for the given hand.
func get_aim_origin(hand: int) -> Vector3:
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
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var tracker := _hand_tracker(hand_name)
	if tracker == null or not tracker.has_tracking_data:
		return {"active": false, "position": Vector3.ZERO}
	var origin_xf := _world_origin_transform()
	var world_pos: Vector3 = origin_xf * tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin
	return {"active": true, "position": world_pos}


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
	if runtime == Runtime.NONE or hand < 0 or hand > 1:
		return false
	var hand_name := "left" if hand == Hand.LEFT else "right"
	var tracker := _hand_tracker(hand_name)
	var controller := get_controller(hand)
	var profile := _controller_tracker_profile(hand)
	var ctrl_active := controller != null and controller.get_is_active()
	var is_hand_profile := profile.contains("hand_interaction") or profile.contains("/hand")

	if tracker != null and tracker.has_tracking_data:
		if tracker.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_UNOBSTRUCTED:
			return true
		if tracker.hand_tracking_source == XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER:
			return false
		# SOURCE_UNKNOWN: bare hands if controller inactive OR bound to hand_interaction profile OR empty profile.
		return (not ctrl_active) or profile.is_empty() or is_hand_profile

	if ctrl_active and is_hand_profile:
		return true
	return false


func get_hand_grab_point(hand: int) -> Dictionary:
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
				var palm_pos: Vector3 = origin_xf * tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_PALM).origin
				var thumb_pos: Vector3 = origin_xf * tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_THUMB_TIP).origin
				var index_pos: Vector3 = origin_xf * tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP).origin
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
		return "MANOS | I:%s D:%s" % [l_txt, r_txt]
	var l_phys := is_physical_controller_active(Hand.LEFT)
	var r_phys := is_physical_controller_active(Hand.RIGHT)
	if l_phys or r_phys:
		var l_c := "ON" if l_phys else "-"
		var r_c := "ON" if r_phys else "-"
		return "MANDOS | I:%s D:%s" % [l_c, r_c]
	return "ESPERANDO MANOS / MANDOS"


func _world_origin_transform() -> Transform3D:
	if _xr_origin_cached == null or not is_instance_valid(_xr_origin_cached):
		_xr_origin_cached = get_tree().root.find_child("XROrigin3D", true, false) as XROrigin3D
	if _xr_origin_cached != null:
		return _xr_origin_cached.global_transform
	return Transform3D.IDENTITY


func _xr_camera() -> XRCamera3D:
	if _xr_camera_cached == null or not is_instance_valid(_xr_camera_cached):
		_xr_camera_cached = get_tree().root.find_child("XRCamera3D", true, false) as XRCamera3D
	return _xr_camera_cached


func _raw_aim_ray(hand: int) -> Dictionary:
	var controller := get_controller(hand)
	var profile := _controller_tracker_profile(hand)
	var bare := is_using_bare_hand(hand)

	if bare:
		if controller != null and controller.get_is_active() and (profile.contains("hand_interaction") or profile.contains("/hand")):
			return {
				"active": true,
				"origin": controller.global_position,
				"direction": -controller.global_basis.z.normalized(),
			}
		var hand_name := "left" if hand == Hand.LEFT else "right"
		var tracker := _hand_tracker(hand_name)
		if tracker != null and tracker.has_tracking_data:
			var origin_xf := _world_origin_transform()
			var palm_p: Vector3 = origin_xf * tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_PALM).origin
			var idx_prox: Vector3 = origin_xf * tracker.get_hand_joint_transform(XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL).origin
			var anchor: Vector3 = palm_p.lerp(idx_prox, 0.5)
			var cam := _xr_camera()
			var ray_dir := Vector3(0.0, 0.0, -1.0)
			if cam != null:
				var side := -0.18 if hand == Hand.LEFT else 0.18
				var shoulder := cam.global_position + Vector3(0.0, -0.18, 0.0) + cam.global_basis.x * side
				var delta_v := anchor - shoulder
				if delta_v.length_squared() > 0.0004:
					ray_dir = delta_v.normalized()
			return {
				"active": true,
				"origin": anchor,
				"direction": ray_dir,
			}

	if controller != null and controller.get_is_active():
		return {
			"active": true,
			"origin": controller.global_position,
			"direction": -controller.global_basis.z.normalized(),
		}
	return {"active": false, "origin": Vector3.ZERO, "direction": Vector3.ZERO}


func _update_aim_smoothing(delta: float) -> void:
	var dt := maxf(delta, 0.001)
	for hand: int in [Hand.LEFT, Hand.RIGHT]:
		var raw := _raw_aim_ray(hand)
		if not bool(raw.get("active", false)):
			_smooth_init[hand] = false
			_smooth_origin[hand] = Vector3.ZERO
			_smooth_dir[hand] = Vector3.ZERO
			_prev_raw_origin[hand] = Vector3.ZERO
			if hand < _origin_filters.size():
				(_origin_filters[hand] as OneEuroFilterScript).reset()
			if hand < _dir_filters.size():
				(_dir_filters[hand] as OneEuroFilterScript).reset()
			continue
		var raw_origin: Vector3 = raw["origin"]
		var raw_dir: Vector3 = raw["direction"]
		var hand_speed := 0.0
		if _smooth_init[hand]:
			hand_speed = raw_origin.distance_to(_prev_raw_origin[hand]) / dt
		_prev_raw_origin[hand] = raw_origin

		var cutoff_scale := 1.0
		if is_using_bare_hand(hand):
			if _hand_pinch_strength[hand] > 0.40 and hand_speed < 0.35 and _pinch_owners[hand] == null:
				cutoff_scale = _pinch_lock_primary_cutoff
			elif _hand_pinch_strength[hand] > 0.35:
				cutoff_scale = _pinch_lock_secondary_cutoff

		if hand < _origin_filters.size() and hand < _dir_filters.size():
			var o_filter := _origin_filters[hand] as OneEuroFilterScript
			var d_filter := _dir_filters[hand] as OneEuroFilterScript
			_smooth_origin[hand] = o_filter.filter(raw_origin, dt, cutoff_scale)
			var filtered_dir := d_filter.filter(raw_dir, dt, cutoff_scale)
			_smooth_dir[hand] = filtered_dir.normalized() if filtered_dir.length_squared() > 0.0001 else raw_dir
			_smooth_init[hand] = true
		else:
			_smooth_origin[hand] = raw_origin
			_smooth_dir[hand] = raw_dir
			_smooth_init[hand] = true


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
	if controller.is_button_pressed("trigger_click") or controller.is_button_pressed("trigger"):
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
	_ray_visible = bool(settings.get("ray_visible", true))
	_reticle_visible = bool(settings.get("reticle_visible", true))
	_near_field_enabled = bool(settings.get("near_field_enabled", true))
	_near_field_poke_depth_m = clampf(float(settings.get("near_field_poke_cm", 1.2)) * 0.01, 0.005, 0.035)
	_hand_skeleton_opacity = clampf(float(settings.get("hand_skeleton_opacity", 1.0)), 0.0, 1.5)
	_pinch_drag_threshold_m = clampf(float(settings.get("pinch_drag_threshold_cm", 2.2)) * 0.01, 0.008, 0.060)
	_direct_grab_radius_m = clampf(float(settings.get("direct_grab_radius_cm", 14.0)) * 0.01, 0.06, 0.28)
	_haptic_strength = clampf(float(settings.get("haptic_strength", 1.0)), 0.0, 1.5)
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
