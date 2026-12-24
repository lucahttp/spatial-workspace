<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_surface-content_tooltip.md | Fecha de consulta: 2026-12-22 -->

A Tooltip is an informational text label that helps users understand the function of UI elements. The Tooltip itself is not interactive. Typically used as an explanatory note for the parent element, such as a description of the Icon Button's functionality. The Tooltip is implemented using `Modifier.tooltip` provided by Spatial UI. For details, see "[Tooltip](/document/spatial-sdk/tool-tip/)".

It is not recommended to display a Tooltip for buttons that already contain text, as the button text describes the function and repeating this information is unnecessary.

## Anatomy

1. Container: The container size adapts to its content, with a maximum width of 240 dp.
2. Text: The copy should be as clear and concise as possible.
3. Subtext (optional): Supplementary explanatory copy.

## Interactive behavior
### Appearances and disappearances
Tooltip appears after hovering over the parent element for 1.5 seconds. Tooltip disappears immediately after leaving the interactive hotspot of the parent element. After a new Tooltip is triggered, the existing Tooltip disappears immediately. Only one Tooltip can be displayed at a time.

