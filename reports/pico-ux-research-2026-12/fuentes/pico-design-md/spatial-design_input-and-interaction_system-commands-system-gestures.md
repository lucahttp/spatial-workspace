<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_input-and-interaction_system-commands-system-gestures.md | Fecha de consulta: 2026-12-22 -->

In the eye, hand, and body sensing interaction mode, PICO introduces global gestures, which enable users to quickly invoke system functions in any usage scenario.
Look at your palm to bring up the home button icon, then pinch with your index finger and thumb to trigger the system function. After invoking the Home key, the triggering of system gestures depends on the duration of the pinch and activates two different states.

To be compatible with system gestures, you need to avoid conflicts between custom in-app interaction gestures and system gestures to prevent affecting the in-app experience or interfering with users quickly accessing system functions. Meanwhile, when system gestures are activated, the content within the application should pause or remain static to ensure that the user experience remains seamless when users return to the application after using system gestures.
