<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_presentation_dialog-alert.md | Fecha de consulta: 2026-12-22 -->

Dialog Alert is used to communicate critical information to users that requires immediate attention, and is commonly found in warning prompts for destructive actions. It is displayed as a modal window before the application content, interrupts the user's current task, and disables other actions until the user responds. Therefore, it should be used with caution.
See "[AlertDialog](/document/spatial-ui/alert-dialog/)" to learn how to implement Dialog Alert in a spatial application.

## Position
Dialog Alert is center-aligned with the main Window and moved forward by 64dp along the Z axis. When a Dialog Alert appears, its parent window dims to indicate that the parent window is not interactive, and guides the user to focus their attention on the Dialog Alert.

## Layout
Dialog Alert provides two layout styles, horizontal and vertical, as shown below:

* Horizontal layout: Recommended for most scenarios.
* Vertical layout: If button labels are too long, or if there are more than three buttons, making the lower action area too crowded, use a vertical layout.

## Anatomy

1. Container: The container height adapts to its content, with a maximum height equal to the main window's height minus 64dp. Dialog Alert content must not be of the input data type, such as a text input box.
2. Icon (optional): Place the icon before the title.
3. Title (optional): Copy should be as clear and concise as possible.
4. Subtext (optional): Used to provide additional explanation.
5. Actions: At least one action is required, because the user needs to interact with it to close the Dialog Alert.

## Behavior
### Caption Bar
The appearance of Dialog Alert does not affect interactions with Caption Bar. When the Caption Bar is dragged, the Dialog Alert maintains its positional relationship with the main Window.
### Resize
Resizing the Window does not enlarge or reduce the size of the content in the Dialog Alert; it may only affect the height of the Dialog Alert.
The height of Dialog Alert adapts to its content, with a maximum height equal to the window height minus 64dp. When the user reduces the size of the Window, the height of the Dialog Alert may decrease, which can result in incomplete content display. The following are two solutions:

* Allow users to scroll the page to view the full content. When scrolling, the title and bottom action area of the Dialog Alert remain fixed and do not move as you scroll.
* Set the minimum height of Window to be 64dp greater than the height of Dialog Alert. See the [Window size specifications](./spatial-design_foundation_window.md).

