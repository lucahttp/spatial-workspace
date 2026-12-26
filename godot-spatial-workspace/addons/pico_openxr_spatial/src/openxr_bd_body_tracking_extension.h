#pragma once

#include <openxr/openxr.h>

#include <godot_cpp/classes/open_xr_extension_wrapper.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include "xr_bd_util.h"

using namespace godot;

// XR_BD_body_tracking wrapper for PICO 4 Ultra + PICO Motion Trackers.
// Lazily creates an XrBodyTrackerBD when ensure_tracker() is called or
// streaming is enabled, locates the 24 body joints in play-space coordinates
// and emits joints_updated. Opt-in (30 Hz cap) so apps that don't use body
// tracking never activate it.
class OpenXRBdBodyTrackingExtension : public OpenXRExtensionWrapper {
	GDCLASS(OpenXRBdBodyTrackingExtension, OpenXRExtensionWrapper);

public:
	static OpenXRBdBodyTrackingExtension *get_singleton();

	OpenXRBdBodyTrackingExtension();
	virtual ~OpenXRBdBodyTrackingExtension() override;

	Dictionary _get_requested_extensions(uint64_t p_xr_version) override;
	void _on_instance_created(uint64_t p_instance) override;
	void _on_instance_destroyed() override;
	void _on_session_created(uint64_t p_session) override;
	void _on_session_destroyed() override;
	void _on_state_ready() override;
	void _on_state_stopping() override;
	void _on_process() override;

	bool is_body_tracking_supported() const;
	bool is_tracker_created() const;
	bool is_streaming_enabled() const;
	void set_streaming_enabled(bool p_enabled);
	bool ensure_tracker();

	int get_joint_count() const;
	PackedStringArray get_joint_names() const;
	Array get_latest_joints() const;
	String get_last_error() const;
	Dictionary get_diagnostics() const;

protected:
	static void _bind_methods();

private:
	static OpenXRBdBodyTrackingExtension *singleton;

	HashMap<String, bool *> request_extensions;
	bool ext_body_tracking = false;
	bool funcs_initialized = false;
	bool session_ready = false;
	bool tracker_created = false;
	bool streaming_enabled = false;
	bool tracking_active = false;
	bool all_joint_poses_tracked = false;
	int joint_valid_count = 0;
	int frames_updated = 0;
	uint64_t last_locate_msec = 0;
	int64_t last_timestamp_ns = 0;
	String last_error;
	XrBodyTrackerBD tracker = XR_NULL_HANDLE;
	Array latest_joints;

	EXT_PROTO_XRRESULT_FUNC3(xrCreateBodyTrackerBD, (XrSession), session, (const XrBodyTrackerCreateInfoBD *), createInfo, (XrBodyTrackerBD *), bodyTracker);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroyBodyTrackerBD, (XrBodyTrackerBD), bodyTracker);
	EXT_PROTO_XRRESULT_FUNC3(xrLocateBodyJointsBD, (XrBodyTrackerBD), bodyTracker, (const XrBodyJointsLocateInfoBD *), locateInfo, (XrBodyJointLocationsBD *), locations);

	bool _initialize_functions();
	bool _create_tracker_internal();
	void _destroy_tracker();
	void _set_error(const String &p_msg, XrResult p_result = XR_SUCCESS);
};
