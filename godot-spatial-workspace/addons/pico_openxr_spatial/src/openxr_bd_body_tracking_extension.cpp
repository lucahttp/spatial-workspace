#include "openxr_bd_body_tracking_extension.h"

#include <godot_cpp/classes/open_xrapi_extension.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;

namespace {

const char *const kBdJointNames[XR_BODY_JOINT_COUNT_BD] = {
	"pelvis",
	"left_hip",
	"right_hip",
	"spine1",
	"left_knee",
	"right_knee",
	"spine2",
	"left_ankle",
	"right_ankle",
	"spine3",
	"left_foot",
	"right_foot",
	"neck",
	"left_collar",
	"right_collar",
	"head",
	"left_shoulder",
	"right_shoulder",
	"left_elbow",
	"right_elbow",
	"left_wrist",
	"right_wrist",
	"left_hand",
	"right_hand",
};

} // namespace

OpenXRBdBodyTrackingExtension *OpenXRBdBodyTrackingExtension::singleton = nullptr;

OpenXRBdBodyTrackingExtension *OpenXRBdBodyTrackingExtension::get_singleton() {
	if (singleton == nullptr) {
		singleton = memnew(OpenXRBdBodyTrackingExtension());
	}
	return singleton;
}

OpenXRBdBodyTrackingExtension::OpenXRBdBodyTrackingExtension() :
		OpenXRExtensionWrapper() {
	ERR_FAIL_COND_MSG(singleton != nullptr, "An OpenXRBdBodyTrackingExtension singleton already exists.");
	singleton = this;
	request_extensions[XR_BD_BODY_TRACKING_EXTENSION_NAME] = &ext_body_tracking;
}

OpenXRBdBodyTrackingExtension::~OpenXRBdBodyTrackingExtension() {
	tracker = XR_NULL_HANDLE;
	latest_joints.clear();
	funcs_initialized = false;
	session_ready = false;
	tracker_created = false;
	if (singleton == this) {
		singleton = nullptr;
	}
}

void OpenXRBdBodyTrackingExtension::_bind_methods() {
	ClassDB::bind_method(D_METHOD("is_body_tracking_supported"), &OpenXRBdBodyTrackingExtension::is_body_tracking_supported);
	ClassDB::bind_method(D_METHOD("is_tracker_created"), &OpenXRBdBodyTrackingExtension::is_tracker_created);
	ClassDB::bind_method(D_METHOD("is_streaming_enabled"), &OpenXRBdBodyTrackingExtension::is_streaming_enabled);
	ClassDB::bind_method(D_METHOD("set_streaming_enabled", "enabled"), &OpenXRBdBodyTrackingExtension::set_streaming_enabled);
	ClassDB::bind_method(D_METHOD("ensure_tracker"), &OpenXRBdBodyTrackingExtension::ensure_tracker);
	ClassDB::bind_method(D_METHOD("get_joint_count"), &OpenXRBdBodyTrackingExtension::get_joint_count);
	ClassDB::bind_method(D_METHOD("get_joint_names"), &OpenXRBdBodyTrackingExtension::get_joint_names);
	ClassDB::bind_method(D_METHOD("get_latest_joints"), &OpenXRBdBodyTrackingExtension::get_latest_joints);
	ClassDB::bind_method(D_METHOD("get_last_error"), &OpenXRBdBodyTrackingExtension::get_last_error);
	ClassDB::bind_method(D_METHOD("get_diagnostics"), &OpenXRBdBodyTrackingExtension::get_diagnostics);

	ADD_SIGNAL(MethodInfo("joints_updated", PropertyInfo(Variant::ARRAY, "joints"), PropertyInfo(Variant::BOOL, "all_tracked"), PropertyInfo(Variant::INT, "timestamp_ns")));
}

Dictionary OpenXRBdBodyTrackingExtension::_get_requested_extensions(uint64_t p_xr_version) {
	Dictionary result;
	for (const KeyValue<String, bool *> &ext : request_extensions) {
		result[ext.key] = (Variant) reinterpret_cast<uint64_t>(ext.value);
	}
	return result;
}

void OpenXRBdBodyTrackingExtension::_on_instance_created(uint64_t p_instance) {
	funcs_initialized = false;
	if (!ext_body_tracking) {
		return;
	}
	funcs_initialized = _initialize_functions();
	if (!funcs_initialized) {
		_set_error("Failed to resolve XR_BD_body_tracking functions.");
	}
}

void OpenXRBdBodyTrackingExtension::_on_instance_destroyed() {
	_destroy_tracker();
	ext_body_tracking = false;
	funcs_initialized = false;
	session_ready = false;
	tracking_active = false;
}

