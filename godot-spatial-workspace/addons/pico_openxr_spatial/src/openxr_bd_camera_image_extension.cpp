#include "openxr_bd_camera_image_extension.h"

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
	request_extensions[XR_BD_CAMERA_IMAGE_EXTENSION_NAME] = &ext_camera_image;
}

OpenXRBdCameraImageExtension::~OpenXRBdCameraImageExtension() {
	// Never call OpenXR APIs during teardown destruction.
	pending_futures.clear();
	camera_device = XR_NULL_HANDLE;
	capture_session = XR_NULL_HANDLE;
	capturing = false;
	funcs_initialized = false;
	session_ready = false;
	if (singleton == this) {
		singleton = nullptr;
	}
}

void OpenXRBdCameraImageExtension::_bind_methods() {
	ClassDB::bind_method(D_METHOD("is_camera_image_supported"), &OpenXRBdCameraImageExtension::is_camera_image_supported);
	ClassDB::bind_method(D_METHOD("is_session_ready"), &OpenXRBdCameraImageExtension::is_session_ready);
	ClassDB::bind_method(D_METHOD("is_capturing"), &OpenXRBdCameraImageExtension::is_capturing);

	ClassDB::bind_method(D_METHOD("enumerate_cameras"), &OpenXRBdCameraImageExtension::enumerate_cameras);
	ClassDB::bind_method(D_METHOD("start_camera", "position", "desired_width", "desired_height", "desired_fps"), &OpenXRBdCameraImageExtension::start_camera, DEFVAL(POSITION_LEFT), DEFVAL(640), DEFVAL(480), DEFVAL(30));
	ClassDB::bind_method(D_METHOD("stop_camera"), &OpenXRBdCameraImageExtension::stop_camera);

	ClassDB::bind_method(D_METHOD("set_auto_emit_frames", "enabled"), &OpenXRBdCameraImageExtension::set_auto_emit_frames);
	ClassDB::bind_method(D_METHOD("get_auto_emit_frames"), &OpenXRBdCameraImageExtension::get_auto_emit_frames);
	ClassDB::bind_method(D_METHOD("set_min_frame_interval_ms", "ms"), &OpenXRBdCameraImageExtension::set_min_frame_interval_ms);
	ClassDB::bind_method(D_METHOD("get_min_frame_interval_ms"), &OpenXRBdCameraImageExtension::get_min_frame_interval_ms);

	ClassDB::bind_method(D_METHOD("acquire_latest_frame"), &OpenXRBdCameraImageExtension::acquire_latest_frame);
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
	funcs_initialized = false;
	if (!ext_camera_image || !ext_future) {
		return;
	}
	if (!_initialize_camera_functions()) {
		_set_error("Failed to resolve XR_BD_camera_image / XR_EXT_future function pointers.");
		funcs_initialized = false;
		return;
	}
	funcs_initialized = true;
}

void OpenXRBdCameraImageExtension::_on_instance_destroyed() {
	_cancel_pending_futures();
	_teardown_camera_handles();
	ext_future = false;
	ext_camera_image = false;
	funcs_initialized = false;
	session_ready = false;
}

void OpenXRBdCameraImageExtension::_on_session_created(uint64_t p_session) {
}

void OpenXRBdCameraImageExtension::_on_session_destroyed() {
	session_ready = false;
	_cancel_pending_futures();
	_teardown_camera_handles();
}

void OpenXRBdCameraImageExtension::_on_state_ready() {
	session_ready = true;
	emit_signal("session_ready");
}

void OpenXRBdCameraImageExtension::_on_state_stopping() {
	session_ready = false;
}

void OpenXRBdCameraImageExtension::_on_process() {
	if (!funcs_initialized) {
		return;
	}
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return;
	}
	XrInstance instance = (XrInstance)api->get_instance();
	if (instance == XR_NULL_HANDLE) {
		return;
	}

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
			_set_error("Camera xrPollFutureEXT failed", res);
			pending_futures.remove_at(i);
			continue;
		}
		if (poll_result.state == XR_FUTURE_STATE_READY_EXT) {
			pending_futures.remove_at(i);
			_complete_future(pf);
		}
	}

	if (auto_emit_frames && session_ready && capturing && capture_session != XR_NULL_HANDLE) {
		uint64_t now = Time::get_singleton()->get_ticks_msec();
		if (now - last_emit_msec >= (uint64_t)min_frame_interval_ms) {
			Dictionary frame = acquire_latest_frame();
			if ((bool)frame.get("valid", false)) {
				last_emit_msec = now;
				emit_signal("frame_received", frame);
			}
		}
	}
}

