#include "openxr_bd_spatial_sensing_extension.h"

#include <godot_cpp/classes/mesh.hpp>
#include <godot_cpp/classes/open_xrapi_extension.hpp>
#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/color.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;

OpenXRBdSpatialSensingExtension *OpenXRBdSpatialSensingExtension::singleton = nullptr;

OpenXRBdSpatialSensingExtension *OpenXRBdSpatialSensingExtension::get_singleton() {
	if (singleton == nullptr) {
		singleton = memnew(OpenXRBdSpatialSensingExtension());
	}
	return singleton;
}

OpenXRBdSpatialSensingExtension::OpenXRBdSpatialSensingExtension() :
		OpenXRExtensionWrapper() {
	ERR_FAIL_COND_MSG(singleton != nullptr, "An OpenXRBdSpatialSensingExtension singleton already exists.");
	singleton = this;

	request_extensions[XR_EXT_FUTURE_EXTENSION_NAME] = &ext_future;
	request_extensions[XR_BD_SPATIAL_SENSING_EXTENSION_NAME] = &ext_spatial_sensing;
	request_extensions[XR_BD_SPATIAL_MESH_EXTENSION_NAME] = &ext_spatial_mesh;
	request_extensions[XR_BD_SPATIAL_SCENE_EXTENSION_NAME] = &ext_spatial_scene;
	request_extensions[XR_BD_SPATIAL_PLANE_EXTENSION_NAME] = &ext_spatial_plane;
	request_extensions[XR_BD_FUTURE_PROGRESS_EXTENSION_NAME] = &ext_future_progress;
}

OpenXRBdSpatialSensingExtension::~OpenXRBdSpatialSensingExtension() {
	// OpenXRAPI may already be torn down when wrappers are freed; never call OpenXR APIs here.
	pending_futures.clear();
	mesh_provider = XR_NULL_HANDLE;
	scene_provider = XR_NULL_HANDLE;
	plane_provider = XR_NULL_HANDLE;
	funcs_initialized = false;
	session_ready = false;
	if (singleton == this) {
		singleton = nullptr;
	}
}

void OpenXRBdSpatialSensingExtension::_bind_methods() {
	// Capabilities
	ClassDB::bind_method(D_METHOD("is_spatial_sensing_supported"), &OpenXRBdSpatialSensingExtension::is_spatial_sensing_supported);
	ClassDB::bind_method(D_METHOD("is_spatial_mesh_supported"), &OpenXRBdSpatialSensingExtension::is_spatial_mesh_supported);
	ClassDB::bind_method(D_METHOD("is_spatial_scene_supported"), &OpenXRBdSpatialSensingExtension::is_spatial_scene_supported);
	ClassDB::bind_method(D_METHOD("is_spatial_plane_supported"), &OpenXRBdSpatialSensingExtension::is_spatial_plane_supported);
	ClassDB::bind_method(D_METHOD("is_future_progress_supported"), &OpenXRBdSpatialSensingExtension::is_future_progress_supported);
	ClassDB::bind_method(D_METHOD("is_session_ready"), &OpenXRBdSpatialSensingExtension::is_session_ready);

	// Live Spatial Mesh
	ClassDB::bind_method(D_METHOD("start_spatial_mesh", "lod", "enable_semantics", "align_semantic_with_vertex"), &OpenXRBdSpatialSensingExtension::start_spatial_mesh, DEFVAL(LOD_MEDIUM), DEFVAL(true), DEFVAL(true));
	ClassDB::bind_method(D_METHOD("stop_spatial_mesh"), &OpenXRBdSpatialSensingExtension::stop_spatial_mesh);
	ClassDB::bind_method(D_METHOD("request_mesh_query"), &OpenXRBdSpatialSensingExtension::request_mesh_query);
	ClassDB::bind_method(D_METHOD("clear_mesh_cache"), &OpenXRBdSpatialSensingExtension::clear_mesh_cache);
	ClassDB::bind_method(D_METHOD("set_keep_out_of_range_blocks", "keep"), &OpenXRBdSpatialSensingExtension::set_keep_out_of_range_blocks);
	ClassDB::bind_method(D_METHOD("get_keep_out_of_range_blocks"), &OpenXRBdSpatialSensingExtension::get_keep_out_of_range_blocks);
	ClassDB::bind_method(D_METHOD("set_min_query_interval_ms", "ms"), &OpenXRBdSpatialSensingExtension::set_min_query_interval_ms);
	ClassDB::bind_method(D_METHOD("get_min_query_interval_ms"), &OpenXRBdSpatialSensingExtension::get_min_query_interval_ms);
	ClassDB::bind_method(D_METHOD("get_mesh_provider_state"), &OpenXRBdSpatialSensingExtension::get_mesh_provider_state);

	// Spatial Scene (Room Capture)
	ClassDB::bind_method(D_METHOD("start_spatial_scene"), &OpenXRBdSpatialSensingExtension::start_spatial_scene);
	ClassDB::bind_method(D_METHOD("stop_spatial_scene"), &OpenXRBdSpatialSensingExtension::stop_spatial_scene);
	ClassDB::bind_method(D_METHOD("request_scene_capture"), &OpenXRBdSpatialSensingExtension::request_scene_capture);
	ClassDB::bind_method(D_METHOD("request_scene_query", "semantic_filter"), &OpenXRBdSpatialSensingExtension::request_scene_query, DEFVAL(PackedInt32Array()));
	ClassDB::bind_method(D_METHOD("get_scene_provider_state"), &OpenXRBdSpatialSensingExtension::get_scene_provider_state);

	// Spatial Plane (XR_BD_spatial_plane)
	ClassDB::bind_method(D_METHOD("start_spatial_plane"), &OpenXRBdSpatialSensingExtension::start_spatial_plane);
	ClassDB::bind_method(D_METHOD("stop_spatial_plane"), &OpenXRBdSpatialSensingExtension::stop_spatial_plane);
	ClassDB::bind_method(D_METHOD("request_plane_query", "orientation_filter"), &OpenXRBdSpatialSensingExtension::request_plane_query, DEFVAL(-1));
	ClassDB::bind_method(D_METHOD("get_plane_provider_state"), &OpenXRBdSpatialSensingExtension::get_plane_provider_state);

	// Diagnostics & Helpers
	ClassDB::bind_method(D_METHOD("get_last_error"), &OpenXRBdSpatialSensingExtension::get_last_error);
	ClassDB::bind_method(D_METHOD("get_diagnostics"), &OpenXRBdSpatialSensingExtension::get_diagnostics);
	ClassDB::bind_method(D_METHOD("semantic_label_to_name", "label"), &OpenXRBdSpatialSensingExtension::semantic_label_to_name);

	// Enums
	BIND_ENUM_CONSTANT(LOD_COARSE);
	BIND_ENUM_CONSTANT(LOD_MEDIUM);
	BIND_ENUM_CONSTANT(LOD_FINE);

	BIND_ENUM_CONSTANT(STATE_INITIALIZED);
	BIND_ENUM_CONSTANT(STATE_RUNNING);
	BIND_ENUM_CONSTANT(STATE_STOPPED);

	BIND_ENUM_CONSTANT(PLANE_ORIENTATION_HORIZONTAL_UPWARD);
	BIND_ENUM_CONSTANT(PLANE_ORIENTATION_HORIZONTAL_DOWNWARD);
	BIND_ENUM_CONSTANT(PLANE_ORIENTATION_VERTICAL);
	BIND_ENUM_CONSTANT(PLANE_ORIENTATION_ARBITRARY);

	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_UNKNOWN);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_FLOOR);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_CEILING);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_WALL);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_DOOR);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_WINDOW);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_OPENING);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_TABLE);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_SOFA);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_CHAIR);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_HUMAN);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_BEAM);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_COLUMN);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_CURTAIN);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_CABINET);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_BED);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_PLANT);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_SCREEN);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_VIRTUAL_WALL);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_REFRIGERATOR);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_WASHING_MACHINE);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_AIR_CONDITIONER);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_LAMP);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_WALL_ART);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_STAIRWAY);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_KEYBOARD);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_MOUSE);
	BIND_ENUM_CONSTANT(SEMANTIC_LABEL_LAPTOP);

	// Signals
	ADD_SIGNAL(MethodInfo("session_ready"));
	ADD_SIGNAL(MethodInfo("provider_started", PropertyInfo(Variant::STRING, "provider_kind"), PropertyInfo(Variant::BOOL, "success"), PropertyInfo(Variant::INT, "xr_result")));
	ADD_SIGNAL(MethodInfo("provider_state_changed", PropertyInfo(Variant::STRING, "provider_kind"), PropertyInfo(Variant::INT, "new_state")));
	ADD_SIGNAL(MethodInfo("async_operation_progress", PropertyInfo(Variant::STRING, "operation"), PropertyInfo(Variant::INT, "progress")));

	ADD_SIGNAL(MethodInfo("mesh_block_updated", PropertyInfo(Variant::STRING, "uuid"), PropertyInfo(Variant::DICTIONARY, "block_data")));
	ADD_SIGNAL(MethodInfo("mesh_block_removed", PropertyInfo(Variant::STRING, "uuid")));
	ADD_SIGNAL(MethodInfo("mesh_snapshot_completed", PropertyInfo(Variant::INT, "total_blocks"), PropertyInfo(Variant::INT, "updated_blocks"), PropertyInfo(Variant::INT, "removed_blocks")));

	ADD_SIGNAL(MethodInfo("scene_capture_completed", PropertyInfo(Variant::BOOL, "success"), PropertyInfo(Variant::INT, "xr_result")));
	ADD_SIGNAL(MethodInfo("scene_entity_updated", PropertyInfo(Variant::STRING, "uuid"), PropertyInfo(Variant::DICTIONARY, "entity_data")));
	ADD_SIGNAL(MethodInfo("scene_entity_removed", PropertyInfo(Variant::STRING, "uuid")));

	ADD_SIGNAL(MethodInfo("plane_entity_updated", PropertyInfo(Variant::STRING, "uuid"), PropertyInfo(Variant::DICTIONARY, "plane_data")));
	ADD_SIGNAL(MethodInfo("plane_entity_removed", PropertyInfo(Variant::STRING, "uuid")));
}

