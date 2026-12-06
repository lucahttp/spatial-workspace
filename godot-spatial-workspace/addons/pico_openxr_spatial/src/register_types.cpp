#include "register_types.h"

#include <gdextension_interface.h>

#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "openxr_bd_spatial_sensing_extension.h"

using namespace godot;

static bool wrapper_registered = false;

void initialize_pico_openxr_spatial_module(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_CORE) {
		GDREGISTER_CLASS(OpenXRBdSpatialSensingExtension);
		OpenXRBdSpatialSensingExtension::get_singleton()->register_extension_wrapper();
		wrapper_registered = true;
	} else if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		Engine::get_singleton()->register_singleton(
				"OpenXRBdSpatialSensingExtension",
				OpenXRBdSpatialSensingExtension::get_singleton());
	}
}

void terminate_pico_openxr_spatial_module(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		Engine *engine = Engine::get_singleton();
		if (engine && engine->has_singleton("OpenXRBdSpatialSensingExtension")) {
			engine->unregister_singleton("OpenXRBdSpatialSensingExtension");
		}
		if (!wrapper_registered && OpenXRBdSpatialSensingExtension::get_singleton() != nullptr) {
			memdelete(OpenXRBdSpatialSensingExtension::get_singleton());
		}
		wrapper_registered = false;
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
