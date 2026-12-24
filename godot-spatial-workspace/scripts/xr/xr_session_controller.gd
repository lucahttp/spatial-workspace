class_name SpatialXRSessionController
extends RefCounted
## Owns XR runtime detection, OpenXR/RealityKit session lifecycle, MR
## passthrough & PCVR chroma switching, WorldEnvironment save/restore, and
## room-scale recenter. Extracted from SpatialXRManager so session plumbing
## stays separated from hand-tracking and interaction state.

const INTERFACE_OPENXR := "OpenXR"
const INTERFACE_REALITYKIT := "RealityKit"
const PCVR_CHROMA_PRESETS := {
	"green": Color(0.0, 1.0, 0.0, 1.0),
	"black": Color(0.0, 0.0, 0.0, 1.0),
	"blue": Color(0.0, 0.0, 1.0, 1.0),
}
const PCVR_CHROMA_ORDER := ["green", "black", "blue"]
## PICO's own launcher (VRShell2) requests 72 Hz: a 13.89 ms budget that
## aligns with the passthrough compositor and cuts GPU pressure 20 % vs 90 Hz.
const DEFAULT_ANDROID_REFRESH_RATE := 72.0


func detect_runtime(mgr: Node) -> int:
	var realitykit := XRServer.find_interface(INTERFACE_REALITYKIT)
	if realitykit != null:
		return mgr.Runtime.REALITYKIT
	var openxr := XRServer.find_interface(INTERFACE_OPENXR)
	if openxr != null:
		return mgr.Runtime.OPENXR
	return mgr.Runtime.NONE


func active_interface(mgr: Node) -> XRInterface:
	var primary := XRServer.primary_interface
	if primary != null and primary.is_initialized():
		return primary
	if mgr.xr_interface != null and mgr.xr_interface.is_initialized():
		return mgr.xr_interface
	return null


func start_session(mgr: Node) -> bool:
	if mgr.xr_interface == null:
		mgr.xr_interface = XRServer.find_interface(INTERFACE_REALITYKIT)
		if mgr.xr_interface == null:
			mgr.xr_interface = XRServer.find_interface(INTERFACE_OPENXR)
	if mgr.xr_interface == null:
		push_warning("XR: no interface available (OpenXR or RealityKit).")
		mgr.runtime = mgr.Runtime.NONE
		mgr.runtime_detected.emit(mgr.runtime)
		if mgr.enable_spatial_demo_on_desktop:
			mgr.call_deferred("_setup_spatial_environment", true)
		return false
	if not mgr.xr_interface.is_initialized():
		if not mgr.xr_interface.initialize():
			push_warning("XR: interface failed to initialize.")
			mgr.runtime = mgr.Runtime.NONE
			mgr.runtime_detected.emit(mgr.runtime)
			if mgr.enable_spatial_demo_on_desktop:
				mgr.call_deferred("_setup_spatial_environment", true)
			return false
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_configure_xr_display(mgr)
	mgr.get_viewport().use_xr = true
	mgr._collect_controllers()
	mgr._setup_hand_visuals()
	var spatial_env: Node3D = mgr._setup_spatial_environment()
	if spatial_env != null and spatial_env.has_method("enable_demo_mode"):
		spatial_env.call("enable_demo_mode", mgr._auto_demo_in_xr)
	if mgr.start_in_ar:
		set_passthrough(mgr, true)
	print("XR: session active (%s) | passthrough=%s (%s) | demo_room=%s | L_profile=%s | R_profile=%s | L_hand=%s | R_hand=%s" % [
		mgr.xr_interface.get_name(),
		str(mgr._passthrough_enabled),
		mgr._passthrough_backend,
		str(mgr._auto_demo_in_xr),
		mgr._controller_tracker_profile(mgr.Hand.LEFT),
		mgr._controller_tracker_profile(mgr.Hand.RIGHT),
		str(mgr.is_hand_tracking_active("left")),
		str(mgr.is_hand_tracking_active("right")),
	])
	mgr.session_started.emit(mgr.runtime)
	return true


