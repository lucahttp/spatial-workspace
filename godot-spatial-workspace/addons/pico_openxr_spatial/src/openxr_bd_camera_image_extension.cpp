#include "openxr_bd_camera_image_extension.h"

#include <cmath>
#include <cstdlib>
#include <cstring>

#include <godot_cpp/classes/open_xrapi_extension.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;

OpenXRBdCameraImageExtension *OpenXRBdCameraImageExtension::singleton = nullptr;

OpenXRBdCameraImageExtension *OpenXRBdCameraImageExtension::get_singleton() {
	if (singleton == nullptr) {
		singleton = memnew(OpenXRBdCameraImageExtension());
	}
	return singleton;
}

OpenXRBdCameraImageExtension::OpenXRBdCameraImageExtension() :
		OpenXRExtensionWrapper() {
	ERR_FAIL_COND_MSG(singleton != nullptr, "An OpenXRBdCameraImageExtension singleton already exists.");
	singleton = this;

	request_extensions[XR_EXT_FUTURE_EXTENSION_NAME] = &ext_future;
	request_extensions[XR_BD_CAMERA_IMAGE_EXTENSION_NAME] = &ext_bd_camera;
	request_extensions[XR_PICO_CAMERA_IMAGE_EXTENSION_NAME] = &ext_pico_camera;
}

OpenXRBdCameraImageExtension::~OpenXRBdCameraImageExtension() {
	// Never call OpenXR APIs during teardown destruction.
	pending_futures.clear();
	slots[0] = CameraSlot();
	slots[1] = CameraSlot();
	active_slot = -1;
	funcs_bd_initialized = false;
	funcs_pico_initialized = false;
	session_ready = false;
	if (singleton == this) {
		singleton = nullptr;
	}
}

void OpenXRBdCameraImageExtension::_bind_methods() {
	ClassDB::bind_method(D_METHOD("is_camera_image_supported"), &OpenXRBdCameraImageExtension::is_camera_image_supported);
	ClassDB::bind_method(D_METHOD("is_session_ready"), &OpenXRBdCameraImageExtension::is_session_ready);
	ClassDB::bind_method(D_METHOD("is_capturing"), &OpenXRBdCameraImageExtension::is_capturing);
	ClassDB::bind_method(D_METHOD("is_stereo_capturing"), &OpenXRBdCameraImageExtension::is_stereo_capturing);

	ClassDB::bind_method(D_METHOD("enumerate_cameras"), &OpenXRBdCameraImageExtension::enumerate_cameras);
	ClassDB::bind_method(D_METHOD("start_camera", "position", "desired_width", "desired_height", "desired_fps"), &OpenXRBdCameraImageExtension::start_camera, DEFVAL(POSITION_LEFT), DEFVAL(640), DEFVAL(480), DEFVAL(30));
	ClassDB::bind_method(D_METHOD("stop_camera"), &OpenXRBdCameraImageExtension::stop_camera);

	ClassDB::bind_method(D_METHOD("set_auto_emit_frames", "enabled"), &OpenXRBdCameraImageExtension::set_auto_emit_frames);
	ClassDB::bind_method(D_METHOD("get_auto_emit_frames"), &OpenXRBdCameraImageExtension::get_auto_emit_frames);
	ClassDB::bind_method(D_METHOD("set_min_frame_interval_ms", "ms"), &OpenXRBdCameraImageExtension::set_min_frame_interval_ms);
	ClassDB::bind_method(D_METHOD("get_min_frame_interval_ms"), &OpenXRBdCameraImageExtension::get_min_frame_interval_ms);

	ClassDB::bind_method(D_METHOD("acquire_latest_frame", "position"), &OpenXRBdCameraImageExtension::acquire_latest_frame, DEFVAL(0));
	ClassDB::bind_method(D_METHOD("pixel_to_ray_local", "pixel", "focal_length", "principal_point"), &OpenXRBdCameraImageExtension::pixel_to_ray_local);

	ClassDB::bind_method(D_METHOD("get_last_error"), &OpenXRBdCameraImageExtension::get_last_error);
	ClassDB::bind_method(D_METHOD("get_diagnostics"), &OpenXRBdCameraImageExtension::get_diagnostics);

	BIND_ENUM_CONSTANT(POSITION_UNSPECIFIED);
	BIND_ENUM_CONSTANT(POSITION_LEFT);
	BIND_ENUM_CONSTANT(POSITION_RIGHT);
	BIND_ENUM_CONSTANT(FACING_WORLD);
	BIND_ENUM_CONSTANT(TYPE_PASSTHROUGH_COLOR);
	BIND_ENUM_CONSTANT(FORMAT_RGBA_8888);

	ADD_SIGNAL(MethodInfo("session_ready"));
	ADD_SIGNAL(MethodInfo("camera_started", PropertyInfo(Variant::BOOL, "success"), PropertyInfo(Variant::INT, "xr_result")));
	ADD_SIGNAL(MethodInfo("camera_started_at", PropertyInfo(Variant::INT, "position"), PropertyInfo(Variant::BOOL, "success"), PropertyInfo(Variant::INT, "xr_result")));
	ADD_SIGNAL(MethodInfo("frame_received", PropertyInfo(Variant::DICTIONARY, "frame_data")));
}

Dictionary OpenXRBdCameraImageExtension::_get_requested_extensions(uint64_t p_xr_version) {
	Dictionary result;
	for (const KeyValue<String, bool *> &ext : request_extensions) {
		result[ext.key] = (Variant) reinterpret_cast<uint64_t>(ext.value);
	}
	return result;
}

void OpenXRBdCameraImageExtension::_on_instance_created(uint64_t p_instance) {
	funcs_bd_initialized = false;
	funcs_pico_initialized = false;
	if (ext_bd_camera && ext_future) {
		funcs_bd_initialized = _initialize_bd_functions();
	}
	if (ext_pico_camera && ext_future) {
		funcs_pico_initialized = _initialize_pico_functions();
	}
	if (!is_camera_image_supported()) {
		if (ext_pico_camera && !funcs_pico_initialized) {
			_set_error("Failed to resolve XR_PICO_camera_image functions.");
		} else if (ext_bd_camera && !funcs_bd_initialized) {
			_set_error("Failed to resolve XR_BD_camera_image functions.");
		}
	}
}

void OpenXRBdCameraImageExtension::_on_instance_destroyed() {
	_cancel_all_pending_futures();
	_teardown_all_slots();
	ext_future = false;
	ext_bd_camera = false;
	ext_pico_camera = false;
	funcs_bd_initialized = false;
	funcs_pico_initialized = false;
	session_ready = false;
	active_slot = -1;
}

void OpenXRBdCameraImageExtension::_on_session_created(uint64_t p_session) {
}

void OpenXRBdCameraImageExtension::_on_session_destroyed() {
	session_ready = false;
	_cancel_all_pending_futures();
	_teardown_all_slots();
	active_slot = -1;
}

void OpenXRBdCameraImageExtension::_on_state_ready() {
	session_ready = true;
	emit_signal("session_ready");
}

void OpenXRBdCameraImageExtension::_on_state_stopping() {
	session_ready = false;
}

