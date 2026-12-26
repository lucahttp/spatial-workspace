<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-sdk_interaction_assistive-3d-interactions.md | Fecha de consulta: 2026-12-22 -->

This guide describes how to implement assistive 3D interactions in a spatial app using `AccessibilityComponent`.
`AccessibilityComponent` is used to add Android accessibility semantics and actions to 3D entities in `SpatialView` and entities associated with `Attachment`. After `AccessibilityComponent` is configured for a 3D object, assistive access services can recognize the object's name, state, and available actions. Standard `View` or Compose widgets continue to use native assistive access semantics.
## Basic concepts
The app needs to separately declare node descriptions and node actions:

* Use `AccessibilityComponent` to set whether the node is accessible, the node name, and the current value.
* Use `SpatialViewContent.setAccessibilityActions` to configure the actions supported by the node and stable semantic identifiers.

`AccessibilityComponent` includes the following fields:
| Field | Description |
| --- | --- |
| `isAccessibilityElement` | Controls whether the `Entity` is published as an assistive access node. Enabled by default. |
| `label` | Name of the node, for example, "spatial cube". |
| `value` | The current state or result of the node, for example, "selected". |
`AccessibilityComponent` does not declare actions. Click, custom actions, move, rotate, and scale must be configured separately via `setAccessibilityActions`.
## Limitations

* The `AccessibilityComponent` API must be called on the main thread.
* The `Entity` must be valid, enabled, located in the `Entity` tree of the current `SpatialViewContent`, and have an enabled `AccessibilityComponent` added; the interface hosting the `SpatialView` must also be visible for nodes and actions to be published.
* `semanticId` must not be an empty string or contain only whitespace; uniqueness within the same `SpatialView` is ensured by the integrator. If a semantic identifier is not needed, pass `null`.
* `move`, `rotate`, and `scale` require the caller to provide parameters. To support parameterless actions for screen readers, use `onClick` or `customActions`.
* 3D continuous dragging is not part of the current action set; do not use a single `move` action to simulate the entire drag process.
* Each call to `setAccessibilityActions` completely replaces the previous configuration for the `Entity`; actions are not accumulated.
* After removing `AccessibilityComponent`, nodes and actions will stop being published; after destroying `Entity`, its action configuration will be cleared.
* When `SpatialView` is reset, reused, or released, the related action configuration will be cleared. When reusing `SpatialView`, actions need to be set again in the re-executed `initial` or subsequent `update`.

## Implementation methods
The code examples in this article share these imports.
```Kotlin
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.CustomAccessibilityAction
import com.pico.spatial.core.ecs.AccessibilityComponent
import com.pico.spatial.core.ecs.ModelEntity
import com.pico.spatial.core.ecs.resource.MeshResource
import com.pico.spatial.core.ecs.resource.UnlitMaterial
import com.pico.spatial.core.math.Vector3
import com.pico.spatial.ui.foundation.content.SpatialView
import com.pico.spatial.ui.foundation.content.clearAccessibilityActions
import com.pico.spatial.ui.foundation.content.setAccessibilityActions
import com.pico.spatial.ui.foundation.geometry.AxisRanges
import kotlin.math.roundToInt
```

In the segmented examples, `content` comes from the `SpatialView` `initial` or `update` callback, and `model` is the entity added to it; the code for movement, rotation, and scaling is placed within the `setAccessibilityActions` configuration block. The complete example below includes entity creation and Compose state declarations, and can be placed in the same Kotlin file.
### Add an assistive access description
Use the SDK's public `MeshResource.createBox`, `UnlitMaterial.create`, and `ModelEntity` to create a cube, add an `AccessibilityComponent` to it, and then add it to the `SpatialViewContent`. The following code is placed in the `initial` callback:
```Kotlin
val model = ModelEntity(
    mesh = MeshResource.createBox(size = Vector3(0.2f, 0.2f, 0.2f)),
    material = UnlitMaterial.create(),
).apply {
    components.set(
        AccessibilityComponent(
            label = "Spatial model",
            value = "Not selected",
        )
    )
}

content.addEntity(model)
```