Dictionary OpenXRBdSpatialSensingExtension::_get_requested_extensions(uint64_t p_xr_version) {
	Dictionary result;
	for (const KeyValue<String, bool *> &ext : request_extensions) {
		result[ext.key] = (Variant) reinterpret_cast<uint64_t>(ext.value);
	}
	return result;
}

uint64_t OpenXRBdSpatialSensingExtension::_set_system_properties_and_get_next_pointer(void *p_next_pointer) {
	void *next = p_next_pointer;

	if (ext_spatial_sensing) {
		sensing_props.type = XR_TYPE_SYSTEM_SPATIAL_SENSING_PROPERTIES_BD;
		sensing_props.next = next;
		sensing_props.supportsSpatialSensing = XR_FALSE;
		next = &sensing_props;
	}
	if (ext_spatial_mesh) {
		mesh_props.type = XR_TYPE_SYSTEM_SPATIAL_MESH_PROPERTIES_BD;
		mesh_props.next = next;
		mesh_props.supportsSpatialMesh = XR_FALSE;
		next = &mesh_props;
	}
	if (ext_spatial_scene) {
		scene_props.type = XR_TYPE_SYSTEM_SPATIAL_SCENE_PROPERTIES_BD;
		scene_props.next = next;
		scene_props.supportsSpatialScene = XR_FALSE;
		next = &scene_props;
	}
	if (ext_spatial_plane) {
		plane_props.type = XR_TYPE_SYSTEM_SPATIAL_PLANE_PROPERTIES_BD;
		plane_props.next = next;
		plane_props.supportsSpatialPlane = XR_FALSE;
		next = &plane_props;
	}

	return reinterpret_cast<uint64_t>(next);
}

void OpenXRBdSpatialSensingExtension::_on_instance_created(uint64_t p_instance) {
	funcs_initialized = false;
	if (!ext_spatial_sensing || !ext_future) {
		return;
	}

	if (!_initialize_bd_functions()) {
		_set_error("Failed to resolve XR_BD_spatial_sensing / XR_EXT_future function pointers.");
		funcs_initialized = false;
		return;
	}

	funcs_initialized = true;
}

void OpenXRBdSpatialSensingExtension::_on_instance_destroyed() {
	_destroy_all_providers();
	_cancel_all_futures();
	ext_future = false;
	ext_spatial_sensing = false;
	ext_spatial_mesh = false;
	ext_spatial_scene = false;
	ext_spatial_plane = false;
	ext_future_progress = false;
	funcs_initialized = false;
	session_ready = false;
}

void OpenXRBdSpatialSensingExtension::_on_session_created(uint64_t p_session) {
	// Session handle is available; providers are started once OpenXR reaches READY.
}

void OpenXRBdSpatialSensingExtension::_on_session_destroyed() {
	session_ready = false;
	_cancel_all_futures();
	_destroy_all_providers();
}

void OpenXRBdSpatialSensingExtension::_on_state_ready() {
	session_ready = true;
	emit_signal("session_ready");
}

void OpenXRBdSpatialSensingExtension::_on_state_stopping() {
	session_ready = false;
}

bool OpenXRBdSpatialSensingExtension::_on_event_polled(const void *p_event) {
	if (p_event == nullptr) {
		return false;
	}

	const XrEventDataBuffer *buf = static_cast<const XrEventDataBuffer *>(p_event);
	if (buf->type == XR_TYPE_EVENT_DATA_SENSE_DATA_PROVIDER_STATE_CHANGED_BD) {
		const auto *ev = reinterpret_cast<const XrEventDataSenseDataProviderStateChangedBD *>(p_event);
		String kind = "unknown";
		if (ev->provider == mesh_provider) {
			mesh_provider_state = (int)ev->newState;
			kind = "mesh";
		} else if (ev->provider == scene_provider) {
			scene_provider_state = (int)ev->newState;
			kind = "scene";
		} else if (ev->provider == plane_provider) {
			plane_provider_state = (int)ev->newState;
			kind = "plane";
		}
		emit_signal("provider_state_changed", kind, (int)ev->newState);
		return true;
	}

	if (buf->type == XR_TYPE_EVENT_DATA_SENSE_DATA_UPDATED_BD) {
		const auto *ev = reinterpret_cast<const XrEventDataSenseDataUpdatedBD *>(p_event);
		if (ev->provider == mesh_provider) {
			mesh_dirty = true;
		} else if (ev->provider == scene_provider) {
			scene_dirty = true;
		} else if (ev->provider == plane_provider) {
			plane_dirty = true;
		}
		return true;
	}

	return false;
}

void OpenXRBdSpatialSensingExtension::_on_process() {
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

	// Poll all active OpenXR futures (reversed loop for swap-free erase).
	for (int64_t i = (int64_t)pending_futures.size() - 1; i >= 0; --i) {
		PendingFuture pf = pending_futures[i];

		XrFuturePollInfoEXT poll_info{};
		poll_info.type = XR_TYPE_FUTURE_POLL_INFO_EXT;
		poll_info.next = nullptr;
		poll_info.future = pf.future;

		XrFuturePollResultProgressBD progress_info{};
		progress_info.type = XR_TYPE_FUTURE_POLL_RESULT_PROGRESS_BD;
		progress_info.next = nullptr;

		XrFuturePollResultEXT poll_result{};
		poll_result.type = XR_TYPE_FUTURE_POLL_RESULT_EXT;
		poll_result.next = ext_future_progress ? &progress_info : nullptr;

		XrResult res = xrPollFutureEXT(instance, &poll_info, &poll_result);
		if (XR_FAILED(res)) {
			_set_error("xrPollFutureEXT failed", res);
			pending_futures.remove_at(i);
			continue;
		}

		if (ext_future_progress && progress_info.isSupported == XR_TRUE && progress_info.progressPercentage != pf.last_progress) {
			pending_futures[i].last_progress = progress_info.progressPercentage;
			String op_name = "sensing";
			if (pf.kind == FUTURE_START_MESH || pf.kind == FUTURE_QUERY_MESH) {
				op_name = "mesh";
			} else if (pf.kind == FUTURE_CAPTURE_SCENE) {
				op_name = "scene_capture";
			} else if (pf.kind == FUTURE_START_SCENE || pf.kind == FUTURE_QUERY_SCENE) {
				op_name = "scene";
			} else if (pf.kind == FUTURE_START_PLANE || pf.kind == FUTURE_QUERY_PLANE) {
				op_name = "plane";
			}
			emit_signal("async_operation_progress", op_name, (int)progress_info.progressPercentage);
		}

		if (poll_result.state == XR_FUTURE_STATE_READY_EXT) {
			pending_futures.remove_at(i);
			_complete_future(pf);
		}
	}

	if (!session_ready) {
		return;
	}

	// Throttled event-driven snapshot queries.
	uint64_t now_msec = Time::get_singleton()->get_ticks_msec();

	if (mesh_dirty && mesh_provider != XR_NULL_HANDLE && mesh_provider_state == STATE_RUNNING && !_has_pending_future(FUTURE_QUERY_MESH)) {
		if (now_msec - last_mesh_query_msec >= (uint64_t)min_query_interval_ms) {
			mesh_dirty = false;
			request_mesh_query();
		}
	}

	if (scene_dirty && scene_provider != XR_NULL_HANDLE && scene_provider_state == STATE_RUNNING && !_has_pending_future(FUTURE_QUERY_SCENE)) {
		if (now_msec - last_scene_query_msec >= (uint64_t)min_query_interval_ms) {
			scene_dirty = false;
			request_scene_query();
		}
	}

	if (plane_dirty && plane_provider != XR_NULL_HANDLE && plane_provider_state == STATE_RUNNING && !_has_pending_future(FUTURE_QUERY_PLANE)) {
		if (now_msec - last_plane_query_msec >= (uint64_t)min_query_interval_ms) {
			plane_dirty = false;
			request_plane_query();
		}
	}
}