void OpenXRBdCameraImageExtension::_on_process() {
	if (pending_futures.size() > 0 && xrPollFutureEXT_ptr != nullptr) {
		Ref<OpenXRAPIExtension> api = get_openxr_api();
		if (api.is_valid() && api->is_initialized()) {
			XrInstance instance = (XrInstance)api->get_instance();
			if (instance != XR_NULL_HANDLE) {
				for (int64_t i = (int64_t)pending_futures.size() - 1; i >= 0; --i) {
					PendingFuture pf = pending_futures[i];

					XrFuturePollInfoEXT poll_info{};
					poll_info.type = XR_TYPE_FUTURE_POLL_INFO_EXT;
					poll_info.next = nullptr;
					poll_info.future = pf.future;

					XrFuturePollResultEXT poll_result{};
					poll_result.type = XR_TYPE_FUTURE_POLL_RESULT_EXT;
					poll_result.next = nullptr;

					XrResult res = xrPollFutureEXT(instance, &poll_info, &poll_result);
					if (XR_FAILED(res)) {
						_set_slot_error(pf.slot_index, "Camera xrPollFutureEXT failed", res);
						pending_futures.remove_at(i);
						continue;
					}
					if (poll_result.state == XR_FUTURE_STATE_READY_EXT) {
						pending_futures.remove_at(i);
						_complete_future(pf);
					}
				}
			}
		}
	}

	if (auto_emit_frames && session_ready) {
		uint64_t now = Time::get_singleton()->get_ticks_msec();
		for (int i = 0; i < 2; ++i) {
			CameraSlot &slot = slots[i];
			if (!slot.capturing || slot.session == 0) {
				continue;
			}
			if (now - slot.last_emit_msec >= (uint64_t)min_frame_interval_ms) {
				Dictionary frame = _acquire_frame_for_slot(i);
				if ((bool)frame.get("valid", false)) {
					slot.last_emit_msec = now;
					emit_signal("frame_received", frame);
				}
			}
		}
	}
}

bool OpenXRBdCameraImageExtension::_initialize_bd_functions() {
	GDEXTENSION_INIT_XR_FUNC_V(xrPollFutureEXT);
	GDEXTENSION_INIT_XR_FUNC_V(xrCancelFutureEXT);
	GDEXTENSION_INIT_XR_FUNC_V(xrEnumerateAvailableCamerasBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrEnumerateCameraPropertyTypesBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetCameraPropertiesBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrEnumerateCameraCapabilityTypesBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetCameraSupportedCapabilitiesBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateCameraDeviceAsyncBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateCameraDeviceCompleteBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroyCameraDeviceBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateCameraCaptureSessionAsyncBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateCameraCaptureSessionCompleteBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroyCameraCaptureSessionBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrBeginCameraCaptureBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrEndCameraCaptureBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrAcquireCameraImageBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetCameraImageDataBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrReleaseCameraImageBD);
	return true;
}

bool OpenXRBdCameraImageExtension::_initialize_pico_functions() {
	GDEXTENSION_INIT_XR_FUNC_V(xrPollFutureEXT);
	GDEXTENSION_INIT_XR_FUNC_V(xrCancelFutureEXT);
	GDEXTENSION_INIT_XR_FUNC_V(xrEnumerateAvailableCamerasPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetCameraPropertiesPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetCameraSupportedCapabilitiesPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateCameraDeviceAsyncPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateCameraDeviceCompletePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroyCameraDevicePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateCameraCaptureSessionAsyncPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateCameraCaptureSessionCompletePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroyCameraCaptureSessionPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetCameraIntrinsicsPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetCameraExtrinsicsPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrBeginCameraCapturePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrEndCameraCapturePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrAcquireCameraImagePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetCameraImageDataPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrReleaseCameraImagePICO);
	return true;
}

bool OpenXRBdCameraImageExtension::_use_pico() const {
	return ext_pico_camera && ext_future && funcs_pico_initialized;
}

bool OpenXRBdCameraImageExtension::_use_bd() const {
	return !_use_pico() && ext_bd_camera && ext_future && funcs_bd_initialized;
}

const char *OpenXRBdCameraImageExtension::_backend_name() const {
	if (_use_pico()) {
		return "pico";
	}
	if (_use_bd()) {
		return "bd";
	}
	return "none";
}

bool OpenXRBdCameraImageExtension::is_camera_image_supported() const {
	return _use_pico() || _use_bd();
}

bool OpenXRBdCameraImageExtension::is_session_ready() const {
	return session_ready;
}

bool OpenXRBdCameraImageExtension::is_capturing() const {
	return slots[0].capturing || slots[1].capturing;
}

bool OpenXRBdCameraImageExtension::is_stereo_capturing() const {
	return slots[0].capturing && slots[1].capturing;
}

int OpenXRBdCameraImageExtension::_slot_index_for_position(int p_position) const {
	return p_position == POSITION_RIGHT ? 1 : 0;
}

int OpenXRBdCameraImageExtension::_primary_slot_index() const {
	if (active_slot == 0 || active_slot == 1) {
		return active_slot;
	}
	for (int i = 0; i < 2; ++i) {
		if (slots[i].capturing || slots[i].start_pending) {
			return i;
		}
	}
	return 0;
}

Array OpenXRBdCameraImageExtension::enumerate_cameras() {
	Array result;
	if (!is_camera_image_supported()) {
		return result;
	}
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return result;
	}
	XrInstance instance = (XrInstance)api->get_instance();
	if (instance == XR_NULL_HANDLE) {
		return result;
	}
	if (_use_pico()) {
		return _enumerate_cameras_pico(instance);
	}
	return _enumerate_cameras_bd(instance);
}

Array OpenXRBdCameraImageExtension::_enumerate_cameras_bd(XrInstance p_instance) {
	Array result;
	XrAvailableCamerasEnumerateInfoBD enum_info{};
	enum_info.type = XR_TYPE_AVAILABLE_CAMERAS_ENUMERATE_INFO_BD;
	enum_info.next = nullptr;
	enum_info.properties = nullptr;
	enum_info.capabilities = nullptr;

	uint32_t cam_count = 0;
	XrResult res = xrEnumerateAvailableCamerasBD(p_instance, &enum_info, 0, &cam_count, nullptr);
	if (XR_FAILED(res) || cam_count == 0) {
		if (XR_FAILED(res)) {
			_set_error("xrEnumerateAvailableCamerasBD count failed", res);
		}
		return result;
	}

	LocalVector<XrAvailableCameraBD> cams;
	cams.resize(cam_count);
	for (uint32_t i = 0; i < cam_count; ++i) {
		cams[i] = {};
		cams[i].type = XR_TYPE_AVAILABLE_CAMERA_BD;
		cams[i].next = nullptr;
	}

	res = xrEnumerateAvailableCamerasBD(p_instance, &enum_info, cam_count, &cam_count, cams.ptr());
	if (XR_FAILED(res)) {
		_set_error("xrEnumerateAvailableCamerasBD data failed", res);
		return result;
	}

	for (uint32_t i = 0; i < cam_count; ++i) {
		result.push_back(_inspect_single_camera_bd(p_instance, cams[i].cameraId));
	}
	return result;
}

Array OpenXRBdCameraImageExtension::_enumerate_cameras_pico(XrInstance p_instance) {
	Array result;
	XrAvailableCamerasEnumerateInfoPICO enum_info{};
	enum_info.type = XR_TYPE_AVAILABLE_CAMERAS_ENUMERATE_INFO_PICO;
	enum_info.next = nullptr;
	enum_info.properties = nullptr;
	enum_info.capabilities = nullptr;

	uint32_t cam_count = 0;
	XrResult res = xrEnumerateAvailableCamerasPICO(p_instance, &enum_info, 0, &cam_count, nullptr);
	if (XR_FAILED(res) || cam_count == 0) {
		if (XR_FAILED(res)) {
			_set_error("xrEnumerateAvailableCamerasPICO count failed", res);
		}
		return result;
	}

	LocalVector<XrCameraIdPICO> cams;
	cams.resize(cam_count);
	res = xrEnumerateAvailableCamerasPICO(p_instance, &enum_info, cam_count, &cam_count, cams.ptr());
	if (XR_FAILED(res)) {
		_set_error("xrEnumerateAvailableCamerasPICO data failed", res);
		return result;
	}
	for (uint32_t i = 0; i < cam_count; ++i) {
		result.push_back(_inspect_single_camera_pico(p_instance, cams[i]));
	}
	return result;
}

