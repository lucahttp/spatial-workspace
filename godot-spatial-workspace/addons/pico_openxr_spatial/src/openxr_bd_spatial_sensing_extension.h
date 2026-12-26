#pragma once

#include <openxr/openxr.h>

#include <godot_cpp/classes/array_mesh.hpp>
#include <godot_cpp/classes/open_xr_extension_wrapper.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/templates/local_vector.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/rect2.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include "xr_bd_util.h"

using namespace godot;

class OpenXRBdSpatialSensingExtension : public OpenXRExtensionWrapper {
	GDCLASS(OpenXRBdSpatialSensingExtension, OpenXRExtensionWrapper);

public:
	enum MeshLod {
		LOD_COARSE = XR_SPATIAL_MESH_LOD_COARSE_BD,
		LOD_MEDIUM = XR_SPATIAL_MESH_LOD_MEDIUM_BD,
		LOD_FINE = XR_SPATIAL_MESH_LOD_FINE_BD,
	};

	enum ProviderState {
		STATE_INITIALIZED = XR_SENSE_DATA_PROVIDER_STATE_INITIALIZED_BD,
		STATE_RUNNING = XR_SENSE_DATA_PROVIDER_STATE_RUNNING_BD,
		STATE_STOPPED = XR_SENSE_DATA_PROVIDER_STATE_STOPPED_BD,
	};

	enum PlaneOrientation {
		PLANE_ORIENTATION_HORIZONTAL_UPWARD = XR_PLANE_ORIENTATION_HORIZONTAL_UPWARD_BD,
		PLANE_ORIENTATION_HORIZONTAL_DOWNWARD = XR_PLANE_ORIENTATION_HORIZONTAL_DOWNWARD_BD,
		PLANE_ORIENTATION_VERTICAL = XR_PLANE_ORIENTATION_VERTICAL_BD,
		PLANE_ORIENTATION_ARBITRARY = XR_PLANE_ORIENTATION_ARBITRARY_BD,
	};

	enum SemanticLabel {
		SEMANTIC_LABEL_UNKNOWN = XR_SEMANTIC_LABEL_UNKNOWN_BD,
		SEMANTIC_LABEL_FLOOR = XR_SEMANTIC_LABEL_FLOOR_BD,
		SEMANTIC_LABEL_CEILING = XR_SEMANTIC_LABEL_CEILING_BD,
		SEMANTIC_LABEL_WALL = XR_SEMANTIC_LABEL_WALL_BD,
		SEMANTIC_LABEL_DOOR = XR_SEMANTIC_LABEL_DOOR_BD,
		SEMANTIC_LABEL_WINDOW = XR_SEMANTIC_LABEL_WINDOW_BD,
		SEMANTIC_LABEL_OPENING = XR_SEMANTIC_LABEL_OPENING_BD,
		SEMANTIC_LABEL_TABLE = XR_SEMANTIC_LABEL_TABLE_BD,
		SEMANTIC_LABEL_SOFA = XR_SEMANTIC_LABEL_SOFA_BD,
		SEMANTIC_LABEL_CHAIR = XR_SEMANTIC_LABEL_CHAIR_BD,
		SEMANTIC_LABEL_HUMAN = XR_SEMANTIC_LABEL_HUMAN_BD,
		SEMANTIC_LABEL_BEAM = XR_SEMANTIC_LABEL_BEAM_BD,
		SEMANTIC_LABEL_COLUMN = XR_SEMANTIC_LABEL_COLUMN_BD,
		SEMANTIC_LABEL_CURTAIN = XR_SEMANTIC_LABEL_CURTAIN_BD,
		SEMANTIC_LABEL_CABINET = XR_SEMANTIC_LABEL_CABINET_BD,
		SEMANTIC_LABEL_BED = XR_SEMANTIC_LABEL_BED_BD,
		SEMANTIC_LABEL_PLANT = XR_SEMANTIC_LABEL_PLANT_BD,
		SEMANTIC_LABEL_SCREEN = XR_SEMANTIC_LABEL_SCREEN_BD,
		SEMANTIC_LABEL_VIRTUAL_WALL = XR_SEMANTIC_LABEL_VIRTUAL_WALL_BD,
		SEMANTIC_LABEL_REFRIGERATOR = XR_SEMANTIC_LABEL_REFRIGERATOR_BD,
		SEMANTIC_LABEL_WASHING_MACHINE = XR_SEMANTIC_LABEL_WASHING_MACHINE_BD,
		SEMANTIC_LABEL_AIR_CONDITIONER = XR_SEMANTIC_LABEL_AIR_CONDITIONER_BD,
		SEMANTIC_LABEL_LAMP = XR_SEMANTIC_LABEL_LAMP_BD,
		SEMANTIC_LABEL_WALL_ART = XR_SEMANTIC_LABEL_WALL_ART_BD,
		SEMANTIC_LABEL_STAIRWAY = XR_SEMANTIC_LABEL_STAIRWAY_BD,
		SEMANTIC_LABEL_KEYBOARD = XR_SEMANTIC_LABEL_KEYBOARD_BD,
		SEMANTIC_LABEL_MOUSE = XR_SEMANTIC_LABEL_MOUSE_BD,
		SEMANTIC_LABEL_LAPTOP = XR_SEMANTIC_LABEL_LAPTOP_BD,
	};

