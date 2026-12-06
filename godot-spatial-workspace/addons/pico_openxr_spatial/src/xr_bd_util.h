#pragma once

#include <openxr/openxr.h>

#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/transform3d.hpp>
#include <godot_cpp/variant/vector3.hpp>

#define UNPACK(...) __VA_ARGS__

#define GDEXTENSION_INIT_XR_FUNC_V(name)                                                            \
	do {                                                                                            \
		name##_ptr = reinterpret_cast<PFN_##name>(get_openxr_api()->get_instance_proc_addr(#name)); \
		ERR_FAIL_COND_V(name##_ptr == nullptr, false);                                              \
	} while (0)

#define GDEXTENSION_INIT_XR_FUNC_OPT(name)                                                          \
	do {                                                                                            \
		name##_ptr = reinterpret_cast<PFN_##name>(get_openxr_api()->get_instance_proc_addr(#name)); \
	} while (0)

#define EXT_PROTO_XRRESULT_FUNC1(func_name, arg1_type, arg1)               \
	PFN_##func_name func_name##_ptr = nullptr;                             \
	XRAPI_ATTR XrResult XRAPI_CALL func_name(UNPACK arg1_type p_##arg1) const { \
		if (!func_name##_ptr) {                                            \
			return XR_ERROR_FUNCTION_UNSUPPORTED;                          \
		}                                                                  \
		return (*func_name##_ptr)(p_##arg1);                               \
	}

#define EXT_PROTO_XRRESULT_FUNC2(func_name, arg1_type, arg1, arg2_type, arg2)               \
	PFN_##func_name func_name##_ptr = nullptr;                                              \
	XRAPI_ATTR XrResult XRAPI_CALL func_name(UNPACK arg1_type p_##arg1, UNPACK arg2_type p_##arg2) const { \
		if (!func_name##_ptr) {                                                             \
			return XR_ERROR_FUNCTION_UNSUPPORTED;                                           \
		}                                                                                   \
		return (*func_name##_ptr)(p_##arg1, p_##arg2);                                      \
	}

#define EXT_PROTO_XRRESULT_FUNC3(func_name, arg1_type, arg1, arg2_type, arg2, arg3_type, arg3)               \
	PFN_##func_name func_name##_ptr = nullptr;                                                               \
	XRAPI_ATTR XrResult XRAPI_CALL func_name(UNPACK arg1_type p_##arg1, UNPACK arg2_type p_##arg2, UNPACK arg3_type p_##arg3) const { \
		if (!func_name##_ptr) {                                                                              \
			return XR_ERROR_FUNCTION_UNSUPPORTED;                                                            \
		}                                                                                                    \
		return (*func_name##_ptr)(p_##arg1, p_##arg2, p_##arg3);                                             \
	}

#define EXT_PROTO_XRRESULT_FUNC4(func_name, arg1_type, arg1, arg2_type, arg2, arg3_type, arg3, arg4_type, arg4) \
	PFN_##func_name func_name##_ptr = nullptr;                                                                    \
	XRAPI_ATTR XrResult XRAPI_CALL func_name(UNPACK arg1_type p_##arg1, UNPACK arg2_type p_##arg2, UNPACK arg3_type p_##arg3, UNPACK arg4_type p_##arg4) const { \
		if (!func_name##_ptr) {                                                                                   \
			return XR_ERROR_FUNCTION_UNSUPPORTED;                                                                 \
		}                                                                                                         \
		return (*func_name##_ptr)(p_##arg1, p_##arg2, p_##arg3, p_##arg4);                                        \
	}

#define EXT_PROTO_XRRESULT_FUNC5(func_name, arg1_type, arg1, arg2_type, arg2, arg3_type, arg3, arg4_type, arg4, arg5_type, arg5) \
	PFN_##func_name func_name##_ptr = nullptr;                                                                                     \
	XRAPI_ATTR XrResult XRAPI_CALL func_name(UNPACK arg1_type p_##arg1, UNPACK arg2_type p_##arg2, UNPACK arg3_type p_##arg3, UNPACK arg4_type p_##arg4, UNPACK arg5_type p_##arg5) const { \
		if (!func_name##_ptr) {                                                                                                    \
			return XR_ERROR_FUNCTION_UNSUPPORTED;                                                                                  \
		}                                                                                                                          \
		return (*func_name##_ptr)(p_##arg1, p_##arg2, p_##arg3, p_##arg4, p_##arg5);                                               \
	}

namespace pico_xr_util {

inline godot::String xruuid_to_string(const XrUuidEXT &p_uuid) {
	char buf[XR_UUID_SIZE * 2 + 1];
	bool all_zero = true;
	for (int i = 0; i < XR_UUID_SIZE; ++i) {
		uint8_t byte = p_uuid.data[i];
		if (byte != 0) {
			all_zero = false;
		}
		static const char hex[] = "0123456789abcdef";
		buf[i * 2] = hex[(byte >> 4) & 0xF];
		buf[i * 2 + 1] = hex[byte & 0xF];
	}
	buf[XR_UUID_SIZE * 2] = '\0';
	return all_zero ? godot::String() : godot::String(buf);
}

inline godot::Transform3D xr_pose_to_transform3d(const XrPosef &p_pose) {
	godot::Quaternion q(p_pose.orientation.x, p_pose.orientation.y, p_pose.orientation.z, p_pose.orientation.w);
	if (q.length_squared() < 1e-6f) {
		q = godot::Quaternion();
	} else {
		q.normalize();
	}
	return godot::Transform3D(godot::Basis(q), godot::Vector3(p_pose.position.x, p_pose.position.y, p_pose.position.z));
}

inline godot::Vector3 xr_vec3_to_vector3(const XrVector3f &p_vec) {
	return godot::Vector3(p_vec.x, p_vec.y, p_vec.z);
}

inline godot::String xr_semantic_label_to_name(XrSemanticLabelBD p_label) {
	switch (p_label) {
		case XR_SEMANTIC_LABEL_UNKNOWN_BD:
			return "unknown";
		case XR_SEMANTIC_LABEL_FLOOR_BD:
			return "floor";
		case XR_SEMANTIC_LABEL_CEILING_BD:
			return "ceiling";
		case XR_SEMANTIC_LABEL_WALL_BD:
			return "wall";
		case XR_SEMANTIC_LABEL_DOOR_BD:
			return "door";
		case XR_SEMANTIC_LABEL_WINDOW_BD:
			return "window";
		case XR_SEMANTIC_LABEL_OPENING_BD:
			return "opening";
		case XR_SEMANTIC_LABEL_TABLE_BD:
			return "table";
		case XR_SEMANTIC_LABEL_SOFA_BD:
			return "sofa";
		case XR_SEMANTIC_LABEL_CHAIR_BD:
			return "chair";
		case XR_SEMANTIC_LABEL_HUMAN_BD:
			return "human";
		case XR_SEMANTIC_LABEL_BEAM_BD:
			return "beam";
		case XR_SEMANTIC_LABEL_COLUMN_BD:
			return "column";
		case XR_SEMANTIC_LABEL_CURTAIN_BD:
			return "curtain";
		case XR_SEMANTIC_LABEL_CABINET_BD:
			return "cabinet";
		case XR_SEMANTIC_LABEL_BED_BD:
			return "bed";
		case XR_SEMANTIC_LABEL_PLANT_BD:
			return "plant";
		case XR_SEMANTIC_LABEL_SCREEN_BD:
			return "screen";
		case XR_SEMANTIC_LABEL_VIRTUAL_WALL_BD:
			return "virtual_wall";
		case XR_SEMANTIC_LABEL_REFRIGERATOR_BD:
			return "refrigerator";
		case XR_SEMANTIC_LABEL_WASHING_MACHINE_BD:
			return "washing_machine";
		case XR_SEMANTIC_LABEL_AIR_CONDITIONER_BD:
			return "air_conditioner";
		case XR_SEMANTIC_LABEL_LAMP_BD:
			return "lamp";
		case XR_SEMANTIC_LABEL_WALL_ART_BD:
			return "wall_art";
		case XR_SEMANTIC_LABEL_STAIRWAY_BD:
			return "stairway";
		case XR_SEMANTIC_LABEL_KEYBOARD_BD:
			return "keyboard";
		case XR_SEMANTIC_LABEL_MOUSE_BD:
			return "mouse";
		case XR_SEMANTIC_LABEL_LAPTOP_BD:
			return "laptop";
		default:
			return "unknown";
	}
}

} // namespace pico_xr_util
