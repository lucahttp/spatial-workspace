extends SceneTree
## Headless test for PicoCapabilityProvider and MRSafeguardController
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path godot-spatial-workspace --script res://scenes/dev/pico_capability_safeguard_test.gd

const PicoProvider = preload("res://scripts/xr/pico_capability_provider.gd")
const MRController = preload("res://scripts/ui/mr_safeguard_controller.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0

func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] ", msg)

func _initialize() -> void:
	call_deferred("_run_checks")

func _run_checks() -> void:
	_test_provider_profiles()
	_test_provider_detect_profile()
	_test_provider_fallbacks()
	_test_mr_safeguard_basic()
	_test_mr_safeguard_translucency()
	_test_mr_safeguard_hysteresis()
	_test_mr_safeguard_audio()
	_test_mr_safeguard_reset()
	
	if _failures.is_empty():
		print("PICO_CAPABILITY_SAFEGUARD_TEST_OK: %d checks passed" % _checks)
		quit(0)
	else:
		printerr("PICO_CAPABILITY_SAFEGUARD_TEST FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)

## PicoCapabilityProvider tests
func _test_provider_profiles() -> void:
	var provider = PicoProvider.new()
	
	## pico4_ultra: no eye/face, no gaze_pinch, no shared_space
	provider.set_profile_override("pico4_ultra")
	var caps = provider.get_capabilities()
	_assert(not caps.get("eye_tracking", true), "pico4_ultra: eye_tracking = false")
	_assert(not caps.get("face_tracking", true), "pico4_ultra: face_tracking = false")
	_assert(not caps.get("gaze_pinch", true), "pico4_ultra: gaze_pinch = false")
	_assert(not caps.get("shared_space", true), "pico4_ultra: shared_space = false")
	_assert(not caps.get("os6_spatial_sdk", true), "pico4_ultra: os6_spatial_sdk = false")
	_assert(caps.get("hand_tracking_26", false), "pico4_ultra: hand_tracking_26 = true")
	_assert(caps.get("controllers", false), "pico4_ultra: controllers = true")
	_assert(caps.get("anchors", false), "pico4_ultra: anchors = true")
	_assert(caps.get("spatial_mesh", false), "pico4_ultra: spatial_mesh = true")
	_assert(caps.get("passthrough", false), "pico4_ultra: passthrough = true")
	
	## pico_space_pro: eye/face/body, shared_space, gaze_pinch, os6
	provider.set_profile_override("pico_space_pro")
	caps = provider.get_capabilities()
	_assert(caps.get("eye_tracking", false), "pico_space_pro: eye_tracking = true")
	_assert(caps.get("face_tracking", false), "pico_space_pro: face_tracking = true")
	_assert(caps.get("body_tracking", false), "pico_space_pro: body_tracking = true")
	_assert(caps.get("gaze_pinch", false), "pico_space_pro: gaze_pinch = true")
	_assert(caps.get("shared_space", false), "pico_space_pro: shared_space = true")
	_assert(caps.get("os6_spatial_sdk", false), "pico_space_pro: os6_spatial_sdk = true")
	_assert(caps.get("system_palm_gesture", false), "pico_space_pro: system_palm_gesture = true")
	_assert(caps.get("keyboard_passthrough", false), "pico_space_pro: keyboard_passthrough = true")
	
	## pico4_pro / enterprise: eye/face true, gaze_pinch true
	provider.set_profile_override("pico4_pro")
	caps = provider.get_capabilities()
	_assert(caps.get("eye_tracking", false), "pico4_pro: eye_tracking = true")
	_assert(caps.get("gaze_pinch", false), "pico4_pro: gaze_pinch = true")
	
	## generic_openxr: conservative, only controllers + basic hand
	provider.set_profile_override("generic_openxr")
	caps = provider.get_capabilities()
	_assert(not caps.get("eye_tracking", true), "generic_openxr: eye_tracking = false")
	_assert(not caps.get("hand_tracking_26", true), "generic_openxr: hand_tracking_26 = false")
	_assert(not caps.get("anchors", true), "generic_openxr: anchors = false")
	_assert(caps.get("controllers", false), "generic_openxr: controllers = true")
	
	## Test supports() and gaze_pinch_available()
	provider.set_profile_override("pico4_ultra")
	_assert(not provider.gaze_pinch_available(), "pico4_ultra: gaze_pinch_available() = false")
	_assert(not provider.supports("gaze_pinch"), "pico4_ultra: supports(gaze_pinch) = false")
	_assert(provider.supports("hand_tracking_26"), "pico4_ultra: supports(hand_tracking_26) = true")
	
	provider.set_profile_override("pico_space_pro")
	_assert(provider.gaze_pinch_available(), "pico_space_pro: gaze_pinch_available() = true")
	_assert(provider.supports("gaze_pinch"), "pico_space_pro: supports(gaze_pinch) = true")
	
	## recommended_pointer_mode
	provider.set_profile_override("pico4_ultra")
	_assert(provider.recommended_pointer_mode() == "hand_ray", "pico4_ultra default pointer = hand_ray")
	_assert(provider.recommended_pointer_mode(true) == "hand_ray", "pico4_ultra with prefer_gaze_pinch = hand_ray (not available)")
	
	provider.set_profile_override("pico_space_pro")
	_assert(provider.recommended_pointer_mode() == "hand_ray", "pico_space_pro default pointer = hand_ray")
	_assert(provider.recommended_pointer_mode(true) == "gaze_pinch", "pico_space_pro with prefer_gaze_pinch = gaze_pinch")
	
	## format_summary
	var summary = provider.format_summary()
	_assert(summary.begins_with("PicoCapabilityProvider: profile=pico_space_pro"), "format_summary includes profile")

func _test_provider_detect_profile() -> void:
	var provider = PicoProvider.new()
	
	## Override takes precedence
	provider.set_profile_override("pico_space_pro")
	_assert(provider.detect_profile() == "pico_space_pro", "detect_profile respects override")
	
	## Runtime info with device_model
	provider.set_profile_override("")
	var info = {"device_model": "PICO Space Pro", "os_version": "6.0"}
	_assert(provider.detect_profile(info) == "pico_space_pro", "detect_profile detects Space Pro from model")
	
	info = {"device_model": "PICO 4 Ultra"}
	_assert(provider.detect_profile(info) == "pico4_ultra", "detect_profile detects Ultra from model")
	
	info = {"device_model": "PICO 4 Pro"}
	_assert(provider.detect_profile(info) == "pico4_pro", "detect_profile detects Pro from model")
	
	## Runtime info with runtime_name + os_version
	info = {"runtime_name": "PICO OpenXR", "os_version": "6.1.0"}
	_assert(provider.detect_profile(info) == "pico_space_pro", "detect_profile detects OS 6 from runtime")
	
	info = {"runtime_name": "PICO OpenXR", "os_version": "5.14.4"}
	_assert(provider.detect_profile(info) == "pico4_ultra", "detect_profile detects OS 5 as Ultra")
	
	## Non-PICO runtime -> generic on non-Android, pico4_ultra on Android
	## We can't easily test OS.get_name() here, but we can test the logic
	info = {"runtime_name": "Meta OpenXR"}
	var result = provider.detect_profile(info)
	_assert(result == "generic_openxr" or result == "pico4_ultra", "detect_profile falls back appropriately for non-PICO runtime")
	
	## Env var override (can't easily set in test, but verify logic)
	## OS.get_environment("SPATIAL_XR_PROFILE") would be checked before runtime_info

func _test_provider_fallbacks() -> void:
	var provider = PicoProvider.new()
	provider.set_profile_override("pico4_ultra")
	
	var fallbacks = provider.get_fallback_modes("gaze_pinch")
	_assert(fallbacks.has("hand_ray"), "gaze_pinch fallback includes hand_ray")
	_assert(fallbacks.has("controller_ray"), "gaze_pinch fallback includes controller_ray")
	_assert(fallbacks.has("poke"), "gaze_pinch fallback includes poke")
	
	fallbacks = provider.get_fallback_modes("eye_tracking")
	_assert(fallbacks.has("hand_ray"), "eye_tracking fallback includes hand_ray")
	
	fallbacks = provider.get_fallback_modes("anchors")
	_assert(fallbacks.has("manual_placement"), "anchors fallback includes manual_placement")
	
	fallbacks = provider.get_fallback_modes("shared_space")
	_assert(fallbacks.has("single_app_full_space"), "shared_space fallback includes single_app_full_space")
	
	fallbacks = provider.get_fallback_modes("unknown_capability")
	_assert(fallbacks.is_empty(), "unknown capability returns empty fallback")

## MRSafeguardController tests
func _test_mr_safeguard_basic() -> void:
	var ctrl = MRController.new()
	
	_assert(ctrl.is_enabled(), "enabled by default")
	_assert(not ctrl.is_translucent(), "not translucent at origin")
	_assert(ctrl.get_scene_alpha() == 1.0, "alpha = 1.0 at origin")
	_assert(ctrl.is_passthrough_visible(), "passthrough always visible")
	
	var state = ctrl.get_state()
	_assert(state.translucent == false, "state.translucent = false")
	_assert(state.scene_alpha == 1.0, "state.scene_alpha = 1.0")
	_assert(state.passthrough_visible == true, "state.passthrough_visible = true")
	_assert(state.moved_beyond_threshold == false, "state.moved_beyond_threshold = false")
	
	ctrl.set_enabled(false)
	_assert(not ctrl.is_enabled(), "set_enabled(false) works")
	ctrl.set_enabled(true)
	_assert(ctrl.is_enabled(), "set_enabled(true) works")
	
	ctrl.force_origin(Vector3(1, 2, 3))
	var s2 = ctrl.get_state()
	_assert(s2.distance_m == 0.0, "force_origin re-bases distance to 0")
	ctrl.update_position(Vector3(1, 2, 3), 0.016)
	_assert(not ctrl.is_translucent(), "force_origin: no translucency at new origin")

func _test_mr_safeguard_translucency() -> void:
	var ctrl = MRController.new()
	ctrl.reset(Vector3.ZERO)
	
	## Move 0.5m - should NOT trigger translucent
	var state = ctrl.update_position(Vector3(0.5, 0, 0), 0.016)
	_assert(not ctrl.is_translucent(), "0.5m: not translucent")
	_assert(state.scene_alpha > 0.9, "0.5m: alpha near 1.0 (got %.3f)" % state.scene_alpha)
	_assert(state.moved_beyond_threshold == false, "0.5m: not beyond threshold")
	_assert(ctrl.is_passthrough_visible(), "passthrough still visible")
	
	## Move 1.2m - SHOULD trigger translucent immediately
	state = ctrl.update_position(Vector3(1.2, 0, 0), 0.016)
	_assert(ctrl.is_translucent(), "1.2m: translucent = true")
	_assert(state.scene_alpha < 1.0, "1.2m: alpha < 1.0 (got %.3f)" % state.scene_alpha)
	_assert(state.moved_beyond_threshold == true, "1.2m: beyond threshold")
	_assert(ctrl.is_passthrough_visible(), "passthrough still visible at 1.2m")
	_assert(state.reason == "moved_beyond_threshold", "reason = moved_beyond_threshold")
	
	## Alpha fades smoothly (no sudden panoramic occlusion) toward 0.35.
	for i in range(60):
		state = ctrl.update_position(Vector3(1.2, 0, 0), 0.016)
	_assert(state.scene_alpha < 0.5, "1.2m: alpha converges to translucent_alpha (got %.3f)" % state.scene_alpha)
	_assert(state.scene_alpha >= 0.34, "1.2m: alpha never below translucent_alpha (got %.3f)" % state.scene_alpha)
	_assert(ctrl.is_passthrough_visible(), "passthrough still visible after fade")

func _test_mr_safeguard_hysteresis() -> void:
	var ctrl = MRController.new()
	ctrl.reset(Vector3.ZERO)
	
	## Move beyond threshold
	ctrl.update_position(Vector3(1.2, 0, 0), 0.016)
	_assert(ctrl.is_translucent(), "translucent after moving beyond")
	
	## Move back to 0.9m (within hysteresis 0.85? No, 0.9 > 0.85)
	## Should stay translucent
	var state = ctrl.update_position(Vector3(0.9, 0, 0), 0.016)
	_assert(ctrl.is_translucent(), "0.9m (> hysteresis): still translucent")
	_assert(state.reason == "within_hysteresis_waiting" or state.reason == "moved_beyond_threshold", "reason = within_hysteresis_waiting at 0.9m")
	
	## Move back to 0.5m (within hysteresis)
	state = ctrl.update_position(Vector3(0.5, 0, 0), 0.016)
	_assert(ctrl.is_translucent(), "0.5m: still translucent during restore_delay")
	_assert(state.reason == "restoring_after_delay" or state.reason == "within_hysteresis_waiting", "reason = restoring_after_delay or within_hysteresis_waiting")
	
	## Simulate waiting for restore_delay_sec (1.0s) plus the smooth fade back.
	for i in range(150):  # >1s delay + fade at 60fps
		state = ctrl.update_position(Vector3(0.5, 0, 0), 0.016)
	
	_assert(not ctrl.is_translucent(), "after restore_delay: no longer translucent")
	_assert(absf(ctrl.get_scene_alpha() - 1.0) < 0.05, "alpha restored to 1.0 (got %.3f)" % ctrl.get_scene_alpha())
	_assert(state.reason == "at_origin", "reason = at_origin after restore")
	
	## Move again beyond threshold - should go translucent again
	state = ctrl.update_position(Vector3(1.2, 0, 0), 0.016)
	_assert(ctrl.is_translucent(), "moved beyond again: translucent again")
	_assert(state.reason == "moved_beyond_threshold", "reason = moved_beyond_threshold on re-trigger")

func _test_mr_safeguard_audio() -> void:
	var ctrl = MRController.new()
	_assert(ctrl.get_default_audio_volume() == 0.5, "DEFAULT_AUDIO_VOLUME = 0.5")
	_assert(MRController.DEFAULT_AUDIO_VOLUME == 0.5, "constant DEFAULT_AUDIO_VOLUME = 0.5")

func _test_mr_safeguard_reset() -> void:
	var ctrl = MRController.new()
	ctrl.reset(Vector3.ZERO)
	
	ctrl.update_position(Vector3(1.5, 0, 0), 0.016)
	_assert(ctrl.is_translucent(), "translucent before reset")
	
	ctrl.reset(Vector3(2, 0, 0))
	_assert(not ctrl.is_translucent(), "reset clears translucent")
	_assert(ctrl.get_scene_alpha() == 1.0, "reset restores alpha = 1.0")
	
	var state = ctrl.get_state()
	_assert(state.distance_m == 0.0, "reset re-bases distance to 0 and clears state")