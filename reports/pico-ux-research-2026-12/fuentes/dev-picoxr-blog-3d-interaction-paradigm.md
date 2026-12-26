# Fuente: https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/
# Fecha de consulta: 2026-12-22

[News](https://developer.picoxr.com/blog/?tab=blog)

A New 3D Interaction Paradigm for Spatial Applications

A New 3D Interaction Paradigm for Spatial Applications

ΓÇï

ΓÇïΓÇï![](https://p9-arcosite.byteimg.com/tos-cn-i-goo7wpa0wc/8aed5751e5f9429392d4e1a8a46a4491~tplv-goo7wpa0wc-quality:q75.image)ΓÇï

ΓÇï

PICO OS 6 introduces a more unified set of foundational "3D Object Interaction" capabilities at the interaction level: from interaction conditions (making objects hittable by the interaction system) to interaction actions (Tap/Drag/Scale/Rotate/Pointer), and finally to interaction effects (highlighting, moving, scaling, rotating, momentum poking). It provides a unified input paradigm to cover eye tracking, hand gestures, and controllers. Under the same SpatialView + Compose input framework, it simultaneously supports hand gestures, gaze coordination, controller rays, and pointer-based inputs. Furthermore, it uses a finer-grained interaction type (InteractionKind) to distinguish how different input methods trigger the same type of interaction action.ΓÇï

The goal of these capabilities is clear: to enable developers to build more intuitive and natural interaction experiences with fewer branches and a more consistent input model. This is especially true for scenarios requiring frequent manipulation of 3D content (model viewing, content editing, spatial UI, display interactions), where it can significantly reduce accidental touches and fatigue, while improving overall feel and predictability.ΓÇï

ΓÇï

Highlights:ΓÇï

Unified Interaction Condition Specification: Uses CollisionComponent+ InteractableComponentto uniformly define an entity's hittable range and interactive state, ensuring consistent and predictable hit and response behaviors.ΓÇï

Unified Multi-modal Input Paradigm: Uses Modifier.pointerInput on SpatialView as a unified entry point, covering eye tracking, hand gestures, and controller inputs, making it easy to reuse the same object rules, feedback rules, and interaction semantics.ΓÇï

Core Interaction Action Coverage: Provides core interface capabilities starting with detectSpatial (Tap/Drag/Scale/Rotate/PointerEvent) to cover selecting, grabbing and moving, two-handed scaling, two-handed rotating, and lower-level pointer event extensions.ΓÇï

Multi-source Interaction Type Differentiation: Distinguishes interaction sources (DirectPinch / Poke / GazePinch / RayBasedPinch / Pointer) through the interactionKind property within the same action interface. This allows the same action to express different semantics (e.g., drag can be used for pinch-to-move or poke-to-rotate).ΓÇï

Enhanced Rotation Experience: Supports modes like delayed rotation and momentum rotation, providing a more continuous and natural interaction feel for large-angle and multi-turn rotation scenarios.ΓÇï

ΓÇï

Interaction Conditions: Making 3D Objects "Touchable and Responsive"ΓÇï

In spatial applications, not all entities are directly manipulable by the user by default. To make a 3D object support basic interactions like "tapping/pinching/poking", two conditions must be met:ΓÇï

\1) The Object has Collision Volume (Collision)ΓÇï

Configure a collision volume for the entity to define the spatial range where interactions can occur. Common related elements include:ΓÇï

- CollisionComponent: Enables the collision volume for the entity.ΓÇï

- ShapeResource: Defines the collision shape (e.g., Box / Sphere / ConvexMesh).ΓÇï

- PhysicsMaterialResource: Collider material (default settings work for most interaction scenarios).ΓÇï

Common Configuration Methods:ΓÇï

- Bounding Box Generation (Box / Sphere): High configuration efficiency and low performance overhead. Suitable for rapid prototyping, regular geometry, or scenarios with a large number of objects.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Box cube colliderΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Sphere spherical colliderΓÇï

ΓÇï

- Mesh-based Generation (ConvexMesh): Fits the model contour more closely, resulting in more precise interactions. Suitable for objects requiring high accuracy for edge touching. You can use the [PICO Spatial Editor](https://developer.picoxr.com/document/spatial-toolkit/know-spatial-editor/) to assist in setting up and adjusting the collision volume.ΓÇï

ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Bounding BoxΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

MeshΓÇï

ΓÇï

\2) The Object is in an Interactable State (Interactable)ΓÇï

Building upon having a collision volume, the entity must also be set to an interactable state:ΓÇï

- InteractableComponent: Marks the entity as interactable, enabling it to respond to input and gesture events from the interaction system.ΓÇï

This setup makes it easy to centrally manage interaction capabilities across different modes (e.g., disabling interactions in viewing mode, enabling them in editing mode), ensuring the object's operability aligns with the product's interaction strategy.ΓÇï

ΓÇï

Interaction Actions: The detectSpatial* Gesture SystemΓÇï

PICO OS 6 provides a set of core interfaces starting with detectSpatial* to capture the most common actions in spatial interaction. The design focus of these interfaces is not to "provide more gestures," but to allow developers to build interactions around stable action semantics: tapping handles triggering, dragging handles manipulation, two-handed gestures handle fine-tuning, and pointer events handle extensions.ΓÇï

ΓÇï

| | | | |
| --- | --- | --- | --- |
| interactive gesturesΓÇï | schematic diagramΓÇï | specific operationΓÇï | use interfaceΓÇï |
| clickΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï | Single hand, quickly bring two fingers together and slightly open, simulating pinching an object ΓÇï | detectSpatialTapGesture ()ΓÇï |
| drag and dropΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï | Single hand, bring two fingers together, pinch a point on the object, then move within spaceΓÇï ΓÇï | detectSpatialDragGesture ()ΓÇï |
| zoomΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï | Two hands, pinch two points on the object, then move hands closer or further apartΓÇï | detectSpatialScaleGesture ()ΓÇï |
| spinΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï | Two hands, pinch two points on the object, then rotate both hands clockwise or counterclockwise simultaneouslyΓÇï | detectSpatialRotateGesture ()ΓÇï |
| custom gestureΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï | Two hands touch the object, then freely manipulateΓÇï ΓÇï | detectSpatialPointerEvent ()ΓÇï |

ΓÇï

These interfaces are typically mounted on the SpatialView's Modifier.pointerInput: the same input paradigm can cover eye tracking, hand gestures, and controllers. ΓÇï

For applications, this significantly simplifies the engineering structure of "coexisting multiple inputs": you are mostly configuring "the semantics of the same action under different inputs" rather than copy-pasting multiple sets of interaction logic.ΓÇï

ΓÇï

Coexistence of Multiple Gestures: One gesture per pointerInput ΓÇï

When an object needs to support Drag + Scale + Rotate simultaneously, it is recommended:ΓÇï

- Do NOT write multiple detectSpatial* within the same pointerInput DSL.ΓÇï

- DO use multiple chained pointerInputs, where each scope is responsible for one gesture (Separate Drag / Scale / Rotate).ΓÇï

This avoids mutual interference caused by the exclusivity of internal gesture recognition. ΓÇï

From an engineering maintenance perspective, this separation is also more suitable for future expansion: you can clearly enable/ disable certain interactions, and it's easier to perform A/B tuning and locate conflicts.ΓÇï

ΓÇï

Accurately Specifying the Interaction Object: TargetEntity ΓÇï

In complex scenarios (multiple interactable entities), you can limit the effective range of a gesture using the targetedToEntity parameter. This is especially crucial in apps with "multi-object editing / multi-level models / coexistence of UI and 3D", because accidental touches are highly destructive to the experience.ΓÇï

- TargetEntity.hit(entity): Only effective for a specific entity and its sub-tree. Suitable for editor logic, like "only manipulate the selected object after selecting it".ΓÇï

- TargetEntity.any { predicate }: Effective for a class of entities that meet the condition. ΓÇï

This makes the behavior more aligned with user expectations (I only affect the object I'm operating on).ΓÇï

ΓÇï

Interaction Types: InteractionKindΓÇï

In some complex scenarios, the gesture action alone is not enough to distinguish the user's actual operation method; this is where we need to further determine the interaction type. Except for detectSpatialPointerEvent(), all interfaces starting with detectSpatial provide an InteractionKind in the callback to identify how the current operation was triggered.ΓÇï

- Single-hand: interactionKindΓÇï

- Two-hand: leftInteractionKind / rightInteractionKindΓÇï

Common types include: ΓÇï

ΓÇï

| | | | | |
| --- | --- | --- | --- | --- |
| Direct PinchΓÇï | Fingertip Touch/PokeΓÇï | Gaze + PinchΓÇï | Controller Ray ClickΓÇï | Pointer InputΓÇï |
| ΓÇï ΓÇïΓÇïΓÇï ΓÇï DirectPinchΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï PokeΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï GazePinchΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï RayBasedPinchΓÇï | ΓÇï ΓÇïΓÇïΓÇï ΓÇï PointerΓÇï |

ΓÇï

In practical development, the same gesture interface often needs to carry multiple operations. For example:ΓÇï

- Single-hand drag ΓåÆ used to move the objectΓÇï

- Single-hand swipe ΓåÆ used to rotate the objectΓÇï

Both of these operations can be implemented via detectSpatialDragGesture(). The key is to determine the current interaction method through InteractionKind, and thereby execute different logic.ΓÇï

For example:ΓÇï

- DirectPinch / GazePinch ΓåÆ treated as "pinch to move"ΓÇï

- Poke ΓåÆ treated as "poke to rotate"ΓÇï

Through this method, you can reuse the same gesture interface while allowing different operation methods to correspond to different effects, making the interaction more intuitive for the user.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

ΓÇï

DirectPinch and GazePinch implement dragging the object.ΓÇï

Poke implements rotating the object.ΓÇï

ΓÇï

ΓÇï

Interaction Effects: Hover, Move, Scale, Rotate, and Momentum PokeΓÇï

Interaction effects dictate the user's "feel": APIs can often make things move, but whether users find it easy to use depends on whether the feedback is clear, whether the behavior aligns with their expectations, and whether continuous operations are effortless.ΓÇï

Highlight Prompts: HoverEffectComponent (Crucial Feedback for Remote Interaction)ΓÇï

- HoverEffectComponent: Triggers a preset highlight when the user's gaze or hand ray sweeps across an entity.ΓÇï

- Applicability: Remote interactions such as eye-hand coordination (GazePinch) and controller rays (RayBasedPinch), reducing fatigue and enhancing comprehensibility.ΓÇï

- ΓÇï

  Replay

  Play

  00:00 / 00:09 Live

  00:00

  Fullscreen

  Cssfullscreen

  1x

  - 2x
  - 1.5x
  - 1x
  - 0.75x
  - 0.5x

  Click and hold to drag

  ΓÇï

  ΓÇï

For remote interaction to work, it must solve the confirmation problem of "what am I operating right now?". Highlighting/hover is not merely decorative; it is the lowest-cost prompt layer for remote interaction. It makes users more confident to act, reduces hesitation and accidental touches, and significantly elevates the credibility of the overall interaction.ΓÇï

ΓÇï

Move: Drag ΓåÆ Transform Position UpdateΓÇï

- The Drag callback provides the displacement increment (commonly involving "unit conversion" and "coordinate system mapping").ΓÇï

- Common Tools/Types: Offset3D, LocalPhysicalLengthConverter, LengthUnit.Meters.ΓÇï

- Common Components: TransformComponent.setPosition(...).ΓÇï

- ΓÇï

  Replay

  Play

  00:00 / 00:13 Live

  00:00

  Fullscreen

  Cssfullscreen

  1x

  - 2x
  - 1.5x
  - 1x
  - 0.75x
  - 0.5x

  Click and hold to drag

  ΓÇï

  ΓÇï

The most common experience issue with moving interactions is "sensitivity": too fast feels floaty, too slow feels tiring. It is recommended to design your movement mapping logic as adjustable parameters (e.g., speed coefficients, axis constraints, snapping strategies), so that different scenarios (showcase vs. editing) can have a different feel.ΓÇï

ΓÇï

Scale: Scale ΓåÆ Transform Scale UpdateΓÇï

- The detectSpatialScaleGesture() callback provides the scale increment (vector or ratio).ΓÇï

- Common Components: TransformComponent.setScaleVector(...).ΓÇï

- ΓÇï

  Replay

  Play

  00:00 / 00:11 Live

  00:00

  Fullscreen

  Cssfullscreen

  1x

  - 2x
  - 1.5x
  - 1x
  - 0.75x
  - 0.5x

  Click and hold to drag

  ΓÇï

  ΓÇï

Scaling affects not only visual size but also the "perceived sensitivity" of subsequent interactions (the same hand displacement feels different on large versus small objects). Therefore, when building fine-tuning editing experiences, scaling and control sensitivity usually need to be considered in tandem rather than implemented independently.ΓÇï

ΓÇï

Rotate: Two Routes (Choose based on experience)ΓÇï

A. Single-hand Drag Rotation (Reusing Drag)ΓÇï

- Applicability: Scenarios requiring single-hand operation, or where rotation coexists with other actions.ΓÇï

- Common Types: Rotation3D, RotationAxis3D, NormalizedPoint3D.ΓÇï

- Common Operations: Map displacement to a rotation increment, then convert it to a quaternion and update TransformComponent.rotation.ΓÇï

- ΓÇï

  Replay

  Play

  00:00 / 00:14 Live

  00:00

  Fullscreen

  Cssfullscreen

  1x

  - 2x
  - 1.5x
  - 1x
  - 0.75x
  - 0.5x

  Click and hold to drag

  ΓÇï

  ΓÇï

The advantage of single-hand rotation is "motion saving": the user doesn't need to use both hands, making it suitable for mobile-style quick browsing and lightweight control. It is also more suitable to combine with intent distribution (e.g., pinch-to-move vs. poke-to-rotate).ΓÇï

ΓÇï

B. Two-hand Rotation (Dedicated RotateGesture)ΓÇï

- detectSpatialRotateGesture() directly provides the two-hand rotation increment.ΓÇï

- Applicability: Higher precision, providing an experience more "like twisting an object with both hands in reality".ΓÇï

- ΓÇï

  Replay

  Play

  00:00 / 00:15 Live

  00:00

  Fullscreen

  Cssfullscreen

  1x

  - 2x
  - 1.5x
  - 1x
  - 0.75x
  - 0.5x

  Click and hold to drag

  ΓÇï

  ΓÇï

Two-hand rotation is better suited for scenarios requiring precise posture adjustments (e.g., placing, aligning, content editing). Users' expectations of it are also more akin to real-world operations: stable, controllable, and with fewer accidental touches.ΓÇï

ΓÇï

Poke Rotation: Delayed Rotation / Momentum Rotation (More like a real globe)ΓÇï

For Poke (poking/flicking), if you continue to make it "rotate instantly following the hand," users will often feel it is "laggy/hard to turn." A more natural approach is:ΓÇï

- Accumulate the poke trajectory during the interaction.ΓÇï

- Inject angular velocity at the end of the interaction, allowing the object to continue spinning and decelerate with damping (giving a sense of momentum).ΓÇï

Common Components/Parameters:ΓÇï

- RigidBodyComponent: Hands the object over to the physics engine (commonly: dynamic mode, locked translation, rotation only).ΓÇï

- angularDamping: Angular damping (simulates friction to control the deceleration feel).ΓÇï

- PhysicsVelocityComponent.angularVelocity: Injects angular velocity (to achieve momentum rotation).ΓÇï

Implementation Notes:ΓÇï

- Practice Detail: Clear the old velocity component when starting an interaction to prevent subsequent pokes from failing to take effect.ΓÇï

- Additional Note: Scale affects "feel sensitivity". It is recommended to link sensitivity to the object's current scale rather than using a fixed constant.ΓÇï

The value of momentum rotation is that it not only "looks cooler" but, more importantly, it makes large-angle rotations less effortful and more intuitive for the user. Additionally, for showcase-type content (models/products/globes/planets), it can significantly elevate the "realism" and premium feel of the product.ΓÇï

- ΓÇï

  Replay

  Play

  00:00 / 00:14 Live

  00:00

  Fullscreen

  Cssfullscreen

  1x

  - 2x
  - 1.5x
  - 1x
  - 0.75x
  - 0.5x

  Click and hold to drag

  ΓÇï

  ΓÇï

ΓÇï

Conclusion: Tailored Interactions for Every ApplicationΓÇï

The core philosophy behind PICO OS 6 is that spatial interaction should never be one-size-fits-all. By providing a diverse and unified toolkit, we ensure that every type of application has the ideal interaction support it deserves:ΓÇï

- Remote Interaction (GazePinch / Ray): Best suited for long-duration browsing and media consumption. It reduces physical fatigue and provides clear focus via the HoverEffectComponent.ΓÇï

- Single-Hand Gestures (DirectPinch / Swipe): Ideal for lightweight control and rapid content browsing. It offers "motion-saving" efficiency for casual, everyday tasks.ΓÇï

- Two-Hand Precision (Rotate / Scale): Designed for professional creative tools and 3D content editing where precise posture adjustment is key. It provides high stability and control with significantly fewer accidental touches.ΓÇï

- Momentum Poke (Flicking / Poking): Perfect for product showcases, interactive globes, and immersive models. It delivers a sense of real-world physics and premium product texture.ΓÇï

PICO OS 6 is more than just a set of APIs; it is a commitment to a consistent, intuitive, and high-quality spatial ecosystem. By unifying eye tracking, hand gestures, and controllers into a single input paradigm, we are empowering developers to build applications where the interaction always feels exactly right, no matter the use case.ΓÇï

ΓÇï

Learn more: [Implement basic interactions for 3D objects](https://developer.picoxr.com/document/spatial-sdk/basic-interactions-among-3d-entities/)ΓÇï

Prev

PICO Partners with TRAE IDE to Explore a New AI-Native XR Development Workflow

Next

Build Next-Generation Spatial Apps Today

σà│Θù¡

[Highlights:](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#99242104)

[Interaction Conditions: Making 3D Objects "Touchable and Responsive"](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#ea10a2dd)

[1) The Object has Collision Volume (Collision)](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#8d5761ff)

[2) The Object is in an Interactable State (Interactable)](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#3c4fabed)

[Interaction Actions: The detectSpatial* Gesture System](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#ec68b177)

[Coexistence of Multiple Gestures: One gesture per pointerInput](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#d406e437)

[Accurately Specifying the Interaction Object: TargetEntity](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#303e588c)

[Interaction Types: InteractionKind](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#8601803f)

[Interaction Effects: Hover, Move, Scale, Rotate, and Momentum Poke](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#a49758b0)

[Highlight Prompts: HoverEffectComponent (Crucial Feedback for Remote Interaction)](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#1907f45a)

[Move: Drag ΓåÆ Transform Position Update](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#4121529a)

[Scale: Scale ΓåÆ Transform Scale Update](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#46dcc059)

[Rotate: Two Routes (Choose based on experience)](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#6a8202e7)

[Poke Rotation: Delayed Rotation / Momentum Rotation (More like a real globe)](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#72338558)

[Conclusion: Tailored Interactions for Every Application](https://developer.picoxr.com/blog/a-new-3d-interaction-paradigm-for-spatial-applications/#b27363dc)

Accept cookies from PICO Developer on this browser?

We use cookies and similar technologies to provide, improve, protect and analyse our websites. Essential cookies are necessary for our site to work as intended.
By clicking "Accept All", you agree to let us use optional cookies for additional purposes, such as analyzing the usage of our websites. If you click "Decline All", we will not use cookies for these additional purposes. Learn more about how we use cookies in our [Cookies Policy](https://developer.picoxr.com/zh/agreement/).

Decline AllAccept All

rangeDom