	static OpenXRBdSpatialSensingExtension *get_singleton();

	OpenXRBdSpatialSensingExtension();
	virtual ~OpenXRBdSpatialSensingExtension() override;

	Dictionary _get_requested_extensions(uint64_t p_xr_version) override;
	uint64_t _set_system_properties_and_get_next_pointer(void *p_next_pointer) override;
	void _on_instance_created(uint64_t p_instance) override;
	void _on_instance_destroyed() override;
	void _on_session_created(uint64_t p_session) override;
	void _on_session_destroyed() override;
	void _on_state_ready() override;
	void _on_state_stopping() override;
	void _on_process() override;
	bool _on_event_polled(const void *p_event) override;

	bool is_spatial_sensing_supported() const;
	bool is_spatial_mesh_supported() const;
	bool is_spatial_scene_supported() const;
	bool is_spatial_plane_supported() const;
	bool is_future_progress_supported() const;
	bool is_session_ready() const;

	bool start_spatial_mesh(int p_lod = LOD_MEDIUM, bool p_enable_semantics = true, bool p_align_semantic_with_vertex = true);
	void stop_spatial_mesh();
	bool request_mesh_query();
	void clear_mesh_cache();
	void set_keep_out_of_range_blocks(bool p_keep);
	bool get_keep_out_of_range_blocks() const;
	void set_min_query_interval_ms(int p_ms);
	int get_min_query_interval_ms() const;
	int get_mesh_provider_state() const;

	bool start_spatial_scene();
	void stop_spatial_scene();
	bool request_scene_capture();
	bool request_scene_query(const PackedInt32Array &p_semantic_filter = PackedInt32Array());
	int get_scene_provider_state() const;

	bool start_spatial_plane();
	void stop_spatial_plane();
	bool request_plane_query(int p_orientation_filter = -1);
	int get_plane_provider_state() const;

	String get_last_error() const;
	Dictionary get_diagnostics() const;
	String semantic_label_to_name(int p_label) const;

protected:
	static void _bind_methods();

private:
	enum FutureKind {
		FUTURE_START_MESH,
		FUTURE_QUERY_MESH,
		FUTURE_START_SCENE,
		FUTURE_QUERY_SCENE,
		FUTURE_CAPTURE_SCENE,
		FUTURE_START_PLANE,
		FUTURE_QUERY_PLANE,
	};

	struct PendingFuture {
		XrFutureEXT future = XR_NULL_FUTURE_EXT;
		FutureKind kind = FUTURE_START_MESH;
		XrSenseDataProviderBD provider = XR_NULL_HANDLE;
		uint32_t last_progress = 0;
	};

	static OpenXRBdSpatialSensingExtension *singleton;

	HashMap<String, bool *> request_extensions;
	bool ext_future = false;
	bool ext_spatial_sensing = false;
	bool ext_spatial_mesh = false;
	bool ext_spatial_scene = false;
	bool ext_spatial_plane = false;
	bool ext_future_progress = false;

