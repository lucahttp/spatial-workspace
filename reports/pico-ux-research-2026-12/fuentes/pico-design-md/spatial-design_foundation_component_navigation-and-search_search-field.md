<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_navigation-&-search_search-field.md | Fecha de consulta: 2026-12-22 -->

The search box is used to find information.

* Typically includes auto-complete and search suggestion features.
* A search operation is usually triggered immediately.
* There may be unique icons, such as a magnifying glass and a microphone (for voice input).

Refer to "[Search Field](/document/spatial-ui/search-field/)" to learn how to implement the Search Field in a spatial application.

## Search box
The search box is primarily used to help users quickly locate desired content within large volumes of information, and can significantly improve users' efficiency in obtaining information. Typically displays the "Search" button, "Voice" button, "Clear" button, and optional placeholder text.

* When real-time search cannot be performed due to business constraints, trigger the search using the "Button" on the right.
* Recommended content will be displayed when the input box receives focus.

### Copy length

* When performing input operations, if the input text is found to be too long, the method of omitting the earlier part of the content will be adopted to ensure input efficiency and facilitate processing. In this way, you can focus more on the key information at hand and avoid unnecessary redundancy and confusion during operation caused by excessively long preceding content.
* When performing a search, if the input text is excessively long, the system will automatically omit the subsequent part of the text to ensure efficient searching and a streamlined interface.