Dictionary OpenXRBdCameraImageExtension::_inspect_single_camera_bd(XrInstance p_instance, XrCameraIdBD p_cam_id) {
	Dictionary info;
	info["camera_id"] = (uint64_t)p_cam_id;
	info["facing"] = 0;
	info["position"] = 0;
	info["camera_type"] = 0;
	info["resolutions_fps"] = Array();

	XrCameraPropertyFacingBD prop_facing{};
	prop_facing.type = XR_TYPE_CAMERA_PROPERTY_FACING_BD;
	XrCameraPropertyPositionBD prop_pos{};
	prop_pos.type = XR_TYPE_CAMERA_PROPERTY_POSITION_BD;
	XrCameraPropertyCameraTypeBD prop_type{};
	prop_type.type = XR_TYPE_CAMERA_PROPERTY_CAMERA_TYPE_BD;

	XrCameraPropertyBaseHeaderBD *prop_ptrs[3] = {
		reinterpret_cast<XrCameraPropertyBaseHeaderBD *>(&prop_facing),
		reinterpret_cast<XrCameraPropertyBaseHeaderBD *>(&prop_pos),
		reinterpret_cast<XrCameraPropertyBaseHeaderBD *>(&prop_type),
	};

	XrCameraPropertiesGetInfoBD prop_get{};
	prop_get.type = XR_TYPE_CAMERA_PROPERTIES_GET_INFO_BD;
	prop_get.next = nullptr;
	prop_get.cameraId = p_cam_id;

	XrCameraPropertiesBD props{};
	props.type = XR_TYPE_CAMERA_PROPERTIES_BD;
	props.next = nullptr;
	props.propertyCount = 3;
	props.properties = prop_ptrs;

	if (XR_SUCCEEDED(xrGetCameraPropertiesBD(p_instance, &prop_get, &props))) {
		info["facing"] = (int)prop_facing.facing;
		info["position"] = (int)prop_pos.position;
		info["camera_type"] = (int)prop_type.cameraType;
	}

	XrCameraSupportedCapabilityImageResolutionAndFrameRateBD supported_res{};
	supported_res.type = XR_TYPE_CAMERA_SUPPORTED_CAPABILITY_IMAGE_RESOLUTION_AND_FRAME_RATE_BD;
	supported_res.next = nullptr;
	supported_res.resolutionAndFrameRateCapacityInput = 0;
	supported_res.resolutionAndFrameRateCountOutput = 0;
	supported_res.resolutionAndFrameRates = nullptr;

	XrCameraSupportedCapabilityBaseHeaderBD *cap_ptrs[1] = {
		reinterpret_cast<XrCameraSupportedCapabilityBaseHeaderBD *>(&supported_res),
	};

	XrCameraSupportedCapabilitiesGetInfoBD cap_get{};
	cap_get.type = XR_TYPE_CAMERA_SUPPORTED_CAPABILITIES_GET_INFO_BD;
	cap_get.next = nullptr;
	cap_get.id = p_cam_id;

	XrCameraSupportedCapabilitiesBD caps{};
	caps.type = XR_TYPE_CAMERA_SUPPORTED_CAPABILITIES_BD;
	caps.next = nullptr;
	caps.capabilityCount = 1;
	caps.capabilities = cap_ptrs;

	if (XR_SUCCEEDED(xrGetCameraSupportedCapabilitiesBD(p_instance, &cap_get, &caps)) && supported_res.resolutionAndFrameRateCountOutput > 0) {
		LocalVector<XrCameraImageResolutionAndFrameRateBD> items;
		items.resize(supported_res.resolutionAndFrameRateCountOutput);
		supported_res.resolutionAndFrameRateCapacityInput = supported_res.resolutionAndFrameRateCountOutput;
		supported_res.resolutionAndFrameRates = items.ptr();

		if (XR_SUCCEEDED(xrGetCameraSupportedCapabilitiesBD(p_instance, &cap_get, &caps))) {
			Array res_list;
			for (uint32_t i = 0; i < supported_res.resolutionAndFrameRateCountOutput; ++i) {
				Dictionary r;
				r["width"] = (int)items[i].resolution.width;
				r["height"] = (int)items[i].resolution.height;
				r["fps"] = (int)items[i].frameRate;
				res_list.push_back(r);
			}
			info["resolutions_fps"] = res_list;
		}
	}

	return info;
}

Dictionary OpenXRBdCameraImageExtension::_inspect_single_camera_pico(XrInstance p_instance, XrCameraIdPICO p_cam_id) {
	Dictionary info;
	info["camera_id"] = (uint64_t)p_cam_id;
	info["facing"] = 0;
	info["position"] = 0;
	info["camera_type"] = 0;
	info["resolutions_fps"] = Array();

	XrCameraPropertyFacingPICO prop_facing{};
	prop_facing.type = XR_TYPE_CAMERA_PROPERTY_FACING_PICO;
	prop_facing.next = nullptr;
	XrCameraPropertyPositionPICO prop_pos{};
	prop_pos.type = XR_TYPE_CAMERA_PROPERTY_POSITION_PICO;
	prop_pos.next = nullptr;
	XrCameraPropertyCameraTypePICO prop_type{};
	prop_type.type = XR_TYPE_CAMERA_PROPERTY_CAMERA_TYPE_PICO;
	prop_type.next = nullptr;

	XrCameraPropertyBaseHeaderPICO *prop_ptrs[3] = {
		reinterpret_cast<XrCameraPropertyBaseHeaderPICO *>(&prop_facing),
		reinterpret_cast<XrCameraPropertyBaseHeaderPICO *>(&prop_pos),
		reinterpret_cast<XrCameraPropertyBaseHeaderPICO *>(&prop_type),
	};

	XrCameraPropertiesGetInfoPICO prop_get{};
	prop_get.type = XR_TYPE_CAMERA_PROPERTIES_GET_INFO_PICO;
	prop_get.next = nullptr;
	prop_get.cameraId = p_cam_id;

	XrCameraPropertiesPICO props{};
	props.type = XR_TYPE_CAMERA_PROPERTIES_PICO;
	props.next = nullptr;
	props.propertyCount = 3;
	props.properties = prop_ptrs;

	if (XR_SUCCEEDED(xrGetCameraPropertiesPICO(p_instance, &prop_get, &props))) {
		info["facing"] = (int)prop_facing.facing;
		info["position"] = (int)prop_pos.position;
		info["camera_type"] = (int)prop_type.cameraType;
	}

	XrCameraSupportedCapabilityImageResolutionPICO sup_res{};
	sup_res.type = XR_TYPE_CAMERA_SUPPORTED_CAPABILITY_IMAGE_RESOLUTION_PICO;
	sup_res.next = nullptr;
	sup_res.resolutionCapacityInput = 0;
	sup_res.resolutionCountOutput = 0;
	sup_res.resolutions = nullptr;

	XrCameraSupportedCapabilityImageFpsPICO sup_fps{};
	sup_fps.type = XR_TYPE_CAMERA_SUPPORTED_CAPABILITY_IMAGE_FPS_PICO;
	sup_fps.next = nullptr;
	sup_fps.fpsCapacityInput = 0;
	sup_fps.fpsCountOutput = 0;
	sup_fps.fps = nullptr;

	XrCameraSupportedCapabilityBaseHeaderPICO *cap_ptrs[2] = {
		reinterpret_cast<XrCameraSupportedCapabilityBaseHeaderPICO *>(&sup_res),
		reinterpret_cast<XrCameraSupportedCapabilityBaseHeaderPICO *>(&sup_fps),
	};

	XrCameraSupportedCapabilitiesGetInfoPICO cap_get{};
	cap_get.type = XR_TYPE_CAMERA_SUPPORTED_CAPABILITIES_GET_INFO_PICO;
	cap_get.next = nullptr;
	cap_get.id = p_cam_id;

	XrCameraSupportedCapabilitiesPICO caps{};
	caps.type = XR_TYPE_CAMERA_SUPPORTED_CAPABILITIES_PICO;
	caps.next = nullptr;
	caps.capabilityCount = 2;
	caps.capabilities = cap_ptrs;

	if (XR_SUCCEEDED(xrGetCameraSupportedCapabilitiesPICO(p_instance, &cap_get, &caps))) {
		if (sup_res.resolutionCountOutput > 0 && sup_fps.fpsCountOutput > 0) {
			LocalVector<XrExtent2Di> resolutions;
			resolutions.resize(sup_res.resolutionCountOutput);
			LocalVector<XrCameraImageFpsPICO> fpss;
			fpss.resize(sup_fps.fpsCountOutput);
			sup_res.resolutionCapacityInput = sup_res.resolutionCountOutput;
			sup_res.resolutions = resolutions.ptr();
			sup_fps.fpsCapacityInput = sup_fps.fpsCountOutput;
			sup_fps.fps = fpss.ptr();

			if (XR_SUCCEEDED(xrGetCameraSupportedCapabilitiesPICO(p_instance, &cap_get, &caps))) {
				Array res_list;
				const uint32_t res_count = sup_res.resolutionCountOutput;
				const uint32_t fps_count = sup_fps.fpsCountOutput;
				for (uint32_t ri = 0; ri < res_count && ri < 16; ++ri) {
					for (uint32_t fi = 0; fi < fps_count && fi < 4; ++fi) {
						Dictionary r;
						r["width"] = (int)resolutions[ri].width;
						r["height"] = (int)resolutions[ri].height;
						int fps_value = 30;
						if (fpss[fi] == XR_CAMERA_IMAGE_FPS_60_PICO) {
							fps_value = 60;
						}
						r["fps"] = fps_value;
						res_list.push_back(r);
					}
				}
				info["resolutions_fps"] = res_list;
			}
		}
	}

	return info;
}

