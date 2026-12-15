# Cloud & Edge Environment Recognition for Spatial XR
## Frontier VLMs, 3D Foundation Models, and Hybrid Local + PC-LAN + Cloud Architectures (2024–2026)

**Author:** Researcher 2 (`research_cloud_env_spatial`)  
**Date:** 14 December 2026  
**Scope:** Platform-agnostic research across XR/spatial computing (Unity, Unreal, visionOS, Horizon OS, Android XR, PICO, ROS 2, WebRTC/FastAPI/gRPC, cloud APIs, and PC-LAN GPU servers). The goal is to identify the best architecture to port onto PICO 4 Ultra, without limiting the design to any single engine or runtime.  
**Constraint:** This document is research only; no source files were modified.

---

## 0. Executive Summary

1. **The best XR architecture is hybrid, not purely cloud or purely on-device.** The headset should own pose, anchors, rendering, and keyframe capture; a PC-LAN GPU server should own high-volume 2D/3D perception and 3D scene modeling; a cloud API should be an asynchronous "long-tail reasoning" tier, not the per-frame render loop.
2. **Gemini Robotics ER 2 is the closest thing to a production "spatial grounding API" family as of late 2026**, with pointing, tracking, 2D boxes, trajectories, multi-step orchestration, video moment/progress understanding, and a Live API streaming variant. However, it is preview-only, capped at ~1 FPS visual input in streaming mode, based on Gemini 3.5 Flash, and will move from USD 1/5 to USD 2/10 per million input/output tokens on 1 January 2027. The older Gemini 2.5 Pro/Flash and 2.0 endpoints are deprecated/routed, so any design must be model-version agnostic ([Gemini docs](https://ai.google.dev/gemini-api/docs/robotics-overview), [pricing](https://ai.google.dev/gemini-api/docs/pricing), [deprecations](https://ai.google.dev/gemini-api/docs/deprecations)).
3. **Qwen3-VL is the strongest open-weight grounding family to put on a LAN GPU.** It emits 2D boxes/points in relative 0–1000 coordinates and 9-DoF 3D boxes with camera intrinsics, ships from 2B to 235B-A22B under Apache-2.0, and is deployable with vLLM/SGLang. Its 235B-A22B variant tops independent visual-grounding benchmarks such as GroundingME (45.1%; 49.8% in Thinking mode), and 8B/30B-A3B variants fit a 24 GB RTX 4090 when quantized ([Qwen3-VL](https://github.com/QwenLM/Qwen3-VL), [tech report](https://arxiv.org/abs/2511.21631), [GroundingME](https://groundingme.github.io/)).
4. **OpenAI GPT and Anthropic Claude are excellent reasoning/planning VLMs, but are not native metric localizers.** OpenAI's own docs list precise spatial localization as a limitation; GroundingME could not extract usable boxes from GPT-5 or Claude Sonnet 4.5 under a unified prompt; RF100-VL found GPT-5 far behind Gemini 2.5 Pro for open-set detection (1.5 vs 13.3 mAP). Use them for explanation, verification, planning, and long-tail semantics, paired with a dedicated detector or VLM grounder ([OpenAI vision](https://developers.openai.com/api/docs/guides/images-vision), [GroundingME](https://arxiv.org/abs/2512.17495), [RF100-VL eval](https://roboflow.com/blog/gpt-5-vision-multimodal-evaluation)).
5. **Molmo 2 / MolmoPoint are the best open pointing specialists and are small enough for local serving.** MolmoPoint-8B reaches 70.7% on PointBench and 89.2 F1 on PixMo-Points, ahead of much larger proprietary models on the authors' evaluations; Molmo 2 adds video pointing and tracking. They are ideal for "point at what I mean" interactions and ROI selection, not for structured 3D object graphs by themselves ([MolmoPoint](https://allenai.org/blog/molmopoint), [Molmo 2](https://allenai.org/blog/molmo2)).
6. **For 3D, the practical division of labour is: headset SLAM/anchors for metric pose and geometry; LAN/cloud 3D foundation models for structured refinement.** SpatialLM 1.1 (0.5B/1B) turns a gravity-aligned point cloud into walls, doors, windows, and oriented object boxes; VGGT/MapAnything turn unordered keyframes into camera poses, depth, and metric point maps; open-vocab scene graphs (ConceptGraphs, HOV-SG, Clio, OpenMask3D) turn detections and CLIP/DINO features into queryable object graphs. None of the heavy 3D models should run continuously on a standalone XR2 Gen 2 headset ([SpatialLM](https://github.com/manycore-research/SpatialLM), [VGGT](https://github.com/facebookresearch/vggt), [MapAnything](https://github.com/facebookresearch/map-anything), [ConceptGraphs](https://concept-graphs.github.io/)).
7. **Keyframe pose-gating and asynchronous reconciliation are the core engineering innovations.** Capture at 0.2–1 keyframes/s based on translation/rotation thresholds, covisibility, dwell/gaze, and cloud-requested re-observation; never upload 30–90 FPS raw video. Attach the pose captured at frame exposure, intrinsics/extrinsics, anchor UUID, and map version to every keyframe. Treat local SLAM/anchors/mesh as geometry authority and VLM outputs as versioned semantic hypotheses.
8. **PICO 4 Ultra is technically well-suited for this design.** It has Snapdragon XR2 Gen 2, 12 GB RAM, Wi-Fi 7, dual 32 MP RGB passthrough cameras, an iToF depth sensor, and—critically—a `PXR_CameraImage` API on PICO OS 5.15+ exposing stereo RGB images, timestamps, intrinsics, and camera-to-device extrinsics via the OpenXR `XR_PICO_camera_image` extension. Its SensePack provides spatial anchors, shared/cloud anchors, spatial mesh, and scene capture with semantic Box2D/Box3D labels ([PICO specs](https://www.picoxr.com/global/products/pico4-ultra/specs), [camera API](https://developer.picoxr.com/document/unity/camera-image-data-management/), [SDK release notes](https://github.com/Pico-Developer/PICO-Unity-Integration-SDK/releases)).

**Bottom line for the PICO port:** build a thin OpenXR/Unity client that emits a canonical `xr.observation.v1` keyframe envelope; run Qwen3-VL-8B (or 30B-A3B 4-bit) + Grounded-SAM-2/SAM 2 + SpatialLM 1.1 + scene-graph service on a LAN PC (RTX 4090/5090); and add a server-side cloud broker for Gemini Robotics ER 2 (primary cloud spatial reasoner) plus an optional planner (Gemini 4 / GPT / Claude). Expected cloud cost at 1 FPS for ER 2 is roughly **USD 0.097/min in 2026, rising to USD 0.194/min in 2027** under explicit assumptions; a LAN GPU is roughly **USD 0.90/hour** rented and has effectively zero marginal inference cost ([cost assumptions below](#29-cost-model-per-keyframe-and-minute)).

---

## 1. Method, Scope and Volatility Warning

This report prioritizes primary sources: official API/model documentation, pricing pages, GitHub repositories, arXiv/peer-reviewed papers, and platform developer documentation. Third-party benchmarks and community measurements are labelled as such. All prices, endpoints, and model names reflect the state of public documentation retrieved on **14 December 2026**.

The frontier model landscape is changing monthly. Three examples that directly affect architecture:

| Change observed in 2026 | Impact on architecture |
|---|---|
| `gemini-2.5-pro` and `gemini-2.5-flash` deprecated on 1 Dec 2026 and auto-route to Gemini 3.8 Flash / Gemini 3.5 Flash-Lite | Never hard-code legacy Gemini 2.5 model IDs; centralize model selection and regression-test prompts on each migration |
| Gemini Robotics ER 2 preview released 30 Jul 2026; ER 1.6 retired 31 Aug 2026 | Treat ER as a versioned capability with compatibility adapters; keep a self-hosted Qwen fallback because preview endpoints can change or be withdrawn |
| OpenAI pricing now spans GPT-4o/4.1, GPT-5.2/5.4, and GPT-6.x (Sol/Terra/Luna/Astra) with different image tokenization rules | Store tokenizer rules and prices in configuration; per-keyframe cost can vary by >10× across model tiers |

---

## 2. Frontier Cloud VLMs with Native Spatial Grounding

### 2.1 Coordinate and output conventions (critical integration detail)

The single biggest source of silent failure across VLMs is coordinate convention mismatch. Gemini uses `[y, x]` / `[ymin, xmin, ymax, xmax]`; Qwen uses `[x, y]` / `[xmin, ymin, xmax, ymax]`; Claude prefers absolute pixels rather than normalized coordinates; OpenAI models have no single native grounding convention. Normalize immediately at the adapter boundary into one canonical internal schema (this report uses `xcyc/xyxy` in pixel space plus explicit `convention` fields).

| Provider / model | 2D point | 2D box | 3D box / depth | Coordinate space and notes |
|---|---|---|---|---|
| **Gemini (2.5, 3.x, 4, Robotics ER 2)** | `[y, x]`, normalized 0–1000 | `[ymin, xmin, ymax, xmax]` normalized 0–1000; ER 2 examples use `{label, y, x, y2, x2}` | Experimental 9-vector: `[x_center, y_center, z_center (m), x_size, y_size, z_size (m), roll, pitch, yaw (deg)]` in camera frame | Top-left origin. Gemini docs state 3D boxes/points are experimental and **2D boxes are more accurate**; prompt format matters; Gemini 3 often needs explicit "3D metric format" prompts ([spatial docs](https://ai.google.dev/gemini-api/docs/robotics-spatial), [3D cookbook](https://colab.research.google.com/github/google-gemini/cookbook/blob/main/examples/Spatial_understanding_3d.ipynb)) |
| **Qwen2.5-VL** | Point | `bbox_2d` | None native | **Absolute pixel coordinates** of the processed image; visual tokens are 28×28 px, so quantisation error up to ~28 px; rescale from the processor-resized image ([official issue](https://github.com/QwenLM/Qwen2.5-VL/issues/676)) |
| **Qwen3-VL** | `point_2d` / `point_yx` | `bbox_2d` | 9-DoF 3D box JSON in camera frame; cookbook accepts camera intrinsics (fallback approximate intrinsics, often 60° FOV) | **Relative 0–1000 coordinates** (some docs describe 0–1 relative coordinates); values are treated as text tokens; output can be `[xmin, ymin, xmax, ymax]` or `[x, y]` ([Qwen3-VL repo](https://github.com/QwenLM/Qwen3-VL), [3D grounding cookbook](https://github.com/QwenLM/Qwen3-VL/blob/main/cookbooks/3d_grounding.ipynb)) |
| **Claude Vision (4.x/5.x)** | Point in pixel coords | `[x1, y1, x2, y2]` pixel coords | None native | Works best with **absolute pixel coordinates**; normalized 0–1000 is explicitly discouraged. Returned pixels are in the **resized** image (1,568 px long edge/1,568 visual tokens standard; 2,576 px/4,784 tokens high-res from Claude 4.7), padded to multiples of 28; pre-resize or rescale ([coordinate docs](https://platform.claude.com/docs/en/build-with-claude/vision-coordinates), [vision docs](https://platform.claude.com/docs/en/build-with-claude/vision)) |
| **OpenAI GPT-4o/4.1/GPT-5/6.x** | Prompt-defined; no native schema | Prompt-defined / JSON schema | No native 3D grounding | Coordinates refer to the model-processed image. Use `detail: "original"` where supported for coordinate-sensitive work and rescale from processed dimensions; precise spatial localization is a documented limitation ([vision guide](https://developers.openai.com/api/docs/guides/images-vision)) |
| **Molmo 2 / MolmoPoint** | Point tokens / coordinates | Point-centric; can be grouped | None native | Open pointing/tracking; 8B model. Point output is ideal for gaze/gesture disambiguation ([Molmo 2](https://allenai.org/blog/molmo2), [MolmoPoint](https://allenai.org/blog/molmopoint)) |
| **NVIDIA Cosmos Reason 2** | 2D/3D point localization | 2D/3D bounding boxes + labels + reasoning | 2D/3D point and box localization per docs | Model-card/docs claim 2D/3D point localization and bounding-box coordinates; validate format on your deployment; context up to 256K ([Cosmos Reason2 docs](https://docs.nvidia.com/cosmos/2.2.0/reason2/index.html)) |

**Integration rule:** adapters must return `{convention, image_width, image_height, normalized: bool, box_order: "xyxy"|"yxyx", points_xy: [[x,y],...]}` and convert to a single canonical schema inside the server. Never let raw provider coordinates reach the scene graph.

---

### 2.2 Google Gemini family

#### 2.2.1 Gemini 2.5 Pro / Flash and 2.0 Flash (legacy status, persistent design lessons)

Gemini 2.0 Flash pioneered native 2D bounding boxes and experimental pointing/3D boxes; Gemini 2.5 Pro/Flash made bounding-box prompting robust and added "thinking" modes. As of 14 December 2026:

- `gemini-2.0-flash` was shut down on 1 June 2026.
- `gemini-2.5-pro` and `gemini-2.5-flash` were deprecated on 1 December 2026 and API requests auto-route to Gemini 3.8 Flash and Gemini 3.5 Flash-Lite respectively ([deprecations](https://ai.google.dev/gemini-api/docs/deprecations)).
- `gemini-2.5-flash-lite` remains available (input USD 0.10/MTok, output USD 0.40/MTok).
- Legacy list pricing for reference: Gemini 2.5 Pro USD 1.25/MTok input and USD 10/MTok output for ≤200K-token prompts; USD 2.50/USD 15 above 200K. Gemini 2.5 Flash was USD 0.30/USD 2.50 ([Google Cloud Model Garden pricing](https://cloud.google.com/model-garden/pricing)).
- Current Gemini Flash replacement: Gemini 3.8 Flash at USD 0.75/USD 3.75 per MTok through 31 December 2026, then USD 1.50/USD 7.50 from 1 January 2027. Current Gemini 4 family (Carbon/Neon/Hydrogen/Live) ranges from USD 1.50/USD 7.50 (Hydrogen) to USD 4/USD 20 (Carbon) per MTok ([Gemini API pricing](https://ai.google.dev/gemini-api/docs/pricing)).

Even though the 2.5 endpoints are legacy, their conventions remain the baseline for the Gemini spatial format: `[y, x]` points, `[ymin, xmin, ymax, xmax]` boxes, 0–1000 normalisation, 258 tokens per ≤384 px image or per 768×768 tile for larger images, and 263 video tokens/second in static processing (now expressed as ~100 tokens/s default low resolution / ~300 tokens/s high resolution for static video, and lower in agentic video mode) ([tokens guide](https://ai.google.dev/gemini-api/docs/tokens)).

**Observed benchmark position:** GroundingME evaluated Gemini 2.5 Pro at **20.7%** and Gemini 2.5 Flash at **18.7%** Accuracy@0.5, far below Qwen3-VL-A22B (45.1%) and Seed-1.6-Vision (42.6%). The authors noted Gemini 2.5 needed the coordinate order `[y1, x1, y2, x2]` in the prompt, otherwise accuracy dropped further ([GroundingME](https://groundingme.github.io/), [paper](https://arxiv.org/abs/2512.17495)). On RF100-VL zero-shot open-set detection in August 2025, Gemini 2.5 Pro led MLLMs at **13.3 mAP50:95**, ahead of GPT-5 (1.5) ([Roboflow](https://roboflow.com/blog/gpt-5-vision-multimodal-evaluation)).

#### 2.2.2 Gemini Robotics ER 2 (the primary cloud spatial-grounding candidate)

Launched 30 July 2026, Gemini Robotics ER 2 is a VLM based on Gemini 3.5 Flash, specialized for embodied reasoning. Two endpoints exist ([overview](https://ai.google.dev/gemini-api/docs/robotics-overview), [model card](https://deepmind.google/models/model-cards/gemini-robotics-er-2/)):

| Endpoint | Purpose | Key capabilities |
|---|---|---|
| `gemini-robotics-er-2-preview` | Standard request/response perception and orchestration | Pointing (≤10 objects recommended in examples), 2D bounding boxes, object tracking over video, trajectories, multi-step task orchestration, function calling, code execution, video progress/moment finding, multi-robot coordination |
| `gemini-robotics-er-2-streaming-preview` | Real-time agent sessions over Gemini Live API (WSS) | Bidirectional audio/image/text streaming, blocking tool calls, low-latency responses; no structured outputs, no context caching, no batch/flex/priority; input limit 131,072 tokens, output 65,536 tokens |

**Capabilities directly relevant to XR spatial scene understanding:**

- **Pointing and 2D boxes:** Native, JSON-structured; 0–1000 normalized `[y, x]` and labels. Example output is a JSON array such as `[{"point":[376,508],"label":"small banana"}, ...]`. Box prompt example: `[{"label": "...", "y": y_min, "x": x_min, "y2": y_max, "x2": x_max}]` ([spatial reasoning docs](https://ai.google.dev/gemini-api/docs/robotics-spatial)).
- **Object tracking in video:** Prompt the model to return a point per frame containing the target (`[{"point":[y,x],"label":...}]`). This is frame-level point tracking, not dense mask tracking; pair with SAM 2 for masks/IDs.
- **Trajectories:** Generates waypoint sequences `[{"step": int, "point": [y,x], "action": "..."}]`. Useful for "how do I move this / where should I place this" guidance, not robotic control on XR.
- **Spatial reasoning and affordance-style queries:** Docs show "point to the object I need to remove to make room for my laptop" and multi-step "pack a lunch bag" pointing/instructions. This is the closest cloud API to XR "what should I move / where should it go" queries.
- **Segmentation masks:** Not highlighted on the main spatial docs page, but the Robotics cookbook demonstrates base64 PNG masks within a `box_2d` region. Validate output stability in production; masks are coarse relative to SAM 2.
- **Orchestration/agentic:** Code execution and "agentic vision" allow zooming/cropping/manipulating images; function calling and BLOCKING tools in streaming sessions.
- **Streaming constraints:** Visual frames are JPEG at **≤1 FPS** (docs state "images (JPEG <=1FPS)"), with audio raw 16-bit PCM at 16 kHz; output is text. Video frames alone do not trigger turns—you need a text/audio prompt, so a 1 Hz "heartbeat" pattern is required for proactive monitoring. Sending a new prompt while the model is generating interrupts (barge-in) and can cancel in-flight tool calls; wait for `turn_complete` before the next heartbeat ([streaming docs](https://ai.google.dev/gemini-api/docs/robotics-streaming)).

**Pricing and non-functional constraints:**

- Standard and streaming preview pricing through 31 December 2026: **USD 1.00/MTok input (text/image/video/audio), USD 5.00/MTok output** (including thinking tokens). From 1 January 2027: **USD 2.00 input / USD 10.00 output**. Standard context caching: USD 0.10/MTok (through 2026) and USD 0.20/MTok from 2027; storage USD 0.50/MTok/hour (through 2026) then USD 1.00/MTok/hour. Batch API on standard is half price. Streaming does not support caching or structured outputs ([pricing in overview](https://ai.google.dev/gemini-api/docs/robotics-overview)).
- Thinking level: docs recommend **medium** as the latency/performance sweet spot; high thinking increases latency/cost. Use low/medium for 1 Hz keyframes and reserve high for hard spatial reasoning.
- **Safety/compliance:** The model card says not to use Robotics Models for safety-critical applications (healthcare, transportation, or where malfunction could cause death/injury/property damage). The docs include a privacy notice requiring notification/consent when identifiable persons are captured; blur faces/minimise personal data where practicable.
- **Preview risk:** preview endpoints, deprecation of ER 1.6 (31 Aug 2026) and ER 1.5 (30 Apr 2026) demonstrate frequent version churn. Keep prompts/model adapters versioned.

**Accuracy evidence:** In the MolmoPoint comparison table (compiled from the PointBench leaderboard), Gemini-Robotics-ER-1.5 scored **67.1%** average on PointBench (affordance 69.7, spatial 69.7, reasoning 60.1, steerability 67.5, counting 68.5), and Gemini 2.5 Pro scored **62.8%**, compared with human **89.1%**. ER 2 is newer and expected to be stronger, but no independent public 3D-box benchmark was found in the sources reviewed ([MolmoPoint paper](https://arxiv.org/abs/2603.28069)). A third-party summary reports ER 2 at 57.4% progress classification and 91.3% moment finding, but those figures were not verified against Google's release post here; treat as directional only.

#### 2.2.3 Gemini 4 / current frontier (context for model routing)

By December 2026, Google's frontier API includes Gemini 4 Carbon/Neon/Hydrogen (text/multimodal reasoning, 1M context, Nov 2026) and Gemini 4 Live (real-time multimodal audio, optional thinking levels, Proactive Video, image/video input at USD 1.00/MTok or USD 0.002/min, text output USD 4.50/MTok, Dec 2026). These are general frontier reasoners, not spatial-grounding specialists; use them behind the same server-side broker for hard scene reasoning and planning, while keeping ER 2 (or Qwen3-VL locally) for pointing/boxes/3D boxes ([Gemini pricing](https://ai.google.dev/gemini-api/docs/pricing)).

---

### 2.3 Qwen2.5-VL and Qwen3-VL (open weights, self-hostable)

**Family and deployment.** Qwen3-VL spans dense 2B/4B/8B/32B and MoE 30B-A3B/235B-A22B, each in Instruct and Thinking variants, Apache-2.0. Native context is 256K tokens, extensible to 1M with YaRN. Official serving guidance is vLLM ≥0.11.0 or SGLang with an OpenAI-compatible API; Docker images are provided ([Qwen3-VL GitHub](https://github.com/QwenLM/Qwen3-VL)). Qwen2.5-VL (3B/7B/32B/72B) remains relevant because SpatialLM 1.1 uses Qwen2.5-0.5B as one LLM backbone and because many edge deployments were built around Qwen2.5-VL.

**Grounding capabilities:**

- 2D boxes and points with relative coordinates (0–1000 scale) in Qwen3-VL, and absolute pixel coordinates in Qwen2.5-VL. The official cookbook includes "Precise Object Grounding Across Formats" and "3D Grounding" notebooks.
- 3D grounding: single image + referring expression → 9-DoF 3D box JSON in the camera frame; the cookbook accepts camera intrinsics and falls back to approximate intrinsics when absent ([cookbook](https://github.com/QwenLM/Qwen3-VL/blob/main/cookbooks/3d_grounding.ipynb), [technical report](https://arxiv.org/abs/2511.21631)).
- 3D is trained on Omni3D-style indoor/outdoor data; treat single-image 3D boxes as useful priors, not measurement-grade CAD. Fuse with depth/SLAM/mesh before anchoring.

**Reported benchmark numbers (from the technical report and independent GroundingME):**

| Benchmark | Qwen3-VL-235B-A22B Thinking | Qwen3-VL-235B-A22B Instruct | Qwen3-VL-32B Instruct | Qwen3-VL-8B Instruct | Qwen2.5-VL-72B |
|---|---:|---:|---:|---:|---:|
| RefCOCO average | 92.1 | 91.9 | 91.9 | 89.1 | — |
| ODinW-13 mAP | 43.2 | 48.6 | — | — | — |
| ScreenSpot-Pro | 61.8 | 62.0 | 57.9 | 54.6 | — |
| GroundingME total Acc@0.5 (no thinking) | **45.1** (49.8 Thinking) | 45.1 | 39.5 | 31.0 | 29.6 |

Sources: [Qwen3-VL technical report](https://arxiv.org/abs/2511.21631) (Tables 2–4 and §5.5/5.10), [GroundingME leaderboard](https://groundingme.github.io/). Qwen3-VL-A22B was the best-scoring model in GroundingME at publication (Dec 2025); in the Thinking leaderboard it reached 49.8%, still far below human performance. Qwen3-VL-235B-A22B also scored 58.3% on PointBench in the MolmoPoint comparison, behind MolmoPoint-8B (70.7%) and Molmo2-8B (68.7%) ([MolmoPoint](https://arxiv.org/abs/2603.28069)).

**Hardware realities for a PC-LAN GPU (community/third-party measurements, treat as planning estimates):**

| Variant | Precision | Approx. weights | Fit on RTX 4090 24 GB? | Measured/estimated speed |
|---|---|---:|---|---|
| Qwen3-VL-8B | Q4_K_M / Q8_0 | ~4.7 GB / ~8.7 GB | Yes, comfortable (Q8 + 16K KV ≈ 11.1 GB) | ~158 tok/s Q4, ~102 tok/s Q8 generation on llama.cpp; prefill ~10k tok/s ([Local LLM Advisor](https://localllmadvisor.com/can-run/qwen3-vl-8b-on-rtx-4090-24gb.html)) |
| Qwen3-VL-30B-A3B | Q4_K_M / AWQ 4-bit | ~17.3–19 GB | Yes, tight (~22 GB with 16K context) | ~225 tok/s decode on RTX 4090 (estimate); 2×A6000 vLLM averaged ~0.39–0.47 s per image request ([vLLM forum](https://discuss.vllm.ai/t/weird-benchmarking-results-regardin-qwenvl-30b-8b-4b-solved-moe-xd/1757)) |
| Qwen3-VL-30B-A3B | BF16 / FP8 | ~62 GB / ~32 GB | No | Needs 2–3×24 GB or one 48–80 GB GPU |
| Qwen3-VL-32B | BF16 / 4-bit | ~64 GB / ~20 GB | 4-bit only, tight | For best 2D accuracy on a 32 GB RTX 5090 or 48 GB card |
| Qwen3-VL-235B-A22B | BF16 / FP8 | ~470 GB / ~235 GB weights | No | Official vLLM example uses 8×H100/H200 FP8 with expert parallel ([Qwen3-VL](https://github.com/QwenLM/Qwen3-VL)) |

**Caveats:** Quantized llama.cpp builds have shown coordinate/grounding regressions on Qwen3-VL 4B/8B even in FP16 vs Transformers; always validate grounding separately from general VQA, and prefer vLLM/SGLang with official processors for production ([llama.cpp issue #17131](https://github.com/ggml-org/llama.cpp/issues/17131)). Qwen3-VL-2B/4B can be considered for on-device experimentation, but 12 GB shared headset RAM and thermal limits make an 8B/30B-A3B LAN server far more robust.

**Why Qwen matters:** It is the only family in this report that offers (a) open weights, (b) native 2D box/point grounding, (c) 3D box output with intrinsics, (d) video and long-context, and (e) local deployment on a single consumer GPU. It is the natural primary perception engine for the PC-LAN tier.

---

### 2.4 OpenAI GPT-4o / GPT-4.1 / GPT-5 / GPT-6.x, Realtime and Azure

**Vision pipeline and tokenization.** OpenAI's Responses API accepts images by URL, base64 data URL, or Files API ID, with `detail` levels `low`, `high`, `original`, `auto`. For coordinate-sensitive tasks, the docs recommend `detail: "original"` where supported and mapping returned coordinates back to the original image. Token rules ([vision guide](https://developers.openai.com/api/docs/guides/images-vision)):

- GPT-4o/GPT-4.1: base 85 tokens + 170 tokens per 512×512 tile (`detail: high`/`auto`); `low` = 85 tokens.
- GPT-5 (legacy list): 70 base tokens + 140 per tile; current pricing page still references GPT-5.2/5.4/5.x families.
- GPT-5.4+ and GPT-6.x: 32×32 pixel patches with a 1.2× token multiplier; e.g., a 1024×1024 image at `detail: high` = 1,024 patches × 1.2 = 1,229 tokens; 2048×2048 is scaled to 2,500 patches = 3,000 tokens. `detail: original` allows up to 30,000 patches and large pixel dimensions.

**Pricing (official standard rates, per MTok input/output, 14 Dec 2026):** GPT-4o USD 2.50/10.00; GPT-4.1 USD 2.00/8.00; GPT-5.2 USD 1.75/14.00; GPT-5.4 USD 2.50/15.00 (≤272K context); GPT-5.4-mini USD 0.75/4.50; GPT-6.2 Sol USD 2.00/10.00; GPT-6.3 Astra USD 8.00/40.00; GPT-6.1 Terra USD 1.00/5.00; GPT-6 Luna USD 0.10/0.50. Batch is half price on supported models ([OpenAI pricing](https://developers.openai.com/api/docs/pricing.md)). The GPT-5 original 2025 launch price was USD 1.25/10.00 (historical).

**Grounding accuracy reality:**

- OpenAI's own docs list **"Spatial reasoning: the model struggles with tasks requiring precise spatial localization, such as identifying chess positions"** and note that images may be resized before analysis even with `original` detail ([vision guide](https://developers.openai.com/api/docs/guides/images-vision)).
- GroundingME could not obtain usable bounding boxes from GPT-5 under the unified prompt, regardless of interpreting coordinates as absolute pixels or 0–999 normalized; they excluded it from the main results ([GroundingME appendix](https://arxiv.org/abs/2512.17495)).
- RF100-VL zero-shot detection: GPT-5 scored **1.5 mAP50:95** vs Gemini 2.5 Pro **13.3** (August 2025); vision-checkup results were stronger for general description/reasoning than for localization ([Roboflow](https://roboflow.com/blog/gpt-5-vision-multimodal-evaluation)).
- EASI (2025) found GPT-5 ranked first overall average on eight spatial-intelligence benchmarks, but still far below humans on perspective-taking, mental reconstruction, and compositional spatial reasoning; it is a strong *spatial reasoner*, not a calibrated 3D sensor ([EASI](https://arxiv.org/abs/2508.13142)).
- A Microsoft Foundry blog (April 2026) reports GPT-5.4 reaching ≥0.99 IoU on a small synthetic bounding-box prompt test where GPT-5.2 scored 0.765–0.88, and that richer prompts (image dimensions, grid overlays) improved GPT-5.2 by +0.145 IoU. This is a single-vendor synthetic test, but it supports "newer models + prompt scaffolding + explicit dimensions can improve pixel localisation" ([Microsoft blog](https://techcommunity.microsoft.com/blog/azure-ai-foundry-blog/gpt-capability-in-understanding-coordinates-how-gpt-5-4-transforms-spatial-preci/4506726)).

**Realtime API.** As of late 2026, `gpt-realtime-2.1` supports WebRTC, WebSocket, and SIP; image input is billed at USD 5.00/MTok (cached USD 0.50), audio at USD 32/64, text at USD 4/24. WebRTC "video" is best understood as image snapshots triggered during a live audio session rather than continuous video/3D understanding; webrtcHacks analysis confirmed frames are sent as image inputs at low FPS, not a full video-understanding stream ([OpenAI pricing](https://developers.openai.com/api/docs/pricing.md), [webrtcHacks](https://webrtchacks.com/?p=4634)). Use Realtime for natural voice+vision conversation, not as the primary spatial-perception loop.

**Azure / Microsoft Foundry.** Foundry Models aggregates 10,000+ models, including OpenAI GPT-5.x, Claude, and open models, with managed compute or serverless deployment, provisioned throughput, private networking, and global/data-zone/regional deployment choices. Vision-enabled chat models include the o-series, GPT-5 series, GPT-4.1, GPT-4.5, and GPT-4o; the Foundry vision guide notes a 20 MB max image size and a limit of 10 images per chat call in the portal/API ([Foundry models overview](https://learn.microsoft.com/en-us/azure/foundry/concepts/foundry-models-overview), [vision how-to](https://learn.microsoft.com/en-us/azure/foundry/openai/how-to/gpt-with-vision)). Azure does not add a native 3D grounding model; its value is enterprise governance, regional data processing, private networking, SLA/throughput, and access to multiple model families through one control plane. If the deployment is in the EU or another regulated region, prefer data-zone/regional deployments and verify which models support them.

**Recommended role:** scene reasoning, question answering, plan generation, instruction generation, and verification/ensembling of detections produced by Qwen3-VL/Grounded-SAM-2. Avoid relying on raw GPT/Claude boxes for metric anchoring.

---

### 2.5 Anthropic Claude Vision

**Capabilities and limits.** Claude accepts images (JPEG/PNG/GIF/WebP) up to 8,000×8,000 px, up to 600 images per API request (100 for 200K-context models). Image token cost = `ceil(w/28) × ceil(h/28)` visual tokens; standard tier caps at 1,568 px / 1,568 visual tokens; Claude 4.7+ high-resolution tier allows 2,576 px / 4,784 visual tokens. Examples: 1000×1000 = 1,296 tokens; 1920×1080 downsized to 1456×819 = 1,560 tokens on standard, or kept at 1920×1080 = 2,691 tokens on high-res ([vision docs](https://platform.claude.com/docs/en/build-with-claude/vision)).

Claude can return bounding boxes, points, and coordinates for UI elements, forms, tables, and charts, but Anthropic's docs explicitly say:

- "Claude works best with **absolute pixel coordinates**" and does not work well with 0–1000 normalized requests.
- Returned coordinates are relative to the **resized image**, not the original upload; images are padded to multiples of 28 px, and HTML/PDF rasterisation can break mapping.
- "Claude's spatial reasoning has limits... coordinate and localization outputs are approximate. Verify outputs before relying on them." Small elements lose precision when downscaled; crop and send the ROI for fine targets ([coordinates docs](https://platform.claude.com/docs/en/build-with-claude/vision-coordinates)).

**Independent grounding evidence.** GroundingME could not get usable boxes from Claude Sonnet 4.5 under the unified prompt; a tool-use variant (PyVision) scored only **12.4%** overall, with 7.3% on small objects ([GroundingME appendix F](https://arxiv.org/abs/2512.17495)). Claude remains excellent at describing scenes, explaining spatial relationships in prose, reading text/instruments, and planning; it is not a metric 3D localizer.

**Pricing anchor:** Claude Sonnet 4.5 list pricing was USD 3/MTok input and USD 15/MTok output; current Claude Opus 5.5 documents a USD 4/MTok high-resolution-tier input example. For a standard-tier 1920×1080 keyframe (1,560 image tokens + ~100 prompt tokens), input alone is ~USD 0.005 per keyframe, and ~USD 0.008 with 200 output tokens at Sonnet 4.5 rates. That is roughly 5× a Gemini Robotics ER 2 preview call (USD 0.00162/keyframe) and ~7–12× a Gemini Flash-class call (Gemini 2.5 Flash / 3.8 Flash); see §2.9 ([Anthropic pricing reference via example](https://platform.claude.com/docs/en/build-with-claude/vision), [Sonnet 4.5 comparison](https://playground.roboflow.com/models/compare/claude-4-5-sonnet-vs-mistral-large-4)).

**Recommended role:** high-quality explanation/QA, data extraction, and verification of scene-graph captions; never the sole source of 3D box coordinates.

---

### 2.6 Molmo 2 / MolmoPoint (open pointing and video tracking)

From AI2, the Molmo family pioneered open, human-collected pointing data (PixMo-Points: 2.3M question-point pairs over 223k images). Molmo 2 (Dec 2025) extends pointing to images, multi-image sets, and video, with three variants (4B, 8B Qwen3-based, and 7B Olmo-based), Apache-2.0 code/weights subject to third-party dataset research-use restrictions. It supports point-based tracking, counting by pointing, dense video captioning, and temporal event localisation ([Molmo 2 blog](https://allenai.org/blog/molmo2)).

MolmoPoint (Mar 2026) replaces text-coordinate decoding with dedicated grounding tokens that directly select visual tokens and refine to sub-patches. Reported results ([MolmoPoint blog](https://allenai.org/blog/molmopoint), [paper](https://arxiv.org/abs/2603.28069)):

| Benchmark | MolmoPoint-8B | Molmo2-8B | Gemini 3 Pro | Qwen3-VL-235B | GPT-5.2 | Human |
|---|---:|---:|---:|---:|---:|---:|
| PointBench average accuracy | **70.7** | 68.7 | — | 58.3 | — | 89.1 |
| PixMo-Points F1 | **89.2** | 85.2 | 77.8 | 53.4 | 31.6 | — |
| ScreenSpot-Pro (GUI pointing) | 61.1 (best fully open) | — | — | — | — | — |
| Video pointing win rate vs text-coordinate baseline | 59.1% (MolmoPoint) | — | — | — | — | — |

**XR relevance:** This is the best fit for gaze/controller "point at the thing I mean" disambiguation and ROI cropping before invoking a heavier VLM. It returns points, not boxes/3D poses, and general reasoning is below frontier cloud models. An 8B model fits on a 24 GB LAN GPU; 4B is viable for edge experiments.

---

### 2.7 NVIDIA Cosmos Reason 2, NIM and Grounded-SAM-2

**Cosmos Reason 2 (open weights, 2B/8B).** NVIDIA's reasoning VLM for physical AI, post-trained with physical common sense and embodied reasoning data. Documented features: spatio-temporal understanding with timestamp precision, object detection with **2D/3D point localization and bounding-box coordinates**, reasoning labels/explanations, and up to 256K input tokens ([Cosmos Reason2 docs](https://docs.nvidia.com/cosmos/2.2.0/reason2/index.html), [Cosmos overview](https://www.nvidia.com/en-us/ai/cosmos/)). Deployment is via NVIDIA NIM containers (OpenAI-compatible `/v1/chat/completions`), either on-prem on RTX/DGX-class GPUs or via build.nvidia.com. NIM docs say video defaults to 4 FPS sampling, each 32×32×2 pixel patch maps to a multimodal token, and the model performs best at ≤16k multimodal tokens ([NIM Cosmos Reason2 API](https://docs.nvidia.com/nim/vision-language-models/1.6.0/examples/cosmos-reason2/api.html)). Cosmos 3 (2026) adds a 4B Edge omni-model (VLM + world-action model) and 16B Nano / 64B Super variants, potentially interesting for future on-device or edge reasoning, but not yet validated for XR headsets here.

**Grounded-SAM-2 (open pipeline, local or cloud-assisted).** Grounding DINO / Florence-2 / DINO-X produce open-vocabulary 2D boxes from text; SAM 2 converts boxes/points to masks and tracks them across video. The repo supports local Grounding DINO and SAM 2, or DeepDataSpace cloud APIs for Grounding DINO 1.5/1.6 and DINO-X. It outputs JSON boxes + RLE masks and supports real-time live camera tracking with continuous IDs ([Grounded-SAM-2](https://github.com/IDEA-Research/Grounded-SAM-2)). It does not output labels beyond the prompt, captions, 3D boxes, or scene graphs—pair it with CLIP/DINOv2 embeddings and 3D lifting. This is the best price/performance workhorse for per-keyframe masks and object proposals on a LAN GPU.

---

### 2.8 Cross-model comparison

| Model / family | Access | Native 2D grounding | Native 3D boxes | Streaming visual input | Listed price (USD/MTok in/out) | Independent grounding signal | Best role in XR | Main caution |
|---|---|---|---|---|---|---|---|---|
| **Gemini Robotics ER 2** | Cloud API (preview) | Yes: points, boxes, video track points, trajectories | Experimental (9-vector camera frame) | Live API WSS, ≤1 FPS JPEG, text out | 1/5 through 2026; 2/10 from 2027 | PointBench ER-1.5 67.1; 2.5 Pro 62.8 | Cloud spatial reasoner, affordances, trajectories, orchestration | Preview; 1 FPS; thinking cost; deprecated ancestors |
| **Gemini 3.8 Flash / Gemini 4** | Cloud API | Yes (Gemini 2D format) | Experimental | Live API for Live models | 3.8 Flash 0.75/3.75 promo (2026); 1.50/7.50 (2027); Gemini 4 1.50–4.00 in / 7.50–20 out | 2.5 series: GroundingME 18.7–20.7; RF100-VL 13.3 (2.5 Pro) | High-volume cloud VLM, reasoning, Live video | Model churn; verify 3D outputs |
| **Qwen3-VL 8B / 30B-A3B / 32B** | Open weights, local vLLM | Yes: relative 0–1000 boxes/points | Yes: 9-DoF JSON with intrinsics | No native live API; client-side 1 FPS RPC | GPU amortisation (~USD 0.90/h rented 4090) | GroundingME 31.0 (8B), 35.7 (30B-A3B Instruct), 39.5 (32B), 45.1 (235B-A22B) | Primary LAN perception: boxes, points, OCR, 3D priors, captions | Quantization can degrade grounding; VRAM tightness |
| **Qwen3-VL 235B-A22B / Thinking** | Open weights, multi-GPU or hosted API | Yes | Yes | Client-side | Multi-GPU / hosted | GroundingME 45.1 / 49.8 Thinking; PointBench 58.3 | Highest-accuracy open cloud/self-hosted grounder | Needs 8×H100-class FP8 or hosted endpoint |
| **GPT-4o / 4.1 / GPT-5 / 6.x** | OpenAI API; Azure/Foundry | Prompt-defined only | No native | Realtime images (snapshot-like); not continuous video | 4o 2.50/10; 4.1 2/8; 5.2 1.75/14; 6.2 Sol 2/10; 6.3 Astra 8/40 | GPT-5 GroundingME boxes unusable; RF100-VL 1.5; EASI strong spatial reasoning | Planner, verifier, scene QA, voice conversation | Not a calibrated localizer; resizing/coordinate fragility |
| **Claude 4.x / 5.x Vision** | Anthropic API, Foundry, Bedrock, Google Cloud | Coordinates via prompt; approximate | No native | No live video; image requests | e.g., Sonnet 4.5 3/15; Opus 5.5 input $4/MTok high-res tier | GroundingME Sonnet 4.5 boxes unusable; tool-use 12.4% | Explanation, captions, data extraction, verification | High cost per frame; resizing/padding coordinate drift |
| **MolmoPoint-8B / Molmo 2** | Open weights | Points (SOTA pointing) | No | Video pointing/tracking via offline request | GPU amortisation | PointBench 68.7–70.7; PixMo-Points F1 85.2–89.2 | Gaze/gesture pointing, ROI selection, video tracking | Not a box/3D or general reasoning model |
| **Cosmos Reason 2 8B / NIM** | Open weights + NIM; build.nvidia.com dev tier | 2D points/boxes; 3D point/box localisation claimed | Claimed 2D/3D localisation | Video default 4 FPS sampling | Self-host / NVIDIA AI Enterprise; dev tier free | No independent GroundingME/PointBench result found | Physical/embodied reasoning, trajectory sanity, local deployment | Validate output format and 3D precision yourself |
| **Grounded-SAM-2** | Open local pipeline or DDS cloud API | Text→boxes→masks; video tracking | No (must lift with depth/pose) | Frame-by-frame tracking | Local GPU / DDS API | Not a VLM benchmark | Fast 2D masks, proposals, tracking on LAN GPU | Needs vocab prompts and association logic |

---

### 2.9 Cost model per keyframe and minute

There is no single published "per keyframe" price; the following is a transparent model. **Assumptions:** one 1280×720 keyframe (for OpenAI models a 1024×1024 image is used as the pricing basis because that is the closest standard high-detail example; 150 KB is assumed only for bandwidth, not cost), 100 text prompt tokens, 200 output tokens including visible answer and a modest thinking budget, and 1 keyframe/second continuous (or 0.2 keyframes/s event-driven). Image token counts: Gemini = 2×768×768 tiles = 516 tokens; OpenAI GPT-4o/4.1 tile-based = 85 + 4×170 = 765 tokens at 1024×1024 high detail, + 100 prompt = 865; GPT-5 (tile-based 70+140) = 70 + 4×140 = 630 + 100 = 730; GPT-5.2/5.4+/6.x (32×32-patch tokenization, 1.2× multiplier) = ceil(1,024 patches × 1.2) = 1,229 + 100 = 1,329; Claude Sonnet 4.5 standard tier = 1,560 image tokens + ~108 prompt ≈ 1,668. "2,000 h/year" assumes 8 h/day × 250 days. Prices are list prices as of 14 Dec 2026. All figures are **estimates for planning, not quotes**.

| Model / mode | Input tokens/keyframe | Output tokens/keyframe | USD/keyframe | USD/min at 1 FPS | USD/min at 0.2 FPS | 2,000 h/year at 1 FPS |
|---|---:|---:|---:|---:|---:|---:|
| Gemini Robotics ER 2 (2026 promo) | 616 | 200 | $0.00162 | **$0.097** | $0.019 | ~$11,635 |
| Gemini Robotics ER 2 (2027 list) | 616 | 200 | $0.00323 | $0.194 | $0.039 | ~$23,270 |
| Gemini 2.5 Pro (legacy ≤200K) | 616 | 200 | $0.00277 | $0.166 | $0.033 | ~$19,944 |
| Gemini 2.5 Flash (legacy) | 616 | 200 | $0.00068 | $0.041 | $0.008 | ~$4,931 |
| Gemini 2.5 Flash-Lite | 616 | 200 | $0.00014 | $0.008 | $0.002 | ~$1,019 |
| Gemini 3.8 Flash (2026 promo) | 616 | 200 | $0.00121 | $0.073 | $0.015 | ~$8,726 |
| Gemini 4 Live (image/text mix) | 516 + 100 text | 200 | $0.00149 | $0.090 | $0.018 | ~$10,738 |
| GPT-4o (tile-based) | 865 | 200 | $0.00416 | $0.250 | $0.050 | ~$29,952 |
| GPT-4.1 (tile-based) | 865 | 200 | $0.00333 | $0.200 | $0.040 | ~$23,976 |
| GPT-5 (2025 list, tile-based) | 730 | 200 | $0.00291 | $0.175 | $0.035 | ~$20,970 |
| GPT-5.2 (patch-based) | 1,329 | 200 | $0.00513 | $0.308 | $0.062 | ~$36,905 |
| GPT-6.2 Sol (patch-based) | 1,329 | 200 | $0.00466 | $0.279 | $0.056 | ~$33,538 |
| GPT-6.3 Astra (patch-based) | 1,329 | 200 | $0.01863 | $1.118 | $0.224 | ~$134,150 |
| Claude Sonnet 4.5 (standard tier) | 1,668 | 200 | $0.00800 | $0.480 | $0.096 | ~$57,629 |
| Claude Opus 5.5 (high-res tier, input only) | 2,791 | 0 | $0.01116 | $0.670 | $0.134 | Input alone ~$80,352 |
| Qwen3-VL-8B / 30B-A3B on LAN GPU | self-hosted | self-hosted | ~$0 marginal | ~$0.015 GPU rental* | ~$0.015 GPU rental* | ~$1,800 GPU rental* |

\* LAN GPU row assumes a rented RTX 4090 at ~USD 0.90/hour, always-on, serving all keyframes and multiple tasks; 2,000 h × USD 0.90 = USD 1,800/year. Ownership capex, electricity, and engineering time are excluded. Self-hosted cost is nearly independent of keyframe count once the server is provisioned.

**Interpretation:**

- At 1 FPS, **Qwen3-VL 8B/30B-A3B on a LAN GPU is 6–75× cheaper than cloud APIs** for 2,000 h/year, and has no per-frame privacy exposure. At 0.2 FPS event-driven capture, ER 2 costs ~USD 2.3k/year (2026) and GPT-6.2 Sol ~USD 6.7k/year—still more than a LAN GPU for equivalent volume, but reasonable for low-volume cloud reasoning.
- **Thinking tokens dominate cost** for reasoning models: if ER 2 uses 1,000 thinking tokens per keyframe instead of ~200 total output tokens, output cost rises 5×. Keep `thinking_level` low/medium for routine keyframes and use high only for user-initiated hard queries.
- **Claude and GPT-6.3 Astra are economically unsuitable for continuous keyframe grounding**, but fine for occasional reasoning/QA calls (per user query).
- **Hedging strategy:** run a cheap local model on every keyframe, and escalate only low-confidence or novel scenes to cloud. This turns a USD 0.10/min cloud bill into a small per-query cost.

---

### 2.10 Latency: streaming vs request-response

| Mode / example | Typical latency profile | Visual rate | Fit for XR |
|---|---|---|---|
| **Cloud request/response** (Gemini ER 2 standard, GPT, Claude) | Roughly 0.5–3 s for non-thinking image+short answer; several seconds with thinking. Gemini 2.5 Flash measured ~0.6 s TTFT non-reasoning vs ~4–5 s reasoning in Artificial Analysis (historical benchmark) | One keyframe per call | Good for async labels, user-initiated questions, map updates; **not** for interaction-critical feedback |
| **LAN vLLM** (Qwen3-VL-8B / 30B-A3B) | Community measurements: 0.4–1.0 s average per image request on A6000-class GPUs; RTX 4090 decode ~100–225 tok/s; prefill ~5k–10k tok/s → 0.3–1.5 s per keyframe typical | One keyframe per call; pipeline multiple cameras if GPU allows | Best for near-real-time overlays (0.5–1.5 s), batching, and zero marginal cost |
| **Gemini Robotics ER 2 Streaming (Live API)** | Stateful WSS; designed for low-latency turns; 1 FPS frames; blocking tool calls; heartbeat required for proactive perception | **≤1 JPEG FPS**; 768×768 recommended (Gemini Live docs) | Good for continuous monitoring/guided tasks; updates are asynchronous to 72–90 Hz rendering |
| **OpenAI Realtime 2.1** | WebRTC/WebSocket/SIP audio session; images injected as snapshots; image input USD 5/MTok | Not a continuous video stream | Good for hands-free voice+vision assistant; not continuous 3D perception |
| **NVIDIA CloudXR / frame streaming** | NVIDIA recommends 50+ Mbps sustained, 5/6 GHz single Wi-Fi hop, 60–120 ms typical acceptable network latency ([CloudXR docs](https://docs.nvidia.com/cloudxr-sdk/latest/requirement/network_setup.html)) | 60–120 FPS rendered XR frames | Different problem: streams pixels/poses for full remote rendering; overkill when only labels/anchors are needed |
| **Offline/batch** (Batch API -50%, batch processing) | Minutes to hours | N/A | Good for map post-processing, daily scene-graph rebuilds, evaluation |

Sources: [Artificial Analysis Gemini 2.5 Flash](https://artificialanalysis.ai/models/gemini-2-5-flash), [vLLM forum](https://discuss.vllm.ai/t/weird-benchmarking-results-regardin-qwenvl-30b-8b-4b-solved-moe-xd/1757), [Local LLM Advisor](https://localllmadvisor.com/can-run/qwen3-vl-8b-on-rtx-4090-24gb.html), [Gemini Live video docs](https://docs.cloud.google.com/gemini/platform/models/live-api/send-audio-video-streams), [OpenAI pricing](https://developers.openai.com/api/docs/pricing.md), [NVIDIA CloudXR](https://docs.nvidia.com/cloudxr-sdk/latest/requirement/network_setup.html).

**Design consequence:** no cloud round trip should sit on the critical path of hand/controller/gaze feedback or overlay rendering. Use optimistic local anchors/objects immediately; refine them when cloud/LAN labels arrive.

---

## 3. 3D Foundation Models, Neural Reconstruction and Open-Vocabulary 3D Scene Graphs

### 3.1 Geometry foundation models and neural reconstruction

All of these are best run on a LAN/cloud GPU, not on a standalone XR2 Gen 2 headset. The headset already has metric SLAM, depth (iToF/stereo), planes, anchors, and mesh from the platform; 3D foundation models add structural semantics, map completion, relocalisation features, and clean camera/geometry recovery from keyframes.

| Model | Input → Output | Scale / runtime characteristics | License / access notes | XR role |
|---|---|---|---|---|
| **DUSt3R** (CVPR 2024) | Uncalibrated image pair(s) → point maps + confidence; global alignment for multi-view | Pairwise transformer; global optimisation is slow (<1 FPS reported in comparative tables); needs overlap | Code CC BY-NC-SA 4.0; research-oriented ([GitHub](https://github.com/naver/dust3r)) | Legacy baseline; pointmap intuition; not recommended for live XR |
| **MASt3R** (ECCV 2024) | Image pair(s) → metric point maps + dense local matching features; sparse global alignment (`MASt3R-SfM`) | More scalable global alignment than DUSt3R; still offline-ish for many views; 512 px | CC BY-NC-SA 4.0; checkpoint dataset restrictions ([GitHub](https://github.com/naver/mast3r)) | Offline map registration and wide-baseline relocalisation |
| **MASt3R-SLAM** (CVPR 2025) | Monocular RGB video → real-time dense SLAM, camera poses, dense geometry | **15 FPS on RTX 4090** per paper; tested on Ubuntu; WSL branch available; non-trivial dependency stack | Check repo/checkpoint licences before commercial use ([GitHub](https://github.com/rmurai0610/MASt3R-SLAM), [project](https://edexheim.github.io/mast3r-slam/)) | LAN-side fallback SLAM / video-to-pointcloud generator feeding SpatialLM when headset point cloud is poor |
| **CUT3R** (CVPR 2025 Oral) | Streaming RGB frames → persistent-state point maps, camera poses, depth | Recurrent state supports streaming; current implementation processes inputs in parallel in encoder, so memory grows linearly with frames; 512 px DPT checkpoint | Check repo licence ([GitHub](https://github.com/CUT3R/CUT3R)) | Streaming reconstruction research; long sessions require chunking |
| **Spann3R** | Streaming RGB frames → point maps with spatial memory | Lightweight streaming alternative; fast on GPU | Check repo licence ([GitHub](https://github.com/HengyiWang/spann3r)) | Research alternative to CUT3R; less validated than VGGT/MASt3R-SLAM |
| **VGGT** (CVPR 2025 Best Paper) | 1 to hundreds of views → camera intrinsics/extrinsics, depth maps, point maps, 3D point tracks, feed-forward, **within seconds** | 1B parameters; fixed ~518 px max input side; heavy attention memory for long sequences (May 2026 memory fix allows ~2–3× more frames at same VRAM); VGGT-Omega released May 2026; single-view zero-shot reconstruction | Code commercial-friendly; **only VGGT-1B-Commercial checkpoint** permits commercial use (application form); original checkpoint non-commercial ([GitHub](https://github.com/facebookresearch/vggt), [VGGT-Omega](https://vggt-omega.github.io/)) | LAN map-from-keyframes, camera recovery, Gaussian-splat/COLMAP export |
| **MapAnything** (3DV 2026) | Images + optional intrinsics, poses, depth → factored metric 3D geometry: points, depth, ray directions, camera poses/intrinsics, confidence | Single feed-forward model, 518 px, 12+ tasks; supports up to ~2,000 views on 140 GB with memory-efficient mode; claims best speed/memory profile vs VGGT/DUSt3R/MASt3R/Pi3-X/MUSt3R; unified wrappers for those models | Code Apache-2.0; `facebook/map-anything` weights CC BY-NC 4.0; `facebook/map-anything-apache` Apache-2.0 ([GitHub](https://github.com/facebookresearch/map-anything), [paper](https://arxiv.org/abs/2509.13414)) | **Recommended LAN geometry refiner**: accepts headset calibration/poses/depth to produce metrically consistent maps; export COLMAP/GLB |
| **SpatialLM 1.0/1.1** (NeurIPS 2025) | Gravity-aligned 3D point cloud (z-up) → structured text: walls, doors, windows, oriented 3D object boxes with categories | 0.5B (Qwen2.5) / 1B (Llama-3.2); single workstation GPU inference; full fine-tune needs ~60 GB VRAM; 1.1 doubles point-cloud resolution, uses Sonata encoder, supports user-specified categories among 59 furniture classes | Weights CC BY-NC-4.0 (Sonata encoder); base Qwen2.5 Apache-2.0; Llama variant under Llama 3.2 licence ([GitHub](https://github.com/manycore-research/SpatialLM), [HF](https://huggingface.co/manycore-research/SpatialLM1.1-Qwen-0.5B)) | **Recommended LAN room structurer**: converts SLAM/monocular point cloud into floors, walls, doors, windows, and 3D OBBs |
| **SceneScript** (ECCV 2024, Meta/Project Aria) | Semi-dense point cloud → autoregressive sequence of structured language commands describing layout + gravity-aligned 3D boxes | Autoregressive structured language model; code Linux-only with CUDA + TorchSparse; inference notebooks; two checkpoints (ASE synthetic with class taxonomy; proprietary model without class labels) | CC BY-NC; original encoder used by SpatialLM 1.0 ([GitHub](https://github.com/facebookresearch/scenescript), [paper](https://arxiv.org/abs/2403.13064)) | Historical/architectural precursor; use SpatialLM 1.1 unless SceneScript licence/format is specifically needed |

**Key benchmarks and observations:**

- **SpatialLM 1.1** reports on Structured3D layout estimation: **94.3 F1@0.25 IoU / 93.5 F1@0.5 IoU** (finetuned Qwen-0.5B), vs SceneScript-finetuned 90.4/89.2 and RoomFormer 83.4/81.4. On ScanNet 3D object detection (18 classes): **65.6 F1@0.25 / 52.6 F1@0.5**, vs V-DETR 65.1/56.8 and SceneScript 49.1/36.8. Zero-shot on the noisy video-reconstructed SpatialLM-Testset is much harder: bed ~95–97 F1, sofa ~67–69 F1, nightstand ~63–67 F1, but chairs ~21–32, cabinets ~11–15, refrigerators 0–17, TVs ~16–18 ([SpatialLM results](https://github.com/manycore-research/SpatialLM)). **Implication:** trust SpatialLM for walls/doors/large furniture; treat small-object boxes as low-confidence proposals.
- **VGGT** is a major leap in feed-forward geometry, but fixed low resolution and quadratic attention over frames mean long room scans should be split into overlapping submaps (VGGT-SLAM / chunked VGGT) and aligned. The commercial checkpoint is a gating item for product use.
- **MapAnything** is the most practical LAN geometry layer because it accepts the headset's known intrinsics, poses, and depth as *optional inputs* and can refine a metric map rather than hallucinating scale. Its Apache-2.0 model is the commercial-friendly path.

**Architecture implication for XR:** treat 3D geometry foundation models as an **offline/near-line background job** (e.g., every 10–60 s or on room-scan completion) that consumes keyframes + SLAM poses + depth and outputs a refined room mesh, floor plan, and 3D OBBs. Do not run them per frame or use them as a replacement for the headset's low-latency tracking.

---

### 3.2 SpatialLM 1.0 vs 1.1 at a glance

| Feature | SpatialLM 1.0 (Mar 2025) | SpatialLM 1.1 (Jun 2025) |
|---|---|---|
| Point-cloud encoder | SceneScript encoder | Sonata encoder, doubled point-cloud resolution |
| LLM backbones | Qwen2.5-0.5B, Llama-3.2-1B | Same two backbones |
| Tasks | Structured reconstruction, layout estimation, 3D object detection | Same + detection conditioned on user-specified categories (subset of 59 furniture classes) |
| Input assumption | Axis-aligned point cloud, **z-axis up**, metric scale | Same |
| Upstream reconstruction | MASt3R-SLAM / SLAM3R from monocular RGB video; also RGB-D or LiDAR point clouds | Same |
| Licence | Model weights CC BY-NC-4.0; code Apache-2.0 components | Model weights CC BY-NC-4.0; code Apache-2.0 components |

Sources: [SpatialLM GitHub](https://github.com/manycore-research/SpatialLM), [technical report](https://arxiv.org/abs/2506.07491).

---

### 3.3 Open-vocabulary 3D scene graphs and segmentation

A 3D scene graph turns per-frame detections into persistent, queryable entities: `objects` (nodes) with 3D geometry, labels, embeddings, attributes, affordances, confidence, and timestamps; `relations` and `rooms/floors` (edges); and provenance linking each object to keyframes, views, and model versions. It is the right semantic layer for XR: it survives session restarts, supports language queries ("the red mug near the sink"), and can be reconciled asynchronously with cloud labels.

| Approach | Venue / year | Inputs | Open-vocabulary mechanism | Compute profile | Benchmark / evidence | Strengths & XR fit |
|---|---|---|---|---|---|---|
| **ConceptGraphs** | ICRA 2024 | Posed RGB-D frames | SAM/class-agnostic masks + CLIP embeddings + captions (LLaVA/GPT-4) + LLM relation inference; graph nodes/edges | Offline-ish mapping with VLM captioning, but CLIP query on CPU possible; particle filter relocalisation | Replica retrieval R@1: descriptive CLIP 0.59 / LLM 0.61; affordance 0.43 / 0.57; negation 0.26 / 0.80. Lab: descriptive 1.00/1.00; affordance 0.40/1.00; negation 0.00/1.00 ([project](https://concept-graphs.github.io/)) | Strong open-vocab object graph & re-localisation demo; CLIP fails on negation/affordance, LLM better but needs LLM at query time |
| **HOV-SG** | RSS 2024 | RGB-D sequences | Hierarchical floor → room → object graph with fused CLIP features; multi-story; Voronoi graph for navigation | Mapping with open-vocab segmentation + CLIP; 75% smaller representation than dense open-vocab maps; query via CLIP/LLM | HM3DSem 10 scenes: HOV-SG AUC top-100/500 **84.88**, Acc@100 56.46, vs ConceptGraphs **84.07**, 55.17; HOV-SG object-room-floor queries +11.69% over ConceptGraphs ([paper](https://www.roboticsproceedings.org/rss20/p077.pdf), [GitHub](https://github.com/hovsg/HOV-SG)) | Best fit for multi-room XR and language-grounded navigation; hierarchical queries ("kitchen → counter → cup") |
| **Clio** | RA-L 2024 | RGB-D + poses | Task-driven clustering of 3D primitives into objects/regions via Agglomerative Information Bottleneck; open-set semantics from lightweight CLIP; no LLM required at query time | **Real-time onboard** in demos (Boston Dynamics Spot with laptop); designed for embedded compute | Real environments: apartment, office, cubicle, large building; real-time onboard mapping ([GitHub](https://github.com/MIT-SPARK/Clio), [paper](https://arxiv.org/abs/2404.13696)) | Strong architectural blueprint for "local graph + fast queries"; less accurate captions than LLM-captioned graphs |
| **OpenMask3D** | NeurIPS 2023 | RGB-D / posed views / point cloud | Class-agnostic 3D instance mask proposals + multi-view CLIP features; free-form queries for geometry, affordances, materials, states | Offline or LAN GPU; no 3D training required | ScanNet200 val: AP 15.4, AP50 19.9, AP25 23.1 (as indexed from paper); outperforms prior open-vocab methods on long-tail ([project](https://openmask3d.github.io/), [paper](https://arxiv.org/abs/2306.13631)) | Excellent for "what can I sit on / what is leather / a full bin" style queries; not real-time |
| **Mask3D** | ICLR 2024 | Point cloud / mesh | Supervised closed-vocab mask transformer; class-agnostic proposals often reused for open-vocab pipelines | GPU 3D backbone; fast per scene | ScanNet200 val mAP ~26.9 (supervised) as indexed by SOTA2; strong proposal generator | Use as class-agnostic proposal engine, then label with CLIP/Qwen, rather than as open-vocab solution ([GitHub](https://github.com/JonasSchult/Mask3D), [leaderboard](https://sota2.com/research/sota/open-vocabulary-3d-instance-segmentation-on-scannet200-val)) |
| **Open3DIS** | CVPR 2024 | RGB-D / 2D masks + 3D proposals | 2D mask guidance to merge/refine open-vocab 3D instances | Offline/LAN GPU | Outperforms prior open-vocab methods by ~1.5× AP on ScanNet200 ([paper](https://openaccess.thecvf.com/content/CVPR2024/papers/Nguyen_Open3DIS_Open-Vocabulary_3D_Instance_Segmentation_with_2D_Mask_Guidance_CVPR_2024_paper.pdf)) | Useful 2D-to-3D instance fusion recipe |
| **Grounded-SAM-2 + 3D lifting** | 2024 (pipeline) | Keyframes + depth/pose + text prompts | Grounding DINO/Florence-2/DINO-X boxes → SAM 2 masks/tracks → back-project + fuse | Very fast on LAN GPU; can run per keyframe | No scene-graph benchmark; outputs boxes/masks/tracks directly ([GitHub](https://github.com/IDEA-Research/Grounded-SAM-2)) | Best cost/latency for local object creation and tracking; weakest at cross-view association and relational reasoning—pair with scene-graph fusion |
| **SpatialVLM / SpatialRGPT** | 2024 | RGB(D) images / 3D scene graphs from 2D+depth | SpatialVLM trains VLM on ~2B spatial VQA from 10M images; SpatialRGPT uses region-aware 3D scene graphs and metric depth for grounded spatial QA; introduces SpatialRGPT-Bench (657 qualitative + 749 quantitative VQA, 88 classes across indoor/outdoor/simulated) | Training recipes/benchmarks; not runtime systems | SpatialVLM improves qualitative & quantitative spatial VQA and CoT spatial reasoning; SpatialRGPT strong region-aware metric reasoning ([SpatialVLM](https://arxiv.org/abs/2401.12168), [SpatialRGPT](https://arxiv.org/abs/2406.01584)) | Use their data-generation recipes and benchmarks to fine-tune/evaluate a local spatial QA model or cloud prompt strategy |

**Synthesis:**

- **ConceptGraphs** is the best-documented object-graph blueprint, but relies on an LLM/VLM at query time for non-descriptive queries; **Clio** is the best blueprint for real-time onboard graph construction/clustering; **HOV-SG** is the best blueprint for hierarchical multi-room/multi-floor graphs; **OpenMask3D/Open3DIS/Mask3D** are strong 3D instance proposal/embedding layers; **Grounded-SAM-2 + 3D lifting** is the practical low-latency front-end that feeds all of them.
- For XR on a PC-LAN server, the pragmatic combination is: Grounded-SAM-2/SAM 2 + CLIP/DINOv2 + headset depth/SLAM → lightweight object graph (ConceptGraphs/HOV-SG-inspired) → periodic SpatialLM point-cloud structuring + optional cloud VLM enrichment. Use **Ada/CLIP text embeddings** for fast retrieval and an LLM (LAN or cloud) only for complex relational/affordance queries.

---

## 4. Hybrid Local + PC-LAN + Cloud Architectures

### 4.1 Reference architecture

```
┌──────────────────────────────────────────────────────────────────────────────┐
│ HEADSET / THIN CLIENT (PICO 4 Ultra, Quest 3, Android XR, visionOS, etc.)    │
│  • Tracking + SLAM + platform anchors / mesh / plane detection               │
│  • Keyframe capture (pose-gated), JPEG encode, face/people redaction         │
│  • Local Object/Spatial Anchors; immediate rendering & UI                     │
│  • Optional tiny VLM/detector (2B–4B quantized, ROI-only)                    │
│  • Observation Envelope builder + store-and-forward queue                    │
└───────────────┬──────────────────────────────────────────────────────────────┘
                │ Wi-Fi 7 / 6E LAN: gRPC / FastAPI / WebRTC data channel
                ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│ PC-LAN GPU SERVER (RTX 4090/5090, 24–32 GB VRAM; or workstation 48–96 GB)   │
│  • vLLM: Qwen3-VL-8B (primary) / Qwen3-VL-30B-A3B 4-bit (heavy)             │
│  • Grounded-SAM-2 / SAM 2 + CLIP/DINOv2 (masks, tracks, embeddings)          │
│  • MolmoPoint-8B (optional pointing/gaze disambiguation)                     │
│  • Background 3D jobs: SpatialLM 1.1 (0.5B) on point clouds; MapAnything /  │
│    VGGT / MASt3R-SLAM for map refinement and relocalisation                 │
│  • Scene Graph Service (versioned nodes/edges, anchor UUIDs, provenance)     │
│  • Reconciliation worker (2D→3D lifting, association, confidence fusion)      │
│  • Cloud broker: prompt templates, API keys, retries, caching, cost caps     │
└───────────────┬──────────────────────────────────────────────────────────────┘
                │ Server-side HTTPS/WSS only (keys never on headset)
                ▼
┌──────────────────────────────────────────────────────────────────────────────┐
│ CLOUD TIER (async / long-tail / hard reasoning)                              │
│  • Gemini Robotics ER 2: pointing, 2D boxes, trajectories, affordance QA     │
│  • Gemini 3.8 Flash / Gemini 4, GPT-6.x, Claude: planning, explanation,      │
│    verification, long-tail scene reasoning                                   │
│  • Optional cloud object storage / 3D map backup / multi-user graph sync     │
└──────────────────────────────────────────────────────────────────────────────┘
```

**Crucial separation:** the LAN server is the **real-time perception broker**; the cloud tier is a **specialist consultant**. The headset never talks directly to a cloud model for the perception loop, which keeps API keys off-device, avoids per-device vendor SDK sprawl, enables caching/hedging, and makes the architecture portable across headsets.

---

### 4.2 Pose-gated keyframe capture and compression

**Why not stream all video?** Raw 1080p30 H.264 at 4–8 Mbps is 30–60 MB/min (14–29 GB over an 8-hour session), and cloud VLMs cannot consume 30 FPS continuously (Gemini Live is 1 FPS max). Most XR scenes change slowly; capture keyframes only when they add information.

**Recommended gating triggers (starting heuristics, calibrate per room/camera):**

1. **Spatial motion gate:** camera translation > 0.20–0.30 m or rotation > 10–15° since the last keyframe (hysteresis to avoid jitter).
2. **Covisibility/overlap gate:** estimated visible-room overlap with the last keyframe < 60–70%, or new SLAM map region entered.
3. **Information-gain gate:** new local objects/tracks, low-confidence track, or high entropy/uncertainty region; for SLAM offloading, information-entropy keyframe selection is an established approach ([edge-assisted SLAM keyframe selection](https://ion.org/publications/abstract.cfm?articleID=20451)).
4. **User-intent gate:** gaze/controller dwell on an object or region > 0.5–1.0 s; voice/UI query; "what is this?" trigger. This is where MolmoPoint/Molmo 2 pointing helps select the ROI.
5. **Quality gate:** reject frames with Laplacian variance below threshold (calibrate; e.g., start at ~100–150 on 720p grayscale), motion blur > threshold, or extreme exposure; keep the last good frame.
6. **Cloud-requested re-observation:** e.g., ER 2 returned a low-confidence label or a 3D box needing another viewpoint; schedule a "look again" capture when the user faces the region.
7. **Hard rate cap:** background ≤0.2–0.5 keyframes/s; interaction-triggered bursts up to 1 FPS per camera; never exceed 1 FPS to Live API-style streams.

**Minimal capture pseudo-code (server-agnostic):**

```text
on_tracking_frame(t):
  if tracking_state != TRACKING: return
  pose = T_world_head(t)                      # captured at exposure timestamp
  delta = relative_pose(last_keyframe_pose, pose)
  trigger =
      delta.translation_m > 0.25 or
      delta.rotation_deg > 12 or
      covisibility(current_view, last_keyframe_view) < 0.65 or
      local_new_object_since(last_keyframe) or
      gaze_dwell_s > 0.75 or
      user_query_pending or
      cloud_reobserve_request(region) or
      (quality(frame) > blur_threshold and since_last_kf_s > max_idle_s)
  if trigger and rate_limiter.allow():
      kf = build_observation_envelope(frame, pose, intrinsics, extrinsics,
                                      anchor_uuid, map_version, capture_ts)
      upload_queue.push(kf)                  # drop-oldest if offline, keep anchor refs
      last_keyframe_pose = pose
```

**Compression and pre-processing:**

- Resize to what the target model actually needs: Gemini Live recommends 768×768 at 1 FPS; Gemini standard image tiling is 768×768; Claude standard tier effectively caps at 1,568 visual tokens; Qwen3-VL image processor can be set to 256–1,280 visual tokens per image. Store a higher-resolution local copy (e.g., 1280×720) and send a derived image.
- JPEG quality 80–90 at 720p ≈ 100–200 KB; 1080p ≈ 200–400 KB. WebP/AVIF may reduce bytes but check model/provider support; Gemini and OpenAI accept JPEG/PNG, Claude accepts JPEG/PNG/WebP.
- Crop the ROI when the queried object is small in the frame; send dimensions/crop offsets alongside so the server can map coordinates back. Small objects lose precision under provider downscaling (Claude docs explicitly recommend cropping).
- Avoid double JPEG compression (capture → store as high-quality JPEG/PNG → transcode once for upload).
- Strip EXIF/GPS; do not upload audio unless the interaction requires it; blur faces/people or exclude private regions on-device if policy requires.

---

### 4.3 Observation envelope and result schema

Use a single versioned schema across all headsets and models. Below is a compact example; all fields are required unless marked optional.

```json
{
  "schema": "xr.observation.v1",
  "session_id": "s_2026-12-14_7f3a",
  "device": {"model": "PICO 4 Ultra", "os": "5.15+", "app_build": "1.4.0"},
  "frame_id": 1042,
  "keyframe_seq": 37,
  "capture_time_ns": 1797261123456789000,
  "time_base": "device_monotonic_ns",
  "world": {
    "frame_id": "room_7_anchor_graph",
    "convention": "right_handed_y_up_meters",
    "gravity": [0, -1, 0],
    "anchor_uuid": "pico-anchor-8c2f...",
    "map_version": "room-7/map-12"
  },
  "camera": {
    "camera_id": "rgb_left",
    "convention": "opencv_x_right_y_down_z_forward",
    "width": 1280,
    "height": 720,
    "intrinsics": {"fx": 642.1, "fy": 641.8, "cx": 641.3, "cy": 361.7,
                   "distortion_model": "none", "distortion": []},
    "T_head_camera": {"translation_m": [0.032, 0.0, -0.018],
                      "rotation_xyzw": [0.0, 0.0, 0.0, 1.0]},
    "T_world_head": {"translation_m": [1.21, 0.42, -0.83],
                     "rotation_xyzw": [0.0, 0.0, 0.0, 1.0]}
  },
  "tracking": {"state": "tracking", "confidence": 0.97},
  "image": {"uri": "lan://frames/kf_37.jpg", "mime": "image/jpeg",
            "bytes": 148213, "jpeg_quality": 85, "blur_score": 112.4,
            "sha256": "..."},
  "depth": {"available": true, "encoding": "tof_mm_uint16",
            "scale_m_per_unit": 0.001, "uri": "lan://frames/kf_37_depth.png"},
  "geometry_hints": {
    "local_objects": [
      {"local_id": "local-12", "label": "cup", "anchor_uuid": "pico-anchor-8c2f...",
       "obb": {"center_m": [0.52, 0.81, 1.34], "size_m": [0.08, 0.09, 0.08],
               "quaternion_xyzw": [0.0, 0.0, 0.0, 1.0]},
       "confidence": 0.72, "status": "unconfirmed"}
    ]
  },
  "request": {"task": "detect_and_ground", "labels": ["cup", "bottle", "bowl"],
              "return_3d": true, "max_objects": 20,
              "tier": "lan", "thinking_level": "medium",
              "cost_budget_usd": 0.01}
}
```

Canonical result (`xr.grounding.v1`) returned by any adapter:

```json
{
  "schema": "xr.grounding.v1",
  "frame_id": 1042,
  "provider": "gemini-robotics-er-2-preview",
  "coordinate_convention": "normalized_0_1000_yx",
  "latency_ms": 1340,
  "detections": [
    {"label": "cup", "point": [430, 612], "box2d": [560, 380, 660, 480],
     "box2d_order": "xyxy", "confidence": 0.86, "mask_uri": null,
     "box3d_camera": {"center_m": [0.12, 0.05, 0.85],
                      "size_m": [0.08, 0.09, 0.08],
                      "euler_rpy_deg": [0, 0, 12], "experimental": true}}
  ],
  "usage": {"input_tokens": 616, "output_tokens": 210}
}
```

**Serialization rules:**

- **Units:** metres, radians internally; degrees only at provider boundaries; quaternions `xyzw` internally (convert to `wxyz` for Unity/Unreal/providers as needed).
- **Coordinate conventions:** store an explicit `convention` string and convert with one tested library. OpenCV camera: +X right, +Y down, +Z forward. OpenXR world: right-handed, +Y up, gravity-aligned; forward is typically −Z. Unity: left-handed, +Y up; Unreal: left-handed, +Z up, centimetres. PICO `PxrCameraExtrinsics` gives camera pose relative to device; verify handedness and convert once.
- **Time:** capture timestamp at exposure; use monotonic device clock for capture and a paired Unix timestamp/offset for cross-device logs; never substitute server receive time for capture time.
- **Pose validity:** include tracking state and pose confidence; drop keyframes whose tracking state is not `TRACKING`.
- **Provenance:** every object node records `created_by`, `confirmed_by[]`, `keyframe_ids[]`, `model_version`, `last_seen`, and `geometry_authority`.

---

### 4.4 Asynchronous reconciliation of cloud/LAN labels with local SLAM, mesh and anchors

The central rule: **geometry is local; semantics are probabilistic and versioned.** PICO/OpenXR/ARCore anchors and SLAM define where things are; VLM labels and boxes refine *what* they are.

**Pipeline (server-side worker):**

1. **Ingest:** keyframe envelope + optional depth + local object hints; verify schema and timestamp/pose validity.
2. **Ground:** call LAN Qwen3-VL/Grounded-SAM-2 (fast path) and/or cloud ER 2 (escalation path). Normalize outputs to `Detection2D`/`Detection3D`.
3. **Lift 2D → 3D:**
   - If depth/SLAM mesh available: for each 2D box/point/mask, sample pixels/rays, intersect with local depth or ray-cast the local mesh/TSDF; back-project to world using `T_world_camera = T_world_head × T_head_camera`.
   - If the provider returns a camera-frame 3D box: transform its centre/orientation to world and sanity-check dimensions against local point support; do not accept boxes that float or intersect free space.
   - If only monocular and no depth: triangulate the same label/point across ≥2 keyframes (ray intersection + RANSAC) before confirming.
4. **Associate:** match new detections against existing graph nodes using a weighted cost: 3D IoU or centre distance in anchor world, reprojection IoU in the current keyframe, CLIP/DINO embedding cosine similarity, label synonym set, and room/anchor region. Use Hungarian assignment with a rejection threshold (e.g., cost above threshold → new pending node).
5. **Refine geometry:** snap cloud/LAN centre to local point cluster or mesh surface; if enough local points/planes exist, fit an oriented bounding box from local geometry and keep the VLM box only as a size prior. Preserve anchor UUID and local `object_id`.
6. **Fuse semantics:** weighted voting across observations; require agreement from ≥2 keyframes or an explicit user confirmation before promoting a `pending` label to `confirmed`; attach synonym/canonical label (`mug`/`cup`), attributes (`color`, `material`, `state`), affordances (`graspable`, `sittable`, `openable`), and source confidence. Never let a single cloud call overwrite a well-supported local label.
7. **Emit versioned graph ops:** `upsert_object`, `merge_objects`, `update_pose`, `mark_dynamic`, `tombstone`; each node carries `version`, `last_observed`, `confidence`, `authority` fields. Use per-field last-writer-wins with server sequence numbers, or a CRDT map if multi-user editing is required.
8. **Dynamic handling:** decay or tombstone objects not seen for a TTL (longer for walls/furniture, shorter for cups/people); re-verify moved objects with a new keyframe before moving their anchor. Clio and HOV-SG demonstrate how graph/region structure can be incrementally updated.

**Why not use provider 3D boxes directly?** Gemini labels its 3D boxes experimental and tells users to prefer 2D for accuracy; Qwen3-VL 3D boxes come from a single image and can be biased by object priors. Both are valuable priors, but metric anchors must come from depth/SLAM/multi-view triangulation.

**Anchor seeding from platform APIs:** On PICO 4 Ultra, `QuerySceneAnchorAsync` returns semantic scene anchors with `Box3D` or `Box2D` data (`GetSceneBox3DData`, `GetSceneSemanticLabel`, `LocateAnchor`). Use these as high-confidence priors for tables, sofas, chairs, walls, doors, windows, etc., and attach VLM-generated objects to those anchors instead of creating a parallel coordinate frame ([PICO scene capture docs](https://developer.picoxr.com/zh/document/unity/scene-capture/)).

---

### 4.5 Multi-session relocalization and persistence

When an XR session restarts, the headset's tracking origin resets; the scene graph must be re-anchored to the physical room. Use a **relocalization ladder** with early exit:

| Level | Mechanism | Expected use / latency | Sources |
|---|---|---|---|
| **0. Platform anchor / UUID** | Persist spatial anchor UUIDs (PICO spatial anchors, Meta anchors, ARCore anchors) and cloud/shared anchors; restore world frame directly | Fast (<100 ms) when anchor is still tracked; requires platform support and persisted map | [PICO SensePack](https://github.com/Pico-Developer/PICO-Unity-Integration-SDK/releases), [Android XR ARCore](https://developer.android.com/develop/xr/jetpack-xr-sdk) |
| **1. Visual place recognition + geometric verification** | Global image descriptor (DINOv2/NetVLAD) retrieves top-k stored keyframes; local matching (SuperPoint+LightGlue, ORB, or MASt3R matches) + PnP/RANSAC solves query pose in map frame | 0.1–2 s on LAN GPU; robust to lighting/viewpoint if enough overlap | [MASt3R visual localisation](https://github.com/naver/mast3r), [VGGT](https://github.com/facebookresearch/vggt) |
| **2. Semantic graph relocalisation** | Match detected objects/labels/CLIP embeddings against stored scene-graph nodes; particle filter with cosine similarity weights as in ConceptGraphs | 0.1–1 s; works when geometry is ambiguous but semantic layout is distinctive | [ConceptGraphs relocalisation](https://concept-graphs.github.io/) |
| **3. Geometric alignment** | Align current depth/point cloud/mesh to stored room mesh/TSDF via FPFH/ICP or plane/floor/room-layout matching; use SpatialLM layout (walls/floor) to disambiguate | Seconds; fallback when no visual or semantic match | [Clio](https://github.com/MIT-SPARK/Clio), [MapAnything](https://github.com/facebookresearch/map-anything), [SpatialLM](https://github.com/manycore-research/SpatialLM) |
| **4. New room** | If confidence below threshold, start new `room_id`, mark graph as provisional, and merge later if revisited | Immediate; avoids corrupting existing graph | — |

**Persistence model:** store per room: `room_id`, `world_frame` definition (anchor UUID + floor/gravity), keyframe images (or hashes), poses, intrinsics, descriptors, depth/mesh artefacts, scene graph with versions, and model/prompt provenance. For shared multi-user sessions, a LAN/cloud graph service should sequence ops and expose `map_version` so late keyframes from an older map do not overwrite newer geometry.

---

### 4.6 Transport protocols, latency, and bandwidth

**Protocol selection matrix:**

| Transport | Best for | Pros | Cons / cautions |
|---|---|---|---|
| **gRPC / HTTP2 + Protobuf** | Headset ↔ LAN broker unary calls (`Observe`, `QueryScene`, `UpsertObject`), streaming labels/events | Strong schemas, compact binary, streaming, deadlines, mature server ecosystem (C++, Python, C# via grpc-dotnet, Java/Kotlin) | Some headset/Unity WebGL environments need HTTP/2 support; harder to debug than JSON; firewall/proxy traversal needs care |
| **FastAPI / HTTPS JSON** | Prototyping, simple keyframe upload, web dashboards, cloud broker | Fast to build, easy debugging, OpenAPI, multipart image upload | JSON/text overhead; HTTP/1.1 or HTTP/2; separately implement streaming; validate schema manually |
| **WebRTC data channel / media** | Low-latency bidirectional LAN signalling, optional camera preview, teleoperation, multi-user | NAT traversal, congestion control, sub-100 ms media/data path, browser-native | More complex SFU/TURN/ICE infrastructure; overkill for 0.2–1 FPS keyframes; not needed for pure request/response labels |
| **WebSocket / WSS** | Server-push events, Gemini Live / Robotics ER 2 Streaming, live label streams | Simple persistent full-duplex; widely supported | Not for large binary media per message unless chunking; reconnection/state-resume logic needed; head-of-line blocking at HTTP layer |
| **ROS 2 / DDS** | Robot-side sensor graphs, multi-robot/XR fleet, Isaac ROS pipelines | Standard robotics middleware; QoS policies; composable nodes; hardware calibration | Heavy for a headset-only app; DDS discovery/network configuration; bridge to gRPC/WebRTC for cloud |
| **NVIDIA CloudXR** | Full remote rendering (PC-rendered XR frames) | Mature pose/render streaming, Wi-Fi guidance, 60–120 fps | Requires 50+ Mbps sustained, 5/6 GHz single hop, 60–120 ms network latency budget; streams frames, not semantics; orthogonal to keyframe perception |

Sources: [gRPC robotics overview](https://grpc.io/blog/robotics), [NVIDIA CloudXR network setup](https://docs.nvidia.com/cloudxr-sdk/latest/requirement/network_setup.html), [CloudXR system requirements](https://docs.nvidia.com/cloudxr-sdk/usr_guide/system_requirements.html), [Gemini Live/streaming docs](https://ai.google.dev/gemini-api/docs/robotics-streaming).

**Recommended stack:** gRPC (or FastAPI JSON if velocity matters) from headset → LAN broker; WebSocket from LAN broker → cloud streaming APIs; WebRTC only if live media/teleoperation or browser clients are required; ROS 2 bridge optional for robot integration.

**Bandwidth math (per session):**

| Modality | Assumption | Per minute | Per 8 hours |
|---|---|---:|---:|
| Raw 1080p30 H.264 | 4 Mbps / 8 Mbps | 30 / 60 MB | 14.4 / 28.8 GB |
| Keyframes 1 FPS | 720p JPEG q85 ≈ 150 KB | ~9 MB | ~4.3 GB |
| Keyframes 0.5 FPS | 150 KB | ~4.5 MB | ~2.2 GB |
| Keyframes 0.2 FPS | 150 KB | ~1.8 MB | ~0.86 GB |
| Depth map (optional) | 320×240 uint16 ≈ 150 KB at 0.2 FPS | ~1.8 MB | ~0.86 GB |

Keyframe gating reduces upload volume by **~3–17× vs raw 1080p30** and more vs higher-bitrate video, while preserving the frames that matter. On Wi-Fi 7 with strong signal, a 150 KB keyframe transmits in a few milliseconds at the physical layer; the dominant cost is model prefill/inference, not LAN transfer. Over a 20–50 Mbps WAN uplink, the same frame adds ~24–60 ms—still small relative to seconds of cloud inference.

**Latency budget (planning estimates, not guarantees):**

| Stage | Local path | LAN path | Cloud path |
|---|---:|---:|---:|
| Pose/tracking + rendering | 11–14 ms/frame (72–90 Hz budget) | same | same |
| Camera capture → CPU/GPU texture | 20–40 ms (Quest 3 PCA documented; vendor-specific) | same | same |
| JPEG encode (720p) | 5–20 ms | 5–20 ms | 5–20 ms |
| Network RTT | 0 | ~2–15 ms Wi-Fi 7/LAN | ~20–150 ms WAN |
| VLM prefill + decode | 0.2–1.5 s (2B–8B on-device, if it fits/thermally sustains) | 0.3–1.5 s (Qwen3-VL-8B/30B-A3B) | 0.5–5+ s (non-thinking vs thinking) |
| Reconciliation/scene-graph update | 10–50 ms | 10–50 ms | 10–50 ms after response |

**UX rule:** local overlays that depend only on anchors/planes/SLAM appear immediately (<50 ms); semantic labels can appear asynchronously 0.5–5 s later and visibly animate in. Never block frame submission on a network call.

---

### 4.7 Privacy, security and provider constraints

- **Data minimisation:** upload keyframes only; crop ROIs; strip EXIF; avoid audio unless needed; blur faces/people on-device where practical. Gemini Robotics docs explicitly ask developers to notify/obtain consent for identifiable persons and minimise personal data.
- **Keys and auth:** keep cloud API keys on the LAN/cloud broker, never in the headset APK; use device attestation + short-lived tokens/mTLS between headset and LAN broker; rate-limit and log metadata.
- **Provider data use:** Google's paid Gemini API tier says content is not used to improve products; free tier may be used to improve products. Anthropic states uploaded images are not used to train models; OpenAI API and Azure/Foundry have enterprise data-processing terms; check each provider's current terms and retention policy for the chosen deployment ([Gemini pricing/free tier note](https://ai.google.dev/gemini-api/docs/pricing), [Claude vision FAQ](https://platform.claude.com/docs/en/build-with-claude/vision), [Foundry models overview](https://learn.microsoft.com/en-us/azure/foundry/concepts/foundry-models-overview)).
- **Residency:** use regional/data-zone endpoints if required (Vertex/Gemini non-global regions; Azure Foundry Data Zone/Regional deployments). Note that non-global pricing can be slightly higher.
- **On-device vs LAN privacy:** a purely LAN setup keeps raw frames on the local network; the cloud tier can receive only downscaled ROI crops or derived text when possible (e.g., "here are 5 detected objects and their spatial relations; which is the best tool?" without sending the full room).
- **Safety:** do not use Generative AI outputs for safety-critical decisions (Gemini Robotics model card explicitly forbids safety-critical use). In XR, label all semantic overlays as suggestions; require user confirmation for actions.

---

### 4.8 Failure modes and mitigations

| Failure mode | Symptom | Mitigation |
|---|---|---|
| Coordinate convention mismatch | Boxes mirrored, transposed, or offset by image size | Adapter-level schema with explicit convention; unit tests per provider; golden-image regression suite |
| Provider resizes image | Coordinates drift on high-res or non-standard aspect ratios | Pre-resize to provider-native limits or rescale via provider resize helper; send image dimensions; crop tiny targets |
| Gemini 2.5/ER endpoint deprecation | Hard-coded model breaks or silently routes to another model | Model registry with config, capability tests, canary prompts, dual-provider fallback |
| Cloud network drop / Wi-Fi roam | Missing labels, timeouts, queue growth | Store-and-forward keyframe queue, idempotency keys, exponential backoff, local Qwen fallback, bounded queue dropping stale frames |
| 1 FPS / barge-in on Live API | In-flight reasoning cancelled, model appears unresponsive | Heartbeat waits for `turn_complete`; do not fire prompts while generating; reserve high thinking for user queries |
| Cloud 3D box drift / hallucination | Floating boxes, wrong sizes, wrong depth | Never anchor raw cloud 3D boxes; lift with depth/mesh, require multi-view confirmation, snap to local geometry |
| Two cameras, mirrored/stereo confusion | Left/right label mismatches or wrong pose | Label `camera_id`; calibrate each camera separately; verify PICO intrinsics/extrinsics per device; test both eyes |
| SLAM drift / tracking loss | Anchors wander; room graph misaligns | Drop keyframes when tracking != TRACKING; anchor graph per room; periodic relocalisation; version map IDs |
| Dynamic scene changes | Stale objects remain, "ghost" labels | Short TTL + re-observation triggers; mark dynamic objects; tombstone on repeated absence; separate structural vs movable classes |
| Scene graph duplicates | Same cup becomes 3 nodes | Association cost (3D IoU + embedding + label synonyms), Hungarian matching, merge op with provenance |
| Cost blow-up | Thinking/verbose JSON on every keyframe | Token budgets, `thinking_level` low/medium, max output tokens, caption/embedding cache, local-first routing, per-session cost caps |
| Thermal throttling on headset | Frame drops, camera API starvation, latency spikes | Keep heavy inference off-device; limit on-device camera streams to keyframes/ROI; profile 60-min sessions; use PICO camera API release cycle correctly |

---

## 5. Architecture Decision Matrix and Portability

### 5.1 Tier comparison (1–5, 5 = best; design heuristic, not measured)

| Criterion | Local CPU/GPU (engine inference) | Local NPU / DSP (hexagon/NNAPI/QNN) | PC-LAN GPU | Cloud API | Hybrid LAN+cloud |
|---|---:|---:|---:|---:|---:|
| Interaction latency | 4 | 5 | 4 | 2 | 4 |
| Works fully offline | 5 | 5 | 4 | 1 | 3 |
| Raw-data privacy | 5 | 5 | 5 | 2 | 4 |
| Marginal cost at scale | 5 | 5 | 4–5 | 2 | 4 |
| Frontier reasoning / long-tail semantics | 1–2 | 2 | 3–4 | 5 | 5 |
| Native 2D/3D grounding + 3D foundation models | 1 | 1–2 | 4–5 | 4–5 (2D; 3D experimental) | 5 |
| Operational simplicity | 3 | 2 | 3 | 5 | 2 |
| Portability across headsets | 4 (Unity/Unreal) | 2 (vendor NPU toolchains) | 5 | 5 | 5 |

**Reading the scores:** Local NPU/GPU is attractive for gaze/point/gating and small ROI classifiers, but cannot host 3D foundation models, SAM 2 at scale, or 8B+ VLMs alongside XR rendering within 12 GB shared memory/thermal limits. Cloud-only is simplest to start and highest capability, but fails privacy/offline/latency/cost requirements for continuous spatial recognition. **PC-LAN GPU + async cloud escalation** dominates for a tethered/homelab/prosumer or enterprise site with a local workstation.

### 5.2 Recommended workload placement

| Workload | Where | Why |
|---|---|---|
| Head/controller/hand tracking, pose, anchors, planes, mesh | Headset platform | Must be low-latency and available offline |
| Camera capture, keyframe pose-gating, JPEG encode, redaction | Headset | Reduces bandwidth and privacy exposure; needs sensor timestamps |
| Immediate spatial UI / anchor-bound overlays | Headset | No network on critical path |
| Gaze/gesture pointing disambiguation (MolmoPoint-4B/8B or lightweight detector) | Headset if feasible, otherwise LAN | Small model, ROI-only, helpful trigger; keep fallback |
| Open-vocab 2D masks/tracking (Grounded-SAM-2/SAM 2) | LAN GPU | High throughput, cheap, no per-call cost |
| Primary 2D/3D grounding VLM (Qwen3-VL-8B/30B-A3B) | LAN GPU | Low marginal cost, privacy, 0.3–1.5 s latency |
| 3D geometry refinement (MapAnything/VGGT/MASt3R-SLAM) | LAN GPU background job | GPU-heavy, not latency-critical |
| Room layout + 3D OBB structuring (SpatialLM 1.1) | LAN GPU background job | Small model, needs gravity-aligned metric point cloud |
| Open-vocab scene graph (object nodes, CLIP embeddings, relations) | LAN server DB | Persistent, versioned, queryable by headset and cloud |
| Cloud pointing/trajectory/affordance/hard reasoning (Gemini ER 2) | Cloud via broker | Frontier spatial reasoning, low implementation cost, preview risk |
| Planner/explainer/verifier (Gemini 4, GPT-6.x, Claude) | Cloud via broker | Best long-tail world knowledge and explanation; cost-controlled per user query |
| Full remote rendering (optional) | PC/Cloud via CloudXR/WebRTC | Only if headset cannot render the desired scene locally; orthogonal to perception |

### 5.3 Standalone headset portability matrix

| Platform / device | Raw world camera access | Intrinsics / extrinsics | Depth / mesh / anchors / semantics | On-device inference | Notes for this architecture |
|---|---|---|---|---|---|
| **PICO 4 Ultra** (PICO OS 5.15+) | **Yes:** `PXR_CameraImage` (`XR_PICO_camera_image` OpenXR extension), left/right RGB cameras, permission `android.permission.CAMERA`; PICO 4 Ultra requires OS 5.15+ | **Yes:** `GetCameraIntrinsics` (`focalLength`, `principalPoint`, `fov`) and `GetCameraExtrinsics` (pose relative to device); timestamps via `AcquireCameraImage` | **Yes:** SensePack spatial anchor, shared/cloud anchors, spatial mesh, scene capture with semantic Box2D/Box3D labels (floor, wall, door, window, opening, table, sofa, chair, curtain, cabinet, bed, plant, screen, refrigerator, washing machine, AC, lamp, wall art); plane detection added in SDK 3.4.0 | CPU/GPU/NPU via Unity/Unreal/Native; PICO SpatialML/SecureMR operators; 12 GB shared RAM—limit to small ROI models | **Best-fit device** for this report: open camera + calibration + anchors. Still: no heavy 3D FMs on-device; use LAN server. Validate camera API lifecycle (Acquire/Release) and screen-off behavior |
| **Meta Quest 3 / 3S** (Horizon OS v74+) | **Yes:** Passthrough Camera API built on Android Camera2; left/right front cameras; permission `HEADSET_CAMERA` or `CAMERA`; passthrough must be enabled; Unity/Unreal/Native extensions | Camera metadata/vendor tags; resolution list; 1280×960 (v74), 1280×1280 (v83), 1728×1728 (v209); 60 Hz; YUV420; 20–40 ms capture latency; ~45 MB memory, ~1–2% GPU per stream | **Yes:** MRUK/Scene API room mesh, anchors, plane/semantic data; Meta Spatial SDK | Unity Sentis / Unreal NNE / native; Quest 3 XR2 Gen 2, 12 GB | Portable via OpenXR + adapter for PCA/MRUK. Camera image is Device User Data under Meta policy; capture rectangular FOV may not cover entire passthrough view |
| **Apple Vision Pro** (visionOS) | **Only via Enterprise entitlement** (`com.apple.developer.arkit.main-camera-access.allow`) and enterprise licence; not available to general App Store apps | Enterprise ARKit main camera APIs | **Yes:** ARKit world tracking, scene reconstruction/mesh, hand tracking, anchors; no general raw passthrough camera for third-party apps | Unity/Unreal/Swift; Apple silicon; on-device Core ML/MLX possible | Cannot rely on raw camera for general visionOS product. Use ARKit scene mesh + anchors + cloud/LAN inference on derived data; enterprise-only if raw keyframes required |
| **Android XR** (Galaxy XR, headsets, display glasses) | **Yes with permission** for world-facing camera via Camera2/CameraX (`camera_id=0`), selfie stream is avatar; display glasses via Jetpack Projected context + CameraX | **Caveat:** Galaxy XR community reports Camera2 exposes 640×640 @ ~24 FPS and no physical RGB intrinsics/extrinsics; ARCore for Jetpack XR gives depth/pose/FOV but not necessarily RGB calibration—validate per device | **Yes:** ARCore for Jetpack XR motion tracking, persistent anchors, hit testing, plane semantic labels; Jetpack SceneCore scene graph | Kotlin/Compose XR, Unity/Unreal/Godot official support; ExecuTorch/LiteRT | Portable via CameraX + ARCore adapters. Calibration is the weak link; consider planar/known-FOV fallback and multi-view calibration when using raw RGB |
| **PC-tethered OpenXR / SteamVR** | Runtime/headset dependent; desktop PC has full GPU | Headset/runtime-specific; often available via vendor SDK | Headset/runtime dependent; PC-side SLAM | Full PC GPU: can run all models locally | Easiest for prototyping the LAN server; same Observation Envelope over local loopback/LAN |
| **WebXR / browser** | Limited; WebXR Raw Camera Access module where supported; browser permissions | Limited; camera intrinsics rarely exposed | Browser WebXR anchors/planes vary | WebGPU/WebNN emerging, not reliable for 8B+ models | Good thin client for demos; use WebRTC/WebSocket to LAN/cloud. Not the primary path for PICO 4 Ultra production |
| **ROS 2 robots / edge rigs** | ZED/RealSense/Orbbec with factory calibration | Full factory intrinsics/extrinsics/timestamps | SLAM, TSDF, nav stack, 3D scene graphs | Jetson/RTX; NVIDIA Isaac ROS | Reuse the same LAN broker; bridge gRPC/WebRTC ↔ ROS 2 topics; ConceptGraphs/Clio/HOV-SG run naturally here |

**Platform adapter interface (portable abstraction):**

```text
interface XrPlatformAdapter {
  getTrackingState()
  getCameraCalibration(cameraId)         // fx, fy, cx, cy, distortion, T_head_camera
  captureKeyframe(cameraId, width, height, format) // returns bytes + capture timestamp
  getDepth() / getMesh() / raycast()
  querySceneAnchors() / createOrLocateAnchor(uuid)
  getHeadPoseAt(timestamp)
  getDeviceCapabilities()                // NPU runtimes, camera FPS, permissions
}
```

PICO SensePack, Meta MRUK/PCA, Android XR ARCore/CameraX, visionOS ARKit Enterprise, and ROS 2 are then adapters, not core architecture changes.

### 5.4 Top-5 prioritized recommendations for PICO 4 Ultra port

1. **Build the thin-client Observation Envelope + adapter layer first.**
   Use PICO `PXR_CameraImage` (OS 5.15+) to capture left/right RGB with capture timestamps, intrinsics, and camera-to-device extrinsics; compose `T_world_head` from PICO tracking; attach SensePack anchor UUIDs, spatial mesh/scene anchors, and map version. Gate keyframes by pose/dwell/quality; never block rendering. This layer is reusable across Quest/Android XR/ROS 2 and is the single most important investment.

2. **Make the PC-LAN GPU server the default perception brain.**
   Target one RTX 4090 24 GB (or RTX 5090 32 GB) running vLLM with **Qwen3-VL-8B** for routine grounding, and **Qwen3-VL-30B-A3B 4-bit** as an optional higher-quality tier when VRAM allows. Add **Grounded-SAM-2 + SAM 2** for masks/tracking and **CLIP/DINOv2** for embeddings. Run **SpatialLM 1.1 Qwen-0.5B** on point clouds and **MapAnything (Apache-2.0 checkpoint)** for background map refinement. This delivers sub-2 s overlays, no per-call fees, and keeps raw room imagery on LAN.

3. **Use the cloud as an asynchronous specialist, not the default loop.**
   Put a server-side cloud broker in front of **Gemini Robotics ER 2** for pointing/trajectory/affordance queries and hard spatial reasoning; escalate only low-confidence or novel scenes and user-initiated questions. Pin model IDs in config, implement A/B fallback to Gemini 3.8 Flash/Gemini 4 or Qwen3-VL-235B-A22B via API, and monitor the 1 January 2027 ER 2 price change (USD 2/10 per MTok). Use Realtime/voice separately for conversational UX.

4. **Adopt local-geometry-authoritative reconciliation and a versioned scene graph.**
   Treat PICO SLAM/SensePack scene anchors/Box3D/mesh as geometry truth. Lift Qwen/Gemini 2D evidence using depth/mesh; accept provider 3D boxes only as priors; associate by 3D IoU + reprojection + CLIP similarity; confirm labels after multi-view agreement; decay dynamic objects. Persist per-room graph, keyframes, descriptors, anchors, and map versions; relocalise via anchor UUID → visual place recognition/PnP → CLIP particle filter → ICP/layout alignment.

5. **Instrument accuracy, latency, and cost from day one.**
   Build a 100–300 keyframe evaluation set across 3–5 rooms with ground-truth 3D OBBs/2D boxes; measure 2D IoU@0.5, 3D IoU@0.25/0.5, centre error (cm), label F1, false-positive/rejection rate, p50/p95 latency, and cost/session for Qwen3-VL-8B/30B-A3B, Gemini ER 2, Gemini 3.8 Flash/Gemini 4, GPT-6.x, Claude, and MolmoPoint. Include GroundingME-style rejection cases ("object not present") because most models score ~0% on rejection. Use the numbers to set routing thresholds. Do not ship provider 3D boxes or benchmark claims without in-room validation.

### 5.5 Anti-patterns to avoid

- Streaming raw 60–90 FPS passthrough video to a cloud VLM.
- Using cloud API 3D boxes as the source of truth for metric anchors.
- Hard-coding Gemini 2.5 model IDs or a single preview endpoint.
- Doing coordinate rescaling in multiple places without a canonical schema and tests.
- Running 8B+ VLMs or 3D foundation models continuously on a 12 GB XR2 Gen 2 headset.
- Putting cloud API keys in the headset app or calling cloud APIs directly from the client.
- Building for PICO-only camera/anchor APIs without a platform adapter; the same architecture should run on Quest 3, Android XR, PC OpenXR, and ROS 2.

---

## 6. Validation Plan and Open Questions

**Experiments to run before committing to a final port:**

1. **Camera API spike on PICO 4 Ultra (OS 5.15+):** verify `PXR_CameraImage` available cameras (RGB_LEFT/RGB_RIGHT), supported resolutions/FPS/formats, intrinsics/extrinsics values, timestamp behaviour, Acquire/Release resource handling, and stereo-to-head alignment; compare with PICO SpatialML `RectifiedVstAccessOperator` (left/right image, timestamp, intrinsic matrix).
2. **Coordinate calibration test:** project known 3D anchor centres from SensePack/scene capture into RGB images using `T_world_head × T_head_camera` and intrinsics; measure reprojection error per camera; test across 5 devices if possible.
3. **Keyframe gating sweep:** capture 60-min sessions in 3 room types; sweep translation thresholds (0.15/0.25/0.35 m), rotation (8/12/18°), dwell (0.5/1.0 s), and 0.2/0.5/1.0 FPS caps; measure upload volume, overlay latency, and scene-graph completeness.
4. **Model bake-off:** Qwen3-VL-8B vs 30B-A3B 4-bit (vLLM) vs Gemini Robotics ER 2 (standard + streaming) vs Gemini 3.8 Flash/Gemini 4 vs GPT-6.x vs Claude vs MolmoPoint-8B on the same keyframes; include 2D box IoU, pointing accuracy, 3D OBB IoU@0.25/0.5 after local lifting, label accuracy, rejection accuracy, latency, and USD/session.
5. **Reconciliation stress test:** moving objects (cup moved between sessions), new objects, removed objects, lighting changes, multiple rooms/floors; verify duplicate rate, stale-object rate, anchor drift, and relocalisation success.
6. **Network and failure tests:** Wi-Fi 7 roaming, AP congestion, cloud outage, provider 429/5xx, rate limit; verify LAN-first fallback, queue bounds, and user-visible staleness indicators.
7. **Thermal/performance test:** 60–90 min mixed-reality session with camera capture at 1 FPS + passthrough + rendering; monitor FPS, thermal throttling, memory, battery.
8. **Licence review:** SpatialLM 1.1 weights (CC BY-NC-4.0), VGGT-1B-Commercial checkpoint, MapAnything Apache-2.0 model, Qwen3-VL Apache-2.0, Molmo third-party dataset restrictions, Gemini/OpenAI/Anthropic terms. If the product is commercial, the default LAN stack should use permissive components (Qwen3-VL, Grounded-SAM-2, MapAnything Apache, SAM 2, CLIP/DINOv2 checkpoints as licensed) and treat SpatialLM/VGGT research weights as optional internal tools until licensed.

**Open questions:**

- Does PICO 4 Ultra's `PXR_CameraImage` support both RGB cameras simultaneously at the needed resolution/FPS, and how stable are intrinsics/extrinsics across OS updates? The docs list left/right RGB IDs and capability queries, but real device limits must be measured.
- What is the actual super-resolution/FOV relationship between PICO's 32 MP passthrough cameras and the API-accessible RGB stream? Validate geometric alignment empirically.
- Can Qwen3-VL-30B-A3B 4-bit sustain <1.5 s p95 per keyframe on a 24 GB RTX 4090 while also serving SAM 2 and SpatialLM, or is a 32–48 GB GPU required for the combined LAN stack?
- How much does GroundingME-style box grounding improve with a two-stage pipeline (Qwen3-VL proposals + depth lifting + multi-view voting) relative to single-shot VLM boxes?
- What is the minimum viable scene-graph schema for XR interactions, and when is an LLM needed at query time vs pure vector retrieval over object captions/embeddings?

---

## 7. References

### Gemini / Google
1. Gemini API — Spatial reasoning (Robotics ER): https://ai.google.dev/gemini-api/docs/robotics-spatial
2. Gemini API — Gemini Robotics ER overview (models, pricing, limits): https://ai.google.dev/gemini-api/docs/robotics-overview
3. Gemini API — Robotics with streaming (Live API): https://ai.google.dev/gemini-api/docs/robotics-streaming
4. Gemini API — deprecations (2.0/2.5/ER retirement and routing): https://ai.google.dev/gemini-api/docs/deprecations
5. Gemini API — pricing: https://ai.google.dev/gemini-api/docs/pricing
6. Google Cloud Model Garden pricing (Gemini 2.5 Pro/2.0/live conversion): https://cloud.google.com/model-garden/pricing
7. Gemini API — understand and count tokens: https://ai.google.dev/gemini-api/docs/tokens
8. Gemini Live API — send audio and video streams (1 FPS, 768×768): https://docs.cloud.google.com/gemini/platform/models/live-api/send-audio-video-streams
9. Gemini cookbook — pointing and 3D spatial understanding (experimental): https://colab.research.google.com/github/google-gemini/cookbook/blob/main/examples/Spatial_understanding_3d.ipynb
10. Gemini Robotics ER 2 model card: https://deepmind.google/models/model-cards/gemini-robotics-er-2/
11. Gemini Robotics ER 2 cookbook/cookbook notes (GitHub): https://github.com/google-gemini/cookbook

### Qwen
12. Qwen3-VL GitHub repository (models, deployment, cookbooks): https://github.com/QwenLM/Qwen3-VL
13. Qwen3-VL Technical Report (arXiv:2511.21631): https://arxiv.org/abs/2511.21631
14. Qwen3-VL 3D grounding cookbook: https://github.com/QwenLM/Qwen3-VL/blob/main/cookbooks/3d_grounding.ipynb
15. Qwen3-VL-30B-A3B-Instruct-FP8 model card: https://huggingface.co/Qwen/Qwen3-VL-30B-A3B-Instruct-FP8
16. Qwen2.5-VL absolute coordinate discussion (issue #676): https://github.com/QwenLM/Qwen2.5-VL/issues/676
17. llama.cpp Qwen3-VL grounding error discussion (issue #17131): https://github.com/ggml-org/llama.cpp/issues/17131

### OpenAI / Microsoft Foundry / Anthropic
18. OpenAI API — images and vision: https://developers.openai.com/api/docs/guides/images-vision
19. OpenAI API — pricing: https://developers.openai.com/api/docs/pricing.md
20. Microsoft Foundry — use vision-enabled chat models: https://learn.microsoft.com/en-us/azure/foundry/openai/how-to/gpt-with-vision
21. Microsoft Foundry Models overview: https://learn.microsoft.com/en-us/azure/foundry/concepts/foundry-models-overview
22. Microsoft Foundry blog — GPT capability in understanding coordinates (GPT-5.4 vs 5.2): https://techcommunity.microsoft.com/blog/azure-ai-foundry-blog/gpt-capability-in-understanding-coordinates-how-gpt-5-4-transforms-spatial-preci/4506726
23. Anthropic — Vision (limits, resolution tiers, pricing examples): https://platform.claude.com/docs/en/build-with-claude/vision
24. Anthropic — Coordinates and bounding boxes: https://platform.claude.com/docs/en/build-with-claude/vision-coordinates
25. webrtcHacks — How OpenAI does WebRTC in gpt-realtime (video snapshots): https://webrtchacks.com/?p=4634

### Open grounding models and benchmarks
26. AI2 — Molmo 2 blog: https://allenai.org/blog/molmo2
27. AI2 — MolmoPoint blog: https://allenai.org/blog/molmopoint
28. MolmoPoint paper (arXiv:2603.28069): https://arxiv.org/abs/2603.28069
29. Molmo & PixMo CVPR 2025 paper: https://openaccess.thecvf.com/content/CVPR2025/papers/Deitke_Molmo_and_PixMo_Open_Weights_and_Open_Data_for_State-of-the-Art_CVPR_2025_paper.pdf
30. GroundingME leaderboard: https://groundingme.github.io/
31. GroundingME paper (arXiv:2512.17495): https://arxiv.org/abs/2512.17495
32. Roboflow — GPT-5 vision evaluation (RF100-VL, Gemini 2.5 Pro comparison): https://roboflow.com/blog/gpt-5-vision-multimodal-evaluation
33. EASI — holistic evaluation of multimodal LLMs on spatial intelligence (arXiv:2508.13142): https://arxiv.org/abs/2508.13142
34. Artificial Analysis — Gemini 2.5 Flash latency/speed: https://artificialanalysis.ai/models/gemini-2-5-flash
35. Local LLM Advisor — Qwen3-VL 8B on RTX 4090: https://localllmadvisor.com/can-run/qwen3-vl-8b-on-rtx-4090-24gb.html
36. vLLM forum — Qwen3-VL 30B/8B/4B per-image latency benchmark: https://discuss.vllm.ai/t/weird-benchmarking-results-regardin-qwenvl-30b-8b-4b-solved-moe-xd/1757

### NVIDIA
37. NVIDIA Cosmos overview: https://www.nvidia.com/en-us/ai/cosmos/
38. NVIDIA Cosmos Reason2 documentation: https://docs.nvidia.com/cosmos/2.2.0/reason2/index.html
39. NVIDIA NIM — Query the Cosmos Reason2 API: https://docs.nvidia.com/nim/vision-language-models/1.6.0/examples/cosmos-reason2/api.html
40. Grounded-SAM-2 GitHub: https://github.com/IDEA-Research/Grounded-SAM-2
41. NVIDIA CloudXR SDK — network setup: https://docs.nvidia.com/cloudxr-sdk/latest/requirement/network_setup.html
42. NVIDIA CloudXR SDK — system requirements: https://docs.nvidia.com/cloudxr-sdk/usr_guide/system_requirements.html

### 3D foundation models, reconstruction and scene graphs
43. SpatialLM GitHub: https://github.com/manycore-research/SpatialLM
44. SpatialLM paper (arXiv:2506.07491): https://arxiv.org/abs/2506.07491
45. SpatialLM1.1-Qwen-0.5B model card: https://huggingface.co/manycore-research/SpatialLM1.1-Qwen-0.5B
46. VGGT GitHub: https://github.com/facebookresearch/vggt
47. VGGT project page: https://vgg-t.github.io/
48. VGGT paper (arXiv:2503.11651): https://arxiv.org/abs/2503.11651
49. MapAnything GitHub: https://github.com/facebookresearch/map-anything
50. MapAnything paper (arXiv:2509.13414): https://arxiv.org/abs/2509.13414
51. DUSt3R GitHub: https://github.com/naver/dust3r
52. MASt3R GitHub: https://github.com/naver/mast3r
53. MASt3R-SLAM GitHub: https://github.com/rmurai0610/MASt3R-SLAM
54. MASt3R-SLAM project page: https://edexheim.github.io/mast3r-slam/
55. CUT3R GitHub: https://github.com/CUT3R/CUT3R
56. Spann3R GitHub: https://github.com/HengyiWang/spann3r
57. SceneScript GitHub: https://github.com/facebookresearch/scenescript
58. SceneScript paper (arXiv:2403.13064): https://arxiv.org/abs/2403.13064
59. ConceptGraphs project page: https://concept-graphs.github.io/
60. ConceptGraphs paper (arXiv:2309.16650): https://arxiv.org/abs/2309.16650
61. HOV-SG GitHub: https://github.com/hovsg/HOV-SG
62. HOV-SG RSS 2024 paper: https://www.roboticsproceedings.org/rss20/p077.pdf
63. Clio GitHub: https://github.com/MIT-SPARK/Clio
64. Clio paper (arXiv:2404.13696): https://arxiv.org/abs/2404.13696
65. OpenMask3D project page: https://openmask3d.github.io/
66. OpenMask3D paper (arXiv:2306.13631): https://arxiv.org/abs/2306.13631
67. Mask3D GitHub: https://github.com/JonasSchult/Mask3D
68. Open-vocabulary 3D instance segmentation on ScanNet200 leaderboard (SOTA2): https://sota2.com/research/sota/open-vocabulary-3d-instance-segmentation-on-scannet200-val
69. Open3DIS CVPR 2024 paper: https://openaccess.thecvf.com/content/CVPR2024/papers/Nguyen_Open3DIS_Open-Vocabulary_3D_Instance_Segmentation_with_2D_Mask_Guidance_CVPR_2024_paper.pdf
70. SpatialVLM paper (arXiv:2401.12168): https://arxiv.org/abs/2401.12168
71. SpatialRGPT paper (arXiv:2406.01584): https://arxiv.org/abs/2406.01584

### XR platforms, devices and transport
72. PICO 4 Ultra specifications: https://www.picoxr.com/global/products/pico4-ultra/specs
73. PICO Developer — Camera image data (PXR_CameraImage, intrinsics/extrinsics): https://developer.picoxr.com/document/unity/camera-image-data-management/
74. PICO Unity Integration SDK releases (v3.4.0 SensePack features): https://github.com/Pico-Developer/PICO-Unity-Integration-SDK/releases
75. PICO Developer — Scene capture (semantic scene anchors, Box2D/Box3D): https://developer.picoxr.com/zh/document/unity/scene-capture/
76. PICO Developer — Sense Pack overview: https://developer.picoxr.com/zh/document/unity/sense-pack-overview/
77. Meta Horizon OS — Passthrough Camera API overview (Camera2, resolutions, latency): https://developers.meta.com/horizon/documentation/spatial-sdk/spatial-sdk-pca-overview
78. Apple Developer — Accessing the main camera on visionOS (enterprise entitlement): https://developer.apple.com/documentation/visionos/accessing-the-main-camera
79. Android Developers — Jetpack XR SDK (SceneCore, ARCore for Jetpack XR): https://developer.android.com/develop/xr/jetpack-xr-sdk
80. Android XR Community — RGB-D camera access limitations on Galaxy XR (community report): https://support.google.com/android-xr/thread/450479552/request-for-improved-rgb-d-camera-access-on-galaxy-xr?hl=en
81. Unity — Sentis / Inference Engine overview: https://docs.unity3d.com/Packages/com.unity.ai.inference@latest
82. Unreal Engine — Neural Network Engine (NNE) overview: https://dev.epicgames.com/documentation/en-us/unreal-engine/neural-network-engine-overview-in-unreal-engine
83. Qualcomm — Snapdragon XR2 Gen 2 Platform: https://www.qualcomm.com/xr-vr-ar/products/vr-mr-series/snapdragon-xr2-gen-2-platform
84. gRPC — How robots talk: building distributed robots with gRPC and WebRTC: https://grpc.io/blog/robotics
85. NSF PAR — Managing computation offloading from edge devices / Edge-SLAM (2025): https://par.nsf.gov/biblio/10698410-managing-computation-offloading-from-edge-devices-to-reconfigurable-edge-cloud
86. Orchestrating joint offloading and scheduling for low-latency edge SLAM (arXiv:2502.16495): https://arxiv.org/abs/2502.16495

---

*End of report. All benchmark figures and prices are attributed; computed cost and latency numbers are planning estimates based on the stated assumptions and should be re-measured on target hardware and current provider pricing before commitments.*
