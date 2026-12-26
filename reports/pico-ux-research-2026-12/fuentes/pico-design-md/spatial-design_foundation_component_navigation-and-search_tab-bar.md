<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_navigation-&-search_tab-bar.md | Fecha de consulta: 2026-12-22 -->

The Tab Bar provides navigation rather than actions. It allows users to quickly switch between different views while retaining the current browsing state of each view. Ensure that the Tab Bar remains visible at all times when users navigate to different views within the application. See "[TabBar](/document/spatial-ui/tabbar/)" to learn how to implement the Tab Bar in spatial applications.
<h2 id="0dc52181"></h2>

The Tab Bar supports 3 to 7 navigation items. If the application contains a more complex information structure, consider using[ Side Navigation](side-navigation). Do not disable or hide any navigation item, even when its content is unavailable; if the availability status is unstable, it will disrupt user expectations.
Ensure that option labels are concise. Labels that are too long hinder readability and comprehension. It is recommended to use simple phrases to describe functions. The maximum length for navigation item labels is 48 characters.
Badge configuration is supported to indicate that an item has new or updated information worthy of user attention.

#### Position
Displayed at the top of the Window. When hovering to expand more content, it moves forward along the Z axis by 16dp.

The Tab Bar is located at the top of the Volume Front (front side) and supports viewpoint following.

## Anatomy
#### Item content: label only

1. Tab Item: Only text is displayed.
2. Container: When expanded, the size adapts to the content.
3. Badge: Indicates new or updated content.

#### Item content defaults to Icon

1. Default state: Item displays only the Icon. It is recommended to use a filled Icon for the selected state.
2. Hover state: Expands to display the labels of all Items.

## Behavior
When the user hovers over an Item whose content is "Icon + label", the Tab Bar automatically expands to display the label. After expansion, it may temporarily cover part of the Window content. If there is a secondary Tab, its content is displayed after clicking to select.