void OpenXRBdBodyTrackingExtension::_on_session_created(uint64_t p_session) {
}

void OpenXRBdBodyTrackingExtension::_on_session_destroyed() {
	session_ready = false;
	_destroy_tracker();
	tracking_active = false;
}

void OpenXRBdBodyTrackingExtension::_on_state_ready() {
	session_ready = true;
	// Tracker creation stays lazy: only create it on ensure_tracker() or when
	// streaming is explicitly enabled, so apps that never use body tracking do
	// not activate it. (Creating it at session ready could interfere with the
	// runtime's hand tracking input mode on PICO 4 Ultra.)
}

void OpenXRBdBodyTrackingExtension::_on_state_stopping() {
	session_ready = false;
	_destroy_tracker();
	tracking_active = false;
}

void OpenXRBdBodyTrackingExtension::_on_process() {
	if (!session_ready || !streaming_enabled || !tracker_created || tracker == XR_NULL_HANDLE) {
		return;
	}
	const uint64_t now = Time::get_singleton()->get_ticks_msec();
	if (last_locate_msec != 0 && now - last_locate_msec < 30) {
		return;
	}
	last_locate_msec = now;

	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return;
	}
	XrSpace play_space = (XrSpace)api->get_play_space();
	if (play_space == XR_NULL_HANDLE) {
		return;
	}
	int64_t time_raw = api->get_predicted_display_time();
	if (time_raw == 0) {
		time_raw = api->get_next_frame_time();
	}
	if (time_raw == 0) {
		return;
	}

	XrBodyJointsLocateInfoBD locate_info{};
	locate_info.type = XR_TYPE_BODY_JOINTS_LOCATE_INFO_BD;
	locate_info.next = nullptr;
	locate_info.baseSpace = play_space;
	locate_info.time = (XrTime)time_raw;

	XrBodyJointLocationBD joint_locations[XR_BODY_JOINT_COUNT_BD] = {};
	XrBodyJointLocationsBD locations{};
	locations.type = XR_TYPE_BODY_JOINT_LOCATIONS_BD;
	locations.next = nullptr;
	locations.allJointPosesTracked = XR_FALSE;
	locations.jointLocationCount = XR_BODY_JOINT_COUNT_BD;
	locations.jointLocations = joint_locations;

	XrResult res = xrLocateBodyJointsBD(tracker, &locate_info, &locations);
	if (XR_FAILED(res)) {
		tracking_active = false;
		_set_error("xrLocateBodyJointsBD failed", res);
		return;
	}

	int joint_count = XR_BODY_JOINT_COUNT_BD;
	if (locations.jointLocationCount > 0 && locations.jointLocationCount < (uint32_t)XR_BODY_JOINT_COUNT_BD) {
		joint_count = (int)locations.jointLocationCount;
	}
	Array joints;
	joints.resize(joint_count);
	int valid_count = 0;
	for (int i = 0; i < joint_count; ++i) {
		const XrBodyJointLocationBD &jl = joint_locations[i];
		const XrSpaceLocationFlags flags = jl.locationFlags;
		const bool pos_valid = (flags & XR_SPACE_LOCATION_POSITION_VALID_BIT) != 0;
		const bool orient_valid = (flags & XR_SPACE_LOCATION_ORIENTATION_VALID_BIT) != 0;
		const bool valid = pos_valid && orient_valid;
		if (valid) {
			valid_count += 1;
		}
		const Transform3D xf = pico_xr_util::xr_pose_to_transform3d(jl.pose);
		Dictionary j;
		j["index"] = i;
		j["name"] = String(kBdJointNames[i]);
		j["position"] = xf.origin;
		j["orientation"] = xf.basis.get_rotation_quaternion();
		j["transform"] = xf;
		j["valid"] = valid;
		j["position_valid"] = pos_valid;
		j["orientation_valid"] = orient_valid;
		j["flags"] = (int64_t)flags;
		joints[i] = j;
	}

	frames_updated += 1;
	joint_valid_count = valid_count;
	all_joint_poses_tracked = locations.allJointPosesTracked != XR_FALSE;
	tracking_active = valid_count > 0;
	last_timestamp_ns = (int64_t)time_raw;
	latest_joints = joints;
	emit_signal("joints_updated", joints, all_joint_poses_tracked, last_timestamp_ns);
}

bool OpenXRBdBodyTrackingExtension::is_body_tracking_supported() const {
	return ext_body_tracking && funcs_initialized;
}

bool OpenXRBdBodyTrackingExtension::is_tracker_created() const {
	return tracker_created;
}

bool OpenXRBdBodyTrackingExtension::is_streaming_enabled() const {
	return streaming_enabled;
}

