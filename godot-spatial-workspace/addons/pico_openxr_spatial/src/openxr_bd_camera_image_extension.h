#pragma once

#include <openxr/openxr.h>

#include <godot_cpp/classes/image.hpp>
#include <godot_cpp/classes/open_xr_extension_wrapper.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/templates/local_vector.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include "xr_bd_util.h"

using namespace godot;

class OpenXRBdCameraImageExtension : public OpenXRExtensionWrapper {
	GDCLASS(OpenXRBdCameraImageExtension, OpenXRExtensionWrapper);

public:
	enum CameraPosition {
		POSITION_UNSPECIFIED = XR_CAMERA_POSITION_UNSPECIFIED_BD,
		POSITION_LEFT = XR_CAMERA_POSITION_LEFT_BD,
		POSITION_RIGHT = XR_CAMERA_POSITION_RIGHT_BD,
	};

	enum CameraFacing {
		FACING_WORLD = XR_CAMERA_FACING_WORLD_BD,
	};

	enum CameraType {
		TYPE_PASSTHROUGH_COLOR = XR_CAMERA_TYPE_PASSTHROUGH_COLOR_BD,
	};

	enum CameraImageFormat {
		FORMAT_RGBA_8888 = XR_CAMERA_IMAGE_FORMAT_RGBA_8888_BD,
	};

	static OpenXRBdCameraImageExtension *get_singleton();

	OpenXRBdCameraImageExtension();
	virtual ~OpenXRBdCameraImageExtension() override;

	Dictionary _get_requested_extensions(uint64_t p_xr_version) override;
	void _on_instance_created(uint64_t p_instance) override;
	void _on_instance_destroyed() override;
	void _on_session_created(uint64_t p_session) override;
	void _on_session_destroyed() override;
	void _on_state_ready() override;
	void _on_state_stopping() override;
	void _on_process() override;

	bool is_camera_image_supported() const;
	bool is_session_ready() const;
	bool is_capturing() const;

	Array enumerate_cameras();
	bool start_camera(int p_position = POSITION_LEFT, int p_desired_width = 640, int p_desired_height = 480, int p_desired_fps = 30);
	void stop_camera();

	void set_auto_emit_frames(bool p_enabled);
	bool get_auto_emit_frames() const;
	void set_min_frame_interval_ms(int p_ms);
	int get_min_frame_interval_ms() const;

	Dictionary acquire_latest_frame();
	Vector3 pixel_to_ray_local(const Vector2 &p_pixel, const Vector2 &p_focal_length, const Vector2 &p_principal_point) const;

	String get_last_error() const;
	Dictionary get_diagnostics() const;

protected:
	static void _bind_methods();

private:
	enum PendingKind {
		PENDING_CREATE_DEVICE,
		PENDING_CREATE_CAPTURE_SESSION,
	};

	struct PendingFuture {
		XrFutureEXT future = XR_NULL_FUTURE_EXT;
		PendingKind kind = PENDING_CREATE_DEVICE;
	};

	static OpenXRBdCameraImageExtension *singleton;

	HashMap<String, bool *> request_extensions;
	bool ext_future = false;
	bool ext_camera_image = false;
	bool funcs_initialized = false;
	bool session_ready = false;

	XrCameraIdBD active_camera_id = 0;
	XrCameraDeviceBD camera_device = XR_NULL_HANDLE;
	XrCameraCaptureSessionBD capture_session = XR_NULL_HANDLE;
	bool capturing = false;
	XrTime last_capture_time = 0;

	uint32_t target_width = 640;
	uint32_t target_height = 480;
	uint32_t target_fps = 30;

	bool auto_emit_frames = false;
	int min_frame_interval_ms = 100;
	uint64_t last_emit_msec = 0;

	LocalVector<PendingFuture> pending_futures;
	String last_error;
	int frames_acquired = 0;

	EXT_PROTO_XRRESULT_FUNC3(xrPollFutureEXT, (XrInstance), instance, (const XrFuturePollInfoEXT *), pollInfo, (XrFuturePollResultEXT *), pollResult);
	EXT_PROTO_XRRESULT_FUNC2(xrCancelFutureEXT, (XrInstance), instance, (const XrFutureCancelInfoEXT *), cancelInfo);

