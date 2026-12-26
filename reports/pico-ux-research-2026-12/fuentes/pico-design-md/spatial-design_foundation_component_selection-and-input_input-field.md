<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_selection-&-input_input-field.md | Fecha de consulta: 2026-12-22 -->

Users can input information in a specific area.
The Input Field is not a standalone component provided by the PICO Spatial SDK. It is implemented by configuring `TextField`: set `singleLine = true` for single-line input and keep `readOnly = false` to allow users to enter and edit text. See "[TextField](/document/spatial-ui/text-field/)".

## Anatomy

1. **Input area**
   * Visible text input box where users can enter text, numbers, symbols, and other content.
   * Width is typically designed based on the expected input length. For example, the phone number input field has a fixed width for 11 digits, while the username input field adapts to the content.
2. **Auxiliary elements**
   * Icons: such as the "show/hide" icon in password fields, the clear button, and the input type indicator.
   * Prompt text: Instructional notes or error messages displayed below the input field, such as "Password must include uppercase and lowercase letters and numbers" or "Password input error."

3. Placeholder
   * Placeholder text is displayed in the input box when it is empty (common phrases such as "On my way"); the text automatically disappears when input begins.
      Cannot replace labels (serves only as supplementary explanation).

   * The label for a text input box is typically positioned above or to the left of the input box to describe its purpose.

## Interactive behavior
| **Interaction** | **Note** | **placeholder** | **value** |
| --- | --- | --- | --- |
| Idle | When idle, the border uses the default style, a placeholder may be displayed, and no additional interactive feedback is provided. |  |  |
| Hover | When a hand pose and other methods pass over the text area, the text area enters the hover state and the background color changes. |  |  |
| Focused | When the user clicks the input field, it becomes active, the background color changes, the blinking cursor displays "Input is possible", and the soft keyboard automatically appears. |; The opacity of the note text is 30%. |; The cursor is after Value. |
| Typing | The user is entering content, and input actions are responded to in real time. |; When there is a value, a **Clear** button appears on the right. |; When a value is present, a **Clear** button appears on the right. |
| Error | If the input does not meet the required rules (for example, if the phone number does not have enough digits), the border turns red and a red error message appears below (for example, "Please enter a valid 11-digit phone number"). |  |  |
| Disable ;   | User interaction is not allowed. The input and its label are greyed out (with reduced saturation), clicking has no effect, and the input cannot be focused. |  |  |