bool OpenXRBdCameraImageExtension::start_camera(int p_position, int p_desired_width, int p_desired_height, int p_desired_fps) {
	if (!is_camera_image_supported() || !session_ready) {
		_set_error("Camera image extension not supported or session not ready.");
		return false;
	}

	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return false;
	}
	XrInstance instance = (XrInstance)api->get_instance();
	if (instance == XR_NULL_HANDLE) {
		return false;
	}

	const int slot_index = _slot_index_for_position(p_position);
	_teardown_slot(slot_index);
	CameraSlot &slot = slots[slot_index];

	Array cams = enumerate_cameras();
	if (cams.is_empty()) {
		_set_slot_error(slot_index, "No physical OpenXR cameras available on this device/OS version.");
		emit_signal("camera_started", false, (int)XR_ERROR_FEATURE_UNSUPPORTED);
		emit_signal("camera_started_at", p_position, false, (int)XR_ERROR_FEATURE_UNSUPPORTED);
		return false;
	}

	Dictionary chosen;
	bool found = false;
	for (int i = 0; i < cams.size(); ++i) {
		if (cams[i].get_type() != Variant::DICTIONARY) {
			continue;
		}
		Dictionary c = cams[i];
		if (p_position == POSITION_UNSPECIFIED) {
			chosen = c;
			found = true;
			break;
		}
		if ((int)c.get("position", 0) == p_position) {
			chosen = c;
			found = true;
			break;
		}
	}
	if (!found) {
		String msg = "No camera found for position " + String::num_int64(p_position) + " (available:";
		for (int i = 0; i < cams.size(); ++i) {
			if (cams[i].get_type() == Variant::DICTIONARY) {
				msg += " " + String::num_int64((int)((Dictionary)cams[i]).get("position", 0));
			}
		}
		msg += ").";
		_set_slot_error(slot_index, msg);
		emit_signal("camera_started", false, (int)XR_ERROR_FEATURE_UNSUPPORTED);
		emit_signal("camera_started_at", p_position, false, (int)XR_ERROR_FEATURE_UNSUPPORTED);
		return false;
	}

	slot.camera_id = (uint64_t)chosen.get("camera_id", 0);
	slot.requested_width = (uint32_t)MAX(16, p_desired_width);
	slot.requested_height = (uint32_t)MAX(16, p_desired_height);
	slot.requested_fps = (uint32_t)MAX(1, p_desired_fps);
	slot.requested_position = p_position;
	slot.target_width = slot.requested_width;
	slot.target_height = slot.requested_height;
	slot.target_fps = slot.requested_fps;
	slot.last_error = "";
	slot.frames_acquired = 0;
	slot.last_capture_time = 0;
	slot.last_emit_msec = 0;
	slot.has_intrinsics = false;
	slot.has_extrinsics = false;

	// Snap to closest supported resolution/fps reported by the camera.
	Array res_list = chosen.get("resolutions_fps", Array());
	if (!res_list.is_empty()) {
		int best_score = 1 << 30;
		for (int i = 0; i < res_list.size(); ++i) {
			if (res_list[i].get_type() != Variant::DICTIONARY) {
				continue;
			}
			Dictionary r = res_list[i];
			int w = (int)r.get("width", 0);
			int h = (int)r.get("height", 0);
			int f = (int)r.get("fps", 0);
			if (w <= 0 || h <= 0 || f <= 0) {
				continue;
			}
			int score = std::abs(w - p_desired_width) + std::abs(h - p_desired_height) + std::abs(f - p_desired_fps) * 8;
			if (score < best_score) {
				best_score = score;
				slot.target_width = (uint32_t)w;
				slot.target_height = (uint32_t)h;
				slot.target_fps = (uint32_t)f;
			}
		}
	}

	slot.start_pending = true;
	active_slot = slot_index;
	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	XrResult res = XR_SUCCESS;
	if (_use_pico()) {
		XrCameraDeviceCreateInfoPICO dev_info{};
		dev_info.type = XR_TYPE_CAMERA_DEVICE_CREATE_INFO_PICO;
		dev_info.next = nullptr;
		dev_info.cameraId = (XrCameraIdPICO)slot.camera_id;
		res = xrCreateCameraDeviceAsyncPICO(instance, &dev_info, &future);
		if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
			String msg = "xrCreateCameraDeviceAsyncPICO failed";
			if (res == XR_ERROR_PERMISSION_INSUFFICIENT) {
				msg = "Missing android.permission.CAMERA permission";
			}
			slot.start_pending = false;
			_set_slot_error(slot_index, msg, res);
			emit_signal("camera_started", false, (int)res);
			emit_signal("camera_started_at", p_position, false, (int)res);
			return false;
		}
		pending_futures.push_back({ future, PENDING_CREATE_DEVICE, BACKEND_PICO, slot_index });
	} else if (_use_bd()) {
		XrCameraDeviceCreateInfoBD dev_info{};
		dev_info.type = XR_TYPE_CAMERA_DEVICE_CREATE_INFO_BD;
		dev_info.next = nullptr;
		dev_info.cameraId = (XrCameraIdBD)slot.camera_id;
		res = xrCreateCameraDeviceAsyncBD(instance, &dev_info, &future);
		if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
			String msg = "xrCreateCameraDeviceAsyncBD failed";
			if (res == XR_ERROR_PERMISSION_INSUFFICIENT) {
				msg = "Missing android.permission.CAMERA permission";
			}
			slot.start_pending = false;
			_set_slot_error(slot_index, msg, res);
			emit_signal("camera_started", false, (int)res);
			emit_signal("camera_started_at", p_position, false, (int)res);
			return false;
		}
		pending_futures.push_back({ future, PENDING_CREATE_DEVICE, BACKEND_BD, slot_index });
	} else {
		slot.start_pending = false;
		_set_slot_error(slot_index, "No usable camera image backend.");
		return false;
	}
	return true;
}