	EXT_PROTO_XRRESULT_FUNC5(xrEnumerateAvailableCamerasBD, (XrInstance), instance, (const XrAvailableCamerasEnumerateInfoBD *), enumerateInfo, (uint32_t), cameraCapacityInput, (uint32_t *), cameraCountOutput, (XrAvailableCameraBD *), cameras);
	EXT_PROTO_XRRESULT_FUNC3(xrEnumerateCameraPropertyTypesBD, (XrInstance), instance, (const XrCameraPropertyTypesEnumerateInfoBD *), enumerateInfo, (XrCameraPropertyTypesBD *), propertyTypes);
	EXT_PROTO_XRRESULT_FUNC3(xrGetCameraPropertiesBD, (XrInstance), instance, (const XrCameraPropertiesGetInfoBD *), getInfo, (XrCameraPropertiesBD *), properties);
	EXT_PROTO_XRRESULT_FUNC3(xrEnumerateCameraCapabilityTypesBD, (XrInstance), instance, (const XrCameraCapabilityTypesEnumerateInfoBD *), enumerateInfo, (XrCameraCapabilityTypesBD *), capabilityTypes);
	EXT_PROTO_XRRESULT_FUNC3(xrGetCameraSupportedCapabilitiesBD, (XrInstance), instance, (const XrCameraSupportedCapabilitiesGetInfoBD *), getInfo, (XrCameraSupportedCapabilitiesBD *), capabilities);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateCameraDeviceAsyncBD, (XrInstance), instance, (const XrCameraDeviceCreateInfoBD *), createInfo, (XrFutureEXT *), future);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateCameraDeviceCompleteBD, (XrInstance), instance, (XrFutureEXT), future, (XrCreateCameraDeviceCompletionBD *), completion);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroyCameraDeviceBD, (XrCameraDeviceBD), device);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateCameraCaptureSessionAsyncBD, (XrSession), session, (const XrCameraCaptureSessionCreateInfoBD *), createInfo, (XrFutureEXT *), future);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateCameraCaptureSessionCompleteBD, (XrSession), session, (XrFutureEXT), future, (XrCreateCameraCaptureSessionCompletionBD *), completion);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroyCameraCaptureSessionBD, (XrCameraCaptureSessionBD), captureSession);
	EXT_PROTO_XRRESULT_FUNC2(xrBeginCameraCaptureBD, (XrCameraCaptureSessionBD), captureSession, (const XrCameraCaptureBeginInfoBD *), beginInfo);
	EXT_PROTO_XRRESULT_FUNC1(xrEndCameraCaptureBD, (XrCameraCaptureSessionBD), captureSession);
	EXT_PROTO_XRRESULT_FUNC3(xrAcquireCameraImageBD, (XrCameraCaptureSessionBD), captureSession, (const XrCameraImageAcquireInfoBD *), acquireInfo, (XrCameraImageBD *), image);
	EXT_PROTO_XRRESULT_FUNC3(xrGetCameraImageDataBD, (XrCameraCaptureSessionBD), captureSession, (XrCameraImageIdBD), imageId, (XrCameraImageDataBaseHeaderBD *), imageData);
	EXT_PROTO_XRRESULT_FUNC2(xrReleaseCameraImageBD, (XrCameraCaptureSessionBD), captureSession, (XrCameraImageIdBD), imageId);

	bool _initialize_camera_functions();
	void _cancel_pending_futures();
	void _teardown_camera_handles();
	void _complete_future(const PendingFuture &p_pf);
	Dictionary _inspect_single_camera(XrInstance p_instance, XrCameraIdBD p_cam_id);
	void _set_error(const String &p_msg, XrResult p_result = XR_SUCCESS);
};

VARIANT_ENUM_CAST(OpenXRBdCameraImageExtension::CameraPosition);
VARIANT_ENUM_CAST(OpenXRBdCameraImageExtension::CameraFacing);
VARIANT_ENUM_CAST(OpenXRBdCameraImageExtension::CameraType);
VARIANT_ENUM_CAST(OpenXRBdCameraImageExtension::CameraImageFormat);
