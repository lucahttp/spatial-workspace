# Fuente: https://developer.picoxr.com/document/spatial-design/window/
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

Window

Planar windowsΓÇï

A Planar window is a container used to present interfaces and tasks that users are familiar with. If the main content in your application needs to be presented on a single plane, you should consider using a Planar window. 3D content can also be displayed in a Planar window.ΓÇï

ΓÇï

ΓÇïΓÇï![](https://p9-arcosite.byteimg.com/tos-cn-i-goo7wpa0wc/6932033fe57041f9ab803ef9ecc0f5b1~tplv-goo7wpa0wc-quality:q75.image)ΓÇï

ΓÇï

DimensionsΓÇï

The default size of a Planar window is 1280 * 720 * 640 dp. Developers can define the initial width and height of the window. The depth of a Planar window is fixed at 640 dp and cannot be changed.ΓÇï

- The initial size should match the content to avoid excessive blank areas or a window that is too large and obstructs the user's view.ΓÇï

- The window size should be no less than 320 * 180 * 640 dp, as a smaller window will significantly reduce the efficiency of information display. It should also be no greater than 2700 * 1800 * 640 dp, since a larger window requires more physical effort for users to view the entire content and may obstruct their line of sight, resulting in potential safety hazards.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

RatioΓÇï

By default, the Planar window launches at a position 1.75 meters in front of the wearer. The wearer can adjust the distance between the window and themselves. During distance adjustment, the window dynamically resizes by default. Dynamic scaling ensures that graphical and textual information in Planar windows remains clear and easy to read, no matter how far they are from the user, and that interactive objects can be operated effortlessly at any distance.ΓÇï

- When the window moves away from the wearer, PICO OS 6 automatically increases its scaling ratio.ΓÇï

- When the window approaches the wearer, PICO OS 6 automatically reduces its scaling ratio.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

With fixed zoom, when the window moves away from the viewer along the Z axis, it appears smaller and smaller; conversely, when the window moves toward the viewer along the Z axis, it appears larger and larger. This is similar to the effect in real life where objects appear larger when they are closer and smaller when they are farther away. If the content in your window needs to simulate the size of real-world objects, you can choose fixed scaling.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Add 3D content to the Planar windowΓÇï

When 3D content is placed in a Planar window, it extends forward along the Z axis to highlight its three-dimensional features.ΓÇï

- When placing content, consider orienting the most valuable information in the 3D content toward the user.ΓÇï

- It is recommended that the placement depth of 3D content be the same as or close to that of the Planar window. If the content is placed too far away, adjustment of eye focus when reading context may cause fatigue. Additionally, if content extends too far beyond the window surface, the system will truncate it. All content within the window needs to be displayed within a depth range of 640 dp.ΓÇï

- If you want to add multiple 3D content items to a Planar window, it is recommended that they be placed at the same depth.ΓÇï

- When resizing the window, it is recommended that 3D content scale proportionally with the window. If your 3D content needs to simulate the actual size in the physical world, we recommend using the Volumetric window.ΓÇï

- When laying out, leave enough space around 3D content to avoid blocking other surrounding elements.ΓÇï

- If the 3D content to be displayed does not have a contextual relationship with other 2D content, or if you need to present 3D content with greater depth, or if you want users to have more interaction with the 3D content, consider using the Volumetric window.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Volumetric WindowΓÇï

When the main content of a window is 3D content, you can set the window to be a Volumetric window. Volumetric windows and Planar windows can both accommodate 2D and 3D content, and have many similarities. However, the depth of Planar windows is limited, which prevents them from fully displaying larger 3D content and does not allow users to view and interact with 3D content from all angles. Therefore, when 3D content is the main content or the only content, Volumetric windows are a better choice.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

DimensionsΓÇï

The default size of a Volumetric window is 960 ├ù 960 ├ù 960 dp, and developers can define the initial size of the window.ΓÇï

- The initial size should match the content to avoid excessive blank areas or a window that is too large and obstructs the user's view.ΓÇï

- The window size should be no less than 320 ├ù 320 ├ù 320 dp, as a smaller window will significantly reduce the efficiency of information display. It should also be no greater than 2700 ├ù 2700 ├ù 2700 dp, since a larger window requires more physical effort for users to view the entire content and may obstruct their line of sight, resulting in potential safety hazards.ΓÇï

Depending on business requirements, the Volumetric window can be set to a fixed size or can automatically adjust according to its content. Provided the window is large enough to accommodate its content, its size should be set to a level that is visually comfortable and easy to operate. When the window is resized, the content scales proportionally with the window.ΓÇï

ContentΓÇï

A Volumetric window can accommodate both 2D and 3D content, and is primarily used for 3D. Developers can create content at any position within the window. The main body of the content should, by default, face the user, and any portion that extends beyond the window's dimensions will be clipped.ΓÇï

- The Volumetric window allows users to view the scene from multiple angles. However, when the window is opened, its front will face the user. Make sure the most important content is oriented toward the user by default.ΓÇï

- Content should fill the window as much as possible while leaving a safety margin from the window edges to prevent it from being cut off.ΓÇï

- When interactive 3D content is present, avoid placing other interactive content behind it.ΓÇï

- When 2D and 3D content coexist, it is necessary to fully consider the display effects and operability from different angles.ΓÇï

Base panelΓÇï

By default, a semi-transparent base panel is displayed below the Volumetric window, helping users clearly perceive spatial boundaries. When there is a large area in the window that is not filled with content, the base panel helps users easily locate the window edge so they can use the drag controls. When the window content does not require the system base panel, or when there is no need to scale the window, the base panel can also be hidden.ΓÇï

AugmentΓÇï

Volumetric windows support flexibly adding Augments at any position. It is recommended to place Augment in positions that do not interfere with the main content. Augment automatically rotates to the side facing the user, allowing users to interact with the content while viewing it from multiple angles. Please use the Tabbar and Toolbar provided by system components whenever possible. If you need to customize Augment, refer to the Augment design guide to ensure the overall user experience of the window.ΓÇï

ControlΓÇï

Depending on the size and intended use of the Volumetric window, developers can configure the window to always remain vertical relative to the ground or allow the window to tilt automatically. Positioning the window perpendicular to the ground allows the content to better integrate into the spatial environment and maintain a sense of stability. For example, a virtual desktop clock or a virtual billiard table must remain level at all times to comply with the laws of physics in the real world. Whereas automatic window tilting is suitable for windows that require extensive interaction, making it convenient for users to operate smoothly at any height.ΓÇï

AugmentΓÇï

Consider using Augment to present controls and information related to windows, and to highlight important actions. Please give priority to using the Tabbar and Toolbar from the system components. If you need to customize Augment, refer to the [Augment Design Guide](https://developer.picoxr.com/document/spatial-design/augment) to ensure the overall user experience of the window.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Multiple windowsΓÇï

PICO OS 6 supports multi-window capability for applications. By default, any new window within an application appears in front of the user to ensure that its content is easily noticed and easy to consume.ΓÇï

If you want users to be able to interact with both the current window and any new windows opened from it at the same time, you can define rules to specify that new windows appear around the designated window.ΓÇï

- An appropriate distance should be maintained between the new window and the designated window, with a default of 56 dp. Avoid a distance that is too great, which can lead to a loss of context, or too small, which can cause vergence-accommodation conflict.ΓÇï

- A new window can appear around the current window. When defining its position, consider the relationship between the contents of both windows to ensure alignment with users' natural visual habits of scanning from left to right and from top to bottom.ΓÇï

ΓÇï

ΓÇïΓÇïΓÇï

ΓÇï

Corner radiusΓÇï

The corner radius of the window is fixed at 32 dp.ΓÇï

Prev

App icon and layered design

Next

Animation effects

σà│Θù¡

[Planar windows](https://developer.picoxr.com/document/spatial-design/window/#b0d93f9b)

[Dimensions](https://developer.picoxr.com/document/spatial-design/window/#b24ae759)

[Ratio](https://developer.picoxr.com/document/spatial-design/window/#06faf21b)

[Add 3D content to the Planar window](https://developer.picoxr.com/document/spatial-design/window/#867baf74)

[Volumetric Window](https://developer.picoxr.com/document/spatial-design/window/#a4cbe620)

[Dimensions](https://developer.picoxr.com/document/spatial-design/window/#99d20a28)

[Content](https://developer.picoxr.com/document/spatial-design/window/#2169ce58)

[Base panel](https://developer.picoxr.com/document/spatial-design/window/#cbe273ee)

[Augment](https://developer.picoxr.com/document/spatial-design/window/#1ea445c6)

[Control](https://developer.picoxr.com/document/spatial-design/window/#3085ed77)

[Augment](https://developer.picoxr.com/document/spatial-design/window/#db5bcf57)

[Multiple windows](https://developer.picoxr.com/document/spatial-design/window/#8c6ed79c)

[Corner radius](https://developer.picoxr.com/document/spatial-design/window/#052ac290)

Accept cookies from PICO Developer on this browser?

We use cookies and similar technologies to provide, improve, protect and analyse our websites. Essential cookies are necessary for our site to work as intended.
By clicking "Accept All", you agree to let us use optional cookies for additional purposes, such as analyzing the usage of our websites. If you click "Decline All", we will not use cookies for these additional purposes. Learn more about how we use cookies in our [Cookies Policy](https://developer.picoxr.com/zh/agreement/).

Decline AllAccept All

rangeDom


