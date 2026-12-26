# Fuente: https://developer.picoxr.com/document/spatial-design/security-protection/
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

Security protection

Real-world environment passthrough, virtual scenes, and environmental depth sensing help developers seamlessly integrate virtual elements with users' physical environments, enabling the creation of a greater variety of immersive application experiences. To ensure user safety during the experience, the system provides three safety modes: Spatial safety mode, MR safety mode, and VR safety mode. Each mode employs different strategies for managing the user's activity range and safety protection. These different security strategies not only meet users' expectations for fully immersive pure virtual reality application experiences, but also help protect users in combined physical and virtual application experiences, and meet the security requirements of various application forms.ΓÇï

Developers should evaluate the design and content of their applications and select an appropriate security mode based on the characteristics of their applications to ensure that users have a comfortable and secure experience when using the application.ΓÇï

Spatial safe modeΓÇï

ΓÇï

| | | | |
| --- | --- | --- | --- |
| ScenarioΓÇï | Movement speed detectionΓÇï | Obstacle detectionΓÇï | Safety zone detectionΓÇï |
| In Sharespace, with/without virtual environment.ΓÇï | Γ£àΓÇï | Γ£àΓÇï | Γ£à For virtual environments onlyΓÇï |
| In Fullspace, no virtual environment ΓÇö Mix mode.ΓÇï | Γ£àΓÇï | Γ£àΓÇï | -ΓÇï |
| In Fullspace, with virtual environment ΓÇö Progressive mode.ΓÇï | Γ£àΓÇï | Γ£àΓÇï | Γ£à Only for virtual environmentsΓÇï |
| In Fullspace, with virtual environment ΓÇö Full mode.ΓÇï | Γ£àΓÇï | Γ£àΓÇï | Γ£à Exit process applies only to virtual environmentsΓÇï Once outside, the real environment is fully revealed to you.ΓÇï |

ΓÇï

In this safety mode, the system performs safety circle detection, speed detection, and obstacle detection. Safety prompts or real-world passthrough are provided based on the user's distance from the initial position, movement speed, and the positional relationship between obstacles and virtual objects when occlusion occurs within the field of view.ΓÇï

- When the application is in fullspace and features an immersive virtual environment, the real environment is gradually revealed based on the distance from the center. The real environment begins to appear at 0.5 meters from the center. At 1 meter, half of the sphere becomes transparent to reveal the real environment. At 1.5 meters, the real environment is fully revealed. Passthrough is limited to the virtual environment and does not affect application windows.ΓÇï

- If the user moves too quickly or the area in front where virtual objects occlude is close to an obstacle, the view ahead will reveal the real environment.ΓÇï

- This security mode is suitable for most immersive or non-immersive applications. However, it is not well suited for applications that require large-scale movement in fully immersive environments.ΓÇï

- Under unified rendering, both ShareSpace and FullSpace use Spatial security mode by default.ΓÇï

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

VR safe modeΓÇï

Users can define the boundary of the safety zone according to their surrounding environment or select a quick boundary provided by the system. Within the safety zone they have defined, users are free to move or engage in rapid or relatively vigorous activities. A safety boundary alert is triggered only when the user's head or body tracker reaches the edge of the safe area. If the user's head moves beyond the safe area, the real environment will become fully visible.ΓÇï

This safety mode is suitable for applications that require wide-range, intense movement in fully immersive environments.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Examples of application scenarios:ΓÇï

ΓÇï

| | | | |
| --- | --- | --- | --- |
| ScenarioΓÇï | Movement speed detectionΓÇï | Obstacle detectionΓÇï | Safety zone detectionΓÇï |
| In traditional OpenXR applicationsΓÇï VR safe mode (default selection)ΓÇï | Γ£àΓÇï | -ΓÇï | Γ£àΓÇï |

ΓÇï

Mixed Reality safe modeΓÇï

This mode provides safety assurance based on environmental obstacle detection and user movement speed detection data. Users can move within a large area, and the system does not display a safety boundary.ΓÇï

Mixed reality (MR) applications can fill the user's space with a range of virtual content, enable simultaneous interaction with both real and virtual objects, and encourage users to move freely within their physical environment. To enable users to use applications smoothly and without barriers in the MR environment, while ensuring safety. In MR safety mode, the user's physical activity range is not restricted. The system automatically detects objects or walls in the real environment, allowing the user to interact with both real and virtual objects or virtual environments simultaneously. Only when a virtual object or virtual environment obstructs the user's view and the user approaches an obstacle will the system make the obstructed area visible to remind the user.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

ΓÇï

| | | | |
| --- | --- | --- | --- |
| ScenarioΓÇï | Movement speed detectionΓÇï | Obstacle detectionΓÇï | Safety zone detectionΓÇï |
| In traditional OpenXR applicationsΓÇï MR safe mode (optional for developers)ΓÇï | Γ£àΓÇï | Γ£àΓÇï | -ΓÇï |

ΓÇï

In most cases where there is no requirement for intense physical movement in fully immersive mode, the MR safety mode without boundaries is generally sufficient. However, for applications that require users to move intensely within physical space for a fully immersive experience, it is recommended to use the VR safety mode with boundaries and to use the safety boundary prompt feature to remind users to stay within the safe area during dynamic movement. Be sure to determine the characteristics of your application's core experience and, after comprehensive consideration of security, select an appropriate security mode to ensure user comfort and safety during immersive experiences.ΓÇï

For OpenXR applications with a non-unified rendering architecture, VR safety is used by default, and developers can choose MR safety.ΓÇï

ΓÇï

Prev

PICO design guidelines

Next

Unit

σà│Θù¡

[Spatial safe mode](https://developer.picoxr.com/document/spatial-design/security-protection/#a022d92b)

[VR safe mode](https://developer.picoxr.com/document/spatial-design/security-protection/#861e3f12)

[Mixed Reality safe mode](https://developer.picoxr.com/document/spatial-design/security-protection/#3a5d82c8)

Accept cookies from PICO Developer on this browser?

We use cookies and similar technologies to provide, improve, protect and analyse our websites. Essential cookies are necessary for our site to work as intended.
By clicking "Accept All", you agree to let us use optional cookies for additional purposes, such as analyzing the usage of our websites. If you click "Decline All", we will not use cookies for these additional purposes. Learn more about how we use cookies in our [Cookies Policy](https://developer.picoxr.com/zh/agreement/).

Decline AllAccept All

rangeDom