## Applies display refresh rate and logs foveation/render-scale state as soon
## as the OpenXR session is initialized. Every call is feature-gated so runtimes
## without XR_FB_display_refresh_rate simply keep their default rate.
func _configure_xr_display(mgr: Node) -> void:
	var iface: XRInterface = mgr.xr_interface
	if iface == null or not iface.has_method("set_display_refresh_rate"):
		return
	var env_rate := OS.get_environment("SPATIAL_XR_REFRESH_RATE").strip_edges()
	var target_rate := 0.0
	if not env_rate.is_empty():
		target_rate = float(env_rate)
	elif OS.get_name() == "Android":
		target_rate = DEFAULT_ANDROID_REFRESH_RATE
	var available: Array[float] = []
	if iface.has_method("get_available_display_refresh_rates"):
		var rates_v: Variant = iface.call("get_available_display_refresh_rates")
		if rates_v is Array or rates_v is PackedFloat32Array or rates_v is PackedFloat64Array:
			for rate_v in rates_v:
				available.append(float(rate_v))
	var requested := false
	var rate_ok := available.is_empty()
	for available_rate in available:
		if absf(available_rate - target_rate) < 0.5:
			rate_ok = true
			break
	if target_rate > 0.0 and rate_ok:
		iface.call("set_display_refresh_rate", target_rate)
		requested = true
	var current_rate: Variant = iface.call("get_display_refresh_rate") if iface.has_method("get_display_refresh_rate") else "?"
	var fov_supported: Variant = iface.call("is_foveation_supported") if iface.has_method("is_foveation_supported") else "?"
	var fov_level: Variant = iface.call("get_foveation_level") if iface.has_method("get_foveation_level") else "?"
	var fov_dynamic: Variant = iface.call("get_foveation_dynamic") if iface.has_method("get_foveation_dynamic") else "?"
	var render_scale: Variant = iface.call("get_render_target_size_multiplier") if iface.has_method("get_render_target_size_multiplier") else "?"
	print("XR_DISPLAY: rate=%s requested=%s target=%.0f available=%s | foveation_supported=%s level=%s dynamic=%s render_scale=%s" % [
		str(current_rate),
		str(requested),
		target_rate,
		str(available),
		str(fov_supported),
		str(fov_level),
		str(fov_dynamic),
		str(render_scale),
	])


func stop_session(mgr: Node) -> void:
	if mgr.xr_interface == null or not mgr.xr_interface.is_initialized():
		return
	set_passthrough(mgr, false)
	mgr.get_viewport().use_xr = false
	mgr.xr_interface.uninitialize()
	mgr.session_stopped.emit()


func set_passthrough(mgr: Node, enabled: bool) -> bool:
	var interface := active_interface(mgr)
	if interface == null:
		return false
	var viewport: Viewport = mgr.get_viewport()
	if viewport == null:
		return false
	var modes := interface.get_supported_environment_blend_modes()
	var next_backend := "off"
	if enabled:
		var native_alpha := XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND in modes
		var native_additive := XRInterface.XR_ENV_BLEND_MODE_ADDITIVE in modes
		if not mgr.force_pcvr_chroma_passthrough and native_alpha:
			interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
			viewport.transparent_bg = true
			next_backend = "alpha_blend"
			clear_environment(mgr, Color(0, 0, 0, 0), false)
		elif not mgr.force_pcvr_chroma_passthrough and native_additive:
			interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ADDITIVE
			viewport.transparent_bg = false
			next_backend = "additive"
			clear_environment(mgr, Color(0, 0, 0, 0), false)
		elif mgr.allow_pcvr_chroma_passthrough and OS.get_name() != "Android":
			if XRInterface.XR_ENV_BLEND_MODE_OPAQUE in modes:
				interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
			viewport.transparent_bg = false
			next_backend = "pcvr_chroma"
			clear_environment(mgr, mgr.pcvr_chroma_color, true)
		else:
			push_warning("XR: no passthrough blend mode supported.")
			return false
	else:
		if XRInterface.XR_ENV_BLEND_MODE_OPAQUE in modes:
			interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
		viewport.transparent_bg = false
		restore_environment(mgr)
	set_floor_visible(mgr, not enabled)
	mgr._passthrough_enabled = enabled
	mgr._passthrough_backend = next_backend
	mgr.passthrough_changed.emit(enabled)
	mgr.passthrough_backend_changed.emit(mgr._passthrough_backend, get_pcvr_chroma_hex(mgr))
	return true


