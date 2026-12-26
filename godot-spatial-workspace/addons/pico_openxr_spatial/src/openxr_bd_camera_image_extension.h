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

#include "openxr_pico_camera_defs.h"
#include "xr_bd_util.h"

using namespace godot;

// Camera access for PICO 4 Ultra / Project Swan.
//
// Supports both extension spellings exposed by PICO runtimes:
//   - XR_PICO_camera_image (current PICO Native SDK 3.x / PXR_CameraImage)
//   - XR_BD_camera_image   (registered Khronos/ByteDance name used by older builds)
//
// It also opens LEFT and RIGHT simultaneously: each side has its own device,
// capture session, pending async futures and frame counters. The legacy
// single-camera API stays source-compatible for existing GDScript callers.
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
	bool is_stereo_capturing() const;

	Array enumerate_cameras();
	// Starts (or restarts) the camera for the given position. Starting LEFT and
	// then RIGHT keeps both streams alive when the runtime allows it.
	bool start_camera(int p_position = POSITION_LEFT, int p_desired_width = 640, int p_desired_height = 480, int p_desired_fps = 30);
	void stop_camera();

	void set_auto_emit_frames(bool p_enabled);
	bool get_auto_emit_frames() const;
	void set_min_frame_interval_ms(int p_ms);
	int get_min_frame_interval_ms() const;

	// position = 0 -> primary/last started camera, LEFT or RIGHT -> that slot.
	Dictionary acquire_latest_frame(int p_position = 0);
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

	enum PendingBackend {
		BACKEND_BD,
		BACKEND_PICO,
	};

	struct PendingFuture {
		XrFutureEXT future = XR_NULL_FUTURE_EXT;
		PendingKind kind = PENDING_CREATE_DEVICE;
		PendingBackend backend = BACKEND_BD;
		int slot_index = 0;
	};

	struct CameraSlot {
		uint64_t camera_id = 0;
		uint64_t device = 0;
		uint64_t session = 0;
		bool capturing = false;
		bool start_pending = false;
		XrTime last_capture_time = 0;

		uint32_t requested_width = 640;
		uint32_t requested_height = 480;
		uint32_t requested_fps = 30;
		int requested_position = 0;

		uint32_t target_width = 640;
		uint32_t target_height = 480;
		uint32_t target_fps = 30;

		int frames_acquired = 0;
		uint64_t last_emit_msec = 0;
		String last_error;

		bool has_intrinsics = false;
		XrVector2f focal_length{};
		XrVector2f principal_point{};
		XrVector2f fov{};

		bool has_extrinsics = false;
		XrPosef extrinsics_pose{};
	};

	static OpenXRBdCameraImageExtension *singleton;

	HashMap<String, bool *> request_extensions;
	bool ext_future = false;
	bool ext_bd_camera = false;
	bool ext_pico_camera = false;
	bool funcs_bd_initialized = false;
	bool funcs_pico_initialized = false;
	bool session_ready = false;

	CameraSlot slots[2];
	int active_slot = -1;

	bool auto_emit_frames = false;
	int min_frame_interval_ms = 100;

	LocalVector<PendingFuture> pending_futures;
	String last_error;

	// --- XR_EXT_future ------------------------------------------------------
	EXT_PROTO_XRRESULT_FUNC3(xrPollFutureEXT, (XrInstance), instance, (const XrFuturePollInfoEXT *), pollInfo, (XrFuturePollResultEXT *), pollResult);
	EXT_PROTO_XRRESULT_FUNC2(xrCancelFutureEXT, (XrInstance), instance, (const XrFutureCancelInfoEXT *), cancelInfo);

	// --- XR_BD_camera_image -------------------------------------------------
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

	// --- XR_PICO_camera_image ------------------------------------------------
	EXT_PROTO_XRRESULT_FUNC5(xrEnumerateAvailableCamerasPICO, (XrInstance), instance, (const XrAvailableCamerasEnumerateInfoPICO *), enumerateInfo, (uint32_t), cameraIdCapacityInput, (uint32_t *), cameraIdCountOutput, (XrCameraIdPICO *), cameraIds);
	EXT_PROTO_XRRESULT_FUNC3(xrGetCameraPropertiesPICO, (XrInstance), instance, (const XrCameraPropertiesGetInfoPICO *), getInfo, (XrCameraPropertiesPICO *), properties);
	EXT_PROTO_XRRESULT_FUNC3(xrGetCameraSupportedCapabilitiesPICO, (XrInstance), instance, (const XrCameraSupportedCapabilitiesGetInfoPICO *), getInfo, (XrCameraSupportedCapabilitiesPICO *), capabilities);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateCameraDeviceAsyncPICO, (XrInstance), instance, (const XrCameraDeviceCreateInfoPICO *), createInfo, (XrFutureEXT *), future);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateCameraDeviceCompletePICO, (XrInstance), instance, (XrFutureEXT), future, (XrCreateCameraDeviceCompletionPICO *), completion);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroyCameraDevicePICO, (XrCameraDevicePICO), device);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateCameraCaptureSessionAsyncPICO, (XrSession), session, (const XrCameraCaptureSessionCreateInfoPICO *), createInfo, (XrFutureEXT *), future);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateCameraCaptureSessionCompletePICO, (XrSession), session, (XrFutureEXT), future, (XrCreateCameraCaptureSessionCompletionPICO *), completion);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroyCameraCaptureSessionPICO, (XrCameraCaptureSessionPICO), captureSession);
	EXT_PROTO_XRRESULT_FUNC2(xrGetCameraIntrinsicsPICO, (XrCameraCaptureSessionPICO), session, (XrCameraIntrinsicsPICO *), intrinsics);
	EXT_PROTO_XRRESULT_FUNC2(xrGetCameraExtrinsicsPICO, (XrCameraCaptureSessionPICO), session, (XrCameraExtrinsicsPICO *), extrinsics);
	EXT_PROTO_XRRESULT_FUNC2(xrBeginCameraCapturePICO, (XrCameraCaptureSessionPICO), session, (XrCameraCaptureBeginInfoPICO *), beginInfo);
	EXT_PROTO_XRRESULT_FUNC1(xrEndCameraCapturePICO, (XrCameraCaptureSessionPICO), session);
	EXT_PROTO_XRRESULT_FUNC3(xrAcquireCameraImagePICO, (XrCameraCaptureSessionPICO), session, (const XrCameraImageAcquireInfoPICO *), acquireInfo, (XrCameraImagePICO *), image);
	EXT_PROTO_XRRESULT_FUNC3(xrGetCameraImageDataPICO, (XrCameraCaptureSessionPICO), session, (XrCameraImageIdPICO), imageId, (XrCameraImageDataBaseHeaderPICO *), imageData);
	EXT_PROTO_XRRESULT_FUNC2(xrReleaseCameraImagePICO, (XrCameraCaptureSessionPICO), session, (XrCameraImageIdPICO), imageId);

	bool _initialize_bd_functions();
	bool _initialize_pico_functions();
	bool _use_pico() const;
	bool _use_bd() const;
	const char *_backend_name() const;

	int _slot_index_for_position(int p_position) const;
	int _primary_slot_index() const;
	void _cancel_all_pending_futures();
	void _cancel_pending_futures_for_slot(int p_slot_index);
	void _teardown_slot(int p_slot_index);
	void _teardown_all_slots();

	void _complete_future(const PendingFuture &p_pf);
	void _complete_future_bd(const PendingFuture &p_pf, XrInstance p_instance, XrSession p_session);
	void _complete_future_pico(const PendingFuture &p_pf, XrInstance p_instance, XrSession p_session);
	void _emit_camera_started(int p_slot_index, bool p_success, int p_xr_result);

	Array _enumerate_cameras_bd(XrInstance p_instance);
	Array _enumerate_cameras_pico(XrInstance p_instance);
	Dictionary _inspect_single_camera_bd(XrInstance p_instance, XrCameraIdBD p_cam_id);
	Dictionary _inspect_single_camera_pico(XrInstance p_instance, XrCameraIdPICO p_cam_id);

	Dictionary _acquire_frame_for_slot(int p_slot_index);
	Dictionary _make_frame_dict(int p_width, int p_height, uint32_t p_stride, uint32_t p_bytes_per_pixel, uint32_t p_pixel_stride, uint32_t p_buffer_size, const uint8_t *p_buffer, XrTime p_capture_time, bool p_has_intrinsics, const XrVector2f &p_focal, const XrVector2f &p_principal, const XrVector2f &p_fov, bool p_has_extrinsics, const XrPosef &p_pose, int p_position, int p_slot_index);

	Dictionary _slot_diagnostics(int p_slot_index) const;
	void _set_error(const String &p_msg, XrResult p_result = XR_SUCCESS);
	void _set_slot_error(int p_slot_index, const String &p_msg, XrResult p_result = XR_SUCCESS);
};

VARIANT_ENUM_CAST(OpenXRBdCameraImageExtension::CameraPosition);
VARIANT_ENUM_CAST(OpenXRBdCameraImageExtension::CameraFacing);
VARIANT_ENUM_CAST(OpenXRBdCameraImageExtension::CameraType);
VARIANT_ENUM_CAST(OpenXRBdCameraImageExtension::CameraImageFormat);
