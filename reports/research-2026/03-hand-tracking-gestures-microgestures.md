# 03 — Hand Tracking, Gestures & Microgestures

**Research track:** Cross-platform XR input, aiming stabilization, microgestures and lightweight gesture ML (state of the art 2024–2026)  
**Prepared for:** Spatial Workspace input architecture, with a portability target of **PICO 4 Ultra** (Snapdragon XR2 Gen 2, 90 Hz, 26-DoF hand tracking, **no eye tracking**)  
**Date:** 2026-12-14  
**Scope note:** Platform-agnostic. This report is not Godot-specific; it covers Apple visionOS, Meta Horizon OS / Interaction SDK, Android XR, PICO XR / OpenXR, Unity XRI 3.x, MRTK3, Unreal Engine OpenXR, WebXR and the OpenXR standard. Only this report file was written.

---

## 0. Executive summary

1. **The industry converged on the same input grammar, with different targeting channels.** Every major platform separates **targeting** (gaze on visionOS/Android XR; hand ray or direct touch elsewhere), **selection/commit** (index–thumb pinch / index-tap), and **manipulation** (pinch-and-drag, two-hand transform, palm grab). Apple's gaze+pinch is comfortable because the hand stays in the lap; Meta/Android/PICO hand-ray UIs are the fallback when eye tracking is absent. **Do not copy visionOS's eye+hand model onto PICO 4 Ultra without replacing the gaze channel.**
2. **Ray instability is the dominant eye-free hand-input failure.** Meta explicitly documents that "the pinch gesture itself causes a slight hand shift, which often pulls the ray reticle off small targets" and calls it the most common failure mode for small controls. The fix is layered: **filtered system/vendor aim pose → adaptive low-pass smoothing → pinch-onset aim freeze / target latch → cone-based target disambiguation with hysteresis**.
3. **"Pinch jump" is measurable and worth engineering for.** The CHI 2020 Heisenberg-effect study found selection-induced pose disturbance caused **30.45% of pointing errors**, reducible by **25.4%** with a correction function. A 2026 study found the Heisenberg effect accounted for **71.86%** of ballistic selection errors in direct bare-hand selection versus **46.86%** with score-based hand selection; hand input is more susceptible than controller input because vision-based tracking also reacts to head motion.
4. **The winning eye-free pattern is "steady aim, discrete commit, latched target."** Track/hover with a filtered shoulder-to-hand ray; when pinch intent begins (not when pinch closes), freeze or heavily damp the aim direction; commit on the rising edge of a hysteretic pinch state; hold the selected target through the pinch; unfreeze smoothly after release. Never let the ray re-target mid-pinch for a discrete click.
5. **Hysteresis and mutual exclusion prevent most false positives.** Public platform values are concrete: Meta pinch **start ≤ 16 mm / stop max 30 mm / stop offset 20 mm**, **0.05 m sphere** for direct pinch, palm-grab **start 0.90 / release 0.85**, poke target minimum **22 × 22 mm** with **12 mm** spacing, primary UI hit target **60 × 60 dp**. Apple recommends **60 pt** spacing (~**2.5°** angular size, **4.4 cm at 1 m**).
6. **Do not render an always-on laser beam for productivity UI.** Meta's own ray guidance asks for **cursor/object hover states** and cursor radius tied to pinch strength, with multi-modal confirmation; Apple's indirect model uses a gaze **hover effect** and no hand-ray beam. A visible beam is useful for debugging, teaching, or 3D object selection — not as permanent chrome.
7. **Microgestures solve "gorilla arm", but product rules have tightened.** Meta's 2025–2026 microgesture system uses thumb tap/double-tap and four thumb swipes on the side of the index finger, exposed through `XR_META_hand_tracking_microgestures` as discrete boolean pulses. Meta explicitly says **use index-tap/pinch for selection** and **thumb-tap for contextual actions, not selection**; treat microgesture swipes as **paging**, not continuous scrolling, under the current product guidance.
8. **Research shows microgestures can be made reliable with temporal ML, not heuristics.** Meta's STMG (CHI 2024) TCN on 8 thumb/index joint angles achieved **95.1% F1** across 7 classes on 20 users, versus **61.0%** for heuristics on monochrome hand tracking. T2IRay (CHI 2025) demonstrated continuous thumb-to-index **indirect pointing** without eye tracking, using head ray for range and finger-plane mapping for fine aim; logistic mapping was preferred; recommended coverage ≤ **60°** (head engagement ≤ **48°**).
9. **Portability reality check for PICO 4 Ultra / OpenXR:**
   - Use `XR_EXT_hand_tracking` (**26 joints**, including palm) and `XR_EXT_hand_interaction` (aim/grip/pinch_ext/poke_ext poses and values). PICO 4 Ultra supports both in the Khronos runtime matrix and PICO's OpenXR releases.
   - **Do not rely on `XR_FB_hand_tracking_aim` on PICO 4 Ultra** — it is listed as unsupported there; PICO exposes equivalent aim/pinch data through its native `PXR_HandTracking.GetAimState()` and through the hand-interaction profile. Keep an adapter.
   - `XR_META_hand_tracking_microgestures` is Meta-only; on PICO you must implement your own microgesture classifier (or omit microgestures).
   - **PICO 4 Ultra has no eye tracker** (consumer spec; official spec lists 4 tracking cameras + iToF + 2 passthrough cameras, no eye-tracking sensor). Plan for **shoulder-ray + MAGIC-style head-coarse/hand-fine fallback + controller fallback**.
10. **Highest-impact build order:** (1) aim stabilizer + pinch-onset freeze, (2) explicit mode resolver with hysteresis/debounce/tracking-loss policy, (3) target scoring + angular sizing + no-beam cursor, (4) lap/desk microgesture layer via a tiny TCN, (5) eye-free fallback ladder for PICO. Details in §4.3.

---

## 1. How leading platforms design hand input and prevent false positives

### 1.1 Apple visionOS — gaze targeting, anywhere-pinch, direct touch as a secondary mode