bool OpenXRBdSpatialSensingExtension::_initialize_bd_functions() {
	GDEXTENSION_INIT_XR_FUNC_V(xrPollFutureEXT);
	GDEXTENSION_INIT_XR_FUNC_OPT(xrCancelFutureEXT);

	GDEXTENSION_INIT_XR_FUNC_V(xrCreateSenseDataProviderBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrStartSenseDataProviderAsyncBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrStartSenseDataProviderCompleteBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetSenseDataProviderStateBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrQuerySenseDataAsyncBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrQuerySenseDataCompleteBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroySenseDataSnapshotBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetQueriedSenseDataBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrEnumerateSpatialEntityComponentTypesBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetSpatialEntityUuidBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrGetSpatialEntityComponentDataBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrStopSenseDataProviderBD);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroySenseDataProviderBD);

	if (ext_spatial_scene) {
		GDEXTENSION_INIT_XR_FUNC_OPT(xrCaptureSceneAsyncBD);
		GDEXTENSION_INIT_XR_FUNC_OPT(xrCaptureSceneCompleteBD);
	}

	return true;
}

bool OpenXRBdSpatialSensingExtension::is_spatial_sensing_supported() const {
	return funcs_initialized && ext_spatial_sensing && sensing_props.supportsSpatialSensing == XR_TRUE;
}

bool OpenXRBdSpatialSensingExtension::is_spatial_mesh_supported() const {
	return is_spatial_sensing_supported() && ext_spatial_mesh && mesh_props.supportsSpatialMesh == XR_TRUE;
}

bool OpenXRBdSpatialSensingExtension::is_spatial_scene_supported() const {
	return is_spatial_sensing_supported() && ext_spatial_scene && scene_props.supportsSpatialScene == XR_TRUE;
}

bool OpenXRBdSpatialSensingExtension::is_spatial_plane_supported() const {
	return is_spatial_sensing_supported() && ext_spatial_plane && plane_props.supportsSpatialPlane == XR_TRUE;
}

bool OpenXRBdSpatialSensingExtension::is_future_progress_supported() const {
	return ext_future_progress;
}

bool OpenXRBdSpatialSensingExtension::is_session_ready() const {
	return session_ready;
}

bool OpenXRBdSpatialSensingExtension::start_spatial_mesh(int p_lod, bool p_enable_semantics, bool p_align_semantic_with_vertex) {
	if (!is_spatial_mesh_supported()) {
		_set_error("XR_BD_spatial_mesh is not supported on this runtime/device.");
		return false;
	}
	if (!session_ready) {
		_set_error("OpenXR session is not ready yet.");
		return false;
	}

	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null()) {
		return false;
	}
	XrSession session = (XrSession)api->get_session();
	if (session == XR_NULL_HANDLE) {
		_set_error("Invalid OpenXR session handle.");
		return false;
	}

	// Recreate provider cleanly if already allocated so new LOD/flags take effect.
	if (mesh_provider != XR_NULL_HANDLE) {
		stop_spatial_mesh();
		xrDestroySenseDataProviderBD(mesh_provider);
		mesh_provider = XR_NULL_HANDLE;
		mesh_provider_state = STATE_STOPPED;
	}

	int clamped_lod = CLAMP(p_lod, (int)LOD_COARSE, (int)LOD_FINE);
	XrSpatialMeshConfigFlagsBD config_flags = 0;
	if (p_enable_semantics) {
		config_flags |= XR_SPATIAL_MESH_CONFIG_SEMANTIC_BIT_BD;
		if (p_align_semantic_with_vertex) {
			config_flags |= XR_SPATIAL_MESH_CONFIG_ALIGN_SEMANTIC_WITH_VERTEX_BIT_BD;
		}
	}

	XrSenseDataProviderCreateInfoSpatialMeshBD mesh_create_info{};
	mesh_create_info.type = XR_TYPE_SENSE_DATA_PROVIDER_CREATE_INFO_SPATIAL_MESH_BD;
	mesh_create_info.next = nullptr;
	mesh_create_info.configFlags = config_flags;
	mesh_create_info.lod = (XrSpatialMeshLodBD)clamped_lod;

	XrSenseDataProviderCreateInfoBD create_info{};
	create_info.type = XR_TYPE_SENSE_DATA_PROVIDER_CREATE_INFO_BD;
	create_info.next = &mesh_create_info;
	create_info.providerType = XR_SENSE_DATA_PROVIDER_TYPE_MESH_BD;

	XrResult res = xrCreateSenseDataProviderBD(session, &create_info, &mesh_provider);
	if (XR_FAILED(res) || mesh_provider == XR_NULL_HANDLE) {
		_set_error("xrCreateSenseDataProviderBD (MESH) failed", res);
		mesh_provider = XR_NULL_HANDLE;
		return false;
	}

	mesh_provider_state = STATE_INITIALIZED;
	return _start_provider(mesh_provider, FUTURE_START_MESH, "mesh");
}

void OpenXRBdSpatialSensingExtension::stop_spatial_mesh() {
	mesh_dirty = false;
	last_error = "";
	// A live query future may still be in flight when a scan freezes or the
	// provider is recreated. Cancel and drop it *before* stopping the provider;
	// otherwise the runtime later returns XR_ERROR_RUNTIME_FAILURE from
	// xrQuerySenseDataCompleteBD on a dead provider.
	_cancel_pending_futures_for_provider(mesh_provider, true, false, false);
	if (mesh_provider != XR_NULL_HANDLE && funcs_initialized) {
		xrStopSenseDataProviderBD(mesh_provider);
		mesh_provider_state = STATE_STOPPED;
	}
}

bool OpenXRBdSpatialSensingExtension::request_mesh_query() {
	if (mesh_provider == XR_NULL_HANDLE || mesh_provider_state != STATE_RUNNING || _has_pending_future(FUTURE_QUERY_MESH)) {
		return false;
	}

	XrSenseDataQueryInfoBD query_info{};
	query_info.type = XR_TYPE_SENSE_DATA_QUERY_INFO_BD;
	query_info.next = nullptr;

	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	XrResult res = xrQuerySenseDataAsyncBD(mesh_provider, &query_info, &future);
	if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
		_set_error("xrQuerySenseDataAsyncBD (MESH) failed", res);
		return false;
	}

	last_mesh_query_msec = Time::get_singleton()->get_ticks_msec();
	pending_futures.push_back({ future, FUTURE_QUERY_MESH, mesh_provider, 0 });
	return true;
}

void OpenXRBdSpatialSensingExtension::clear_mesh_cache() {
	known_mesh_update_times.clear();
}

void OpenXRBdSpatialSensingExtension::set_keep_out_of_range_blocks(bool p_keep) {
	keep_out_of_range_blocks = p_keep;
}

bool OpenXRBdSpatialSensingExtension::get_keep_out_of_range_blocks() const {
	return keep_out_of_range_blocks;
}

void OpenXRBdSpatialSensingExtension::set_min_query_interval_ms(int p_ms) {
	min_query_interval_ms = MAX(16, p_ms);
}

int OpenXRBdSpatialSensingExtension::get_min_query_interval_ms() const {
	return min_query_interval_ms;
}

int OpenXRBdSpatialSensingExtension::get_mesh_provider_state() const {
	return mesh_provider_state;
}

bool OpenXRBdSpatialSensingExtension::start_spatial_scene() {
	if (!is_spatial_scene_supported() || !session_ready) {
		_set_error("XR_BD_spatial_scene not supported or session not ready.");
		return false;
	}
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null()) {
		return false;
	}
	XrSession session = (XrSession)api->get_session();
	if (session == XR_NULL_HANDLE) {
		_set_error("Invalid OpenXR session handle.");
		return false;
	}
	if (scene_provider == XR_NULL_HANDLE) {
		XrSenseDataProviderCreateInfoBD create_info{};
		create_info.type = XR_TYPE_SENSE_DATA_PROVIDER_CREATE_INFO_BD;
		create_info.next = nullptr;
		create_info.providerType = XR_SENSE_DATA_PROVIDER_TYPE_SCENE_BD;

		XrResult res = xrCreateSenseDataProviderBD(session, &create_info, &scene_provider);
		if (XR_FAILED(res) || scene_provider == XR_NULL_HANDLE) {
			_set_error("xrCreateSenseDataProviderBD (SCENE) failed", res);
			scene_provider = XR_NULL_HANDLE;
			return false;
		}
		scene_provider_state = STATE_INITIALIZED;
	}
	return _start_provider(scene_provider, FUTURE_START_SCENE, "scene");
}

void OpenXRBdSpatialSensingExtension::stop_spatial_scene() {
	scene_dirty = false;
	_cancel_pending_futures_for_provider(scene_provider, false, true, false);
	if (scene_provider != XR_NULL_HANDLE && funcs_initialized) {
		xrStopSenseDataProviderBD(scene_provider);
		scene_provider_state = STATE_STOPPED;
	}
}