	bool funcs_initialized = false;
	bool session_ready = false;

	XrSystemSpatialSensingPropertiesBD sensing_props = {
		XR_TYPE_SYSTEM_SPATIAL_SENSING_PROPERTIES_BD,
		nullptr,
		XR_FALSE,
	};
	XrSystemSpatialMeshPropertiesBD mesh_props = {
		XR_TYPE_SYSTEM_SPATIAL_MESH_PROPERTIES_BD,
		nullptr,
		XR_FALSE,
	};
	XrSystemSpatialScenePropertiesBD scene_props = {
		XR_TYPE_SYSTEM_SPATIAL_SCENE_PROPERTIES_BD,
		nullptr,
		XR_FALSE,
	};
	XrSystemSpatialPlanePropertiesBD plane_props = {
		XR_TYPE_SYSTEM_SPATIAL_PLANE_PROPERTIES_BD,
		nullptr,
		XR_FALSE,
	};

	XrSenseDataProviderBD mesh_provider = XR_NULL_HANDLE;
	XrSenseDataProviderBD scene_provider = XR_NULL_HANDLE;
	XrSenseDataProviderBD plane_provider = XR_NULL_HANDLE;

	int mesh_provider_state = STATE_STOPPED;
	int scene_provider_state = STATE_STOPPED;
	int plane_provider_state = STATE_STOPPED;

	bool mesh_dirty = false;
	bool scene_dirty = false;
	bool plane_dirty = false;

	bool keep_out_of_range_blocks = false;
	int min_query_interval_ms = 120;
	uint64_t last_mesh_query_msec = 0;
	uint64_t last_scene_query_msec = 0;
	uint64_t last_plane_query_msec = 0;

	HashMap<String, int64_t> known_mesh_update_times;
	HashMap<String, int64_t> known_scene_update_times;
	HashMap<String, int64_t> known_plane_update_times;

	LocalVector<PendingFuture> pending_futures;

	int total_mesh_queries = 0;
	int total_mesh_blocks_updated = 0;
	String last_error;

	EXT_PROTO_XRRESULT_FUNC3(xrPollFutureEXT, (XrInstance), instance, (const XrFuturePollInfoEXT *), pollInfo, (XrFuturePollResultEXT *), pollResult);
	EXT_PROTO_XRRESULT_FUNC2(xrCancelFutureEXT, (XrInstance), instance, (const XrFutureCancelInfoEXT *), cancelInfo);

