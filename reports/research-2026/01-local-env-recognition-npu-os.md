# Local Environment Recognition on XR Headsets: OS APIs, On-Device NPU Runtimes, Models, and 2D-to-3D Scene Graphs (2024–2026)

**Researcher 1 report — cross-platform state of the art, with portability notes for PICO 4 Ultra**

| Item | Value |
|---|---|
| Research cut-off | 2026-12-14 |
| Scope | Apple visionOS, Meta Horizon OS / Quest 3/3S, Android XR (Galaxy XR), PICO OS / PICO 4 Ultra, plus Magic Leap 2, HoloLens 2 and Snapdragon Spaces lessons. All major on-device runtimes and model families. No engine-specific (e.g. Godot) implementation analysis. |
| Method | Official SDK/specification docs, vendor engineering blogs, model papers/repositories, and direct extraction of Qualcomm AI Hub Workbench measurements (accessed 2026-12-14). |
| Benchmark caveat | AI Hub numbers are single-model profiles on Snapdragon XR2 Gen 2 reference hardware — **not** on a PICO 4 Ultra. They exclude camera capture, pre/post-processing, scene-graph logic, and thermal derating. Phone/VLM results are from Snapdragon 8 Elite / 8 Elite Gen 5, a faster NPU class than XR2 Gen 2. Treat all numbers as comparative, not guaranteed device FPS. |

---

## Executive summary

1. **Every modern XR OS now provides a metrically anchored room model, but none provides general open-vocabulary object understanding.** Apple exposes planes, mesh, world anchors and trained reference-object tracking; Meta exposes a static semantic Scene API plus real-time depth; Android XR exposes OpenXR spatial entities, planes, mesh, depth and geospatial poses; PICO exposes real-time semantic mesh, Room-Capture scene anchors and anchors. Arbitrary-object recognition (mug, router, valve, component) is left to application ML on all four platforms.
2. **OS-native “object tracking” is mostly peripheral tracking, not open-world recognition.** visionOS `ObjectTrackingProvider` tracks only objects for which a `.referenceobject` was trained from a USDZ in Create ML. Android XR `AugmentedObject` currently labels only `KEYBOARD`, `LAPTOP`, `MOUSE`, `UNKNOWN`; PICO dynamic object tracking covers keyboard/mouse/touchpad/peripherals; Meta’s samples build custom YOLO pipelines because Scene API does not recognise arbitrary objects.
3. **Raw camera access is the main platform differentiator.** visionOS main-camera frames are an Enterprise entitlement. Meta Passthrough Camera API is generally available with a runtime permission and provides intrinsics, extrinsics, timestamps, 60 Hz capture, 20–40 ms capture latency and up to 1728×1728 resolution. Android XR exposes depth, mesh and spatial tracking through runtime permissions. PICO’s sanctioned path is **SecureMR/SpatialML** (camera data stays in an isolated service), with a permission-gated `XR_PICO_camera_image` path documented from PICO OS 5.15.0 for PICO 4 Ultra and separate Enterprise camera APIs.
4. **On Snapdragon XR2 Gen 2, real NPU acceleration requires QNN-family tooling.** Qualcomm AI Hub measurements on XR2 Gen 2 show fully NPU-delegated YOLO11n at **≈1.9–2.4 ms**, FastSAM-S (w8a16) at **≈7.5 ms**, Depth Anything V2-Small (w8a16) at **≈33.8 ms**, SAM2.1 encoder at **≈91–109 ms** and YOLO-World detector at **≈125 ms** plus a **86–196 ms**, 1.3–1.4 GB-peak text encoder. Unity Inference Engine is **CPU/GPU only**, runs on the main thread and explicitly does not use an NPU.
5. **For open-vocabulary detection on-device, YOLOE is the best published starting point, not YOLO-World.** YOLOE-11-S reports 27.5 LVIS AP and 73.3 FPS on an iPhone 12 (CoreML), versus YOLO-Worldv2-S at 24.4 AP and 48.9 FPS. No official XR2 Gen 2 YOLOE number exists yet; YOLO-World on XR2 Gen 2 is only ~7–8 FPS for the detector, before text encoding. Keep closed-set YOLO11n/YOLOv8n as the per-frame detector and run open-vocab detection on demand.
6. **Monocular metric depth should augment, not replace, OS depth/mesh.** Depth Anything V2-Small is the only strong sub-100 ms model measured on XR2 Gen 2 (33.8 ms w8a16), but its relative/metric predictions need alignment to OS metric scale. Depth Pro (0.3 s on V100 at 1536×1536), UniDepthV2, Metric3D v2 and DSINE are too heavy or unproven for per-frame XR2 Gen 2; use them offline or as teachers. DSINE-quality normals are not needed every frame — depth-derived or mesh normals are sufficient for geometry, with plane fits for Manhattan alignment.
7. **On-device VLMs are a slow, on-demand layer.** FastVLM-0.5B is the speed leader (0.12 s TTFT at 1024×1024 on Snapdragon 8 Elite Gen 5 NPU via LiteRT/QNN, int8 weights/int16 activations). 2B-class models (InternVL3.5-2B, Moondream2, SmolVLM2-2.2B) are plausible on XR2 Gen 2 with 4-bit weights and 1.5–2.5 GB working memory, subject to profiling. Qwen2.5-VL-3B is borderline; 7B (4.4 GB at Q4) runs at ~15 tok/s on 8 Elite Gen 5 but is not a sensible interactive model on a 12 GB XR2 Gen 2 headset.
8. **2D-to-3D lifting is a solved engineering pattern, not a model problem.** Sample mask pixels, read metric depth, back-project with matched timestamp/extrinsics, transform to a gravity-aligned world frame, and track with a 3D Kalman filter + Hungarian assignment (AB3DMOT reports 207 FPS CPU for KF+Hungarian on KITTI) using 3D IoU, center/Mahalanobis distance and optional appearance. Build an object-centric scene graph in the style of ConceptGraphs/Open3DSG; VLM/LLM relation enrichment is accurate enough for on-demand queries only, not for per-frame updates.
9. **Frame pacing is a scheduling problem.** PICO 4 Ultra renders at 90 Hz (11.1 ms/frame) but PICO specs list MR/passthrough alignment at up to 72 Hz (13.9 ms/frame). Perception should run asynchronously on NPU at 5–10 Hz, tracking at frame rate on CPU (~0.2–1 ms/frame), VLM at ≤0.5–1 Hz off the critical path, with world-locked anchors, double-buffered results, no blocking GPU readbacks and explicit deadline/overrun policy.
10. **For PICO 4 Ultra, the durable architecture is:** OpenXR + PICO `XR_BD_spatial_*` adapters for geometry/anchors, SecureMR + QNN context binaries for private NPU inference, a portable C++/native scene-graph tracker above the adapters, and an optional feature-flagged camera path only where policy and OS version allow it.

---

## 1. Native OS On-Device Spatial Understanding

### 1.1 Capability snapshot

| Platform (representative device) | Native geometry & semantics | Dynamic depth / occlusion | Raw RGB access for apps | Native arbitrary-object tracking | App ML route |
|---|---|---|---|---|---|
| **Apple visionOS** (Vision Pro: M2 or M5 + R1, 16 GB) | ARKit PlaneDetection (classified), SceneReconstruction mesh, WorldTracking anchors, RoomTracking, light estimation; no object labels in mesh | Runtime-fused LiDAR + camera; RealityKit occlusion via mesh/`occlusion` materials; no public general per-frame depth provider | **Enterprise-only** main-camera `CameraFrameProvider` (left/right from visionOS 26) with entitlement + license | Reference-object tracking (`.referenceobject` trained from USDZ in Create ML); no general open-vocab detector | Core ML / MLX / Vision framework / Apple Foundation Models for text+image reasoning; camera-dependent CV requires Enterprise |
| **Meta Horizon OS — Quest 3/3S** (Snapdragon XR2 Gen 2, 8 GB) | `XR_FB_scene` static Scene Model: 2D/3D anchors + semantic labels + `GLOBAL_MESH`; MRUK queries, raycasts, placement; up to 15 rooms | Depth API (`XR_META_environment_depth`) real-time per-eye depth maps on Quest 3/3S for dynamic occlusion; needs passthrough + `USE_SCENE`; lags in fast motion | **Yes** — Passthrough Camera API (`HEADSET_CAMERA` or `CAMERA`), Camera2/Unity/Unreal, 60 Hz, 20–40 ms latency, up to 1728×1728 | No general arbitrary-object API; custom CV via PCA | Unity Inference Engine (CPU/GPU, no NPU), custom native QNN/ORT/LiteRT engine, ExecuTorch; NPU access is not surfaced by Unity sample |
| **Android XR — Galaxy XR** (Snapdragon XR2+ Gen 2, 16 GB) | ARCore for Jetpack XR 1.0: planes with floor/wall/ceiling/table labels, anchors, hit-test, persistence, geospatial VPS; OpenXR `XR_EXT_spatial_entity` + mesh/object/raycast extensions; `XR_ANDROID_scene_meshing` | Per-eye depth maps in `RAW_ONLY` / `SMOOTH_ONLY` / `SMOOTH_AND_RAW` modes with confidence (meters, 0–255) under `SCENE_UNDERSTANDING_FINE` | Depth/mesh via runtime permissions; OpenXR depth texture; passthrough camera access is OEM/runtime-scoped | `AugmentedObject`: `KEYBOARD`, `LAPTOP`, `MOUSE`, `UNKNOWN`; predefined object tracking extension; no app-supplied 3D reference objects in public docs | Native C++/Kotlin with LiteRT/ExecuTorch/ORT QNN; no first-party Unity NPU inference layer documented here |
| **PICO OS — PICO 4 Ultra** (Snapdragon XR2 Gen 2, 12 GB) | `XR_BD_spatial_mesh`: real-time mesh, semantic labels, LOD, ~5 m radius; `XR_BD_spatial_scene`: Room Capture scene anchors (read-only, furniture labels); anchors/shared anchors | iToF + stereo VST; real-time mesh and SecureMR depth operators; no documented generic per-frame depth texture API for third-party apps | **Permission-gated** `XR_PICO_camera_image` on PICO 4 Ultra OS ≥5.15.0 (`CAMERA`); Enterprise camera APIs; otherwise SecureMR | Dynamic object tracking for keyboard/mouse/touchpad/PICO Keyboard; Motion Tracker object mode; no arbitrary open-vocab API | **SecureMR/SpatialML**: TFLite (CPU/GPU/NPU) and QNN context binaries in an isolated service; explicit readback with permissions |
| **Magic Leap 2** (AMD Zen 2 + RDNA 2 compute pack, 16 GB) | World Reconstruction from 3 world cameras + ToF; planes/mesh; open sensor APIs | ToF depth camera 544×480, short-range 60 Hz, long-range 5 Hz up to 7.5 m; raw access | **Yes** — VCam 12.6 MP (4K30 / 1080p60), world cams, depth, eye cams via ML SDK / Android APIs | No built-in open-vocab; custom CV | Custom native; CPU/GPU x86 + CVIP (CVIP not app-accessible); no Hexagon NPU ecosystem |
| **HoloLens 2** (Snapdragon 850 + HPU, 4 GB; discontinued 2024, support ends 2027-12-31) | Spatial Mapping (low-latency cached bubble) + Scene Understanding snapshots: quads, watertight meshes, WorldMesh; labels floor/wall/ceiling/platform/world/unknown | Spatial mapping mesh; no modern depth-texture API comparable to Quest/Android XR | Research-mode camera access only | No general object tracking | Custom native/Unity with CPU/DSP; ecosystem frozen |

### 1.2 Apple visionOS

**APIs and capabilities**

