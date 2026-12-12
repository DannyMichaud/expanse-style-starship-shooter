#include "register_types.h"
#include "core/extension/gdextension_manager.h"

extern "C" GDExtensionBool broadphase_init(GDExtensionInterfaceGetProcAddress,
		GDExtensionClassLibraryPtr, GDExtensionInitialization *);

void initialize_fleet_module(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	// Register before the scene pass. Godot owns the same lifetime and
	// shutdown callbacks as on desktop, with no side module to download.
	const GDExtensionInitializationFunction init = broadphase_init;
	const auto status = GDExtensionManager::get_singleton()->load_extension_from_function("libgodot://fleet", &init);
	ERR_FAIL_COND(status != GDExtensionManager::LOAD_STATUS_OK);
}

void uninitialize_fleet_module(ModuleInitializationLevel) {}