bool OpenXRBdSpatialSensingExtension::request_scene_capture() {
	if (!is_spatial_scene_supported() || !xrCaptureSceneAsyncBD_ptr || !xrCaptureSceneCompleteBD_ptr) {
		_set_error("xrCaptureSceneAsyncBD unavailable.");
		return false;
	}
	if (scene_provider == XR_NULL_HANDLE) {
		_set_error("Start spatial scene provider before calling request_scene_capture().");
		return false;
	}
	if (_has_pending_future(FUTURE_CAPTURE_SCENE)) {
		return false;
	}

	XrSceneCaptureInfoBD info{};
	info.type = XR_TYPE_SCENE_CAPTURE_INFO_BD;
	info.next = nullptr;

	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	XrResult res = xrCaptureSceneAsyncBD(scene_provider, &info, &future);
	if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
		_set_error("xrCaptureSceneAsyncBD failed", res);
		return false;
	}

	pending_futures.push_back({ future, FUTURE_CAPTURE_SCENE, scene_provider, 0 });
	return true;
}

bool OpenXRBdSpatialSensingExtension::request_scene_query(const PackedInt32Array &p_semantic_filter) {
	if (scene_provider == XR_NULL_HANDLE || scene_provider_state != STATE_RUNNING || _has_pending_future(FUTURE_QUERY_SCENE)) {
		return false;
	}

	LocalVector<XrSemanticLabelBD> filter_labels;
	XrSenseDataFilterSemanticBD semantic_filter{};
	semantic_filter.type = XR_TYPE_SENSE_DATA_FILTER_SEMANTIC_BD;
	semantic_filter.next = nullptr;

	XrSenseDataQueryInfoBD query_info{};
	query_info.type = XR_TYPE_SENSE_DATA_QUERY_INFO_BD;
	query_info.next = nullptr;

	if (p_semantic_filter.size() > 0) {
		filter_labels.resize(p_semantic_filter.size());
		for (int i = 0; i < p_semantic_filter.size(); ++i) {
			filter_labels[i] = (XrSemanticLabelBD)p_semantic_filter[i];
		}
		semantic_filter.labelCount = (uint32_t)filter_labels.size();
		semantic_filter.labels = filter_labels.ptr();
		query_info.next = &semantic_filter;
	}

	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	XrResult res = xrQuerySenseDataAsyncBD(scene_provider, &query_info, &future);
	if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
		_set_error("xrQuerySenseDataAsyncBD (SCENE) failed", res);
		return false;
	}

	last_scene_query_msec = Time::get_singleton()->get_ticks_msec();
	pending_futures.push_back({ future, FUTURE_QUERY_SCENE, scene_provider, 0 });
	return true;
}

int OpenXRBdSpatialSensingExtension::get_scene_provider_state() const {
	return scene_provider_state;
}

bool OpenXRBdSpatialSensingExtension::start_spatial_plane() {
	if (!is_spatial_plane_supported() || !session_ready) {
		_set_error("XR_BD_spatial_plane not supported or session not ready.");
		return false;
	}
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null()) {
		return false;
	}
	XrSession session = (XrSession)api->get_session();
	if (session == XR_NULL_HANDLE) {
		_set_error("Invalid OpenXR session handle.");
		return false;
	}
	if (plane_provider == XR_NULL_HANDLE) {
		XrSenseDataProviderCreateInfoBD create_info{};
		create_info.type = XR_TYPE_SENSE_DATA_PROVIDER_CREATE_INFO_BD;
		create_info.next = nullptr;
		create_info.providerType = XR_SENSE_DATA_PROVIDER_TYPE_PLANE_BD;

		XrResult res = xrCreateSenseDataProviderBD(session, &create_info, &plane_provider);
		if (XR_FAILED(res) || plane_provider == XR_NULL_HANDLE) {
			_set_error("xrCreateSenseDataProviderBD (PLANE) failed", res);
			plane_provider = XR_NULL_HANDLE;
			return false;
		}
		plane_provider_state = STATE_INITIALIZED;
	}
	return _start_provider(plane_provider, FUTURE_START_PLANE, "plane");
}

void OpenXRBdSpatialSensingExtension::stop_spatial_plane() {
	plane_dirty = false;
	_cancel_pending_futures_for_provider(plane_provider, false, false, true);
	if (plane_provider != XR_NULL_HANDLE && funcs_initialized) {
		xrStopSenseDataProviderBD(plane_provider);
		plane_provider_state = STATE_STOPPED;
	}
}

bool OpenXRBdSpatialSensingExtension::request_plane_query(int p_orientation_filter) {
	if (plane_provider == XR_NULL_HANDLE || plane_provider_state != STATE_RUNNING || _has_pending_future(FUTURE_QUERY_PLANE)) {
		return false;
	}

	XrPlaneOrientationBD orientation_val = (XrPlaneOrientationBD)p_orientation_filter;
	XrSenseDataFilterPlaneOrientationBD orient_filter{};
	orient_filter.type = XR_TYPE_SENSE_DATA_FILTER_PLANE_ORIENTATION_BD;
	orient_filter.next = nullptr;
	orient_filter.orientationCount = 1;
	orient_filter.orientations = &orientation_val;

	XrSenseDataQueryInfoBD query_info{};
	query_info.type = XR_TYPE_SENSE_DATA_QUERY_INFO_BD;
	query_info.next = (p_orientation_filter >= 0) ? &orient_filter : nullptr;

	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	XrResult res = xrQuerySenseDataAsyncBD(plane_provider, &query_info, &future);
	if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
		_set_error("xrQuerySenseDataAsyncBD (PLANE) failed", res);
		return false;
	}

	last_plane_query_msec = Time::get_singleton()->get_ticks_msec();
	pending_futures.push_back({ future, FUTURE_QUERY_PLANE, plane_provider, 0 });
	return true;
}

int OpenXRBdSpatialSensingExtension::get_plane_provider_state() const {
	return plane_provider_state;
}

String OpenXRBdSpatialSensingExtension::get_last_error() const {
	return last_error;
}

Dictionary OpenXRBdSpatialSensingExtension::get_diagnostics() const {
	Dictionary d;
	d["ext_future"] = ext_future;
	d["ext_spatial_sensing"] = ext_spatial_sensing;
	d["ext_spatial_mesh"] = ext_spatial_mesh;
	d["ext_spatial_scene"] = ext_spatial_scene;
	d["ext_spatial_plane"] = ext_spatial_plane;
	d["ext_future_progress"] = ext_future_progress;
	d["supports_sensing"] = is_spatial_sensing_supported();
	d["supports_mesh"] = is_spatial_mesh_supported();
	d["supports_scene"] = is_spatial_scene_supported();
	d["supports_plane"] = is_spatial_plane_supported();
	d["session_ready"] = session_ready;
	d["mesh_provider_state"] = mesh_provider_state;
	d["scene_provider_state"] = scene_provider_state;
	d["plane_provider_state"] = plane_provider_state;
	d["cached_mesh_blocks"] = (int)known_mesh_update_times.size();
	d["total_mesh_queries"] = total_mesh_queries;
	d["total_mesh_blocks_updated"] = total_mesh_blocks_updated;
	d["last_error"] = last_error;
	return d;
}

String OpenXRBdSpatialSensingExtension::semantic_label_to_name(int p_label) const {
	return pico_xr_util::xr_semantic_label_to_name((XrSemanticLabelBD)p_label);
}

bool OpenXRBdSpatialSensingExtension::_start_provider(XrSenseDataProviderBD p_provider, FutureKind p_start_kind, const String &p_label) {
	if (_has_pending_future(p_start_kind)) {
		return true;
	}

	XrSenseDataProviderStartInfoBD start_info{};
	start_info.type = XR_TYPE_SENSE_DATA_PROVIDER_START_INFO_BD;
	start_info.next = nullptr;

	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	XrResult res = xrStartSenseDataProviderAsyncBD(p_provider, &start_info, &future);
	if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
		_set_error("xrStartSenseDataProviderAsyncBD (" + p_label + ") failed", res);
		return false;
	}

	pending_futures.push_back({ future, p_start_kind, p_provider, 0 });
	return true;
}