void OpenXRBdCameraImageExtension::stop_camera() {
	_cancel_all_pending_futures();
	_teardown_all_slots();
	active_slot = -1;
}

void OpenXRBdCameraImageExtension::set_auto_emit_frames(bool p_enabled) {
	auto_emit_frames = p_enabled;
}

bool OpenXRBdCameraImageExtension::get_auto_emit_frames() const {
	return auto_emit_frames;
}

void OpenXRBdCameraImageExtension::set_min_frame_interval_ms(int p_ms) {
	min_frame_interval_ms = MAX(16, p_ms);
}

int OpenXRBdCameraImageExtension::get_min_frame_interval_ms() const {
	return min_frame_interval_ms;
}

Dictionary OpenXRBdCameraImageExtension::acquire_latest_frame(int p_position) {
	int slot_index = 0;
	if (p_position == POSITION_LEFT) {
		slot_index = 0;
	} else if (p_position == POSITION_RIGHT) {
		slot_index = 1;
	} else {
		slot_index = _primary_slot_index();
	}
	return _acquire_frame_for_slot(slot_index);
}

Dictionary OpenXRBdCameraImageExtension::_make_frame_dict(int p_width, int p_height, uint32_t p_stride, uint32_t p_bytes_per_pixel, uint32_t p_pixel_stride, uint32_t p_buffer_size, const uint8_t *p_buffer, XrTime p_capture_time, bool p_has_intrinsics, const XrVector2f &p_focal, const XrVector2f &p_principal, const XrVector2f &p_fov, bool p_has_extrinsics, const XrPosef &p_pose, int p_position, int p_slot_index) {
	Dictionary out;
	out["valid"] = false;
	if (p_buffer == nullptr || p_width <= 0 || p_height <= 0 || p_bytes_per_pixel != 4) {
		return out;
	}
	const uint32_t w = (uint32_t)p_width;
	const uint32_t h = (uint32_t)p_height;
	const uint32_t px_stride = p_pixel_stride > 0 ? p_pixel_stride : 4;
	const uint32_t row_bytes = w * 4;
	const uint32_t stride = p_stride > 0 ? p_stride : (w * px_stride);
	const size_t needed = (size_t)(h - 1) * stride + (size_t)w * px_stride;
	if (p_buffer_size < needed) {
		return out;
	}

	PackedByteArray pixels;
	pixels.resize(row_bytes * h);
	uint8_t *dst = pixels.ptrw();
	for (uint32_t y = 0; y < h; ++y) {
		const uint8_t *src_row = p_buffer + (size_t)y * stride;
		if (px_stride == 4) {
			std::memcpy(dst + (size_t)y * row_bytes, src_row, row_bytes);
		} else {
			uint8_t *dst_row = dst + (size_t)y * row_bytes;
			for (uint32_t x = 0; x < w; ++x) {
				std::memcpy(dst_row + x * 4, src_row + (size_t)x * px_stride, 4);
			}
		}
	}

	Ref<Image> img = Image::create_from_data((int)w, (int)h, false, Image::FORMAT_RGBA8, pixels);
	out["valid"] = img.is_valid();
	if (!img.is_valid()) {
		return out;
	}
	out["image"] = img;
	out["width"] = (int)w;
	out["height"] = (int)h;
	out["capture_time"] = (int64_t)p_capture_time;
	out["position"] = p_position;
	out["slot"] = p_slot_index;
	if (p_has_intrinsics) {
		out["focal_length"] = Vector2(p_focal.x, p_focal.y);
		out["principal_point"] = Vector2(p_principal.x, p_principal.y);
		out["fov"] = Vector2(p_fov.x, p_fov.y);
	}
	if (p_has_extrinsics) {
		out["extrinsics"] = pico_xr_util::xr_pose_to_transform3d(p_pose);
	}
	return out;
}

Dictionary OpenXRBdCameraImageExtension::_acquire_frame_for_slot(int p_slot_index) {
	Dictionary out;
	out["valid"] = false;
	if (p_slot_index < 0 || p_slot_index > 1) {
		return out;
	}
	CameraSlot &slot = slots[p_slot_index];
	if (!slot.capturing || slot.session == 0) {
		return out;
	}

	if (_use_pico()) {
		XrCameraImageAcquireInfoPICO acq_info{};
		acq_info.type = XR_TYPE_CAMERA_IMAGE_ACQUIRE_INFO_PICO;
		acq_info.next = nullptr;
		acq_info.lastCaptureTime = slot.last_capture_time;

		XrCameraImagePICO image{};
		image.type = XR_TYPE_CAMERA_IMAGE_PICO;
		image.next = nullptr;
		image.captureTime = 0;
		image.imageId = 0;

		XrResult res = xrAcquireCameraImagePICO((XrCameraCaptureSessionPICO)slot.session, &acq_info, &image);
		if (res != XR_SUCCESS || image.imageId == 0) {
			if (XR_FAILED(res)) {
				_set_slot_error(p_slot_index, "xrAcquireCameraImagePICO failed", res);
			}
			return out;
		}

		XrCameraImageDataRawBufferPICO raw_buf{};
		raw_buf.type = XR_TYPE_CAMERA_IMAGE_DATA_RAW_BUFFER_PICO;
		raw_buf.next = nullptr;
		res = xrGetCameraImageDataPICO((XrCameraCaptureSessionPICO)slot.session, image.imageId, reinterpret_cast<XrCameraImageDataBaseHeaderPICO *>(&raw_buf));
		Dictionary frame;
		if (XR_SUCCEEDED(res)) {
			frame = _make_frame_dict((int)raw_buf.width, (int)raw_buf.height, raw_buf.stride, raw_buf.bytesPerPixel, raw_buf.pixelStride, raw_buf.bufferSize, raw_buf.buffer, image.captureTime, slot.has_intrinsics, slot.focal_length, slot.principal_point, slot.fov, slot.has_extrinsics, slot.extrinsics_pose, slot.requested_position, p_slot_index);
		} else {
			_set_slot_error(p_slot_index, "xrGetCameraImageDataPICO failed", res);
		}
		xrReleaseCameraImagePICO((XrCameraCaptureSessionPICO)slot.session, image.imageId);
		if ((bool)frame.get("valid", false)) {
			slot.frames_acquired += 1;
			slot.last_capture_time = image.captureTime;
		}
		return frame;
	}

	XrCameraImageAcquireInfoBD acq_info{};
	acq_info.type = XR_TYPE_CAMERA_IMAGE_ACQUIRE_INFO_BD;
	acq_info.next = nullptr;
	acq_info.lastCaptureTime = slot.last_capture_time;

	XrCameraImageBD image{};
	image.type = XR_TYPE_CAMERA_IMAGE_BD;
	image.next = nullptr;
	image.available = XR_FALSE;

	XrResult res = xrAcquireCameraImageBD((XrCameraCaptureSessionBD)slot.session, &acq_info, &image);
	if (XR_FAILED(res) || image.available == XR_FALSE) {
		return out;
	}

	XrCameraExtrinsicsBD extrinsics{};
	extrinsics.type = XR_TYPE_CAMERA_EXTRINSICS_BD;
	extrinsics.next = nullptr;

	XrCameraIntrinsicsBD intrinsics{};
	intrinsics.type = XR_TYPE_CAMERA_INTRINSICS_BD;
	intrinsics.next = &extrinsics;

	XrCameraImageDataRawBufferBD raw_buf{};
	raw_buf.type = XR_TYPE_CAMERA_IMAGE_DATA_RAW_BUFFER_BD;
	raw_buf.next = &intrinsics;

	res = xrGetCameraImageDataBD((XrCameraCaptureSessionBD)slot.session, image.imageId, reinterpret_cast<XrCameraImageDataBaseHeaderBD *>(&raw_buf));
	Dictionary frame;
	if (XR_SUCCEEDED(res)) {
		frame = _make_frame_dict((int)raw_buf.width, (int)raw_buf.height, raw_buf.stride, raw_buf.bytesPerPixel, raw_buf.pixelStride, raw_buf.bufferSize, raw_buf.buffer, image.captureTime, true, intrinsics.focalLength, intrinsics.principalPoint, intrinsics.fov, true, extrinsics.pose, slot.requested_position, p_slot_index);
	} else {
		_set_slot_error(p_slot_index, "xrGetCameraImageDataBD failed", res);
	}
	xrReleaseCameraImageBD((XrCameraCaptureSessionBD)slot.session, image.imageId);
	if ((bool)frame.get("valid", false)) {
		slot.frames_acquired += 1;
		slot.last_capture_time = image.captureTime;
	}
	return frame;
}