bool OpenXRBdCameraImageExtension::_initialize_camera_functions() {
	GDEXTENSION_INIT_XR_FUNC_V(xrPollFutureEXT);
	GDEXTENSION_INIT_XR_FUNC_OPT(xrCancelFutureEXT);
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

bool OpenXRBdCameraImageExtension::is_camera_image_supported() const {
	return funcs_initialized && ext_camera_image;
}

bool OpenXRBdCameraImageExtension::is_session_ready() const {
	return session_ready;
}

bool OpenXRBdCameraImageExtension::is_capturing() const {
	return capturing;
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

	XrAvailableCamerasEnumerateInfoBD enum_info{};
	enum_info.type = XR_TYPE_AVAILABLE_CAMERAS_ENUMERATE_INFO_BD;
	enum_info.next = nullptr;
	enum_info.properties = nullptr;
	enum_info.capabilities = nullptr;

	uint32_t cam_count = 0;
	XrResult res = xrEnumerateAvailableCamerasBD(instance, &enum_info, 0, &cam_count, nullptr);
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

	res = xrEnumerateAvailableCamerasBD(instance, &enum_info, cam_count, &cam_count, cams.ptr());
	if (XR_FAILED(res)) {
		_set_error("xrEnumerateAvailableCamerasBD data failed", res);
		return result;
	}

	for (uint32_t i = 0; i < cam_count; ++i) {
		result.push_back(_inspect_single_camera(instance, cams[i].cameraId));
	}
	return result;
}

Dictionary OpenXRBdCameraImageExtension::_inspect_single_camera(XrInstance p_instance, XrCameraIdBD p_cam_id) {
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

bool OpenXRBdCameraImageExtension::start_camera(int p_position, int p_desired_width, int p_desired_height, int p_desired_fps) {
	if (!is_camera_image_supported() || !session_ready) {
		_set_error("XR_BD_camera_image not supported or session not ready.");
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

	stop_camera();

	Array cams = enumerate_cameras();
	if (cams.is_empty()) {
		_set_error("No physical OpenXR cameras available on this device/OS version.");
		return false;
	}

	Dictionary chosen = cams[0];
	for (int i = 0; i < cams.size(); ++i) {
		Dictionary c = cams[i];
		if ((int)c.get("position", 0) == p_position) {
			chosen = c;
			break;
		}
	}

	active_camera_id = (XrCameraIdBD)(uint64_t)chosen.get("camera_id", 0);
	target_width = (uint32_t)MAX(16, p_desired_width);
	target_height = (uint32_t)MAX(16, p_desired_height);
	target_fps = (uint32_t)MAX(1, p_desired_fps);

	// Snap to closest supported resolution/fps reported by the camera.
	Array res_list = chosen.get("resolutions_fps", Array());
	if (!res_list.is_empty()) {
		int best_score = 1 << 30;
		for (int i = 0; i < res_list.size(); ++i) {
			Dictionary r = res_list[i];
			int w = (int)r.get("width", 0);
			int h = (int)r.get("height", 0);
			int f = (int)r.get("fps", 0);
			int score = std::abs(w - p_desired_width) + std::abs(h - p_desired_height) + std::abs(f - p_desired_fps) * 8;
			if (score < best_score) {
				best_score = score;
				target_width = (uint32_t)w;
				target_height = (uint32_t)h;
				target_fps = (uint32_t)f;
			}
		}
	}

	XrCameraDeviceCreateInfoBD dev_info{};
	dev_info.type = XR_TYPE_CAMERA_DEVICE_CREATE_INFO_BD;
	dev_info.next = nullptr;
	dev_info.cameraId = active_camera_id;

	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	XrResult res = xrCreateCameraDeviceAsyncBD(instance, &dev_info, &future);
	if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
		String msg = "xrCreateCameraDeviceAsyncBD failed";
		if (res == XR_ERROR_PERMISSION_INSUFFICIENT) {
			msg = "Missing android.permission.CAMERA permission";
		}
		_set_error(msg, res);
		return false;
	}

	pending_futures.push_back({ future, PENDING_CREATE_DEVICE });
	return true;
}

void OpenXRBdCameraImageExtension::stop_camera() {
	_cancel_pending_futures();
	_teardown_camera_handles();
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

Dictionary OpenXRBdCameraImageExtension::acquire_latest_frame() {
	Dictionary out;
	out["valid"] = false;

	if (!capturing || capture_session == XR_NULL_HANDLE) {
		return out;
	}

	XrCameraImageAcquireInfoBD acq_info{};
	acq_info.type = XR_TYPE_CAMERA_IMAGE_ACQUIRE_INFO_BD;
	acq_info.next = nullptr;
	acq_info.lastCaptureTime = last_capture_time;

	XrCameraImageBD image{};
	image.type = XR_TYPE_CAMERA_IMAGE_BD;
	image.next = nullptr;
	image.available = XR_FALSE;

	XrResult res = xrAcquireCameraImageBD(capture_session, &acq_info, &image);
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

	res = xrGetCameraImageDataBD(capture_session, image.imageId, reinterpret_cast<XrCameraImageDataBaseHeaderBD *>(&raw_buf));
	if (XR_SUCCEEDED(res) && raw_buf.buffer != nullptr && raw_buf.width > 0 && raw_buf.height > 0 && raw_buf.bytesPerPixel == 4) {
		uint32_t w = raw_buf.width;
		uint32_t h = raw_buf.height;
		uint32_t px_stride = raw_buf.pixelStride > 0 ? raw_buf.pixelStride : 4;
		uint32_t row_bytes = w * 4;
		uint32_t stride = raw_buf.stride > 0 ? raw_buf.stride : (w * px_stride);
		size_t needed = (size_t)(h - 1) * stride + (size_t)w * px_stride;

		if (raw_buf.bufferSize >= needed) {
			PackedByteArray pixels;
			pixels.resize(row_bytes * h);
			uint8_t *dst = pixels.ptrw();

			for (uint32_t y = 0; y < h; ++y) {
				const uint8_t *src_row = raw_buf.buffer + (size_t)y * stride;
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
			out["image"] = img;
			out["width"] = (int)w;
			out["height"] = (int)h;
			out["capture_time"] = (int64_t)image.captureTime;
			out["focal_length"] = Vector2(intrinsics.focalLength.x, intrinsics.focalLength.y);
			out["principal_point"] = Vector2(intrinsics.principalPoint.x, intrinsics.principalPoint.y);
			out["fov"] = Vector2(intrinsics.fov.x, intrinsics.fov.y);
			out["extrinsics"] = pico_xr_util::xr_pose_to_transform3d(extrinsics.pose);

			frames_acquired += 1;
			last_capture_time = image.captureTime;
		} else {
			_set_error("xrGetCameraImageDataBD returned buffer smaller than stride*height");
		}
	} else if (XR_FAILED(res)) {
		_set_error("xrGetCameraImageDataBD failed", res);
	}

	// Always release camera frame before returning.
	xrReleaseCameraImageBD(capture_session, image.imageId);
	return out;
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

Dictionary OpenXRBdCameraImageExtension::get_diagnostics() const {
	Dictionary d;
	d["ext_future"] = ext_future;
	d["ext_camera_image"] = ext_camera_image;
	d["funcs_initialized"] = funcs_initialized;
	d["session_ready"] = session_ready;
	d["capturing"] = capturing;
	d["active_camera_id"] = (uint64_t)active_camera_id;
	d["target_width"] = (int)target_width;
	d["target_height"] = (int)target_height;
	d["target_fps"] = (int)target_fps;
	d["frames_acquired"] = frames_acquired;
	d["last_error"] = last_error;
	return d;
}

void OpenXRBdCameraImageExtension::_complete_future(const PendingFuture &p_pf) {
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return;
	}
	XrInstance instance = (XrInstance)api->get_instance();
	XrSession session = (XrSession)api->get_session();

	if (p_pf.kind == PENDING_CREATE_DEVICE) {
		XrCreateCameraDeviceCompletionBD comp{};
		comp.type = XR_TYPE_CREATE_CAMERA_DEVICE_COMPLETION_BD;
		comp.next = nullptr;

		XrResult res = xrCreateCameraDeviceCompleteBD(instance, p_pf.future, &comp);
		XrResult code = XR_FAILED(res) ? res : comp.futureResult;
		if (XR_FAILED(code) || comp.device == XR_NULL_HANDLE) {
			String msg = "xrCreateCameraDeviceCompleteBD failed";
			if (code == XR_ERROR_PERMISSION_INSUFFICIENT) {
				msg = "Missing android.permission.CAMERA permission";
			}
			_set_error(msg, code);
			emit_signal("camera_started", false, (int)code);
			return;
		}
		camera_device = comp.device;

		XrCameraCapabilityImageResolutionAndFrameRateBD res_cfg{};
		res_cfg.type = XR_TYPE_CAMERA_CAPABILITY_IMAGE_RESOLUTION_AND_FRAME_RATE_BD;
		res_cfg.resolution = { (int32_t)target_width, (int32_t)target_height };
		res_cfg.frameRate = target_fps;

		XrCameraCapabilityDataTransferTypeBD transfer_cfg{};
		transfer_cfg.type = XR_TYPE_CAMERA_CAPABILITY_DATA_TRANSFER_TYPE_BD;
		transfer_cfg.transferType = XR_CAMERA_DATA_TRANSFER_TYPE_RAW_BUFFER_BD;

		XrCameraCapabilityImageFormatBD format_cfg{};
		format_cfg.type = XR_TYPE_CAMERA_CAPABILITY_IMAGE_FORMAT_BD;
		format_cfg.format = XR_CAMERA_IMAGE_FORMAT_RGBA_8888_BD;

		XrCameraCapabilityCameraModelBD model_cfg{};
		model_cfg.type = XR_TYPE_CAMERA_CAPABILITY_CAMERA_MODEL_BD;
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
		sess_info.camera = camera_device;
		sess_info.configCount = 4;
		sess_info.configs = configs;

		XrFutureEXT sess_future = XR_NULL_FUTURE_EXT;
		res = xrCreateCameraCaptureSessionAsyncBD(session, &sess_info, &sess_future);
		if (XR_FAILED(res) || sess_future == XR_NULL_FUTURE_EXT) {
			_set_error("xrCreateCameraCaptureSessionAsyncBD failed", res);
			emit_signal("camera_started", false, (int)res);
			return;
		}
		pending_futures.push_back({ sess_future, PENDING_CREATE_CAPTURE_SESSION });
		return;
	}

	if (p_pf.kind == PENDING_CREATE_CAPTURE_SESSION) {
		XrCreateCameraCaptureSessionCompletionBD comp{};
		comp.type = XR_TYPE_CREATE_CAMERA_CAPTURE_SESSION_COMPLETION_BD;
		comp.next = nullptr;

		XrResult res = xrCreateCameraCaptureSessionCompleteBD(session, p_pf.future, &comp);
		XrResult code = XR_FAILED(res) ? res : comp.futureResult;
		if (XR_FAILED(code) || comp.captureSession == XR_NULL_HANDLE) {
			_set_error("xrCreateCameraCaptureSessionCompleteBD failed", code);
			emit_signal("camera_started", false, (int)code);
			return;
		}

		capture_session = comp.captureSession;

		XrCameraCaptureBeginInfoBD begin_info{};
		begin_info.type = XR_TYPE_CAMERA_CAPTURE_BEGIN_INFO_BD;
		begin_info.next = nullptr;

		res = xrBeginCameraCaptureBD(capture_session, &begin_info);
		if (XR_FAILED(res)) {
			_set_error("xrBeginCameraCaptureBD failed", res);
			emit_signal("camera_started", false, (int)res);
			return;
		}

		capturing = true;
		last_capture_time = 0;
		emit_signal("camera_started", true, (int)XR_SUCCESS);
	}
}

void OpenXRBdCameraImageExtension::_cancel_pending_futures() {
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (funcs_initialized && xrCancelFutureEXT_ptr && api.is_valid() && api->is_initialized()) {
		XrInstance instance = (XrInstance)api->get_instance();
		if (instance != XR_NULL_HANDLE) {
			for (uint32_t i = 0; i < pending_futures.size(); ++i) {
				XrFutureCancelInfoEXT cancel_info{};
				cancel_info.type = XR_TYPE_FUTURE_CANCEL_INFO_EXT;
				cancel_info.future = pending_futures[i].future;
				xrCancelFutureEXT(instance, &cancel_info);
			}
		}
	}
	pending_futures.clear();
}

void OpenXRBdCameraImageExtension::_teardown_camera_handles() {
	if (funcs_initialized) {
		if (capture_session != XR_NULL_HANDLE) {
			if (capturing) {
				xrEndCameraCaptureBD(capture_session);
			}
			xrDestroyCameraCaptureSessionBD(capture_session);
		}
		if (camera_device != XR_NULL_HANDLE) {
			xrDestroyCameraDeviceBD(camera_device);
		}
	}
	capture_session = XR_NULL_HANDLE;
	camera_device = XR_NULL_HANDLE;
	capturing = false;
	active_camera_id = 0;
	last_capture_time = 0;
}

void OpenXRBdCameraImageExtension::_set_error(const String &p_msg, XrResult p_result) {
	if (p_result != XR_SUCCESS && get_openxr_api().is_valid()) {
		last_error = p_msg + String(" (") + get_openxr_api()->get_error_string((int64_t)p_result) + String(")");
	} else {
		last_error = p_msg;
	}
	UtilityFunctions::printerr("[pico_openxr_camera] ", last_error);
}