- ARKit in visionOS exposes independent data providers on an `ARKitSession`: `WorldTrackingProvider` (6DoF device pose + persisted `WorldAnchor`), `PlaneDetectionProvider` (horizontal/vertical/slanted planes with semantic classification such as table/floor/wall/ceiling), `SceneReconstructionProvider` (`MeshAnchor` geometry), and `ObjectTrackingProvider` (`ObjectAnchor` for reference objects). The current ARKit capability set also includes room tracking, light estimation, barcode scanning, accessory tracking and camera frames ([ARKit in visionOS](https://developer.apple.com/documentation/arkit/arkit-in-visionos)).
- **Plane detection** is lightweight and classified; **scene reconstruction** is the heavy path. Apple explicitly recommends low-priority tasks for mesh generation and notes that plane detection flattens/smooths reconstructed mesh regions ([Incorporating real-world surroundings](https://developer.apple.com/documentation/visionos/incorporating-real-world-surroundings-in-an-immersive-experience)). Reconstruction requires `NSWorldSensingUsageDescription` and the `worldSensing` authorization.
- **Object tracking** (visionOS 2+) takes USDZ-derived `.referenceobject` files generated in Create ML. `ObjectAnchor` reports the object pose plus an axis-aligned bounding box and the reference object. Default tracking rate is low; `ReferenceObject.Configuration.highFrameRateTrackingEnabled` opts into higher-rate tracking at increased power/performance cost. Maximum instances and detection parameters are adjustable only under an Enterprise entitlement (`com.apple.developer.arkit.object-tracking-parameter-adjustment.allow`) ([Using a reference object with ARKit](https://developer.apple.com/documentation/visionos/using-a-reference-object-with-arkit-in-visionos); [Exploring object tracking](https://developer.apple.com/documentation/visionos/exploring_object_tracking_with_arkit); [WWDC24 session 10100](https://developer.apple.com/videos/play/wwdc2024/10100)).
- **Sensor fusion:** Vision Pro’s sensor suite includes two main cameras, six world-facing tracking cameras, four eye-tracking cameras, TrueDepth, LiDAR, four IMUs and a flicker sensor; R1 ingests 12 cameras, five sensors and six microphones and targets 12 ms photon-to-photon latency ([Apple Vision Pro specs](https://support.apple.com/en-us/117810)). Third-party apps receive OS-derived planes/mesh/anchors, not raw LiDAR points. OptoFidelity independently measured ~11 ms see-through latency ([OptoFidelity benchmark](https://www.optofidelity.com/insights/blogs/apple-vision-pro-benchmark-test-1-see-through-latency-photon-to-photon)).
- **Camera access:** `CameraFrameProvider` with the “main” video format requires the Enterprise entitlement `com.apple.developer.arkit.main-camera-access.allow` plus a valid Enterprise license. WWDC25 expanded it to individual left/right cameras for stereo analysis. Normal App Store apps have no raw camera path ([Accessing the main camera](https://developer.apple.com/documentation/visionos/accessing-the-main-camera); [WWDC24 enterprise APIs](https://developer.apple.com/videos/play/wwdc2024/10139); [WWDC25 spatial business apps](https://developer.apple.com/videos/play/wwdc2025/223)).
- **Foundation Models:** From visionOS 26, the Foundation Models framework exposes Apple Foundation Models. Apple’s docs list on-device **AFM Core (3B, 4–8K context)** and, on newer OS/hardware, **AFM Core Advanced (20B, 8K context)**, plus Private Cloud Compute; multimodal image prompts and Vision-framework OCR/barcode tools are integrated ([Detecting available Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models); [Foundation Models](https://developer.apple.com/documentation/foundationmodels)). This is a system reasoning layer, not an arbitrary-object detector or a spatial scene graph. For custom models, Core ML and MLX are the practical Apple-silicon runtimes; Apple already distributes a Core ML conversion of Depth Anything V2-Small ([Apple Core ML models](https://developer.apple.com/machine-learning/models/); [coreml-depth-anything-v2-small](https://huggingface.co/apple/coreml-depth-anything-v2-small)).
- **What is missing for app developers:** open-vocabulary object recognition, arbitrary instance segmentation, and “find any X” queries. A developer must combine Vision framework/Core ML with their own model or use reference-object tracking. Reference-object training is per-asset and Apple-only.

**Portability to PICO 4 Ultra / OpenXR**

- Portable concept: **static classified planes + metric mesh + world anchors as the geometric prior**; map `PlaneAnchor`/`MeshAnchor` → PICO `XR_BD_spatial_mesh` / plane provider; `WorldAnchor` → `XR_BD_spatial_anchor`; `ObjectTrackingProvider` has no direct PICO equivalent for arbitrary objects (PICO tracks peripherals, not trained reference objects).
- Not portable: ARKit provider APIs, RealityKit occlusion materials, `.referenceobject`/Create ML pipeline, Foundation Models, Enterprise camera entitlement. On PICO, substitute SecureMR/QNN models and the app scene graph described in Section 3.

### 1.3 Meta Horizon OS / Quest 3

**APIs and capabilities**

- **Scene API (`XR_FB_scene`)** is the OS-owned, static spatial model built by user-driven Space Setup. A Scene Model is a set of Scene Anchors, each with semantic labels and geometric components (2D boundary/plane, 3D bounding box, and optionally `GLOBAL_MESH` triangle mesh). Meta documents labels for room structure (`CEILING`, `DOOR_FRAME`, `FLOOR`, `INVISIBLE_WALL_FACE`, `WALL_ART`, `WALL_FACE`, `WINDOW_FRAME`) and contents (`COUCH`, `TABLE`, `BED`, `LAMP`, `PLANT`, `SCREEN`, `STORAGE`, `OTHER`). The OS supports up to 15 rooms. Scene Model is shared by apps and queried through `OVRAnchor`, MRUK or OpenXR ([OpenXR Scene Overview](https://developers.meta.com/horizon/documentation/native/android/openxr-scene-overview); [Scene understanding design](https://developers.meta.com/vr/design/mr-design-scene); [Semantic labels](https://developers.meta.com/vr/documentation/unreal/unreal-scene-supported-semantic-labels)).
- **MRUK (Mixed Reality Utility Kit)** wraps Scene API with room/anchor objects, semantic label queries, free-space/floor/wall spawn-point search, raycasting without Unity physics, room containment tests, parent/child anchor relationships and rendering/placement helpers ([MRUK features](https://developers.meta.com/horizon/documentation/unity/unity-mr-utility-kit-features); [Unreal MRUK overview](https://developers.meta.com/horizon/documentation/unreal/unreal-mr-utility-kit-overview)).
- **Environment Depth API** supplies real-time per-eye depth textures on Quest 3/3S for dynamic occlusion (hands, people, pets) through `XrEnvironmentDepthSwapchainMETA`; each acquisition returns pose, FOV, near/far planes and display time. It requires passthrough and `USE_SCENE`; Meta recommends combining it with Scene Model because depth alone is less stable on large planes, and documents lag during fast motion and z-fighting near surfaces ([OpenXR Depth API](https://developers.meta.com/horizon/documentation/native/android/mobile-depth/); [Depth API FAQ](https://latest.developers.meta.com/horizon/documentation/unity/unity-depthapi-troubleshooting-faq/); [Occlusions overview](https://latest.developers.meta.com/horizon/documentation/unity/unity-depthapi-occlusions/)).
- **Passthrough Camera API (PCA)** is the main developer-facing RGB path. It sits on Android Camera2, gives left/right forward passthrough camera streams, intrinsics, extrinsics, per-frame timestamps, and `ViewportPointToRay`/world-to-viewport helpers. Documented performance: **60 Hz, 20–40 ms image capture latency, ~1–2% GPU overhead per streamed camera, ~45 MB memory overhead, max 1728×1728 on Quest 3/3S with Horizon OS v209+**; earlier resolutions include 1280×960 and 1280×1280 ([PCA overview](https://developers.meta.com/horizon/documentation/unity/unity-pca-overview); [PCA in Unity](https://developers.meta.com/horizon/documentation/unity/unity-pca-documentation)).
- **Meta’s own reference pipeline:** The `Unity-PassthroughCameraApiSamples` MultiObjectDetection sample runs **YOLOv9t** as a `.sentis` model quantized to Uint8 (~2.3 MB, 80 COCO classes) with NMS baked in, asynchronously splits inference across frames (`K_Layers Per Frame`), casts the box center through MRUK `EnvironmentRaycaster` using Depth API, and creates persistent `OVRSpatialAnchor` markers. Unity Inference Engine 2.2.1 is documented as **CPU/GPU only**: “Currently, Inference Engine doesn’t use NPU or hardware acceleration… runs on the main thread” ([Multi Object Detection sample](https://developers.meta.com/horizon/documentation/unity/unity-sample-camera-object-detection); [Unity Inference Engine with PCA](https://developers.meta.com/vr/documentation/unity/unity-pca-sentis/); [Unity Inference Engine backends](https://docs.unity3d.com/Packages/com.unity.ai.inference@2.2/manual/how-inference-engine-runs-a-model.html)).
- **Privacy/UX constraints:** `horizonos.permission.HEADSET_CAMERA` limits access to passthrough cameras; `android.permission.CAMERA` grants both passthrough and avatar cameras. Passthrough must be enabled; PCA images are Device User Data under Meta’s Developer Data Use Policy; image time is a capture timestamp, not “now” — detections must be transformed using the matching camera pose.
- **Other PCA model paths:** because PCA is built on Camera2, the same frames can be fed to native ONNX Runtime/LiteRT/MediaPipe or custom QNN engines via an Android/native plugin; MediaPipe/ONNX are not part of the official Unity sample, whose only on-device runtime is Unity Inference Engine (Sentis). On Meta hardware, real NPU acceleration for custom models requires bypassing Unity Inference Engine with a native QNN/ORT/LiteRT/ExecuTorch integration.

**Portability to PICO 4 Ultra / OpenXR**

- Portable patterns: static semantic room graph + real-time depth for dynamic occlusion + timestamped RGB + raycast-to-world + spatial anchors. These map cleanly onto PICO `XR_BD_spatial_mesh` / `XR_BD_spatial_scene`, SecureMR `uvTo3DInCameraSpace`, and `XR_BD_spatial_anchor`.
- Not portable: `XR_FB_scene`, `XR_META_environment_depth` (PICO has its own depth pipeline, not `XR_META`), MRUK code, `horizonos.permission.HEADSET_CAMERA`. The Meta sample’s use of Unity Inference Engine is also non-portable as a *performance* strategy: it leaves the Hexagon NPU idle.

### 1.4 Android XR (Google / Samsung)

**Platform and device baseline**

- Galaxy XR is the first Android XR headset (announced 2025-10-22): Snapdragon XR2+ Gen 2, 16 GB RAM / 256 GB, 3552×3840 micro-OLED per eye, 60/72 Hz default/90 Hz, two high-resolution passthrough cameras, six world-facing tracking cameras, four eye-tracking cameras, five IMUs, one depth sensor, one flicker sensor ([Samsung Galaxy XR announcement](https://news.samsung.com/global/introducing-galaxy-xr-opening-new-worlds)). Android XR is designed to scale to wired XR glasses and AI glasses.
- Android XR supports **OpenXR 1.1** plus vendor extensions, and offers the higher-level **Jetpack XR SDK** (ARCore for Jetpack XR, Jetpack SceneCore, Jetpack Compose for XR). ARCore for Jetpack XR reached **1.0.0 stable on 2026-10-21** ([ARCore for Jetpack XR releases](https://developer.android.com/jetpack/androidx/releases/xr-arcore)).

**Perception APIs**

- **ARCore for Jetpack XR** provides motion tracking, persistent anchors, hit testing, planes with semantic labels (`WALL`, `FLOOR`, `CEILING`, `TABLE`), depth maps, hands, face, device pose and geospatial poses. It is built on the OpenXR-backed perception stack, not the phone ARCore stack; it currently supports only Android XR ([Jetpack XR SDK](https://developer.android.com/develop/xr/jetpack-xr-sdk); [Detect planes](https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/planes)).
- **Depth:** `Config.setDepthEstimation(...)` supports `DISABLED`, `RAW_ONLY`, `SMOOTH_ONLY` and `SMOOTH_AND_RAW`. Raw maps are more accurate but may be partial; smooth maps are per-pixel but interpolated. Depth is in metres; confidence is 0–255. Enabling any depth mode requires `android.permission.SCENE_UNDERSTANDING_FINE` ([Retrieve depth](https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/depth)).
- **Scene meshing:** `XR_ANDROID_scene_meshing` (OpenXR vendor extension) provides snapshot-based submeshes with optional vertex normals and semantic label sets; requires `SCENE_UNDERSTANDING_FINE`. Snapshots are time-stamped and submesh IDs are not guaranteed stable across sessions ([XR_ANDROID_scene_meshing](https://developer.android.com/develop/xr/openxr/extensions/XR_ANDROID_scene_meshing)).
- **Geospatial:** ARCore for Jetpack XR Geospatial uses device sensors + GPS + Google Visual Positioning Service (VPS); docs claim sub-metre positional and sub-degree orientation accuracy where VPS is available ([Geospatial API](https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/geospatial)).
- **Objects/peripherals:** `AugmentedObject` reports pose, extents and one of four categories: `KEYBOARD`, `LAPTOP`, `MOUSE`, `UNKNOWN` ([AugmentedObject API](https://developer.android.com/reference/androidx/xr/arcore/AugmentedObject); [AugmentedObjectCategory](https://developer.android.com/reference/androidx/xr/runtime/AugmentedObjectCategory)). The OpenXR extension `XR_ANDROID_spatial_object_tracking` explicitly tracks a **predefined set** “without requiring an input dataset from the application” — i.e. not user-trained 3D reference objects.
- **OpenXR spatial entity ecosystem:** `XR_EXT_spatial_entity` is a unified foundation for discovery, querying and tracking spatial entities (planes, meshes, bounding boxes, images, markers, annotations) with components, anchors, raycasts and persistence. Android XR implements planes (`XR_EXT_spatial_plane_tracking`), mesh (`XR_EXT_spatial_mesh_tracking`), predefined objects (`XR_EXT_spatial_object_tracking`), image/marker tracking, spatial anchors, `XR_ANDROID_spatial_annotation_tracking`, `XR_ANDROID_spatial_discovery_raycast` and `XR_ANDROID_depth_texture`. The 2026 `SpatialAnnotation` API adds tracking of arbitrary bounded 3D quads from camera image buffers ([Android XR OpenXR extensions](https://developer.android.com/develop/xr/openxr/extensions); [XR_EXT_spatial_entity](https://developer.android.com/develop/xr/openxr/extensions/XR_EXT_spatial_entity); [SpatialAnnotation API](https://developer.android.com/jetpack/androidx/releases/xr-runtime)).
- **Gemini / Project Astra:** Gemini is integrated at platform level and can reason about what the user sees, but it is a system assistant experience (with cloud/Private Cloud routing), not an API that returns local open-vocabulary instance detections or 3D OBBs to apps ([Google I/O 2025 Android XR](https://blog.google/products-and-platforms/platforms/android/android-xr-gemini-glasses-headsets/)).

**Portability to PICO 4 Ultra / OpenXR**

- `XR_EXT_spatial_entity` is the most portable *conceptual* model for a cross-vendor layer: entities + components + spatial capabilities + anchors + async queries. But PICO 4 Ultra currently exposes **`XR_BD_spatial_*` vendor extensions**, not `XR_EXT_spatial_entity`. An adapter should translate both to a common internal `SpatialEntity`/`Surface`/`Anchor` model.
- `XR_ANDROID_depth_texture` / `XR_ANDROID_scene_meshing` map conceptually to PICO mesh provider + SecureMR depth/stereo operators; neither API is portable code.
- Android XR’s static + dynamic distinction is a useful design precedent: geometry snapshots/meshes at low frequency, depth/planes per frame, predefined peripheral objects only, app ML for everything else.

### 1.5 PICO OS / PICO 4 Ultra

**Hardware baseline**

- PICO 4 Ultra: Snapdragon XR2 Gen 2, 12 GB RAM, 256 GB, 2160×2160 per eye, 90 Hz display, 105° FOV, Wi-Fi 7, 5700 mAh, **2× 32 MP colour passthrough cameras, 1× iToF depth camera, 4× environment tracking cameras**. PICO lists 8 MP / 20.6 PPD passthrough and **MR image frame alignment up to 72 Hz** ([PICO devices](https://developer.picoxr.com/document/discover/xr-devices)). PICO 4 Ultra Enterprise adds enterprise services and enterprise camera access; PICO’s 2024 launch positioned “exclusive camera data access” as an enterprise-model differentiator ([PICO 4 Ultra Enterprise](https://www.picoxr.com/global/about/newsroom/pico-4-ultra-enterprise)). PICO OS 6 / Project Swan (newer generation, 2026) uses a different dual-chip architecture and should not be assumed to match PICO 4 Ultra behaviour.

**OpenXR spatial stack**

- PICO runtime is conformant to OpenXR 1.1 (PICO OS 5.12+ for 4 Ultra) and supports `XR_BD_spatial_sensing` as the family entry point. `XrSenseDataProviderTypeBD` enumerates providers: `ANCHOR`, `SCENE`, `MESH`, `PLANE`, `LIGHT_ESTIMATION`, `DYNAMIC_OBJECT` ([XrSenseDataProviderTypeBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSenseDataProviderTypeBD.html); [Khronos PICO extension support matrix](https://github.khronos.org/OpenXR-Inventory/runtime_extension_support.html)).
- **`XR_BD_spatial_mesh`:** real-time scanning of the real-world scene into triangle meshes with vertices, indices, mesh bounding box and semantic classifications; multiple LODs; ~5 m radius around the HMD for real-time reads; updates as the user looks around. PICO recommends freezing/caching mesh data and stopping the provider when real-time updates are no longer needed ([Spatial Mesh — PICO](https://developer.picoxr.com/document/unity-openxr/spatial-mesh)). Permission: `com.picovr.permission.SPATIAL_DATA` ([PICO spatial data permission](https://developer.picoxr.com/document/unity/spatial-data-permission-control); [XrSystemSpatialMeshPropertiesBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSystemSpatialMeshPropertiesBD.html)).
- **`XR_BD_spatial_scene`:** data comes from the system **Room Capture** app, not live app capture. Room Capture guides a pre-scan and produces read-only scene anchors with semantic labels such as ceiling, floor, wall, door, window, opening, table, sofa, chair, curtain, cabinet, bed, plant, screen, etc., with 2D/3D components ([Scene Capture — PICO](https://developer.picoxr.com/document/unity/scene-capture); [PICO 4 Ultra MR features](https://developer.picoxr.com/blog/pico4-ultra-mr-features/)). Apps query by semantic label and cannot modify scene anchors.
- **Anchors:** `XR_BD_spatial_anchor`, `XR_BD_spatial_anchor_persistence` and shared spatial anchors; PICO 4 Ultra requires OS 5.11+ in the Unity OpenXR docs ([Spatial Anchor — PICO](https://developer.picoxr.com/document/unity-openxr/spatial-anchor)).
- **Dynamic object tracking:** PICO SDK 3.x/OS 5.13+ exposes peripheral tracking for standard keyboards, PICO Keyboard, mouse, PICO Touchpad and laptop keyboards: stable `uuid`, pose, `box3D`, `sphereRadius`, peripheral metadata. PICO warns objects may briefly be lost or re-identified and recommends keying state by `uuid` ([Object tracking — PICO](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/object-tracking)). PICO Motion Tracker can also be used in “Object Tracking” mode for attached objects, with ~1 m range and line-of-sight limits ([Object Tracking — Motion Tracker](https://developer.picoxr.com/document/unity/object-tracking/)). There is **no open-vocabulary arbitrary-object API**.

**SecureMR / SpatialML (the key PICO differentiator for custom CV)**

- **Architecture:** SecureMR is an OpenXR vendor extension (`XR_PICO_secure_mixed_reality`) and an isolated runtime service that can access RGB and depth data while the host application never receives raw camera data by default. The app submits models/pipelines; the service executes camera access, pre-processing, inference, post-processing and optionally rendering inside the secure environment. Data is represented as **tensors**, through **operators** grouped into **pipelines**; most intermediate tensors are application-writeable but not readable ([Introducing SecureMR](https://developer.picoxr.com/news/introducing-securemr); [SecureMR overview](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/securemr-overview/); [PICO native extensions](https://developer.picoxr.com/document/native/release-notes/)).
- **Model execution:** `ModelInferenceType` supports `LITE_RT_CPU`, `LITE_RT_GPU` and `LITE_RT_NPU` for TensorFlow Lite FlatBuffer models; PICO also supports **QNN context binaries** (`SecureMRModelType.QnnContextBinary`). The SecureMR conversion Docker converts PyTorch/TFLite/ONNX models to QNN context binaries (with optional `custom_io` layout mapping) and profiles them on-device ([runModelInference docs](https://developer.picoxr.com/spatial-api/6.1.9/spatialml/securemr/com.pico.spatial.ml.securemr/-pipeline/run-model-inference.html); [Convert and profile models for SecureMR](https://developer.picoxr.com/document/unity/profile-securemr-models); [Create a QNN model](https://developer.picoxr.com/document/native/create-a-qnn-model-to-run-algorithms); [SecureMR use cases](https://developer.picoxr.com/document/unity/securemr-use-cases)).
- **Spatial operators:** `RectifiedVSTAccess` returns rectified left/right RGB tensors, capture timestamp and camera intrinsic matrix; `uvTo3DInCameraSpace` estimates metric 3D coordinates from 2D left-eye points using the iToF depth sensor plus stereo RGB parallax (takes UV, timestamp, camera matrix, left and right images) ([rectifiedVSTAccess](https://developer.picoxr.com/spatial-api/6.3.4/spatialml/securemr/com.pico.spatial.ml.securemr/-pipeline/rectified-v-s-t-access.html); [uvTo3DInCameraSpace](https://developer.picoxr.com/spatial-api/6.1.9/spatialml/securemr/com.pico.spatial.ml.securemr/-pipeline/uv-to3-d-in-camera-space.html)). This is directly useful for 2D→3D lifting without writing your own stereo/depth fusion.
- **Readback:** Newer docs expose an explicit readback path for global tensors, allowed when the proper camera or spatial-data permissions are granted; the `readback` sample reads camera imagery and tensor content back from the SecureMR server. This is an explicit privacy boundary — readback is possible, but should be used only where needed ([Privacy and data boundaries](https://developer.picoxr.com/document/pico-unity-spatialml/concepts-privacy-and-data-boundaries/); [SpatialML-Samples](https://github.com/Pico-Developer/SpatialML-Samples)).
- **Official samples:** YOLOv11 detection (Qualcomm AI Hub YOLOv11), MediaPipe face detection, MediaPipe pose, MNIST, Rubik’s cube, whack-a-mole, stylize. No official FPS/latency figures are published for these on PICO 4 Ultra; the XR2 Gen 2 AI Hub numbers above are the closest compute proxy.

**Raw camera APIs (consumer vs Enterprise nuance)**

- **PICO user-device camera API:** From **PICO OS 5.15.0** on PICO 4 Ultra (and PICO OS 6 on Project Swan), `PXR_CameraImage` wraps the OpenXR extension **`XR_PICO_camera_image`** (with `XR_EXT_future` async). It enumerates cameras (`RGB_LEFT`, `RGB_RIGHT`, etc.), queries resolutions/formats/FPS/model, creates camera device and capture session, reads intrinsics/extrinsics, acquires/releases raw image buffers. Manifest permission required: `android.permission.CAMERA` ([Camera image data (user device)](https://developer.picoxr.com/document/unity/camera-image-data-management)).
- **`XR_BD_camera_image`** is the ByteDance-registered Khronos extension with an equivalent camera-enumeration/capture/acquire data model (registered extension 756; depends on `XR_EXT_future`) ([XR_BD_camera_image](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_camera_image.html)). PICO’s current Unity user-device docs name the PICO-branded extension; older SDKs/runtimes may expose the BD-branded one. Feature-detect at runtime and do not hard-code one spelling.
- **Enterprise camera APIs:** PICO 4 Ultra Enterprise has additional camera interfaces (e.g., `OpenCameraAsyncfor4U`, `Configurefor4U`, `StartPreviewfor4U`, frame-buffer/image-data APIs) listed as supporting only PICO 4 Ultra Enterprise (`SDK 3.1.0` release notes). The 2024 Enterprise launch framed exclusive camera access as enterprise-only.
- **Practical interpretation:** The 2026 user-device `XR_PICO_camera_image` path is real and permission-gated, but PICO’s public messaging and store policy have historically treated raw camera data as sensitive/Enterprise-oriented. For a consumer PICO 4 Ultra deployment, plan for **SecureMR as the default** and treat raw camera as a feature-flagged path conditional on OS ≥5.15, `CAMERA` permission, region/store policy and PICO confirmation.

**Gaps and risks on PICO 4 Ultra**

- No official SecureMR latency/throughput benchmark; must measure.
- OS version fragmentation across 5.11, 5.12, 5.13, 5.15 and PICO OS 6 / Project Swan; extension availability must be queried, not assumed.
- `XR_BD_spatial_scene` data is read-only and requires a user pre-scan; `XR_BD_spatial_mesh` is real-time but local (~5 m) and costs system overhead while running.
- PICO’s OpenXR extensions are vendor-specific; they are not a cross-vendor standard.

### 1.6 Magic Leap 2, HoloLens 2, Snapdragon Spaces — lessons learned

- **Magic Leap 2 (open sensors, bespoke compute).** ML2 exposes an unusually rich sensor set to apps: 1× 12.6 MP video camera (4K30 or 1080p60), 3× 1016×1016 world cameras (30 Hz, 60 Hz dual-exposure), 1× ToF depth camera (native 640×240, reported 544×480 interpolated; 60 Hz short-range 0.2–0.7 m and 5 Hz long-range up to 7.5 m at 90% reflectivity), 4 eye cameras, and a compute pack with x86 Zen 2 4c/8t, RDNA 2 8 CU, 16 GB LPDDR5 and a 14-core CVIP block **not accessible to app developers** ([Magic Leap 2 sensors](https://developer-docs.magicleap.cloud/docs/device/hardware/sensors/); [Magic Leap 2 specs PDF](https://www.tdsynnex.com/na/us/magic-leap/wp-content/uploads/sites/85/2024/05/Magic-Leap-2_Full-Technology-Specifications_190224_English_5.9.pdf)). Lesson: raw RGB-D access lets you build a bespoke YOLO+SAM pipeline (there are community YOLOv8-on-ML2 demos), but you own calibration, tracking, compute scheduling and thermal management; x86/RDNA2 has no Hexagon-class NPU ecosystem.
- **HoloLens 2 (static semantic snapshots are expensive).** Microsoft’s Scene Understanding generates on-demand snapshots of watertight environment meshes, placement quads and an aligned spatial-mapping mesh; the docs state conversion can take **seconds for medium spaces (~10×10 m) to minutes for large spaces (~50×50 m)** and runs in a separate CPU process. For low-latency occlusion, Microsoft itself recommends the older Spatial Mapping API instead ([Scene Understanding overview](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/unity/scene-understanding-sdk); [Scene understanding design](https://learn.microsoft.com/en-us/windows/mixed-reality/design/scene-understanding); [Spatial mapping](https://learn.microsoft.com/en-us/windows/mixed-reality/design/spatial-mapping)). Lesson: do not make a full semantic snapshot a prerequisite for interaction; keep a fast geometric layer (planes/mesh/depth) separate from slower semantic enrichment. Microsoft ended HoloLens production in 2024 and support ends 2027-12-31 — a dead-end for new spatial apps ([The Verge](https://www.theverge.com/2024/10/1/24259369/microsoft-hololens-2-discontinuation-support)).
- **Snapdragon Spaces (cross-device OpenXR layer, not a capability guarantee).** Snapdragon Spaces SDK provides plane detection, spatial mapping/meshing, image tracking, object recognition/anchor features over OpenXR/Unity/Unreal ([Snapdragon Spaces](https://spaces.qualcomm.com/); [Spatial Mapping and Meshing](https://spaces.qualcomm.com/all/introducing-spatial-mapping-meshing/)). Its value is portability across Snapdragon XR devices; its limit is that features vary by device/OEM and often lag first-party SDKs. The durable Qualcomm layer is the NPU/AI Hub/QNN toolchain, not the XR SDK abstraction alone.
- **Cross-platform synthesis:** The common primitives are (1) **structural geometry** (planes/mesh/room graph), (2) **per-frame depth/pose**, (3) **anchors/persistence**, and (4) **peripheral object tracking**. None supplies open-world semantic understanding. A portable product architecture should own (5) **app-level ML (detection/segmentation/depth/VLM)** and (6) **a 3D object/scene graph** above thin OS adapters.

---

## 2. Best Local On-Device AI/CV Models and NPU Runtimes

### 2.1 Snapdragon XR2 Gen 2 compute baseline and AI Hub measurements

Qualcomm’s XR2 Gen 2 platform brief claims 8× AI performance versus XR2 Gen 1, support for 10 concurrent cameras, a dedicated hardware-accelerated CV block, improved INT8 acceleration, fused AI accelerator with Hexagon vector/scalar/matrix units, and an 8 MB system cache ([XR2 Gen 2 product brief](https://docs.qualcomm.com/bundle/publicresource/87-73689-1_REV_A_Snapdragon_XR2_Gen_2_Platform_Product_Brief.pdf)). Qualcomm does not publish a TOPS figure for XR2 Gen 2; measured model latency is more useful.

The tables below are extracted from Qualcomm AI Hub model pages on 2026-12-14. As of AI Hub release notes, **Snapdragon XR2 Gen 2 is itself a profiled target device** (XR proxy devices were retired). AI Hub’s “inference time” is the Workbench profile estimate for one model; peak memory is the model profile range, not total app memory. All listed profiles fully delegated layers to NPU unless noted.

| Model (input; precision; runtime) | XR2 Gen 2 latency | Peak memory | Notes |
|---|---:|---:|---|
| MobileNetV2, 224², w8a8, TFLite | 0.47 ms | 56 MB | Baseline CNN; 104 NPU layers |
| YOLOv8n-Detection, 640², w8a8, TFLite | 1.55 ms | 59 MB | QNN DLC 2.11 ms / 62 MB; ONNX 1.81 ms / 77 MB |
| **YOLO11n-Detection, 640², w8a8, TFLite** | **1.89 ms** | 64 MB | QNN DLC 2.43 ms / 67 MB; ONNX 2.15 ms / 81 MB; float ONNX 10.23 ms / 207 MB; w8a16 ONNX 6.86 ms / 217 MB |
| YOLO11n-Segmentation, 640², w8a16, ONNX | 7.67 ms | 231 MB | Float TFLite 8.65 ms / 95 MB; float QNN DLC 8.62 ms / 88 MB |
| YOLO-World (yolov8s-worldv2) detector, 640², w8a8, TFLite | 125.7 ms | 162 MB | QNN DLC 131.8 ms / 290 MB; ONNX 124.8 ms / 179 MB; float ~119–120 ms |
| YOLO-World text encoder, w8a8, ONNX | 85.8 ms | 1282 MB | TFLite 107.1 ms / 1274 MB; QNN DLC 196.3 ms / 1438 MB; float 371–383 ms / 1.4–1.6 GB |
| FastSAM-S, 640², w8a16, QNN DLC | 7.48 ms | 231 MB | ONNX 9.38 ms / 260 MB; float QNN DLC 13.4 ms / 204 MB |
| FastSAM-X, 640², w8a16, QNN DLC | 44.1 ms | 407 MB | Float QNN DLC 77.4 ms / 372 MB |
| SAM2.1 (hiera-t) **encoder**, w8a8, ONNX | 91.4 ms | 1948 MB | TFLite 108.9 ms / 2048 MB; QNN DLC 100.7 ms / 1892 MB |
| SAM2.1 **decoder**, w8a8, QNN DLC | 3.25 ms | 111 MB | ONNX 3.58 ms / 144 MB |
| **Depth Anything V2-Small, 518², w8a16, ONNX** | **33.8 ms** | 514 MB | Float ONNX 72.9 ms / 507 MB; float TFLite 66.1 ms / 469 MB; float QNN DLC 74.6 ms / 496 MB |
| Depth Anything V3-Small, 518², float, ONNX | 88.3 ms | 580 MB | No quantized variant profiled; TFLite 98.8 ms / 549 MB; QNN DLC 95.8 ms / 564 MB |

Sources: AI Hub model pages: [YOLO11-Detection](https://aihub.qualcomm.com/models/yolov11_det), [YOLO11-Segmentation](https://aihub.qualcomm.com/models/yolov11_seg), [YOLOv8-Detection](https://aihub.qualcomm.com/models/yolov8_det), [YOLO-WORLD](https://aihub.qualcomm.com/models/yolo_world), [FastSAM-S](https://aihub.qualcomm.com/models/fastsam_s), [FastSAM-X](https://aihub.qualcomm.com/models/fastsam_x), [SAM2](https://aihub.qualcomm.com/models/sam2), [Depth-Anything-V2](https://aihub.qualcomm.com/models/depth_anything_v2), [Depth-Anything-V3](https://aihub.qualcomm.com/models/depth_anything_v3), [MobileNetV2](https://aihub.qualcomm.com/models/mobilenet_v2). Also [AI Hub release notes](https://workbench.aihub.qualcomm.com/docs/hub/release_notes.html).

**Reading the numbers**

- YOLO11n w8a8 at ~2 ms is cheap enough to run at 10–15 Hz with negligible frame-budget impact. Float YOLO11n is ~10 ms ONNX / 7.1 ms TFLite — still usable, but 4–5× the NPU cost and 3× memory.
- DAv2-S w8a16 at ~34 ms (≈29 Hz continuous) with ~0.5 GB peak is viable at 5–10 Hz, but competing with rendering/OS for shared memory bandwidth; float is ~66–75 ms.
- SAM2.1’s encoder is ~0.1 s and ~1.9 GB peak: use only on-demand. FastSAM-S at 7.5 ms is the only “mask every cycle” option.
- YOLO-World’s text encoder is the bottleneck (1.3–1.4 GB peak). Cache prompt embeddings offline or encode only when the user changes the query; the detector still runs ~8 FPS at w8a8.
- AI Hub’s XR2 Gen 2 profiles are a strong early signal, but PICO 4 Ultra’s OS/thermal envelope and SecureMR overhead still need direct measurement.

### 2.2 Runtimes

| Runtime | Model path | XR2 Gen 2 acceleration | Strengths | Caveats / risks | PICO 4 Ultra fit |
|---|---|---|---|---|---|
| **Qualcomm QNN / QAIRT (direct)** | ONNX/TFLite/PyTorch → QNN context binary / DLC; HTP backend | Hexagon HTP via `libQnnHtp*.so`, INT8/INT16/FP16 | Highest control and performance; graph finalization optimizations; context binaries reduce load time; AI Hub compiles/profiles for XR2 Gen 2 | Vendor/SoC-specific; op coverage gaps fall back to CPU; QNN library version must match device runtime; graph compiled per HTP generation | **Best inside PICO SecureMR** (QNN context binary). Outside SecureMR, use via native OpenXR app/C++ or ORT/LiteRT QNN backend |
| **LiteRT 2.x `CompiledModel` + QNN accelerator** | `.tflite`; on-device compile or AOT compile via host `ai_edge_litert.aot` | `Accelerator.NPU` → QNN; automatic CPU/GPU fallback; partial delegation | Unified CPU/GPU/NPU API; 90 ops supported, 64/72 benchmark models fully delegated; up to 100× CPU and 10× GPU on 8 Elite Gen 5; AI Pack via Google Play for SoC selection | NPU support is in bundled LiteRT, not yet Play-services LiteRT; XR2 Gen 2 not on the public “Supported SoCs” list for LiteRT QNN (though AI Hub profiles TFLite/QNN on XR2 Gen 2) — verify PICO runtime packaging | Good if using TFLite models; bundle QNN runtime libs and check ABI/QNN version; not available in Play services |
| **ExecuTorch 1.x + QNN delegate** | PyTorch → `.pte` | Hexagon NPU via Qualcomm delegate (production-ready in 1.0) | PyTorch-native, good for multimodal/LLM/VLM; Qualcomm reports 30–75% faster LLM load, 2–4× token rate, up to 92% throughput gain and 47% memory reduction for traditional models vs CPU | QNN library mismatch is a real deployment issue (Quest 3 thread); operator gaps; `.pte` + QNN libs increase APK size | Viable alternative if team standardizes on PyTorch/ExecuTorch; requires native integration on PICO (not through SecureMR unless wrapped) |
| **ONNX Runtime QNN EP** | Quantized QDQ ONNX (HTP requires quantized) or precompiled QNN ONNX | QNN HTP via `QNNExecutionProvider`; context-binary cache | Familiar ONNX tooling; AI Hub exposes `precompiled_qnn_onnx`; QNN EP plugin (2.x) works with standard ORT | No dynamic shapes; operator subset; HTP `MatMul` input type restrictions; SSR errors require session recreation; bundle matching QNN libs | Good for an app-side C++ engine; must ship `libQnnHtp.so` + HTP skel/stub libs and match firmware |
| **Unity Inference Engine (Sentis 2.x)** | ONNX → `.sentis` | **CPU (Burst) / GPUCompute / GPUPixel only; no NPU** | Easy in Unity; async readback; works on all Unity platforms | Runs on main thread; no NPU; docs warn large models/LLMs perform poorly; layer splitting adds latency | Prototype/fallback only. For production on PICO, bridge to native QNN/SecureMR instead |
| **PICO SecureMR / SpatialML** | Pipeline JSON/API; TFLite FlatBuffer (`LITE_RT_CPU/GPU/NPU`) or QNN context binary | NPU via LiteRT NPU or QNN | Privacy isolation: raw camera stays in service; built-in `RectifiedVSTAccess`, `uvTo3DInCameraSpace`, rendering/glTF operators, pipeline sync; official YOLOv11 sample | PICO-only API; conversion via Docker; no official latency figures; readback only for global tensors and requires permissions | **Recommended execution path on PICO 4 Ultra** |
| **MLC-LLM / llama.cpp** | GGUF / MLC-compiled LLMs/VLMs | **No Hexagon NPU path**; CPU, Adreno GPU/OpenCL (Vulkan reported failing on Adreno), Metal on Apple | Easy model zoo; GGUF/Q4; llama.cpp on Quest 3 OpenCL measured 3.5–4.7× faster prefill and 1.2× faster decode vs CPU on a 2B model | Not competitive for real-time VLM on XR2 Gen 2; CLIP/vision graph lacks OpenCL op coverage in llama.cpp; high variance; power cost | Research/prototyping only; not a production XR path |

Runtime sources: [LiteRT QNN blog](https://developers.googleblog.com/unlocking-peak-performance-on-qualcomm-npu-with-litert/), [LiteRT Qualcomm NPU docs](https://developers.google.com/edge/litert/next/qualcomm), [ExecuTorch 1.0](https://pytorch.org/blog/introducing-executorch-1-0/), [Qualcomm ExecuTorch blog](https://www.qualcomm.com/developer/blog/2025/10/bringing-edge-ai-performance-to-pytorch-developers-with-executorch-1-0), [ONNX Runtime QNN EP](https://onnxruntime.ai/docs/execution-providers/QNN-ExecutionProvider.html), [Unity Inference Engine backends](https://docs.unity3d.com/Packages/com.unity.ai.inference@2.2/manual/how-inference-engine-runs-a-model.html), [NNAPI migration guide](https://developer.android.com/ndk/guides/neuralnetworks/migration-guide), [XRLab-SDK](https://github.com/mcbu-xrlab/XRLab-SDK), [AIvaluateXR](https://arxiv.org/html/2502.15761v2).

**Key runtime conclusions**

- **NNAPI is deprecated (Android 15) and losing support**; do not build a new pipeline on it. LiteRT 2.x `CompiledModel` maps NNAPI choices to GPU, and NPU acceleration is a separate vendor-specific path ([NNAPI migration](https://developer.android.com/ndk/guides/neuralnetworks/migration-guide)).
- For XR2 Gen 2, **the practical order is: PICO SecureMR + QNN context binary → ORT QNN EP → ExecuTorch QNN → LiteRT + QNN**. Direct QNN gives the most control but is the most engineering.
- **Do not use Unity Inference Engine for production performance on PICO.** Meta’s own docs state it runs on the main thread and has no NPU backend. It is acceptable for a quick prototype/fallback, not for a 90 Hz MR app that also runs SLAM, passthrough and rendering.

### 2.3 Real-time 2D detection, open-vocabulary detection and segmentation

| Model | Params / size | Type / prompt | Published benchmark | License | XR2 Gen 2 / PICO assessment |
|---|---|---|---|---|---|
| **YOLO11n / s** | 2.6 M / 9.4 M | Closed-set CNN detector | COCO 39.5 / 47.0 mAP; T4 TensorRT10 1.5 / 2.5 ms; CPU ONNX 56 / 90 ms ([Ultralytics YOLO11](https://docs.ultralytics.com/models/yolo11/)) | AGPL-3.0 or Ultralytics Enterprise | **Best per-frame detector.** YOLO11n w8a8 ~1.9–2.4 ms on XR2 Gen 2. Start with n; s only if accuracy demands and budget allows (~3–4× n compute) |
| **YOLO12n / s** | 2.5 M / 9.1 M | Attention-centric detector | COCO 40.4 / 47.6 mAP (turbo) or 40.6 / 48.0 (v1); T4 TRT10 1.6 / 2.4 ms; paper reports 40.5 mAP at 1.62 ms for n ([YOLOv12 repo](https://github.com/sunsmarterjie/yolov12); [NeurIPS 2025 paper](https://papers.nips.cc/paper_files/paper/2025/file/7103444259031cc58051f8c9a4868533-Paper-Conference.pdf)) | AGPL-3.0 | Small gain over YOLO11, but area-attention blocks are less NPU-friendly and lack QNN evidence. Prototype only |
| **YOLOE-11-S / v8-S (text/visual/prompt-free)** | ~10 M (det.) / 12 M (visual) | Open-vocab detector + segmentation | LVIS zero-shot AP 27.5 (YOLOE-11-S text), 26.3 (visual); **73.3 FPS iPhone 12 CoreML**, 301 FPS T4 TensorRT ([ICCV 2025 paper](https://openaccess.thecvf.com/content/ICCV2025/papers/Wang_YOLOE_Real-Time_Seeing_Anything_ICCV_2025_paper.pdf)) | AGPL-3.0 (Ultralytics) | **Best open-vocab candidate.** ~1.3–1.6× faster and 3+ AP higher than YOLO-Worldv2-S on published platforms. No XR2 QNN profile yet; export/benchmark required. Cache text embeddings per prompt |
| **YOLO-Worldv2-S** | 13 M (det.) | Open-vocab detector | LVIS AP 24.4; 216 FPS T4 / 48.9 FPS iPhone 12 CoreML ([YOLOE paper](https://openaccess.thecvf.com/content/ICCV2025/papers/Wang_YOLOE_Real-Time_Seeing_Anything_ICCV_2025_paper.pdf)); AI Hub XR2 Gen 2: detector 125 ms + text encoder 86–196 ms, 1.3–1.4 GB peak | GPL-3.0 / Ultralytics | Works but slow (~8 FPS detector) and memory-heavy on XR2 Gen 2. Use only if YOLOE is not portable |
| **RF-DETR Nano / Small / Medium / Large / 2XL** | 30.5 M (Nano) … | DETR detector (DINOv2 backbone), NMS-free | COCO AP 48.4 / 53.0 / 54.7 / 56.5 / 60.1; T4 TensorRT FP16 total latency 2.3 / 3.5 / 4.5 / 6.8 / 17.2 ms ([Roboflow RF-DETR](https://roboflow.com/blog/rf-detr-nano-small-medium); [RF-DETR benchmarks](https://github.com/roboflow/rf-detr/blob/develop/docs/learn/benchmarks.md)) | Apache-2.0 for 2025 Nano/Small/Medium; newer A/F/P/N tiers listed PML 1.0 — verify | Strong accuracy at small size, but no XR2/NPU benchmark; transformer ops and large params (Nano 30.5 M) make QNN delegation uncertain. Evaluate after YOLO11 |
| **RT-DETRv2 / D-FINE / DEIMv2 / YOLO26** | varies | NMS-free / modern real-time detectors | RT-DETRv2 (arXiv 2407.17140) and 2025–26 successors are strong on GPU, but edge NPU coverage is limited ([RT-DETRv2](https://arxiv.org/abs/2407.17140)) | varies | Watch list; choose only after QNN/ExecuTorch profiling shows full delegation |
| **GroundingDINO-Tiny** | 172 M | Open-vocab detector with BERT text encoder | LVIS zero-shot AP 27.4 (YOLOE comparison table) | Apache-2.0 (verify) | Too heavy for per-frame XR2 Gen 2. Useful offline as a teacher/auto-labeler for a smaller YOLOE/YOLO student |
| **FastSAM-S / X** | 11.8 M / 68.2 M | Class-agnostic “segment everything” CNN | FastSAM paper; AI Hub XR2 Gen 2: S 7.48 ms (w8a16), X 44.1 ms (w8a16) | AGPL-3.0 | **FastSAM-S is the best fast mask generator on XR2 Gen 2.** Class-agnostic, so pair with YOLO11 detections or prompt selection |
| **EdgeSAM** | 9.6 M | Promptable SAM (RepViT-M1, pure CNN) | COCO mask AP 42.2 (box-prompt), 22.1 GFLOPs; **38.7 FPS iPhone 14 CoreML** incl. 12 ms decoder ([EdgeSAM repo](https://github.com/chongzhou96/EdgeSAM); [project page](https://www.mmlab-ntu.com/project/edgesam/)) | Apache-2.0 (verify repo) | Best promptable on-device SAM candidate; CNN backbone should map better to NPU than ViT, but no XR2 QNN benchmark. Prototype as mask refiner for tracked objects |
| **MobileSAM** | 9.8 M | Promptable SAM (TinyViT) | COCO 39.4 AP; only **4.9 FPS on iPhone 14** vs 38.7 FPS for EdgeSAM on the same device (~7.9× slower) ([EdgeSAM comparison](https://github.com/chongzhou96/EdgeSAM)) | Apache-2.0 | Poor accelerator utilization; not recommended when EdgeSAM/FastSAM exist |
| **SAM2.1 (hiera-t)** | ~39 M (encoder) | Promptable image/video segmentation | AI Hub XR2 Gen 2: encoder 91–109 ms (w8a8, ~1.9–2.0 GB peak) + decoder 3.25 ms | Apache-2.0 (verify) | High-quality masks and video object tracking, but encoder is on-demand only; not per-frame |

**Recommended detection/segmentation stack**

1. **Per-frame/10 Hz closed-set detector:** YOLO11n w8a8 (QNN/TFLite) — ~2 ms, ~64 MB profile. Train/fine-tune on the target domain; 80 COCO classes are not enough for most enterprise/household tasks.
2. **Open-vocab discovery on demand:** YOLOE-11-S (text prompt embeddings computed once per query; detector at 2–5 Hz while the query is active). Fall back to YOLO-Worldv2-S only if YOLOE conversion fails. Both are AGPL-3.0; secure a commercial license if needed.
3. **Mask generation:** FastSAM-S w8a16 for fast class-agnostic masks (~7.5 ms); EdgeSAM (or YOLO11n-seg) for promptable/targeted masks; SAM2.1 only when the user explicitly selects an object or asks for a high-quality mask.
4. **Do not run GroundingDINO, RF-DETR, RT-DETR or YOLO12 per frame on XR2 Gen 2** until QNN profiling proves full delegation and acceptable latency.

### 2.4 On-device metric depth and surface normals

| Model | Params / weights | What it predicts | Evidence / latency | License | XR2 Gen 2 assessment |
|---|---|---|---|---|---|
| **Depth Anything V2-Small (DAv2-S)** | 24.8 M; 94 MB float | Relative inverse depth (zero-shot); metric variants via fine-tuning | DA-2K relative accuracy 95.3%; zero-shot NYU-D/KITTI δ1 0.973/0.936; in-domain metric NYU δ1 0.961, KITTI 0.973 ([paper](https://arxiv.org/html/2406.09414v2)); **XR2 Gen 2 w8a16 33.8 ms, 514 MB** | Apache-2.0 (Small); Base/Large CC-BY-NC | **Best fit.** Use relative/mono depth for boundary detail and dynamic regions; align to OS metric mesh/depth; do not trust it as absolute metric scale |
| **DAv2-Base / Large** | 97.5 M / 335.3 M | Relative depth | Better accuracy; no XR2 quantized measurement | CC-BY-NC-4.0 | Too heavy / non-commercial; skip for PICO |
| **DAv2 Metric Indoor / Outdoor** | 24.8 M / 97.5 M / 335.3 M | Domain-finetuned metric depth (Hypersim / Virtual KITTI) | In-domain δ1 up to 0.973–0.984 (NYU/KITTI) ([metric_depth](https://github.com/DepthAnything/Depth-Anything-V2/tree/main/metric_depth)) | Apache-2.0 for Small; CC-BY-NC for larger | Small metric variant is worth a test on XR2 Gen 2, but domain bias (synthetic indoor/outdoor) is a risk; calibrate per room |
| **Depth Anything V3-Small (DA3-S)** | 24.7 M; 94 MB float | Spatially consistent geometry from arbitrary views | AI Hub XR2 Gen 2 float: 88–99 ms, 549–580 MB peak; no quantized profile ([DA3](https://aihub.qualcomm.com/models/depth_anything_v3)) | Apache-2.0 | Newer (2025/26), richer geometry but currently 2–3× slower than DAv2-S w8a16 and unquantized; monitor quantized releases |
| **Depth Pro (Apple)** | Multi-scale ViT, 1536×1536 fixed, 35 patches | Zero-shot metric depth + focal length; sharp boundaries | **0.3 s for 2.25 MP on V100 GPU**; best zero-shot metric average rank and boundary accuracy ([paper](https://arxiv.org/html/2410.02073v2); [repo](https://github.com/apple-aiml-research/ml-depth-pro)) | Apple model license (verify) | Not viable per frame on XR2 Gen 2 (compute/memory far beyond ~34 ms class). Excellent as an offline/desktop teacher or on-demand “measure this” tool |
| **UniDepthV2** | ViT-S/B/L | Universal metric depth + camera intrinsics | Strong zero-shot metric δ1 (NYU 98.8, SUN-RGBD 96.4, KITTI 98.9) ([repo](https://github.com/lpiccinelli-eth/UniDepth)); no XR2 benchmark | CC-BY-NC-4.0 | Non-commercial and heavy; not for PICO production |
| **Metric3D v2** | ViT-S 22 M / ViT-L 306 M / giant; ConvNeXt-L | Zero-shot metric depth + surface normals | A100: ViT-S 11.6 FPS / 2.9 GB with 4 recurrent steps; ViT-L 9.5 FPS / 7 GB ([paper](https://arxiv.org/html/2404.15506v2); [repo](https://github.com/YvanYin/Metric3D)) | Check repo/model licenses | ViT-S is architecturally plausible, but iterative RAFT decoder and no XR2 quantization make it research-grade for headsets; DSINE/geometry normals are a cheaper alternative |
| **DSINE** | ResNet-50-based normal estimator (code default) | Surface normals + uncertainty | CVPR 2024 oral; strong normals, no official mobile/NPU benchmark ([repo](https://github.com/baegwangbin/DSINE)) | Verify repo license | No reason to run per frame on XR2 Gen 2; derive normals from depth/planes or run on-demand for selected surfaces |

**Recommended depth/normal strategy**

- **Backbone:** OS metric geometry — PICO `XR_BD_spatial_mesh`/planes, Meta Depth API + Scene, Android XR depth/mesh. These are already metric, temporally integrated by the OS and spatially aligned with anchors.
- **Refinement:** DAv2-S w8a16 at 5–10 Hz only where OS depth is weak (thin objects, transparent/reflective surfaces, dynamic objects, or regions outside mesh). Fit a robust scale-and-shift (or affine) alignment to OS depth/mesh on static, high-confidence pixels; then fuse.
- **Do not** replace OS SLAM/depth with monocular depth for metric placement. DAv2 is relative; DAv2 metric is domain-biased; Depth Pro/UniDepth are too heavy.
- **Surface normals:** compute from filtered depth (Sobel/plane fits) or mesh vertex normals (Android XR mesh can include normals; PICO mesh provides geometry); DSINE/Metric3D normals are optional offline quality tools. For OBBs, a gravity-aligned plane fit is more valuable than dense normals.

### 2.5 Compact on-device VLMs and spatial reasoners

| Model | Params / weight memory | License | Published on-device evidence | XR2 Gen 2 / PICO assessment | Best role |
|---|---|---|---|---|---|
| **FastVLM-0.5B / 1.5B / 7B** (Apple) | 125 M FastViTHD encoder + Qwen2 0.5B/1.5B/7B; 1024² → 256 visual tokens | Apple model license / research terms (verify commercial use) | Paper (M1 Max, 32 GB): TTFT **166 / 233 / 641 ms** at 1024² for 0.5B/1.5B/7B; 1.5B at 768²: 152 ms; 85× faster TTFT than LLaVA-OneVision-0.5B ([paper](https://arxiv.org/html/2412.13303v2); [repo](https://github.com/apple-aiml-research/ml-fastvlm)). LiteRT + QNN int8 weights/int16 activations on Snapdragon 8 Elite Gen 5: **0.12 s TTFT**, >11k prefill tok/s, >100 decode tok/s at 1024² ([Google blog](https://developers.googleblog.com/unlocking-peak-performance-on-qualcomm-npu-with-litert/)) | **Best speed candidate.** 0.5B likely 0.6–1.0 GB working set (estimate: ~0.5–0.75 GB weights/encoder + activations). No official XR2 Gen 2 run: expect slower TTFT than 8 Elite Gen 5, but still the most plausible interactive captioner. 1.5B possible; 7B not recommended | On-demand scene caption, attribute extraction, “what is this?”, read text/label; weak at precise boxes/grounding |
| **Qwen2.5-VL-3B / 7B** | 3B-class / 7B-class; dynamic resolution + M-RoPE | Apache-2.0 | AI Hub Snapdragon 8 Elite Gen 5 (Galaxy S26), W4A16: **7B decode 14.97 tok/s**, prefill 333 tok/s @ 2048 ctx, vision encoder 105.6 ms; Galaxy S25: 13.8 tok/s, 297.6 tok/s, 131.7 ms ([AI Hub Qwen2.5-VL-7B](https://aihub.qualcomm.com/models/qwen2_5_vl_7b_instruct)). 3B not profiled on XR2 Gen 2 | 7B: ~4.4 GB Q4 weights, >5 GB working set — too heavy for PICO 4 Ultra alongside rendering. 3B: ~2–2.5 GB weights at 4-bit, total ~3 GB; likely slow (single-digit tok/s) on XR2 Gen 2; not verified. Newer Qwen3-VL-4B on S26: 20 tok/s decode, 61 ms encoder ([AI Hub](https://aihub.qualcomm.com/models/qwen3_vl_4b_instruct)) | Only if high-quality OCR/grounding justifies slow response; run on-demand at ≤0.2–0.5 Hz |
| **InternVL2.5-1B / 2B** | 0.94 B / 2.21 B (InternViT-300M + Qwen2.5-0.5B or InternLM2.5-1.8B) | MIT | Dynamic tiling 448² up to 12 tiles default ([model card](https://huggingface.co/OpenGVLab/InternVL2_5-1B); [2B](https://huggingface.co/OpenGVLab/InternVL2_5-2B)) | 1B very plausible; 2B plausible at 4-bit. Limit tiles to 1–4 for headset frames | Efficient 2B-class VLM; InternVL3.5-2B evidence below |
| **InternVL3.5-2B** | ~2B-class | MIT (verify) | AI Hub S26 W4A16: **decode 54.2 tok/s** @4096 ctx, prefill 1127 tok/s, vision encoder 118.4 ms; S25: 49.8 tok/s, 145.6 ms ([AI Hub](https://aihub.qualcomm.com/models/intern3_5_vl_2b)) | Best-documented 2B-class option on Snapdragon NPU. Expect substantially lower tok/s on XR2 Gen 2 (estimate: ~10–20 tok/s if fully NPU-delegated — unverified); working set ~1.5–2.5 GB at 4-bit | Practical slow-layer VLM for scene description, OCR, Q&A; on-demand |
| **SmolVLM2-2.2B / 500M / 256M** | 2.2B = 400M SigLIP + 1.7B SmolLM2; 500M/256M video models | Apache-2.0 | 2.2B competitive on Video-MME for 2B class; 500M iPhone app runs locally; MLX supported day one ([HF blog](https://huggingface.co/blog/smolvlm2)) | 500M is very attractive for XR2 Gen 2; 2.2B at 4-bit plausible (~1.5–2 GB) but no XR2/Qualcomm NPU benchmark | Short captioning / video clip summaries; 500M for continuous-ish captions, 2.2B on demand |
| **Gemma 3 4B (vision) / 1B (text)** | 1B/4B/12B/27B; 128K context; 4B+ multimodal | Gemma Terms of Use | Official quantized variants; designed for phones/laptops up to workstations ([Google blog](https://blog.google/innovation-and-ai/technology/developers-tools/gemma-3/)) | 4B at 4-bit ~2.5–3 GB; no XR2/Qualcomm data in reviewed sources. **Gemma 3n E2B/E4B** is the mobile-first variant (effective 2B/4B, 2/3 GB memory, text+image+audio) ([Gemma 3n](https://ai.google.dev/gemma/docs/gemma-3n)) | Prefer Gemma 3n E2B/E4B for mobile; Gemma 3 4B only if runtime/quality demands |
| **PaliGemma 2 3B / 10B / 28B** | SigLIP encoder + Gemma 2 2B/9B/27B; 224/448/896² | Gemma Terms | Designed as a transfer/fine-tuning family, not a chat generalist ([PaliGemma 2 blog](https://developers.googleblog.com/en/introducing-paligemma-2-powerful-vision-language-models-simple-fine-tuning/); [docs](https://ai.google.dev/gemma/docs/paligemma)) | 3B at 448² is plausible at 4-bit; best used fine-tuned for a narrow output (e.g., classify scene/object attributes or describe a crop) | Narrow task head, not general spatial reasoning |
| **Moondream2** | 1.9B dense; fp16/int8/int4 (QAT) | Apache-2.0 | Vendor: int4 runtime ~2,002 MiB, int8 ~2,624 MiB; 184 tok/s int4 on RTX 3090; supports query/detect/point/caption/OCR/segment ([Moondream models](https://moondream.ai/models); [HF](https://huggingface.co/vikhyatk/moondream2)) | Very plausible 2B-class on-device model; no XR2/Qualcomm NPU profile found. 4-bit QAT keeps memory ~2 GB | Best compact “grounded” VLM: open-vocab detect/point/OCR on demand; validate latency on QNN |

**VLM budget and policy**

- **No 7B model belongs in the interactive loop on a 12 GB XR2 Gen 2 headset.** 4-bit 7B weights alone are ~4.4 GB (AI Hub Q4_0 Qwen2.5-VL-7B), plus vision encoder, KV cache, rendering and OS; decode is ~15 tok/s even on Snapdragon 8 Elite Gen 5.
- **0.5B–2B is the practical on-device tier.** Weight-only lower bounds at 4-bit: 0.5B ≈ 0.25–0.35 GB, 2B ≈ 1.1–1.5 GB, 3B ≈ 1.7–2.2 GB. Add vision encoder, KV cache, activations and runtime overhead: plan ~0.6–1.0 GB for FastVLM-0.5B, ~1.5–2.5 GB for a 2B VLM, ~2.5–3.5 GB for a 3B VLM.
- **Use the VLM as an asynchronous “slow brain.”** Send it a compact prompt: one current frame/crop plus a JSON summary from the scene graph (labels, timestamps, relations). Use it for attributes, OCR, affordance questions, disambiguation and planning; never let it produce raw 3D coordinates. Back-project any VLM-proposed object via depth/raycast.
- **Recommended primary + fallback:** FastVLM-0.5B for low-latency captioning/attribute Q&A; InternVL3.5-2B (or InternVL2.5-2B / SmolVLM2-500M) as accuracy alternatives; Moondream2 for grounded detect/point queries. Benchmark all four on PICO 4 Ultra via QNN before committing.

### 2.6 Reference frame, latency and memory budgets

At PICO 4 Ultra’s listed 90 Hz display and 72 Hz MR alignment, frame periods are **11.1 ms** and **13.9 ms**. The schedule below deliberately keeps the render/compositor budget untouched; all ML is off the render thread.

| Task | Rate | Where | Per-invocation cost (XR2 Gen 2 proxy) | Amortized per 72 Hz frame | Notes |
|---|---:|---|---:|---:|---|
| Render / reprojection / compositor | 90 Hz display, up to 72 Hz MR alignment | GPU | — | Leave ≥8–10 ms | Never block on ML or GPU readback |
| Camera capture + rectify | 30–60 Hz | OS / SecureMR | capture pipeline latency 20–40 ms (Meta PCA); PICO SecureMR async | fixed pipeline | Timestamp every frame; pair with matching pose |
| 3D tracker + graph maintenance | 60–90 Hz | CPU | 0.2–1.0 ms | 0.3–1.0 ms | No heap allocations per frame; world-frame KF + Hungarian |
| Closed-set detector YOLO11n w8a8 | 10 Hz | NPU | ~1.9–2.4 ms | ~0.3 ms | + pre/post ~1–2 ms CPU/GPU; NMS/letterbox cost measured separately |
| FastSAM-S w8a16 mask (only when needed) | 5–10 Hz or on-demand | NPU | ~7.5 ms | ~0.1–1.0 ms | Or EdgeSAM/YOLO11n-seg for targeted objects |
| Depth Anything V2-S w8a16 | 5 Hz | NPU | ~33.8 ms | ~2.3 ms | Skip if OS depth/mesh sufficient; ~0.5 GB peak |
| Open-vocab YOLOE / YOLO-World | 1–5 Hz only while query active | NPU | YOLO-World: 125 ms + cached text; YOLOE: benchmark | bursty | Cache prompt embeddings; pause when query closes |
| VLM (FastVLM-0.5B / 2B class) | ≤0.2–0.5 Hz, on demand | NPU/GPU | 0.3–3 s (estimate; no XR2 Gen 2 data) | 0 | Run outside frame loop; prefill can be bursty; unload or pause on thermal pressure |
| Full semantic room scan / scene enrichment | once per room or user request | NPU/CPU | seconds | 0 | Use `XR_BD_spatial_scene` pre-scan when possible |

**Memory**: budget perception models as a working set, not just weights. YOLO11n ~64 MB, FastSAM-S ~231 MB, DAv2-S ~514 MB, SAM2.1 encoder ~1.9 GB peak, YOLO-World text encoder ~1.3–1.4 GB peak. On a 12 GB shared-memory headset, a realistic production plan is **≤1.5–2 GB for the always-on perception stack**, plus one on-demand VLM (0.6–2.5 GB depending on size) that is loaded/unloaded or paused under thermal/memory pressure. Measure PSS/RSS and thermal throttling over ≥30 minutes, not just a single inference.

---

## 3. 2D-to-3D Semantic Lifting and Local Scene Graphs

### 3.1 Pipeline overview

```
 timestamps ──► camera pose/extrinsics + metric depth (OS depth/mesh, iToF, or aligned mono)
                         │
 RGB frame ──► YOLO11n / YOLOE / FastSAM-S ──► 2D masks/boxes + labels + embeddings
                         │
                 stratified mask sampling + outlier rejection
                         │
          back-project: p_c = d·K⁻¹[u,v,1]ᵀ ; p_w = T_world_cam(t)·p_c
                         │
        gravity-aligned world points ──► oriented bounding box / ellipsoid fit
                         │
   multi-frame data association: 3D Kalman predict ──► cost matrix ──► Hungarian match
                         │                         (3D IoU, center/Mahalanobis, appearance)
                         ▼
            track lifecycle + persistent spatial anchor
                         │
            semantic scene graph (room → structure → objects → relations)
                         │
            on-demand VLM/LLM enrichment + graph queries (never per frame)
```

### 3.2 Geometry, timestamps and depth alignment

- **Calibration is mandatory.** Every 2D→3D result must use the intrinsics/extrinsics and capture timestamp associated with the RGB frame, not the latest head pose. Meta’s PCA exposes `Timestamp`, `GetCameraPose()`, `ViewportPointToRay()` and dynamic frame metadata; PICO’s SecureMR `RectifiedVSTAccess` provides rectified stereo tensors, capture timestamp and camera matrix; `uvTo3DInCameraSpace` takes the same timestamp, camera matrix and both images. Android XR exposes depth per render viewpoint with confidence values.
- **Camera motion:** use the capture timestamp to look up/interpolate the head/camera pose from the pose history (`xrLocateSpace` at display time for rendering, but the pose at capture time for projection). For fast head motion, compensate residual rotational error with angular velocity × (t_capture − t_pose). If the camera is rolling-shutter (typical of RGB passthrough modules), high angular velocity causes skew; defer depth fusion for frames with angular speed above a threshold or lower mask sampling expectations.
- **Metric anchoring:** OS metrics are the reference. For DAv2 relative depth `d_rel`, fit a robust scale/shift (or scale-only) to OS depth/mesh samples in the visible static region:
  `d_metric ≈ a·d_rel + b` (use RANSAC/least-squares; reject dynamic/edge pixels). If no dense OS depth exists, solve scale from camera height above the floor plane and known plane geometry. Do not mix raw monocular depth with metric mesh coordinates without alignment.
- **Gravity alignment:** build a world frame whose +Z (or +Y depending on engine) is gravity-aligned using IMU gravity and/or floor/wall plane normals. Most households are near-Manhattan; align OBB yaw to dominant wall directions when confidence is high, otherwise allow arbitrary yaw.

### 3.3 From 2D detections and masks to 3D boxes

**Static object accumulation (preferred for persistence and accuracy)**

1. For each detection, sample 256–512 pixels inside the mask (or inside the box minus edges if only boxes are available), stratified across rows/columns to avoid center bias.
2. Read depth/confidence; reject invalid, zero, saturated, low-confidence, flying-edge pixels; reject pixels beyond ~6–8 m or whose depth disagrees strongly with the OS mesh raycast.
3. Back-project to camera coordinates, transform to world using `T_world_cam(t_capture)`, and insert into a voxel/map associated with the track (voxel ~2–3 cm near, ~5 cm far). Optionally maintain a compact Gaussian/ellipsoid summary for dynamic tracks.
4. When enough multi-view points exist, compute an oriented box in the gravity-aligned frame: project points to the horizontal plane, compute a robust minimum-area rectangle or PCA with Manhattan snapping; choose height from 5–95th percentile (robust to partial views). Reject boxes whose extents are inconsistent with prior observations unless repeated.
5. For partially observed objects (one side visible), keep OBB extents as uncertain (`confidence`, `n_views`, covariance), and expand when new views arrive. Do not freeze a single-view box as ground truth.

**Dynamic objects / single-view fallback**

- Prefer mask + depth: the same back-projection on a single view gives a point cloud; use robust quantiles and min-area rectangle in gravity-aligned coordinates, then extrapolate hidden depth cautiously (e.g., assume object depth ≈ visible depth + small prior). Mark as low-confidence.
- Without masks: use the detection box center ray + depth raycast (the Meta sample pattern) only for approximate placement. A box center often hits background around the object; mask-aware depth is materially better. Pair with a persistent anchor.
- For thin/transparent/reflective objects, OS depth and DAv2 both fail; report lower confidence and rely on multi-view/OS scene priors rather than hallucinating extents.

### 3.4 Multi-frame association and tracking

- **State:** in the gravity-aligned world frame, track `[cx, cy, cz, vx, vy, vz, yaw, yaw_rate, w, h, d]` with a constant-velocity Kalman filter. Process noise accounts for object motion and pose drift; measurement covariance scales with depth² / focal² and mask sparsity. Static objects can use a zero-velocity filter and rely on anchors.
- **Cost matrix:** combine cues rather than using 3D IoU alone:
  `cost = α(1 − IoU_3D) + β·‖c_pred − c_meas‖/σ_c + γ·d_Mahalanobis + δ·(1 − cos_sim(embedding_pred, embedding_meas))`
  Gate impossible matches (e.g. 3D IoU < 0.1 and center distance > 1.5 m or Mahalanobis > χ² threshold). 3D IoU is unstable for small objects and partial views; center/Mahalanobis and appearance are essential. AB3DMOT used 3D IoU ≥ 0.25 as its match threshold in KITTI evaluation, with KF + Hungarian running at 207.4 FPS on CPU ([AB3DMOT](https://arxiv.org/html/2008.08063)).
- **Assignment:** solve the linear assignment with the Hungarian algorithm on the gated cost matrix; unmatched detections start tentative tracks; unmatched tracks coast on prediction. OC-SORT’s observation-centric recovery/re-update ideas improve recovery after occlusion/nonlinear motion and are cheap to add ([OC-SORT](https://github.com/noahcao/OC_SORT)).
- **Appearance / open-vocab embedding:** compute a compact embedding per track only every few frames or on first/last view (e.g., MobileCLIP/CLIP image tower or a lightweight Re-ID model); cache it. Use it for re-identification after occlusion and as the node embedding for open-vocab classification. Color histograms are a cheap fallback.
- **Lifecycle:** tentative until 2–3 hits; confirm on 3 hits; coast for ~0.3–0.5 s; delete dynamic tracks after ~1–2 s or 8–12 missed frames (tune per FPS); static tracks persist via spatial anchors regardless of detection misses.
- **Why world-frame tracking:** image-plane tracking or per-frame 2D IoU creates ID switches under head motion. Tracking in the world frame makes head rotation/translation irrelevant to association. SceneGraphFusion demonstrated incremental RGB-D scene-graph prediction at 35 Hz on submaps ([SceneGraphFusion](https://arxiv.org/abs/2103.14898)); the tracker itself in AB3DMOT/OC-SORT runs far faster than frame rate, leaving headroom.

### 3.5 Scene graph schema and relations

**Recommended layered graph (small, object-centric, no per-point features)**

- **Building/Room nodes:** from OS scene anchors (PICO Room Capture, Meta Scene Model, Android XR rooms/planes) or accumulated app map; store room polygon/bounds and coordinate frame.
- **Structure nodes:** floors, walls, ceiling, doors, windows, large support surfaces; merge OS labels with app observations; reference mesh components.
- **Object nodes:** instance ID, class label + open-vocab embedding vector, 3D OBB/ellipsoid, optional mesh/SDF, pose covariance, confidence, first/last seen, source (OS label vs app detection vs VLM), anchor UUID, state (static/dynamic).
- **Relations (edges):** `on`/`supported_by` (object bottom near support top and horizontal overlap), `in`/`inside` (center inside container OBB and smaller extents), `attached_to`/`mounted_on` (near wall plane/height), `near` (metric distance), `left_of`/`right_of`/`in_front_of`/`behind` (gravity-aligned axes), `contains`, `part_of`, optional functional/affordance relations (`opens`, `sittable`, `powered`). Use a small closed geometric vocabulary for per-frame stability and refine open-ended relation descriptions through VLM/LLM on demand.
- **No per-point feature maps:** ConceptGraphs explicitly argues that per-point VLM feature maps do not scale well and lack explicit spatial relations; its object-centric graph built by 2D foundation models + multi-view association generalizes to open-vocab classes without 3D fine-tuning ([ConceptGraphs, ICRA 2024](https://arxiv.org/abs/2309.16650)). Open3DSG co-embeds a 3D GNN with 2D vision-language features for zero-shot open-vocab node and open-set relationship prediction; on 3DSSG it reports zero-shot object R@5 0.57 and relationship R@50 0.64, while noting open-vocabulary relationship prediction remains difficult ([Open3DSG, CVPR 2024](https://arxiv.org/abs/2402.12259)). Open-Vocabulary Functional 3D Scene Graphs (CVPR 2025) extends this to interactive elements and functional relations using VLMs/LLMs, evaluated on SceneFun3D and FunGraph3D ([project](https://openfungraph.github.io); [paper](https://openaccess.thecvf.com/content/CVPR2025/html/Zhang_Open-Vocabulary_Functional_3D_Scene_Graphs_for_Real-World_Indoor_Spaces_CVPR_2025_paper.html)). Hydra provides the layered real-time graph precedent (places/rooms/objects, loop-closure optimization) ([Hydra, RSS 2022](https://arxiv.org/abs/2201.13360)).
- **Practical relation update rates:** geometry relations (`on`, `inside`, `near`, left/behind) update at 1–2 Hz or when nodes move beyond a threshold; VLM-refined descriptions/affordances are computed lazily on query and cached. Do not run an LLM per edge.

**Example compact graph payload for the VLM/planner**

```json
{
  "room": {"id": "room_7", "type": "living_room", "bounds_m": [4.2, 3.6, 2.7]},
  "objects": [
    {"id": "obj_12", "label": "table", "source": "os_scene", "obb_m": {"c": [1.4, 0.2, 0.0], "ext": [0.8, 1.2, 0.75], "yaw": 0.02}, "conf": 0.98},
    {"id": "obj_31", "label": "mug", "source": "app_yolo11n", "obb_m": {"c": [1.3, 0.2, 0.42], "ext": [0.08, 0.08, 0.10], "yaw": 0.4}, "conf": 0.71},
    {"id": "obj_47", "label": "router", "source": "app_yoloe_query", "obb_m": {"c": [2.1, 1.1, 0.5], "ext": [0.22, 0.16, 0.06], "yaw": 0.1}, "conf": 0.63}
  ],
  "relations": [
    {"s": "obj_31", "p": "on", "o": "obj_12", "conf": 0.90},
    {"s": "obj_47", "p": "on", "o": "obj_12", "conf": 0.66}
  ],
  "camera": {"frame_id": 18422, "pose_valid": true, "stale_ms": 40}
}
```

**Query pattern:** “Where is the mug?” → graph lookup + camera-relative direction/distance, no VLM required. “Which object on the table can I use to charge my phone?” → retrieve table + descendants, pass crop/graph to VLM, map answer to node IDs, resolve location via OBB. This keeps the VLM’s language strength while the graph owns 3D grounding.

### 3.6 Keeping 72–90 Hz XR frame pacing

**Hard rules**

1. **Never block the render/main thread on ML or GPU readback.** Run capture, inference, tracking and graph updates on worker threads; the render thread consumes immutable snapshots. Unity Inference Engine docs warn that main-thread inference and synchronous `ReadbackAndClone` hurt frame time; use async readback where Unity is unavoidable.
2. **Decouple rates.** Detection/masks/depth run at 5–10 Hz; the 3D tracker and pose prediction run every frame; the VLM runs at ≤0.5 Hz on user request; room semantics update rarely. This is how a ~34 ms depth model and a 2 ms detector coexist with a 13.9 ms frame.
3. **Latest-complete-result wins.** Never accumulate a queue of stale detections. If a frame’s inference misses its deadline, drop it; the tracker coasts on prediction and the next result corrects it. Overlays are anchored in world space so a 100 ms stale result does not visually drift with head motion.
4. **Deadline scheduling:** run NPU jobs in a dedicated high-priority worker triggered by camera-frame availability; set a per-job deadline (e.g., 100–120 ms for detector+depth) and a drop policy. Use `XR_EXT_future`/async APIs where provided (PICO camera and SecureMR use them; Android XR long-running spatial operations use async completion).
5. **Concurrency:** Hexagon NPU, Adreno GPU and Kryo CPU run in parallel. Keep rendering on GPU, tracker on CPU, models on NPU. Avoid co-scheduling two heavy NPU jobs in the same frame window unless their combined deadline is well within budget. The LiteRT QNN blog explicitly motivates NPU offload to avoid GPU contention between live segmentation and rendering.
6. **Power/thermal:** burst NPU performance mode is not sustainable indefinitely in a headset. Use sustained/balanced modes and measure frame-time jitter after 15–30 minutes; reduce VLM/depth frequency before dropping render rate.
7. **Memory hygiene:** pre-allocate tensors, reuse buffers, avoid per-frame GC. Load VLM weights lazily, and unload or pause them during navigation/rendering-heavy phases.

**Per-frame budget illustration (72 Hz = 13.89 ms; 90 Hz = 11.11 ms)**

| Consumer | Typical per-frame cost | Notes |
|---|---:|---|
| Render thread + engine logic | 8–10 ms | Must remain under Motion-to-Photon/late-latch constraints; compositor has its own deadline |
| Pose prediction + anchor updates | <0.2 ms | `xrLocateSpace` at predicted display time; world-locked overlays |
| Tracker update (KF + Hungarian for ~20–50 objects) | 0.1–0.5 ms | Scales with N² in worst case but tiny for scene graphs; use gating/sparse updates |
| Snapshot swap + UI state | <0.2 ms | Double/triple buffering; no locks held across frames |
| Amortized NPU work (detection 10 Hz, depth 5 Hz, occasional masks) | ≈2.7 ms/frame at 72 Hz | Not on render thread; CPU/GPU pre/post-processing adds ~1–3 ms at 10 Hz, amortized <0.5 ms/frame |
| Headroom | 2–3 ms | For tracking spikes, GC avoidance slack and compositor variability |

If the title is heavy, the right lever is lower ML rate/resolution (e.g., 480–640 input, 5 Hz detector, depth only on demand), not blocking the frame. Use fixed-shape models for QNN (ORT QNN EP does not support dynamic shapes).

### 3.7 Evaluation protocol

- **Geometry:** 3D IoU@0.25/@0.5, center error (cm), extent error (cm), orientation error, depth RMSE on static surfaces; separate static vs dynamic.
- **Tracking:** MOTA/IDF1, ID switches, fragmentations, track latency; test under fast head rotation, occlusion, re-entry.
- **Graph:** node label accuracy/open-vocab recall, relation F1 (geometric vs VLM-refined), stale-node rate, graph update latency; query-task success.
- **System:** end-to-end capture→overlay latency (p50/p95), render frame-time p95/p99 and missed frames, NPU/GPU/CPU utilization, PSS, temperature/battery drain over 30 minutes, behavior when permissions denied or OS APIs unavailable.
- **Test on PICO 4 Ultra with SecureMR**, not only on AI Hub: SecureMR pipeline scheduling, camera resolution/format, model conversion and QNN runtime version dominate real results.

---

## 4. Cross-Platform Comparison and Portability to PICO 4 Ultra

### 4.1 OS-locked vs portable capability matrix

| Capability | visionOS | Meta Horizon OS (Quest 3) | Android XR (Galaxy XR) | PICO OS (PICO 4 Ultra) | Portable layer / conclusion |
|---|---|---|---|---|---|
| Planes with labels | ARKit `PlaneDetectionProvider` (classified) | Scene API anchors (2D/3D labels); Depth API for dynamic | ARCore Jetpack XR `Plane` labels; OpenXR plane tracking | `XR_BD_spatial_mesh` semantic; `XR_BD_spatial_scene`/plane provider | Map to internal `Plane`/`Surface`; labels differ per OS |
| Dense mesh | `SceneReconstructionProvider` (OS-fused LiDAR) | Scene Mesh (`GLOBAL_MESH`) from Space Setup | `XR_ANDROID_scene_meshing` / `XR_EXT_spatial_mesh_tracking` (FINE) | `XR_BD_spatial_mesh` (real-time, ~5 m, LOD) | Portable mesh abstraction; never assume cross-platform vertex/index formats or update semantics |
| Real-time depth / dynamic occlusion | OS-internal; no public depth API; RealityKit occlusion | **Depth API** (Quest 3/3S), per-eye, dynamic occlusion | `Depth` RAW/SMOOTH + confidence; `XR_ANDROID_depth_texture` | iToF + stereo; SecureMR depth/stereo operators; mesh | PICO lacks a documented generic per-frame depth texture for apps; use SecureMR or OS mesh/depth operators |
| Persistent anchors | `WorldAnchor` (auto-persist) | `OVRSpatialAnchor`/`XR_MSFT_spatial_anchor` + sharing | ARCore anchors + `XR_EXT_spatial_anchor`/persistence; sharing extension | `XR_BD_spatial_anchor` + persistence/shared | Portable `AnchorStore` adapter; sharing protocols are platform-specific |
| Raw RGB access | **Enterprise only** (`CameraFrameProvider` entitlement) | **PCA**: Camera2, Unity/Unreal, permission, 60 Hz, 20–40 ms | Runtime/OEM-scoped; depth/mesh explicit, RGB less standardised | `XR_PICO_camera_image` (OS ≥5.15, `CAMERA`), `XR_BD_camera_image`, Enterprise APIs; SecureMR default | Own the camera abstraction; policy/entitlement gate per platform |
| Arbitrary object recognition | No; reference-object tracking only (Create ML) | No; build YOLO/SAM/VLM pipeline | No; predefined `AugmentedObject` categories | No; dynamic peripheral tracking + SecureMR for custom | **App-owned model layer is mandatory** |
| Native peripheral object tracking | Accessory tracking / reference objects | No generic; scene anchors cover some furniture | KEYBOARD/LAPTOP/MOUSE/UNKNOWN | Keyboard/mouse/touchpad/PICO Keyboard; Motion Tracker | Optional OS shortcut for specific peripherals; not a general solution |
| On-device NPU runtime | Core ML / MLX on Apple silicon (ANE/GPU/CPU) | Hexagon NPU via native QNN/LiteRT/ORT/ExecuTorch (not Unity Inference Engine) | Hexagon NPU via native QNN/LiteRT/ORT/ExecuTorch | Hexagon NPU via SecureMR (LiteRT/QNN), native QNN/ORT/ExecuTorch | Model format/quantization is portable; runtime bindings adapters are not |
| OpenXR spatial entity model | No (`ARKit`/RealityKit) | No (`XR_FB_scene` + MRUK) | **Yes** (`XR_EXT_spatial_entity` family + Android vendor ext.) | No (`XR_BD_spatial_*` vendor family) | Best conceptual standard; PICO adapter must translate `XR_BD_*` ↔ `XR_EXT_spatial_entity` |
| System AI assistant | Apple Foundation Models (AFM Core/Advanced, PCC) | Meta AI (not a scene-graph API) | Gemini (system-level, cloud/PC split) | PICO AI features (not an open scene API) | Do not depend on system assistant for deterministic 3D grounding |

### 4.2 What is OS-locked vs portable

- **OS-locked (must be adapted per platform):** ARKit providers, RealityKit occlusion materials, Apple Foundation Models/Enterprise camera; Meta Scene API/MRUK/Depth API/PCA permission and Unity sample; Android XR `XR_EXT_spatial_entity` + `XR_ANDROID_*` + ARCore Jetpack XR; PICO `XR_BD_spatial_*`, `XR_PICO_secure_mixed_reality`, `XR_PICO_camera_image`; Magic Leap sensor APIs; HoloLens Scene Understanding.
- **Portable at the model/format level:** ONNX (source of truth) → QNN context binary/DLC or ExecuTorch `.pte` or `.tflite`; same trained YOLO11n/YOLOE/FastSAM-S/DAv2-S/FastVLM weights can target different runtimes with calibration and validation. Quantization must be re-run per backend/SoC; don’t assume XNNPACK INT8 ≈ QNN INT8 accuracy.
- **Portable at the algorithm level:** timestamp-matched back-projection, gravity-aligned OBB fitting, KF+Hungarian association, scene graph schema/relations, query/planning logic, UI overlay and frame-scheduling policy. These can be shared across visionOS, Meta, Android XR and PICO.
- **Portable at the OpenXR level:** OpenXR 1.1 core session/swapchain/action/space APIs and `XR_EXT_future` async pattern. `XR_EXT_spatial_entity` is currently Android XR’s approach; PICO 4 Ultra still needs `XR_BD_spatial_*`. A thin “SpatialProvider” interface with PICO, Android XR, Meta-OpenXR and Apple-ARKit backends is the practical approach.

### 4.3 Portability map to PICO 4 Ultra (OpenXR + Snapdragon XR2 Gen 2)

**Recommended PICO architecture**

```
┌──────────────────────────────────────────────────────────────┐
│ App / interaction / planner / UI (engine-agnostic)           │
├──────────────────────────────────────────────────────────────┤
│ Portable Spatial World Layer                                 │
│  - SceneGraph (rooms, surfaces, object OBBs, relations)       │
│  - Tracker (KF + Hungarian, world frame, gravity-aligned)     │
│  - Query API + VLM orchestration (async, off frame loop)      │
├──────────────────────────────────────────────────────────────┤
│ SpatialProvider adapter          ModelProvider adapter        │
│  PICO: XR_BD_spatial_mesh/scene  PICO: SecureMR pipeline      │
│  anchors, plane, dynamic objects   QNN context / TFLite NPU   │
│  Android XR / Meta / Apple        optional: raw camera flag    │
├──────────────────────────────────────────────────────────────┤
│ OpenXR 1.1 session, XR_BD_spatial_* / XR_PICO_secure_*        │
│ PICO OS 5.15+ (PICO 4 Ultra: XR2 Gen 2, 12 GB, 90 Hz/72 Hz)   │
└──────────────────────────────────────────────────────────────┘
```

**Concrete mapping of methods**

| Method | PICO 4 Ultra mapping | Notes |
|---|---|---|
| Apple plane/mesh/world anchors | `XR_BD_spatial_mesh` + `XR_BD_spatial_plane` + `XR_BD_spatial_anchor` | Enable semantic labels/LOD as needed; cache mesh, stop provider when not scanning; request `com.picovr.permission.SPATIAL_DATA` |
| Apple reference-object tracking | No equivalent; implement via YOLOE/FastSAM-S + tracker + spatial anchor | Could train custom closed-set detector for repeat-use objects; no USDZ reference tracking API documented |
| Meta Scene Model/MRUK | `XR_BD_spatial_scene` from Room Capture + app graph | Scene anchors are read-only; user must run Room Capture; combine with real-time mesh for un-scanned/dynamic space |
| Meta Depth API / dynamic occlusion | OS mesh + iToF/SecureMR `uvTo3DInCameraSpace`; SecureMR depth ops; DA v2-S refinement if permitted by pipeline | PICO’s per-frame depth exposure for third-party apps is via SecureMR/camera APIs, not a Meta-style depth swapchain |
| Meta PCA + YOLOv9t Sentis + depth raycast | SecureMR pipeline: `RectifiedVSTAccess` → YOLO11n/YOLOE/FastSAM-S (QNN) → `uvTo3DInCameraSpace` / custom back-projection → render operator or global tensor → app graph via readback (permission-gated) | Do **not** port Unity Inference Engine; use QNN context binaries in SecureMR. Feature-flag `XR_PICO_camera_image` path if raw frames are explicitly permitted |
| Android XR `XR_EXT_spatial_entity` / depth / mesh | Adapter maps PICO entities/providers to common `SpatialEntity` model; use `XR_PICO_camera_image` only with feature detection | PICO extensions are vendor-specific; `XR_EXT_spatial_entity` is not currently available on PICO 4 Ultra per public docs |
| YOLO11n / YOLOE / FastSAM-S / DAv2-S | Convert ONNX → QNN context binary via SecureMR Docker/AI Hub; target HTP; profile on PICO 4 Ultra; keep per-model precision as in AI Hub (w8a8 for YOLO, w8a16 for FastSAM/DAv2) | Validate accuracy after PTQ; test QNN runtime version on PICO OS |
| FastVLM / InternVL / Moondream2 | Not yet in SecureMR-supported catalog; options: (a) wrap ONNX partitions as QNN context binary in SecureMR if op coverage allows, (b) app-side ExecuTorch/ORT QNN engine, (c) run on a companion device during initial product phase | VLM must stay off the frame loop; measure NPU/thermal cost and memory |
| Scene graph / tracker | Engine-agnostic C++/C# library reading PICO poses/anchors and model results | Use PICO timestamps; world-lock graph nodes with PICO anchors |

**PICO-specific cautions**

- Query extension support at runtime (`xrGetSystemProperties`, `XR_BD_spatial_*` support structs, `XR_PICO_secure_mixed_reality`); PICO OS versions vary materially.
- PICO docs recommend storing mesh data and stopping the mesh provider when real-time updates no longer add value; do this before launching heavy NPU/VLM workloads.
- SecureMR readback of global tensors is the explicit export boundary; keep sensitive intermediates pipeline-local and request only what the graph needs. Validate PICO store/privacy requirements before enabling raw camera or readback.
- PICO 4 Ultra’s MR alignment is up to 72 Hz per specs even though the display is 90 Hz; schedule to the stricter 72 Hz deadline for camera-overlay coherence, then use spare display refreshes opportunistically.
- PICO OS 6 / Project Swan (2026) changes the hardware and toolchain; keep the portable adapter layer so PICO 4 Ultra-specific assumptions do not leak upward.

### 4.4 Top-5 prioritized recommendations

1. **Build the geometric backbone on OS-native metric mesh/scene + anchors, not on monocular depth.**
   - PICO: `XR_BD_spatial_mesh` (real-time, semantic, LOD) + `XR_BD_spatial_scene` (Room Capture furniture labels) + `XR_BD_spatial_anchor`; request `SPATIAL_DATA`; cache/stop mesh provider when idle.
   - Fallback: Android XR spatial entities/mesh/depth, Meta Scene+Depth, visionOS ARKit.
   - Use DAv2-S w8a16 (5–10 Hz, ~34 ms) only as a boundary-aware refinement aligned to OS metric depth. This alone solves most placement, occlusion and room-structure needs.

2. **Run a closed-set CNN detector on the Hexagon NPU as the per-frame/10 Hz semantic trigger: YOLO11n w8a8 (≈2 ms, 64 MB profile), fine-tuned to the deployment domain.**
   - Convert ONNX→QNN context binary; run inside SecureMR on PICO; keep NMS simple and deterministic.
   - Add **FastSAM-S w8a16** (≈7.5 ms) for fast masks on tracked/selected objects, or **EdgeSAM** as a promptable refiner if QNN delegation validates. Do not run SAM2.1 per frame (encoder ~0.1 s, ~1.9 GB peak).
   - For open-vocab queries, add **YOLOE-11-S** as an on-demand 1–5 Hz detector with cached text embeddings; evaluate conversion/latency first (YOLO-World on XR2 Gen 2 is only ~8 FPS with a 1.3–1.4 GB text encoder).

3. **Implement a portable world-frame 3D tracker + scene graph, not a bag of 2D overlay boxes.**
   - Sample masks, back-project with timestamp-matched camera pose and metric depth, accumulate multi-view points, fit gravity-aligned OBBs; track with 3D Kalman + Hungarian using 3D IoU, center/Mahalanobis and optional appearance embeddings; manage tentative/confirmed/coasting/deleted states; attach confirmed static objects to spatial anchors.
   - Build a compact layered scene graph (room → surfaces → objects → geometric relations) with open-vocab embeddings and OS labels as priors; refine attributes/affordances with a VLM only on demand. This is directly informed by ConceptGraphs, Open3DSG, SceneGraphFusion, Hydra and AB3DMOT/OC-SORT.

4. **On PICO 4 Ultra, make SecureMR + QNN context binaries the production inference path; keep raw camera behind a feature flag.**
   - SecureMR gives privacy isolation, OpenXR-level camera/depth access, rectified stereo tensors, timestamp/camera matrix and `uvTo3DInCameraSpace`; QNN context binaries are the fastest route to Hexagon NPU.
   - Do not ship Unity Inference Engine as the performance path (CPU/GPU only, main thread). If using Unity, bridge to native SecureMR/QNN.
   - Optional raw RGB (`XR_PICO_camera_image`, OS ≥5.15, `CAMERA` permission; or legacy `XR_BD_camera_image`/Enterprise APIs) only after PICO policy/permission confirmation and with a SecureMR fallback.

5. **Add a slow, on-demand VLM layer (≤0.5 Hz) with a hard memory cap; do not put a 7B model on the headset.**
   - Primary candidate: **FastVLM-0.5B** (best published TTFT/perf; 0.6–1.0 GB estimated working set; int8/int16 QNN evidence on 8 Elite Gen 5).
   - Accuracy alternatives: **InternVL3.5-2B / InternVL2.5-2B**, **SmolVLM2-500M/2.2B**, **Moondream2** (grounded detect/point/OCR), **Gemma 3n E2B/E4B** if runtime support exists. Avoid Qwen2.5-VL-7B and other 7B models on 12 GB XR2 Gen 2.
   - Feed the VLM a compact scene-graph JSON plus one cropped/current frame; use it for attributes, OCR, disambiguation and planning. Resolve answers back to graph node IDs and world anchors; never accept VLM-generated 3D coordinates directly.

### 4.5 What to measure next on PICO 4 Ultra

1. SecureMR end-to-end latency and FPS for YOLO11n w8a8, FastSAM-S w8a16, DAv2-S w8a16, and YOLOE-11-S (with cached text embeddings) at the planned camera resolutions (720p/1080p), including pipeline sync and readback costs.
2. Capture-to-overlay latency (p50/p95) and frame-time stability at 72 Hz MR alignment over a 30-minute session, with thermal traces and memory (PSS).
3. Raw-camera path eligibility: `XR_PICO_camera_image` availability on target PICO OS 5.15.x consumer firmware, runtime permission UX, format/resolution/FPS, and whether PICO store policy permits the use case.
4. Accuracy delta of QNN-quantized models vs float on indoor/enterprise captures (mAP/mIoU, depth δ1/AbsRel, OBB extent error) and failure cases for transparent/reflective/small objects.
5. Scene graph quality: ID switches and 3D IoU/center error under fast head motion and occlusion; relation precision for `on`/`in`/`near`; VLM query success with graph-grounded prompts.
6. Fallback behavior when `SPATIAL_DATA` is denied, mesh provider is stopped, user has not run Room Capture, or OS version lacks a given extension.

---

## Source index (selected)

**Apple**
- [ARKit in visionOS](https://developer.apple.com/documentation/arkit/arkit-in-visionos) · [Incorporating real-world surroundings](https://developer.apple.com/documentation/visionos/incorporating-real-world-surroundings-in-an-immersive-experience) · [Object tracking with ARKit](https://developer.apple.com/documentation/visionos/using-a-reference-object-with-arkit-in-visionos) · [Accessing the main camera](https://developer.apple.com/documentation/visionos/accessing-the-main-camera)
- [Apple Vision Pro specs](https://support.apple.com/en-us/117810) · [Foundation Models](https://developer.apple.com/documentation/foundationmodels) · [Detecting available Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models)
- [FastVLM paper](https://arxiv.org/html/2412.13303v2) · [FastVLM repo](https://github.com/apple-aiml-research/ml-fastvlm) · [Depth Pro paper](https://arxiv.org/html/2410.02073v2)

**Meta**
- [OpenXR Scene Overview](https://developers.meta.com/horizon/documentation/native/android/openxr-scene-overview) · [Semantic labels](https://developers.meta.com/vr/documentation/unreal/unreal-scene-supported-semantic-labels) · [MRUK features](https://developers.meta.com/horizon/documentation/unity/unity-mr-utility-kit-features)
- [OpenXR Depth API](https://developers.meta.com/horizon/documentation/native/android/mobile-depth/) · [Depth API FAQ](https://latest.developers.meta.com/horizon/documentation/unity/unity-depthapi-troubleshooting-faq/) · [PCA overview](https://developers.meta.com/horizon/documentation/unity/unity-pca-overview) · [PCA in Unity](https://developers.meta.com/horizon/documentation/unity/unity-pca-documentation)
- [Multi Object Detection sample](https://developers.meta.com/horizon/documentation/unity/unity-sample-camera-object-detection) · [Unity Inference Engine with PCA](https://developers.meta.com/vr/documentation/unity/unity-pca-sentis/) · [Unity Inference Engine backends](https://docs.unity3d.com/Packages/com.unity.ai.inference@2.2/manual/how-inference-engine-runs-a-model.html)

**Android XR / Samsung**
- [Android XR OpenXR](https://developer.android.com/develop/xr/openxr) · [OpenXR extensions](https://developer.android.com/develop/xr/openxr/extensions) · [XR_EXT_spatial_entity](https://developer.android.com/develop/xr/openxr/extensions/XR_EXT_spatial_entity) · [XR_ANDROID_scene_meshing](https://developer.android.com/develop/xr/openxr/extensions/XR_ANDROID_scene_meshing)
- [ARCore for Jetpack XR](https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore) · [Depth](https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/depth) · [Geospatial](https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/geospatial) · [AugmentedObject](https://developer.android.com/reference/androidx/xr/arcore/AugmentedObject) · [ARCore for Jetpack XR releases](https://developer.android.com/jetpack/androidx/releases/xr-arcore)
- [Galaxy XR announcement](https://news.samsung.com/global/introducing-galaxy-xr-opening-new-worlds)

**PICO**
- [PICO devices](https://developer.picoxr.com/document/discover/xr-devices) · [Spatial Mesh](https://developer.picoxr.com/document/unity-openxr/spatial-mesh) · [Scene Capture](https://developer.picoxr.com/document/unity/scene-capture) · [Spatial Anchor](https://developer.picoxr.com/document/unity-openxr/spatial-anchor) · [Spatial data permission](https://developer.picoxr.com/document/unity/spatial-data-permission-control)
- [Camera image data (user device)](https://developer.picoxr.com/document/unity/camera-image-data-management) · [XR_BD_camera_image](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XR_BD_camera_image.html) · [XrSenseDataProviderTypeBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSenseDataProviderTypeBD.html) · [XrSystemSpatialMeshPropertiesBD](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrSystemSpatialMeshPropertiesBD.html)
- [SecureMR overview](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/securemr-overview/) · [Introducing SecureMR](https://developer.picoxr.com/news/introducing-securemr) · [Convert and profile models](https://developer.picoxr.com/document/unity/profile-securemr-models) · [Create a QNN model](https://developer.picoxr.com/document/native/create-a-qnn-model-to-run-algorithms) · [SpatialML-Samples](https://github.com/Pico-Developer/SpatialML-Samples) · [Privacy and data boundaries](https://developer.picoxr.com/document/pico-unity-spatialml/concepts-privacy-and-data-boundaries/)
- [PICO 4 Ultra MR features](https://developer.picoxr.com/blog/pico4-ultra-mr-features/) · [PICO 4 Ultra Enterprise](https://www.picoxr.com/de/about/newsroom/pico-4-ultra-enterprise) · [Object tracking (peripherals)](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/object-tracking) · [OpenXR extension support matrix](https://github.khronos.org/OpenXR-Inventory/runtime_extension_support.html)

**Magic Leap / Microsoft / Snapdragon Spaces**
- [Magic Leap 2 sensors](https://developer-docs.magicleap.cloud/docs/device/hardware/sensors/) · [Magic Leap 2 specs PDF](https://www.tdsynnex.com/na/us/magic-leap/wp-content/uploads/sites/85/2024/05/Magic-Leap-2_Full-Technology-Specifications_190224_English_5.9.pdf)
- [HoloLens Scene Understanding SDK](https://learn.microsoft.com/en-us/windows/mixed-reality/develop/unity/scene-understanding-sdk) · [HoloLens scene understanding design](https://learn.microsoft.com/en-us/windows/mixed-reality/design/scene-understanding) · [HoloLens spatial mapping](https://learn.microsoft.com/en-us/windows/mixed-reality/design/spatial-mapping)
- [Snapdragon Spaces](https://spaces.qualcomm.com/) · [Spatial Mapping and Meshing](https://spaces.qualcomm.com/all/introducing-spatial-mapping-meshing/)

**Runtimes / hardware**
- [Snapdragon XR2 Gen 2 product brief](https://docs.qualcomm.com/bundle/publicresource/87-73689-1_REV_A_Snapdragon_XR2_Gen_2_Platform_Product_Brief.pdf) · [Qualcomm AI Hub](https://aihub.qualcomm.com/models) · [AI Hub release notes](https://workbench.aihub.qualcomm.com/docs/hub/release_notes.html)
- [LiteRT QNN blog](https://developers.googleblog.com/unlocking-peak-performance-on-qualcomm-npu-with-litert/) · [LiteRT Qualcomm NPU docs](https://developers.google.com/edge/litert/next/qualcomm) · [NNAPI migration](https://developer.android.com/ndk/guides/neuralnetworks/migration-guide)
- [ExecuTorch 1.0](https://pytorch.org/blog/introducing-executorch-1-0/) · [Qualcomm ExecuTorch blog](https://www.qualcomm.com/developer/blog/2025/10/bringing-edge-ai-performance-to-pytorch-developers-with-executorch-1-0) · [ONNX Runtime QNN EP](https://onnxruntime.ai/docs/execution-providers/QNN-ExecutionProvider.html)
- [AIvaluateXR](https://arxiv.org/html/2502.15761v2) · [XRLab-SDK](https://github.com/mcbu-xrlab/XRLab-SDK)

**Models / scene graphs**
- [Ultralytics YOLO11](https://docs.ultralytics.com/models/yolo11/) · [YOLOv12](https://github.com/sunsmarterjie/yolov12) · [YOLOE ICCV 2025](https://openaccess.thecvf.com/content/ICCV2025/papers/Wang_YOLOE_Real-Time_Seeing_Anything_ICCV_2025_paper.pdf) · [RF-DETR](https://roboflow.com/blog/rf-detr-nano-small-medium) · [RF-DETR benchmarks](https://github.com/roboflow/rf-detr/blob/develop/docs/learn/benchmarks.md) · [RT-DETRv2](https://arxiv.org/abs/2407.17140)
- [EdgeSAM](https://github.com/chongzhou96/EdgeSAM) · [MobileSAM](https://github.com/ChaoningZhang/MobileSAM) · [FastSAM](https://github.com/CASIA-LMC-Lab/FastSAM)
- [Depth Anything V2](https://github.com/DepthAnything/Depth-Anything-V2) · [DAv2 paper](https://arxiv.org/html/2406.09414v2) · [Depth Anything V3 / AI Hub](https://aihub.qualcomm.com/models/depth_anything_v3) · [UniDepth](https://github.com/lpiccinelli-eth/UniDepth) · [Metric3D](https://github.com/YvanYin/Metric3D) · [Metric3D v2 paper](https://arxiv.org/html/2404.15506v2) · [DSINE](https://github.com/baegwangbin/DSINE)
- [SmolVLM2](https://huggingface.co/blog/smolvlm2) · [Gemma 3](https://blog.google/innovation-and-ai/technology/developers-tools/gemma-3/) · [Gemma 3n](https://ai.google.dev/gemma/docs/gemma-3n) · [PaliGemma 2](https://developers.googleblog.com/en/introducing-paligemma-2-powerful-vision-language-models-simple-fine-tuning/) · [InternVL2.5-1B](https://huggingface.co/OpenGVLab/InternVL2_5-1B) · [InternVL2.5-2B](https://huggingface.co/OpenGVLab/InternVL2_5-2B) · [Moondream models](https://moondream.ai/models)
- [ConceptGraphs](https://arxiv.org/abs/2309.16650) · [Open3DSG](https://arxiv.org/abs/2402.12259) · [Open-Vocabulary Functional 3D Scene Graphs (CVPR 2025)](https://openaccess.thecvf.com/content/CVPR2025/html/Zhang_Open-Vocabulary_Functional_3D_Scene_Graphs_for_Real-World_Indoor_Spaces_CVPR_2025_paper.html) · [SceneGraphFusion](https://arxiv.org/abs/2103.14898) · [Hydra](https://arxiv.org/abs/2201.13360) · [AB3DMOT](https://arxiv.org/html/2008.08063) · [OC-SORT](https://github.com/noahcao/OC_SORT)