func apply_pcvr_chroma_passthrough(mgr: Node, enabled: bool) -> bool:
	var interface := active_interface(mgr)
	if interface != null:
		var modes := interface.get_supported_environment_blend_modes()
		if XRInterface.XR_ENV_BLEND_MODE_OPAQUE in modes:
			interface.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	var viewport: Viewport = mgr.get_viewport()
	if viewport != null:
		viewport.transparent_bg = false
	if enabled:
		clear_environment(mgr, mgr.pcvr_chroma_color, true)
		mgr._passthrough_backend = "pcvr_chroma"
	else:
		restore_environment(mgr)
		mgr._passthrough_backend = "off"
	set_floor_visible(mgr, not enabled)
	mgr._passthrough_enabled = enabled
	mgr.passthrough_changed.emit(enabled)
	mgr.passthrough_backend_changed.emit(mgr._passthrough_backend, get_pcvr_chroma_hex(mgr))
	return true


func get_pcvr_chroma_hex(mgr: Node) -> String:
	return "#%s" % (mgr.pcvr_chroma_color as Color).to_html(false).to_upper()


func set_pcvr_chroma_preset(mgr: Node, preset_or_hex: String) -> bool:
	var key := preset_or_hex.strip_edges().to_lower()
	if PCVR_CHROMA_PRESETS.has(key):
		var preset_color: Color = PCVR_CHROMA_PRESETS[key]
		mgr.pcvr_chroma_color = preset_color
		mgr._pcvr_chroma_preset = key
	elif Color.html_is_valid(key):
		mgr.pcvr_chroma_color = Color.html(key)
		mgr.pcvr_chroma_color.a = 1.0
		mgr._pcvr_chroma_preset = "custom"
	else:
		return false
	if mgr._passthrough_enabled and mgr._passthrough_backend == "pcvr_chroma":
		var env := active_xr_environment(mgr)
		if env != null:
			env.background_color = mgr.pcvr_chroma_color
		mgr.passthrough_backend_changed.emit(mgr._passthrough_backend, get_pcvr_chroma_hex(mgr))
	return true


func cycle_pcvr_chroma_preset(mgr: Node) -> String:
	var idx := PCVR_CHROMA_ORDER.find(mgr._pcvr_chroma_preset)
	var next_idx := (idx + 1) % PCVR_CHROMA_ORDER.size()
	var next_preset: String = PCVR_CHROMA_ORDER[next_idx]
	set_pcvr_chroma_preset(mgr, next_preset)
	return next_preset


func set_floor_visible(mgr: Node, is_visible: bool) -> void:
	if not mgr.is_inside_tree() or mgr.get_tree().root == null:
		return
	var floor_node := mgr.get_tree().root.find_child("FloorHorizon", true, false) as Node3D
	if floor_node != null:
		floor_node.visible = is_visible


func active_xr_environment(mgr: Node) -> Environment:
	if not mgr.is_inside_tree():
		return null
	var node := mgr.get_tree().get_first_node_in_group("xr_environment")
	var world_environment := node as WorldEnvironment
	if world_environment == null:
		return null
	return world_environment.environment


func clear_environment(mgr: Node, bg_color: Color = Color(0, 0, 0, 0), linear_tonemap: bool = false) -> void:
	var env := active_xr_environment(mgr)
	if env == null:
		return
	if not mgr._saved_env_valid:
		mgr._saved_bg_mode = env.background_mode
		mgr._saved_bg_color = env.background_color
		mgr._saved_ambient_source = env.ambient_light_source
		mgr._saved_tonemap_mode = env.tonemap_mode
		mgr._saved_env_valid = true
	env.background_mode = Environment.BG_COLOR
	env.background_color = bg_color
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR if linear_tonemap else mgr._saved_tonemap_mode


func restore_environment(mgr: Node) -> void:
	if not mgr._saved_env_valid:
		return
	var env := active_xr_environment(mgr)
	if env == null:
		return
	env.background_mode = mgr._saved_bg_mode
	env.background_color = mgr._saved_bg_color
	env.ambient_light_source = mgr._saved_ambient_source
	env.tonemap_mode = mgr._saved_tonemap_mode


func reset_origin_to_camera(mgr: Node, origin: XROrigin3D, camera: XRCamera3D) -> void:
	var interface := active_interface(mgr)
	if interface != null:
		XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
	else:
		if origin != null and camera != null and is_instance_valid(origin) and is_instance_valid(camera):
			var offset := origin.to_local(camera.global_position)
			var correction := origin.global_basis * Vector3(offset.x, 0.0, offset.z)
			origin.global_position = origin.global_position - correction
