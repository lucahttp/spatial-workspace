<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-design_foundation_component_action-&-menu_chip.md | Fecha de consulta: 2026-12-22 -->

Multiple Chips appear in groups and are commonly used to trigger actions, filter content, or make selections. It helps users complete their current tasks more quickly and easily. Refer to [Chip](/document/spatial-ui/chip/) to learn how to implement a Chip in a spatial application.
## Type
Chip has three types: Button Chip, Removable Chip, and Toggle Chip.

### Button Chip
Button Chip is similar to Button; both provide visual cues that prompt users to take action or make a selection. However, the Chip is used to enhance the user experience or encourage action, while the Button is used to move the interaction forward or take important actions. During use, avoid using Chip for important operations.

### Removable Chip
Removable Chip is commonly found in "Search History," as shown in the figure above. Users can choose to show or hide Removable Chip. Click the "X" at the end of Removable Chip to delete it.
### Toggle Chip
Compared to Button Chip, Toggle Chip also has a selected state. It is commonly used for filtering information lists and supports selecting multiple items at the same time.

## Anatomy

* Leading element: Content can be an icon or an image
* Text
* Trailing icon

The following table lists the anatomy of three types of chips:
| **Chip type** | **Leading element** | **Text** | **Trailing icon** |
| --- | --- | --- | --- |
| Button Chip | Optional | Must have | Optional |
| Removable Chip | Optional | Must have | Set to "X" and cannot be modified |
| Toggle Chip | Optional | Must have | Optional |

