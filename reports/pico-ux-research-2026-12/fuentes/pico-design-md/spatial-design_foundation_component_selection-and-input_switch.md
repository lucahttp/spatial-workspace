<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_selection-&-input_switch.md | Fecha de consulta: 2026-12-22 -->

A toggle switch is a switch that toggles between two modes, namely on and off. Depending on different events, the toggle switch can be preset to either the on or off state for users. A toggle switch is typically used to set controls. See "[Switch](/document/spatial-ui/switch/)" to learn how to implement a switch in a spatial application.

## Anatomy
Toggle buttons usually exist independently and do not have text.

1. **Switch track**
   The switch track is a rounded rectangular bar, which serves as the fundamental supporting structure for the switch. The overall state (on or off) is visually indicated by changes in color or style.
2. **Switch slider**
   A movable circular or rounded rectangular component located above the track. Enhancing state awareness through changes in position is the core trigger point for interaction.

## Interactive behavior

* **Interaction methods:**
   When users click the track or thumb of the switch, the state is toggled directly between "On" and "Off". A second confirmation is generally not required, although some special requirements may call for a second confirmation.
* **Interactive Hotspots:**
   The operation hot zone size is 40 × 36 dp.
* **Visual feedback**
   * Status color differences
      * When enabled: The track displays a highlight color (blue), and the slider moves to the active side (right side).
      * When off: the track is displayed in gray, and the slider moves to the inactive side (left)
      * When disabled: The entire element is grayed out (30% opacity), does not respond to clicking or sliding, and it is clear that it cannot be operated.
   * Slider position synchronization: The slider is always precisely positioned according to the state