Vector3 OpenXRBdCameraImageExtension::pixel_to_ray_local(const Vector2 &p_pixel, const Vector2 &p_focal_length, const Vector2 &p_principal_point) const {
	float fx = MAX(1e-4f, p_focal_length.x);
	float fy = MAX(1e-4f, p_focal_length.y);
	// Pinhole image origin is top-left (y down); OpenXR/Godot camera space is +X right, +Y up, -Z forward.
	float nx = (p_pixel.x - p_principal_point.x) / fx;
	float ny = -(p_pixel.y - p_principal_point.y) / fy;
	return Vector3(nx, ny, -1.0f).normalized();
}

String OpenXRBdCameraImageExtension::get_last_error() const {
	return last_error;
}

Dictionary OpenXRBdCameraImageExtension::_slot_diagnostics(int p_slot_index) const {
	Dictionary d;
	const CameraSlot &slot = slots[p_slot_index];
	d["camera_id"] = slot.camera_id;
	d["device_active"] = slot.device != 0;
	d["session_active"] = slot.session != 0;
	d["capturing"] = slot.capturing;
	d["start_pending"] = slot.start_pending;
	d["requested_position"] = slot.requested_position;
	d["requested_width"] = (int)slot.requested_width;
	d["requested_height"] = (int)slot.requested_height;
	d["requested_fps"] = (int)slot.requested_fps;
	d["target_width"] = (int)slot.target_width;
	d["target_height"] = (int)slot.target_height;
	d["target_fps"] = (int)slot.target_fps;
	d["frames_acquired"] = slot.frames_acquired;
	d["last_error"] = slot.last_error;
	return d;
}

Dictionary OpenXRBdCameraImageExtension::get_diagnostics() const {
	Dictionary d;
	const int primary = _primary_slot_index();
	const CameraSlot &slot = slots[primary];
	d["ext_future"] = ext_future;
	d["ext_camera_image"] = ext_pico_camera || ext_bd_camera;
	d["ext_pico_camera_image"] = ext_pico_camera;
	d["ext_bd_camera_image"] = ext_bd_camera;
	d["funcs_initialized"] = funcs_pico_initialized || funcs_bd_initialized;
	d["funcs_pico_initialized"] = funcs_pico_initialized;
	d["funcs_bd_initialized"] = funcs_bd_initialized;
	d["backend"] = String(_backend_name());
	d["session_ready"] = session_ready;
	d["capturing"] = is_capturing();
	d["stereo_capturing"] = is_stereo_capturing();
	d["active_slot"] = active_slot;
	d["active_camera_id"] = slot.camera_id;
	d["target_width"] = (int)slot.target_width;
	d["target_height"] = (int)slot.target_height;
	d["target_fps"] = (int)slot.target_fps;
	d["frames_acquired"] = slot.frames_acquired;
	d["last_error"] = last_error;
	d["left"] = _slot_diagnostics(0);
	d["right"] = _slot_diagnostics(1);
	return d;
}

void OpenXRBdCameraImageExtension::_complete_future(const PendingFuture &p_pf) {
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return;
	}
	XrInstance instance = (XrInstance)api->get_instance();
	XrSession session = (XrSession)api->get_session();
	if (p_pf.backend == BACKEND_PICO) {
		_complete_future_pico(p_pf, instance, session);
	} else {
		_complete_future_bd(p_pf, instance, session);
	}
}