**Core model.** visionOS has two gesture categories: **indirect** (look at an object, tap thumb+index together from a distance) and **direct** (physically touch virtual content). Apple states indirect gestures are "comfortable to perform at any distance" and "let people interact with apps while their hands rest in their lap or at their sides." Direct gestures work best within reach and are "best for infrequent use" because holding arms raised is tiring. ([Gestures HIG](https://developer.apple.com/design/human-interface-guidelines/gestures), [Designing for visionOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos))

**Zero always-on laser.** Eye focus is communicated by a per-element **hover effect** (highlight, lift, scale, tooltip, tab-bar expansion), not a ray. The hover effect is applied **outside the app process** for privacy: the app does not know where the user is looking until a gesture commits. In the system's indirect path the user looks at the target, gets visual confirmation, then pinches. ([Eyes HIG](https://developer.apple.com/design/human-interface-guidelines/eyes), [Design for spatial input, WWDC23](https://developer.apple.com/videos/play/wwdc2023/10073/), [Design hover interactions for visionOS, WWDC25](https://developer.apple.com/videos/play/wwdc2025/303/))

**Sizing and hover geometry.**
- Minimum **60 pt** interaction area per control (content is "at least 60 points apart"). At 1 m, 60 pt ≈ **2.5° angular size ≈ 4.4 cm**; elements may look smaller if their total hit region is ≥ 60 pt. ([WWDC25 303](https://developer.apple.com/videos/play/wwdc2025/303/))
- Hover effect shape must match the content's shape; multi-part components (image + label) need a single custom hover region. Overlapping hover regions make target selection hard. ([Eyes HIG](https://developer.apple.com/design/human-interface-guidelines/eyes))
- Hover animations should be subtle and small: rapid or frequent scale changes on toolbars/table cells can be visually distracting or uncomfortable. ([WWDC25 303](https://developer.apple.com/videos/play/wwdc2025/303/), [WWDC24 10152](https://developer.apple.com/videos/play/wwdc2024/10152/))

**Direct touch and feedback.** Direct interaction exists for close-up content and games: touch/tap, touch-and-hold, touch-and-drag, double touch, swipes, two-hand pinch-drag zoom/rotate. Apple's guidance: pair direct contact with **visual + spatial audio** feedback (spatialized button sounds, object-specific hover/active states); keep the feedback attached to the hand ("UI feedback continues the motion of the hand, which really helps it feel connected to the gesture"). ([Gestures HIG](https://developer.apple.com/design/human-interface-guidelines/gestures), [WWDC23 10073](https://developer.apple.com/videos/play/wwdc2023/10073/), [Q&A: Spatial design](https://developer.apple.com/news?id=fi8ne6ji), [WWDC24 10094](https://developer.apple.com/videos/play/wwdc2024/10094/))

**Pinch-drag continuity and inertia.** The system treats pinch+move analogously to touch pan/scroll; standard controls (e.g., `ScrollView`) provide native momentum/inertia and rubber-banding, while custom drag implementations are responsible for inertial decay. Apple's explicit cue is **continuity** — content follows the hand 1:1 during drag and releases with matching velocity — not a separate visual "laser". For eye-free ports, replicate this with velocity-preserving release + critically damped settling. (Derived from [WWDC23 10073](https://developer.apple.com/videos/play/wwdc2023/10073/) and platform scroll/gesture behavior; Apple publishes no numeric inertia constant.)

**Hand occlusion and rendering.** In immersive spaces visionOS displays the wearer's real hands by default and can occlude virtual content with them. `upperLimbVisibility` controls **Visible / Hidden / Automatic** in mixed immersion (automatic fades/occludes the hand by depth); immersive apps can hide the system hands and render tracked gloves/hands via ARKit `HandTrackingProvider`. ([Animating hand models in visionOS](https://developer.apple.com/documentation/visionos/animating-hand-models-in-visionos), [WWDC24 10092](https://developer.apple.com/videos/play/wwdc2024/10092/), [WWDC23 10082](https://developer.apple.com/videos/play/wwdc2023/10082/))

**Tracking pipeline improvements (visionOS 2 / WWDC24).** `HandTrackingProvider` can deliver `HandAnchor` updates at **display rate**, and ARKit can **predict** hand anchors at a target trackable-anchor time for best content registration. Apple notes a trade-off: display-aligned updates are better for gesture detection/smooth drawing; prediction is useful for content tightly attached to a moving hand but may sacrifice accuracy. ([WWDC24 10100](https://developer.apple.com/videos/play/wwdc2024/10100/))

**Takeaways for an eye-free system.**
- Keep the **"look = intent, pinch = commit, no beam"** clarity, but replace gaze targeting with a state machine that *feels* like gaze: a stable hover target, target magnetism, and single-frame commit.
- Do not make direct touch the default for long productivity sessions; place primary controls in the lower half and within a relaxed reach cone.
- Treat hover as a **target preview**, not as continuous pointing work.

---

### 1.2 Meta Horizon OS / Interaction SDK — the most complete public eye-free hand toolkit

**Architecture.** Interaction SDK (ISDK) cleanly separates **interactors** (what the hand/controller does) from **interactables** (what the object accepts):

| Interactor | Range | Selection mechanism | Notes |
|---|---|---|---|
| `RayInteractor` + `ISelector` | Far (comfort ~0.5–3 m) | Pinch / trigger via selector | Ray origin/direction is supplied by a separate component; for hands, `HandPointerPose` uses the system **pointer pose**. ([Ray Interaction](https://developers.meta.com/horizon/documentation/unity/unity-isdk-ray-interaction)) |
| `DistanceHandGrabInteractor` | Far | Conical frustums + pinch/palm rules | Supports `HandGrabPose`; defaults to Pinch. ([Choosing a Grab Type](https://developers.meta.com/horizon/documentation/unity/unity-isdk-choosing-grab-type)) |
| `HandGrabInteractor` | Near (arm's reach) | Rigidbody overlap + per-finger detection | Pinch/Palm/All; authored `HandGrabPose`, optional surface snapping. ([Hand Grab](https://developers.meta.com/horizon/documentation/unity/unity-isdk-hand-grab-interaction)) |
| `TouchHandGrabInteractor` (experimental) | Near | Sphere overlap per joint | Procedural hand poses; no authored poses. |
| `PokeInteractor` | Near/contact | Index finger sphere/surface intersection | Selection requires the finger's point transform to cross the interactable surface **in the normal direction across two consecutive frames**; handles fast presses and prevents entering from behind. ([Poke Interaction](https://developers.meta.com/horizon/documentation/unity/unity-isdk-poke-interaction)) |

**Stable pointer pose.** Meta's docs are blunt: "Deriving a stable pointing direction from a tracked hand is a non-trivial task involving filtering, gesture detection, and other factors." `OVR Hand.PointerPose` is a **filtered system pointer pose**; `IsPointerPoseValid` must be checked, and invalid poses must not cast or render rays. The pointer pose origin is **near the wrist root**, not the visual pincher mesh between thumb and index. ([Interactions Setup](https://developers.meta.com/horizon/documentation/unity/unity-handtracking-interactions), [Ray Interaction](https://developers.meta.com/horizon/documentation/unity/unity-isdk-ray-interaction))

**Pinch semantics.**
- Pinch is the UI select primitive, equivalent to controller trigger/click. `OVR Hand` exposes **boolean pinch flags** and a separate continuous **pinch strength** 0..1. Meta says triggering should use the runtime boolean status; strength is for analog feedback (cursor radius, glow, blendshapes). ([Interactions Setup](https://developers.meta.com/horizon/documentation/unity/unity-handtracking-interactions), [Native Hand Tracking](https://developers.meta.com/horizon/documentation/native/android/mobile-hand-tracking/))
- Public **grab thresholds** (hand pinch): start distance **0.016 m**, stop max **0.030 m**, stop offset **0.020 m above the minimum detected distance**, with a **0.05 m sphere** placed between the strongest pinching fingertips, never too far from the thumb. Sliding the fingertip along the thumb after pinch onset does **not** release. ([Grab specs](https://developers.meta.com/horizon/design/grab_specs))
- **Palm grab**: start **0.90**, release **0.85** curl strength (weighted blend of finger curl/flexion). ([Grab specs](https://developers.meta.com/horizon/design/grab_specs))
- **Poke targets**: minimum **22 × 22 mm**, minimum **12 mm** spacing; index finger only; pinch should not be used for direct touch. ([Hands Interaction Types](https://developers.meta.com/horizon/design/hands-interaction-types))
- **Ray cursor**: constant angular size; radius interpolates with pinch strength; hover 0.3 s, press 0.08 s, release 0.1 s, cursor removal fade 0.5 s, poke fade 0.1 s; nearest hit wins; hits within **1 cm** are treated as equal distance and tie-broken by per-interactable priority. ([Raycasting specs](https://developers.meta.com/horizon/design/raycasting_specs))

**Stabilization, magnetism and sticky targets.**
- Meta's UI best-practice page explicitly names the **"jitter problem"**: pinch shifts the hand and pulls the reticle off small targets. Recommended: use ISDK's `RayInteractor`, or if not using ISDK access `XR_FB_hand_tracking_aim.aimPose`; ISDK includes ray stabilization that smooths the reticle and helps keep it on target through a pinch. ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices))
- **Magnetism warning:** stronger on primary CTA, lighter in dense panels; too-sticky targets "trap user intent" and make adjacent selection hard. ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices))
- **Secondary body-origin ray:** "Stabilize ray casting by using a secondary body position, like a shoulder or hip point of origin, to stabilize the ray and minimize the impact of natural hand tremors. Do not use the head ray as a primary pointer." ([Ray casting best practices](https://developers.meta.com/horizon/design/raycasting_bp))
- **DistanceHandGrab scoring** is the best documented public implementation of **hysteretic cone selection**: selection frustum, optional **wider deselection frustum** (sticky current target), optional **Aid Frustum** (typically head-origin) requiring the target to be inside both, **Aid Blending 0..1** (0 = scored in selection frustum, 1 = scored by centeredness in aid frustum), and **Detection Delay** to suppress noisy false positives. ([Distance Hand Grab](https://developers.meta.com/horizon/documentation/unity/unity-isdk-distance-hand-grab-interaction))
- **No gaze+ray mixing when eye tracking exists:** "Do not combine gaze and ray casting as simultaneous targeting modes." Ray casting is the fallback when eye tracking is unavailable. ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices))

**Pose and gesture recognition stack.**
- `FingerFeatureStateProvider` computes per-finger **curl, flexion, abduction, opposition**; thresholds are **per-feature, per-finger state machines with asymmetric enter/exit values and hold times** (example: curl Open→Neutral >195° for 0.0222 s, Neutral→Open <185° for 0.0222 s, Neutral→Closed >210° for 0.0222 s, Closed→Neutral <200° for 0.0222 s). This is hysteresis + debounce baked into the feature engine. ([Hand Pose Detection](https://developers.meta.com/horizon/documentation/unity/unity-isdk-hand-pose-detection))
- `ShapeRecognizer` = boolean combination of finger-feature states; `ShapeRecognizerActiveState` checks all shapes; `TransformFeatureStateProvider` adds palm/wrist orientation; `HandPoseRecognizer` / pose recorder captures a live pose; `Sequence` chains active states over time for gestures (e.g., swipe). Shapes do not include velocity/orientation, so poses need the transform/sequence layers. ([Hand Pose Detection](https://developers.meta.com/horizon/documentation/unity/unity-isdk-hand-pose-detection), [Interaction SDK resources](https://developers.meta.com/horizon/blog/interaction-sdk-building-intuitive-vr-experiences-tools-resources))

**Comfort and tracking constraints.**
- Keep arms close to the body, elbows in line with hips; avoid interactions above heart level ("experience turns into exercise whenever the hands go above the heart"). ([Hands design](https://developers.meta.com/horizon/design/hands), [Plain-language principles](https://developers.meta.com/horizon/design/hands-plain-language-principles))
- UI touch distance **42–46 cm**; ray comfort **0.46–3 m** (UI page) / **0.8–3 m** (indirect page); primary targets **60 × 60 dp**, minimum **48 × 48 dp** with invisible hit slop. ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices), [Inputs and hit targets](https://developers.meta.com/horizon/design/styles_inputs_hit_targets))
- Tracking volume does not cover hands resting by thighs or too close to the face; hand size, nails, rings, sleeves and occlusion affect accuracy; provide modality alternatives. ([Limitations & Mitigations](https://developers.meta.com/horizon/design/hands-limitations-mitigations))
- When the runtime reports `SystemGestureProcessing`, apps should suspend their own gesture logic and show a system-gesture visual. ([Native Hand Tracking](https://developers.meta.com/horizon/documentation/native/android/mobile-hand-tracking/))

**Microgestures (product implementation).** Thumb **tap**, **double tap**, **horizontal swipes**, **vertical swipes** on the side of the index finger, detected by CV on Quest cameras; exposed as boolean "click" pulses at **gesture completion** in OpenXR. Pose requirements: thumb starts raised above index, other fingers slightly curled (not fist, not fully extended), smooth moderate-to-quick motion. ([Microgestures design](https://developers.meta.com/horizon/design/design-microgestures), [Microgestures OpenXR](https://developers.meta.com/horizon/documentation/native/android/mobile-openxr-hand-tracking-microgestures), [Unity microgestures](https://developers.meta.com/horizon/documentation/unity/unity-microgestures), [Unreal microgestures](https://developers.meta.com/horizon/documentation/unreal/unreal-microgestures))

**Meta's product rules for microgestures (important):**
- **Index-tap (thumb–index pinch) is the selection input**, including select-and-hold and select+swipe-to-scroll. **Never use thumb-tap for selection**; thumb-tap/double-tap are contextual actions/shortcuts. ([Microgestures design](https://developers.meta.com/horizon/design/design-microgestures))
- Microgestures are **discrete** today: use thumb swipes for **paging**, **index-hold for continuous scrolling**; Meta explicitly discourages thumb-swipes for continuous scrolling in the current product guidance. ([Microgestures design](https://developers.meta.com/horizon/design/design-microgestures))
- Do **not** combine microgestures with a **hand-ray** for targeting (holding the arm up and steady is more fatiguing than pinch-and-move); do **not** default to head-ray; use locomotion microgestures with neutral/idle hand gating. ([Microgestures design](https://developers.meta.com/horizon/design/design-microgestures))
- Hover or proximity **gating** is recommended for all custom gestures to prevent accidental activations. ([Gesture Design](https://developers.meta.com/horizon/design/hands-gesture-design))

---

### 1.3 Android XR — 26-joint OpenXR hands, selectable eye/hand aiming, explicit system gestures

**Hand data.** ARCore for Jetpack XR exposes `Hand.left(session)` / `Hand.right(session)` state flows with `trackingState` and a map of **26 hand joints** using OpenXR joint conventions; requires `android.permission.HAND_TRACKING`. Google's own sample detects pinch as thumb-tip↔index-tip distance **< 0.05 m** and "stop" as all finger segment forwards within **30°** of each other — deliberately simple examples, with a warning that users interpret gestures differently. ([ARCore for Jetpack XR — Hands](https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/hands))

**Interaction model.**
- System navigation: **pinch** index–thumb on primary hand = select/click; **held pinch** = scroll/move/resize/select-and-move. Gesture navigation requires palm facing the user: pinch-and-hold, then move up/down/left/right and release (launcher, back, recents); these are **system gestures** that can conflict with app gestures. ([Foundations](https://developer.android.com/design/ui/xr/guides/foundations), [Android XR Help](https://support.google.com/android-xr/answer/16639048))
- **Aiming settings** let users choose **"Allow both eye and hand aiming"** or **"Use hand aiming only"**, with separate eye calibration and primary-hand selection. This validates the need for an explicit targeting-mode setting rather than silent modality blending. ([Customize Android XR input](https://support.google.com/android-xr/answer/16637308))
- Comfort guidance: gestures should be easy to learn/remember, repeat comfortably, avoid large hand movements and frequent arm lifting; avoid similarity to system gestures. ([Foundations](https://developer.android.com/design/ui/xr/guides/foundations))

**Developer stack.** Android XR supports `XR_EXT_hand_tracking`, `XR_EXT_hand_interaction`, `XR_FB_hand_tracking_aim`, `XR_EXT_palm_pose`, `XR_EXT_eye_gaze_interaction`, and `XR_EXT_hand_tracking_data_source` via OpenXR. ([Build with supported OpenXR extensions](https://developer.android.com/develop/xr/openxr/extensions)) Unity's Android XR guide recommends `<HandInteraction>` (aim/pinch/poke/grip) for simple hand input and XR Hands for joint data/custom gestures; Godot's Android XR guide uses `XRController3D` trackers `/user/hand_tracker/left|right` and `/user/fbhandaim/left|right` plus Hand Tracking, Hand Interaction Profile, Hand Tracking Mesh and Hand Tracking Aim extensions. ([Develop with Unity for Android XR](https://developer.android.com/develop/xr/unity), [Godot Android XR hand tracking](https://developer.android.com/develop/xr/godot/add-support))

---

### 1.4 PICO XR — PICO 4 Ultra capabilities, Interaction Pack, OpenXR posture

**Hardware facts relevant to design.**
- PICO 4 Ultra: Snapdragon XR2 Gen 2, 90 Hz, 2160×2160 per eye, 105° FoV, 12 GB RAM, 4 environment tracking cameras + 1 iToF + 2× 32 MP passthrough; **no eye-tracking sensor** in the consumer spec. Third-party spec databases/reviews also list **Eye Tracking: No**. ([Official specs](https://www.picoxr.com/global/products/pico4-ultra/specs), [VRcompare](https://vr-compare.com/headset/pico4ultra), [Trusted Reviews](https://www.trustedreviews.com/reviews/pico-4-ultra))
- PICO hand tracking: **26 joints** (per `HandJointLocations.jointCount` and docs), adaptive hand model, **60 Hz high-frequency hand tracking** supported on PICO 4 Ultra in PICO Unity OpenXR SDK 1.4.0. ([PICO Unity OpenXR SDK](https://github.com/Pico-Developer/PICO-Unity-OpenXR-SDK), [PXR_HandTracking reference](https://pdocor.pico-interactive.com/reference/unity/xr/2.1.4/class_unity_1_1_x_r_1_1_p_x_r_1_1_p_x_r___hand_tracking.html))

**SDK surfaces.**
- **PICO Unity Integration SDK (3.x, "Interaction Pack")** supports Unity XRI 3.x and XR Hands, provides controller + hand interactions, haptics, locomotion, custom hand gestures and spatial keyboard samples; enables interaction between hands and 3D objects through XRI. ([PICO Unity Integration SDK](https://developer.picoxr.com/document/unity), [Release notes 3.3/3.4](https://github.com/Pico-Developer/PICO-Unity-Integration-SDK/releases), [InteractionSample-Unity](https://github.com/Pico-Developer/InteractionSample-Unity))
- **PICO Unity OpenXR SDK** exposes `XR_EXT_hand_tracking`, `XR_EXT_hand_interaction` (Hand Interaction Profile + Hand Interaction Poses), `XR_EXT_palm_pose`, controller↔hands auto-switching (`ControllerAndHands` / `HandsOnly`), and 60 Hz hand tracking on PICO 4 Ultra. In v1.4.0 there is a known issue: "In PICO device system version 5.13.0, the ray triggered by finger pinch cannot interact with the UI" — a concrete reason to keep input contracts device/OS-matrix tested. ([PICO OpenXR release notes](https://github.com/Pico-Developer/PICO-Unity-OpenXR-SDK), [Releases](https://github.com/Pico-Developer/PICO-Unity-OpenXR-SDK/releases))
- **PICO native hand API (`PXR_HandTracking.GetAimState`)** returns `aimStatus` flags (`AimComputed`, `AimRayValid`, `AimIndexPinching`, `AimMiddlePinching`, `AimRingPinching`, `AimLittlePinching`, `AimRayTouched`), `aimRayPose`, per-finger `pinchStrength*`, `touchStrengthRay`, plus 26 joint poses with per-joint `locationStatus` flags and `handScale`. ([PXR_HandTracking reference](https://pdocor.pico-interactive.com/reference/unity/xr/2.1.4/class_unity_1_1_x_r_1_1_p_x_r_1_1_p_x_r___hand_tracking.html))
- **PICO OS 6 / Spatial SDK** recognizes `InteractionKind`: `DirectPinch`, `Poke`, `GazePinch`, `RayBasedPinch`, `Pointer`; `HandTrackingData` includes `leftAim`, `rightAim`, `leftPinch`, `rightPinch`. In PICO Spatial Engine indirect interaction, gaze hover is handled by the engine and the app only receives the target at pinch commit (where eye tracking exists). ([InteractionKind](https://developer.picoxr.com/spatial-api/6.3.4/spatialui/foundation/com.pico.spatial.ui.foundation.gesture.data/-interaction-kind/index.html), [Release notes](https://developer.picoxr.com/document/spatial-sdk/release-notes/), [Web interaction](https://developer.picoxr.com/document/web/interaction/))

**Portability implication.** For a PICO 4 Ultra target, do not use gaze as the primary channel. Prefer `XR_EXT_hand_interaction`'s **aim pose** as one input source, and compute your own **shoulder-to-hand ray** from 26 joints as fallback/primary when the vendor aim pose is unavailable or low quality. Check the Khronos runtime matrix for exact extension coverage; PICO 4 Ultra is listed as supporting `XR_EXT_hand_tracking`, `XR_EXT_hand_interaction`, `XR_EXT_palm_pose`, but **not** `XR_FB_hand_tracking_aim`, **not** `XR_EXT_hand_tracking_data_source`, and **not** `XR_META_hand_tracking_microgestures`. ([Khronos OpenXR Runtime Extension Support Report](https://github.khronos.org/OpenXR-Inventory/runtime_extension_support.html))

---

### 1.5 Unity XRI 3.x — modular near/far casting, hand samples, gesture gating

- **`NearFarInteractor`** combines near sphere casting and far curve/ray casting in one component, replacing separate `XRDirectInteractor` + `XRRayInteractor` for many hand flows. It has `Far Attach Mode` near/far (object moves to hand vs stays at hit point), select action trigger modes (hold, press-while-hovered, toggle, sticky toggle), `Keep Selected Target Valid`, UGUI interaction, and distance-based velocity scaling on far attach to pull objects to the user. ([Near-Far Interactor 3.4](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.4/manual/near-far-interactor.html))
- **`XR Poke Interactor`** offers explicit `Poke Depth`, `Poke Width`, `Poke Select Width`, `Poke Hover Radius`, `Poke Interaction Offset`, `Keep Selected Target Valid`, `Click UI On Down`; its debug visuals show hover vs select spheres. ([XR Poke Interactor 3.4](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.4/manual/xr-poke-interactor.html))
- **Hands Interaction Demo** uses **Poke Gesture Detector** to mediate between poke and ray-pinch interactions, and **Meta System Gesture Detector** to disable interactions while the system menu palm-pinch is happening. It supports Ray & Pinch UI and Poke UI, two-hand scale/rotate, sockets and throw. ([Hands Interaction Demo 3.4](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.4/manual/samples-hands-interaction-demo.html))
- XRI includes `XR Gaze Interactor` (can fall back to head tracking when eye tracking is absent), `XR Gaze Assistance` for offscreen ray aiming/thrown-object assistance, `XR Hand Skeleton Poke Displacer` to prevent hand meshes penetrating buttons, and an `XR Interaction Group` for mutually exclusive interactors per hand. ([Interactor components 3.4](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.4/manual/interactor-components.html))
- **Portability note:** XRI's hand sample expects `XR Hands` + OpenXR Hand Tracking Subsystem; on PICO it can be driven by XR Hands/OpenXR, but "Meta System Gesture Detector" is Meta-specific and should be replaced by a generic system-gesture capability/pause flag (e.g., Meta `SystemGestureProcessing`).

---

### 1.6 MRTK3 — articulated hands, fuzzy gaze, gaze-pinch and hand menus

- **Hand input:** `ArticulatedHandController` extends XRI's `ActionBasedController` and consumes MRTK's Hands Aggregator; prefabs include poke, grab, far ray, and gaze-pinch interactors. Pose sources (`IPoseSource`) include `InputActionPoseSource`, `PinchPoseSource`, and `PolyfillHandRayPoseSource` (hand ray derived from palm + knuckle positions). ([Hand tracking — MRTK3](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-input/packages/input/hand-tracking))
- **Hand ray:** HoloLens 2 / MRTK hand ray is "shot out from the center of the user's palm" with a donut cursor; MRTK also ships `StabilizedRay`, a **DynamicExpDecay** adaptive exponential filter whose smoothing factor depends on the magnitude of change: `alpha = 0.5^(|new - old| / halfLife)` (closer to 1 for large jumps, giving less lag during fast motion and more stability at rest). ([Point and commit with hands](https://learn.microsoft.com/en-us/windows/mixed-reality/design/point-and-commit), [StabilizedRay API](https://hololabinc.github.io/MixedRealityToolkit-Unity/api/Microsoft.MixedReality.Toolkit.Utilities.StabilizedRay.html))
- **`FuzzyGazeInteractor`** (implements `IGazeInteractor`) extends XRI raycasting with **fuzzy cone casting** and scoring. Tunables: `coneAngle`, `minGazeDistance`/`maxGazeDistance`, weights `distanceWeight`, `angleWeight`, `distanceToCenterWeight`, `angleToCenterWeight`, `precision`, `performAdditionalRaycast`, and `precisionCurve`. `IsHitValid` checks angle/distance; `ScoreHit` combines weighted factors; `GetValidTargets` sorts hits. ([Eye tracking — MRTK3](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-input/packages/input/eye-tracking))
- **Interactor architecture:** MRTK3 builds on XRI with modality interfaces (`IGazeInteractor`, `IPokeInteractor`, `IGrabInteractor`, `IGazePinchInteractor`, `IRayInteractor`, `IHandedInteractor`), variable `Selectedness` on `StatefulInteractable` (useful for analog pinch/press progress), and `InteractorDwellManager` for gaze dwell. ([Interactor architecture](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-overview/architecture/interactors))
- **False-positive lesson:** MRTK's `HandMenu` exposes **"Require Flat Hand"** and **"Use Gaze Activation"** options specifically "to prevent false activation while interacting with other objects." This is the canonical example of **pose gating + confirmation gating** for hand-attached menus. ([Hand menu — MRTK3](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-uxcomponents/packages/uxcomponents/hand-menu))

---

### 1.7 Unreal Engine + OpenXR — engine-neutral tracking, vendor aims, microgestures

- **OpenXR Hand Tracking plugin** provides hand keypoint position/rotation/radius arrays via `Get Motion Controller Data`; hand tracking and controllers use OpenXR **grip** (held object pose) and **aim** (pointing ray pose) motion sources. ([OpenXR Input in Unreal](https://dev.epicgames.com/documentation/en-us/unreal-engine/openxr-input-in-unreal-engine), [OpenXRHandTracking settings](https://dev.epicgames.com/documentation/unreal-engine/API/Plugins/OpenXRHandTracking/UOpenXRHandTrackingSettings))
- **Meta's Unreal integration** exposes `Get Pointer Pose` / `Is Pointer Pose Valid`; the pointer pose encodes ray origin (location) and direction (rotation), derived from system OpenXR hand tracking data and distinct from the physical hand position; docs say use the validity check to avoid stale/invalid aim data. ([Get Pointer Pose](https://developers.meta.com/horizon/documentation/unreal/unreal-blueprints-get-pointer-pose))
- **Microgestures** require UE 5.5+ and Meta XR plugin v77+, exposed through Enhanced Input with Input Actions/Mapping Contexts for Thumb Tap and four swipe directions; gestures complete at the end of the motion. ([Unreal microgestures](https://developers.meta.com/horizon/documentation/unreal/unreal-microgestures))
- When migrating to the native OpenXR backend, Meta requires Epic's OpenXR Hand Tracking plugin, uses **wrist** as default motion source for default hand models, and uses separate **grip** and **aim** motion sources for rendering vs pointing. ([Choosing an OpenXR Backend](https://developers.meta.com/vr/documentation/unreal/unreal-openxr/))

---

### 1.8 WebXR Hand Input — 25 joints, no standard gestures, implementation caveats

- `XRInputSource.hand` is an `XRHand` ordered map of **25 joints** (wrist, thumb 4, and 5 joints each for index/middle/ring/pinky — no separate palm joint). `XRJointPose.radius` gives joint thickness in meters. Requires the `"hand-tracking"` session feature; newest spec adds an optional `handTracking.frequencyHint = "high"`. ([W3C WebXR Hand Input L1](https://www.w3.org/TR/webxr-hand-input-1/), [MDN XRHand](https://developer.mozilla.org/en-US/docs/Web/API/XRHand))
- **All-or-nothing poses per hand:** when any joint is obscured, the UA must either emulate obscured joints or return `null` for **all** joints of that hand. `fillPoses()` returns `allValid=false` and writes `NaN` for missing transforms; `getJointPose()` returns null. ([W3C spec](https://www.w3.org/TR/webxr-hand-input-1/))
- Joint local axes: `-Y` perpendicular to the skin outward from the palm, `-Z` along the bone away from the wrist. ([W3C spec](https://www.w3.org/TR/webxr-hand-input-1/))
- **No standard pinch/grab/aim semantics.** WebXR exposes only joints/radii; apps must build pinch/poke/aim logic. Meta's browser populates `targetRaySpace` for hands with an **emulated pointing ray** matching Horizon Home's hand ray (assumes UI in front of user); PlayCanvas documents that on visionOS the **select** comes from a separate **transient-pointer** ("look and pinch"), while hands remain tracked-pointer sources. ([Meta WebXR Hands](https://developers.meta.com/horizon/documentation/web/webxr-hands), [PlayCanvas Input Sources](https://developer.playcanvas.com/user-manual/xr/input-sources))
- Practical pinch state machine lesson: use **separate enter/exit distances** (e.g., 18 mm start, 26 mm release are teaching defaults, *not* calibrated) and an explicit **tracking-loss timeout** (~100 ms teaching default) that emits **cancel**, not release; never treat a single missing frame as un-pinch; never replace runtime `select` events for ordinary UI clicks if the runtime provides them. ([WebXR pinch state example — Let VR](https://vr.letvr.com/hand-tracking))
- Runtime reality: hand tracking frequency/latency and emulated ray quality are browser/runtime-dependent; capability detection and a controller/pointer fallback are mandatory.

---

### 1.9 OpenXR standards relevant to portable hand input

| Extension | What it standardizes | Key details / portability notes |
|---|---|---|
| `XR_EXT_hand_tracking` | Joint data | **26 joints** including palm; `XrHandJointLocationEXT` has pose + **radius** + per-joint `locationFlags`; `XrHandJointLocationsEXT.isActive`; velocity chain `XrHandJointVelocitiesEXT`. If `isActive=true`, all joints have VALID bits, but individual joints may be untracked (TRACKED bits unset). ([Spec](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_hand_tracking), [joint count](https://registry.khronos.org/OpenXR/specs/1.0/man/html/XR_HAND_JOINT_COUNT_EXT.html), [joint location](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrHandJointLocationEXT.html), [joint locations](https://registry.khronos.org/OpenXR/specs/1.0/man/html/XrHandJointLocationsEXT.html)) |
| `XR_EXT_hand_interaction` | Four action poses on hand profiles | `aim`, `grip`, `pinch_ext`, `poke_ext`; adds `pinch_ext`/`poke_ext` semantic pose identifiers; profile `/interaction_profiles/ext/hand_interaction_ext`. Works for both optical hands and controllers. ([Spec](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_hand_interaction), [Godot hand interaction notes](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html)) |
| `XR_EXT_palm_pose` | `palm_ext` pose | Standard palm pose path on hand profiles; useful for palm-grab, wrist menus, 3D manipulation. ([Spec](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_palm_pose)) |
| `XR_FB_hand_tracking_aim` | System gesture layer | Adds `XrHandTrackingAimStateFB`: `status` flags, `aimPose`, and 4 `pinchStrength*` floats (index/middle/ring/little). Supported on Meta Quest and Android XR; **not listed for PICO 4 Ultra**. ([Spec](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrHandTrackingAimStateFB.html), [Runtime matrix](https://github.khronos.org/OpenXR-Inventory/runtime_extension_support.html)) |
| `XR_EXT_hand_tracking_data_source` | Source of hand joints | `UNOBSTRUCTED` vs `CONTROLLER` data, requested at tracker creation, reported per frame. Lets an app accept controller-derived hand poses. Supported on Meta/SteamVR; **not listed for PICO 4 Ultra**. ([Spec](https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrHandTrackingDataSourceEXT.html)) |
| `XR_META_hand_tracking_microgestures` | Thumb microgestures | Five boolean input paths per hand on `ext/hand_interaction_ext`: `tap_thumb_meta/click`, `swipe_left/right/forward/backward_meta/click`; pulse `true` briefly when recognized, at motion end. Meta Quest only. ([Meta docs](https://developers.meta.com/horizon/documentation/native/android/mobile-openxr-hand-tracking-microgestures)) |
| `XR_EXT_eye_gaze_interaction` | Eye gaze input | Optional; requires eye-tracking hardware + permission. Not usable on PICO 4 Ultra consumer SKU despite runtime matrix listing (matrix is not SKU/consent-aware). ([Spec](https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html#XR_EXT_eye_gaze_interaction)) |

**Canonical aim pose definition.** OpenXR's `aim` pose is designed for out-of-reach interaction; its **orientation is typically stabilized** by the runtime "so that it is suitable to render an aiming ray emerging from the user's hand"; `-Z` is forward. Position typically sits in front of the hand and moves with it. ([OpenXR spec, aim pose](https://registry.khronos.org/OpenXR/specs/1.0/html/xrspec.html#semantic-paths-aim-pose))

**But "stabilized by runtime" is not enough.** Even Meta's own runtime aim pose still exhibits pinch jump on small targets; Meta recommends ISDK stabilization on top. Your portable architecture should treat runtime aim as one candidate source and own the final stabilizer.

---

### 1.10 Cross-platform comparison

| Concern | Apple visionOS | Meta Horizon / ISDK | Android XR | PICO 4 Ultra | Unity XRI 3.x | MRTK3 | OpenXR / WebXR |
|---|---|---|---|---|---|---|---|
| Primary far target | Eye gaze + hover | Hand ray (`HandPointerPose`) | Eye and/or hand (user setting) | Vendor aim pose or shoulder-ray | `NearFarInteractor`/`XRRayInteractor` | `MRTKRayInteractor`, `FuzzyGazeInteractor`, `GazePinchInteractor` | Runtime `aim` pose or app-computed ray |
| Commit | Pinch / tap | Pinch (boolean state) | Pinch | Pinch (`AimIndexPinching` / `pinch_ext`) | Select action | Pinch / air tap | `pinch_ext` value/ready or app logic |
| Direct touch | Direct finger touch (secondary) | `PokeInteractor` index only | Poke / direct | `Poke` / ray-based pinch | `XRPokeInteractor` | `HandJointInteractor` / poke | `poke_ext` pose/value |
| Grab | Pinch-drag, two-hand | `HandGrabInteractor`, `DistanceHandGrabInteractor`, `TouchHandGrab` | Pinch-drag / two-hand scale | XRI / Interaction Pack | `NearFarInteractor`, XR Grab | `ObjectManipulator` + grab interactors | app / vendor |
| Stabilization | System gaze + hover | Filtered pointer pose + ISDK ray stabilization | Runtime aim + app smoothing | Vendor aim + app smoothing | Curve caster + app smoothing | `StabilizedRay`, FuzzyGaze scoring | app-owned |
| No always-on beam | Yes (hover only) | Cursor/hover; beams optional/debug | System UI hover | Cursor/hover | Line visual optional | Cursor prefab | app choice |
| Microgestures | Custom only (system gestures) | Runtime `XR_META_...` product microgestures | Custom (not standard) | Custom (no runtime microgestures) | Custom / sample | Custom | Meta-only extension; WebXR custom |
| Eye tracking | Core input | Optional Pro/Quest Pro; Quest 3 has none | Optional, user-selectable | **None** | Optional `XRGazeInteractor` | `FuzzyGazeInteractor` | `XR_EXT_eye_gaze_interaction` optional |

---

## 2. Aiming and ray stabilization math (especially without eye tracking)

### 2.1 Failure taxonomy and published benchmarks

| Failure | Mechanism | Evidence / benchmark | Mitigation |
|---|---|---|---|
| **Jitter / tremor** | Vision-based joint noise + head micro-motion + hand tremor | 1€ paper: target < **1 mm** mean-to-peak jitter and **< 60 ms** total lag; 40–50 ms is inherent system lag, leaving **10–20 ms** for filtering. | One-Euro angular filter; velocity gate; hold-to-stabilize. |
| **Pinch dip / Heisenberg effect** | Closing thumb+index changes finger pose; HMD/hand tracking shifts ray origin/direction at the exact commit frame | CHI 2020: **30.45%** of pointing errors; correction reduces **25.4%**. 2026 study: Heisenberg = **71.86%** of direct hand ballistic errors, **46.86%** of score-based hand errors. | Pre-pinch damping, pinch-onset aim freeze, target latch, relative drag mapping. |
| **Sticky / trapped ray** | Over-aggressive magnetism or wide hysteresis | Meta: too-sticky target "can trap user intent" and hinder adjacent selection. | Moderate target magnetism; wider *exit* than enter cone only on selected target; switch if better candidate beats current by margin; priority scores. |
| **Depth ambiguity / overlapping targets** | Ray passes through near/far panels; dense colliders | MRTK FuzzyGaze adds distance/angle weights; Meta uses 1 cm equal-distance window + tiebreaker score and "first/best hover". | Score = angular center + distance preference + priority; occlusion-aware nearest valid hit. |
| **Gorilla arm** | Sustained arm elevation above heart / extended reach | Meta: "hands above the heart" turns experience into exercise; Apple: resting hands in lap is preferred. | Lower/lateral UI layout; microgestures; head-coarse/hand-fine fallback; direct touch only for short tasks. |
| **Self-occlusion / tracking loss** | Palm blocks fingers; hand leaves camera FOV; tracking flags flicker | Meta tracking volume excludes thighs/cheek; WebXR all-or-nothing; OpenXR per-joint TRACKED bits. | Palm-camera orientation gating, confidence checks, freeze + cancel timeout, controller fallback. |
| **Hand-ray vs gaze performance gap** | Hand ray is slower on high-ID targets; gaze-assisted techniques have higher throughput | Wagner et al. CHI 2023 (HoloLens 2, 3° targets): throughput **Gaze & Handray 2.09**, **Gaze & Pinch 2.06**, **Gaze & Finger 1.86**, **Handray 1.39**, **HeadCrusher 1.32 bits/s**. At 2 m, Gaze & Pinch beat Handray by **0.83 bits/s**. ([CHI 2023](https://dl.acm.org/doi/fullHtml/10.1145/3544548.3581423)) | On eye-free hardware, compensate with bigger angular targets, cone magnetism, microgesture coarse jumping, and head-assisted coarse pointing. |

Additional evidence:
- **RayCursor (CHI 2019):** filtering the ray reduced error rate "in a drastic way"; a controllable cursor on the ray selecting the nearest target was one of the most efficient visual feedforward techniques. ([CHI 2019](https://dl.acm.org/doi/10.1145/3290605.3300331))
- **Handray redirection (SUI 2024):** RayToTarget and gaze-assisted RayToGaze both significantly improved over classic handray; RayToGaze performance degraded at greater depth. ([SUI 2024](https://dl.acm.org/doi/10.1145/3677386.3682080))
- **Unassisted hand raycast (MobileHCI 2026):** raw hand raycast was slower, higher workload and lower SUS; authors recommend damping/smoothing, endpoint snapping/magnetic funnels, or alternative visuals; do not use unassisted hand raycast as default where gaze is available. ([Schmitz et al. 2026 PDF](https://mschmitz.org/publications/schmitz-mobileHCI26-pinchy.pdf))
- **Mobile AR study (2025):** walking sharply degrades all pointing modalities; design for motion resilience (larger targets, cursor velocity limits). ([ScienceDirect 2025](https://www.sciencedirect.com/science/article/abs/pii/S1071581925001545))
- **Fitts meta-analysis (CHI 2025):** across 3D XR selection tasks, mean selection time ≈ **1.25 s**, error ≈ **11.95%**, throughput ≈ **3.25 bits/s**, with large variance by feedback/ID. ([CHI 2025](https://dl.acm.org/doi/10.1145/3706598.3713623))

### 2.2 Ray origin and orientation models

Let `H` be HMD pose, `R_yaw(H)` head yaw-only rotation, `p_w` wrist position, `p_palm` palm joint, `R_hand` hand orientation, `f_palm` palm forward, `p_idx` index fingertip, `d_idx` index distal bone direction. All positions in tracking space.

#### A. Vendor / runtime pointer pose (Meta `PointerPose`, PICO `aimRayPose`, OpenXR `aim`)
- Origin is typically **near the wrist root** (Meta docs), not the visual pinch point or fingertip. Direction is runtime-filtered and designed to be stable; may include body/shoulder heuristics and pinch compensation.
- **Use when valid:** `IsPointerPoseValid` / `AimRayValid` / `aim` pose validity. Do not render or hit-test if invalid.
- **Pros:** consistent with system UIs, lowest engineering cost, tuned per runtime. **Cons:** opaque, vendor-specific; known to still show pinch jitter on small targets (hence Meta's ISDK stabilizer); PICO 4 Ultra does not expose `XR_FB_hand_tracking_aim` via OpenXR (use `XR_EXT_hand_interaction` aim or native aim state).
- **PICO 4 Ultra note:** vendor aim pose through `XR_EXT_hand_interaction` is the first choice; keep a computed fallback because `aim` validity/quality can lag or fail near FOV edges.

#### B. Shoulder-to-hand ray (recommended portable eye-free primary)
Meta's raycasting guidance recommends a "secondary body position, like a shoulder or hip point of origin, to stabilize the ray and minimize natural hand tremors"; research implementations use the midpoint of estimated shoulder and wrist/hand through the hand. ([Ray casting BP](https://developers.meta.com/horizon/design/raycasting_bp), [DOF-Separation ISMAR 2025](https://qiushi-zhou.github.io/PDF/ISMAR-2025-Manipulation.pdf))

Estimate shoulder from head pose:
```
S = H_pos + R_yaw(H_rot) * (side * 0.18, -0.24, -0.03)   // side = +1 right, -1 left, meters
P = lerp(p_wrist, p_palm, 0.7)                          // hand body point
u = normalize(P - S)                                    // body-to-hand direction
d_shoulder = normalize((1 - λ) * u + λ * (R_hand * f_palm))   // λ ≈ 0.0–0.35
O = p_wrist + d_shoulder * 0.08                         // origin near wrist/palm
```
- **λ = 0:** pure shoulder-through-hand ray — most stable against wrist rotation/roll; user aims by moving the hand/arm in space. This matches the finding that MRTK's Handray "direction is controlled by moving the hand in relation to the body; rotation of the hand does not influence direction" in Wagner et al. ([CHI 2023](https://dl.acm.org/doi/fullHtml/10.1145/3544548.3581423)).
- **λ ≈ 0.25–0.5:** hybrid between body ray and palm ray; more responsive to wrist aim but amplifies roll-induced wobble. Good for 3D object placement, worse for dense 2D UI.
- **Body-point placement:** shoulder estimate should be fixed to the torso frame (or a slowly-updated yaw-only frame), not to the instantaneous head rotation, otherwise head micro-motion couples directly into the ray. Use head yaw for shoulder estimation only, smoothed over 0.5–1 s.

#### C. Wrist/palm ray
```
d_palm = normalize(R_hand * f_palm)     // palm -Z or +Z depending on convention
O = p_palm
```
- **Pros:** intuitive as a "flashlight" in the hand; maps naturally to wrist rotation. **Cons:** wrist roll/yaw noise couples into aim; turning the hand to pinch can roll/yaw the ray (classic Heisenberg); index-finger curl during pinch can perturb the wrist estimate. Good for direct pointing gesture or large 3D targets, not for 20–40 px UI in a 2–3 m panel.

#### D. Index-finger ray
```
d_index = normalize(p_index_tip - p_index_mcp)  // or distal bone -Z
O = p_index_mcp or p_index_tip
```
- **Pros:** natural "point" metaphor; useful for direct poking when finger is extended; high precision when hand is stable. **Cons:** most sensitive to finger flexion/self-occlusion; during pinch, index tip moves substantially toward thumb, so the ray jumps. **Never use the index-tip ray as the persistent far-selection ray while pinch is the commit gesture.** Use index tip for **poke** hit-testing only.

#### E. Head-gaze + hand micro-adjustment ("MAGIC" / T2IRay / Gaze-Hand Alignment)
No eye tracking, but the HMD provides a head ray. Two viable patterns:
1. **MAGIC-style coarse/fine:** head ray positions a cursor/region coarsely; hand micro-adjusts cursor within a bounded cone (e.g., residual ±12–18°); pinch confirms. Classic MAGIC pointing warps cursor to gaze on a deliberate trigger, then manual input refines; it reduced hand movement and fatigue. ([Zhai et al. CHI 1999](https://dl.acm.org/doi/10.1145/302979.303053))
2. **T2IRay (CHI 2025):** head ray defines the interaction region / range; thumb position relative to the thumb-index plane maps to an absolute point on a virtual plane (2 m ahead, 1.67 m × 1.67 m ≈ 80°; authors recommend coverage ≤ 60°, with head engagement within ≤ 48°). Mapping from finger to plane: `±5 cm` horizontal, `±2 cm` vertical input mapped to the plane; linear mapping gave **1 cm finger → 33.4 cm at 2 m**; logistic transfer was preferred for accuracy/fatigue/overall. Head rotation extends range while finger movement controls the cursor inside the FoV. ([T2IRay CHI 2025](https://dl.acm.org/doi/10.1145/3706598.3713442), [PDF](https://t2iray.hcitech.org/static/pdfs/T2IRay.pdf))
3. **Gaze-Hand Alignment (GHA):** gaze (or head ray on eye-free hardware) pre-selects the target; the manual cursor must align with the gaze target to trigger. In CHI 2023, Gaze & Handray achieved the highest throughput and was most preferred; the manual alignment acts as a confirmation gating mechanism and reduces accidental selection. ([CHI 2023](https://dl.acm.org/doi/fullHtml/10.1145/3544548.3581423))

**Caution:** Meta explicitly warns against combining gaze and ray as **simultaneous** targeting modes when eye tracking is available; the two compete for intent. On eye-free hardware, head-coarse/hand-fine must be an **explicit, gated mode** (toggle or auto with hysteresis), not two live cursors. ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices))

#### Origin/orientation selection matrix

| Model | Stability | Precision | Fatigue | Best use on eye-free hardware |
|---|---|---|---|---|
| Vendor pointer pose | High (filtered) | Medium | Low–medium | Default far UI ray; always add pinch-onset freeze |
| Shoulder-to-hand ray | High | Medium–high with filtering | Medium | Primary portable far ray; 2D panels, menus, small targets |
| Palm/wrist ray | Medium | Medium | Medium | Large 3D objects, flashlight selection, short sessions |
| Index-finger ray | Low during pinch | High when extended | Medium | Poke only; do not commit pinch on it |
| Head ray alone | High | Low for small/dense targets | Low (neck) | Fallback/coarse targeting, accessibility; never primary for dense UI unless nothing else |
| Head-coarse + hand-fine (MAGIC/T2IRay) | High | High (bounded cone) | Low | **Best long-session eye-free productivity candidate**; gated mode |

---

### 2.3 Solving "pinch dip" / Heisenberg: a concrete onset-freeze state machine

**Why it happens.** The same hand both aims and commits. Closing thumb/index moves the wrist/fingers slightly, and vision-based tracking re-solves the hand pose; the ray origin/direction shifts at the exact frame of commit. Meta names it the "jitter problem"; the 2026 study shows hand input is *more* susceptible than controllers because minor head/camera motion also perturbs vision-based hand pose. ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices), [2026 Heisenberg study](https://cislab.hkust-gz.edu.cn/media/documents/Direct_vs__Score_based_crc.pdf))

**Prior art / patents.**
- **HTC US 11,810,242 B2:** "in response to determining that the hand gesture is the pinch gesture, locking the specific raycast during the pinch gesture." ([Patent](https://patents.google.com/patent/US11810242B2/en))
- **Snap US 2026/0072520 A1 "Pinch jump suppression in extended reality":** estimates a **pinch intention intensity** from fingertip distance and/or relative fingertip velocity; when intensity crosses an **enter pinching state** threshold, it activates a raycast-cursor filter on origin and direction; an **exit pinching state** threshold lower than the enter threshold gives asymmetric hysteresis; after release, the filter blends back to unfiltered over time to avoid a jump. ([USPTO PDF](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/20260072520))
- **Apple US 2025/0208701 A1 "User interface element stability":** determines a stabilization property from hand movement (pinch-centroid angular speed/translation) **and** head movement, and repositions UI using hand 3D position, reference position, and that stabilization property. ([Justia](https://patents.justia.com/patent/20250208701))
- **T2IRay (CHI 2025):** explicitly identifies ray fluctuation during thumb-click landing/release and recommends **hysteresis buffers / buffer duration** and delta-based real-time movement correction for robust thumb-click. ([T2IRay](https://dl.acm.org/doi/10.1145/3706598.3713442))
- **Gaze+Pinch design principles (2024):** "Hand tracking systems can make sure not to disengage the target from the control of a pinch gesture if just briefly undetected, to keep dragging robust and avoid object loss." ([Lancaster PDF](https://eprints.lancs.ac.uk/id/eprint/223408/1/CGA_24_Design_Principles_2_.pdf))

**Recommended algorithm (novel synthesis, grounded in the above):**

State per hand: `IDLE → HOVER → PRE_PINCH → PINCH_LATCHED → PINCH_HOLD → RELEASE_BLEND → HOVER`.

Inputs each frame at 60–90 Hz:
- filtered ray direction `d_t` (unit) and origin `o_t`;
- filtered angular velocity `ω_t` (rad/s);
- pinch gap `g_t` (physical distance in m, or runtime pinch strength `s_t`);
- closing speed `v_close,t = -dg/dt` (positive when fingers approach);
- target candidate list and current hovered target `T_hover`.

**1. Pinch intention intensity** (0..1):
```
p_t = w_d * clamp((g_pre - g_t) / (g_pre - g_on), 0, 1)
    + w_v * clamp(v_close,t / v_ref, 0, 1)
```
Starting values: `g_on = 0.016 m`, `g_off = 0.030 m` (Meta grab spec), `g_pre = 0.040–0.045 m` (pre-pinch onset), `v_ref = 0.20–0.30 m/s`, `w_d = 0.7`, `w_v = 0.3`. If using normalized pinch strength from runtime: `p = s_t` plus a velocity term.

**2. Anticipation damping (PRE_PINCH).** When `p_t ≥ p_pre` (e.g., **0.35–0.45**) and pinch is not yet active:
- start reducing ray tracking gain from 1 to a small floor `g_hold` over `T_damp ≈ 40–60 ms`;
- compute a one-shot **commit direction** from a short history buffer:
```
d_pred = normalize(d_t + ω̇_t * Δ_commit)       // clamp angular correction to ≤ 2–3°
d_commit = slerp(d_t, d_pred, 0.5)             // low-pass predictive hold
```
- lock `d_commit` when pinch enters `PINCH_LATCHED`. Do **not** update `d_commit` during the click hold unless the user performs an explicit "re-aim" gesture (see below).

**3. Target latch at pinch rising edge.**
- On the rising edge `PINCH_LATCHED`: latch `T_hover` (the target being hovered at the last stable frame) and the hit point at that instant. If no hover target, latch the direction itself.
- Commit click on **rising edge** (press-on-pinch) only after debounce (`25–35 ms`); release fires `SelectExit` unless a drag threshold was exceeded. This avoids "no target" when release happens off-target due to hand drift.
- If your product semantics are "click on release", check that the release still occurs on the same target; otherwise cancel. Press-on-pinch + latch is more robust for eye-free UI.

**4. Dragging and manipulation.** For drag/scroll, **do not raycast to a new hit every frame** and move the object to the new hit point. Instead map hand translation delta relative to pinch onset:
```
Δp = p_pinch_centroid(t) - p_pinch_centroid(t0)
object.pos = object.pos_at_latch + R_latch * Δp * k_gain
```
This decouples object motion from ray-target jitter and keeps the grabbed point under the fingers. For far rays, use the ray-plane intersection at the latched depth plane (or a drag surface) with the frozen `d_commit` until deliberate re-aim. This mirrors ISDK/MRTK attach-point semantics and avoids "object slipping off ray".

**5. Release blend.** When pinch releases (`g_t > g_off` or `p_t < p_exit`):
- keep the ray frozen for a short hold (`40–80 ms`) to avoid a visible snap;
- blend filter gain from `g_hold` to 1 over `T_release ≈ 80–120 ms` (exponential or slerp);
- clear the target latch only after blend or immediately if a new hover target is stable.

**6. Escape hatch ("re-aim while pinching").** For continuous manipulation where the user genuinely needs to move the aim while holding pinch (e.g., painting a ray at a distance), allow re-aim only when:
- angular speed exceeds `ω_reaim` for `> 120 ms` (deliberate sweep), or
- the user releases and re-pinches, or
- a secondary modifier (controller trigger / microgesture) is held.
Blend back to live `d_t` with the normal filter over 100 ms; do not hard-switch. This preserves click stability while not trapping long drags.

**7. Freeze on tracking loss.** If hand/aim validity drops:
- keep `d_commit` and latched target frozen for `T_loss_grace = 100–150 ms`;
- do not update hover, drag delta, or emit release edges;
- if still invalid after grace: emit `cancel` (not `click`), release latch, clear drag delta; when tracking returns, require 2 consecutive valid frames + pose re-arm (e.g., pinch must be open) before accepting a new rising edge.

**Expected effect (directional, not a product guarantee).** Patents and papers report reduction in pinch-induced errors (e.g., 25.4% from a correction function in CHI 2020; strong error reduction from ray filtering in RayCursor). Measure on-device: angular ray deviation at pinch onset (target < 1.5–2.5° at commit), selection error rate, and time-to-select.

---

### 2.4 Filtering math: One-Euro, dual-cutoff, and rotation

#### One-Euro filter (Casiez, Roussel, Vogel, CHI 2012)
The canonical adaptive low-pass filter balances jitter at low speed against lag at high speed:
```
T_e = t_i - t_{i-1}
τ = 1 / (2π f_c)
α = 1 / (1 + τ / T_e)
f_c = f_cmin + β * |x̂'_i|
x̂_i = α x_i + (1 - α) x̂_{i-1}
```
The derivative `x'_i = (x_i - x̂_{i-1}) / T_e` is itself low-pass filtered at fixed `f_cd = 1 Hz` before computing `f_c`. Tuning procedure from the authors: set `β=0`, start `f_cmin = 1 Hz`, hold the body part still and lower `f_cmin` until jitter is acceptable; then move quickly and increase `β` (start 0.001 or 0.0001, scale by 10×) until high-speed lag is acceptable. In their comparison with a reference jitter level, `f_cmin=1 Hz, β=0.007` made lag "almost imperceptible" while preserving stationary jitter reduction. ([1€ filter page](https://gery.casiez.net/1euro), [CHI 2012 paper](https://dl.acm.org/doi/10.1145/2207676.2208639), [PDF](https://gery.casiez.net/publications/CHI2012-casiez.pdf))

**Applying to ray direction.** Do not filter quaternion components independently. Two robust options:

1. **Yaw/pitch in the ray's stable frame** (recommended for shoulder-ray):
   - express `d_t` in a torso-yaw-aligned frame; `yaw = atan2(d.x, -d.z)`, `pitch = asin(d.y)`;
   - apply One-Euro separately to yaw and pitch (radians), with `f_cmin` in Hz and `β_ω` in **Hz per (rad/s)**;
   - reconstruct `d = (sin yaw cos pitch, sin pitch, -cos yaw cos pitch)`.
   - Because `x` is in radians, `x'` is rad/s, so `β_ω` is Hz/(rad/s). A reasonable starting grid: `f_cmin = 1.0–2.0 Hz`, `β_ω = 0.05–0.15 Hz/(rad/s)` for head-stable shoulder rays; lower `f_cmin` (0.8–1.2 Hz) for precise hovering; raise `β_ω` if fast hand sweeps feel sluggish. Tune with the two-step procedure, not by copying numbers across devices.
2. **Adaptive quaternion/slerp:** compute angular velocity `ω = angle(d_t, d̂_{t-1}) / Δt`, set `f_c = f_cmin + β_ω ω`, `α = 1/(1+τ/T_e)`, then `d̂_t = normalize(lerp(d̂_{t-1}, d_t, α))`. This is exact sphere interpolation for small steps and cheaper than trig.

**Dual-cutoff / two-speed schedule.** Use two regimes, with smooth blending so there is no visible kink:
```
hover / slow aiming (ω < 0.15 rad/s):   f_lo = 0.8–1.5 Hz  (strong stabilization)
fast sweeping      (ω > 0.8 rad/s):     f_hi = 4–8 Hz      (low lag)
f_c = lerp(f_lo, f_hi, smoothstep(0.15, 0.8, ω)) + β_extra * ω
```
Equivalently, use One-Euro for the base and add a **velocity gate**: if angular speed is above a threshold for 2 consecutive frames, temporarily raise `f_cmin` and `β` to cut lag; when below threshold, drop back. Do not filter the pinch-state thresholds with the same heavy filter; use raw-but-debounced distances for gesture onset and filtered direction for aim.

**Stabilization with a "stillness freeze" (learned from precision input work).** When smoothed angular speed < `ω_freeze` (e.g., 0.05–0.08 rad/s) for 150–250 ms, reduce tracking gain smoothly toward `g_park ≈ 0.05–0.15`; release instantly when angular speed > `ω_release` (e.g., 0.12–0.2 rad/s). This makes a hovering reticle park on a target instead of drifting pixel-by-pixel — analogous to Apple's stabilization patent using head/hand movement and to "stillness-freeze" systems. Keep a hysteresis band between park and release thresholds. ([Apple patent](https://patents.justia.com/patent/20250208701))

**Latency budget.** 1€ authors target **< 60 ms** end-to-end lag including 40–50 ms inherent pipeline; hand tracking at 30 Hz adds 33 ms sample period alone, 60 Hz adds 16.7 ms, 90 Hz adds 11.1 ms. PICO 4 Ultra's 60 Hz high-frequency hand tracking therefore matters: prefer 60 Hz over 30 Hz for pointing. Apple's visionOS 2 display-rate and prediction APIs illustrate the same lever: reduce sample latency or predict forward. ([PICO SDK](https://github.com/Pico-Developer/PICO-Unity-OpenXR-SDK), [WWDC24 10100](https://developer.apple.com/videos/play/wwdc2024/10100/))

**Dynamic exponential decay (MRTK alternative).** MRTK's `StabilizedRay` uses `alpha = 0.5^(|new - old| / halfLife)`, which is cheap and adapts to change magnitude: large changes get high alpha (low lag), small changes get low alpha (high stability). It is a good fallback if One-Euro tuning is too complex, but it lacks an explicit speed estimate and is parameterized in distance units (for direction vectors, use angular change). ([MRTK StabilizedRay](https://hololabinc.github.io/MixedRealityToolkit-Unity/api/Microsoft.MixedReality.Toolkit.Utilities.StabilizedRay.html))

---

### 2.5 Target disambiguation, conic selection and magnetism

#### Candidate model
For each visible interactable `i`, cast the filtered ray (or cone) and compute:
- angular offset `θ_i` between ray and vector to the target's **center** (or closest point on its visible surface);
- ray-hit angle `φ_i` between ray and surface normal (for grazing hits);
- hit distance `d_i`;
- target priority `P_i` (CTA = high, background panel = low, overlay buttons > scroll panel);
- occlusion/visibility flag (reject if another opaque collider is closer by more than ~1 cm and has higher/equal priority);
- preferred depth `d_focus` (e.g., the active panel depth, or last latched depth).

Generalized score (inspired by MRTK FuzzyGaze weights and Meta's tiebreak/priority):
```
score_i = w_c * (1 - θ_i / θ_cone)^p
        + w_d * (1 - |d_i - d_focus| / d_span)^q
        + w_s * (1 - φ_i / φ_max)
        + w_p * P_i
```
gated by `θ_i ≤ θ_cone`, `d_min ≤ d_i ≤ d_max`, `visible_i = true`. Weights are tunable; MRTK's exposed weights (`angleWeight`, `distanceWeight`, `distanceToCenterWeight`, `angleToCenterWeight`, `precisionCurve`) are a proven starting schema. ([MRTK eye tracking](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-input/packages/input/eye-tracking))

#### Hysteretic selection (anti-flicker, anti-sticky)
Use separate enter/exit thresholds per **current** target:
```
Enter:  θ_new ≤ θ_enter  AND  score_new ≥ S_enter
Keep:   θ_cur ≤ θ_exit   AND  score_cur ≥ S_exit         (θ_exit > θ_enter, S_exit < S_enter)
Switch: score_new > score_cur * (1 + margin)  AND θ_new ≤ θ_enter_out
        AND held for T_switch (e.g., 60–120 ms)
```
- `θ_enter` ≈ **1.5–2.5°** for small buttons at 1–2 m; `θ_exit` ≈ **2.5–4°** or 1.3–1.6× enter. On a 2 m panel, 2° ≈ **7 cm**; on a 1 m panel ≈ **3.5 cm**. Size the cone relative to the target radius + margin rather than fixed degrees: `θ_enter_i ≈ atan((r_i + margin)/d_i)`.
- **Detection delay** (Meta's `DistantCandidateComputer`) of **60–120 ms** suppresses transient hits while sweeping; use longer delay for dense panels, shorter for large spaced buttons.
- **Equal-distance window:** treat hits within **1 cm** along the ray as equal distance and break ties by per-interactable priority score (Meta public spec). ([Raycasting specs](https://developers.meta.com/horizon/design/raycasting_specs))
- **Captured target while pinching:** once pinch latches, target switching is disabled until release or deliberate re-aim, even if the ray drifts off by a few degrees. Optionally allow release-cancel if the ray leaves a large "cancel cone" (e.g., 2× exit cone).
- **Visual feedback:** hover highlight on the **object**, cursor at the hit point, cursor size constant angular size / interpolated with pinch strength, press/release transitions 0.08–0.1 s, hover 0.3 s, removal fade 0.5 s. ([Raycasting specs](https://developers.meta.com/horizon/design/raycasting_specs))

#### Target magnetism
- Apply angular attraction only to **eligible 3D objects** (not dense 2D UI grids); cap pull to a small angular limit (e.g., 1–3° at 2 m) and blend it out smoothly near the cone edge.
- Meta: "For targeting distant virtual objects (not UIs), implement magnetism to make targeting simpler and more satisfying"; "use stronger magnetism on a primary CTA, and lighter magnetism when the panel sits among other interactable objects"; avoid trapping intent. ([Ray casting BP](https://developers.meta.com/horizon/design/raycasting_bp), [Hands UI BP](https://developers.meta.com/horizon/design/hands-ui-best-practices))
- For UI, prefer **invisible hit slop + generous angular sizing + hysteretic cone** over visible cursor snapping. Meta recommends 60×60 dp primary, 48×48 dp minimum, and invisible slop for icons. Apple's 60 pt (~2.5°) is the same idea in angular terms. ([Inputs and hit targets](https://developers.meta.com/horizon/design/styles_inputs_hit_targets), [Apple WWDC25 303](https://developer.apple.com/videos/play/wwdc2025/303/))
- **Panel layout:** default panel distance for hand ray around **1.2–2.0 m**, within the comfortable **0.8–3 m** band, with content below eye level and frequent controls in the lower half. Keep angular size constant when moving panels in depth. ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices), [Indirect interaction BP](https://developers.meta.com/horizon/design/indirect_interactions_bp))

---

### 2.6 Separating aiming, pointing/poking, pinching and gripping

The cleanest design is a **single per-hand mode resolver** with mutually exclusive predicates, latching, debounce, and dropout handling. Do not let separate subsystems independently emit clicks from overlapping poses.

#### Predicates (computed per frame, after validity gating)

| Predicate | Definition (start here, tune on device) | Notes |
|---|---|---|
| `valid` | Hand tracked + required joints valid + aim pose valid; confidence not Low | WebXR all-or-nothing; OpenXR `isActive` + per-joint TRACKED bits; PICO `locationStatus`; Meta `IsTracked`/`IsPointerPoseValid` + finger confidence. |
| `palm_visible` | `dot(n_palm, unit(H_pos - p_palm)) ≥ c_min` (e.g., 0.2–0.4) | Palm facing headset cameras gives best tracking; fail gracefully when self-occluded. |
| `pinch_raw` | `g_t ≤ g_on` (one-shot) and `g_t ≥ g_off` (release) | Meta: 16 mm on, 30 mm max off, 20 mm offset above min; scale by hand size `k = palm_width / 80 mm` within safe limits. |
| `pinch_state` | Hysteretic state machine on `pinch_raw` with **25–35 ms debounce** and min hold `60–80 ms` | Emits `start` only on rising edge; `end` only on falling edge; `cancel` on loss. |
| `index_extended` | Curl(index) < 0.35 and index tip-to-MCP distance > 1.25× palm width proxy | For poke and "point" aesthetic; do **not** require this for far ray hover, or the ray will flicker as fingers relax. |
| `poke_active` | Index tip sphere intersects surface patch and 2-frame segment crosses surface along normal, or depth below `d_poke_enter` | Meta PokeInteractor: two consecutive frames crossing in surface-normal direction; index only. |
| `palm_grab` | Weighted finger curl ≥ 0.90 (enter), ≤ 0.85 (release), held 30–50 ms for debounce | Meta palm grab thresholds; suppress pinch selection while palm grab is latched. |
| `microgesture_allowed` | Hand in neutral/relaxed posture, not aiming/dragging/grabbing, not in system gesture | Meta gating; microgesture detector idle class must win. |

#### Priority / exclusion rules
1. **Validity gate first.** If `!valid`: enter `TRACKING_LOST`; freeze/cancel per §2.3; suppress all edges.
2. **System gesture mask.** If runtime reports system gesture active (Meta `SystemGestureProcessing`, PICO system menu/home, Android XR system navigation palm-pinch hold), suspend app gesture processing and show a passive indicator; do not emit selection on the closing frame. ([Meta native docs](https://developers.meta.com/horizon/documentation/native/android/mobile-hand-tracking/), [Android XR foundations](https://developer.android.com/design/ui/xr/guides/foundations))
3. **Latched manipulation wins.** If a drag/grab is active, keep it latched until release/cancel; do not start a new poke/pinch/microgesture.
4. **`palm_grab` excludes pinch-select.** If palm grab latched, suppress pinch rising edges until grab ends and hand reopens. Otherwise closing the fingers for a palm grab triggers a fake pinch click.
5. **`poke_active` and `pinch_state` are mutually exclusive for selection.** When poking, ignore pinch edges; when pinch latched, ignore pokes. To start a pinch in front of a poke surface, require pinch gap < `g_on` while index tip is **not** within poke depth (or require index extended and moved > 2–3 cm off the surface). To poke while pinch-closed, require pinch to have been open for > 100 ms.
6. **Aim/hover is background, not an exclusive mode.** Ray hover can remain live while open-hand; it stops updating only during pinch latch and poke contact, and is hidden/frozen on loss.
7. **Microgestures only from idle/neutral.** Disable while ray is actively used for hover? Meta recommends against combining microgestures with hand-ray targeting; at minimum require no active hover/pinch/poke/grab and a neutral hand posture. On a microgesture rising edge, suppress selection pinch for the same hand for ~80 ms to avoid crosstalk (thumb tap can graze index tip).
8. **Rising-edge activation only.** Event dispatcher emits `SelectStart` on `pinch_state` false→true or `poke_state` false→true (never per frame). `SelectEnd` on true→false, `SelectCancel` on dropout/system gesture/mode preemption. Debounce all edges (`25–35 ms`; Meta finger thresholds use `22.2 ms`). ([Meta pose detection](https://developers.meta.com/horizon/documentation/unity/unity-isdk-hand-pose-detection))
9. **One global active pointer per hand; left/right separated.** Never share a single `isGripActive`/`isPinching` global across hands/controllers; each hand owns its state and action target.

#### Pseudocode skeleton
```text
onFrame(hand):
  if !sampleValid(hand) or systemGestureActive():
      if state != LOST: emitCancelIfActive(); state = LOST; lostSince = now
      return
  if state == LOST:
      if stableFrames >= 2 and !pinchRawClosed and !palmGrabClosed:
          state = IDLE; rearm = true
      return
  updateFeatures(hand)          // g, v_close, curls, palm normal, index extension
  updateAim(hand)               // shoulder ray / vendor aim + One-Euro + stillness park
  if activeManipulation:
      updateManipulationDelta(); if releaseOrCancel(): endManipulation(); rearm
      return
  if grabRisingEdge():
      latchGrab(); return
  if state == PINCH_LATCHED:
      if pinchExit(): scheduleReleaseBlend(); emitSelectEndOnce()
      else: keepCommitDirectionAndTarget()
      return
  poke = detectPoke2Frame()
  if poke and !pinchLatched:
      emitPokeDownOnce(); state = POKE; return
  if pinchRisingEdge() and !pokeActive:
      latchTargetAndCommitDirection(); emitSelectStartOnce(); state = PINCH_LATCHED; return
  if microgestureAllowed():
      g = microClassifier.update(features)
      if g != NONE: emitMicrogestureOnce(g); suppressPinchFor(80ms)
  updateHoverFromFilteredRay()
```

#### Tracking dropout policy matrix

| Situation | Hover/aim | Active click | Active drag/grab |
|---|---|---|---|
| 1–3 missing frames / invalid pose (< 50 ms) | Freeze cursor; keep last target; no new hover | Hold latch; no release | Hold target and last valid delta; no motion |
| Brief loss 50–120 ms | Freeze; show subtle "tracking" indicator | Hold latch; grace timer runs | Hold target; grace timer runs |
| Loss > 100–150 ms | Clear hover; hide cursor; cancel | **Cancel**, do not click | **Cancel**, restore object to pre-drag or leave at last valid pose per product rule; notify |
| Reacquire | Require 2 valid frames + aim valid; resume filter smoothly from current pose | Require hand reopened (no pinch) before next select | Reacquire does not resume drag; user must re-grab |

Do not emit `SelectEnd`/`click` solely due to tracking loss; use `cancel` and log it. For drawing, cancel the stroke instead of ending it as if intentional (WebXR pinch example uses `cancel`; Gaze+Pinch principles explicitly recommend holding brief dropouts to avoid dropping objects).

---

## 3. Microgestures and lightweight ML gesture recognition

### 3.1 Low-fatigue lap/desk microgestures

**Why microgestures.** Hand-ray interaction requires holding the arm up and steady, which Meta calls fatiguing; even the microgesture product page warns "Holding the hand up to raycast and use microgestures is fatiguing." Microgestures performed with the hand resting near the lap/desk keep the arm and shoulder relaxed; STMG notes the hand can stay stationary and only thumb/index move, making them suited to long productivity/browsing sessions. ([Microgestures design](https://developers.meta.com/horizon/design/design-microgestures), [STMG CHI 2024](https://dl.acm.org/doi/10.1145/3613904.3642702))

**Anatomy of the "lap/desk neutral".**
- Forearm supported by lap/desk or close to body (elbows near hips); hand in a loose semi-fist, palm roughly sideways/facing the opposite hand, thumb resting against or just above the radial side of the index finger's middle phalanx.
- The index side acts as a **pseudo-touch surface**: the thumb gets self-haptic feedback from touching it, providing confirm feedback without hardware. ([Microgestures design](https://developers.meta.com/horizon/design/design-microgestures), [STMG](https://dl.acm.org/doi/10.1145/3613904.3642702))
- Keep hand within headset camera tracking volume: on PICO 4 Ultra, very low lap positions may fall outside FOV; a desk-rest hand at ~0.3–0.5 m height slightly forward is safer than hands on thighs. Meta explicitly notes hands resting by thighs are outside the tracking volume. ([Limitations & Mitigations](https://developers.meta.com/horizon/design/hands-limitations-mitigations))

**Catalog of candidate microgestures and evidence.**

| Microgesture | Motion | Fatigue / comfort evidence | Detection notes | Recommended product role |
|---|---|---|---|---|
| **Thumb tap on index side** | Thumb briefly touches radial side of index middle segment, lifts | Comfortable, index is most preferred digit; index/middle tip-pinch tap gestures rated most comfortable in UIST 2023 study (12 microgestures with comfort CI > 5; ring/pinky and swipes lower). ([UIST 2023](https://dl.acm.org/doi/fullHtml/10.1145/3586183.3606713)) | Detect contact + lift; STMG found modeling full tap (contact+lift) more robust than contact-only; **don't trigger on touch-down** to avoid accidental activation when resting thumb. Tap F1 90.8% vs 95.1% overall. | **Contextual action** (toggle panel, menu, confirm secondary action). Meta explicitly forbids thumb-tap as primary selection. |
| **Thumb double-tap** | Two quick taps | Same as tap; requires timing discrimination | Reject if interval too long/short; debounce; may be confused with tap+tap; use only if needed | Optional shortcut (e.g., "open quick actions", "snap") |
| **Thumb swipe on index side (4-way)** | Slide along index, lift | T2IRay notes thumb/index area is among the most comfortable; swipes are less comfortable than taps and repeated fast swipes fatigue. Meta: moderate pace, pauses. | Require ≥ **2 cm** travel (STMG), moderate speed, lift at end; detect at end of gesture (discrete pulse). | **Paging, snap-turn, teleport, shortcuts**; not continuous scroll under current Meta design rules. |
| **Index-tap / pinch (thumb tip ↔ index tip)** | Thumb + index tips touch | Most reliable; palm facing cameras, other fingers relaxed | Runtime pinch state or 16/30 mm hysteresis; continuous while held | **Primary selection + hold + drag + scroll-with-hold** |
| **Wrist flick** | Small yaw/pitch wrist rotation | Uses wrist/forearm; okay short-term, less "restful" | Can be detected from palm/wrist angular velocity; high false-positive risk when gesturing/talking | Secondary mode switch / next-page; gate to neutral hand, not while aiming |
| **Finger rub / thumb rub** | Thumb rubs index/middle side back-and-forth | Very low amplitude; can be socially discreet | Small optical motion, hard to distinguish from jitter; needs temporal ML and personalization | Research/experimental; avoid for v1 |
| **Palm menu** | Turn palm toward face to reveal hand-attached menu, then tap/pinch | Comfortable short interaction; holding palm up can fatigue; conflicts with system palm-pinch | Requires flat-hand pose + dwell/proximity; MRTK `HandMenu` offers **Require Flat Hand** and **Use Gaze Activation** to prevent false activation | Secondary radial menu, gated by flat-hand + proximity/dwell; not always-on |
| **Thumb-to-index continuous pointing (T2IRay)** | Thumb position in thumb-index plane maps to ray intersection | Fixed hand/semi-fist; intended for low-fatigue; sitting study only | Absolute mapping, not contact; needs head engagement for range; controlled by local coordinate system | Eye-free far pointing on PICO 4 Ultra; see §2.2E |

**Product rules distilled.**
- **One primary selection gesture only:** index-tap/pinch. It is continuous, reliable, and taught across platforms. Do not overload thumb-tap with selection. ([Meta microgestures](https://developers.meta.com/horizon/design/design-microgestures))
- **Small, distinct vocabulary:** Meta recommends a small number of simple gestures/poses, visual instructions, and gating by proximity/hover to avoid accidental activation. ([Gesture Design](https://developers.meta.com/horizon/design/hands-gesture-design))
- **Swipes are discrete:** each swipe yields one command at motion end; paging moves one page/snap-turn per swipe. Do not map discrete swipes to smooth continuous scrolling unless you implement a dedicated continuous microgesture (see below) and validate it.
- **CHI 2026 scrolling finding:** in a 24-participant study of single-handed microgesture scrolling, **Drag_Rate** (thumb drag along index controls scroll rate) was the most effective overall; **Hold_Rate** (hold contact controls rate) was most efficient for familiar lists and produced the fewest overshoot errors; **Drag_Position** had the most overshoot and was least convenient. This suggests that if continuous microgesture scrolling is a product requirement, use **rate control** (drag or hold), not position control. ([CHI 2026](https://dl.acm.org/doi/10.1145/3772318.3791215))
- **No hand-ray + microgesture combo for targeting:** holding a steady arm for raycasting while microgesturing is doubly fatiguing per Meta. Use microgestures with head/body coarse positioning (T2IRay) or as standalone shortcuts when idle. ([Microgestures design](https://developers.meta.com/horizon/design/design-microgestures))
- **System gesture conflict:** Android XR and Meta use palm-facing pinch-and-hold / hold-and-move gestures for system back/launcher/recents; PICO uses Home/Re-center gestures (PXRC requires apps recognize them). Gate app microgestures out while system gestures are active. ([Android XR Help](https://support.google.com/android-xr/answer/16639048), [Meta system gestures](https://developers.meta.com/horizon/documentation/native/android/mobile-hand-tracking/), [PICO PXRC](https://developer.picoxr.com/document/distribute/app-review-overview))

---

### 3.2 Biomechanical feature engine (runtime-agnostic, works on 25/26 joints)

Build a per-hand feature vector at 60–90 Hz from joint positions `p_j`, rotations `R_j`, and radii `r_j` (metres). Normalize lengths by hand scale `L = ||p_index_mcp - p_wrist||` or palm width `W = ||p_index_mcp - p_pinky_mcp||`. Prefer angular/ratio features that survive user hand-size differences and device scaling.

**Required joint names (map WebXR 25 → OpenXR 26; palm optional).** Wrist; thumb CMC/MCP/IP/tip; index/middle/ring/little MCP, PIP, DIP, tip. WebXR omits a palm joint; synthesize `p_palm = mean(p_index_mcp, p_middle_mcp, p_ring_mcp, p_pinky_mcp)`.

| Feature | Formula / definition | Use |
|---|---|---|
| **Pinch gap** | `g = ||p_thumb_tip - p_index_tip||` | Selection hysteresis; scale by hand factor `k = W / W_ref` (e.g., W_ref = 80 mm) if using fixed mm thresholds. |
| **Pinch strength (analytic)** | `s_p = 1 - clamp((g - g_min)/(g_max - g_min), 0, 1)` or runtime `pinchStrength` | Cursor size, glow, blend; not for edge trigger if runtime boolean exists. |
| **Curl** | For each finger, sum of flexion angles at MCP/PIP/DIP: `curl_f = (θ_mcp + θ_pip + θ_dip) / (π)`; or `1 - ||p_tip - p_wrist|| / (L_path)` where `L_path = Σ ||p_k - p_{k-1}||` along the bone chain | Open/neutral/closed; index extension; palm grab. STMG uses 8 joint angles for thumb+index (4 each) as its entire input. |
| **Flexion** | Angle between proximal phalanx direction and palm metacarpal direction: `acos(clamp(dot(u_prox, u_meta)))` | Reliable on four fingers; Meta notes flexion is unreliable on thumb (use opposition/curl for thumb). |
| **Abduction / splay** | Angle between adjacent finger metacarpal directions in the palm plane: `acos(dot(u_i, u_{i+1}))` | Distinguishes open palm vs relaxed fingers; filter against self-occlusion noise. |
| **Opposition** | Thumb tip direction relative to palm normal / distance from thumb tip to index/middle MCP plane: `opp = 1 - clamp(dot(u_thumb, n_palm), -1, 1)` or tip-to-index-MCP distance / L | Thumb-to-index contact and pinch readiness; Meta lists opposition as a finger feature for shapes. |
| **Palm normal** | `n_palm = normalize(cross(p_index_mcp - p_wrist, p_pinky_mcp - p_wrist))` with handedness sign correction | Camera-visibility gate; palm menu; grab orientation. |
| **Palm forward** | `f_palm = normalize(p_middle_mcp - p_wrist)` or use `palm_ext` pose; index-finger ray = distal bone direction | Ray variants and gesture orientation. |
| **Thumb-tip-to-index-side distance** | Project `p_thumb_tip` onto segment `[p_index_mcp, p_index_dip]`, compute perpendicular distance `d_side` and parameter `s ∈ [0,1]` | Microgesture contact/tap vs pinch boundary (STMG boundary at index distal joint: contact behind distal joint = tap region, thumb tip vs index tip = pinch). |
| **Thumb slide velocity along index** | `v_slide = d/dt (s * ||p_index_dip - p_index_mcp||)` and perpendicular `d_side` | Swipe direction (forward/backward/left/right depending on hand frame), swipe speed, lift detection. |
| **Angular velocities** | `ω_tip = angle(p_tip(t), p_tip(t-Δt)) / Δt`, `ω_wrist` from palm rotation | Stillness park, re-aim gesture, wrist flick, filtering cutoff. |
| **Hand openness** | `open = 1 - mean(curl_f)` | Microgesture idle/neutral gating; suppression while pointing/pinching. |

**Microgesture local frame.** For thumb-to-index gestures, do not use world axes. Build a local frame per hand:
```
origin = p_index_pip  // or midpoint of index proximal/middle segment
a = normalize(p_index_dip - p_index_mcp)         // along index ("forward")
b = normalize(cross(n_palm, a))                  // radial/outward from palm side
c = normalize(cross(a, b))                       // palm normal-ish
coords(thumb_tip) = (dot(p - origin, a), dot(p - origin, b), dot(p - origin, c))
```
This is the same principle as T2IRay's thumb-index local coordinate system and STMG's use of thumb/index joint angles: **relative finger configuration, independent of hand position/orientation, handedness (mirror left→right labels) and arm posture**. ([STMG](https://dl.acm.org/doi/10.1145/3613904.3642702), [T2IRay](https://dl.acm.org/doi/10.1145/3706598.3713442))

**Handedness mirroring.** Mirror left-hand data into right-hand canonical frame (swap left/right swipe labels for left hand at inference), as STMG does to train one-handed models. ([STMG](https://dl.acm.org/doi/10.1145/3613904.3642702))

---

### 3.3 Heuristic vs ML: options, benchmarks, recommendation

| Approach | Input | Strengths | Weaknesses | Evidence / benchmarks |
|---|---|---|---|---|
| **Rule-based biomechanics** | Distance, curl, angles, velocities | Deterministic, explainable, zero model size, easy debounce/hysteresis; ideal for continuous pinch/grab/poke | Brittle across users/hand sizes/postures; microgestures need many exceptions; poor at subtle 2–3 cm thumb motion | STMG: heuristic **61.0% F1** on monochrome hand tracking vs ML **95.1%** (hybrid 81.6%); on mocap heuristic 73.7% vs ML 97.0%. ([STMG](https://dl.acm.org/doi/10.1145/3613904.3642702)) |
| **DTW / template matching** | Time series of joint angles/positions | No training; user can enroll personal templates; interpretable | O(T²) per template per frame; memory for cost matrix; sensitive to speed/noise; weaker when classes are subtle; not ideal for continuous 60 Hz gating | Wristband study: DTW ~**1.45 ms** per recognition vs proposed ~0.11 ms and lower accuracy (59.3% vs 99.8% on 8 IMU gestures); old kNN-DTW 193–245 ms vs MLP 11 ms. ([Sensors 2021](https://pmc.ncbi.nlm.nih.gov/articles/PMC8434577), [EUSIPCO 2018](https://eurasip.org/Proceedings/Eusipco/Eusipco2018/papers/1570439350.pdf)) |
| **MLP on static features** | 21/25/26 joint vector or engineered angles, single frame/window | Tiny (<10 KB–hundreds of KB), sub-ms inference; great for static poses/pointing vs open; trivial ONNX/quantization | No temporal context; microgestures (tap/swipe) need sequence; can confuse transition frames | Example: 42→20→10→3 MLP, **1,103 params, 5.6 KB float**; **711 µs** on 50 MHz ECS-DoT board; 99.5% int8 vs 99.5% float on 200 samples. MediaPipe canned gesture classifier: **143K params, 180 KB w8a8**, ONNX NPU **0.042–0.104 ms** on recent Snapdragon chips, **0.428 ms** on QCS6490. ([hand_gesture_kp](https://huggingface.co/emass-ai/hand_gesture_kp), [Qualcomm model card](https://huggingface.co/qualcomm/MediaPipe-Hand-Gesture-Recognition)) |
| **Temporal CNN (TCN)** | Sliding window of joint angles/positions | Best accuracy/latency trade-off for microgestures; causal/dilated receptive field; no attention overhead; easy streaming | Needs sequence labels/alignment; window latency (a few frames) at gesture end; must handle idle class & false positives | STMG TCN: **10 residual TCN modules**, channels (32,32,32,64×6), kernel 3, dilations (1,2,4,6,8,1,2,4,6,8), input **8 joint angles at 30 Hz**, **7 gestures + idle**, **95.1% F1** (20 users). Transformer variant 96.0% F1 but rejected as too heavy for real-time headsets. ([STMG](https://dl.acm.org/doi/10.1145/3613904.3642702)) |
| **GCN / Transformer / attention** | Skeleton graph / sequence | State of the art on large skeleton datasets; captures long-range joint relations | Higher FLOPs/parameters; attention poorly optimized on XR2-class mobile chips; overkill for 5–8 microgestures | ST-KT: 97.5% SHREC'17, 94.3% DHG-14/28 (offline). HAN: competitive with fewer FLOPs. OMG-Bench: HMATr DR 89.2%, inference **1.61 ms** on RTX 4090D, still 7.67-frame delay. ([Sensors 2025](https://www.mdpi.com/1424-8220/25/3/702), [OMG-Bench](https://arxiv.org/abs/2512.16727)) |
| **MediaPipe Gesture Recognizer** | RGB image → 21 landmarks + canned classifier | Turnkey on-device 7 static gestures (Closed_Fist, Open_Palm, Pointing_Up, Thumb_Up, Thumb_Down, Victory, ILoveYou); custom classifier via embeddings | Full camera pipeline ~**16.76 ms CPU / 20.87 ms GPU** on Pixel 6; 7 coarse static gestures not suitable for subtle microgestures; duplicates landmark extraction if XR already provides joints | End-to-end 16.76 ms; classifier alone 143K params/180 KB w8a8. ([MediaPipe docs](https://ai.google.dev/edge/mediapipe/solutions/vision/gesture_recognizer), [Qualcomm](https://huggingface.co/qualcomm/MediaPipe-Hand-Gesture-Recognition)) |
| **Vendor microgesture API** | Runtime-recognized thumb microgestures | Zero model, tested by vendor, consistent system UX | Meta-only (`XR_META_hand_tracking_microgestures`); discrete only; requires Quest 2/Pro/3 + SDK v74+; not on PICO 4 Ultra | 5 boolean pulses: tap, 4 swipes; at motion end. ([Meta docs](https://developers.meta.com/horizon/documentation/native/android/mobile-openxr-hand-tracking-microgestures)) |

**Benchmark sanity for "<0.3 ms/frame".**
- A **classifier** running on already-tracked joint angles can be well under 0.3 ms on modern phone/NPU hardware: MediaPipe's canned gesture classifier (143K params, 180 KB int8) is measured at **0.042–0.104 ms** on Snapdragon 8 Gen 1/3/X Elite NPUs (0.428 ms on QCS6490) ([Qualcomm](https://huggingface.co/qualcomm/MediaPipe-Hand-Gesture-Recognition)). A tiny MLP (1K params) is **0.711 ms** even on a 50 MHz MCU ([hand_gesture_kp](https://huggingface.co/emass-ai/hand_gesture_kp)).
- A **TCN** of STMG's size (10 dilated residual blocks, 8-dim input, ~30–60 frame window) is on the order of a few hundred thousand weights and tens of millions of MACs per frame if naively recomputed; on XR2 Gen 2 CPU with NNAPI/GPU delegate it should be profiled, not assumed. OMG-Bench reports STMG **2.89 ms** and HMATr **1.61 ms** on an RTX 4090D (desktop GPU, not mobile) ([OMG-Bench](https://arxiv.org/abs/2512.16727)). Treat "sub-0.3 ms/frame" as achievable for **MLP/static classifiers or optimized NPU-delegated tiny TCN**, not for end-to-end camera pipelines.
- **End-to-end camera pipeline** is dominated by landmark detection (~17 ms on Pixel 6 for MediaPipe Gesture Recognizer; landmark detector 2.72M params vs gesture classifier 143K params). If the XR runtime already gives you 26 joints at 60 Hz, do **not** run a camera model; classify joints. ([Qualcomm model card](https://huggingface.co/qualcomm/MediaPipe-Hand-Gesture-Recognition), [MediaPipe docs](https://ai.google.dev/edge/mediapipe/solutions/vision/gesture_recognizer))

**Recommended hybrid architecture.**
1. **Continuous primitives (pinch, poke, palm grab, open/pointed)** → deterministic biomechanics + hysteresis + debounce. Runtime booleans/poses first (`pinch_ext`, `OVR Hand` pinching, PICO `AimIndexPinching`), analytic fallback second.
2. **Discrete microgestures (thumb tap, double tap, 4-way swipe)** → small **TCN** over engineered thumb/index features (or raw 8–16 joint angles) with an **idle** class, run only when `microgesture_allowed`. If runtime exposes vendor microgestures, subscribe to them and skip local inference.
3. **Optional personalization** → 2–4 enrollment repetitions per user can add ~3–5 pp accuracy in ring systems (FlowRing LOUO 85.22% → 88.54% with 2 reps → 90.15% with 4 reps); use as an optional calibration, not a requirement. ([FlowRing 2025](https://dl.acm.org/doi/full/10.1145/3743706))
4. **Never** use a heavy RGB video model for tactile microgestures when skeletal joints are available; STMG's own lesson is that TCN on 8 joint angles was sufficient and transformers were not real-time-friendly on headsets.

**TCN design recipe (adapted from STMG for portable 26-joint input):**
- Input per frame `s_t` (8–24 dims): thumb IP/MCP/CMC flexion+abduction, index DIP/PIP/MCP flexion+abduction, plus thumb-tip coordinates in the index local frame (a, b, c) and gaps `d_side`, `g`; optionally wrist angular velocity. Normalize by hand scale; mirror left hand.
- Sequence: causal sliding window at 30 Hz (downsample 60→30 Hz) of 20–40 frames (0.67–1.33 s), or streaming dilated TCN state. STMG used 30 Hz and a TCN with 10 modules; receptive field covers the full tap/swipe motion.
- Architecture: 1D causal/dilated residual blocks, channels 32→64, kernel 3, dilations 1,2,4,6,8 repeated; dropout 0.2; output `N_gestures + 1` (idle) logits per frame.
- Training: CTC loss on sequence labels + cross-entropy on negative/idle clips + temporal alignment loss for pinch start/end if included; augment by mirroring left/right and swapping swipe labels; vary hand orientation, speed, hand size/scale, and starting posture. ([STMG](https://dl.acm.org/doi/10.1145/3613904.3642702))
- Post-processing: require top-1 ≥ `p_conf` (e.g., 0.75–0.85) **and** margin over second ≥ 0.15–0.25 for 2 consecutive frames; enqueue gesture only on class transition; enforce per-gesture minimum interval (e.g., tap debounce 180–250 ms; double-tap window 250–450 ms); reject swipes with travel < 2 cm or duration outside 120–700 ms; reset state after tracking loss/reacquire. These are starting points; tune against logged false positives per minute.

---

## 4. Platform-agnostic design checklist & blueprint

### 4.1 Layered input architecture (portable across OpenXR / WebXR / native / PICO)

```
┌──────────────────────────────────────────────────────────────────────┐
│ 0. SOURCE ADAPTERS                                                   │
│  OpenXR XR_EXT_hand_tracking (26 joints, radii, flags)                │
│  OpenXR XR_EXT_hand_interaction (aim, grip, pinch_ext, poke_ext)      │
│  Vendor aim: Meta XR_FB_hand_tracking_aim / PICO PXR_HandTracking     │
│  WebXR XRHand (25 joints, radii, all-or-none)                         │
│  visionOS: system look+pinch events; ARKit skeleton for custom       │
│  Controllers: grip/aim/trigger/squeeze (same output contract)         │
├──────────────────────────────────────────────────────────────────────┤
│ 1. VALIDITY & CANONICALIZATION                                        │
│  per-joint validity/confidence; palm synthesis; hand scale; mirror    │
│  left→right; unit conversion; coordinate-system transform             │
├──────────────────────────────────────────────────────────────────────┤
│ 2. FEATURE ENGINE                                                     │
│  pinch gap (mm) + hand-scaled; curls; palm normal; local T2I frame;   │
│  tip velocities; thumb-index contact; openness; wrist angular vel.    │
├──────────────────────────────────────────────────────────────────────┤
│ 3. MODE RESOLVER (per hand)                                           │
│  validity gate → system gesture mask → latched manipulation →         │
│  grab / poke / pinch / hover / microgesture (mutually exclusive)      │
│  rising-edge events, hysteresis, debounce, dropout freeze/cancel      │
├──────────────────────────────────────────────────────────────────────┤
│ 4. AIM STABILIZER                                                     │
│  source selection (vendor aim vs shoulder ray vs Magic head+hand) →   │
│  One-Euro + stillness park + pre-pinch damping + commit latch +       │
│  release blend                                                         │
├──────────────────────────────────────────────────────────────────────┤
│ 5. TARGET RESOLVER                                                    │
│  cone cast + score (angle, depth, normal, priority) + hysteresis +    │
│  detection delay + equal-distance tiebreak + optional magnetism       │
├──────────────────────────────────────────────────────────────────────┤
│ 6. EVENT BUS (SelectStart/End/Cancel, Poke, Grab, MicroGesture,       │
│  HoverChanged, TrackingState) → UI / app actions                      │
├──────────────────────────────────────────────────────────────────────┤
│ 7. FEEDBACK                                                           │
│  object hover, cursor at hit point, angular size, pinch-strength size,│
│  audio/spatial audio, haptics (controller), subtle hand/system cues   │
└──────────────────────────────────────────────────────────────────────┘
```

**Source selection ladder for eye-free targets (PICO 4 Ultra):**
1. If `XR_FB_hand_tracking_aim` supported + valid (Meta/Android XR paths), use it as a candidate and still apply own stabilizer/pinch latch.
2. Else if `XR_EXT_hand_interaction` aim pose valid and stable, use it (PICO 4 Ultra, Android XR). Fall back if invalid for > N frames or angular velocity spikes at pinch onset.
3. Else compute **shoulder-to-hand ray** from 26 joints.
4. If arm fatigue is detected (hand held above shoulder / low micro-movements / user setting), offer **head-coarse + hand-fine (MAGIC/T2IRay-like)** gated mode.
5. Controllers always remain a first-class fallback via the same event bus.

**OpenXR binding checklist.**
- Enable `XR_EXT_hand_tracking`; request `palm`, 26 joints; read per-joint `locationFlags`, don't assume all joints tracked when `isActive=true`; use `XrHandJointVelocitiesEXT` if available or finite-difference with timestamps.
- Enable `XR_EXT_hand_interaction`; bind `/interaction_profiles/ext/hand_interaction_ext`; use `aim` pose, `pinch_ext` value/ready, `poke_ext` pose/value, `grip` pose; optionally `XR_EXT_palm_pose` for `palm_ext`.
- Gate optional extensions at runtime: `XR_FB_hand_tracking_aim`, `XR_META_hand_tracking_microgestures`, `XR_EXT_hand_tracking_data_source`, `XR_EXT_eye_gaze_interaction`. Never hard-require vendor-only extensions for core input.
- Respect per-hand subaction paths and per-device action sets; keep `ControllerAndHands` auto-switch and handle the transition by cancelling/clearing hand state before controller events take over.
- Handle session focus loss/pause: emit `Cancel`, clear latches and gesture detector state.

### 4.2 Design checklist (P0 / P1 / P2)

**P0 — must have for any eye-free hand UI**
- [ ] Single selection gesture = index–thumb pinch (index-tap), with **separate start/stop thresholds** (start ≈ 16 mm scaled, stop ≈ 30 mm max / ≥ start + 10–20 mm; or normalized 0.55/0.9 of gap range) + 25–35 ms debounce + rising-edge emit + `Cancel` on loss/system gesture.
- [ ] Poke uses **index finger only**, 2-frame surface-normal crossing (or depth threshold), mutually exclusive with pinch; poke targets ≥ 22 mm with ≥ 12 mm spacing; invisible hit slop.
- [ ] Aim uses filtered source (vendor aim or shoulder ray) with **pinch-onset freeze/latch**; no target re-selection while pinch is latched; release blend 80–120 ms.
- [ ] Target hover feedback on the object/cursor (not an always-on beam); press/release feedback latency ≤ 80–100 ms; audio/spatial cue on confirm.
- [ ] Tracking validity gates all edges; brief loss (< 100–150 ms) freezes state, longer loss **cancels** (never emits click); stale joints cleared; no global left/right grip flag.
- [ ] Primary hit targets ≥ 60 × 60 dp equivalent (or ≥ 2.5° angular at expected distance); frequent controls in lower half; panel default 0.8–2 m, not above heart level.
- [ ] System gesture masking (Meta `SystemGestureProcessing`, Android XR palm-pinch navigation, PICO Home/Re-center): suspend app gestures, show passive state; no click on the closing frame.
- [ ] Controller fallback + explicit modality switch; auto-switch clears hand state.

**P1 — high-value reliability / comfort**
- [ ] One-Euro angular filter tuned by the two-step procedure; dual-cutoff/velocity gate; stillness park; clamp max angular velocity after tracking reacquisition.
- [ ] Hysteretic cone scoring: enter/exit cones, detection delay 60–120 ms, per-interactable priority, equal-distance window ~1 cm, light magnetism on 3D objects/primary CTAs only.
- [ ] Grab separate from pinch: palm grab 0.90/0.85 (or dedicated fist), suppress pinch while grab latched; far grab uses frustum + deselect frustum + optional aid frustum + detection delay (Meta pattern).
- [ ] Dropout UI: subtle tracking indicator, cancel affordance, "hand not visible" hint (move hand into view); never freeze stale ghost hands foreground.
- [ ] Hand-scale normalization; left/right mirroring; per-user thresholds for pinch/grab; calibration option for small/large hands and motor limitations.
- [ ] Feedback states complete: idle, hover, pre-pinch/armed (cursor shrinks), pressed/selected, drag, invalid/blocked, tracking lost; avoid flashing visuals.

**P2 — productivity / eye-free differentiation**
- [ ] Lap/desk microgesture layer: index-tap select/hold, thumb-tap context menu/quick action, 4-way swipe paging/snap-turn/teleport, thumb double-tap optional; **never** thumb-tap for selection; no continuous scroll on discrete swipes.
- [ ] Runtime microgesture API when available (Quest) else local TCN on thumb/index features; idle class + confidence/margin + cooldown; optional 2–4 rep personalization.
- [ ] Eye-free fallback mode: head-coarse + hand-fine MAGIC/T2IRay gated mode (bounded residual cone ≤ ~15–20°, head range extension ≤ 48°), explicit toggle/profile setting, not simultaneous dual cursors.
- [ ] Direct touch/poke layer for near surfaces (42–46 cm) with quick near/far handoff and consistent hover/cursor language; near handoff via hand distance to panel with hysteresis to prevent mode chatter.
- [ ] Telemetry (local only): pinch-dip angle at commit, hover jitter RMS at rest, false activations/min, selection error, cancel rate, time-to-select, tracking loss frequency; use for tuning filters/thresholds.

### 4.3 Top 5 highest-impact recommendations (PICO 4 Ultra / no eye tracking)

1. **Build a dedicated "aim stabilizer + pinch latch" before adding more gestures.**  
   Use vendor `aim` pose when valid (`XR_EXT_hand_interaction` on PICO 4 Ultra) and fall back to a **shoulder-to-hand ray** from 26 joints (λ ≈ 0–0.25, shoulder fixed to torso yaw frame). Filter yaw/pitch with One-Euro (`f_cmin ≈ 1–2 Hz`, `β_ω ≈ 0.05–0.15 Hz/(rad/s)` as starting grid), add stillness park, and **freeze/latch aim when pinch intention crosses ~0.35–0.45 or gap < ~40–45 mm**, committing on the debounced pinch rising edge. Release-blend 80–120 ms. This directly attacks the error mode Meta calls the "jitter problem" and the Heisenberg effect, which can account for the majority of bare-hand selection errors. Keep `XR_FB_hand_tracking_aim` out of the PICO critical path; it is not exposed there.

2. **Make mode separation explicit and hysteretic.**  
   One per-hand resolver with priority: validity → system gesture mask → latched grab/drag → palm grab (0.90/0.85) → poke (index only, 2-frame crossing) → pinch (16/30 mm, 25–35 ms debounce, rising edge) → hover → microgesture. Suppress pinch edges during palm grab and poke; suppress poke during pinch; separate left/right state; never emit selection from tracking loss — freeze for 100–150 ms, then cancel. This eliminates the classic false triggers: resting thumb on index, curling to grab, poking while pinching, and brief tracking dropouts.

3. **Ship angular-sized UI + hysteretic conic targeting + subtle hover, never an always-on laser.**  
   Keep primary controls ≥ **60 × 60 dp equivalent** (or ≥ 2.5° at expected distance; 60 pt at 1 m = 4.4 cm), panels in the **0.8–2 m** sweet spot below eye level, frequent controls lower. Score candidates by angular center, depth focus, surface normal and priority; use a **wider exit cone than enter cone**, **60–120 ms detection delay**, **1 cm equal-distance window + priority tiebreak**, and target latch during pinch. Use a pointer/object hover state and constant-angular-size cursor (radius scaling with pinch strength), with 0.08–0.1 s press/release feedback; add audible/spatial click cues. Use magnetism only on 3D objects/primary CTAs and keep it light in dense panels.

4. **Adopt the "index-tap selection + thumb microgesture shortcuts" vocabulary for lap/desk productivity.**  
   Primary selection stays index-tap/pinch (continuous, reliable, runtime-supported). Add a small discrete microgesture set on the index side: **thumb tap** = context menu/quick action, **double tap** = secondary shortcut (optional), **4-way swipe** = paging/snap-turn/teleport. Enforce neutral-hand/idle gating and an 80 ms pinch suppression after microgesture edges. Implement classification as a tiny TCN on thumb/index local features (8–24 dims at 30–60 Hz, idle class, confidence/margin + cooldown), modeled on STMG's 95.1% F1 TCN; use `XR_META_hand_tracking_microgestures` when present and skip local inference. If continuous scroll is a hard requirement, prototype **Drag_Rate** (not position mapping) and label it experimental, since current Meta product guidance reserves discrete swipes for paging.

5. **Provide an explicit eye-free fallback ladder for PICO 4 Ultra: hand ray → gated head-coarse/hand-fine → controller.**  
   PICO 4 Ultra has no eye tracker, so gaze+pinch is impossible. Ship the hand ray as default, then offer a user-selectable **"Precision / Low Fatigue" mode**: head/body yaw aims a coarse region; thumb/index micro-movement adjusts a bounded cursor inside a ≤ **15–20°** cone (T2IRay-style local thumb-index mapping, logistic transfer, coverage ≤ 60°; head engagement covers range). Make it a gated mode, not simultaneous dual targeting (Meta warns gaze+ray competition). Keep controllers as a one-click fallback using the same event contract. On PICO, capability-check `XR_EXT_hand_interaction`/`XR_EXT_palm_pose`; do not depend on `XR_FB_hand_tracking_aim`, `XR_EXT_hand_tracking_data_source`, or Meta microgestures.

**What to measure on device (minimum acceptance suite):**
- Pinch-dip: angular ray deviation between 200 ms before pinch onset and commit frame (target ≤ 1.5–2.5°; log p50/p95).
- Selection: error rate, cancel rate, time-to-select, overshoot (Fitts task with 60 dp / 2.5° targets at 1 m and 2 m; 12+ participants; within-subject Hand ray vs stabilized hand ray vs gated head+hand).
- False positives per 10 min: unintended selects from palm grab, poke-in-front-of-panel, resting thumb, microgesture crosstalk, system gesture collision.
- Dropout: selections completed/cancelled across induced 50/100/200 ms tracking losses; no ghost clicks.
- Comfort/fatigue: NASA-TLX, SUS, Borg/arm-fatigue ratings for 20–30 min lap-rest vs arm-raised sessions; microgesture accuracy/LOSO/LOUO, personalization delta.
- Performance: source latency, filter added lag (target 10–20 ms at 60 Hz), TCN inference time and false-positive rate on XR2 Gen 2.

---

## 5. Source index (primary and high-value secondary)

### Apple
- HIG Gestures: https://developer.apple.com/design/human-interface-guidelines/gestures
- HIG Eyes: https://developer.apple.com/design/human-interface-guidelines/eyes
- HIG Designing for visionOS: https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos
- HIG Spatial layout: https://developer.apple.com/design/human-interface-guidelines/spatial-layout
- WWDC23 10073 "Design for spatial input": https://developer.apple.com/videos/play/wwdc2023/10073/
- WWDC24 10094 "Explore game input in visionOS": https://developer.apple.com/videos/play/wwdc2024/10094/
- WWDC25 303 "Design hover interactions for visionOS": https://developer.apple.com/videos/play/wwdc2025/303/
- WWDC24 10100 "Create enhanced spatial computing experiences with ARKit": https://developer.apple.com/videos/play/wwdc2024/10100/
- WWDC23 10082 "Meet ARKit for spatial computing": https://developer.apple.com/videos/play/wwdc2023/10082/
- WWDC24 10092 "Render Metal with passthrough in visionOS": https://developer.apple.com/videos/play/wwdc2024/10092/
- WWDC24 10152 "Create custom hover effects in visionOS": https://developer.apple.com/videos/play/wwdc2024/10152/
- "Animating hand models in visionOS": https://developer.apple.com/documentation/visionos/animating-hand-models-in-visionos
- "Tracking and visualizing hand movement": https://developer.apple.com/documentation/visionos/tracking-and-visualizing-hand-movement
- Q&A: Spatial design for visionOS: https://developer.apple.com/news?id=fi8ne6ji
- Patent US 2025/0208701 A1 (UI element stability): https://patents.justia.com/patent/20250208701

### Meta Horizon OS / Interaction SDK
- Hands design hub: https://developers.meta.com/horizon/design/hands
- Plain-language principles: https://developers.meta.com/horizon/design/hands-plain-language-principles
- Hands best practices: https://developers.meta.com/horizon/design/hands-best-practices
- Hands interaction types: https://developers.meta.com/horizon/design/hands-interaction-types
- Gesture design: https://developers.meta.com/horizon/design/hands-gesture-design
- Limitations & mitigations: https://developers.meta.com/horizon/design/hands-limitations-mitigations
- Hands UI best practices: https://developers.meta.com/horizon/design/hands-ui-best-practices
- Ray casting best practices: https://developers.meta.com/horizon/design/raycasting_bp
- Indirect interaction best practices: https://developers.meta.com/horizon/design/indirect_interactions_bp
- Raycasting specs: https://developers.meta.com/horizon/design/raycasting_specs
- Grab specs: https://developers.meta.com/horizon/design/grab_specs
- Inputs and hit targets: https://developers.meta.com/horizon/design/styles_inputs_hit_targets
- Microgestures design: https://developers.meta.com/horizon/design/design-microgestures
- Adapting from controllers: https://developers.meta.com/horizon/design/hands-adapting-from-controllers
- Interactions setup (Unity): https://developers.meta.com/horizon/documentation/unity/unity-handtracking-interactions
- Ray interaction (Unity): https://developers.meta.com/horizon/documentation/unity/unity-isdk-ray-interaction
- Poke interaction (Unity): https://developers.meta.com/horizon/documentation/unity/unity-isdk-poke-interaction
- Choosing a grab type: https://developers.meta.com/horizon/documentation/unity/unity-isdk-choosing-grab-type
- Hand grab interaction: https://developers.meta.com/horizon/documentation/unity/unity-isdk-hand-grab-interaction
- Distance hand grab interaction: https://developers.meta.com/horizon/documentation/unity/unity-isdk-distance-hand-grab-interaction
- Hand pose detection: https://developers.meta.com/horizon/documentation/unity/unity-isdk-hand-pose-detection
- Native Android hand tracking: https://developers.meta.com/horizon/documentation/native/android/mobile-hand-tracking/
- Microgestures OpenXR extension: https://developers.meta.com/horizon/documentation/native/android/mobile-openxr-hand-tracking-microgestures
- Unity microgestures: https://developers.meta.com/horizon/documentation/unity/unity-microgestures
- Unreal microgestures: https://developers.meta.com/horizon/documentation/unreal/unreal-microgestures
- Unreal Get Pointer Pose: https://developers.meta.com/horizon/documentation/unreal/unreal-blueprints-get-pointer-pose
- WebXR hands (Meta): https://developers.meta.com/horizon/documentation/web/webxr-hands
- Android 2D microgestures: https://developers.meta.com/horizon/documentation/android-apps/microgestures
- Interaction SDK resources: https://developers.meta.com/horizon/blog/interaction-sdk-building-intuitive-vr-experiences-tools-resources

### Android XR
- Hands with ARCore for Jetpack XR: https://developer.android.com/develop/xr/jetpack-xr-sdk/arcore/hands
- XR Foundations / system gestures: https://developer.android.com/design/ui/xr/guides/foundations
- Supported OpenXR extensions: https://developer.android.com/develop/xr/openxr/extensions
- Android XR Help — hand gestures: https://support.google.com/android-xr/answer/16639048
- Android XR Help — input/aiming settings: https://support.google.com/android-xr/answer/16637308
- Unity for Android XR: https://developer.android.com/develop/xr/unity
- Godot Android XR hand tracking: https://developer.android.com/develop/xr/godot/add-support

### PICO
- PICO 4 Ultra official specs: https://www.picoxr.com/global/products/pico4-ultra/specs
- PICO 4 Ultra spec database (VRcompare): https://vr-compare.com/headset/pico4ultra
- PICO Unity Integration SDK docs: https://developer.picoxr.com/document/unity
- PICO Unity Integration SDK releases (3.3/3.4): https://github.com/Pico-Developer/PICO-Unity-Integration-SDK/releases
- PICO Unity OpenXR SDK: https://github.com/Pico-Developer/PICO-Unity-OpenXR-SDK
- PICO InteractionSample-Unity: https://github.com/Pico-Developer/InteractionSample-Unity
- PICO PXR_HandTracking reference: https://pdocor.pico-interactive.com/reference/unity/xr/2.1.4/class_unity_1_1_x_r_1_1_p_x_r_1_1_p_x_r___hand_tracking.html
- PICO Spatial SDK InteractionKind: https://developer.picoxr.com/spatial-api/6.3.4/spatialui/foundation/com.pico.spatial.ui.foundation.gesture.data/-interaction-kind/index.html
- PICO Spatial SDK release notes: https://developer.picoxr.com/document/spatial-sdk/release-notes/
- PICO Web interaction: https://developer.picoxr.com/document/web/interaction/
- PICO PXRC checklist (hand tracking): https://developer.picoxr.com/document/distribute/app-review-overview
- Trusted Reviews PICO 4 Ultra: https://www.trustedreviews.com/reviews/pico-4-ultra

### Unity / MRTK3 / Unreal / WebXR / OpenXR
- Unity XRI Near-Far Interactor: https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.4/manual/near-far-interactor.html
- Unity XRI Hands Interaction Demo: https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.4/manual/samples-hands-interaction-demo.html
- Unity XRI Poke Interactor: https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.4/manual/xr-poke-interactor.html
- Unity XRI Interactor components: https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.4/manual/interactor-components.html
- MRTK3 Hand tracking: https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-input/packages/input/hand-tracking
- MRTK3 Eye tracking / FuzzyGazeInteractor: https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-input/packages/input/eye-tracking
- MRTK3 Interactor architecture: https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-overview/architecture/interactors
- MRTK3 Hand menu: https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-uxcomponents/packages/uxcomponents/hand-menu
- MRTK StabilizedRay: https://hololabinc.github.io/MixedRealityToolkit-Unity/api/Microsoft.MixedReality.Toolkit.Utilities.StabilizedRay.html
- Microsoft "Point and commit with hands": https://learn.microsoft.com/en-us/windows/mixed-reality/design/point-and-commit
- Unreal OpenXR Input: https://dev.epicgames.com/documentation/en-us/unreal-engine/openxr-input-in-unreal-engine
- Unreal OpenXRHandTracking settings: https://dev.epicgames.com/documentation/unreal-engine/API/Plugins/OpenXRHandTracking/UOpenXRHandTrackingSettings
- Meta "Choosing an OpenXR Backend" (Unreal): https://developers.meta.com/vr/documentation/unreal/unreal-openxr/
- W3C WebXR Hand Input L1: https://www.w3.org/TR/webxr-hand-input-1/
- MDN XRHand: https://developer.mozilla.org/en-US/docs/Web/API/XRHand
- WebXR Hand Input explainer: https://github.com/immersive-web/webxr-hand-input/blob/master/explainer.md
- PlayCanvas Input Sources (visionOS transient pointer): https://developer.playcanvas.com/user-manual/xr/input-sources
- OpenXR 1.1 spec: https://registry.khronos.org/OpenXR/specs/1.1/html/xrspec.html
- OpenXR aim pose section: https://registry.khronos.org/OpenXR/specs/1.0/html/xrspec.html#semantic-paths-aim-pose
- `XR_EXT_hand_tracking` joint count: https://registry.khronos.org/OpenXR/specs/1.0/man/html/XR_HAND_JOINT_COUNT_EXT.html
- `XrHandJointLocationEXT`: https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrHandJointLocationEXT.html
- `XrHandJointLocationsEXT`: https://registry.khronos.org/OpenXR/specs/1.0/man/html/XrHandJointLocationsEXT.html
- `XrHandTrackingAimStateFB`: https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrHandTrackingAimStateFB.html
- `XrHandTrackingDataSourceEXT`: https://registry.khronos.org/OpenXR/specs/1.1/man/html/XrHandTrackingDataSourceEXT.html
- Khronos OpenXR Runtime Extension Support Report: https://github.khronos.org/OpenXR-Inventory/runtime_extension_support.html
- Godot OpenXR hand tracking notes: https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html

### HCI papers, filters, patents, benchmarks
- 1€ Filter (CHI 2012): https://dl.acm.org/doi/10.1145/2207676.2208639 — project/tuning: https://gery.casiez.net/1euro — code: https://github.com/casiez/OneEuroFilter
- Heisenberg Effect (CHI 2020): https://dl.acm.org/doi/10.1145/3313831.3376876
- Direct vs Score-based Selection / Heisenberg in hand input (2026): https://cislab.hkust-gz.edu.cn/media/documents/Direct_vs__Score_based_crc.pdf
- RayCursor (CHI 2019): https://dl.acm.org/doi/10.1145/3290605.3300331
- MAGIC Pointing (CHI 1999): https://dl.acm.org/doi/10.1145/302979.303053
- Gaze + Pinch (2017): https://3dvar.com/Pfeuffer2017Gaze.pdf
- Fitts' Law study of Gaze-Hand Alignment (CHI 2023): https://dl.acm.org/doi/fullHtml/10.1145/3544548.3581423
- Guiding Handrays (SUI 2024): https://dl.acm.org/doi/10.1145/3677386.3682080
- Design Principles and Challenges for Gaze + Pinch (2024): https://eprints.lancs.ac.uk/id/eprint/223408/1/CGA_24_Design_Principles_2_.pdf
- STMG (CHI 2024): https://dl.acm.org/doi/10.1145/3613904.3642702 — code/demo: https://github.com/facebookresearch/stmg
- T2IRay (CHI 2025): https://dl.acm.org/doi/10.1145/3706598.3713442 — PDF: https://t2iray.hcitech.org/static/pdfs/T2IRay.pdf
- Investigating Single-Handed Microgesture Scrolling (CHI 2026): https://dl.acm.org/doi/10.1145/3772318.3791215
- FlowRing (IMWUT/ACM 2025): https://dl.acm.org/doi/full/10.1145/3743706
- Transferable Microgestures Across Hand Posture and Location (UIST 2023): https://dl.acm.org/doi/fullHtml/10.1145/3586183.3606713
- µGlyph microgesture notation (CHI 2023): https://dl.acm.org/doi/10.1145/3544548.3580693
- OMG-Bench skeleton online microgesture benchmark (2025/2026): https://arxiv.org/abs/2512.16727
- MediaPipe Gesture Recognizer: https://ai.google.dev/edge/mediapipe/solutions/vision/gesture_recognizer
- Qualcomm MediaPipe Hand Gesture Recognition model card: https://huggingface.co/qualcomm/MediaPipe-Hand-Gesture-Recognition
- hand_gesture_kp tiny ONNX MLP: https://huggingface.co/emass-ai/hand_gesture_kp
- ST-KT skeleton gesture recognition (Sensors 2025): https://www.mdpi.com/1424-8220/25/3/702
- MobileHCI 2026 continuous thumb-index pinching study: https://mschmitz.org/publications/schmitz-mobileHCI26-pinchy.pdf
- Fitts' Law systematic review in 3D XR (CHI 2025): https://dl.acm.org/doi/10.1145/3706598.3713623
- Pinch, Click, or Dwell (ETRA 2021): https://dl.acm.org/doi/10.1145/3448018.3457998
- Snap pinch jump suppression patent US 2026/0072520 A1: https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/20260072520
- HTC raycast locking patent US 11,810,242 B2: https://patents.google.com/patent/US11810242B2/en
- WebXR pinch hysteresis example (secondary practical reference): https://vr.letvr.com/hand-tracking
- Ultraleap pinch/grab hysteresis docs (secondary practical reference): https://docs.ultraleap.com/xr-and-tabletop/xr/unity/plugin/features/pinch-and-grab-detection.html