void OpenXRBdBodyTrackingExtension::set_streaming_enabled(bool p_enabled) {
	streaming_enabled = p_enabled;
	last_locate_msec = 0;
	if (p_enabled && !tracker_created && funcs_initialized && session_ready) {
		_create_tracker_internal();
	}
}

bool OpenXRBdBodyTrackingExtension::ensure_tracker() {
	if (tracker_created) {
		return true;
	}
	return _create_tracker_internal();
}

int OpenXRBdBodyTrackingExtension::get_joint_count() const {
	return XR_BODY_JOINT_COUNT_BD;
}

PackedStringArray OpenXRBdBodyTrackingExtension::get_joint_names() const {
	PackedStringArray names;
	for (int i = 0; i < XR_BODY_JOINT_COUNT_BD; ++i) {
		names.append(String(kBdJointNames[i]));
	}
	return names;
}

Array OpenXRBdBodyTrackingExtension::get_latest_joints() const {
	return latest_joints.duplicate(true);
}

String OpenXRBdBodyTrackingExtension::get_last_error() const {
	return last_error;
}

Dictionary OpenXRBdBodyTrackingExtension::get_diagnostics() const {
	Dictionary d;
	d["ext_body_tracking"] = ext_body_tracking;
	d["funcs_initialized"] = funcs_initialized;
	d["session_ready"] = session_ready;
	d["tracker_created"] = tracker_created;
	d["streaming_enabled"] = streaming_enabled;
	d["tracking_active"] = tracking_active;
	d["all_joint_poses_tracked"] = all_joint_poses_tracked;
	d["joint_valid_count"] = joint_valid_count;
	d["joint_count"] = XR_BODY_JOINT_COUNT_BD;
	d["frames_updated"] = frames_updated;
	d["last_timestamp_ns"] = last_timestamp_ns;
	d["last_error"] = last_error;
	return d;
}

bool OpenXRBdBodyTrackingExtension::_initialize_functions() {
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateBodyTrackerBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroyBodyTrackerBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrLocateBodyJointsBD);
	return true;
}

bool OpenXRBdBodyTrackingExtension::_create_tracker_internal() {
	if (!funcs_initialized || !session_ready) {
		return false;
	}
	if (tracker_created && tracker != XR_NULL_HANDLE) {
		return true;
	}
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return false;
	}
	XrSession session = (XrSession)api->get_session();
	if (session == XR_NULL_HANDLE) {
		return false;
	}

	XrBodyTrackerCreateInfoBD create_info{};
	create_info.type = XR_TYPE_BODY_TRACKER_CREATE_INFO_BD;
	create_info.next = nullptr;
	create_info.jointSet = XR_BODY_JOINT_SET_FULL_BODY_JOINTS_BD;

	XrBodyTrackerBD body_tracker = XR_NULL_HANDLE;
	XrResult res = xrCreateBodyTrackerBD(session, &create_info, &body_tracker);
	if (XR_FAILED(res) || body_tracker == XR_NULL_HANDLE) {
		// Some runtime builds only expose the 16-joint set; try it as fallback.
		create_info.jointSet = XR_BODY_JOINT_SET_BODY_WITHOUT_ARM_BD;
		body_tracker = XR_NULL_HANDLE;
		res = xrCreateBodyTrackerBD(session, &create_info, &body_tracker);
	}
	if (XR_FAILED(res) || body_tracker == XR_NULL_HANDLE) {
		String msg = "xrCreateBodyTrackerBD failed";
		if (res == XR_ERROR_FEATURE_UNSUPPORTED) {
			msg = "Body tracking not supported by runtime (XR_ERROR_FEATURE_UNSUPPORTED)";
		}
		_set_error(msg, res);
		tracker = XR_NULL_HANDLE;
		tracker_created = false;
		return false;
	}
	tracker = body_tracker;
	tracker_created = true;
	last_error = "";
	last_locate_msec = 0;
	return true;
}

void OpenXRBdBodyTrackingExtension::_destroy_tracker() {
	if (tracker != XR_NULL_HANDLE && funcs_initialized && xrDestroyBodyTrackerBD_ptr != nullptr) {
		xrDestroyBodyTrackerBD(tracker);
	}
	tracker = XR_NULL_HANDLE;
	tracker_created = false;
	tracking_active = false;
}

void OpenXRBdBodyTrackingExtension::_set_error(const String &p_msg, XrResult p_result) {
	if (p_result != XR_SUCCESS && get_openxr_api().is_valid()) {
		last_error = p_msg + String(" (") + get_openxr_api()->get_error_string((int64_t)p_result) + String(")");
	} else {
		last_error = p_msg;
	}
	UtilityFunctions::printerr("[pico_openxr_body] ", last_error);
}