void OpenXRBdCameraImageExtension::_complete_future_bd(const PendingFuture &p_pf, XrInstance p_instance, XrSession p_session) {
	const int slot_index = p_pf.slot_index;
	CameraSlot &slot = slots[slot_index];

	if (p_pf.kind == PENDING_CREATE_DEVICE) {
		XrCreateCameraDeviceCompletionBD comp{};
		comp.type = XR_TYPE_CREATE_CAMERA_DEVICE_COMPLETION_BD;
		comp.next = nullptr;

		XrResult res = xrCreateCameraDeviceCompleteBD(p_instance, p_pf.future, &comp);
		XrResult code = XR_FAILED(res) ? res : comp.futureResult;
		if (XR_FAILED(code) || comp.device == XR_NULL_HANDLE) {
			String msg = "xrCreateCameraDeviceCompleteBD failed";
			if (code == XR_ERROR_PERMISSION_INSUFFICIENT) {
				msg = "Missing android.permission.CAMERA permission";
			}
			slot.start_pending = false;
			slot.device = 0;
			_set_slot_error(slot_index, msg, code);
			_emit_camera_started(slot_index, false, (int)code);
			return;
		}
		slot.device = (uint64_t)comp.device;

		XrCameraCapabilityImageResolutionAndFrameRateBD res_cfg{};
		res_cfg.type = XR_TYPE_CAMERA_CAPABILITY_IMAGE_RESOLUTION_AND_FRAME_RATE_BD;
		res_cfg.next = nullptr;
		res_cfg.resolution = { (int32_t)slot.target_width, (int32_t)slot.target_height };
		res_cfg.frameRate = slot.target_fps;

		XrCameraCapabilityDataTransferTypeBD transfer_cfg{};
		transfer_cfg.type = XR_TYPE_CAMERA_CAPABILITY_DATA_TRANSFER_TYPE_BD;
		transfer_cfg.next = nullptr;
		transfer_cfg.transferType = XR_CAMERA_DATA_TRANSFER_TYPE_RAW_BUFFER_BD;

		XrCameraCapabilityImageFormatBD format_cfg{};
		format_cfg.type = XR_TYPE_CAMERA_CAPABILITY_IMAGE_FORMAT_BD;
		format_cfg.next = nullptr;
		format_cfg.format = XR_CAMERA_IMAGE_FORMAT_RGBA_8888_BD;

		XrCameraCapabilityCameraModelBD model_cfg{};
		model_cfg.type = XR_TYPE_CAMERA_CAPABILITY_CAMERA_MODEL_BD;
		model_cfg.next = nullptr;
		model_cfg.model = XR_CAMERA_MODEL_PINHOLE_BD;

		const XrCameraCapabilityBaseHeaderBD *configs[4] = {
			reinterpret_cast<const XrCameraCapabilityBaseHeaderBD *>(&res_cfg),
			reinterpret_cast<const XrCameraCapabilityBaseHeaderBD *>(&transfer_cfg),
			reinterpret_cast<const XrCameraCapabilityBaseHeaderBD *>(&format_cfg),
			reinterpret_cast<const XrCameraCapabilityBaseHeaderBD *>(&model_cfg),
		};

		XrCameraCaptureSessionCreateInfoBD sess_info{};
		sess_info.type = XR_TYPE_CAMERA_CAPTURE_SESSION_CREATE_INFO_BD;
		sess_info.next = nullptr;
		sess_info.camera = (XrCameraDeviceBD)slot.device;
		sess_info.configCount = 4;
		sess_info.configs = configs;

		XrFutureEXT sess_future = XR_NULL_FUTURE_EXT;
		XrResult res_sess = xrCreateCameraCaptureSessionAsyncBD(p_session, &sess_info, &sess_future);
		if (XR_FAILED(res_sess) || sess_future == XR_NULL_FUTURE_EXT) {
			slot.start_pending = false;
			_set_slot_error(slot_index, "xrCreateCameraCaptureSessionAsyncBD failed", res_sess);
			_emit_camera_started(slot_index, false, (int)res_sess);
			return;
		}
		pending_futures.push_back({ sess_future, PENDING_CREATE_CAPTURE_SESSION, BACKEND_BD, slot_index });
		return;
	}

	if (p_pf.kind == PENDING_CREATE_CAPTURE_SESSION) {
		XrCreateCameraCaptureSessionCompletionBD comp{};
		comp.type = XR_TYPE_CREATE_CAMERA_CAPTURE_SESSION_COMPLETION_BD;
		comp.next = nullptr;

		XrResult res = xrCreateCameraCaptureSessionCompleteBD(p_session, p_pf.future, &comp);
		XrResult code = XR_FAILED(res) ? res : comp.futureResult;
		if (XR_FAILED(code) || comp.captureSession == XR_NULL_HANDLE) {
			slot.start_pending = false;
			_set_slot_error(slot_index, "xrCreateCameraCaptureSessionCompleteBD failed", code);
			_emit_camera_started(slot_index, false, (int)code);
			return;
		}
		slot.session = (uint64_t)comp.captureSession;

		XrCameraCaptureBeginInfoBD begin_info{};
		begin_info.type = XR_TYPE_CAMERA_CAPTURE_BEGIN_INFO_BD;
		begin_info.next = nullptr;

		res = xrBeginCameraCaptureBD((XrCameraCaptureSessionBD)slot.session, &begin_info);
		if (XR_FAILED(res)) {
			slot.start_pending = false;
			_set_slot_error(slot_index, "xrBeginCameraCaptureBD failed", res);
			_emit_camera_started(slot_index, false, (int)res);
			return;
		}
		slot.capturing = true;
		slot.start_pending = false;
		slot.last_capture_time = 0;
		slot.last_emit_msec = 0;
		slot.frames_acquired = 0;
		active_slot = slot_index;
		_emit_camera_started(slot_index, true, (int)XR_SUCCESS);
	}
}

void OpenXRBdCameraImageExtension::_complete_future_pico(const PendingFuture &p_pf, XrInstance p_instance, XrSession p_session) {
	const int slot_index = p_pf.slot_index;
	CameraSlot &slot = slots[slot_index];

	if (p_pf.kind == PENDING_CREATE_DEVICE) {
		XrCreateCameraDeviceCompletionPICO comp{};
		comp.type = XR_TYPE_CREATE_CAMERA_DEVICE_COMPLETION_PICO;
		comp.next = nullptr;
		comp.futureResult = XR_SUCCESS;
		comp.device = XR_NULL_HANDLE;

		XrResult res = xrCreateCameraDeviceCompletePICO(p_instance, p_pf.future, &comp);
		XrResult code = XR_FAILED(res) ? res : comp.futureResult;
		if (XR_FAILED(code) || comp.device == XR_NULL_HANDLE) {
			String msg = "xrCreateCameraDeviceCompletePICO failed";
			if (code == XR_ERROR_PERMISSION_INSUFFICIENT) {
				msg = "Missing android.permission.CAMERA permission";
			}
			slot.start_pending = false;
			slot.device = 0;
			_set_slot_error(slot_index, msg, code);
			_emit_camera_started(slot_index, false, (int)code);
			return;
		}
		slot.device = (uint64_t)comp.device;

		XrCameraCapabilityImageResolutionPICO res_cfg{};
		res_cfg.type = XR_TYPE_CAMERA_CAPABILITY_IMAGE_RESOLUTION_PICO;
		res_cfg.next = nullptr;
		res_cfg.resolution = { (int32_t)slot.target_width, (int32_t)slot.target_height };

		XrCameraCapabilityImageFpsPICO fps_cfg{};
		fps_cfg.type = XR_TYPE_CAMERA_CAPABILITY_IMAGE_FPS_PICO;
		fps_cfg.next = nullptr;
		fps_cfg.fps = slot.target_fps >= 60 ? XR_CAMERA_IMAGE_FPS_60_PICO : XR_CAMERA_IMAGE_FPS_30_PICO;

		XrCameraCapabilityDataTransferTypePICO transfer_cfg{};
		transfer_cfg.type = XR_TYPE_CAMERA_CAPABILITY_DATA_TRANSFER_TYPE_PICO;
		transfer_cfg.next = nullptr;
		transfer_cfg.transferType = XR_CAMERA_DATA_TRANSFER_TYPE_RAW_BUFFER_PICO;

		XrCameraCapabilityImageFormatPICO format_cfg{};
		format_cfg.type = XR_TYPE_CAMERA_CAPABILITY_IMAGE_FORMAT_PICO;
		format_cfg.next = nullptr;
		format_cfg.format = XR_CAMERA_IMAGE_FORMAT_RGBA_8888_PICO;

		XrCameraCapabilityCameraModelPICO model_cfg{};
		model_cfg.type = XR_TYPE_CAMERA_CAPABILITY_CAMERA_MODEL_PICO;
		model_cfg.next = nullptr;
		model_cfg.model = XR_CAMERA_MODEL_PINHOLE_PICO;

		const XrCameraCapabilityBaseHeaderPICO *configs[5] = {
			reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&res_cfg),
			reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&fps_cfg),
			reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&transfer_cfg),
			reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&format_cfg),
			reinterpret_cast<const XrCameraCapabilityBaseHeaderPICO *>(&model_cfg),
		};

		XrCameraCaptureSessionCreateInfoPICO sess_info{};
		sess_info.type = XR_TYPE_CAMERA_CAPTURE_SESSION_CREATE_INFO_PICO;
		sess_info.next = nullptr;
		sess_info.camera = (XrCameraDevicePICO)slot.device;
		sess_info.configCount = 5;
		sess_info.configs = configs;

		XrFutureEXT sess_future = XR_NULL_FUTURE_EXT;
		XrResult res_sess = xrCreateCameraCaptureSessionAsyncPICO(p_session, &sess_info, &sess_future);
		if (XR_FAILED(res_sess) || sess_future == XR_NULL_FUTURE_EXT) {
			slot.start_pending = false;
			_set_slot_error(slot_index, "xrCreateCameraCaptureSessionAsyncPICO failed", res_sess);
			_emit_camera_started(slot_index, false, (int)res_sess);
			return;
		}
		pending_futures.push_back({ sess_future, PENDING_CREATE_CAPTURE_SESSION, BACKEND_PICO, slot_index });
		return;
	}

	if (p_pf.kind == PENDING_CREATE_CAPTURE_SESSION) {
		XrCreateCameraCaptureSessionCompletionPICO comp{};
		comp.type = XR_TYPE_CREATE_CAMERA_CAPTURE_SESSION_COMPLETION_PICO;
		comp.next = nullptr;
		comp.futureResult = XR_SUCCESS;
		comp.captureSession = XR_NULL_HANDLE;

		XrResult res = xrCreateCameraCaptureSessionCompletePICO(p_session, p_pf.future, &comp);
		XrResult code = XR_FAILED(res) ? res : comp.futureResult;
		if (XR_FAILED(code) || comp.captureSession == XR_NULL_HANDLE) {
			slot.start_pending = false;
			_set_slot_error(slot_index, "xrCreateCameraCaptureSessionCompletePICO failed", code);
			_emit_camera_started(slot_index, false, (int)code);
			return;
		}
		slot.session = (uint64_t)comp.captureSession;

		XrCameraIntrinsicsPICO intrinsics{};
		intrinsics.type = XR_TYPE_CAMERA_INTRINSICS_PICO;
		intrinsics.next = nullptr;
		if (XR_SUCCEEDED(xrGetCameraIntrinsicsPICO((XrCameraCaptureSessionPICO)slot.session, &intrinsics))) {
			slot.has_intrinsics = true;
			slot.focal_length = intrinsics.focalLength;
			slot.principal_point = intrinsics.principalPoint;
			slot.fov = intrinsics.fov;
		}
		XrCameraExtrinsicsPICO extrinsics{};
		extrinsics.type = XR_TYPE_CAMERA_EXTRINSICS_PICO;
		extrinsics.next = nullptr;
		if (XR_SUCCEEDED(xrGetCameraExtrinsicsPICO((XrCameraCaptureSessionPICO)slot.session, &extrinsics))) {
			slot.has_extrinsics = true;
			slot.extrinsics_pose = extrinsics.pose;
		}

		XrCameraCaptureBeginInfoPICO begin_info{};
		begin_info.type = XR_TYPE_CAMERA_CAPTURE_BEGIN_INFO_PICO;
		begin_info.next = nullptr;

		res = xrBeginCameraCapturePICO((XrCameraCaptureSessionPICO)slot.session, &begin_info);
		if (XR_FAILED(res)) {
			slot.start_pending = false;
			_set_slot_error(slot_index, "xrBeginCameraCapturePICO failed", res);
			_emit_camera_started(slot_index, false, (int)res);
			return;
		}
		slot.capturing = true;
		slot.start_pending = false;
		slot.last_capture_time = 0;
		slot.last_emit_msec = 0;
		slot.frames_acquired = 0;
		active_slot = slot_index;
		_emit_camera_started(slot_index, true, (int)XR_SUCCESS);
	}
}