When the node state changes, update `label` or `value`. The assistive access service can then retrieve the updated node information:
```Kotlin
model.components.get<AccessibilityComponent>()?.value = "Selected"
```

If a certain `Entity` should temporarily not appear in the assistive access node tree, set `isAccessibilityElement` to `false`:
```Kotlin
model.components.get<AccessibilityComponent>()?.isAccessibilityElement = false
```

The configured actions will remain, but will not be published or executed until the node is re-enabled.
### Declare primary actions and custom actions
Declare the complete set of actions for the node using `setAccessibilityActions`:
```Kotlin
content.setAccessibilityActions(model, semanticId = "scene.model") {
    onClick(label = "Select model") {
        model.components.get<AccessibilityComponent>()?.value = "Selected"
        true
    }

    customActions =
        listOf(
            CustomAccessibilityAction("Deselect model") {
                model.components.get<AccessibilityComponent>()?.value = "Not selected"
                true
            }
        )
}
```

`semanticId` enables assistive access automation to reliably locate the node. Use stable, non-sensitive business identifiers, such as `scene.model`, and do not include sensitive content.
`onClick` is the primary action for the node and corresponds to the standard Android click action. The callback returns `true` to indicate that the application has handled the action, and returns `false` to indicate it has not been handled.
Declare custom actions without additional parameters using Compose's `CustomAccessibilityAction`. Within the same `Entity`, custom action names must be non-empty and unique; otherwise, `setAccessibilityActions` will throw an `IllegalArgumentException`.
Declaring assistive access actions does not automatically add controller-, touch-, or ray-based click gestures. Regular input and assistive access actions can call the same business function.
### Declare move actions
`move` accepts a relative displacement. The unit is meters, and the coordinates are in the parent space of the `Entity`. Use `AxisRanges` to restrict the coordinates after movement:
```Kotlin
move(
    bounds = AxisRanges(
        x = -0.5f..0.5f,
        y = 0f..1f,
        z = -1f..0f,
    ),
    onMoved = { position ->
        model.components.get<AccessibilityComponent>()?.value =
            "Height ${(position.y * 100).roundToInt()} cm"
    },
)
```

The `Entity` must have a writable `TransformComponent`. The caller needs to provide three finite values, representing the relative displacement along the `x`, `y`, and `z` axes. After the input passes validation, the SDK calculates the new position and constrains each axis within the specified range. If the final position does not change, the operation returns `false`.
### Declare rotate actions
`rotate` accepts a quaternion and composes it with the `Entity`'s current orientation in the `Entity`'s local frame:
```Kotlin
rotate {
    model.components.get<AccessibilityComponent>()?.value = "Orientation updated"
}
```

The `Entity` must have a writable `TransformComponent`. The caller needs to provide four finite values, representing the `x`, `y`, `z`, and `w` components of the quaternion in order. The SDK normalizes valid quaternions. A zero-length quaternion or an identity rotation that leaves the Entity unchanged does not modify the `Entity`, and the operation returns `false`
### Declare scale actions
`scale` accepts positive scaling factors for each axis and multiplies them with the current scale. Use `range` to restrict the final scale value:
```Kotlin
scale(
    range = 0.5f..1.5f,
    onScaled = { scale ->
        model.components.get<AccessibilityComponent>()?.value =
            "Scaled to ${(scale.x * 100).roundToInt()}%"
    },
)
```