	EXT_PROTO_XRRESULT_FUNC3(xrCreateSenseDataProviderBD, (XrSession), session, (const XrSenseDataProviderCreateInfoBD *), createInfo, (XrSenseDataProviderBD *), provider);
	EXT_PROTO_XRRESULT_FUNC3(xrStartSenseDataProviderAsyncBD, (XrSenseDataProviderBD), provider, (const XrSenseDataProviderStartInfoBD *), startInfo, (XrFutureEXT *), future);
	EXT_PROTO_XRRESULT_FUNC3(xrStartSenseDataProviderCompleteBD, (XrSession), session, (XrFutureEXT), future, (XrFutureCompletionEXT *), completion);
	EXT_PROTO_XRRESULT_FUNC2(xrGetSenseDataProviderStateBD, (XrSenseDataProviderBD), provider, (XrSenseDataProviderStateBD *), state);
	EXT_PROTO_XRRESULT_FUNC3(xrQuerySenseDataAsyncBD, (XrSenseDataProviderBD), provider, (const XrSenseDataQueryInfoBD *), queryInfo, (XrFutureEXT *), future);
	EXT_PROTO_XRRESULT_FUNC3(xrQuerySenseDataCompleteBD, (XrSenseDataProviderBD), provider, (XrFutureEXT), future, (XrSenseDataQueryCompletionBD *), completion);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroySenseDataSnapshotBD, (XrSenseDataSnapshotBD), snapshot);
	EXT_PROTO_XRRESULT_FUNC3(xrGetQueriedSenseDataBD, (XrSenseDataSnapshotBD), snapshot, (XrQueriedSenseDataGetInfoBD *), getInfo, (XrQueriedSenseDataBD *), queriedSenseData);
	EXT_PROTO_XRRESULT_FUNC5(xrEnumerateSpatialEntityComponentTypesBD, (XrSenseDataSnapshotBD), snapshot, (XrSpatialEntityIdBD), entityId, (uint32_t), componentTypeCapacityInput, (uint32_t *), componentTypeCountOutput, (XrSpatialEntityComponentTypeBD *), componentTypes);
	EXT_PROTO_XRRESULT_FUNC3(xrGetSpatialEntityUuidBD, (XrSenseDataSnapshotBD), snapshot, (XrSpatialEntityIdBD), entityId, (XrUuidEXT *), uuid);
	EXT_PROTO_XRRESULT_FUNC3(xrGetSpatialEntityComponentDataBD, (XrSenseDataSnapshotBD), snapshot, (const XrSpatialEntityComponentGetInfoBD *), getInfo, (XrSpatialEntityComponentDataBaseHeaderBD *), componentData);
	EXT_PROTO_XRRESULT_FUNC1(xrStopSenseDataProviderBD, (XrSenseDataProviderBD), provider);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroySenseDataProviderBD, (XrSenseDataProviderBD), provider);

	EXT_PROTO_XRRESULT_FUNC3(xrCaptureSceneAsyncBD, (XrSenseDataProviderBD), provider, (const XrSceneCaptureInfoBD *), info, (XrFutureEXT *), future);
	EXT_PROTO_XRRESULT_FUNC3(xrCaptureSceneCompleteBD, (XrSenseDataProviderBD), provider, (XrFutureEXT), future, (XrFutureCompletionEXT *), completion);

	bool _initialize_bd_functions();
	void _destroy_all_providers();
	void _cancel_all_futures();
	void _cancel_pending_futures_for_provider(XrSenseDataProviderBD p_provider, bool p_is_mesh, bool p_is_scene, bool p_is_plane);
	bool _has_pending_future(FutureKind p_kind) const;
	void _set_error(const String &p_msg, XrResult p_result = XR_SUCCESS);
	bool _start_provider(XrSenseDataProviderBD p_provider, FutureKind p_start_kind, const String &p_label);
	void _complete_future(const PendingFuture &p_pf);

	void _process_mesh_snapshot(XrSenseDataSnapshotBD p_snapshot);
	void _process_generic_entity_snapshot(XrSenseDataSnapshotBD p_snapshot, bool p_is_scene);

	bool _read_entity_components(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, LocalVector<XrSpatialEntityComponentTypeBD> &r_types);
	bool _read_entity_location(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, Transform3D &r_transform, int64_t &r_location_flags);
	bool _read_entity_semantics(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, LocalVector<XrSemanticLabelBD> &r_labels);
	bool _read_entity_triangle_mesh(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, LocalVector<XrVector3f> &r_vertices, LocalVector<uint16_t> &r_indices);
	bool _read_entity_bbox3d(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, Transform3D &r_center, Vector3 &r_extents);
	bool _read_entity_bbox2d(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, Rect2 &r_rect);
	bool _read_entity_polygon(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, PackedVector2Array &r_poly);
	bool _read_entity_sphere(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, Transform3D &r_center, float &r_radius);
	bool _read_entity_plane_orientation(XrSenseDataSnapshotBD p_snapshot, XrSpatialEntityIdBD p_entity_id, int &r_orientation);

	Ref<ArrayMesh> _build_godot_mesh_and_faces(
			const LocalVector<XrVector3f> &p_vertices,
			const LocalVector<uint16_t> &p_indices,
			const LocalVector<XrSemanticLabelBD> &p_semantics,
			PackedVector3Array &r_collision_faces,
			String &r_semantic_alignment,
			int &r_dominant_label,
			PackedInt32Array &r_unique_labels) const;
};

VARIANT_ENUM_CAST(OpenXRBdSpatialSensingExtension::MeshLod);
VARIANT_ENUM_CAST(OpenXRBdSpatialSensingExtension::ProviderState);
VARIANT_ENUM_CAST(OpenXRBdSpatialSensingExtension::PlaneOrientation);
VARIANT_ENUM_CAST(OpenXRBdSpatialSensingExtension::SemanticLabel);