void OpenXRBdCameraImageExtension::_emit_camera_started(int p_slot_index, bool p_success, int p_xr_result) {
	const int position = slots[p_slot_index].requested_position != 0 ? slots[p_slot_index].requested_position : (p_slot_index == 1 ? POSITION_RIGHT : POSITION_LEFT);
	emit_signal("camera_started", p_success, p_xr_result);
	emit_signal("camera_started_at", position, p_success, p_xr_result);
}

void OpenXRBdCameraImageExtension::_cancel_all_pending_futures() {
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (xrCancelFutureEXT_ptr != nullptr && api.is_valid() && api->is_initialized()) {
		XrInstance instance = (XrInstance)api->get_instance();
		if (instance != XR_NULL_HANDLE) {
			for (uint32_t i = 0; i < pending_futures.size(); ++i) {
				XrFutureCancelInfoEXT cancel_info{};
				cancel_info.type = XR_TYPE_FUTURE_CANCEL_INFO_EXT;
				cancel_info.next = nullptr;
				cancel_info.future = pending_futures[i].future;
				xrCancelFutureEXT(instance, &cancel_info);
			}
		}
	}
	pending_futures.clear();
}

void OpenXRBdCameraImageExtension::_cancel_pending_futures_for_slot(int p_slot_index) {
	for (int64_t i = (int64_t)pending_futures.size() - 1; i >= 0; --i) {
		if (pending_futures[i].slot_index != p_slot_index) {
			continue;
		}
		PendingFuture pf = pending_futures[i];
		pending_futures.remove_at(i);
		Ref<OpenXRAPIExtension> api = get_openxr_api();
		if (xrCancelFutureEXT_ptr != nullptr && api.is_valid() && api->is_initialized()) {
			XrInstance instance = (XrInstance)api->get_instance();
			if (instance != XR_NULL_HANDLE) {
				XrFutureCancelInfoEXT cancel_info{};
				cancel_info.type = XR_TYPE_FUTURE_CANCEL_INFO_EXT;
				cancel_info.next = nullptr;
				cancel_info.future = pf.future;
				xrCancelFutureEXT(instance, &cancel_info);
			}
		}
	}
}

void OpenXRBdCameraImageExtension::_teardown_slot(int p_slot_index) {
	_cancel_pending_futures_for_slot(p_slot_index);
	CameraSlot &slot = slots[p_slot_index];
	if (slot.session != 0) {
		if (_use_pico()) {
			if (slot.capturing) {
				xrEndCameraCapturePICO((XrCameraCaptureSessionPICO)slot.session);
			}
			xrDestroyCameraCaptureSessionPICO((XrCameraCaptureSessionPICO)slot.session);
		} else if (_use_bd()) {
			if (slot.capturing) {
				xrEndCameraCaptureBD((XrCameraCaptureSessionBD)slot.session);
			}
			xrDestroyCameraCaptureSessionBD((XrCameraCaptureSessionBD)slot.session);
		}
	}
	if (slot.device != 0) {
		if (_use_pico()) {
			xrDestroyCameraDevicePICO((XrCameraDevicePICO)slot.device);
		} else if (_use_bd()) {
			xrDestroyCameraDeviceBD((XrCameraDeviceBD)slot.device);
		}
	}
	slot.session = 0;
	slot.device = 0;
	slot.camera_id = 0;
	slot.capturing = false;
	slot.start_pending = false;
	slot.last_capture_time = 0;
	slot.last_emit_msec = 0;
	slot.has_intrinsics = false;
	slot.has_extrinsics = false;
}

void OpenXRBdCameraImageExtension::_teardown_all_slots() {
	_teardown_slot(0);
	_teardown_slot(1);
}

void OpenXRBdCameraImageExtension::_set_error(const String &p_msg, XrResult p_result) {
	if (p_result != XR_SUCCESS && get_openxr_api().is_valid()) {
		last_error = p_msg + String(" (") + get_openxr_api()->get_error_string((int64_t)p_result) + String(")");
	} else {
		last_error = p_msg;
	}
	UtilityFunctions::printerr("[pico_openxr_camera] ", last_error);
}

void OpenXRBdCameraImageExtension::_set_slot_error(int p_slot_index, const String &p_msg, XrResult p_result) {
	if (p_slot_index >= 0 && p_slot_index <= 1) {
		slots[p_slot_index].last_error = p_msg;
	}
	_set_error(p_msg, p_result);
}
