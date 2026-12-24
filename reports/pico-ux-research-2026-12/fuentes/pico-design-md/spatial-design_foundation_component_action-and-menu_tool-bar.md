<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_action-&-menu_tool-bar.md | Fecha de consulta: 2026-12-22 -->

Tool Bar provides commonly used operations and controls for its main window. Ensure that the Tool Bar is easy to interact with and highly recognizable. Avoid providing too many options and actions, and consider grouping options for display. See [Toolbar](/document/spatial-ui/tool-bar/) to learn how to implement Tool Bar in a spatial application.

## Location
The location of the Tool Bar in Plain and Volume is shown in the following table:
| **Application types** | **Location** | **Z axis elevation** | **Viewpoint following** |
| --- | --- | --- | --- |
| Plain | Align with the center of the bottom edge of the main window ;   | Elevated 16dp above the plane window ;   | ❌ |
| Volume | Align with the center of the bottom edge of Volume Front. ;   | Elevated by 16dp relative to Volume Front (front) ;   | ✅ |
## Composition

1. Container: The size automatically adjusts to the content. After reaching the maximum height, which is set to the window width minus 64 dp, the content will be clipped.
2. Operation item: No content restrictions. It is recommended to use icons or text, and to keep item types consistent within the same toolbar whenever possible.
3. Note: If the content of Item is an Icon, use a Tooltip to provide additional information about the operation.
4. Grouping: No limit on the number of groups. The grouping style is a divider line.

## Interactive behavior
### Configure menu
Menu can provide additional operations related to the Tool Bar, while retaining its original positioning characteristics.

### Configuration sheet
Tool Bar supports triggering the Sheet through an operation, and the Sheet retains its original positioning characteristics.