void OpenXRBdSpatialSensingExtension::_complete_future(const PendingFuture &p_pf) {
	XrSession session = (XrSession)get_openxr_api()->get_session();

	if (p_pf.kind == FUTURE_START_MESH || p_pf.kind == FUTURE_START_SCENE || p_pf.kind == FUTURE_START_PLANE) {
		XrFutureCompletionEXT completion{};
		completion.type = XR_TYPE_FUTURE_COMPLETION_EXT;
		completion.next = nullptr;

		XrResult res = xrStartSenseDataProviderCompleteBD(session, p_pf.future, &completion);
		String kind_str = (p_pf.kind == FUTURE_START_MESH) ? "mesh" : ((p_pf.kind == FUTURE_START_SCENE) ? "scene" : "plane");

		if (XR_FAILED(res) || XR_FAILED(completion.futureResult)) {
			XrResult code = XR_FAILED(res) ? res : completion.futureResult;
			String msg = "Start provider (" + kind_str + ") failed";
			if (code == XR_ERROR_PERMISSION_INSUFFICIENT) {
				msg = "Missing com.picovr.permission.SPATIAL_DATA permission when starting " + kind_str;
			}
			_set_error(msg, code);
			emit_signal("provider_started", kind_str, false, (int)code);
			return;
		}

		if (p_pf.kind == FUTURE_START_MESH) {
			mesh_provider_state = STATE_RUNNING;
			request_mesh_query();
		} else if (p_pf.kind == FUTURE_START_SCENE) {
			scene_provider_state = STATE_RUNNING;
			request_scene_query();
		} else {
			plane_provider_state = STATE_RUNNING;
			request_plane_query();
		}

		last_error = "";
		emit_signal("provider_started", kind_str, true, (int)XR_SUCCESS);
		return;
	}

	if (p_pf.kind == FUTURE_CAPTURE_SCENE) {
		XrFutureCompletionEXT completion{};
		completion.type = XR_TYPE_FUTURE_COMPLETION_EXT;
		completion.next = nullptr;

		XrResult res = xrCaptureSceneCompleteBD(p_pf.provider, p_pf.future, &completion);
		XrResult code = XR_FAILED(res) ? res : completion.futureResult;
		bool ok = XR_SUCCEEDED(code);
		if (!ok) {
			_set_error("xrCaptureSceneCompleteBD failed", code);
		} else {
			scene_dirty = true;
		}
		emit_signal("scene_capture_completed", ok, (int)code);
		return;
	}

	// Query completions (mesh / scene / plane)
	XrSenseDataQueryCompletionBD completion{};
	completion.type = XR_TYPE_SENSE_DATA_QUERY_COMPLETION_BD;
	completion.next = nullptr;
	completion.snapshot = XR_NULL_HANDLE;

		XrResult res = xrQuerySenseDataCompleteBD(p_pf.provider, p_pf.future, &completion);
	if (XR_FAILED(res) || XR_FAILED(completion.futureResult)) {
		XrResult code = XR_FAILED(res) ? res : completion.futureResult;
		// A provider that was stopped/recreated while its query future was in
		// flight can complete with XR_ERROR_RUNTIME_FAILURE. That is a stale
		// future, not a permanent provider failure: drop it quietly and leave
		// the cached/snapshot mesh usable.
		bool provider_still_running =
				(p_pf.kind == FUTURE_QUERY_MESH && mesh_provider_state == STATE_RUNNING) ||
				((p_pf.kind == FUTURE_QUERY_SCENE || p_pf.kind == FUTURE_CAPTURE_SCENE) && scene_provider_state == STATE_RUNNING) ||
				(p_pf.kind == FUTURE_QUERY_PLANE && plane_provider_state == STATE_RUNNING);
		if (provider_still_running) {
			_set_error("xrQuerySenseDataCompleteBD failed", code);
			if (p_pf.kind == FUTURE_QUERY_MESH) {
				mesh_dirty = true;
			} else if (p_pf.kind == FUTURE_QUERY_SCENE || p_pf.kind == FUTURE_CAPTURE_SCENE) {
				scene_dirty = true;
			} else if (p_pf.kind == FUTURE_QUERY_PLANE) {
				plane_dirty = true;
			}
		}
		if (completion.snapshot != XR_NULL_HANDLE) {
			xrDestroySenseDataSnapshotBD(completion.snapshot);
		}
		return;
	}

	if (completion.snapshot == XR_NULL_HANDLE) {
		return;
	}

	if (p_pf.kind == FUTURE_QUERY_MESH) {
		last_error = "";
		_process_mesh_snapshot(completion.snapshot);
	} else if (p_pf.kind == FUTURE_QUERY_SCENE) {
		last_error = "";
		_process_generic_entity_snapshot(completion.snapshot, true);
	} else if (p_pf.kind == FUTURE_QUERY_PLANE) {
		last_error = "";
		_process_generic_entity_snapshot(completion.snapshot, false);
	}

	// Always release snapshot to prevent XR_ERROR_LIMIT_REACHED.
	xrDestroySenseDataSnapshotBD(completion.snapshot);
}

void OpenXRBdSpatialSensingExtension::_process_mesh_snapshot(XrSenseDataSnapshotBD p_snapshot) {
	total_mesh_queries += 1;

	XrQueriedSenseDataGetInfoBD get_info{};
	get_info.type = XR_TYPE_QUERIED_SENSE_DATA_GET_INFO_BD;
	get_info.next = nullptr;

	XrQueriedSenseDataBD queried{};
	queried.type = XR_TYPE_QUERIED_SENSE_DATA_BD;
	queried.next = nullptr;
	queried.stateCapacityInput = 0;
	queried.stateCountOutput = 0;
	queried.states = nullptr;

	XrResult res = xrGetQueriedSenseDataBD(p_snapshot, &get_info, &queried);
	if (XR_FAILED(res)) {
		_set_error("xrGetQueriedSenseDataBD count (MESH) failed", res);
		return;
	}

	LocalVector<XrSpatialEntityStateBD> states;
	if (queried.stateCountOutput > 0) {
		states.resize(queried.stateCountOutput);
		for (uint32_t i = 0; i < queried.stateCountOutput; ++i) {
			states[i] = {};
			states[i].type = XR_TYPE_SPATIAL_ENTITY_STATE_BD;
			states[i].next = nullptr;
		}
		queried.stateCapacityInput = queried.stateCountOutput;
		queried.states = states.ptr();

		res = xrGetQueriedSenseDataBD(p_snapshot, &get_info, &queried);
		if (XR_FAILED(res)) {
			_set_error("xrGetQueriedSenseDataBD data (MESH) failed", res);
			return;
		}
	}

	HashMap<String, bool> seen_uuids;
	int updated_count = 0;

	for (uint32_t i = 0; i < queried.stateCountOutput; ++i) {
		const XrSpatialEntityStateBD &st = states[i];
		String uuid = pico_xr_util::xruuid_to_string(st.uuid);
		if (uuid.is_empty()) {
			uuid = "entity_" + String::num_uint64((uint64_t)st.entityId);
		}
		seen_uuids[uuid] = true;

		const int64_t *prev_time = known_mesh_update_times.getptr(uuid);
		if (prev_time != nullptr && *prev_time == (int64_t)st.lastUpdateTime) {
			continue;
		}

		LocalVector<XrSpatialEntityComponentTypeBD> comp_types;
		if (!_read_entity_components(p_snapshot, st.entityId, comp_types)) {
			continue;
		}

		bool has_location = false;
		bool has_mesh = false;
		bool has_semantics = false;
		bool has_bbox3d = false;
		for (uint32_t c = 0; c < comp_types.size(); ++c) {
			switch (comp_types[c]) {
				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_LOCATION_BD:
					has_location = true;
					break;
				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_TRIANGLE_MESH_BD:
					has_mesh = true;
					break;
				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_SEMANTIC_BD:
					has_semantics = true;
					break;
				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_BOUNDING_BOX_3D_BD:
					has_bbox3d = true;
					break;
				default:
					break;
			}
		}

		if (!has_mesh) {
			continue;
		}

		Transform3D block_transform;
		int64_t location_flags = 0;
		if (has_location) {
			_read_entity_location(p_snapshot, st.entityId, block_transform, location_flags);
		}

		LocalVector<XrVector3f> xr_vertices;
		LocalVector<uint16_t> xr_indices;
		if (!_read_entity_triangle_mesh(p_snapshot, st.entityId, xr_vertices, xr_indices)) {
			continue;
		}
		if (xr_vertices.size() == 0 || xr_indices.size() < 3) {
			continue;
		}

		LocalVector<XrSemanticLabelBD> xr_semantics;
		if (has_semantics) {
			_read_entity_semantics(p_snapshot, st.entityId, xr_semantics);
		}

		PackedVector3Array collision_faces;
		String semantic_alignment;
		int dominant_label = (int)XR_SEMANTIC_LABEL_UNKNOWN_BD;
		PackedInt32Array unique_labels;

		Ref<ArrayMesh> array_mesh = _build_godot_mesh_and_faces(
				xr_vertices,
				xr_indices,
				xr_semantics,
				collision_faces,
				semantic_alignment,
				dominant_label,
				unique_labels);

		if (array_mesh.is_null()) {
			continue;
		}

		Dictionary block_data;
		block_data["uuid"] = uuid;
		block_data["last_update_time"] = (int64_t)st.lastUpdateTime;
		block_data["transform"] = block_transform;
		block_data["location_flags"] = location_flags;
		block_data["mesh"] = array_mesh;
		block_data["collision_faces"] = collision_faces;
		block_data["vertex_count"] = (int)xr_vertices.size();
		block_data["triangle_count"] = (int)(xr_indices.size() / 3);
		block_data["semantic_labels"] = unique_labels;
		block_data["semantic_alignment"] = semantic_alignment;
		block_data["dominant_semantic_label"] = dominant_label;
		block_data["dominant_semantic_name"] = pico_xr_util::xr_semantic_label_to_name((XrSemanticLabelBD)dominant_label);

		if (has_bbox3d) {
			Transform3D box_center;
			Vector3 box_extents;
			if (_read_entity_bbox3d(p_snapshot, st.entityId, box_center, box_extents)) {
				block_data["bounding_box_center"] = box_center;
				block_data["bounding_box_extents"] = box_extents;
			}
		}

		known_mesh_update_times[uuid] = (int64_t)st.lastUpdateTime;
		updated_count += 1;
		total_mesh_blocks_updated += 1;
		emit_signal("mesh_block_updated", uuid, block_data);
	}

	int removed_count = 0;
	if (!keep_out_of_range_blocks) {
		LocalVector<String> to_remove;
		for (const KeyValue<String, int64_t> &kv : known_mesh_update_times) {
			if (!seen_uuids.has(kv.key)) {
				to_remove.push_back(kv.key);
			}
		}
		for (uint32_t i = 0; i < to_remove.size(); ++i) {
			known_mesh_update_times.erase(to_remove[i]);
			removed_count += 1;
			emit_signal("mesh_block_removed", to_remove[i]);
		}
	}

	emit_signal("mesh_snapshot_completed", (int)queried.stateCountOutput, updated_count, removed_count);
}