The `Entity` must have a writable `TransformComponent`. The caller needs to provide three finite positive values, representing the scaling factors along the `x`, `y`, and `z` axes. The `range` must be a non-empty positive range. If the final scaling value does not change, the operation returns `false`.
### Update actions based on UI state
Actions that do not change with the UI state can be set in the `initial` callback of `SpatialView`. Actions that depend on the Compose state should be redeclared in the `update` callback:
```Kotlin
@Composable
fun AccessibleModel() {
    var pinned by remember { mutableStateOf(false) }

    SpatialView(
        initial = { content, _ ->
            val model = ModelEntity(
                mesh = MeshResource.createBox(size = Vector3(0.2f, 0.2f, 0.2f)),
                material = UnlitMaterial.create(),
            )
            model.components.set(
                AccessibilityComponent(label = "Spatial model", value = "Not pinned")
            )
            content.addEntity(model)
        },
        update = { content, _ ->
            val isPinned = pinned
            content.entities.firstOrNull()?.let { model ->
                content.setAccessibilityActions(model, semanticId = "scene.model") {
                    onClick(label = "Select") {
                        model.components.get<AccessibilityComponent>()?.value = "Selected"
                        true
                    }
                    customActions =
                        listOf(
                            CustomAccessibilityAction(if (isPinned) "Unpin" else "Pin") {
                                pinned = !isPinned
                                model.components.get<AccessibilityComponent>()?.value =
                                    if (pinned) "Pinned" else "Not pinned"
                                true
                            }
                        )
                    if (!isPinned) {
                        move(bounds = AxisRanges(y = 0f..0.5f))
                        scale(range = 0.5f..2f)
                    }
                }
            }
        },
    )
}
```

Actions omitted in the new configuration will be removed. If `update` does not call `setAccessibilityActions` during an update, the previous configuration will be retained.
The configuration block is executed only once when `setAccessibilityActions` is called. When actions need to be added or removed based on the Compose state, read the state and reset the actions in `update`. Reading the state only within the action callback will not update the published action list.
### Clear actions
Use `clearAccessibilityActions` to delete all actions of a node:
```Kotlin
content.clearAccessibilityActions(model)
```

This method retains the `AccessibilityComponent`, `label`, `value`, and the configured `semanticId`. To also remove the `semanticId`, call `setAccessibilityActions` again and set `semanticId` to `null`.
### Add 3D assistive access capabilities to an `Attachment`
2D controls such as `Button`, `Text`, and `Switch` within an `Attachment` continue to use the native assistive access semantics of `View` or Compose. The `Entity` associated with an `Attachment` can be given descriptions and spatial actions just like a regular 3D `Entity`:
The following snippet is placed in the `initial` or `update` callback. `attachments` comes from the second parameter of the callback; `SettingsPanel` corresponds to the `Attachment` identifier declared in the application's `attachments` build block.
```Kotlin
attachments.entity("SettingsPanel")?.let { panel ->
    panel.components.set(
        AccessibilityComponent(
            label = "Settings panel",
            value = "Expanded",
        )
    )
    // Note: attachments.entity(id) only returns a bare Entity and does not automatically add it to the tree.
    // It must be added to the current content's Entity tree before its nodes and actions are published.
    content.addEntity(panel)
    content.setAccessibilityActions(panel, semanticId = "panel.settings") {
        move(bounds = AxisRanges(y = 0.3f..0.5f))
        rotate()
        scale(range = 0.5f..1.5f)

        customActions = listOf(
            CustomAccessibilityAction("Expand panel") {
                panel.components.get<AccessibilityComponent>()?.value = "Expanded"
                true
            }
        )
    }
}
```

The associated `Entity` represents the overall 3D state and spatial actions of the panel, while the 2D controls inside the panel retain their own accessibility semantics and actions.
## API reference
The following classes and interfaces provide properties and functions related to 3D assistive access. For details, refer to the API reference.

* `AccessibilityComponent`
* `SpatialViewContent`
* `SpatialAccessibilityActionsScope`
* `TransformComponent`
* `AxisRanges`
* `ModelEntity`
* `MeshResource`
* `UnlitMaterial`
* `Vector3`

Select the appropriate documentation link based on your geographic location:

* Chinese mainland: [https://developer-cn.picoxr.com/spatial-api/index.html](https://developer-cn.picoxr.com/spatial-api/index.html)
* Outside Chinese mainland: [https://developer.picoxr.com/spatial-api/index.html](https://developer.picoxr.com/spatial-api/index.html)
