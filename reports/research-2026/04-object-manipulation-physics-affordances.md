# 04 — Object Manipulation, Physics-Backed Interaction & Affordances

**Cross-platform XR research for bare-hand (and controller-fallback) spatial workspaces, 2024–2026**

| | |
|---|---|
| **Researcher** | Researcher 4 — `research_object_manipulation_ux` |
| **Date** | 14 December 2026 |
| **Scope** | Platform-agnostic direct/indirect 3D manipulation, physics-backed dragging, snapping, throw, pseudo-haptics, visual/audio affordances, ergonomics, and portability to standalone OpenXR headsets (including PICO 4 Ultra) |
| **Platforms & products reviewed** | Apple visionOS / RealityKit, Meta Horizon OS / Interaction SDK (Unity), MRTK3, Unity XRI 3.x, ShapesXR, Gravity Sketch, Bezel, Immersed, Virtual Desktop, Horizon Workrooms (historical), Godot/OpenXR, WebXR, PICO 4 Ultra |
| **File scope** | Research report only. No source files were modified. |

**Evidence legend**

- **[PLATFORM]** Official vendor documentation, API reference, or support page. Describes what a shipping platform does; not a controlled usability study.
- **[PAPER]** Peer-reviewed HCI/VR/UX publication. Sample sizes and tasks vary; treat reported effect sizes as directional, not universal constants.
- **[REC]** Engineering recommendation derived from the sources and first-principles math. Numbers marked “starting value” are tuning baselines, **not** validated universal thresholds.

> **Bottom line.** The largest comfort and precision gains do **not** come from more DOF or more realistic physics. They come from (1) a small, reliable interaction vocabulary with hysteresis on every threshold; (2) keeping frequent work in a relaxed, indirect reach envelope while reserving direct touch for brief near-field work; (3) orbiting windows at a fixed radius instead of free-dragging them; (4) grab-point-preserving bimanual transforms with deadzones and re-basing; (5) previewed, hysteretic surface snapping; and (6) a consistent visual/audio feedback state machine. Physics-backed dragging and pseudo-haptics are high-value **enhancements** for weight and collision, not the foundation.

---

## 0. Executive summary — the 12 decisions that matter most

