# Spatial Android Surface Bridge

Godot 4 addon for rendering native Android WebView, MediaPlayer video, and PdfRenderer into an OpenXR `Surface` on PICO 4 Ultra / Meta Quest.

## Integration (build time, automatic when placed here)

At APK export time from the Godot editor:
1. Copy `SpatialAndroidSurfaceBridge.kt` from:
   `res://addons/spatial_android_surface/SpatialAndroidSurfaceBridge.kt`
   to:
   `android/build/src/main/java/com/godot/game/SpatialAndroidSurfaceBridge.kt`

2. The class is in package `com.godot.game` and uses `@JvmStatic` methods, so it can be called from GDScript via:
   `JavaClassWrapper.wrap("com.godot.game.SpatialAndroidSurfaceBridge")`

## API from GDScript

```gdscript
var bridge: JavaClassWrapper = JavaClassWrapper.wrap("com.godot.game.SpatialAndroidSurfaceBridge")

# WebView -> OpenXR Surface (async attach)
var ok: bool = bridge.call("attachWebView", surface_id, surface, width, height, flip_y)
var state: String = bridge.call("webViewState", surface_id)  # "none" | "pending" | "ready" | "failed"
bridge.call("loadUrl", surface_id, "https://example.com")
bridge.call("loadHtml", surface_id, "<html><body><h1>Hello</h1></body></html>", "https://spatial.local/")
bridge.call("dispatchPointer", surface_id, norm_x, norm_y, action)  # 0=down,1=up,2=move,3=scrollUp,4=scrollDown
var event_json: String = bridge.call("pollWebEvent", surface_id)  # "" if none
bridge.call("goBack", surface_id)
bridge.call("goForward", surface_id)
bridge.call("reload", surface_id)
bridge.call("evalJs", surface_id, "document.body.style.backgroundColor = 'red'")

# Video
bridge.call("playVideo", surface_id, surface, "https://example.com/video.mp4")
bridge.call("pauseVideo", surface_id)
bridge.call("resumeVideo", surface_id)
bridge.call("seekVideoMs", surface_id, 5000)
bridge.call("stopVideo", surface_id)

# PDF
var page_count: int = bridge.call("openPdf", pdf_id, "/sdcard/Download/doc.pdf")
var png_bytes: PackedByteArray = bridge.call("renderPdfPagePng", pdf_id, 0, 1280)  # -> PNG
bridge.call("closePdf", pdf_id)

# Cleanup
bridge.call("releaseSurface", surface_id)
```

## Godot OpenXRCompositionLayerQuad usage (from SpatialWebPanel3D)

```gdscript
var _comp_layer: Node3D = ClassDB.instantiate("OpenXRCompositionLayerQuad")
add_child(_comp_layer)

# Enable Android Surface path
_comp_layer.set("use_android_surface", true)
_comp_layer.set("enable_hole_punch", true)
_comp_layer.set("android_surface_size", Vector2i(1280, 800))

# Wait for session_begun, then:
var surface: Object = _comp_layer.call("get_android_surface")
var bridge: JavaClassWrapper = JavaClassWrapper.wrap("com.godot.game.SpatialAndroidSurfaceBridge")
var surface_id: String = "panel_" + str(get_instance_id())
var ok: bool = bridge.call("attachWebView", surface_id, surface, 1280, 800, true)  # flip Y for OpenXR
```

## Requirements

- Godot 4.7.2+ with OpenXRAndroid vendors plugin (`godotopenxrvendors`)
- Android minSdk: 24, targetSdk: 36, compileSdk: 36
- Kotlin 2.1.21 (matching config.gradle in the Godot Android export template)
- No third-party dependencies: uses only `android.webkit.*`, `android.media.*`, `android.graphics.pdf.*`, `java.util.concurrent.*`.
