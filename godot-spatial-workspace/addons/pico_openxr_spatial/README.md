# PICO OpenXR Spatial GDExtension (`pico_openxr_spatial`)

Native Godot 4 C++ GDExtension (`OpenXRExtensionWrapper`) implementing ByteDance / PICO spatial understanding extensions from the public Khronos OpenXR SDK (`release-1.1.63`):

- `XR_BD_spatial_sensing`
- `XR_BD_spatial_mesh` (in-app real-time 3D triangle mesh with `COARSE` / `MEDIUM` / `FINE` LOD and 28 semantic labels)
- `XR_BD_spatial_scene` (optional system Room Capture + semantic 3D bounding boxes/surfaces)
- `XR_BD_spatial_plane` (real-time plane tracking with orientation filters)
- `XR_EXT_future` + `XR_BD_future_progress`

## Building for Android (`arm64-v8a`)

GitHub Actions ([build-xr.yml](../../../.github/workflows/build-xr.yml)) builds `libpico_openxr_spatial.so` automatically before exporting the PICO 4 Ultra APK.

To compile locally:

```bash
git clone --branch 10.0.0-stable --depth 1 https://github.com/godotengine/godot-cpp.git /tmp/godot-cpp
git clone --branch release-1.1.63 --depth 1 https://github.com/KhronosGroup/OpenXR-SDK.git /tmp/OpenXR-SDK

export GODOT_CPP_DIR=/tmp/godot-cpp
export OPENXR_HEADERS_DIR=/tmp/OpenXR-SDK/include
scons platform=android target=template_debug arch=arm64 android_api_level=24 ndk_version=27.3.13750724
```

## GDScript Usage

Use `scripts/xr/pico_spatial_mesh_manager.gd` (attached automatically by `SpatialEnvironment`), or access `Engine.get_singleton("OpenXRBdSpatialSensingExtension")` without static class annotations so non-PICO/Desktop targets keep parsing cleanly.