1. **Make near vs. far explicit.** Apple prefers indirect look-and-pinch for repeated UI and calls direct gestures “best for infrequent use” and tiring when prolonged ([HIG Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures)). Meta recommends direct touch below ~0.46 m, a hybrid band near 0.7 m, indirect interaction at 0.8–3 m, and warns against a “middle distance” of roughly 0.5–0.8 m with no mode cue ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices), [Hands 3D best practices](https://developers.meta.com/horizon/design/hands-3d-best-practices/)).
2. **Add hysteresis everywhere.** Meta’s shipping specs: pinch starts at **1.6 cm** and releases at **3 cm**; hover enters at **5 cm** and exits at **8 cm**; far-target cone is **10° in / 20° out** with **100 ms** dwell. Hysteresis is the difference between “reliable” and “flickering” ([Grab specs](https://developers.meta.com/horizon/design/grab_specs)).
3. **Windows should orbit, not free-drift.** visionOS windows reorient to face the user and use dynamic angular scaling as they move along z ([HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout), [Apple Support](https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos)). Horizon OS uses edge handles and corner resize-from-center ([Windows](https://developers.meta.com/horizon/design/windows)). Recommendation: **spherical-shell orbit at fixed radius + radial offset + upright billboard** for windows; plane constraints for walls and axis handles.
4. **Bimanual transforms must preserve the grabbed points.** Compute the new pose from the two grab anchors, not from the object origin: scale from hand span, swing rotation from the hand-to-hand vector, optional twist around that vector, translation from the midpoint. **Re-baseline whenever a hand is added or removed** so the object never jumps. Add deadzones, rate limits, and scale clamps.
5. **Separate DOFs for precision work.** Unconstrained 6-DOF is fast for coarse placement but imprecise; DOF separation and gizmo handles improve precision at the cost of time ([Weise et al. 2016](https://dl.acm.org/doi/10.1145/2993369.2993396), [hybrid distant-manipulation study 2024](https://www.mdpi.com/2813-2084/3/1/5)). Every platform that supports serious creation exposes handles or constraints: MRTK3 BoundsControl, ShapesXR Gizmo, Gravity Sketch Selection/Gumball and Smart Move, Unity XRI grab transformers.
6. **Far-field depth needs three named modes, not one.** Offer **Pull to me** (force-pull / interactable-to-hand), **Steer at distance** (anchor-at-hand + reel), and **Ghost hand** (1:1 hand-to-interactable). Meta ships all three ([Hands Interaction Types](https://developers.meta.com/horizon/design/hands-interaction-types)); ShapesXR uses stick reel + scale; XRI exposes Force Grab and NearFarInteractor.
7. **Use non-linear reach only where it earns its fatigue.** Go-Go extends the arm beyond ~2/3 arm length but produces “gorilla arm” and precision loss; PRISM’s velocity-adaptive gain and Scaled HOMER recover precision, and Go-Go+PRISM showed roughly 2:1 precision improvement in one docking study ([Go-Go 1996](https://dl.acm.org/doi/pdf/10.1145/237091.237102), [Auteri et al. 2013](https://ijvr.eu/article/download/2859/8917)). For 2-hour productivity, ray + reel / ghost hand is usually more comfortable than repeated full-arm extension.
8. **Kinematic for UI, compliant spring/PD for “heavy” objects.** Use kinematic 1:1 for windows, handles, and precise tools. Use a mass-normalized PD / spring for heavy or colliding objects, with critical damping, force/acceleration limits, substepped physics, and collision cooldown on release. MRTK3 and Jolt both expose spring-damper parameters in a form directly compatible with this model ([MRTK3 ObjectManipulator API](https://learn.microsoft.com/en-us/dotnet/api/mixedreality.toolkit.spatialmanipulation.objectmanipulator?view=mrtkspatialmanipulation-3.2), [Jolt SpringSettings](https://jrouwe.github.io/JoltPhysics/class_spring_settings.html)).
9. **Snap with a preview and a two-radius hysteresis.** Show a translucent snapped ghost, capture inside a tight radius/angle, hold briefly, and release only outside a larger radius/angle for a sustained time. Apple’s hold-to-anchor (hold on a wall “for a moment”; window bar becomes a lock icon) is the canonical shipping example ([Apple Support](https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos)); SnapToReality showed snapping significantly faster and preferred ([Nuernberger et al. 2016](https://www.hbenko.com/publications/2016/SnapToReality_CHI2016.pdf)).
10. **Never let fingers visibly pass through objects, but do not hide the real hand either.** Users are more sensitive to visual interpenetration than to small visual-proprioceptive hand offsets ([Burns et al. 2006](https://doi.org/10.1162/pres.15.1.1)). The best-documented compromise is an **outer hand clamped to the surface plus a translucent ghost/see-through cue** for the true finger position ([Prachyabrued & Borst 2016](https://vrlab.cmix.louisiana.edu/wp-content/uploads/2025/04/Prachyabrued_Borst_GraspCues_TVCG.pdf)).
11. **Feedback is a state machine, not a pile of effects.** Meta publishes concrete timings (hover 0.3 s, press 0.08 s, release 0.1 s, cursor removal 0.5 s) and cursor behaviour (ring shrinks to ~83% with pinch strength; 3D-positioned click at the hit point) ([Ray casting specs](https://developers.meta.com/horizon/design/raycasting_specs/)). Apple’s ManipulationComponent plays system sounds at begin, handoff, and release ([ManipulationComponent](https://developer.apple.com/documentation/realitykit/manipulationcomponent)). Use a small, consistent vocabulary and avoid excess.
12. **Design the session for 2+ hours, not the demo.** Keep primary controls below heart level, within a relaxed envelope, avoid sustained pinch and repeated overhead/forward reach, use indirect input for repeated actions, keep head tilt within about ±15°, provide rest-aligned defaults and layout persistence ([Meta Hands](https://developers.meta.com/vr/design/hands), [Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices), [HIG Designing for visionOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos)).

---

## 1. Direct and indirect 3D manipulation across platforms and flagship apps

### 1.1 Comparison at a glance

| Platform / app | Selection & grab | Transform model | Handles / constraints | Feedback & notes | What to borrow |
|---|---|---|---|---|---|
| **Apple visionOS** | System gaze + pinch (indirect) or direct touch; `ManipulationComponent` supports both input kinds | One-hand translate with z-axis telescoping; one-hand rotation; two-hand scale + rotate; handoff between hands | `ReleaseBehavior` `.reset` (default) / `.stay`; per-channel `Dynamics`; constrain in `DidUpdateTransform` | Hover effects (spotlight/highlight/shader); system sounds on begin/handoff/release; `releaseBehavior`; events | System-first default; reset for inspection, stay for arrangement; branch by direct vs indirect input |
| **Meta Horizon OS / ISDK** | Near/far hand grab; pinch or palm; authored `HandGrabPose`; distance grab modes (pull / anchor / ghost hand) | `GrabFreeTransformer` (replaces deprecated one/two-grab free transformers); centroid + relative rotation for two hands; per-axis constraints | `Bounds`-free per-object constraints; `SnapInteractor`; OS edge handles + corner resize-from-center | Ghost target / ghost hand; magnetic ray; hysteresis specs; grab poses; spatial click | Hysteresis values; three distance-grab modes; grab-pose hand fitting; snap interaction architecture |
| **MRTK3** | Any interactor attach transform; any number of hands | `ObjectManipulator`: n-handed centroid, rigidbody spring smoothing | `BoundsControl` handles; `ConstraintManager` with move/rotate/scale/distance/face-user/apparent-size constraints | `BoundsControl` reveal/hide; flatten mode; `RotateAnchor` | Constraint pipeline; handle-based fine manipulation; elastic snap (MRTK2) as a reference |
| **Unity XRI 3.x** | `XRGrabInteractable`; `NearFarInteractor`; `XRRayInteractor` force grab | Grab transformers in series; two-hand free / general transformers; kinematic / velocity-tracking / instantaneous movement | Translation axes, two-handed rotation modes, scaling thresholds and clamps; ray attach manipulation | Predicted visual transform; throw smoothing; hover/select state providers | Transformer chain pattern; thresholded two-hand scaling; physics/visual split |
| **ShapesXR** | Trigger selects, grip grabs; direct dot pointer; ray mode; selection sphere resizing | Stick forward/back = ray depth; stick left/right = scale; gizmo for axis moves/rotate/scale | Gizmo handles work direct or with ray; world/object snap/grid; magnet snap to surfaces | Circular helper + magnet; press again to rotate while snapped | Explicit “select vs. carry” separation; surface magnet + rotate-while-snapped |
| **Gravity Sketch** | Grab Sphere intersects + highlight; selection tool + gumball | Smart Move constrains motion/rotation to the axis between two controllers; duplicate with snap points | Snap to objects, points, ground; Mirror with parametric sync; Precision Move | Contextual measurements; cancel grab with off-hand trigger | Two-hand axis alignment; snap-point feedback; parametric operations |
| **Bezel** | Mostly system window manipulation (pinch-drag handles on visionOS) | Resizable/positionable 3D phone model | None beyond system resize | Realistic lighting, shadows, presence; wireless mirror | Treat important panels as physical objects with light/shadow grounding |
| **Immersed** | Controller ray / pointer; handles on window chrome | Move, resize, curve; snap to grid; multi-screen layout | Per-screen handles; arrangement settings; lock in space | Curved/flat; up to 5 screens; persistent layouts | Handles for x/y, separate scale, curvature, layout persistence |
| **Virtual Desktop** | Controller pointer; grip grab/resize | Move/resize screen; top-bar sliders for height/distance/curve/size; pointer stabilization | Head lock; reset view | Grip-drag; sliders for precision; focus on low-latency desktop | Combine coarse direct grab with numeric/slider fine tuning |
| **Horizon Workrooms** *(discontinued 16 Feb 2026)* | Controller/pointer | Resized/moved virtual screens; saved adjustments | Control bar | Historical reference only | Layout persistence; do not cite as current platform |

---

### 1.2 Apple visionOS / RealityKit

#### System windows and volumes

visionOS is the strongest reference for **window manipulation as a first-class system behaviour**:

- A standard window has a system-managed glass background, a **window bar** for moving, a close button, and **resize controls at the bottom corners** that appear when a person looks at a corner ([HIG Windows](https://developer.apple.com/design/human-interface-guidelines/windows), [Apple Support](https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos)).
- **Dynamic scale** is the default for windows: as the window moves farther away, the system increases its physical scale so it maintains roughly constant angular size; **fixed scale** is used for volumes and physical-object representations ([HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout), [`WorldScalingBehavior`](https://developer.apple.com/documentation/swiftui/worldscalingbehavior)). A default window is 1280×720 pt, opens about 2 m away, and has an apparent width of about 3 m. That number is a useful anchor for “comfortable default”: **do not open a dense UI panel at arm’s length**.
- Windows **reorient to face the user when moved**; an independent developer replicating system behaviour also notes that the window bar disappears during drag and the scene becomes semi-transparent while moving ([Cult of Mac summary of WWDC23 “Principles of spatial design”](https://www.cultofmac.com/news/apple-explains-how-spatial-user-interfaces-work-in-visionos), [Step Into Vision](https://stepinto.vision/articles/deep-dive-into-manipulation-on-visionos/), [Olbrich window-bar modifier](https://gist.github.com/drewolbrich/3c48b9851423d7128af85e1c4c136ed5)).
- On visionOS 26+, dragging a window bar to a nearby vertical surface and **holding it in place “for a moment”** anchors it to that surface; the window bar is replaced by a lock icon. Dragging it away unlocks it. A window can be locked in space via the close-button menu ([Apple Support](https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos)). This is a shipping **dwell-to-anchor + wall-normal alignment + visual state swap** pattern.
- HIG guidance: avoid too many windows, keep important content near the centre of the field of view, avoid moving large windows quickly, and consider translucency or lower contrast when a large window moves ([HIG Windows](https://developer.apple.com/design/human-interface-guidelines/windows), [HIG Motion](https://developer.apple.com/design/human-interface-guidelines/motion)).

#### RealityKit `ManipulationComponent` (visionOS 26+)

`ManipulationComponent` is the platform’s consolidated 3D manipulation primitive ([Apple docs](https://developer.apple.com/documentation/realitykit/manipulationcomponent), [WWDC25 session 274](https://developer.apple.com/videos/play/wwdc2025/274/), [Step Into Vision deep dive](https://stepinto.vision/articles/deep-dive-into-manipulation-on-visionos/)):

- One line: `entity.components.set(ManipulationComponent())`, or `ManipulationComponent.configureEntity(entity, hoverEffect:allowedInputTypes:collisionShapes:)`, which also adds `CollisionComponent`, `InputTargetComponent`, and a `HoverEffectComponent`.
- Behaviours: pinch-and-hold to move; **translation telescopes along the user’s z-axis**, so a far object can be drawn closer; hand rotation rotates the object; two hands scale and rotate; **handoff between hands** is supported.
- `releaseBehavior`: `.reset` is the default and animates the object back to its initial pose relative to the parent; `.stay` leaves it where the user put it ([`releaseBehavior`](https://developer.apple.com/documentation/realitykit/manipulationcomponent/releasebehavior-swift.property)). This “inspect, then it returns” default is brilliant for display/inspection and should not be copied blindly for arrangement tasks.
- `dynamics`: independently disable translation (`translationBehavior`), one-hand rotation (`primaryRotationBehavior`), two-hand rotation (`secondaryRotationBehavior`), scaling (`scalingBehavior`), and tune `inertia` (WWDC25 shows `.high` inertia to make an object “feel super heavy”).
- `audioConfiguration = .none` disables system sounds; `ManipulationEvents` (`WillBegin`, `DidUpdateTransform`, `DidHandOff`, `WillRelease`, `WillEnd`) let you add spatial custom audio or clamp transforms. `ManipulationComponent.HitTarget(redirectedEntity:)` routes input from one entity to another.
- Input kind and chirality are exposed (`event.inputDeviceSet`), allowing **mode-dependent behaviour**: e.g., direct touch moves a chess piece on the board, indirect pinch picks it up to inspect ([Step Into Vision](https://stepinto.vision/articles/deep-dive-into-manipulation-on-visionos/)).
- Known caveats: docs warn the system writes the entity transform directly; if you need your own transform, manipulate a subentity or subscribe to events. Developer reports also note occasional translation bugs across room changes ([Step Into Vision](https://stepinto.vision/articles/deep-dive-into-manipulation-on-visionos/)).

#### Lower-level SwiftUI/RealityKit gestures

Before `ManipulationComponent`, apps composed `DragGesture` (`translation3D`), `MagnifyGesture` (`magnification`), and `RotateGesture3D` (`rotation`, optionally `constrainedToAxis:`) simultaneously, cached the initial transform on first change, and applied transforms in a coordinate space converted from `.local`/`.global` to `.scene` ([WWDC23 session 10113](https://developer.apple.com/videos/play/wwdc2023/10113/), ["Creating an interactive 3D model in visionOS" sample](https://apple-docs.everest.mt/docs/visionos/creating-an-interactable-3d-model-in-visionos/), [TaAT gesture example](https://note.com/taatn0te/n/n09edb2da074b?hl=en)). Key lessons:

- Axis-constrained rotation is available out of the box via `RotateGesture3D(constrainedToAxis:)`; use it for turntables, dials, and upright-only panels.
- Clamp scale and position at gesture time; wall colliders can be bypassed by direct drag, so explicit clamping is needed ([TaAT example](https://note.com/taatn0te/n/n09edb2da074b?hl=en)).
- `targetedToAnyEntity()` and `InputTargetComponent` + `CollisionComponent` are mandatory for entity-targeted gestures.
- **Hover effect** (`HoverEffectComponent`) is a core, low-cost affordance: default **Spotlight** (feathered, follows gaze/touch), **Highlight** (uniform glow + spotlight), or **Shader** (custom material with `HoverState` inputs `Intensity`, `Position`, `Time Since Hover Start`, `Is Active`) ([HoverEffectComponent](https://developer.apple.com/documentation/realitykit/hovereffectcomponent), [WWDC24 10103](https://developer.apple.com/videos/play/wwdc2024/10103)). HIG “Eyes” says hovering on visionOS is driven by gaze and that custom hover effects should be used sparingly to mark special moments ([HIG Eyes](https://developer.apple.com/design/human-interface-guidelines/eyes)).

**Takeaway for a cross-platform app:** copy the *behaviour model* — system-level window chrome, object-level manipulation with reset/stay, per-channel enable flags, handoff, and events for custom feedback — rather than any single API.

---

### 1.3 Meta Horizon OS / Interaction SDK

#### Grab model and interactors

Meta’s hand interactions split cleanly into near and far, hands and controllers ([Choosing a grab type](https://developers.meta.com/horizon/documentation/unity/unity-isdk-choosing-grab-type)):

| | Near field (arm’s reach) | Far field |
|---|---|---|
| **Hands** | `HandGrabInteractor`: rigidbody overlap + per-finger detection; authored `HandGrabPose`; pinch/palm/all | `DistanceHandGrabInteractor`: conical frustum selection; same `HandGrabPose` / finger rules; default **Pinch** |
| **Controllers** | `GrabInteractor` | `DistanceGrabInteractor` (both rely on `ISelector`) |
| **Experimental** | `TouchHandGrabInteractor`: per-joint sphere overlap; procedural collider-based poses instead of authored poses | — |

Key implementation details from the hand-grab docs ([Hand Grab Interactions](https://developers.meta.com/horizon/documentation/unity/unity-isdk-hand-grab-interaction)):

- **Grab types:** pinch (thumb + index) for small/precise objects and handles; palm/power grab for larger or heavier objects; both can be enabled on the same object.
- **Finger rules:** each finger is Required / Optional / Ignored; unselect mode is `All Released` or `Any Released`. Pinch example: thumb + index Optional, `Any Released`.
- **`HandGrabPose`:** defines where the **wrist** anchors relative to the object, optional `HandPose` (fingers `Free`, `Constrained`, or `Locked`), and optional `IGrabSurface` allowing grabs anywhere along a surface. It is recommended to supply scale keys at **0.70** and **1.30** around the default so hands of different sizes fit ([Create a HandGrab Pose](https://developers.meta.com/horizon/documentation/unity/unity-isdk-create-handgrab-poses-mac)).
- **`Position Rotation Weight`:** for small/mid objects, weighting rotation similarity higher reduces wrist motion because the snapped hand pose is closer to the user’s current hand orientation. This is an under-appreciated knob for comfort.
- **Runtime posing:** `SyntheticHand` overrides wrist and joint data during a grab; `HandGrabUseInteractable` interpolates **relaxed** and **tight** hand poses with use progress and a strength deadzone, useful for squeeze/trigger-style tools. Controller-driven hands should use `FingerRawPinchInjector` for reliable pinch reads.
- **Transitions:** ISDK and Meta design guidance emphasize **gesture switching** — start with a pinch and transition to a palm grab (or vice versa) without dropping the object ([Grab best practices](https://developers.meta.com/horizon/design/grab_bp)).
- **Distance-grab modes** ([Hands Interaction Types](https://developers.meta.com/horizon/design/hands-interaction-types), [Ray casting](https://developers.meta.com/horizon/design/raycasting_usage)):
  1. **Interactable to Hand** — object flies to the hand and stays attached (force-pull; best for inspection/tools).
  2. **Anchor at Hand** — object keeps its distance/orientation relative to the hand and is “steered” (best for coarse placement at distance).
  3. **Hand to Interactable** — a **ghost hand** appears at the object and manipulates it 1:1 in place (best for precise distant docking).

#### Transformer architecture

- `Grabbable` owns one-grab and two-grab transformer slots. **`GrabFreeTransformer`** is the default and now handles both one-hand and two-hand grabs; `OneGrabFreeTransformer` and `TwoGrabFreeTransformer` are **deprecated in favour of it** ([Interaction SDK Grabbable](https://developers.meta.com/vr/documentation/unity/unity-isdk-grabbable/), [Two-handed grab](https://developers.meta.com/vr/documentation/unity/unity-isdk-two-handed-grab-interaction/)).
- **One hand:** position and rotation follow the hand. **Two hands:** position follows the **centroid** of grab points; rotation is computed from relative hand movement; **scale is locked at 1:1 by default** until scale constraints are unlocked (or given min/max, e.g. 0.5–2.0).
- To enable two-handed interaction, `Max grab points` must be ≥2 (or -1) and `Transfer on second selection` must be **off** so the second hand adds a grab point rather than replacing the first.
- `TwoGrabRotateTransformer` rotates about a **pivot** using the change of the two pointables about that pivot, with optional min/max constraints. `TwoGrabPlaneTransformer` moves and scales on a **given plane** and rotates about a given axis, with position/scale constraints ([Grabbable docs](https://developers.meta.com/vr/documentation/unity/unity-isdk-grabbable/)). These are exactly the “DOF-separated” options needed for windows, wall placement, and floor movement.
- **Kinematic vs physics:** Meta design docs describe kinematic 1:1 as standard for UI panels and simple tools, and physics-based as “heavy” with mass, velocity, and environment collision ([Grab usage](https://developers.meta.com/horizon/design/grab_usage)).

#### Distance grab and snap specs

Meta publishes unusually concrete specs ([Grab specs](https://developers.meta.com/horizon/design/grab_specs)):

| Mechanism | Spec |
|---|---|
| Far cone cast | start 0.05 m; max 5 m; **10° targeting cone**, 100 ms dwell to become candidate; **20° untargeting cone** |
| Magnetic ray visual | 3 mm radius cylinder; 0.2 m fade at each end; white 80% alpha; quadratic Bézier bending to target |
| Ghost target (pull preview) | translucent copy, BCBCBC at 25% opacity + solid white outline; moves toward hand at 10 m/s with ease-in-out |
| Ghost hand (manipulate in place) | translucent hand, BCBCBC at 25% opacity + solid white outline; aligned as if already grabbing |
| Direct pinch | 0.05 m sphere between strongest pinching fingers; start **0.016 m**; release at **0.03 m** max or **0.02 m** above minimum; hover enter **0.05 m**, exit **0.08 m** |
| Direct palm | curl strength 0–1; start **0.9**, release **0.85**; hover enter **0.08 m**, exit **0.10 m** |
| Hybrid hover | enter **0.01 m**, exit **0.08 m** |
| Grab handles | 31 handle segment types for panels/objects: edge (one-axis resize), corner (proportional resize), title bar (move), rotation |

`SnapInteractor` is attached to the **object** that should snap, not to the hand. It hovers while the pointable element has selecting pointers and snaps to the best `SnapInteractable` pose once there are no more selecting pointers. `DistanceThreshold` prioritizes between candidates; optional timeout interactable returns an unheld object after N seconds. A `MovementProvider` customizes the snap path/speed/easing, and `ISnapPoseDelegate` supports multiple slots in one interactable (board cells, inventory) ([Snap interactions](https://developers.meta.com/horizon/documentation/unity/unity-isdk-snap-interaction), [SnapInteractor API](https://developers.meta.com/horizon/reference/interaction/v203/class_oculus_interaction_snap_interactor)).

#### Horizon OS window affordances

- **Display bar** below the centre of a display layout repositions a group; **control bar** below a window handles Follow Me, Theater View, Pin to Space, and Close. Both are placed below centre for ergonomics and handedness ([Windows](https://developers.meta.com/horizon/design/windows)).
- **Edge handles** appear on all four edges when hovering just outside the window; **corner resize handles resize from the centre**, reducing hand travel ([Windows](https://developers.meta.com/horizon/design/windows), [Meta Quest help](https://www.meta.com/help/quest/542427545314119/)).
- Panels should face the user when repositioned: auto-update pitch and yaw, **hold roll constant**; free rotation is opt-in ([Hands 3D best practices](https://developers.meta.com/horizon/design/hands-3d-best-practices/)).

**Takeaway:** Meta is the most complete public reference for **hand-grab ergonomics** (poses, thresholds, hysteresis, ghost affordances, distance modes, snap architecture). Adopt the numbers as initial defaults, then tune with your own hand-size and tracking-latency tests.

---

### 1.4 MRTK3 (and the MRTK2 elastic legacy)

MRTK3 splits responsibilities cleanly: interactors produce well-behaved attach transforms; `ObjectManipulator` applies transformations and constraints ([Object Manipulator](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-spatialmanipulation/packages/spatialmanipulation/object-manipulator)).

- **n-handed manipulation:** any number of interactors; geometric **centroid** of participating attach transforms drives multi-handed movement. Single-hand-only is enforced with XRI `Selection Mode = Single` ([Object Manipulator](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-spatialmanipulation/packages/spatialmanipulation/object-manipulator)).
- **Physics smoothing:** when manipulating rigidbodies, `ObjectManipulator` exposes `SpringDamping` (1.0 = critical damping), `SpringForceLimit` (maximum acceleration to prevent trembling when pushing against static geometry), `SpringForceSoftness` / `SpringTorqueSoftness` (time scale / oscillation period of the damped spring), `ApplyTorque`, plus move/rotate/scale lerp times and frame-rate-independent smoothing ([ObjectManipulator API](https://learn.microsoft.com/en-us/dotnet/api/mixedreality.toolkit.spatialmanipulation.objectmanipulator?view=mrtkspatialmanipulation-3.2)).
- **Caveat:** `ObjectManipulator` does not track controller velocity; for precise fast one-handed throws, use XRI `XRGrabInteractable` instead ([ObjectManipulator API](https://learn.microsoft.com/en-us/dotnet/api/mixedreality.toolkit.spatialmanipulation.objectmanipulator?view=mrtkspatialmanipulation-3.2)).
- **`BoundsControl`:** automatically-sized bounds with prefab handles; clicking the bounds without dragging toggles handles (`DragToggleThreshold`, `ToggleHandlesOnClick`); `FlattenMode` Auto/Always/Never for 2D content; `RotateAnchor = BoundsCenter` avoids orbiting around an off-centre object origin; uniform or non-uniform scale; `MinMaxScaleConstraint` is strongly recommended ([BoundsControl](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-spatialmanipulation/packages/spatialmanipulation/bounds-control)).
- **`ConstraintManager`:** auto or manual selection, explicit execution order, constraints filter by one/two-handed and near/far. Built-ins include `FaceUserConstraint`, `FixedDistanceConstraint`, `MaintainApparentSizeConstraint`, `MoveAxisConstraint`, `MinMaxScaleConstraint`, `RotationAxisConstraint`; custom constraints subclass `TransformConstraint` and implement `ApplyConstraint` ([Constraints](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-spatialmanipulation/packages/spatialmanipulation/constraint-manager)).
- **MRTK2 Elastics (historical but valuable):** a damped harmonic oscillator per transform channel with `Drag`, `SnapK`, `EndK`, `HandK`, `Mass`; 3D volume extents with `SnapRadius`, `SnapPoints`, `RepeatSnapPoints`, `UseBounds`, `StretchBounds`; quaternion extents with arc-angle snap radii. Elastics continue after manipulation ends, enabling settle/snap-back animation ([Elastic system](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk2/features/experimental/elastic-system?view=mrtkunity-2022-05)). MRTK3 notes the constraints system is not yet a full elastic refactor.

**Takeaway:** MRTK3 is the best conceptual template for an **interaction algebra** — transform + constraints + handles + springs — independent of rendering engine.

---

### 1.5 Unity XRI 3.x

- `XRGrabInteractable` applies a pose and local scale computed by a chain of `IXRGrabTransformer`s; default `XRGrabInteractable` lists separate **single** and **multiple** grab transformer lists. Transformers run in order and pass the refined pose/scale to the next transformer ([XR Grab Interactable 3.2](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/xr-grab-interactable.html)).
- `XRGeneralGrabTransformer` (default) supports unconstrained move/rotate with one or two interactors, optional two-hand scaling, per-axis translation constraints, `scaleMultiplier`, `thresholdMoveRatioForScale` (fraction of relative hand displacement required before scaling starts), `clampScaling`, min/max scale ratios, and `TwoHandedRotationMode` (`FirstHandDirectedTowardsSecondHand`, `FirstHandOnly`, `TwoHandedAverage`) ([XRGeneralGrabTransformer API](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/api/UnityEngine.XR.Interaction.Toolkit.Transformers.XRGeneralGrabTransformer.html)). `XRDualGrabFreeTransformer` supports unconstrained multi-interactor move/rotate ([XRI docs](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.6/manual/xr-grab-interactable.html)).
- **Movement types:** `Velocity Tracking` (physics-friendly, can lag), `Kinematic` (collides, follows target via rigidbody), `Instantaneous` (lowest latency, passes through colliders). `Predicted Visuals Transform` drives the visual child every frame while the physics body is free of collisions, then hands rendering back to the rigidbody on contact — an elegant solution to physics/render-rate mismatch ([XR Grab Interactable 3.2](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/xr-grab-interactable.html)).
- **Throw:** `Throw On Detach`, `Throw Smoothing Duration` (e.g., 0.25 s averaged over up to 20 previous frames), `Throw Smoothing Curve` (flat 1.0 by default), linear/angular velocity scale, gravity override. `Reinitialize Every Single Grab` avoids reverting to the original one-hand attach pose after releasing the second hand.
- **Far interaction:** `XRRayInteractor` supports `Force Grab` (object moves to hand instead of staying distant), `Manipulate Attach Transform` with thumbstick translate/rotate, sphere/cone cast hit detection, straight/projectile/Bézier line ([XR Ray Interactor 3.2](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/xr-ray-interactor.html)).
- **`NearFarInteractor`** combines near sphere caster and far curve caster. Its default attach controller implements **distance-based velocity scaling on motion to pull objects toward the user** with hand and controller tracking. Current limitation: joystick control of attach transform translation/rotation/scaling is not supported there; use `XRRayInteractor` for that ([Near-Far Interactor 3.2](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/near-far-interactor.html)).

**Takeaway:** XRI’s **composable transformer chain + explicit movement type + physics-visual split** is the most portable software architecture of the four. PICO 4 Ultra’s Unity OpenXR path explicitly supports XRI 3.0+ and the Hand Interaction Profile.

---

### 1.6 Flagship creative/productivity apps

#### ShapesXR

ShapesXR uses a clear split between **select** and **carry**: trigger selects, grip grabs ([Basic manipulation](https://learn.shapesxr.com/objects-manipulation/basic-manipulation)).

- Direct mode: touch with trigger to select, or hold grip and pull to grab. Small/flat objects: approach until a **dot pointer** appears for precise selection. Selection sphere can be resized with the stick; multi-select by touching objects one by one or drawing a line; non-dominant trigger adds/removes.
- Ray mode: hover + trigger selects; grip grabs. **Stick forward/back moves the grabbed object closer/farther along the ray; stick left/right scales.**
- **Gizmo**: B/Y toggles; local or world coordinates; handles work directly or with the ray; hover a handle then grab with grip ([Gizmo](https://learn.shapesxr.com/objects-manipulation/gizmo)).
- **Snapping**: World, Object, or All; grid size adjustable; world grid or object surfaces/anchors. For surface snap: move close until a **circular helper** appears, press **Magnet** to snap, press again to rotate while snapped, release trigger to confirm; magnet works even with snapping disabled ([Snapping](https://learn.shapesxr.com/objects-manipulation/snapping)).
- **Lesson:** separate selection from carry; make depth and scale explicit stick actions; offer an explicit Magnet modifier with a visual helper and a “snap → rotate → confirm” sub-state.

#### Gravity Sketch

Gravity Sketch is the most sophisticated “two-controller instrument” reference:

- **Grab Sphere**: transparent sphere (or cube) around dominant hand; intersections highlight; squeeze and hold grab trigger; stick up/down resizes the grab volume; stick left/right switches sphere/cube; off-hand trigger cancels a grab and returns the object to its original place ([Grab](https://help.gravitysketch.com/hc/en-us/articles/5912669405213-grab)).
- Selection tool + gumball for precision moves/rotation/resize ([Move Objects](https://help.gravitysketch.com/hc/en-us/articles/5912674177309-move-objects)).
- **Smart Move**: align the non-dominant controller behind/in front of the dominant one along the desired axis, “like holding onto a rope”; when aligned, a preview axis appears and linear motion is constrained to that axis; twisting the two controllers inward/outward rotates around the axis; duplicate places copies at snapping points; Contextual Measurements shows live values ([Smart Move](https://help.gravitysketch.com/hc/en-us/articles/5902584110109-Smart-Move)).
- Snapping control points to objects, splines, points, or stage floor with red highlights; Mirror keeps parametric synchronization until baked ([Snapping](https://help.gravitysketch.com/hc/en-us/articles/5912976033693-Snapping), [Mirror](https://help.gravitysketch.com/hc/en-us/articles/5912776412445-mirror)).
- **Lesson:** **two-hand alignment as an implicit mode switch** is a powerful no-menu axis-lock interaction; preview feedback (the axis line) is what makes it learnable.

#### Bezel

Bezel on visionOS mirrors an iPhone/iPad into a **realistic 3D device model** that responds dynamically to room light and casts shadows; users can resize and position it around them, in portrait or landscape, and share it in a call ([Nonstrict launch post](https://nonstrict.eu/blog/2024/launching-bezel-for-vision), [Bezel for visionOS](https://nonstrict.eu/bezel/vision)). It is not a general 3D manipulation UI — resizing and moving rely on visionOS window mechanics — but it demonstrates two portable ideas:

- **Object presence through grounding:** contact shadows and lighting coherence make a flat mirror feel physically present.
- **Legibility as a first-class manipulation outcome:** allowing a phone-sized object to become “larger than life” is itself a core feature. This is the dynamic/angular-scale principle applied to content.
- Limitation: the mirrored phone is view-only; users cannot control the phone from the headset, and resizing depends on system window handles. Product reviews in the App Store show that users expect direct manipulation (resizing, following the real phone); being explicit about what is static vs. draggable matters ([App Store listing](https://apps.apple.com/us/app/bezel-spatial-phone-mirroring/id6476657945)).

#### Immersed, Virtual Desktop, horizon Workrooms

- **Immersed:** up to five virtual monitors (plan-dependent), each can be flat or curved, positioned, resized, and rotated; community documentation and a Brown VR wiki describe monitor manipulation via orange zones at the top (move), top-right corner (resize), and right side (curvature), plus snap-to-grid and arrangement settings ([FAQ](https://immersed.com/faq), [Brown VR Wiki](https://www.vrwiki.cs.brown.edu/vr-visualization-software/collaborative-workspaces/immersed), [setup guide](https://note.com/snowman882/n/nef66029e4de6?hl=en)). Bezel-like physical fidelity is not the point; **persistent multi-screen layouts** are.
- **Virtual Desktop:** hold grip to grab/move/resize the screen; click above the screen for height, distance, curve, size, head-lock, transparency, reset; pointer stabilization damps controller shake; hand tracking supported on Quest. Community guides describe grip-drag moving the screen on an arc around the user, tilting to rotate, and separate sliders for numeric adjustment ([Virtual Desktop guide](https://xrguidebook.com/guides/virtual-desktop/), [VR Discord guide](https://vrdiscord.com/guides/quest-wireless/virtualdesktop.html)). The **coarse direct grab + precise slider** combination is worth copying for long-session productivity.
- **Horizon Workrooms:** discontinued as a standalone app on **16 February 2026**; Meta Quest Remote Desktop remains ([Meta support](https://www.meta.com/help/quest/2464765133873078/)). Historically, its May 2024 update added virtual-screen resize/height/distance with automatic save; treat it as a design reference for **saved per-user screen layouts**, not as a live platform.

---

### 1.7 Depth and rotation techniques for distant objects

#### 1.7.1 The four sub-problems

Distant manipulation conflates four independent tasks: **selection**, **translation in depth**, **rotation**, and **fine placement**. Good systems expose each with a dedicated affordance or mode; bad systems overload wrist/arm motion so tilting to move vertically also rotates and changes depth (the ray “lever-arm” problem) ([Bowman & Hodges 1997](https://www.cise.ufl.edu/research/lok/teaching/ve-s07/papers/grab.pdf)).

#### 1.7.2 Technique comparison

| Technique | Depth control | Precision | Fatigue | Best use | Key sources |
|---|---|---|---|---|---|
| **Ray + fishing reel** | Dedicated stick/buttons/scroll change ray length | Medium; improved by nonlinear reel gain | Low (arm can rest) | Inspect/reposition objects at 1–4 m; selection in cluttered scenes | [Bowman & Hodges 1997](https://www.cise.ufl.edu/research/lok/teaching/ve-s07/papers/grab.pdf), [ShapesXR](https://learn.shapesxr.com/objects-manipulation/basic-manipulation) |
| **Interactable to hand (force-pull / ghost target)** | Object flies to hand; depth = hand’s depth | Low during travel, then near-field 1:1 | Low after arrival | Bringing tools/objects into working range; gaze + pinch | [Meta Grab specs](https://developers.meta.com/horizon/design/grab_specs), [Eye-tracked force pull 2025](https://dl.acm.org/doi/full/10.1145/3723498.3723695) |
| **Anchor at hand (steer at distance)** | Object keeps hand-relative distance; radial hand motion changes depth directly | Medium-low at large distances | Medium | Coarse placement of windows/objects at 1.5–3 m | [Meta Ray casting](https://developers.meta.com/horizon/design/raycasting_usage), [XRI NearFar](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/near-far-interactor.html) |
| **Ghost hand / Hand to interactable** | Ghost hand sits at object; local 1:1 motion | High (object is close to eyes, motion 1:1) | Low | Precise docking/alignment at distance | [Meta Grab specs](https://developers.meta.com/horizon/design/grab_specs) |
| **Go-Go (non-linear arm extension)** | Physical hand distance beyond threshold maps non-linearly to reach | Poor beyond threshold; can be disabled at distance | High (“gorilla arm”) | Seamless near→far reach for short tasks; not long sessions | [Poupyrev et al. 1996](https://dl.acm.org/doi/pdf/10.1145/237091.237102), [Reaching further 2025](https://link.springer.com/article/10.1007/s10055-025-01189-y) |
| **HOMER** | Ray selects; hand manipulates with scaled gain | Better than ray/Go-Go; scaling amplifies hand error | Medium | Distant object positioning when arm movement is acceptable | [Bowman & Hodges 1997](https://www.cise.ufl.edu/research/lok/teaching/ve-s07/papers/grab.pdf) |
| **PRISM / Scaled HOMER** | Velocity-adaptive C/D gain: slow = fine, fast = direct | High | Same as base technique | Precision docking, fine alignment | [Frees et al. 2007](https://dl.acm.org/doi/10.1145/1229855.1229857), [Auteri et al. 2013](https://ijvr.eu/article/download/2859/8917) |
| **BMSR / near-field replica + hybrid** | Manipulate a scaled nearby replica or switch to Scaled HOMER | High accuracy, more time | Low–medium | Distant complex transforms needing depth clarity | [Hybrid distant manipulation 2024](https://www.mdpi.com/2813-2084/3/1/5) |

#### 1.7.3 Fishing reel (reel depth)

After grabbing with a ray, the object sits at ray distance `r`. Each frame:

```text
r <- clamp(r + k_reel * g(stick_y) * dt, r_min, r_max)
p_obj = p_ray_origin + r * d_ray + lateral_offset
```

Recommended refinements:

- **Separate intent from jitter:** deadzone the stick within ±0.05, use an exponential curve `g(s) = sign(s) * |s|^2` so fine adjustment near centre is slow and large moves are fast.
- **Absolute vs incremental:** incremental integration avoids jumps on grab; store `r0` and use `r = r0 * exp(alpha * integral(s dt))` for perceptually even zooming.
- **Near-surface fade:** Meta’s ray visual only extends 0.25 m by default and fades over the last 5 cm before a surface, while the hit-test ray reaches 10 m ([Ray casting specs](https://developers.meta.com/horizon/design/raycasting_specs/)). The cursor/ring at the hit point is the primary distance cue, not a long laser.
- **Hybrid**: when `r` drops below arm’s reach, switch to near-field manipulation with no jump (objects stays in hand/ray plane); when pushing back out, return to reel.

#### 1.7.4 Force-pull and eye-tracked “pick”

The 2025 “Jedi Force Pull” study compared eye-tracked selection + pinch-to-grab (object flies to hand), distance hand grab, and close-up grabbing. Eye-tracked force-pull outperformed both hand-based methods on multiple metrics ([FDG 2025](https://dl.acm.org/doi/full/10.1145/3723498.3723695)). Meta’s own distance grab ships a **ghost-target hover preview** of the object at the hand before selection ([Grab specs](https://developers.meta.com/horizon/design/grab_specs)). Design rules:

- Preview the **destination** (ghost target) or a **tether line** from object to hand; never teleport an object without showing where it will land.
- Use a fast ease-in-out arrival (Meta uses 10 m/s preview motion); keep origin marker/ghost for 1–2 s so the user does not lose spatial memory.
- After arrival, switch to near-field grab modes (palm for large, pinch for small) and let the user keep the object or drop it.
- Force-pull is not a substitute for precise placement: use it to bring the object near, then place.

#### 1.7.5 Go-Go, HOMER, PRISM and Scaled HOMER math

**Go-Go** ([Poupyrev et al. 1996](https://dl.acm.org/doi/pdf/10.1145/237091.237102)): let `r` be physical hand distance from a torso/shoulder origin, `D = 2/3 L_arm` (paper chose 2/3 of arm length as comfortable reach):

```text
R_v(r) = r,                              r <= D
R_v(r) = r + k * (r - D)^2,              r > D
```

Choose `k` (in inverse-length units) so that full extension reaches the scene’s far bound; the function is C¹ at `D`, so the transition is smooth. Known costs: precision degradation (a small hand motion covers a large virtual distance) and sustained arm extension. Practical improvements from later work: allow the user to **freeze/clutch** the extension while manipulating at distance, and combine with PRISM gain ([Auteri et al. 2013](https://ijvr.eu/article/download/2859/8917)). Note that the 2025 “Hand Gliding” velocity-to-velocity technique removed the need for torso tracking and performed well at greater distances, though ray-aided techniques (HOMER, Laser Gliding) were best overall for speed and comfort ([Reaching further 2025](https://link.springer.com/article/10.1007/s10055-025-01189-y)).

**HOMER** ([Bowman & Hodges 1997](https://www.cise.ufl.edu/research/lok/teaching/ve-s07/papers/grab.pdf)): ray-select, then attach the object to the virtual hand with a displacement gain derived from the initial distance ratio. Moving the hand back to the body can bring the object in; some variants simply place the virtual hand at the object via ray and use a 1:1 relative offset. HOMER is faster and more precise than ray-only or Go-Go for remote placement.

**PRISM / Scaled HOMER** ([Frees et al. 2007](https://dl.acm.org/doi/10.1145/1229855.1229857)): dynamically change control-to-display gain with hand speed. A practical mapping:

```text
u = clamp(||v_hand|| / v_ref, 0, 1)
g(u) = g_min + (g_max - g_min) * smoothstep(0, 1, u)   // e.g. g_min 0.35–0.5, g_max 1.0, v_ref 0.4–0.8 m/s
p_obj += g(u) * delta_p_hand
```

When closing on a target and slowing down, gain drops and the same hand motion produces finer object motion; fast transit stays near 1:1. Scaled HOMER combines HOMER with PRISM. In a Go-Go+PRISM docking study, precision improved nearly 2:1 over Go-Go alone ([Auteri et al. 2013](https://ijvr.eu/article/download/2859/8917)).

**BMSR + hybrid (2024):** a near-field scaled replica manipulated bimanually (1–3 DOF translation, uniform and anchored scaling, 1-DOF and 3-DOF rotation, 6-DOF) was more accurate and economical than Scaled HOMER but slower; participants **preferred the hybrid** that let them switch between BMSR and Scaled HOMER depending on whether they needed accuracy or speed ([MDPI 2024](https://www.mdpi.com/2813-2084/3/1/5)). This is strong evidence for offering **coarse and fine modes** rather than one universal far-manipulation scheme.

#### 1.7.6 Rotation: wrist twist vs. trackball / arcball vs. two-hand twist

| Method | Mapping | Strength | Weakness | Use |
|---|---|---|---|---|
| **Grab-and-twist (wrist/forearm)** | `R_obj = R_hand * R_hand0^{-1} * R_obj0` | Most natural when holding an object; zero extra UI | Forearm pronation/supination limits cause clutching; hand-tracking occlusion/noise; arm fatigue at distance | Near-field handheld objects, inspection |
| **Two-hand twist / grab-and-twirl** | Rotate line between hands in yaw/pitch; twist around the hand axis for roll | Clear for large yaw/roll; bimanual division of labour | High-DOF combined with scaling; imprecise for small adjustments | Large objects, panels, coarse rotation |
| **Virtual trackball / arcball** | Pointer/hand delta maps to a virtual sphere; axis = normalized cross product of consecutive sphere points, angle from arc length | Efficient for far objects; fewer clutches; no arm movement | Spatial mapping must be learned; rim discontinuities for arcball unless clamped | Distant object inspection, ray/thumbstick rotation |
| **Gizmo arc rings / axis handles** | Drag a ring or axis handle; snap to increments | Highest precision; explicit axis | Mode switch; more UI | Final alignment, CAD, architecture |
| **Axis-constrained action** | Lock to one world/object axis (`RotateGesture3D(constrainedToAxis:)`, MRTK `RotationAxisConstraint`, MRTK3/ShapesXR rings) | Prevents unintended tilt/roll | Requires selecting an axis/mode | Upright panels, wheels, doors, furniture yaw |

**Evidence:**

- A CHI 2023 study built **virtual trackballs** (Arcball and Two-axis Valuator) on a VR controller trackpad. Participants were faster with **Arcball** than with regular arm/wrist rotation and with the two-axis valuator on the dice task; Arcball also cut clutching from about 3.5–4.2 to 1.5–2.0 times per task ([Virtual Trackball CHI 2023](https://dl.acm.org/doi/10.1145/3544549.3585682)).
- **TwinSpin (UIST 2025)** used two mini-trackballs (thumb + index) for in-hand 3-DOF rotation: significantly lower arm travel/rotation, lower physical demand and fatigue, and ~6.5% faster than wrist-arm rotation ([TwinSpin](https://dl.acm.org/doi/10.1145/3746059.3747735)). The lesson for bare hand/controller-free systems: **let fingers/thumb and a virtual ball carry rotation**, rather than requiring large arm sweeps.
- **DOF separation** (VRST 2016) showed explicit 6-DOF separation via widgets improves precision at the cost of time; PRISM was faster but less precise for fine placement ([Weise et al. 2016](https://dl.acm.org/doi/10.1145/2993369.2993396)).
- **SnapSteer (2025)** gives the non-dominant hand the job of selecting which DOFs are constrained while the dominant hand moves — faster than 6-DOF control and one-handed Robot Telekinesis, with comparable workload ([SnapSteer](https://dl.acm.org/doi/10.1145/3756884.3765996)). A good pattern for “hold object in one hand, constrain axis with the other.”

**Arcball math (for far objects and ray grabs):**

```text
// Map pointer/hand offset to a virtual sphere centered on the object pivot.
// p0, p1 are points on/inside the unit sphere in camera-space (projected from the grab point tangent plane).
v = cross(p0, p1)              // rotation axis in camera space
s = ||v||
c = dot(p0, p1)
angle = atan2(s, c)            // small-angle safe; arc length on the sphere
R_delta = axis_angle(v / s, angle)   // if s > epsilon else identity
R_obj = R_delta * R_obj
```

- Apply a deadzone (e.g., ignore `< 1.5–2°` increments) and optional axis snap: if the rotation axis lies within ~12–15° of a principal axis, snap to it until the user exceeds ~20–22° from the axis.
- For ray-based trackball, project the grabbed surface point onto a billboard disc facing the user, not onto the object’s arbitrary geometry; this keeps rotation predictable.
- For two-hand rotation, use the **shortest-arc swing** from `d0` to `d` (hand-to-hand vector) plus an optional **twist about `d`** derived from the average hand roll. This avoids the “corkscrew” caused by applying full hand orientation deltas when hands move apart.

---

### 1.8 Window dragging: plane-projected vs. spherical-shell (and recommended hybrid)

This is the most consequential manipulation decision for a spatial productivity app.

#### Option A — plane-projected dragging

At grab, define a plane through the object with normal `n = normalize(p0 - o)` (facing the user) or the object’s forward. Each frame, intersect the input ray with that plane and move the object by the intersection delta.

```text
p = ray_intersect(o_ray, d_ray, plane(p0, n))
p_obj = p_obj0 + (p - p0)
```

- **Pros:** exact 1:1 cursor tracking; natural for small adjustments; ideal for wall-mounted panels, whiteboards, or 2D layouts on a fixed plane.
- **Cons:** depth changes as a side effect of lateral movement on a flat plane; at large lateral angles the window can drift closer/farther or appear skewed; moving a window toward you requires reaching/pointing through a plane, which is awkward; a flat plane does not preserve angular size or a comfortable arm envelope.

#### Option B — spherical-shell (“orbit”) dragging

Keep the object on a sphere of radius `r` around a pivot `o` (head or shoulder at gesture start); convert hand/ray rotation into a new direction `d'`, and optionally let radial hand motion change `r`.

```text
d = normalize(p0 - o); r = ||p0 - o||
// 1) orbit: rotate d by hand/controller delta, or use the pointer ray direction
d' = normalize(R_delta * d)                  // or normalize(ray_dir)
// 2) optional radial offset from hand motion along d
delta_r = clamp(dot(p_hand - p_hand0, d), -0.35*r0, +0.60*r0)
r' = clamp(r + delta_r, r_min, r_max)
p' = o + r' * d'
```

Orientation for panels: billboard yaw and pitch to face the user, hold roll = 0 (Meta’s explicit guidance), optionally limit elevation to ±55–60° to avoid pole singularities:

```text
forward = normalize(o - p')            // horizontal-facing + pitch toward user
if user is below/above: use yaw-only + limited pitch
up = normalize(world_up - forward * dot(world_up, forward))
right = cross(forward, up)
R = basis(right, cross(forward, right), forward)
```

- **Pros:** preserves apparent size and legibility when combined with angular/dynamic scale; feels like moving a window on a comfortable arc around you (the pattern described for visionOS and Virtual Desktop); avoids pushing windows too far or too close; matches “content comes to the user” ergonomics.
- **Cons:** not 1:1 in Cartesian space; requires careful angular gain so a small hand motion does not swing the window too far; needs a solution for clipping at the user’s body or boundaries; radial control must be explicit.

**Shipping evidence:**

- visionOS moves windows by pinching the window bar “side-to-side, towards you, or away from you”; windows reorient to stay pointed at the user, and default windows use dynamic scale to preserve angular size ([Apple Support](https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos), [HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout), [Cult of Mac](https://www.cultofmac.com/news/apple-explains-how-spatial-user-interfaces-work-in-visionos)).
- Meta’s panel guidance: “if a UI can move along the z-axis, closer to or further from the user, maintain its angular size rather than its physical size”; when repositioning panels, auto-update pitch/yaw and hold roll constant ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices), [Hands 3D best practices](https://developers.meta.com/horizon/design/hands-3d-best-practices/)).
- Virtual Desktop community guides describe grip-dragging the screen in an arc around the user, tilting to rotate, and separate sliders for distance/size ([Virtual Desktop guide](https://xrguidebook.com/guides/virtual-desktop/), [control list](https://note.com/assault_/n/n35e6f1ed808c)).

#### Recommended hybrid for a spatial workspace

| Gesture / target | Motion model | Orientation | Depth |
|---|---|---|---|
| **Window title bar / body drag** | Spherical orbit about user pivot at fixed `r`; 2D angular mapping with deadzone | Billboard yaw/pitch to user, roll = 0; clamp elevation; optionally tilt-in-place | Hand motion toward/away or thumbstick adds radial offset; `r` clamped ~0.6–3.0 m for windows; angular scale compensates |
| **Corner resize** | Size only; anchor opposite corner or centre (Meta uses centre; visionOS uses corner drag) | Unchanged | Unchanged |
| **Drag near a wall / desk** | Snap preview: plane-constrained ghost | Align panel normal to wall, bottom to desk, roll = 0 | dwell-hold to anchor, lock icon; drag away to detach |
| **3D object (decor/lamp)** | Spherical orbit for coarse; radial hand extension or reel; axis handles for fine | Free yaw; limit pitch/roll; upright by default | Radial offset or dedicated depth mode; surface snap at release |
| **Axis handle / gizmo** | Plane- or line-projected (true Cartesian, 1:1 along axis) | Single-axis rotation | Single-axis translation |

**Why the hybrid wins:** orbit preserves visual comfort and legibility; the radial offset restores depth control; plane constraints restore precision when a surface is the actual target. It avoids both the “window ends up behind me / too far to read” problem of free Cartesian drag and the “cannot place it precisely on my desk plane” problem of pure orbit.

---

### 1.9 Bimanual scale/rotate/translate math: deadzones, pivot stability, axis locking

#### 1.9.1 Grab-point-preserving transform

Let the object at grab start have pose `(c0, R0, s0=1)` and let the two hand grip points be `hL0, hR0` in world space. Convert the grab points to object-local anchors once:

```text
qL = R0^T * (hL0 - c0) / s0
qR = R0^T * (hR0 - c0) / s0
```

At any frame with current hands `hL, hR`:

```text
h_mid  = (hL + hR) / 2
d_h    = hR - hL
L0     = ||hR0 - hL0||
L      = ||d_h||

s_raw  = clamp(L / L0, s_min, s_max)                 // uniform scale ratio
R_sw   = rotation_taking(R0*(qR-qL)) to (hR-hL)       // shortest arc, no twist
theta  = 0.5 * (roll_L + roll_R)                      // optional twist about d_h
R_tw   = axis_angle(normalize(d_h), theta)
R      = R_tw * R_sw * R0

q_mid  = (qL + qR) / 2
c      = h_mid - s * R * q_mid
```

This guarantees that the two grabbed points on the object coincide with the two hands (up to hand jitter and deadzones), which is what makes an object feel “held” rather than “attached to its origin”. Rotating/scaling around the object origin instead causes the grabbed edge to slide under the fingers — a classic source of perceived instability.

**One-handed case:**

```text
q = R0^T * (h0 - c0)
R = R_hand * R_hand0^{-1} * R0
c = h - s * R * q
```

**Re-basing (critical):**

- **1 → 2 hands:** when the second hand grabs, compute `(c, R, s)` from the current transform and re-derive `qL, qR` from the *current* hand positions. Do **not** revert to the original one-hand anchor; otherwise the object jumps to fit the new grab geometry.
- **2 → 1 hand:** compute `q_remaining` from the *current* object pose and the remaining hand position; continue with one-hand logic. XRI exposes `Reinitialize Every Single Grab` for exactly this reason ([XRI docs](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/xr-grab-interactable.html)).
- **Second hand re-grabs after release:** always re-baseline.

#### 1.9.2 Deadzones, rate limits and clamps

All starting values; tune against tracking noise and hand size.

| Channel | Enter deadzone | Exit hysteresis | Rate limit / clamp | Notes |
|---|---|---|---|---|
| **Scale** | `|s_raw - 1| < 0.04` (≈4% of initial hand span, ~1.5–2.5 cm for a 40–60 cm span) holds `s = 1` | Exit once beyond `0.04`; return to 1 only within `0.02` | `|d log s / dt| <= 2.0–2.5 s⁻¹`; clamp `s ∈ [0.25, 4.0]` for objects, `[0.4, 2.5]` for windows | XRI uses a threshold ratio for scale activation; MRTK/Meta clamp min/max |
| **Rotation** | Ignore `< 2°` incremental rotation | Re-engage after `< 1°` | `|ω| <= 4–6 rad/s`; slerp smoothing `τ ≈ 15–25 ms` | Larger deadzone for two-hand twist (3–4°) if noisy |
| **Translation** | Ignore midpoint movement `< 3–5 mm` per frame or `< 1 cm` total at gesture start | Re-engage at half | One Euro / low-pass filter on midpoint, `τ ≈ 20–30 ms` | Do not smooth the *visual* object more than ~1 frame; comfort vs latency |
| **Axis lock** | If rotation axis within `12–15°` of a major axis for `> 60 ms`, snap to that axis | Release when `> 20–22°` or explicit modifier | Rotation-only; no snapping on scale | Use `RotateGesture3D(constrainedToAxis:)` or MRTK `RotationAxisConstraint` where mode is explicit |

**Why deadzones matter more for bare hands than controllers:** hand tracking has higher jitter and brief occlusion. Without deadzones, a two-hand hold makes the object visibly breathe as the hands shake. With deadzones + hysteresis, small tremors produce no visible change, and intentional motions engage cleanly.

#### 1.9.3 Axis-locking modes

1. **Implicit alignment (Gravity Sketch Smart Move):** two-hand alignment defines an axis; preview line confirms the constraint before grab ([Smart Move](https://help.gravitysketch.com/hc/en-us/articles/5902584110109-Smart-Move)). Best for creative tools.
2. **Dominant-axis lock:** after the user begins moving/rotating, lock to the nearest object/world axis if within tolerance; preview the locked ring/line; allow break-out with larger motion. Best when no extra hand or button is available.
3. **Explicit constraint handles:** grab a ring or arrow (ShapesXR gizmo, MRTK BoundsControl, Gravity Sketch selection/gumball). Highest precision, clearest intent.
4. **Modifier/constraint hand (SnapSteer):** non-dominant hand selects axis/DOF while dominant hand moves. Promising for controller users; for bare hands, a sustained pinch on the non-dominant hand is tiring, so prefer a latch/toggle or an explicit handle.

#### 1.9.4 Reference pseudo-code

```text
onSecondGrab(state, hL, hR):
    state.R0, state.s0 = state.R, state.s          // freeze gesture baseline
    state.qL, state.qR = worldToLocalAnchors(state.R, state.s, hL, hR)
    state.L0 = ||hR - hL||
    state.mid0 = (hL + hR) / 2
    state.smoothS = state.s
    state.rotLock = none
    state.active = true

onUpdate(state, hL, hR, dt):
    L = ||hR - hL||
    ratio = deadzoneRatio(L / state.L0, enter=0.04, exit=0.02)  // returns ~1 inside deadzone, smoothly tracks L/L0 outside
    sTarget = clamp(state.s0 * ratio, sMin, sMax)
    sNew = clamp(exp(lerp(log(state.smoothS), log(sTarget), 1 - exp(-dt/0.03))), sMin, sMax)
    sNew = clampRate(state.smoothS, sNew, maxLogRate=2.2, dt)

    d0 = state.R0 * (state.qR - state.qL)          // reference vector in world, frozen at gesture start
    R_sw = fromToRotation(d0, hR - hL)             // shortest-arc swing, no twist
    R_tw = twistFromHandDelta(state, hL, hR, deadzoneDeg=2, maxRate=5.0, dt) // optional roll about d_h
    R_target = R_tw * R_sw * state.R0

    R_new = slerpDamp(state.R, R_target, tau=0.02, dt)
    R_new = axisLock(R_new, state.rotLock, enterDeg=13, exitDeg=21)

    mid = (hL + hR) / 2
    midFiltered = lowPass(mid, tau=0.025, dt)      // suppress hand jitter before solving the pivot
    c_target = midFiltered - sNew * R_new * ((state.qL + state.qR) / 2)

    state.R, state.s, state.c = R_new, sNew, c_target
    state.smoothS = sNew
```

*(Key detail: `R_sw` is always computed relative to the frozen start orientation `R0`, and `qL/qR` are frozen local anchors. Multiplying `R_sw` by the already-updated `R` would compound rotation every frame; smoothing and rate limiting are applied to the resulting pose, not by feeding `sNew` back into `sTarget`.)*

---

## 2. Physics-backed and environment-aware manipulation

### 2.1 When to use kinematic vs. compliant physics

| Object class | Grab model | Physics | Why |
|---|---|---|---|
| **Windows, panels, UI, handles, sliders** | Kinematic, 1:1 or spherical orbit | None on the held object; optional collision masks against body | Predictability and legibility; Meta explicitly calls kinematic standard for UI panels ([Grab usage](https://developers.meta.com/horizon/design/grab_usage)) |
| **Precision tools, drawing, measuring** | Kinematic pose; collision disabled for tool tip or swept thin collider | None | Any spring lag degrades precision; use visual ghost/clamp for surfaces |
| **Light movable props (cups, blocks, decor < ~0.5 kg)** | Kinematic by default; optional “touch grab” or light physics mode | Sleep until touched | Sparing physics keeps tracking latency and CPU budget under control |
| **Heavy props, furniture, carts (2–50 kg)** | Compliant spring/PD to hand target; object remains dynamic | Full collisions with environment; friction; CCD if fast | Weight, collision blocking, ability to slide along tables/walls; feels “heavy” ([Grab usage](https://developers.meta.com/horizon/design/grab_usage)) |
| **Thrown objects** | Released from compliant or kinematic controller | Dynamic with estimated launch velocity | Natural projectile motion ([Grab specs](https://developers.meta.com/horizon/design/grab_specs)) |

A useful interaction rule: **kinematic while the object is “yours”; physics as soon as the world should push back.** Many apps implement one mode for everything and suffer either clipping (kinematic) or sluggish, jittery UI (physics). Expose “heavy” only where weight is semantically meaningful.

### 2.2 Spring-damper / PD-controller math

Model the hand as a kinematic target pose `(p_t, R_t)` with velocity `(v_t, ω_t)`, and the object as a dynamic rigid body with mass `m` and world inertia tensor `I`. Use a **mass-normalized** (acceleration-mode) PD so tuning is independent of object mass:

```text
e   = p_t - p
ė   = v_t - v
ω_n = 2π f_n
a_cmd = ω_n² e + 2 ζ ω_n ė
a_cmd = clampNorm(a_cmd, a_max)          // avoid exploding forces when blocked
F     = m * a_cmd                        // or apply as force; equivalent to acceleration mode

e_R = log(R_t * R^T)                     // rotation vector in world frame (shortest arc)
τ_cmd = I * (ω_n² e_R + 2 ζ ω_n (ω_t - ω))
τ_cmd = clampTorque(τ_cmd, τ_max)
```

- **Critical damping:** `ζ = 1`; Jolt’s `SpringSettings` defines `mDamping` as damping ratio (1 = critical) when using `FrequencyAndDamping` mode, and computes `k = m_eff ω²`, `c = 2 m_eff ζ ω` ([Jolt SpringSettings](https://jrouwe.github.io/JoltPhysics/class_spring_settings.html)). MRTK3’s `SpringDamping = 1` is likewise critical damping.
- **Mass independence:** Jolt also supports `MassNormalizedStiffnessAndDamping`, which uses the same `F = m_eff(-k x - c v)` form and avoids re-tuning per object mass ([Jolt SpringSettings](https://jrouwe.github.io/JoltPhysics/class_spring_settings.html)).
- **Angular:** use world inertia tensor `I` (or its inverse in the solver) with the same `ω_n, ζ`. For bare hands, angular errors from wrist rotation can create large torques; clamp torque more aggressively than force at first.

#### Choosing frequency and the steady-state lag

Under a constant target velocity `v_t`, the steady-state following error of a critically damped second-order follower is:

```text
e_ss = 2 ζ v_t / ω_n = (ζ / (π f_n)) * v_t
```

| `f_n` | `ω_n` | Lag at `v_t = 1 m/s`, `ζ = 1` | Character |
|---|---|---|---|
| 2 Hz | 12.6 rad/s | ~16 cm | very soft/floaty; good only for heavy, slow objects |
| 4 Hz | 25.1 rad/s | ~8 cm | visibly elastic |
| 6 Hz | 37.7 rad/s | ~5.3 cm | heavy but controllable |
| 8 Hz | 50.3 rad/s | ~4 cm | firm; needs stable substepping |
| 12 Hz | 75.4 rad/s | ~2.7 cm | near-kinematic; little “weight” |

Jolt documentation notes that for a 60 Hz simulation, 2 Hz is a good soft spring and 20 Hz a stiff one, and valid frequencies are in `(0, 0.5 * f_sim)` ([Jolt docs](https://docs.godotengine.org/en/stable/tutorials/physics/using_jolt_physics.html), [Jolt](https://jrouwe.github.io/JoltPhysics/class_spring_settings.html)). On a 90 Hz standalone headset, keep physics stepping at 90 Hz and use substepping if `f_n` is above ~6–8 Hz. For most “heavy furniture” interactions, `f_n = 4–8 Hz`, `ζ = 0.9–1.0`, plus a hard max-force clamp is a good starting range.

#### Solving the blocked-object problem

A spring hand does not stop the object at a wall; it stretches. That stretch is your **pseudo-haptic weight signal**, but it must be bounded:

- Track `tether = ||p_t - p||` (and angular analogue). Clamp `F`/`τ`; MRTK3’s `SpringForceLimit` is explicitly “the maximum acceleration applied by the spring force to avoid trembling when pushing a body against a static object” ([API](https://learn.microsoft.com/en-us/dotnet/api/mixedreality.toolkit.spatialmanipulation.objectmanipulator?view=mrtkspatialmanipulation-3.2)).
- If `tether > L_max` (starting value: 0.20–0.30 m, scaled by object size) for more than ~0.15–0.25 s, **detach cleanly** (drop the object) rather than letting the arm/object separate indefinitely. Alternatively, cap tension and show a tether visual; do not let the hand visually pass through the wall or object.
- Enable continuous collision detection for small/fast objects; use `restitution ≈ 0–0.1` and friction `μ ≈ 0.4–0.7` as starting values depending on “wood/plastic/metal”; let objects go to sleep when at rest.
- “Slide across real surfaces” emerges naturally if the object collider and environment colliders are dynamic/static bodies with friction, and the spring force is mostly horizontal. For 2D UI constrained to a table plane, do not simulate full 3D physics: project the target onto the plane and use plane constraints.

#### Engine mapping

| Engine / platform | Native primitives relevant here | Recommended mapping |
|---|---|---|
| **Unity** (PhysX by default; optional Havok Physics package) | `Rigidbody`, joints (configurable / 6-DOF), `ArticulationBody`, physics substeps; XRI movement types and `Predicted Visuals Transform` | Apply the PD force/torque above in `FixedUpdate` (or a `ConfigurableJoint` spring drive) for heavy props; use kinematic/velocity-tracking XRI movement for UI; split visuals from physics for smoothness ([XRI docs](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/xr-grab-interactable.html)) |
| **Unreal Engine** (Chaos Physics; legacy PhysX for older projects) | Physics constraints with spring drives; custom force/torque application in substeps; physics interpolation | Same PD model on the dynamic object; keep hands kinematic; use constraint drives or custom force application; tune damping ratio to ~1 |
| **Godot 4** (Jolt Physics or GodotPhysics) | `Generic6DOFJoint3D` with linear/angular spring stiffness, damping, equilibrium point, limit springs; Jolt `FrequencyAndDamping` mode; `RigidBody3D._integrate_forces` | Jolt gives the cleanest soft 6-DOF spring mapping; use custom PD in `_integrate_forces` when the target pose comes from the hand ([Generic6DOFJoint3D](https://docs.godotengine.org/en/stable/classes/class_generic6dofjoint3d.html), [Using Jolt](https://docs.godotengine.org/en/stable/tutorials/physics/using_jolt_physics.html)) |
| **RealityKit** | Built-in physics components and ECS systems; `ManipulationComponent` dynamics/inertia for standard manipulation | Use `ManipulationComponent` for standard interactables; implement a custom system applying spring forces to entities only when specialized collision/weight behavior is required |
| **WebXR** | No standard physics; Rapier / Jolt WASM / cannon-es | Keep body count tiny; use kinematic orbit/snap for most UI, physics only for thrown/heavy props |

#### Evidence and caveats

- **Pure physics hand (Hooke’s law) without a grasp mode** can lift, throw, stack, and interact using a spring-link model, supplemented by visual feedback ([Mahdi et al. 2024, “Pure Physics-Based Hand Interaction in VR”](https://hal.science/hal-04509013v1/file/physics_interaction_vr_GRAPP.pdf)). But purely physical grasping remains fragile for precise tasks.
- **HPTK+ (PhysX-based) vs. CLAP (custom soft-body):** a 27-participant study found overall preference for CLAP but no significant performance difference on most measures; HPTK+ uniquely supported more diverse interactions ([IEEE VR 2024](https://www.computer.org/csdl/proceedings-article/vr/2024/740200a743/1WaaQziwyvS)). Hand-physics fidelity is expensive and not automatically better.
- **Physics-only virtual hand–object interaction** suffers from erratic post-collision behaviour; soft fingers, articulated hands, and multi-digit contact are active research ([Springer 2024](https://link.springer.com/article/10.1007/s10055-024-01055-3)).
- **Recommendation for standalone hardware:** simulate **the object**, not the hand. The hand is a kinematic target plus lightweight collision proxies/spheres for proximity and visual clamping. This is also what XRI’s `Predicted Visuals Transform` pattern does: visual follows target every frame, physics body carries collision state.

### 2.3 Smart magnetic snapping to detected walls, desks, shelves

#### 2.3.1 What “smart” means

A snap system needs five distinct pieces:

1. **Candidate surfaces:** detected planes/mesh clusters with a normal, extent, semantic label (wall/table/shelf/floor), confidence, and stability. Sources: ARKit plane/scene reconstruction, Meta Scene/MRUK, PICO Spatial Mesh / Scene Capture / plane detection, Godot/OpenXR via vendor plugins. Normalize semantics across platforms so the manipulation layer only sees `{plane origin, normal, extent, stability, semantic}`.
2. **Grab/support point:** snap by the object’s **support footprint or base**, not its centre. Meta’s `SnapInteractor` similarly documents snapping a vase to a table by a point at its base ([SnapInteractor API](https://developers.meta.com/horizon/reference/interaction/v203/class_oculus_interaction_snap_interactor)).
3. **Scoring and gating:** choose the best candidate within capture distance/angle and hand-speed conditions.
4. **Preview:** a ghost at the snapped pose, plus a subtle surface highlight or grid.
5. **Capture, hold, and detach hysteresis:** avoid flicker and accidental lock.

#### 2.3.2 Candidate cost

For an object with support point `p_s`, “down” axis `u_obj`, and yaw `ψ_obj`, and a surface candidate `i` with closest point `p_i`, normal `n_i`, and preferred yaw `ψ_i`:

```text
C_i = w_d * (||p_s - p_i|| / R_cap)
    + w_n * (1 - dot(u_obj, -n_i)) / (1 - cos θ_max)
    + w_y * angularDistance(ψ_obj, ψ_i) / π
    + w_s * |log(s_ratio)|                      // optional: keep object on-surface scale range
    + w_hist * (i == last_best ? 0.0 : 0.15)    // temporal consistency; SnapToReality uses 0.1 multiplier for previous best
    + w_age * unstable_penalty
```

SnapToReality (CHI 2016) gates candidates by position threshold `D` and angle threshold `A`, then minimizes a weighted cost including centroid distance and a 0.1 multiplier for the previously selected constraint; snapping made placement/orientation significantly faster and reduced reported fatigue ([SnapToReality](https://www.hbenko.com/publications/2016/SnapToReality_CHI2016.pdf)). Use a similar “previous best gets a bonus” factor.

#### 2.3.3 Capture, dwell, detach: recommended thresholds

No public source defines universal snap radii; these are **[REC] starting values** that reproduce the feel of shipping systems and are consistent with their hysteresis patterns.

| Parameter | Starting value | Basis / precedent |
|---|---|---|
| **Capture radius** `R_cap` | `max(0.04 m, 0.35 × footprint_diagonal)` | Meta hover/pinch hysteresis is 2–5 cm scale; SnapToReality uses distance thresholds in the same order |
| **Capture angle** `θ_cap` | ≤ 18–20° between object up and surface normal; yaw lock usually optional/unbounded | SnapToReality angle gating; Apple wall anchor only aligns when dragged near a vertical surface |
| **Dwell to confirm** | 200–350 ms while within capture radius; 0 ms for “magnet button” style (explicit intent) | Apple “hold it in place for a moment”; dwell-selection literature commonly uses 300 ms as feasible and error-averse ([Pinch/Click/Dwell 2021](https://dl.acm.org/doi/fullHtml/10.1145/3448018.3457998)); Meta cone dwell is 100 ms |
| **Detach radius** | `1.6–2.0 × R_cap` (e.g., capture 5 cm → detach 8–10 cm) | Same hysteresis ratio as Meta pinch 1.6→3 cm, hover 5→8 cm, cone 10°→20° |
| **Detach angle** | `1.5–2.0 × θ_cap` (e.g., 20° → 35–40°) | SnapToReality angle gating; avoids angle-boundary chatter |
| **Detach dwell** | 80–150 ms beyond exit threshold | Suppresses brief tracking spikes; Meta jump-grab also uses a 100 ms dwell |
| **Re-snap cooldown** | 150–250 ms after detach | Prevents immediate re-capture after a deliberate pull-away |
| **Snap move** | Ease-out 120–220 ms or critically damped spring (`f_n ≈ 6–8 Hz`, `ζ ≈ 1`) | Apple/Meta animate snap/lock feedback; avoid teleporting the object with no transition |
| **Preview alpha** | 20–30% ghost with 1–2 px bright outline | Meta ghost 25% BCBCBC + solid white outline |
| **Surface highlight** | Thin outline or faint grid on candidate surface; fade 150–250 ms | ShapesXR circular helper; SnapToReality constraint visualisation |

**Dwell can be optional.** Apple uses hold-to-anchor with no explicit button on visionOS. ShapesXR and Gravity Sketch use an explicit **Magnet** press or snap toggle, which avoids accidental locks and is better for fast layout. Provide both: auto-capture with dwell for hands-free surfaces, and an explicit press/hold modifier for power users. If the object is moving quickly (`> 0.6–0.8 m/s`), do not capture on dwell; require slowing or an explicit press.

#### 2.3.4 Orientation lock rules

- **Wall-mounted panel / frame:** object back normal = wall normal; upright axis = world up projected on wall; roll = 0; yaw = wall-plane tangent aligned to face the user (or nearest cardinal if a grid is on). Preserve the user’s yaw around the wall normal only if it is a free-hanging object.
- **Desk / shelf:** object up = surface normal (usually +Y); support point sits on surface; yaw = nearest 15° or object’s preferred facing; clamp to shelf/table bounds and avoid overhang if desired; optionally animate to nearest free slot.
- **Shelf/book placement:** use shelf face/back constraints; snap to wall and shelf depth; if multiple objects, add simple spacing/collision check (AABB overlap) or 1D slot snapping.
- **Floating / wall-space lock (visionOS “Lock in Place”):** no surface constraint; keep pose, optionally make panel face the user at lock time; persist as spatial anchor.
- **State change:** window bar → lock icon (visionOS); control bar changes “Pin to Space” state (Horizon OS); object outline becomes a solid seam or subtle bracket. Show a 3D-positioned short “tock” sound at the contact point and, on controllers only, a short pulse.

#### 2.3.5 Detach and anchor persistence

- Detach by pulling the object **along the surface normal outward** beyond detach radius, or by dragging it laterally beyond the surface extent + detach margin; for panels, dragging the bar away is the shipping visionOS gesture ([Apple Support](https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos)).
- On detach, do **not** immediately teleport back to the free pose; blend from snapped to free with the same spring/smoothing so the user sees the release.
- Persist locked surfaces with spatial anchors (visionOS world anchors, Meta spatial anchors, PICO Spatial Anchor / Shared Spatial Anchor in Sense Pack ([PICO Sense Pack](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/))). Before persisting, validate the anchor on relocalization; otherwise fall back to a user-placed layout.

### 2.4 Throw and flick inertia

Throwing is an interaction where naive implementations fail visibly. Key principles from XRI, Meta, and practitioner analyses:

- **Sample the object’s own motion,** not just the hand’s instantaneous velocity. Meta: “release velocity is sampled directly from the object’s movement over a short window before the release gesture”; hand tracking is used only to detect tracking loss ([Grab specs](https://developers.meta.com/horizon/design/grab_specs)).
- **Use a time window, not one frame.** XRI averages over `Throw Smoothing Duration` (e.g., 0.25 s, up to 20 previous frames) weighted by a curve ([XRI docs](https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/xr-grab-interactable.html)). Meta provides `StandardVelocityCalculator` blending instant, trend, tangential, and external velocity, and `RANSACVelocity(samplesCount=10, samplesDeadZone=2)` to reject the unreliable samples right at release ([StandardVelocityCalculator](https://developers.meta.com/horizon/reference/interaction/v72/class_oculus_interaction_throw_standard_velocity_calculator), [RANSACVelocity](https://developers.meta.com/horizon/reference/interaction/v209/class_oculus_interaction_throw_r_a_n_s_a_c_velocity)).
- **Include angular lever arm:** `v_center = v_hand + ω_hand × r`, where `r` is the offset from the hand rotation reference point to the object’s centre of mass. Otherwise long objects leave flat instead of spinning naturally ([Karl Lewis](https://karllewisdesign.com/how-to-improve-throwing-physics-in-vr), [quakevr THROWING notes](https://github.com/vittorioromeo/quakevr/blob/master/docs/vr-port/THROWING.md)).
- **Freeze the estimate at release**, then clamp to a sane max speed/angular rate; reject throws if the user was stationary or if hand tracking was lost right before release.
- **Avoid self-collision on release:** disable collision between the thrown object and the hand for ~150–250 ms (or until the object leaves a small radius), otherwise the throw immediately collides with the hand collider ([Matt Newport, hand-tracked throwing](https://blog.mattnewport.com/hand-tracked-controls-in-vr-throwing)).
- **UI windows should not throw.** Gravity and inertia on productivity panels create workspace chaos. For panels, “throw” should either be disabled or implement a bounded “flick to nearest wall/edge + snap” with high damping.

**Reference estimator [REC]:**

```text
// On release edge t_rel, using object target pose history (position c_i, orientation q_i, time t_i)
W = samples with t in [t_rel - 0.12s, t_rel]      // or XRI-style 0.25s weighted mean
// optional: find peak speed within W, then average ± 25 ms around peak (Alyx-style)
v_lin  = robust_mean(dc/dt over W)                 // RANSAC or trimmed mean
ω      = robust_mean(log(q_i * q_{i-1}^T)/dt over W)  // shortest-arc angular velocity
v_lin += cross(ω, r_com)                            // r_com = object COM - hand rotation origin
v_lin  = clampNorm(v_lin, v_max); ω = clampNorm(ω, ω_max)
// apply once, then clear the buffer; no per-frame re-estimation after release
```

### 2.5 Visual hand-penetration limiting and ghost hands

The tension: a pure tracked hand visibly passes through virtual objects (bad), but clamping the hand to surfaces breaks visual-proprioceptive correspondence (also potentially bad). Research resolves it:

- Burns et al. (2006) found users are **much less sensitive to visual-proprioceptive discrepancy than to visual interpenetration**, suggesting that hiding penetration with small visual offsets is preferable to letting fingers slice through ([Presence 2006](https://doi.org/10.1162/pres.15.1.1)).
- Prachyabrued & Borst (2016) compared inner hand (penetrates), outer/spring hand (clamped), see-through, two-hand ghost, and color cues. Clamping the outer hand alone was **least promising performance-wise**, though users subjectively preferred avoiding penetration; the **two-hand technique** (clamped hand + ghost of inner hand) was “best overall”, and color changes were the most promising simple cue ([TVCG 2016 PDF](https://vrlab.cmix.louisiana.edu/wp-content/uploads/2025/04/Prachyabrued_Borst_GraspCues_TVCG.pdf)).
- In confined/occluded spaces, **see-through** gave the fastest task time, while a **hybrid of proximity-based color gradation + deformation** gave the most accurate movement; the hybrid also had the lowest collision time ratio (0.082 vs 0.34 baseline) ([Visual Computer 2022](https://link.springer.com/article/10.1007/s00371-022-02424-2)).
- Meta’s shipping guidance explicitly lists hand grab poses and mirrored hand data as the way to prevent visual clipping, and uses a translucent ghost hand for distance manipulation ([Grab best practices](https://developers.meta.com/horizon/design/grab_bp), [Grab specs](https://developers.meta.com/horizon/design/grab_specs)).

#### Recommended layered scheme

1. **Hand pose while holding:** when the hand is within grab range of an object, blend to a **grab pose** (finger curl/adduction) sized to the object; for non-grabbable surfaces, use collision-aware finger curl. This alone removes most flat-hand clipping.
2. **Fingertip / phalanx surface clamp (visual layer only):**
   - Maintain lightweight collision proxies for the environment and interactables (planes, boxes, convex hulls; not per-triangle).
   - For each visual fingertip joint, compute signed distance to the nearest surface. If it penetrates, move the visual fingertip to `surface_point + n * skin_offset` (e.g., 4–8 mm).
   - Propagate to the distal and intermediate phalanges with a soft IK/correction chain; limit per-joint correction (e.g., ≤ 15–20° per joint) and never move the tracked wrist.
   - Cap total visual correction per finger (e.g., 2–3 cm); beyond that, show the ghost/see-through cue rather than an increasingly distorted hand.
3. **Overshoot ghost (subtle, not a second full hand by default):**
   - When corrected distance exceeds ~1.5–2 cm, render ghost **fingertips/joint dots** at the true tracked positions using the Meta-like ghost material (25% opacity, light grey, thin bright outline) or render the occluding object surface semi-transparent near the contact patch.
   - Fade ghost opacity from 0 to ~0.35 over 1–2 cm beyond the threshold; never let it dominate the clamped hand.
   - This follows the “2-hand + see-through” evidence while keeping visual clutter low.
4. **Object contact feedback:** on contact, show a small contact glow/ripple at the surface point and play a soft contact sound. For pseudo-contact, add a small **recoil** to the visual hand/object (see §3): displacement away from the surface proportional to penetration, clamped to a few millimetres to ~1.5 cm, with exponential return.
5. **Held object blocked by wall:** stop the object at the collider (physics or hard clamp), stretch the visible **tether** between the grip point and the actual hand, and clamp the visual hand to the near side of the object/surface. After the detach threshold, release cleanly.
6. **Never fake the cursor’s hit point:** if the ghost hand is doing distant manipulation, show both the ghost at the object and a small home-position hand marker so the user understands where their real hand is (as in Go-Go’s white reference cube and Meta’s ghost hand).

---

## 3. Pseudo-haptics, visual and spatial audio affordances for bare hands

### 3.1 A single feedback state machine

Use the same visual/audio vocabulary for every grabbable object and panel. The table below combines platform specs with recommendations; timings in milliseconds are **[REC]** unless marked as platform specs.

| State | Entry condition | Visual | Audio (spatial) | Pseudo-haptic / motion | Timing |
|---|---|---|---|---|---|
| **Idle** | No target | Resting shadows, grounded material | Ambient only | — | — |
| **Far hover (ray/gaze)** | Target inside enter aperture for dwell | Soft spotlight/highlight or outline; depth-compensated cursor ring; ray bends toward target | None by default (Meta ray hover has no audio) | Cursor ring scale tracks pinch strength; 83% at select | Hover highlight 0.3 s; cone dwell 100 ms; enter 10° / exit 20° |
| **Near hover / pinch-ready** | Hand/fingertip within 5 cm (pinch) or 8 cm (palm) enter radius | Subtle 4–8 mm lift/elevation or fresnel rim; **pinch-readiness ring** around index fingertip; handle reveal if panel selected | Very soft airy tick (optional; off by default for less clutter) | Ring shrinks continuously with thumb-index distance (HoloLens-style ring converging to dot; Meta cursor 83% select) | Enter 50 ms, exit 80 ms; visual follow ~30–50 ms |
| **Ghost preview (distance grab)** | Far target hovered/pinched-ready | Ghost target: 25% alpha, BCBCBC + white outline, moves to hand at 10 m/s ease-in-out; *or* ghost hand at object | Very soft “reach” cue | Anticipatory motion shows destination | Hover state; ghost disappears on select |
| **Grab / begin** | Pinch start (1.6 cm) or palm curl ≥ 0.9 or trigger/grip | Object hand pose blend; lock highlight; small 2–3% scale “settle” pulse (100–150 ms) | Short dry tick/“tk” at grip point; handoff gets a distinct two-part cue | C/D = 1 initially; no lag | Press visual 0.08 s; release 0.1 s (Meta ray cursor) |
| **Drag / orbit** | Held; position changing | Snap candidate surface highlight + ghost; constraint tether/axis line; subtle drop-line to floor if elevated | Very quiet continuous friction bed only while moving; optional none | Resistance near obstacles: C/D 0.85–0.95; magnetic snap zone: slight pull via gain; overstretch tether colour shift | Continuous, capped |
| **Snap candidate** | Within capture radius/angle | Preview ghost at snapped pose; surface outline/grid fades in; lock icon previews | Soft rising “ready” chime, very low volume | Tiny attraction toward snap pose (gain 1.05–1.15, clamped ≤ 1–2 cm) | 120–200 ms preview fade; dwell 200–350 ms before lock |
| **Snap locked** | Dwell satisfied or explicit press, held stable | Lock icon replaces bar/handle; ghost becomes solid seam; 2–4% squash pulse; HUD label optional | Crisp low-mid “clunk/tock” at contact point; short tail | 1–2 mm settle then zero; no rumble needed | 120–180 ms ease-out |
| **Detach / release** | Pull beyond exit radius for 80–150 ms / normal release | Lock icon fades; object returns to free material; no jump | Soft “pop” or cloth release | Brief stretch-out release (visual only) | 100–150 ms |
| **Blocked / invalid** | Collision or constraint prevents motion | Thin amber/red rim pulse at contact; no full-object flashing; ghost hand shows true hand if clamped | Muted low “thud” (bare hands) / short controller pulse | **Recoil:** visual hand/object offset opposite penetration, `clamp(k·depth, 0, 1.5 cm)`, decays with `τ ≈ 60–100 ms` | 120–200 ms pulse |
| **Throw** | Release with velocity > threshold | Tiny motion streak only for first ~80–100 ms (optional); object follows predicted arc | Brief airy whoosh; no sound if dropped gently | No C/D after release | Freeze velocity at release |

**Design rules:**

- **One state, one dominant cue.** The object should never simultaneously glow, pulse, deform, and emit particles for a simple hover.
- **Audio has to encode event identity, not just presence.** Distinct sounds for select vs. grab, snap-lock vs. detach, invalid. Meta notes distinct sounds help users learn direct vs. menu modes ([Hands 3D best practices](https://developers.meta.com/horizon/design/hands-3d-best-practices/)).
- **Particle/deformation effects are optional and should be reserved for contact/snap.** ISMAR 2025 found particle effects had the strongest impact on pseudo-haptic button perception, but excessive or incongruent multimodal feedback reduced effectiveness ([ISMAR 2025](https://www.computer.org/csdl/proceedings-article/ismar/2025/876100b020/2byArcliafS)).

### 3.2 Hover elevation/glow, pinch-readiness ring, handle reveals, contact shadows, snap previews

#### Hover elevation / glow

- visionOS’s built-in hover is a feathered **spotlight** that follows the gaze/touch point; optional **highlight** adds a uniform glow; custom shader hover can animate emissive intensity, position, and time since hover start ([HoverEffectComponent](https://developer.apple.com/documentation/realitykit/hovereffectcomponent), [HoverState](https://developer.apple.com/documentation/shadergraph/realitykit/hover-state-\(realitykit\))). For cross-platform, implement the same as a view-dependent rim/fresnel + soft point-light lobe or radial emissive mask; keep strength subtle and uniform across the object.
- **Elevation:** on near-hover, translate the visual object toward the user by ~4–8 mm along the view ray and add a slightly larger/softer shadow beneath it. This is a **grounding cue**, not a selection cue; do not elevate so far that it collides with the cursor or changes perceived depth materially. Return smoothly on exit (τ ≈ 80–120 ms).
- **Handle reveal:** show grab/resize handles only when the object is selected or when the near/far hover is held briefly; MRTK3 BoundsControl toggles handles by clicking bounds and supports a drag threshold ([BoundsControl](https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-spatialmanipulation/packages/spatialmanipulation/bounds-control)). Keep at least 12 mm separation between panel hit targets and edge-grab colliders so a grab does not fire a button ([Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices)).

#### Pinch-readiness ring

- **HoloLens 2 precedent:** a ring near the fingertip appears and scales down as the fingertip approaches a hologram, converging into a dot on press; it helps depth perception and touch readiness ([Microsoft Learn — Interactable object](https://learn.microsoft.com/en-us/windows/mixed-reality/design/interactable-object)).
- **Meta ray cursor precedent:** constant angular size at any distance; hovering ring shrinks to ~83% when selecting; radius interpolates linearly with pinch strength; hover highlight 0.3 s, press 0.08 s, release 0.1 s, removal 0.5 s ([Ray casting specs](https://developers.meta.com/horizon/design/raycasting_specs/)).
- **Near-field adaptation:** render a small ring (constant angular size, e.g., 4–6° diameter at the fingertip or at the surface hit point) whose radius interpolates with estimated pinch strength `p ∈ [0,1]`:
  ```text
  r_ring = lerp(r_hover, r_select, smoothstep(0.2, 0.8, p))   // r_select ≈ 0.83 * r_hover for far cursor
  alpha  = smoothstep(0.05, 0.25, p)                         // appear only as pinch begins
  ```
  On pinch start, briefly contract to ~0.75–0.8× and brighten; on release, expand and fade. The ring should be depth-tested or occluded by the fingertip; never draw it through the hand.

#### Contact shadows and grounding cues

- Shadows are strong monocular depth/ground-contact cues in AR/VR; cast-shadow rendering influences perceived contact ([Adams et al. TVCG 2022](https://computer.org/csdl/journal/tg/2022/12/09490310/1vmGThNh9jq), [PubMed](https://pubmed.ncbi.nlm.nih.gov/34280102/)). visionOS explicitly uses reflections, color temperature, and shadows to communicate depth and window position ([HIG Spatial layout](https://developer.apple.com/design/human-interface-guidelines/spatial-layout)). Bezel’s appeal rests partly on realistic lighting and cast shadows ([Nonstrict](https://nonstrict.eu/blog/2024/launching-bezel-for-vision)).
- **Implementation:** for each object, cast a soft blob/contact shadow onto the nearest supporting surface along world down (or surface normal) using a decal/quad; darken and shrink it as the object nears the surface; when snapped, make it crisp and attached. For wall-mounted panels, add a subtle ambient-occlusion halo. On standalone hardware, a projected blob decal is far cheaper than real-time shadow maps and reads well.
- **Do not rely on shadows alone** for depth; pair with occlusion (environment depth if available) and motion parallax.

#### Snap preview ghosts

- Render the candidate snapped object as a translucent ghost (20–30% alpha, neutral gray, thin outline; Meta uses BCBCBC 25% + white outline) plus a matching surface marker. Avoid showing a second fully-lit copy; it reads as duplication.
- Preview the **orientation** as well as position. For walls, show the panel upright; for desks, show the base flush.
- Add a faint “constraint line” or bracket from the current pose to the snapped pose for moves longer than ~10 cm; fade it as the object approaches.

### 3.3 Motion-based pseudo-haptics without rumble

Pseudo-haptics changes the mapping between user action and visual feedback to evoke weight, resistance, stiffness, or friction ([Pseudo-Haptics Survey, IEEE Access 2024](https://ieeexplore.ieee.org/document/10547259)). For bare hands, the practical toolkit is:

| Technique | Implementation | Evidence | Use / caution |
|---|---|---|---|
| **Weight / inertia via C/D ratio** | Scale displayed displacement: `p_display += c * (p_hand - p_hand_prev)` with `c < 1` (heavier) or `c > 1` (lighter) during lift/drag | C/D < 1 perceived heavier; dynamic C/D changes around 0.6 can convey filling/pouring weight ([CHI 2024](https://dl.acm.org/doi/10.1145/3613904.3642552)); pseudo-weight illusion **habituates** over repeated lifts ([Frontiers 2024](https://www.frontiersin.org/journals/virtual-reality/articles/10.3389/frvir.2024.1442829/full)) | Use subtle `c ≈ 0.85–0.95` on vertical lift/drag of heavy objects, not on precise placement. Vary with context and avoid constant repetition |
| **Resistance near obstacles / snap zones** | Blend C/D from 1.0 down to ~0.8–0.9 as object enters a “resistance band” near a snap target or obstacle; return to 1.0 on exit | Cursor slowing on screen induces resistance percept ([Frontiers 2021](https://www.frontiersin.org/journals/psychology/articles/10.3389/fpsyg.2021.652781/full)); pseudo-stiffness C/D 0.7–3.5 undetected in pressing task ([CHI 2023](https://dl.acm.org/doi/10.1145/3544548.3581223)) | Combine with an opposing visual force cue (slight regain of C/D as user “pushes harder”) to feel springy rather than laggy; keep lag < 1–2 cm |
| **Sticky surface / adhesion** | Blend motion gain + local surface deformation + short audio/vibration-like visual shiver during attach/detach | ISMAR 2025 sticky-surface study: multi-cue reduced JND by 44% (1.8× finer), doubled discriminable levels from ~8 to ~16 ([ISMAR 2025](https://ieeexplore.ieee.org/document/11220423)) | Excellent for “magnetic snap” and “attach/detach”; use subtle mesh/outline deformation near the contact patch, not whole-object wobble |
| **Softness / compliance** | Visual deformation of contacted object grows with applied displacement; higher deformation/action ratio reads softer ([NTT 2021](https://www.rd.ntt/e/research/JN202101_9679.html)); C/D + button impedance combines well ([Pezent et al. 2023](https://advanced.onlinelibrary.wiley.com/doi/full/10.1002/aisy.202200303)) | Use for cushion/soft props, not hard UI |
| **Recoil / weight shift on collision** | Small visual displacement opposite to penetration, exponential return; cap at ~1–1.5 cm | Multi-cue consistency matters; large mismatch breaks agency | Use for blocked/invalid moves and hard stops |
| **Audio-based pseudo-haptics** | Surface-specific impact/scrape sounds tightly synchronized with motion; pitch/level scale with speed/force | Audio-based pseudo-haptics review finds sound can simulate weight, stiffness, roughness, force ([MDPI 2024](https://www.mdpi.com/2076-3417/14/14/6020)); visual vibration + particle + audio improved mid-air button experience ([ISMAR 2025](https://www.computer.org/csdl/proceedings-article/ismar/2025/876100b020/2byArcliafS)) | Keep audio causal and tightly synchronized; use as the primary weight/resistance carrier when hands are bare |

**Guardrails:**

- **Do not deform the cursor/pointer space under the user during fine precision tasks.** Pseudo-haptic C/D changes should apply to the *displayed object* while the control point follows the hand; otherwise users feel the interface is laggy or broken.
- **Habituation is real.** A constant C/D weight illusion weakens after ~100 lifts, especially for participants with accurate weight perception ([Frontiers 2024](https://www.frontiersin.org/journals/virtual-reality/articles/10.3389/frvir.2024.1442829/full)). Use C/D as a secondary cue, vary it, and never make it the only indication of mass or state.
- **Provide a setting to disable/reduce pseudo-haptics** (accessibility, motion sensitivity, preference).

### 3.4 Spatialized micro-audio feedback

Audio is the cheapest, most reliable “haptic” channel for bare hands. Design it as a system:

- **Spatialize at the contact point, not at the head.** Meta’s ray select uses a **3D-positioned click sound at the hit point** ([Ray casting specs](https://developers.meta.com/horizon/design/raycasting_specs/)); Apple’s `ManipulationComponent` plays system sounds at begin/handoff/release and lets you replace them with spatially played audio ([ManipulationComponent](https://developer.apple.com/documentation/realitykit/manipulationcomponent), [Step Into Vision](https://stepinto.vision/articles/deep-dive-into-manipulation-on-visionos/)). Spatializing at the object gives positional confirmation even when the hand is outside the fovea.
- **Use broad-band, short, organic sounds for localization.** ICAD 2024 sound-design notes that pure sine-like harmonic tones are hard to localize and recommends full-spectrum/broadband, familiar sounds; the same work notes speaker leakage can compromise localization and open-back headphones may help ([ICAD 2024](https://icad2024.icad.org/wp-content/uploads/2024/06/ICAD_2024_paper_28.pdf)).
- **Keep samples short and mix low:** hover tick ~15–30 ms; grab tick ~30–50 ms; snap clunk ~60–120 ms with short decay; detach pop ~40–80 ms; invalid thud ~80–150 ms. Keep hover sounds at least 10–12 dB below snap sounds; limit simultaneous micro-events (e.g., only the most salient event per 50 ms).
- **Pitch/level maps to physics:** e.g., contact sound level and brightness increase with impact speed; snap “tock” pitch shifts slightly with object size/material; a low-mid thump conveys weight; a tiny high tick conveys latch/click. Avoid randomized pitch on UI sounds (breaks identity); vary ±3–5% for repeated impacts on the same material.
- **When multiple sources confuse localization, use the ventriloquist effect deliberately.** Auptimize (UIST 2024) shows relocating spatial audio cues away from visual elements can reduce identification errors among many XR sources ([Auptimize](https://dl.acm.org/doi/10.1145/3654777.3676424)). For a workspace, fewer simultaneous loops and clear source separation matter more than panning every object. Spatial audio also increases tolerance to visual/vestibular mismatches, e.g. curvature gains in redirected walking ([CHI 2024](https://dl.acm.org/doi/10.1145/3613904.3641919)), though that is a different use case.
- **Controller fallback:** if controllers are present, add a short 8–15 ms pulse on hover-enter/grab/snap; keep audio primary and haptics supplementary so the experience is identical without rumble.

### 3.5 Anti-fatigue ergonomics for 2+ hour productivity sessions

#### Envelope and posture

| Rule | Evidence / source | Implementation in app |
|---|---|---|
| **Most frequent actions should be indirect** (gaze/ray + pinch or hand ray) so hands rest in lap/at sides | Apple HIG recommends indirect gestures for repeated actions and calls direct gestures “best for infrequent use” because arms raised for extended periods tire ([HIG Gestures](https://developer.apple.com/design/human-interface-guidelines/gestures), [HIG Designing for visionOS](https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos)) | Default to ray/near-far hybrid for toolbars, window moves, property edits; reserve direct touch for quick nearby taps/drags |
| **Neutral body:** arms near body, elbows roughly in line with hips; keep hands below heart level unless fitness app | Meta: hands experiences should not feel like exercise; “experience turns into exercise whenever the hands go above the heart” ([Hands principles](https://developers.meta.com/vr/design/hands-plain-language-principles), [Hands](https://developers.meta.com/vr/design/hands)) | Place primary panels/work plane below eye level and within relaxed reach; avoid overhead shelves unless an “extended reach” mode is explicitly entered |
| **No sustained full-arm extension** | Go-Go and its 2025 comparison document “gorilla arm” fatigue and precision loss at extension ([Go-Go](https://dl.acm.org/doi/pdf/10.1145/237091.237102), [Reaching further 2025](https://link.springer.com/article/10.1007/s10055-025-01189-y)) | Use latch/dwell snapping to reduce hold duration; don't require holding the arm out while reading menus; put windows at ~0.8–2.5 m for indirect work |
| **Avoid the middle-distance dead zone (≈0.5–0.8 m)** | Meta: panels there are too close for comfortable ray and too far for direct touch, causing reach–miss–reach loops ([Hands 3D best practices](https://developers.meta.com/horizon/design/hands-3d-best-practices/)) | Spawn windows under ~0.46 m (touch) or at ≥0.8 m (indirect); if a window can enter 0.5–0.8 m, switch its cursor/hover to ray clearly |
| **Head/neck:** avoid >±15° downward head tilt for long periods; keep primary content in comfortable field of view | Meta Hands UI ([link](https://developers.meta.com/horizon/design/hands-ui-best-practices)); Apple HIG spatial layout (field of view; avoid placing content where users must turn head/body) ([link](https://developer.apple.com/design/human-interface-guidelines/spatial-layout)) | Default content around eye-level; user-adjustable “layout profile” (standing/seated/lying); recenter button |
| **Target sizing:** ≥48dp (~22 mm at touch), primary 60dp; angular collider ≥2.5–3°; ≥12 mm spacing; gaze targets ≥3° | Meta Hands UI ([link](https://developers.meta.com/horizon/design/hands-ui-best-practices)), [Inputs and hit targets](https://developers.meta.com/horizon/design/styles_inputs_hit_targets), Meta Eyes ([link](https://developers.meta.com/horizon/design/eyes-best-practices)) | Use angular size for scaling UI with distance; keep invisible hit slop; avoid dense tool clusters |
| **Avoid sustained pinch / precision grip** | Hand-tracking gestures fatigue; Meta recommends not assuming all fingers curl, supporting gesture switching, and rest periods ([Hands best practices](https://developers.meta.com/horizon/design/hands-best-practices), [Grab specs](https://developers.meta.com/horizon/design/grab_specs)) | For long carries, offer **latch carry** (after 400–600 ms dwell or a double-pinch, object stays attached to the hand/ray until a second pinch drops it) with clear “carried” visual state and cancel; alternatively two-stage pick → place (tap object, move hand at leisure, tap to drop) for distant/eye-assisted moves |
| **Visual comfort:** avoid peripheral motion, keep stationary frame, fade large moves | Apple HIG Motion ([link](https://developer.apple.com/design/human-interface-guidelines/motion)) | When windows move large distances, fade or collapse opacity; avoid continuously animated backgrounds; no head-locked content |
| **Rest & pacing** | Meta explicitly recommends rest periods, avoiding time-based/reflex-heavy events, and letting users progress at their own pace ([Hands best practices](https://developers.meta.com/horizon/design/hands-best-practices)) | Offer optional break reminder every 30–45 min (product default; not a clinical prescription), “rest pose” toggle that docks tools, and no timed interactions in workspace mode |
| **Layout persistence & presets** | Virtual Desktop/Immersed/Workrooms all save or restore layouts; visionOS restores window positions | Persist per-task layouts (writing/coding/meeting), per-user handedness, preferred interaction distance, and UI scale; offer one-tap “reset to comfort layout” |

#### Cognitive ergonomics

- **One core interaction, used everywhere.** Meta’s hand design principles: teach one core interaction (grab), use it consistently; reduce gesture vocabulary; don't map every controller button to a gesture ([Hands principles](https://developers.meta.com/vr/design/hands-plain-language-principles), [Hands best practices](https://developers.meta.com/horizon/design/hands-best-practices)). For this workspace: **pinch/palm = grab; ray+pinch = select/carry at distance; two hands = transform; handles = precision**.
- **Do not mix direct object manipulation and indirect menus with identical visuals.** Meta calls this “role confusion”; use different hover/cursor styles and distinct learned sounds for “grabbed” vs “clicked” ([Hands 3D best practices](https://developers.meta.com/horizon/design/hands-3d-best-practices/), [Hands UI best practices](https://developers.meta.com/horizon/design/hands-ui-best-practices)).
- **Use gesture gating** (proximity or hover state) to prevent accidental activations, and keep gesture set small; rapid transitions can cause unintended intermediate states ([Gesture Design](https://developers.meta.com/vr/design/hands-gesture-design)).

---

## 4. Platform-agnostic UX blueprint and reference matrix

### 4.1 Core interaction contract (normative for the app)

1. **Grab is sacred; releasing is cheap.** Hysteresis on start/stop (pinch 1.6 cm → 3 cm; palm 0.9 → 0.85; hover 5 → 8 cm; hybrid 1 → 8 cm; ray cone 10° → 20° with 100 ms). Never drop a grab because a finger curls differently — allow pinch↔palm switching without release. If tracking is lost, hold the object in place for 100–150 ms before treating it as released, then release without throwing (Meta handles tracking loss by stopping object motion).
2. **Direct near, indirect far, no silent middle.** Define zones relative to the user’s chest/head: direct ≤ ~0.46 m; hybrid ray around 0.7 m; indirect 0.8–3 m. If the user moves a panel into the middle zone, switch cursor visuals to ray and show a state cue.
3. **Windows orbit; objects have weight; handles are precise.** Use spherical orbit + radial offset for windows; kinematic transforms for handles; compliant spring only for heavy 3D props. Never apply throw physics to UI panels.
4. **Two hands = one transform.** Use grab-point-preserving math; uniform scale by default; re-baseline on hand count change; deadzones; clamp scale; optional axis lock; fall back gracefully to one hand with no jump.
5. **Snap is previewed, hysteretic, and reversible.** Ghost before lock; enter/exit radius and angle hysteresis; hold or explicit magnet; show lock state; pull away to detach; anchor persistent placements.
6. **Physics is bounded.** Spring gains mass-normalized; ζ≈1; force/acceleration clamp; tether limit; CCD for fast/small; collision cooldown after throw; detach cleanly when overstretched.
7. **Feedback is consistent and quiet.** One state → one dominant cue; no rumble required; spatial audio at the event point; direct vs menu sounds distinct; allow “reduce feedback” setting.
8. **Accessibility/comfort defaults:** seated-friendly layout, dominant-hand setting, handedness mirroring for grab poses, latch carry option, ray-only mode, larger targets/UI scale, toggle vs hold input, rest reminder, and controller fallback with haptics.

### 4.2 Reference parameter sheet

**[FACT]** marks values taken from platform docs; **[REC]** marks engineering starting values.

| Parameter | Value | Tag / rationale |
|---|---|---|
| Pinch start / stop max / stop offset | 0.016 m / 0.03 m / 0.02 m | FACT — Meta Grab specs |
| Direct pinch hover enter / exit | 0.05 m / 0.08 m | FACT — Meta |
| Palm grab start / release | 0.9 / 0.85 curl strength | FACT — Meta |
| Palm hover enter / exit | 0.08 m / 0.10 m | FACT — Meta |
| Hybrid hover enter / exit | 0.01 m / 0.08 m | FACT — Meta |
| Direct pinch collider | 0.05 m sphere between strongest pinch fingers | FACT — Meta |
| Far targeting cone / untargeting / dwell | 10° / 20° / 100 ms; start 0.05 m, max 5 m | FACT — Meta |
| Ghost target / ghost hand | 25% alpha, BCBCBC, solid white outline; ghost target moves at 10 m/s ease-in-out | FACT — Meta |
| Ray visual | hit-test 10 m; visible beam 0.25 m (hands) / 0.35 m (controllers); 3 mm radius; 10 cm hand offset; fade last 5 cm near surface | FACT — Meta ray specs |
| Cursor transitions | hover 0.3 s; press 0.08 s; release 0.1 s; removal 0.5 s; poke 0.1 s | FACT — Meta ray specs |
| Cursor ring select scale | ~83% of hover radius; interpolates with pinch strength | FACT — Meta ray specs |
| Near-hover elevation | 4–8 mm toward user, return τ 80–120 ms | REC |
| Pinch-readiness ring | constant angular size; radius lerp hover→0.83× hover via smoothstep(pinch 0.2–0.8) | REC, based on Meta/HoloLens |
| Bimanual scale deadzone / exit | 4% enter / 2% exit of hand span | REC |
| Bimanual rotation deadzone | 2° enter / 1° exit; axis snap 12–15° enter / 20–22° exit | REC |
| Bimanual scale clamp | objects 0.25–4×; windows 0.4–2.5× | REC (compare Meta example 0.5–2.0) |
| Bimanual scale rate limit | 2.0–2.5 s⁻¹ in log-scale | REC |
| Window orbit radius clamp | 0.6–3.0 m; indirect work 0.8–2.5 m; elevation clamp ±55–60° | REC, aligned with Meta distance guidance |
| Snap capture radius | max(4 cm, 0.35 × footprint diagonal) | REC |
| Snap capture angle | ≤ 18–20° normal alignment | REC |
| Snap dwell / detach | 200–350 ms capture; exit at 1.6–2.0× radius or 1.5–2.0× angle for 80–150 ms; 150–250 ms re-snap cooldown | REC, hysteresis pattern from Meta/Apple |
| Snap animation | 120–220 ms ease-out or spring 6–8 Hz, ζ≈1 | REC |
| Physics follower | f_n 4–8 Hz, ζ 0.9–1.0; acceleration/force clamp; substep at ≥90 Hz; tether detach at 0.20–0.30 m for >150–250 ms | REC; compare MRTK SpringDamping/ForceLimit and Jolt SpringSettings |
| Throw estimator | 0.12–0.25 s window, 10-sample RANSAC or peak-±25 ms; v += ω×r; freeze at release; clamp v, ω; 150–250 ms hand collision off | REC; XRI 0.25 s/20 frames, Meta RANSAC 10 samples/deadzone 2, Alyx peak style |
| Visual finger clamp | skin offset 4–8 mm; per-joint correction limit 15–20°; ghost fade starts 1.5–2 cm beyond clamp; ghost alpha ≤0.35 | REC |
| Pseudo-haptic C/D | heavy drag 0.85–0.95; obstacle/snap resistance 0.8–0.9; vertical lift only; disable for precision mode | REC |
| Audio levels/durations | hover tick 15–30 ms; grab tick 30–50 ms; snap clunk 60–120 ms; hover bus ≥10–12 dB below snap | REC |
| Hover highlight fade | 150–250 ms; snap preview 120–200 ms | REC (Meta hover color 0.3 s) |
| Target sizes | ≥48dp (~22 mm touch), 60dp primary, 2.5–3° angular, 12 mm gap, gaze ≥3° | FACT — Meta Hands UI / Inputs and hit targets / Eyes |
| Head tilt budget | ±15° | FACT — Meta |
| Direct / hybrid / indirect distances | ≤~0.46 m / ~0.7 m / 0.8–3 m; avoid 0.5–0.8 m dead zone | FACT — Meta |
| Default window distance | visionOS opens at ~2 m with dynamic scale | FACT — Apple |

### 4.3 Upgrade priority matrix — biggest jump in comfort and precision per unit effort

| Priority | Upgrade | Comfort impact | Precision impact | Effort | Why first |
|---|---|---|---|---|---|
| **P0** | Hysteretic grab/hover thresholds + pinch/palm switching + grab poses / ghost hand state | ★★★★★ | ★★★★☆ | M | Removes flicker, accidental drops, and most “hand tracking feels bad” complaints |
| **P0** | Near/far zone model + ray/near-far hybrid + target sizing / angular scaling | ★★★★★ | ★★★☆☆ | M | Enables relaxed seated use; avoids the 0.5–0.8 m dead zone; makes far UI readable |
| **P0** | Spherical-orbit window drag + radial offset + face-user + snap-to-wall hold | ★★★★★ | ★★★★☆ | M | Keeps workspace legible and reachable; prevents lost/near-clipping windows |
| **P0** | Bimanual grab-point-preserving transform with deadzones, re-basing, clamps | ★★★★☆ | ★★★★☆ | M | Makes scale/rotate feel stable; eliminates jumps and jitter |
| **P0** | Previewed magnetic snap with enter/exit hysteresis, alignment, lock icon, anchors | ★★★★☆ | ★★★★★ | M | Turns rough placement into confident, fast, repeatable placement |
| **P1** | Distance-grab triad (ghost target / anchor-at-hand + nonlinear reel / ghost hand) | ★★★★☆ | ★★★★★ | M–L | Covers pull-to-inspect, coarse distant placement, and precise distant docking |
| **P1** | Gizmo/axis handles + constraint pipeline (move/rotate/scale/plane/apparent size) | ★★★☆☆ | ★★★★★ | M | Needed for CAD-like precision and final alignment; DOF separation evidence |
| **P1** | Virtual arcball / grab-and-twirl rotation + axis snap | ★★★☆☆ | ★★★★☆ | S–M | Reduces repeated arm/wrist clutching; far objects become inspectable |
| **P1** | Kinematic vs compliant spring object modes with force limits + visual/physics split | ★★★☆☆ | ★★★☆☆ | L | Delivers “weighty” collision-aware furniture without hurting UI; needs tuning |
| **P1** | Visual hand clamp + ghost fingertips / see-through + hold pose blending | ★★★★☆ | ★★★★☆ | M | Eliminates clipping and improves sense of contact; evidence-backed |
| **P1** | Feedback state machine + spatial micro-audio + contact shadows + snap previews | ★★★★☆ | ★★★☆☆ | S–M | Cheapest way to make bare-hand interaction feel responsive and legible |
| **P2** | Throw/flick inertia with windowed estimator, lever arm, clamp, cooldown | ★★☆☆☆ | ★★☆☆☆ | S–M | Adds delight for physical props; not needed for windows |
| **P2** | Pseudo-haptic C/D resistance/weight + deformation + multi-cue snaps | ★★★☆☆ | ★★☆☆☆ | M | Enhances perceived weight/stickiness; guard against habituation and precision loss |
| **P2** | Latch carry / two-stage pick–place, rest reminders, layout presets, handedness mirroring | ★★★★★ (long sessions) | ★★★☆☆ | S–M | Directly targets 2+ hour fatigue; low-risk UX option |

### 4.4 Verification & usability test plan (minimum)

- **Task battery:** (1) move/resize an existing window to a comfortable spot; (2) dock a 3D object onto a desk/wall/shelf with orientation; (3) two-hand scale + rotate a panel/model while keeping it aligned; (4) distant pick + inspect + return/re-place; (5) throw a light prop into a bin (if supported); (6) 15-min continuous layout task to check fatigue.
- **Metrics:** completion time, position error (cm), angular error (°), scale error (%), number of **clutches** (regrasps), overshoot/penetration time ratio, drop rate, accidental snap/capture rate, snap settle time, hand-clipping frames, NASA-TLX, fatigue/comfort Likert, preference, and (for bimanual) pivot drift. For long sessions: every 15–20 min NASA-TLX and neck/arm/shoulder discomfort scale.
- **Instrumentation:** log state transitions (`hover→grab→snap→detach`), thresholds hit, hand tracking confidence/occlusion, frame drops, physics step time, and average correction magnitude for visual hand clamping.
- **Track tracking-related regressions separately:** compare bare-hand vs controller in the same build; compare PICO 4 Ultra vs Quest if possible; test low light, hand-over-hand occlusion, fast motions, and hand sizes with scaled poses (0.70 / 1.00 / 1.30 as Meta recommends).
- **Physical safety:** never place UI where a natural reach hits a real wall/desk; keep a 5–10 cm safety margin from detected obstacles; pass-through edge cases should show a boundary warning, not just clip.

### 4.5 Portability matrix for standalone OpenXR headsets (including PICO 4 Ultra)

| Capability | visionOS / RealityKit | Meta Horizon / ISDK (Unity) | Unity XRI 3.x + MRTK3 | Godot 4 + OpenXR | PICO 4 Ultra | WebXR |
|---|---|---|---|---|---|---|
| **Hand joints & pose** | ARKit hand tracking via visionOS providers / RealityKit | ISDK hands; OpenXR hand tracking + hand interaction profile; 26 joints | XR Hands + OpenXR; XRI interactors | `OpenXRInterface` + `XRHandTracker` / `XRNode3D`; OpenXR hand tracking extension enabled by default ([Godot docs](https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html)) | Hand tracking; OpenXR Hand Interaction Profile, Hand Interaction Poses, Palm Poses **only on PICO 4 Ultra series** in Unity OpenXR SDK 1.2.1+; 26 joints; 60 Hz high-frequency mode (higher CPU cost); adaptive hand models ([PICO hand tracking](https://developer.picoxr.com/document/unity-openxr/hand-tracking/), [Integration SDK hand tracking](https://developer.picoxr.com/document/unity/hand-tracking/)) | WebXR Hand Input (joint poses; quality varies by runtime/browser) |
| **Grab, pinch/palm strengths** | `ManipulationComponent` / gestures; no low-level raw pinch API needed | `HandGrabAPI`; pinch start 1.6 cm, etc.; grab types/pinch/palm | XRI Hands Interaction Demo via OpenXR Hand Interaction Profile; raw `pinchValue`/`graspValue` available on PICO | Compute from joints, or use hand interaction profile digital actions where exposed | XRI 3.0+ with Hand Interaction Profile; binds `pinchReady`, `graspFirm`, `pinchValue`, `graspValue` ([PICO hand tracking](https://developer.picoxr.com/document/unity-openxr/hand-tracking/)) | Compute from joints; no standard pinch value |
| **Eye / gaze pointing** | System gaze+pinch; app hover effects; raw gaze not generally exposed | Eye tracking on supported devices (e.g., Quest Pro); feature-detect; `GazeInteractor` / gaze assistance | XRI `XRGazeInteractor` where runtime supports | OpenXR eye gaze extension if runtime provides it | **PICO 4 Ultra / Ultra Enterprise: no eye tracking** (PICO compatibility table: eye tracking ✗; PICO 4 Pro/Enterprise only) ([PICO requirements](https://developer.picoxr.com/document/unity/hardware-and-software-requirements/)) | No standard eye tracking; feature-detect |
| **Controllers** | Not primary; trackpad/pointer input where supported | `GrabInteractor`, `DistanceGrabInteractor`, ISDK controller hands | `XRDirectInteractor`, `XRRayInteractor`, NearFarInteractor | OpenXR action map; PICO 4 Ultra controller profile merged in Godot 4.3/4.4 ([PR #103234](https://github.com/godotengine/godot/pull/103234)) | Trigger/grip/thumbstick/primary/secondary/menu per PICO OpenXR input mapping ([PICO mapping](https://developer.picoxr.com/document/unity-openxr/input-mapping)); XRI 3.0 compatible | Gamepad/XR controller profiles; limited |
| **Manipulation layer** | RealityKit components/events; custom constrain on `DidUpdateTransform` | ISDK `Grabbable` + transformers + `SnapInteractor` | XRI grab transformers + MRTK `ObjectManipulator`, `BoundsControl`, constraints | Custom nodes/scripts; no built-in XRI-equivalent grab transformer stack — implement the grab-point math directly | Same as Unity XRI/MRTK or Godot custom; no PICO-specific grab transformer | Custom JS/TS; use Three.js/A-Frame/Babylon utilities or custom |
| **Physics** | RealityKit physics + `ManipulationComponent` inertia; limited custom joint control | Unity PhysX (or Havok package); ISDK physics/throw calculators | Unity PhysX / XRI rigidbodies | Godot Jolt or GodotPhysics; `Generic6DOFJoint3D` supports spring stiffness/damping/equilibrium and frequency mode ([Generic6DOFJoint3D](https://docs.godotengine.org/en/stable/classes/class_generic6dofjoint3d.html), [Using Jolt](https://docs.godotengine.org/en/stable/tutorials/physics/using_jolt_physics.html)) | Engine physics on XR2 Gen 2; budget for simplified colliders; no vendor physics-hand API | Rapier / cannon-es / Jolt WASM; budget constrained |
| **Scene understanding (planes / mesh)** | ARKit plane/scene reconstruction; world anchors | Meta Scene API/MRUK; Spatial Anchors | AR Foundation + provider plugins; Meta XR SDK; PICO Sense Pack | Vendor plugins; OpenXR scene understanding extensions vary | **Sense Pack:** Spatial Mesh, Scene Capture (semantic room calibration), Spatial Anchor, Shared Spatial Anchor, MR Safeguard ([Sense Pack overview](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/)); plane detection added in Unity Integration SDK 3.4.0 ([release notes](https://github.com/pico-developer/pico-unity-integration-sdk)). In **OpenXR mode**, Spatial Mesh/Scene Capture/anchors are listed as supported, while plane detection was not in the older compatibility table — derive planes from mesh or use Integration SDK ([functionality table](https://developer.picoxr.com/document/pico-unity-quickstart/functionalities-supported-by-each-development-mode)) | WebXR Plane Detection / Depth Sensing (optional, device-dependent) |
| **Spatial audio** | RealityKit `playAudio`, spatial sources; system sounds | Unity spatial audio / Meta XR Audio SDK; Meta ray click positioned at hit point | Unity AudioSource spatial blend / spatializers | `AudioStreamPlayer3D`, HRTF panning; web/WAV/OGG assets | Spatial audio plugin in PICO Integration SDK 3.0/Sense Pack; Unity spatializer ([PICO resources](https://developer.picoxr.com/pico4-ultra/)); test with headset speakers | Web Audio `PannerNode` (HRTF) |
| **Hover / affordance rendering** | `HoverEffectComponent` (spotlight/highlight/shader); `HoverState` shader node | Custom shaders + XRI/ISDK affordance state providers | XRI Affordance State Provider + material property receivers | Custom shaders/materials | Same as Unity/Godot; keep mobile shader variants | Custom CSS/Three.js materials |
| **Haptics** | Not applicable on bare hands; no controller | Controller haptics via ISDK/XRI | XRI haptic events | OpenXR haptic output (controllers only) | Controller haptics supported (Integration SDK, XRI; PICO OpenXR has haptic feedback in XR mode; see compatibility table) | `XRGamepadHapticActuator` where available |
| **OpenXR runtime note** | Native visionOS | Unity + OpenXR / Meta XR | Unity OpenXR | OpenXR 1.1 conformant on PICO 4 Ultra with OS 5.12+ per community extension reports; generic loader since 5.9.0 ([Pico Wiki](https://pico.crx.moe/docs/pico-openxr/supported-extensions/)) | Target OS: hand tracking docs say 5.12.0+; OpenXR SDK 1.4.0 says device system 5.13.0+ ([release notes](https://github.com/Pico-Developer/PICO-Unity-OpenXR-SDK/releases)); validate on target OS | Browser WebXR on Chromium 125+ on PICO Ultra ([PICO resources](https://developer.picoxr.com/pico4-ultra/)) |

#### PICO 4 Ultra portability notes (actionable)

- **Use OpenXR as the abstraction seam.** All manipulation math (hysteresis, grab-point-preserving bimanual transform, orbit, snap, PD follower) should live in engine-agnostic controller classes that consume a normalized input snapshot: `{headPose, leftHand{Pose, joints[], pinchStrength, graspStrength, isTracked}, rightHand{...}, ray{Ray, isHit, ...}, controllerButtons...}`. On PICO, adapt from XR Hands / OpenXR hand interaction profile; on visionOS, from `ManipulationComponent`/ARKit; on WebXR, from `XRHand` joint poses.
- **No eye tracking assumption.** Consumer PICO 4 Ultra and Ultra Enterprise lack eye tracking per PICO’s own feature table ([PICO requirements](https://developer.picoxr.com/document/unity/hardware-and-software-requirements/)); gaze+finger “force pull” (the FDG 2025 winner) cannot be the default there. Design **hand ray or controller ray** as the primary far-selection method, with gaze as an optional enhancement on headsets that expose it (Quest Pro, enterprise devices).
- **Hand Interaction Profile support is Ultra-only and OS-dependent.** In Unity OpenXR, the Hand Interaction Profile, Hand Interaction Poses, and Palm Poses extensions are supported by **PICO 4 Ultra series only**; hand tracking page says system 5.12.0+, while OpenXR SDK 1.4.0 lists 5.13.0+ ([PICO hand tracking](https://developer.picoxr.com/document/unity-openxr/hand-tracking/), [OpenXR SDK releases](https://github.com/Pico-Developer/PICO-Unity-OpenXR-SDK/releases)). Gate features at runtime and show a clear fallback if the extensions/profile are unavailable.
- **60 Hz hand tracking is opt-in and cannot be disabled at runtime.** PICO warns it incurs higher CPU cost; test default tracking first, enable high-frequency only for fast motion (or expose as a setting). Do not enable it blindly for a battery-sensitive 2-hour workspace ([PICO hand tracking](https://developer.picoxr.com/document/unity-openxr/hand-tracking/)).
- **Scene understanding path:** PICO Sense Pack provides Spatial Mesh, Scene Capture (room calibration with walls/doors/windows/tables/sofas), Spatial Anchor, Shared Spatial Anchor, and MR Safeguard ([Sense Pack](https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/)). For snapping, fuse Spatial Mesh planes + Scene Capture semantics + spatial anchors. If using **Unity OpenXR mode**, verify plane detection availability; the older compatibility table marks Plane Detection unsupported in OpenXR mode while listing Spatial Mesh/Scene Capture/anchors as supported. A robust cross-platform approach is to fit planes from spatial mesh in app code rather than depending on a plane-detection API.
- **Godot path:** Godot 4.3+ has OpenXR hand tracking (`XRHandTracker`, `OpenXRInterface`), PICO 4 Ultra controller profile merged in 4.3/4.4, and Jolt physics with spring joints (`Generic6DOFJoint3D`). The manipulation layer will be custom — there is no built-in `XRGrabInteractable` equivalent — but the math in this report maps cleanly to `Node3D` transforms, `Generic6DOFJoint3D` or manual PD forces, and `AudioStreamPlayer3D`. Validate vendor plugin/runtime hand-tracking quality on device early; community reports show hand-tracking edge cases across PICO OS versions.
- **Performance budget:** XR2 Gen 2 class standalone hardware, 90 Hz display on PICO 4 Ultra ([PICO specs](https://www.picoxr.com/global/products/pico4-ultra/specs)); keep physics bodies for only a handful of active objects, use simple convex/box colliders, cache hand joint buffers, avoid allocations in the interaction loop, and use projected contact-shadow decals rather than extra shadow-casting lights. Split visual updates (per render frame) from physics (fixed 90 Hz; substep only when needed).

---

## 5. Source index

### 5.1 Apple / visionOS / RealityKit

1. Apple HIG — Designing for visionOS: https://developer.apple.com/design/human-interface-guidelines/designing-for-visionos
2. Apple HIG — Spatial layout: https://developer.apple.com/design/human-interface-guidelines/spatial-layout
3. Apple HIG — Gestures: https://developer.apple.com/design/human-interface-guidelines/gestures
4. Apple HIG — Windows: https://developer.apple.com/design/human-interface-guidelines/windows
5. Apple HIG — Eyes: https://developer.apple.com/design/human-interface-guidelines/eyes
6. Apple HIG — Motion: https://developer.apple.com/design/human-interface-guidelines/motion
7. Apple Support — Move, resize, and close app windows: https://support.apple.com/guide/apple-vision-pro/move-resize-and-close-app-windows-dev009366408/visionos
8. Apple Support — Use gestures with Apple Vision Pro: https://support.apple.com/en-us/117741
9. RealityKit — `ManipulationComponent`: https://developer.apple.com/documentation/realitykit/manipulationcomponent
10. RealityKit — `releaseBehavior`: https://developer.apple.com/documentation/realitykit/manipulationcomponent/releasebehavior-swift.property
11. RealityKit — `HoverEffectComponent`: https://developer.apple.com/documentation/realitykit/hovereffectcomponent
12. RealityKit ShaderGraph — Hover State: https://developer.apple.com/documentation/shadergraph/realitykit/hover-state-\(realitykit\)
13. SwiftUI — `WorldScalingBehavior`: https://developer.apple.com/documentation/swiftui/worldscalingbehavior
14. WWDC23 10113 — Take SwiftUI to the next dimension: https://developer.apple.com/videos/play/wwdc2023/10113/
15. WWDC24 10103 — Discover RealityKit APIs: https://developer.apple.com/videos/play/wwdc2024/10103
16. WWDC25 274 — Better together: SwiftUI and RealityKit: https://developer.apple.com/videos/play/wwdc2025/274/
17. Step Into Vision — Deep Dive into Manipulation on visionOS: https://stepinto.vision/articles/deep-dive-into-manipulation-on-visionos/
18. Step Into Vision — Constrain position with ManipulationComponent: https://stepinto.vision/example-code/constrain-position-with-manipulationcomponent
19. Drew Olbrich — visionOS window-bar drag modifier gist: https://gist.github.com/drewolbrich/3c48b9851423d7128af85e1c4c136ed5
20. Cult of Mac — How spatial UIs work in visionOS (summary of WWDC23 “Principles of spatial design”): https://www.cultofmac.com/news/apple-explains-how-spatial-user-interfaces-work-in-visionos

### 5.2 Meta Horizon OS / Interaction SDK

21. Grab specs (thresholds, ghost affordances, two-hand defaults, handles): https://developers.meta.com/horizon/design/grab_specs
22. Grab usage (kinematic vs physics, anatomy, alignment): https://developers.meta.com/horizon/design/grab_usage
23. Grab best practices: https://developers.meta.com/horizon/design/grab_bp
24. Ray casting usage (three distance-grab modes): https://developers.meta.com/horizon/design/raycasting_usage
25. Ray casting specs (cursor, timings, ray visuals, audio): https://developers.meta.com/horizon/design/raycasting_specs/
26. Hands UI best practices (distances, targets, head tilt, window grab): https://developers.meta.com/horizon/design/hands-ui-best-practices
27. Hands 3D best practices (role confusion, middle distance, panel rotation): https://developers.meta.com/horizon/design/hands-3d-best-practices/
28. Hands best practices: https://developers.meta.com/horizon/design/hands-best-practices
29. Hands plain-language principles: https://developers.meta.com/vr/design/hands-plain-language-principles
30. Hands interaction types: https://developers.meta.com/horizon/design/hands-interaction-types
31. Hands — design & ISDK feature matrix: https://developers.meta.com/vr/design/hands
32. Gesture design: https://developers.meta.com/vr/design/hands-gesture-design
33. Windows (Horizon OS design): https://developers.meta.com/horizon/design/windows
34. Windows implementation: https://developers.meta.com/horizon/design/windows_implementation
35. MR design key considerations: https://developers.meta.com/horizon/design/mr-design-guideline
36. Eyes best practices: https://developers.meta.com/horizon/design/eyes-best-practices
36a. Inputs and hit targets: https://developers.meta.com/horizon/design/styles_inputs_hit_targets
37. Meta Quest support — Moving and adjusting windows: https://www.meta.com/help/quest/542427545314119/
38. Interaction SDK — Grabbable: https://developers.meta.com/vr/documentation/unity/unity-isdk-grabbable/
39. Interaction SDK — Choosing a grab type: https://developers.meta.com/horizon/documentation/unity/unity-isdk-choosing-grab-type
40. Interaction SDK — Hand grab interactions: https://developers.meta.com/horizon/documentation/unity/unity-isdk-hand-grab-interaction
41. Interaction SDK — Two-handed grab: https://developers.meta.com/vr/documentation/unity/unity-isdk-two-handed-grab-interaction/
42. Interaction SDK — Create a Hand Grab Pose: https://developers.meta.com/horizon/documentation/unity/unity-isdk-create-handgrab-poses-mac
43. Interaction SDK — HandGrabPose API: https://developers.meta.com/horizon/reference/interaction/v205/class_oculus_interaction_hand_grab_hand_grab_pose
44. Interaction SDK — HandGrabUseInteractable API: https://developers.meta.com/vr/reference/interaction/v81/class_oculus_interaction_hand_grab_hand_grab_use_interactable
45. Interaction SDK — Snap interactions: https://developers.meta.com/horizon/documentation/unity/unity-isdk-snap-interaction
46. Interaction SDK — SnapInteractor API: https://developers.meta.com/horizon/reference/interaction/v203/class_oculus_interaction_snap_interactor
47. Interaction SDK — RANSACVelocity API: https://developers.meta.com/vr/reference/interaction/v209/class_oculus_interaction_throw_r_a_n_s_a_c_velocity
48. Interaction SDK — StandardVelocityCalculator API: https://developers.meta.com/vr/reference/interaction/v72/class_oculus_interaction_throw_standard_velocity_calculator
49. Meta support — Horizon Workrooms discontinued 16 Feb 2026: https://www.meta.com/help/quest/2464765133873078/
50. Meta support — Changes to Horizon Workrooms: https://www.meta.com/help/quest/905237787864011

### 5.3 MRTK / Unity XRI / HoloLens

51. MRTK3 — Object Manipulator: https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-spatialmanipulation/packages/spatialmanipulation/object-manipulator
52. MRTK3 — ObjectManipulator API: https://learn.microsoft.com/en-us/dotnet/api/mixedreality.toolkit.spatialmanipulation.objectmanipulator?view=mrtkspatialmanipulation-3.2
53. MRTK3 — BoundsControl: https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-spatialmanipulation/packages/spatialmanipulation/bounds-control
54. MRTK3 — ConstraintManager: https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk3-spatialmanipulation/packages/spatialmanipulation/constraint-manager
55. MRTK2 — Elastic system: https://learn.microsoft.com/en-us/windows/mixed-reality/mrtk-unity/mrtk2/features/experimental/elastic-system?view=mrtkunity-2022-05
56. Microsoft Learn — Interactable object (ring visual cue): https://learn.microsoft.com/en-us/windows/mixed-reality/design/interactable-object
57. Unity XRI 3.2 — XR Grab Interactable: https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/xr-grab-interactable.html
58. Unity XRI 3.2 — XRGeneralGrabTransformer API: https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/api/UnityEngine.XR.Interaction.Toolkit.Transformers.XRGeneralGrabTransformer.html
59. Unity XRI 3.2 — Near-Far Interactor: https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/near-far-interactor.html
60. Unity XRI 3.2 — XR Ray Interactor: https://docs.unity3d.com/Packages/com.unity.xr.interaction.toolkit@3.2/manual/xr-ray-interactor.html

### 5.4 Flagship apps & spatial OS products

61. ShapesXR — Basic manipulation: https://learn.shapesxr.com/objects-manipulation/basic-manipulation
62. ShapesXR — Gizmo: https://learn.shapesxr.com/objects-manipulation/gizmo
63. ShapesXR — Snapping: https://learn.shapesxr.com/objects-manipulation/snapping
64. Gravity Sketch — Move Objects: https://help.gravitysketch.com/hc/en-us/articles/5912674177309-move-objects
65. Gravity Sketch — Grab: https://help.gravitysketch.com/hc/en-us/articles/5912669405213-grab
66. Gravity Sketch — Smart Move: https://help.gravitysketch.com/hc/en-us/articles/5902584110109-Smart-Move
67. Gravity Sketch — Snapping: https://help.gravitysketch.com/hc/en-us/articles/5912976033693-Snapping
68. Gravity Sketch — Mirror: https://help.gravitysketch.com/hc/en-us/articles/5912776412445-mirror
69. Nonstrict — Launching Bezel for Apple Vision Pro: https://nonstrict.eu/blog/2024/launching-bezel-for-vision
70. Bezel for visionOS: https://nonstrict.eu/bezel/vision
71. Bezel App Store listing: https://apps.apple.com/us/app/bezel-spatial-phone-mirroring/id6476657945
72. XR Guidebook — Virtual Desktop guide: https://xrguidebook.com/guides/virtual-desktop/
73. VR Discord Community — Virtual Desktop guide: https://vrdiscord.com/guides/quest-wireless/virtualdesktop.html
74. Immersed — FAQ: https://immersed.com/faq
75. Brown VR Wiki — Immersed: https://www.vrwiki.cs.brown.edu/vr-visualization-software/collaborative-workspaces/immersed

### 5.5 HCI papers & technical references

76. Poupyrev et al. — The Go-Go Interaction Technique (UIST 1996): https://dl.acm.org/doi/pdf/10.1145/237091.237102
77. Bowman & Hodges — Evaluation of Techniques for Grabbing and Manipulating Remote Objects (I3D 1997): https://www.cise.ufl.edu/research/lok/teaching/ve-s07/papers/grab.pdf
78. Frees et al. — PRISM interaction (TOCHI 2007): https://dl.acm.org/doi/10.1145/1229855.1229857
79. Auteri et al. — Increasing Precision for Extended Reach 3D Manipulation (IJVR 2013): https://ijvr.eu/article/download/2859/8917
80. Hybrid distant manipulation (BMSR + Scaled HOMER), 2024: https://www.mdpi.com/2813-2084/3/1/5
81. Reaching further in VR — velocity-based out-of-reach techniques, 2025: https://link.springer.com/article/10.1007/s10055-025-01189-y
82. Is the Jedi Force Pull Method Effective? (FDG 2025): https://dl.acm.org/doi/full/10.1145/3723498.3723695
83. Virtual Trackball on VR Controller (CHI EA 2023): https://dl.acm.org/doi/10.1145/3544549.3585682
84. TwinSpin (UIST 2025): https://dl.acm.org/doi/10.1145/3746059.3747735
85. Weise et al. — The benefits of DOF separation (VRST 2016): https://dl.acm.org/doi/10.1145/2993369.2993396
86. SnapSteer (VRST 2025): https://dl.acm.org/doi/10.1145/3756884.3765996
87. Nuernberger et al. — SnapToReality (CHI 2016): https://www.hbenko.com/publications/2016/SnapToReality_CHI2016.pdf
88. Mahdi et al. — Pure Physics-Based Hand Interaction in VR (GRAPP 2024): https://hal.science/hal-04509013v1/file/physics_interaction_vr_GRAPP.pdf
89. Comparing Physics-based Hand Interaction: HPTK+ vs CLAP (IEEE VR 2024): https://www.computer.org/csdl/proceedings-article/vr/2024/740200a743/1WaaQziwyvS
90. Enhancing hand-object interactions in VR for precision manual tasks (Virtual Reality 2024): https://link.springer.com/article/10.1007/s10055-024-01055-3
91. Burns et al. — The Hand Is More Easily Fooled than the Eye (Presence 2006): https://doi.org/10.1162/pres.15.1.1
92. Prachyabrued & Borst — Design and Evaluation of Visual Interpenetration Cues in Virtual Grasping (TVCG 2016): https://vrlab.cmix.louisiana.edu/wp-content/uploads/2025/04/Prachyabrued_Borst_GraspCues_TVCG.pdf
93. Using visual feedback to improve hand movement accuracy in confined-occluded spaces (Visual Computer 2022): https://link.springer.com/article/10.1007/s00371-022-02424-2
94. Pseudo-Haptics Survey (IEEE Access 2024): https://ieeexplore.ieee.org/document/10547259
95. A Review of Recent Literature on Audio-Based Pseudo-Haptics (Applied Sciences 2024): https://www.mdpi.com/2076-3417/14/14/6020
96. Sticky-surface pseudo-haptics (ISMAR 2025): https://ieeexplore.ieee.org/document/11220423
97. Visual and Auditory Feedback of Vibration, and Particle Effects for Pseudo-Haptic Button Interaction (ISMAR 2025): https://www.computer.org/csdl/proceedings-article/ismar/2025/876100b020/2byArcliafS
98. Influence of habituation on pseudo-haptic weight perception (Frontiers in VR 2024): https://www.frontiersin.org/journals/virtual-reality/articles/10.3389/frvir.2024.1442829/full
99. Experiencing Dynamic Weight Changes in VR Through Pseudo-Haptics and Vibrotactile Feedback (CHI 2024): https://dl.acm.org/doi/10.1145/3613904.3642552
100. Using Pseudo-Stiffness to Enrich the Haptic Experience in Virtual Reality (CHI 2023): https://dl.acm.org/doi/10.1145/3544548.3581223
101. The Effect of Spatial Audio on Curvature Gains in VR Redirected Walking (CHI 2024): https://dl.acm.org/doi/10.1145/3613904.3641919
102. Auptimize — Optimal Placement of Spatial Audio Cues for XR (UIST 2024): https://dl.acm.org/doi/10.1145/3654777.3676424
103. Wu et al. — A Spatial Audio System for Co-located Multi-participant XR (ICAD 2024): https://icad2024.icad.org/wp-content/uploads/2024/06/ICAD_2024_paper_28.pdf
104. Shedding Light on Cast Shadows: Perceived Ground Contact in AR and VR (TVCG 2022): https://computer.org/csdl/journal/tg/2022/12/09490310/1vmGThNh9jq
105. Towards Better Throwing: Point of Release Mechanics in VR (GI 2024): https://www.cs.ucf.edu/~jjl/pubs/gi24-16final.pdf
106. QuakeVR — VR throwing analysis notes: https://github.com/vittorioromeo/quakevr/blob/master/docs/vr-port/THROWING.md
107. Karl Lewis — How to Improve Throwing Physics in VR: https://karllewisdesign.com/how-to-improve-throwing-physics-in-vr
108. Matt Newport — Hand-tracked controls in VR throwing: https://blog.mattnewport.com/hand-tracked-controls-in-vr-throwing
109. Jolt Physics — `SpringSettings`: https://jrouwe.github.io/JoltPhysics/class_spring_settings.html
110. Godot docs — Using Jolt Physics: https://docs.godotengine.org/en/stable/tutorials/physics/using_jolt_physics.html
111. Godot docs — `Generic6DOFJoint3D`: https://docs.godotengine.org/en/stable/classes/class_generic6dofjoint3d.html
112. Godot docs — OpenXR hand tracking: https://docs.godotengine.org/en/stable/tutorials/xr/openxr_hand_tracking.html

### 5.6 PICO / OpenXR portability

113. PICO 4 Ultra developer resources: https://developer.picoxr.com/pico4-ultra/
114. PICO 4 Ultra specs: https://www.picoxr.com/global/products/pico4-ultra/specs
115. PICO Unity OpenXR SDK releases (Hand Interaction Profile/Poses/Palm on Ultra; 60 Hz): https://github.com/Pico-Developer/PICO-Unity-OpenXR-SDK/releases
116. PICO OpenXR hand tracking: https://developer.picoxr.com/document/unity-openxr/hand-tracking/
117. PICO Unity Integration SDK hand tracking: https://developer.picoxr.com/document/unity/hand-tracking/
118. PICO controller & HMD input mapping: https://developer.picoxr.com/document/unity-openxr/input-mapping
119. PICO functionalities supported by each development mode: https://developer.picoxr.com/document/pico-unity-quickstart/functionalities-supported-by-each-development-mode
120. PICO Sense Pack overview: https://developer.picoxr.com/document/pico-unity-pico-xr-guide/sense-pack-overview/
121. PICO hardware/software requirements (device feature matrix; eye tracking ✗ on PICO 4 Ultra): https://developer.picoxr.com/document/unity/hardware-and-software-requirements/
122. PICO Unity Integration SDK releases (plane detection in 3.4.0): https://github.com/Pico-Developer/PICO-Unity-Integration-SDK
123. Godot PR — PICO 4 Ultra controller interaction profile: https://github.com/godotengine/godot/pull/103234
124. Pico Wiki — OpenXR supported extensions: https://pico.crx.moe/docs/pico-openxr/supported-extensions/

---

*Prepared for the spatial workspace research track, 2026. All platform behaviours and thresholds should be re-verified against the target OS/SDK version at implementation time; vendor specs change frequently. No source code was modified.*