void OpenXRBdSpatialSensingExtension::_process_generic_entity_snapshot(XrSenseDataSnapshotBD p_snapshot, bool p_is_scene) {
	XrQueriedSenseDataGetInfoBD get_info{};
	get_info.type = XR_TYPE_QUERIED_SENSE_DATA_GET_INFO_BD;
	get_info.next = nullptr;

	XrQueriedSenseDataBD queried{};
	queried.type = XR_TYPE_QUERIED_SENSE_DATA_BD;
	queried.next = nullptr;

	XrResult res = xrGetQueriedSenseDataBD(p_snapshot, &get_info, &queried);
	if (XR_FAILED(res)) {
		_set_error("xrGetQueriedSenseDataBD count (SCENE/PLANE) failed", res);
		return;
	}

	LocalVector<XrSpatialEntityStateBD> states;
	if (queried.stateCountOutput > 0) {
		states.resize(queried.stateCountOutput);
		for (uint32_t i = 0; i < queried.stateCountOutput; ++i) {
			states[i] = {};
			states[i].type = XR_TYPE_SPATIAL_ENTITY_STATE_BD;
			states[i].next = nullptr;
		}
		queried.stateCapacityInput = queried.stateCountOutput;
		queried.states = states.ptr();

		res = xrGetQueriedSenseDataBD(p_snapshot, &get_info, &queried);
		if (XR_FAILED(res)) {
			_set_error("xrGetQueriedSenseDataBD data (SCENE/PLANE) failed", res);
			return;
		}
	}

	HashMap<String, int64_t> &cache = p_is_scene ? known_scene_update_times : known_plane_update_times;
	const String update_sig = p_is_scene ? "scene_entity_updated" : "plane_entity_updated";
	const String remove_sig = p_is_scene ? "scene_entity_removed" : "plane_entity_removed";

	HashMap<String, bool> seen_uuids;

	for (uint32_t i = 0; i < queried.stateCountOutput; ++i) {
		const XrSpatialEntityStateBD &st = states[i];
		String uuid = pico_xr_util::xruuid_to_string(st.uuid);
		if (uuid.is_empty()) {
			uuid = "entity_" + String::num_uint64((uint64_t)st.entityId);
		}
		seen_uuids[uuid] = true;

		const int64_t *prev_time = cache.getptr(uuid);
		if (prev_time != nullptr && *prev_time == (int64_t)st.lastUpdateTime) {
			continue;
		}

		LocalVector<XrSpatialEntityComponentTypeBD> comp_types;
		if (!_read_entity_components(p_snapshot, st.entityId, comp_types)) {
			continue;
		}

		Dictionary entity_data;
		entity_data["uuid"] = uuid;
		entity_data["last_update_time"] = (int64_t)st.lastUpdateTime;

		for (uint32_t c = 0; c < comp_types.size(); ++c) {
			switch (comp_types[c]) {
				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_LOCATION_BD: {
					Transform3D xform;
					int64_t flags = 0;
					if (_read_entity_location(p_snapshot, st.entityId, xform, flags)) {
						entity_data["transform"] = xform;
						entity_data["location_flags"] = flags;
					}
				} break;

				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_SEMANTIC_BD: {
					LocalVector<XrSemanticLabelBD> labels;
					if (_read_entity_semantics(p_snapshot, st.entityId, labels) && labels.size() > 0) {
						PackedInt32Array label_ids;
						PackedStringArray label_names;
						label_ids.resize(labels.size());
						label_names.resize(labels.size());
						for (uint32_t l = 0; l < labels.size(); ++l) {
							label_ids[l] = (int32_t)labels[l];
							label_names[l] = pico_xr_util::xr_semantic_label_to_name(labels[l]);
						}
						entity_data["semantic_labels"] = label_ids;
						entity_data["semantic_names"] = label_names;
					}
				} break;

				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_BOUNDING_BOX_2D_BD: {
					Rect2 rect;
					if (_read_entity_bbox2d(p_snapshot, st.entityId, rect)) {
						entity_data["bounding_box_2d"] = rect;
					}
				} break;

				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_POLYGON_BD: {
					PackedVector2Array poly;
					if (_read_entity_polygon(p_snapshot, st.entityId, poly)) {
						entity_data["polygon"] = poly;
					}
				} break;

				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_BOUNDING_BOX_3D_BD: {
					Transform3D center;
					Vector3 extents;
					if (_read_entity_bbox3d(p_snapshot, st.entityId, center, extents)) {
						entity_data["bounding_box_center"] = center;
						entity_data["bounding_box_extents"] = extents;
					}
				} break;

				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_SPHERE_BD: {
					Transform3D center;
					float radius = 0.0f;
					if (_read_entity_sphere(p_snapshot, st.entityId, center, radius)) {
						entity_data["sphere_center"] = center;
						entity_data["sphere_radius"] = radius;
					}
				} break;

				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_PLANE_ORIENTATION_BD: {
					int orient = 0;
					if (_read_entity_plane_orientation(p_snapshot, st.entityId, orient)) {
						entity_data["plane_orientation"] = orient;
					}
				} break;

				case XR_SPATIAL_ENTITY_COMPONENT_TYPE_TRIANGLE_MESH_BD: {
					LocalVector<XrVector3f> verts;
					LocalVector<uint16_t> idxs;
					if (_read_entity_triangle_mesh(p_snapshot, st.entityId, verts, idxs) && verts.size() > 0 && idxs.size() >= 3) {
						LocalVector<XrSemanticLabelBD> empty_sem;
						PackedVector3Array faces;
						String align_unused;
						int dom_unused = 0;
						PackedInt32Array uniq_unused;
						Ref<ArrayMesh> mesh = _build_godot_mesh_and_faces(verts, idxs, empty_sem, faces, align_unused, dom_unused, uniq_unused);
						if (mesh.is_valid()) {
							entity_data["mesh"] = mesh;
							entity_data["collision_faces"] = faces;
						}
					}
				} break;

				default:
					break;
			}
		}

		cache[uuid] = (int64_t)st.lastUpdateTime;
		emit_signal(update_sig, uuid, entity_data);
	}

	LocalVector<String> to_remove;
	for (const KeyValue<String, int64_t> &kv : cache) {
		if (!seen_uuids.has(kv.key)) {
			to_remove.push_back(kv.key);
		}
	}
	for (uint32_t i = 0; i < to_remove.size(); ++i) {
		cache.erase(to_remove[i]);
		emit_signal(remove_sig, to_remove[i]);
	}
}

bool OpenXRBdSpatialSensingExtension::_read_entity_components(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, LocalVector<XrSpatialEntityComponentTypeBD> &r_types) {
	uint32_t count = 0;
	XrResult res = xrEnumerateSpatialEntityComponentTypesBD(p_snapshot, p_entity_id, 0, &count, nullptr);
	if (XR_FAILED(res) || count == 0) {
		return false;
	}
	r_types.resize(count);
	res = xrEnumerateSpatialEntityComponentTypesBD(p_snapshot, p_entity_id, count, &count, r_types.ptr());
	if (XR_FAILED(res)) {
		return false;
	}
	r_types.resize(count);
	return true;
}

bool OpenXRBdSpatialSensingExtension::_read_entity_location(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, Transform3D &r_transform, int64_t &r_location_flags) {
	XrSpace play_space = (XrSpace)get_openxr_api()->get_play_space();
	if (play_space == XR_NULL_HANDLE) {
		return false;
	}

	XrSpatialEntityLocationGetInfoBD loc_get{};
	loc_get.type = XR_TYPE_SPATIAL_ENTITY_LOCATION_GET_INFO_BD;
	loc_get.next = nullptr;
	loc_get.baseSpace = play_space;

	XrSpatialEntityComponentGetInfoBD get_info{};
	get_info.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_GET_INFO_BD;
	get_info.next = &loc_get;
	get_info.entityId = p_entity_id;
	get_info.componentType = XR_SPATIAL_ENTITY_COMPONENT_TYPE_LOCATION_BD;

	XrSpatialEntityComponentDataLocationBD loc_data{};
	loc_data.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_DATA_LOCATION_BD;
	loc_data.next = nullptr;

	XrResult res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&loc_data));
	if (XR_FAILED(res)) {
		return false;
	}

	r_location_flags = (int64_t)loc_data.location.locationFlags;
	r_transform = pico_xr_util::xr_pose_to_transform3d(loc_data.location.pose);
	return true;
}

