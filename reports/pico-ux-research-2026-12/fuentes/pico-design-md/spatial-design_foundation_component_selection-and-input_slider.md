<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_selection-&-input_slider.md | Fecha de consulta: 2026-12-22 -->

A Slider is a horizontal control track featuring a movable component called the "thumb," which users can drag to select a value or range.

* Intuitiveness: Visual tracks and draggable slider heads enable users to quickly understand the adjustable range and the currently selected value.
* Precision can be controlled: You can balance operational efficiency and selection accuracy by adjusting scale and step size settings, such as increasing a fixed value with each drag.

See "[Slider](/document/spatial-ui/slider/)" to learn how to implement a slider in spatial applications.

## Anatomy

1. **Track:**
   The container for the slider, used to define the range within which the user can drag. The range can be divided into a selected region and an unselected region. For example, the area from the starting point to the current position is the selected region, while the remaining area is the unselected region. These regions are distinguished by color, so that the currently selected range can be intuitively presented.
2. **Knob Box:**
   A draggable interactive element that allows users to change the value by clicking or dragging this element. It is designed with a circular shape to make it easier for users to operate. This element supports displaying the current value in a tooltip style when the slider thumb is hovered over or dragged, enhancing the interactive experience.
3. **Icon:**
   Supports displaying auxiliary elements, such as icons, at the starting point to help users easily and quickly understand the purpose of the slider.
4. **Dot:**
   Auxiliary markers on the track can only switch between preset discrete value points and cannot select arbitrary intermediate values.

It supports two types of sliders: Stepped Slider and Continuous Slider. The main difference lies in the continuity of value adjustment and the method of precision control:

| **Dimension** | Stepped Slider | Continuous slider |
| --- | --- | --- |
| **Numerical properties** | Discrete values (fixed step size) | Continuous values (any value in between) |
| **Scale design** | Clarify the correspondence between scale marks and selectable values | No scale or only reference marks |
| **Operation accuracy** | High (strictly matches preset value) | Flexible (supports fine adjustment) |
| **Typical scenarios** | Controller vibration adjustments | Volume and brightness |
### Dimensions
There are three sizes: Small, Regular, and Max. For Regular and Max, an icon can be configured on the left side.

## Interactive behavior
### Interaction methods
**Stepless adjustment:**

* The user clicks the Knob Box and drags it along the Track to change the value. Releasing the button confirms the selection.
* You can click any position on the track directly; Knob Box will jump to the corresponding position and update its value, improving operational efficiency.
* During movement, if the progress for the **Regular** size is less than 40 dp, there is no Dot in the Hover and Pressed states. This is consistent with the Normal state.
* During movement, if the progress for the **Max** size is less than 80 dp, there is no Dot in the Hover or Pressed states. This is consistent with the Normal state.

**Pole adjustment available**

* Drag snapping: When dragging the slider button (Knob Box), it does not move smoothly with the interaction. Instead, it snaps to the preset tick marks. If the distance between two knobs is less than 50%, snapping will occur to the other knob; as shown in the diagram below, snapping occurs at the third point.

* Click to jump: When you click a tick mark or blank area on the track, the slider thumb will jump directly to the nearest valid value point, rather than to any arbitrary position (to prevent selecting invalid values).

### Operation hotspot
There are two types of heating zones: those with stepped adjustment and those with stepless adjustment.

### Visual feedback

