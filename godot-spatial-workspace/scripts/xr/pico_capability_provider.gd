extends RefCounted
class_name PicoCapabilityProvider

## Known device profiles with capabilities
## Based on PICO 4 Ultra (OS 5, no eye/face tracking), PICO 4 Pro/Enterprise (eye/face), PICO Space Pro (OS 6, full suite)
const PROFILES: Dictionary = {
	"pico4_ultra": {
		"eye_tracking": false,
		"face_tracking": false,
		"hand_tracking_26": true,
		"controllers": true,
		"anchors": true,
		"spatial_mesh": true,
		"passthrough": true,
		"shared_space": false,
		"os6_spatial_sdk": false,
		"system_palm_gesture": false,
		"gaze_pinch": false,
		"keyboard_passthrough": false,
		"body_tracking": false,
	},
	"pico4_pro": {
		"eye_tracking": true,
		"face_tracking": true,
		"hand_tracking_26": true,
		"controllers": true,
		"anchors": true,
		"spatial_mesh": true,
		"passthrough": true,
		"shared_space": false,
		"os6_spatial_sdk": false,
		"system_palm_gesture": false,
		"gaze_pinch": true,
		"keyboard_passthrough": false,
		"body_tracking": false,
	},
	"pico4_enterprise": {
		"eye_tracking": true,
		"face_tracking": true,
		"hand_tracking_26": true,
		"controllers": true,
		"anchors": true,
		"spatial_mesh": true,
		"passthrough": true,
		"shared_space": false,
		"os6_spatial_sdk": false,
		"system_palm_gesture": false,
		"gaze_pinch": true,
		"keyboard_passthrough": false,
		"body_tracking": false,
	},
	"pico_space_pro": {
		"eye_tracking": true,
		"face_tracking": true,
		"hand_tracking_26": true,
		"controllers": true,
		"anchors": true,
		"spatial_mesh": true,
		"passthrough": true,
		"shared_space": true,
		"os6_spatial_sdk": true,
		"system_palm_gesture": true,
		"gaze_pinch": true,
		"keyboard_passthrough": true,
		"body_tracking": true,
	},
	"generic_openxr": {
		"eye_tracking": false,
		"face_tracking": false,
		"hand_tracking_26": false,
		"controllers": true,
		"anchors": false,
		"spatial_mesh": false,
		"passthrough": false,
		"shared_space": false,
		"os6_spatial_sdk": false,
		"system_palm_gesture": false,
		"gaze_pinch": false,
		"keyboard_passthrough": false,
		"body_tracking": false,
	},
}

var _current_profile: String = ""
var _profile_override: String = ""

## Set a profile override for testing (takes precedence over detection).
## Pass an empty string to clear the override.
func set_profile_override(name: String) -> void:
	if name == "":
		_profile_override = ""
		_current_profile = ""
		return
	if PROFILES.has(name):
		_profile_override = name
		_current_profile = name
	else:
		printerr("[PicoCapabilityProvider] Unknown profile override: ", name)

## Detect profile from runtime info and environment
## Priority: override > env var > runtime_info hints > OS detection
func detect_profile(runtime_info: Dictionary = {}) -> String:
	if _profile_override != "":
		_current_profile = _profile_override
		return _current_profile
	
	## Check environment variable
	var env_profile = OS.get_environment("SPATIAL_XR_PROFILE")
	if env_profile != "" and PROFILES.has(env_profile):
		_current_profile = env_profile
		return _current_profile
	
	## Check runtime_info hints
	if runtime_info.has("device_model"):
		var model = str(runtime_info["device_model"]).to_lower().replace(" ", "_").replace("-", "_")
		if model.contains("space_pro") or model.contains("swan"):
			_current_profile = "pico_space_pro"
			return _current_profile
		if model.contains("pro") or model.contains("enterprise"):
			if model.contains("ultra"):
				_current_profile = "pico4_ultra"
			else:
				_current_profile = "pico4_pro"
			return _current_profile
		if model.contains("ultra"):
			_current_profile = "pico4_ultra"
			return _current_profile
	
	if runtime_info.has("runtime_name"):
		var runtime = str(runtime_info["runtime_name"]).to_lower()
		if runtime.contains("pico") or runtime.contains("PICO"):
			if runtime_info.has("os_version"):
				var os_ver = str(runtime_info["os_version"])
				if os_ver.begins_with("6."):
					_current_profile = "pico_space_pro"
					return _current_profile
			_current_profile = "pico4_ultra"
			return _current_profile
	
	## Fallback: Android + PICO runtime hints -> pico4_ultra, else generic
	if OS.get_name() == "Android":
		_current_profile = "pico4_ultra"
		return _current_profile
	
	_current_profile = "generic_openxr"
	return _current_profile

func get_profile() -> String:
	if _current_profile == "":
		detect_profile()
	return _current_profile

func get_capabilities() -> Dictionary:
	var profile = get_profile()
	if PROFILES.has(profile):
		return PROFILES[profile].duplicate(true)
	return PROFILES["generic_openxr"].duplicate(true)

func supports(capability: String) -> bool:
	return get_capabilities().get(capability, false)

func gaze_pinch_available() -> bool:
	return get_capabilities().get("gaze_pinch", false)

## Returns recommended pointer mode for the current profile
## "hand_ray" default on Ultra, "gaze_pinch" only if available and requested
func recommended_pointer_mode(prefer_gaze_pinch: bool = false) -> String:
	if prefer_gaze_pinch and gaze_pinch_available():
		return "gaze_pinch"
	return "hand_ray"

## Returns fallback modes for a capability that isn't supported
func get_fallback_modes(capability: String) -> Array[String]:
	match capability:
		"gaze_pinch":
			return ["hand_ray", "controller_ray", "poke"]
		"eye_tracking":
			return ["hand_ray", "controller_ray"]
		"face_tracking":
			return []
		"hand_tracking_26":
			return ["hand_ray_basic", "controller_ray"]
		"anchors":
			return ["manual_placement"]
		"spatial_mesh":
			return ["plane_detection_basic"]
		"shared_space":
			return ["single_app_full_space"]
		"os6_spatial_sdk":
			return ["openxr_standard"]
		"system_palm_gesture":
			return ["custom_palm_menu"]
		"keyboard_passthrough":
			return ["virtual_keyboard", "voice_input"]
		"body_tracking":
			return []
		_:
			return []

func format_summary() -> String:
	var caps = get_capabilities()
	var profile = get_profile()
	var supported = []
	for key in caps:
		if caps[key]:
			supported.append(key)
	return "PicoCapabilityProvider: profile=%s, capabilities=[%s]" % [profile, ", ".join(supported)]