bool OpenXRBdSpatialSensingExtension::_read_entity_semantics(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, LocalVector<XrSemanticLabelBD> &r_labels) {
	XrSpatialEntityComponentGetInfoBD get_info{};
	get_info.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_GET_INFO_BD;
	get_info.next = nullptr;
	get_info.entityId = p_entity_id;
	get_info.componentType = XR_SPATIAL_ENTITY_COMPONENT_TYPE_SEMANTIC_BD;

	XrSpatialEntityComponentDataSemanticBD sem_data{};
	sem_data.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_DATA_SEMANTIC_BD;
	sem_data.next = nullptr;

	XrResult res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&sem_data));
	if (XR_FAILED(res) || sem_data.labelCountOutput == 0) {
		return false;
	}

	r_labels.resize(sem_data.labelCountOutput);
	sem_data.labelCapacityInput = sem_data.labelCountOutput;
	sem_data.labels = r_labels.ptr();

	res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&sem_data));
	if (XR_FAILED(res)) {
		r_labels.clear();
		return false;
	}
	r_labels.resize(sem_data.labelCountOutput);
	return true;
}

bool OpenXRBdSpatialSensingExtension::_read_entity_triangle_mesh(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, LocalVector<XrVector3f> &r_vertices, LocalVector<uint16_t> &r_indices) {
	XrSpatialEntityComponentGetInfoBD get_info{};
	get_info.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_GET_INFO_BD;
	get_info.next = nullptr;
	get_info.entityId = p_entity_id;
	get_info.componentType = XR_SPATIAL_ENTITY_COMPONENT_TYPE_TRIANGLE_MESH_BD;

	XrSpatialEntityComponentDataTriangleMeshBD mesh_data{};
	mesh_data.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_DATA_TRIANGLE_MESH_BD;
	mesh_data.next = nullptr;

	XrResult res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&mesh_data));
	if (XR_FAILED(res) || mesh_data.vertexCountOutput == 0 || mesh_data.indexCountOutput == 0) {
		return false;
	}

	r_vertices.resize(mesh_data.vertexCountOutput);
	r_indices.resize(mesh_data.indexCountOutput);

	mesh_data.vertexCapacityInput = mesh_data.vertexCountOutput;
	mesh_data.vertices = r_vertices.ptr();
	mesh_data.indexCapacityInput = mesh_data.indexCountOutput;
	mesh_data.indices = r_indices.ptr();

	res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&mesh_data));
	if (XR_FAILED(res)) {
		r_vertices.clear();
		r_indices.clear();
		return false;
	}

	r_vertices.resize(mesh_data.vertexCountOutput);
	r_indices.resize(mesh_data.indexCountOutput);
	return true;
}

bool OpenXRBdSpatialSensingExtension::_read_entity_bbox3d(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, Transform3D &r_center, Vector3 &r_extents) {
	XrSpatialEntityComponentGetInfoBD get_info{};
	get_info.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_GET_INFO_BD;
	get_info.next = nullptr;
	get_info.entityId = p_entity_id;
	get_info.componentType = XR_SPATIAL_ENTITY_COMPONENT_TYPE_BOUNDING_BOX_3D_BD;

	XrSpatialEntityComponentDataBoundingBox3DBD box_data{};
	box_data.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_DATA_BOUNDING_BOX_3D_BD;
	box_data.next = nullptr;

	XrResult res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&box_data));
	if (XR_FAILED(res)) {
		return false;
	}

	r_center = pico_xr_util::xr_pose_to_transform3d(box_data.boundingBox3D.center);
	r_extents = Vector3(box_data.boundingBox3D.extents.width, box_data.boundingBox3D.extents.height, box_data.boundingBox3D.extents.depth);
	return true;
}

bool OpenXRBdSpatialSensingExtension::_read_entity_bbox2d(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, Rect2 &r_rect) {
	XrSpatialEntityComponentGetInfoBD get_info{};
	get_info.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_GET_INFO_BD;
	get_info.next = nullptr;
	get_info.entityId = p_entity_id;
	get_info.componentType = XR_SPATIAL_ENTITY_COMPONENT_TYPE_BOUNDING_BOX_2D_BD;

	XrSpatialEntityComponentDataBoundingBox2DBD rect_data{};
	rect_data.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_DATA_BOUNDING_BOX_2D_BD;
	rect_data.next = nullptr;

	XrResult res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&rect_data));
	if (XR_FAILED(res)) {
		return false;
	}

	r_rect = Rect2(rect_data.boundingBox2D.offset.x, rect_data.boundingBox2D.offset.y, rect_data.boundingBox2D.extent.width, rect_data.boundingBox2D.extent.height);
	return true;
}

bool OpenXRBdSpatialSensingExtension::_read_entity_polygon(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, PackedVector2Array &r_poly) {
	XrSpatialEntityComponentGetInfoBD get_info{};
	get_info.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_GET_INFO_BD;
	get_info.next = nullptr;
	get_info.entityId = p_entity_id;
	get_info.componentType = XR_SPATIAL_ENTITY_COMPONENT_TYPE_POLYGON_BD;

	XrSpatialEntityComponentDataPolygonBD poly_data{};
	poly_data.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_DATA_POLYGON_BD;
	poly_data.next = nullptr;

	XrResult res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&poly_data));
	if (XR_FAILED(res) || poly_data.vertexCountOutput == 0) {
		return false;
	}

	LocalVector<XrVector2f> pts;
	pts.resize(poly_data.vertexCountOutput);
	poly_data.vertexCapacityInput = poly_data.vertexCountOutput;
	poly_data.vertices = pts.ptr();

	res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&poly_data));
	if (XR_FAILED(res)) {
		return false;
	}

	r_poly.resize(poly_data.vertexCountOutput);
	Vector2 *dst = r_poly.ptrw();
	for (uint32_t i = 0; i < poly_data.vertexCountOutput; ++i) {
		dst[i] = Vector2(pts[i].x, pts[i].y);
	}
	return true;
}

bool OpenXRBdSpatialSensingExtension::_read_entity_sphere(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, Transform3D &r_center, float &r_radius) {
	XrSpatialEntityComponentGetInfoBD get_info{};
	get_info.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_GET_INFO_BD;
	get_info.next = nullptr;
	get_info.entityId = p_entity_id;
	get_info.componentType = XR_SPATIAL_ENTITY_COMPONENT_TYPE_SPHERE_BD;

	XrSpatialEntityComponentDataSphereBD sphere_data{};
	sphere_data.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_DATA_SPHERE_BD;
	sphere_data.next = nullptr;

	XrResult res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&sphere_data));
	if (XR_FAILED(res)) {
		return false;
	}

	r_center = pico_xr_util::xr_pose_to_transform3d(sphere_data.sphere.center);
	r_radius = sphere_data.sphere.radius;
	return true;
}

bool OpenXRBdSpatialSensingExtension::_read_entity_plane_orientation(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, int &r_orientation) {
	XrSpatialEntityComponentGetInfoBD get_info{};
	get_info.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_GET_INFO_BD;
	get_info.next = nullptr;
	get_info.entityId = p_entity_id;
	get_info.componentType = XR_SPATIAL_ENTITY_COMPONENT_TYPE_PLANE_ORIENTATION_BD;

	XrSpatialEntityComponentDataPlaneOrientationBD orient_data{};
	orient_data.type = XR_TYPE_SPATIAL_ENTITY_COMPONENT_DATA_PLANE_ORIENTATION_BD;
	orient_data.next = nullptr;

	XrResult res = xrGetSpatialEntityComponentDataBD(p_snapshot, &get_info, reinterpret_cast<XrSpatialEntityComponentDataBaseHeaderBD *>(&orient_data));
	if (XR_FAILED(res)) {
		return false;
	}

	r_orientation = (int)orient_data.orientation;
	return true;
}

