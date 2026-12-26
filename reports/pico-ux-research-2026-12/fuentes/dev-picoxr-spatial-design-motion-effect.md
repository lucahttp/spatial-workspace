# Fuente: https://developer.picoxr.com/document/spatial-design/motion-effect/
# Fecha de consulta: 2026-12-22

GeneralPICO Design Guide

PICO design guidelines

Security protection

Foundation

Unit

Typesetting

Icon

Function icons

App icon and layered design

Window

Animation effects

Sound

Component

Action & Menu

Button

Icon Button

Link

Menu

Augment

Chip

Tool Bar

Selection & Input

Input Field

Select Field

Text Area

Number Field

Checkbox

Switch

Slider

Text Selector

Date Picker

Time Picker

Option

Navigation & Search

Search Field

Title Bar

Side Navigation

Tab Bar

Segmented Controls

Surface Content

Divider

Badge

List

Tooltip

Coach Mark

Status

Linear Progress

Circular Progress

Presentation

Sheet

Snack

Scroll Indicator

Page Control

Dialog Alert

Resources

Typeface

Input and interaction

Overview

Switch interaction modes

Motion-based interaction

External devices

System commands - system gestures

General events

Art & design

Model

Animation

Spatial Editor and USD

Art specifications

Performance recommendations

Asset creation

FAQs

Animation effects

Motion principlesΓÇï

Serve the experienceΓÇï

The purpose of animations is to clearly communicate changes in interface state or scene transitions, and to help users understand their own actions. Remove any animation that does not have a clear purpose to prevent flashy effects from overshadowing the main content and wasting system resources.ΓÇï

Follow physical lawsΓÇï

Motion effects should follow physical laws as closely as possible and simulate real-world movement, such as acceleration, deceleration, and rebound effects. This approach not only reduces cognitive barriers but also makes animations appear smooth and believable.ΓÇï

Appropriate duration and paceΓÇï

Motion design should dynamically adjust the duration and easing curve based on the functional hierarchy and spatial scale of UI elements, ensuring that users can perceive interface changes without compromising the smoothness of operation.ΓÇï

- Small UI elements primarily for feedback or reminders should use short animation durations (< 300 ms) with fast-paced easing curves to ensure immediate and precise operational feedback.ΓÇï

- For large-sized elements that tend to be part of the framework or are used in specific scenarios, it is recommended to use an animation duration between 300 ms and 800 ms with a gentle easing curve to help users fully perceive spatial transitions.ΓÇï

The use of the Z axisΓÇï

A major difference between spatial operating systems and traditional operating systems is the introduction of Z-axis changes. Therefore, we can design Z-axis animations for UI elements. However, to avoid excessive or overly frequent changes in depth of fieldΓÇöwhich can cause users' eyes to refocus frequently and lead to eye fatigueΓÇöit is best to use only subtle and minimal animations along the Z-axis.ΓÇï

Field of view edge effectsΓÇï

The peripheral region of the human retina is extremely sensitive to changes in light and motion (due to rod cells). Therefore, applying subtle variations in animation at the edge of the visual field is sufficient to attract user attention, while large-scale animations should be avoided to prevent discomfort.ΓÇï

Implement anti-dizziness measuresΓÇï

In spatial operating systems, users are more sensitive to motion. When large elements that are more environmental or scene-oriented move, users may experience the illusion that they themselves are moving, which can lead to physical discomfort. This can generally be alleviated by reducing the amplitude of animations, making objects semi-transparent, among other methods.ΓÇï

In a spatial environment, the user perspective corresponds to the first-person camera view. Do not move the camera unnecessarily, as this may cause physical discomfort for users. If camera movement animation is required, be sure to implement measures to prevent motion sickness.ΓÇï

Avoid letting users rotate the virtual world. Rotation in the virtual world may disrupt the user's perception of stability, even if the rotation is controlled by the user and the movement is subtle. Alternative solution: Implement instantaneous direction change during rapid fade-out.ΓÇï

Animation typesΓÇï

Spatial animation effectsΓÇï

UI elements perform property transformation animations within a three-dimensional spatial coordinate system, covering spatial transformations such as translation, rotation, and scaling along the X, Y, and Z axes, as well as changes in properties such as opacity and color. Three-dimensional path trajectory animations are also supported. Spatial effects are primarily used to build the spatial hierarchical structure of the system and create depth perception.ΓÇï

Window animation effectsΓÇï

UI elements perform property animations within a two-dimensional container, including translation along the X and Y axes, rotation, scaling, color changes, and other property transformations. The animation logic and effects are the same as those on traditional flat devices (mobile phones, tablets, and PCs).ΓÇï

Special effectsΓÇï

Visual effects generated by physics enginesΓÇösuch as particle, fluid, cloth, and rigid body simulationsΓÇöor by shader technologies, including material changes, lighting, and post-processing, are used to enhance realism and immersion. These effects typically do not directly carry interaction logic.ΓÇï

Animation curveΓÇï

Elastic animation mechanismΓÇï

Animation effects implemented using a spring physics model simulate the stretching and rebound motion of a spring, allowing for the realistic representation of physical phenomena such as gravity, inertia, friction, and more. These effects are well suited for animations that respond directly to user actions, for example, dragging windows or manipulating 3D models, enabling users to experience authentic and natural 'physical' interactions.ΓÇï

Bezier curve animationΓÇï

You can control the speed and rhythm of element movement by customizing the easing curve cubic-bezier(x1,y1,x2,y2). This approach is commonly used for changes in the position, opacity, scale, rotation, and other properties of interface elements, allowing precise control over animation timing and rhythm.ΓÇï

Prev

Window

Next

Sound

σà│Θù¡

[Motion principles](https://developer.picoxr.com/document/spatial-design/motion-effect/#e614da6a)

[Serve the experience](https://developer.picoxr.com/document/spatial-design/motion-effect/#c7c4e230)

[Follow physical laws](https://developer.picoxr.com/document/spatial-design/motion-effect/#b3dabdec)

[Appropriate duration and pace](https://developer.picoxr.com/document/spatial-design/motion-effect/#c72f8d0b)

[The use of the Z axis](https://developer.picoxr.com/document/spatial-design/motion-effect/#4cdd970f)

[Field of view edge effects](https://developer.picoxr.com/document/spatial-design/motion-effect/#28c49120)

[Implement anti-dizziness measures](https://developer.picoxr.com/document/spatial-design/motion-effect/#6aa3ba11)

[Animation types](https://developer.picoxr.com/document/spatial-design/motion-effect/#4bd35d6d)

[Spatial animation effects](https://developer.picoxr.com/document/spatial-design/motion-effect/#df413e32)

[Window animation effects](https://developer.picoxr.com/document/spatial-design/motion-effect/#8d90174e)

[Special effects](https://developer.picoxr.com/document/spatial-design/motion-effect/#b1d5f796)

[Animation curve](https://developer.picoxr.com/document/spatial-design/motion-effect/#7ffee941)

[Elastic animation mechanism](https://developer.picoxr.com/document/spatial-design/motion-effect/#4e384dc7)

[Bezier curve animation](https://developer.picoxr.com/document/spatial-design/motion-effect/#ebb96e0b)

Accept cookies from PICO Developer on this browser?

We use cookies and similar technologies to provide, improve, protect and analyse our websites. Essential cookies are necessary for our site to work as intended.
By clicking "Accept All", you agree to let us use optional cookies for additional purposes, such as analyzing the usage of our websites. If you click "Decline All", we will not use cookies for these additional purposes. Learn more about how we use cookies in our [Cookies Policy](https://developer.picoxr.com/zh/agreement/).

Decline AllAccept All

rangeDom


