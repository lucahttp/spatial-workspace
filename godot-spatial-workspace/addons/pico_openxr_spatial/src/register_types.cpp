#include "register_types.h"

#include <gdextension_interface.h>

#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "openxr_bd_body_tracking_extension.h"
#include "openxr_bd_camera_image_extension.h"
#include "openxr_bd_spatial_sensing_extension.h"
#include "openxr_pico_securemr_extension.h"

using namespace godot;

static bool wrappers_registered = false;

void initialize_pico_openxr_spatial_module(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_CORE) {
		GDREGISTER_CLASS(OpenXRBdSpatialSensingExtension);
		GDREGISTER_CLASS(OpenXRBdCameraImageExtension);
		GDREGISTER_CLASS(OpenXRBdBodyTrackingExtension);
		GDREGISTER_CLASS(OpenXRPicoSecureMrExtension);

		OpenXRBdSpatialSensingExtension::get_singleton()->register_extension_wrapper();
		OpenXRBdCameraImageExtension::get_singleton()->register_extension_wrapper();
		OpenXRBdBodyTrackingExtension::get_singleton()->register_extension_wrapper();
		OpenXRPicoSecureMrExtension::get_singleton()->register_extension_wrapper();
		wrappers_registered = true;
	} else if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		Engine *engine = Engine::get_singleton();
		engine->register_singleton("OpenXRBdSpatialSensingExtension", OpenXRBdSpatialSensingExtension::get_singleton());
		engine->register_singleton("OpenXRBdCameraImageExtension", OpenXRBdCameraImageExtension::get_singleton());
		engine->register_singleton("OpenXRBdBodyTrackingExtension", OpenXRBdBodyTrackingExtension::get_singleton());
		engine->register_singleton("OpenXRPicoSecureMrExtension", OpenXRPicoSecureMrExtension::get_singleton());
	}
}

void terminate_pico_openxr_spatial_module(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		Engine *engine = Engine::get_singleton();
		if (engine != nullptr) {
			if (engine->has_singleton("OpenXRBdSpatialSensingExtension")) {
				engine->unregister_singleton("OpenXRBdSpatialSensingExtension");
			}
			if (engine->has_singleton("OpenXRBdCameraImageExtension")) {
				engine->unregister_singleton("OpenXRBdCameraImageExtension");
			}
			if (engine->has_singleton("OpenXRBdBodyTrackingExtension")) {
				engine->unregister_singleton("OpenXRBdBodyTrackingExtension");
			}
			if (engine->has_singleton("OpenXRPicoSecureMrExtension")) {
				engine->unregister_singleton("OpenXRPicoSecureMrExtension");
			}
		}
		if (!wrappers_registered) {
			if (OpenXRBdSpatialSensingExtension::get_singleton() != nullptr) {
				memdelete(OpenXRBdSpatialSensingExtension::get_singleton());
			}
			if (OpenXRBdCameraImageExtension::get_singleton() != nullptr) {
				memdelete(OpenXRBdCameraImageExtension::get_singleton());
			}
			if (OpenXRBdBodyTrackingExtension::get_singleton() != nullptr) {
				memdelete(OpenXRBdBodyTrackingExtension::get_singleton());
			}
			if (OpenXRPicoSecureMrExtension::get_singleton() != nullptr) {
				memdelete(OpenXRPicoSecureMrExtension::get_singleton());
			}
		}
		wrappers_registered = false;
	}
}

extern "C" {
GDExtensionBool GDE_EXPORT pico_openxr_spatial_init(
		GDExtensionInterfaceGetProcAddress p_get_proc_address,
		GDExtensionClassLibraryPtr p_library,
		GDExtensionInitialization *r_initialization) {
	godot::GDExtensionBinding::InitObject init_obj(p_get_proc_address, p_library, r_initialization);

	init_obj.register_initializer(initialize_pico_openxr_spatial_module);
	init_obj.register_terminator(terminate_pico_openxr_spatial_module);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_CORE);

	return init_obj.init();
}
}