Ref<ArrayMesh> OpenXRBdSpatialSensingExtension::_build_godot_mesh_and_faces(
		const LocalVector<XrVector3f> &p_vertices,
		const LocalVector<uint16_t> &p_indices,
		const LocalVector<XrSemanticLabelBD> &p_semantics,
		PackedVector3Array &r_collision_faces,
		String &r_semantic_alignment,
		int &r_dominant_label,
		PackedInt32Array &r_unique_labels) const {
	uint32_t v_count = p_vertices.size();
	uint32_t i_count = p_indices.size();
	uint32_t tri_count = i_count / 3;
	if (v_count == 0 || tri_count == 0) {
		return Ref<ArrayMesh>();
	}

	PackedVector3Array vertices;
	vertices.resize(v_count);
	Vector3 *v_dst = vertices.ptrw();
	for (uint32_t i = 0; i < v_count; ++i) {
		v_dst[i] = pico_xr_util::xr_vec3_to_vector3(p_vertices[i]);
	}

	PackedVector3Array normals;
	normals.resize(v_count);
	Vector3 *n_dst = normals.ptrw();
	for (uint32_t i = 0; i < v_count; ++i) {
		n_dst[i] = Vector3(0.0f, 0.0f, 0.0f);
	}

	PackedInt32Array indices;
	indices.resize(tri_count * 3);
	int32_t *idx_dst = indices.ptrw();

	r_collision_faces.resize(tri_count * 3);
	Vector3 *face_dst = r_collision_faces.ptrw();

	uint32_t usable_tris = 0;
	for (uint32_t t = 0; t < tri_count; ++t) {
		uint32_t base = t * 3;
		uint16_t i0 = p_indices[base];
		uint16_t i1 = p_indices[base + 1];
		uint16_t i2 = p_indices[base + 2];
		if (i0 >= v_count || i1 >= v_count || i2 >= v_count) {
			continue;
		}

		// Outward normal for right-handed CCW OpenXR triangle before flipping to Godot CW.
		Vector3 v0 = v_dst[i0];
		Vector3 v1 = v_dst[i1];
		Vector3 v2 = v_dst[i2];
		Vector3 face_normal = (v1 - v0).cross(v2 - v0);
		n_dst[i0] += face_normal;
		n_dst[i1] += face_normal;
		n_dst[i2] += face_normal;

		// Flip CCW -> CW so Godot front-face culling and physics normals face outward.
		uint32_t out_base = usable_tris * 3;
		idx_dst[out_base] = (int32_t)i0;
		idx_dst[out_base + 1] = (int32_t)i2;
		idx_dst[out_base + 2] = (int32_t)i1;

		face_dst[out_base] = v0;
		face_dst[out_base + 1] = v2;
		face_dst[out_base + 2] = v1;

		usable_tris += 1;
	}

	if (usable_tris == 0) {
		r_collision_faces.clear();
		return Ref<ArrayMesh>();
	}
	if (usable_tris != tri_count) {
		indices.resize(usable_tris * 3);
		r_collision_faces.resize(usable_tris * 3);
	}

	for (uint32_t i = 0; i < v_count; ++i) {
		if (n_dst[i].length_squared() > 1e-8f) {
			n_dst[i].normalize();
		} else {
			n_dst[i] = Vector3(0.0f, 1.0f, 0.0f);
		}
	}

	// Map semantics safely regardless of per-vertex vs per-triangle vs per-entity runtime mode.
	PackedColorArray colors;
	colors.resize(v_count);
	Color *c_dst = colors.ptrw();

	static constexpr int MAX_LABEL_HIST = 64;
	int label_counts[MAX_LABEL_HIST] = { 0 };

	uint32_t s_count = p_semantics.size();
	if (s_count == 0) {
		r_semantic_alignment = "none";
		for (uint32_t i = 0; i < v_count; ++i) {
			c_dst[i] = Color(0.0f, 0.0f, 0.0f, 1.0f);
		}
	} else if (s_count == v_count) {
		r_semantic_alignment = "vertex";
		for (uint32_t i = 0; i < v_count; ++i) {
			int lbl = (int)p_semantics[i];
			if (lbl >= 0 && lbl < MAX_LABEL_HIST) {
				label_counts[lbl] += 1;
			}
			c_dst[i] = Color(CLAMP(lbl, 0, 255) / 255.0f, 0.0f, 0.0f, 1.0f);
		}
	} else if (s_count == tri_count) {
		r_semantic_alignment = "triangle";
		for (uint32_t i = 0; i < v_count; ++i) {
			c_dst[i] = Color(0.0f, 0.0f, 0.0f, 1.0f);
		}
		for (uint32_t t = 0; t < tri_count; ++t) {
			int lbl = (int)p_semantics[t];
			if (lbl >= 0 && lbl < MAX_LABEL_HIST) {
				label_counts[lbl] += 1;
			}
			Color col(CLAMP(lbl, 0, 255) / 255.0f, 0.0f, 0.0f, 1.0f);
			for (uint32_t k = 0; k < 3; ++k) {
				uint16_t vi = p_indices[t * 3 + k];
				if (vi < v_count) {
					c_dst[vi] = col;
				}
			}
		}
	} else {
		r_semantic_alignment = "entity";
		int lbl = (int)p_semantics[0];
		if (lbl >= 0 && lbl < MAX_LABEL_HIST) {
			label_counts[lbl] += 1;
		}
		Color col(CLAMP(lbl, 0, 255) / 255.0f, 0.0f, 0.0f, 1.0f);
		for (uint32_t i = 0; i < v_count; ++i) {
			c_dst[i] = col;
		}
	}

	r_dominant_label = (int)XR_SEMANTIC_LABEL_UNKNOWN_BD;
	int best_count = 0;
	r_unique_labels.clear();
	for (int lbl = 0; lbl < MAX_LABEL_HIST; ++lbl) {
		if (label_counts[lbl] > 0) {
			r_unique_labels.push_back(lbl);
			// Prefer a recognized non-unknown label over UNKNOWN if present.
			if (lbl != XR_SEMANTIC_LABEL_UNKNOWN_BD && label_counts[lbl] >= best_count) {
				best_count = label_counts[lbl];
				r_dominant_label = lbl;
			}
		}
	}

	Array arrays;
	arrays.resize(Mesh::ARRAY_MAX);
	arrays[Mesh::ARRAY_VERTEX] = vertices;
	arrays[Mesh::ARRAY_NORMAL] = normals;
	arrays[Mesh::ARRAY_COLOR] = colors;
	arrays[Mesh::ARRAY_INDEX] = indices;

	Ref<ArrayMesh> mesh;
	mesh.instantiate();
	mesh->add_surface_from_arrays(Mesh::PRIMITIVE_TRIANGLES, arrays);
	return mesh;
}

void OpenXRBdSpatialSensingExtension::_destroy_all_providers() {
	if (funcs_initialized) {
		if (mesh_provider != XR_NULL_HANDLE) {
			xrStopSenseDataProviderBD(mesh_provider);
			xrDestroySenseDataProviderBD(mesh_provider);
		}
		if (scene_provider != XR_NULL_HANDLE) {
			xrStopSenseDataProviderBD(scene_provider);
			xrDestroySenseDataProviderBD(scene_provider);
		}
		if (plane_provider != XR_NULL_HANDLE) {
			xrStopSenseDataProviderBD(plane_provider);
			xrDestroySenseDataProviderBD(plane_provider);
		}
	}
	mesh_provider = XR_NULL_HANDLE;
	scene_provider = XR_NULL_HANDLE;
	plane_provider = XR_NULL_HANDLE;
	mesh_provider_state = STATE_STOPPED;
	scene_provider_state = STATE_STOPPED;
	plane_provider_state = STATE_STOPPED;
	mesh_dirty = false;
	scene_dirty = false;
	plane_dirty = false;
}

void OpenXRBdSpatialSensingExtension::_cancel_all_futures() {
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (funcs_initialized && xrCancelFutureEXT_ptr && api.is_valid()) {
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

void OpenXRBdSpatialSensingExtension::_cancel_pending_futures_for_provider(
		XrSenseDataProviderBD p_provider,
		bool p_is_mesh,
		bool p_is_scene,
		bool p_is_plane) {
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	XrInstance instance = XR_NULL_HANDLE;
	if (api.is_valid()) {
		instance = (XrInstance)api->get_instance();
	}
	bool can_cancel = funcs_initialized && xrCancelFutureEXT_ptr && instance != XR_NULL_HANDLE;
	for (int64_t i = (int64_t)pending_futures.size() - 1; i >= 0; --i) {
		PendingFuture pf = pending_futures[i];
		bool matches = p_provider != XR_NULL_HANDLE && pf.provider == p_provider;
		if (p_is_mesh) {
			matches = matches || pf.kind == FUTURE_START_MESH || pf.kind == FUTURE_QUERY_MESH;
		}
		if (p_is_scene) {
			matches = matches || pf.kind == FUTURE_START_SCENE || pf.kind == FUTURE_QUERY_SCENE || pf.kind == FUTURE_CAPTURE_SCENE;
		}
		if (p_is_plane) {
			matches = matches || pf.kind == FUTURE_START_PLANE || pf.kind == FUTURE_QUERY_PLANE;
		}
		if (!matches) {
			continue;
		}
		if (can_cancel) {
			XrFutureCancelInfoEXT cancel_info{};
			cancel_info.type = XR_TYPE_FUTURE_CANCEL_INFO_EXT;
			cancel_info.next = nullptr;
			cancel_info.future = pf.future;
			xrCancelFutureEXT(instance, &cancel_info);
		}
		pending_futures.remove_at(i);
	}
}

bool OpenXRBdSpatialSensingExtension::_has_pending_future(FutureKind p_kind) const {
	for (uint32_t i = 0; i < pending_futures.size(); ++i) {
		if (pending_futures[i].kind == p_kind) {
			return true;
		}
	}
	return false;
}

void OpenXRBdSpatialSensingExtension::_set_error(const String &p_msg, XrResult p_result) {
	if (p_result != XR_SUCCESS && get_openxr_api().is_valid()) {
		last_error = p_msg + String(" (") + get_openxr_api()->get_error_string((int64_t)p_result) + String(")");
	} else {
		last_error = p_msg;
	}
	UtilityFunctions::printerr("[pico_openxr_spatial] ", last_error);
}
