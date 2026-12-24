<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-sdk_interaction_spatial-gesture.md | Fecha de consulta: 2026-12-22 -->

In spatial apps, common interactive objects include floating UI elements, controls with rotation effects, and various 3D models. To enable you to obtain richer information during event handling and thus manipulate these elements more precisely in three-dimensional space, the PICO Spatial SDK extends support for spatial gesture and provides additional 3D data in spatial interaction events for monitoring gesture interactions with objects in 3D scenes.
## Capturing spatial gesture events
### Tap: SpatialTapGesture
SpatialUI offers a series of `Modifier` and event detection methods for capturing tap events in 3D space. You can set tap response logic for a specific entity.
SpatialUI provides two types of tap event detection APIs:

* `PointerInputScope.detectTapGestures()`: Detects 2D tap events. This interface is provided by Jetpack Compose.
* `PointerInputScope. detectSpatialTapGesture()`: Detects 3D tap events. This interface is provided by the PICO Spatial SDK.

You can specify the target entity to listen to by using the `targetedToEntity` parameter, enabling detection of spatial tap events for specific objects or under certain conditions.
The following example demonstrates how to use `SpatialView` and `detectSpatialTapGesture()` together to randomly change the color of an entity after it is tapped.
```Kotlin
@Composable
private fun SpatialTapToChangeColorDemo() {
    // Define the color of the entity
    val entityColors: MutableMap<Entity, MutableState<Color>> = remember { mutableStateMapOf() }

    Box(modifier = Modifier.fillMaxSize()) {
        val context = LocalContext.current
        SpatialView(
            modifier =
                Modifier.size(300.dp)
                    .background(Color.DarkGray)
                    .align(Alignment.Center)
                    .pointerInput(Unit) {
                        detectSpatialTapGesture(context, TargetEntity.any()) {
                            // After the entity is tapped, update its color
                            if (entityColors[it.targetEntity]?.value == null) {
                                entityColors[it.targetEntity] =
                                    mutableStateOf(ColorCollection.random())
                            } else {
                                entityColors[it.targetEntity]!!.value = ColorCollection.random()
                            }
                        }
                    },
            update = { content, _ ->
                // Update the color of the entity
                content.entities.forEach {
                    // Note: Renderable is a custom utility class in the Demo API, not an SDK-provided API
                    if (it is Renderable) {
                        it.color(entityColors[it]?.value ?: Color(color = 0x75757575), true)
                    }
                }
            },
        ) { content, _ ->
            val sphereEntity = SphereEntity(0.05f)
            sphereEntity.apply {
                moveBy(y = 0.1f, z = 0.025f)
                components.set(InteractableComponent())
                components.set(
                    CollisionComponent(
                        collisionShape = listOf(ShapeResource.createSphere(0.05f)),
                        physicsMaterial = PhysicsMaterialResource(),
                    )
                )
            }

            val boxEntity = BoxEntity(0.1f)
            boxEntity.apply {
                this.moveBy(x = -0.1f, y = -0.1f, z = 0.1f)
                components.set(InteractableComponent())
                components.set(
                    CollisionComponent(
                        collisionShape = listOf(ShapeResource.createBox(Vector3(0.1f, 0.1f, 0.1f))),
                        physicsMaterial = PhysicsMaterialResource(),
                    )
                )
            }
            val capsuleEntity = CapsuleEntity(height = 0.1f, radius = 0.05f)
            capsuleEntity.apply {
                this.moveBy(x = 0.1f, y = -0.1f, z = 0.15f)
                components.set(InteractableComponent())
                components.set(
                    CollisionComponent(
                        collisionShape =
                            listOf(ShapeResource.createCapsule(height = 0.2f, radius = 0.05f)),
                        physicsMaterial = PhysicsMaterialResource(),
                    )
                )
            }
            content.addEntity(sphereEntity)
            content.addEntity(boxEntity)
            content.addEntity(capsuleEntity)
        }
    }
}
```

### Drag: SpatialDragGesture
SpatialDragGesture extends drag operations by adding support for the Z axis (forward and backward direction), providing a sense of spatial depth to interactions.
SpatialUI provides two types of drag event detection APIs:

* `PointerInputScope. detectDragGestures()`/`detect Horizontal DragGestures()`/`detect Vertical DragGestures()`/`detectDragGestures AfterLongPress()`: Detects 2D drag events. These interfaces are provided by Jetpack Compose.
* `PointerInputScope`*`. `*`detect Spatial DragGesture()`: Detects 3D drag events. This interface is provided by the PICO Spatial SDK.

You can use the `detectSpatialDragGesture()` function to obtain the 3D displacement change and the position and direction of the device (such as hand or controller), and implement drag interactions based on this data.
#### Implement drag interactions based on the 3D displacement change of the gesture
The following code example demonstrates how to use the `detectSpatialDragGesture()` function to obtain the 3D displacement change of the gesture and apply it to the 2D UI.
```Kotlin
@Composable
fun SpatialDragSampleForUI() {
    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val context = LocalContext.current
        // Define the state of offset
        var offset3D by remember { mutableStateOf(Offset3D.Zero) }
        Box(
            modifier =
                Modifier.size(250.dp)
                    // Apply the offset to the 2D UI via a modifier
                    .offset { IntOffset(x = offset3D.x.roundToInt(), y = offset3D.y.roundToInt()) }
                    .zOffset { offset3D.z }
                    .pointerInput(Unit) {
                        // Detect gesture interaction status
                        detectSpatialDragGesture(context) { spatialDragValue ->
                            // Update offset
                            // dragAmount is in pixels
                            offset3D += spatialDragValue.dragAmount
                        }
                    }
                    .background(Color.Red)
        )
    }
}
```

#### Implement drag interaction based on the position and orientation of devices (such as a hand or controller)
The following code example demonstrates how to use the `detectSpatialDragGesture()` function to obtain the position and orientation of the device (such as a hand or controller), and implement drag interactions based on this data.
```Kotlin
val context = LocalContext.current
val converter = LocalPhysicalLengthConverter.current
val density = LocalDensity.current
var offset3D by remember { mutableStateOf(Offset3D.Zero) }
var rotation by remember { mutableStateOf(Rotation3D.identity()) }
SpatialView(
    modifier =
        Modifier.fillMaxSize().pointerInput(Unit) {
            detectSpatialDragGesture(context = context, targetedToEntity = TargetEntity.any()) {
                // dragAmount is in pixels
                offset3D += it.dragAmount
                rotation = it.inputDevicePose.rawRotation
            }
        },
    initial = { content, _ ->
        val entity = Entity()
        // Entity is not interactable by default. To make an entity interactable, you should
        // both
        // add a
        // [InteractableComponent] and a [CollisionComponent].
        entity.components.set(InteractableComponent())
        entity.components.set(
            CollisionComponent(
                collisionShape = listOf(ShapeResource.createSphere(radius = 0.3f)),
                physicsMaterial = PhysicsMaterialResource(),
            )
        )
        content.addEntity(entity)
    },
    update = { content, _ ->
        val convertQuat =
        content.convertRotation(
            rotation.toQuaternion(),
            ViewCoordinateSpace.Global,
            content.localSpatialCoordinateSpace,
        )

        content.entities
            .first()
            .components[TransformComponent::class.java]
        ?.setQuaternion(convertQuat)
        ?.setPosition(
            // offset is in pixels and needs to be converted to meters
            Vector3(
                x = convertPxToMeter(offset3D.x, density, converter),
                y = convertPxToMeter(-offset3D.y, density, converter),
                z = convertPxToMeter(offset3D.z, density, converter),
            )
        )
    },
) 
```

### Rotation: SpatialRotateGesture
SpatialRotateGesture is a spatial rotation gesture capability provided by PICO OS 6, enabling natural and intuitive rotation interactions for 2D and 3D content in spatial scenarios.
Compared to 2D gestures based on planar touch in Jetpack Compose, SpatialRotateGesture uses three-dimensional spatial gestures for interaction, supports free rotation of models in space, and can accurately identify the target entity being interacted with. You can use the `detectSpatialRotateGesture()` function to capture SpatialRotateGesture.
SpatialRotateGesture supports all spatial interaction methods in PICO OS 6 (ray, eye-hand, Poke), allows you to specify the entity being interacted with and add constraint axes for rotation. When the user pinches with both hands and rotates 2D or 3D content, the system triggers the corresponding gesture callback and returns `SpatialRotateValue`.
#### **Implement spatial rotation of 2D content based on gesture**
The following code example shows how a 2D view responds in real time and displays the corresponding three-dimensional rotation effect when the user rotates the 2D view with both hands in space.
```Kotlin
@Composable
fun SpatialRotate2DViewDemo() {
    val context = LocalContext.current
    // Define the rotation state
    var rotate by remember { mutableStateOf(Rotation3D.identity()) }
    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        Box(
            modifier =
                Modifier.align(Alignment.Center)
                    // Apply the rotation to the 2D view
                    .rotate3D {
                        rotate
                    }
                    .size(300.dp)
                    .background(Color.Yellow)
                    .pointerInput(Unit) {
                        // Detect spatial rotation gesture interaction
                        detectSpatialRotateGesture(
                            context,
                            onRotateStart = { },
                            onRotateEnd = { },
                        ) {
                            // Update the rotation state for `rotate`
                            rotate = rotate.rotateBy(it.rotation)
                        }
                    },
            contentAlignment = Alignment.Center,
        ) {
            Text("rotate me, rotate = $rotate")
        }
    }
}
```

#### **Implement spatial rotation of 3D content based on gesture**
In the following code example, when the user rotates a 3D entity in space by hand, the system applies the rotation generated by the gesture to the model in real time.
```Kotlin
@Composable
fun SpatialRotateOn3DModelDemo() {
    val context = LocalContext.current
    // Define the rotation state
    var rotate by remember { mutableStateOf(Rotation3D.identity()) }
    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        SpatialView(
            modifier =
                Modifier.size(500.dp)
                    .pointerInput(Unit) {
                        // Detect spatial rotation gesture interaction
                        detectSpatialRotateGesture(
                            context,
                            targetedToEntity = TargetEntity.any(),
                            onRotateStart = { },
                            onRotateEnd = { },
                        ) {
                            // Update the rotation state for `rotate`
                            rotate = rotate.rotateBy(it.rotation)
                        }
                    },
            initial = { content, _ ->
                val boxEntity = BoxEntity(0.1f)
                boxEntity.setName("2")
                boxEntity.components.set(InteractableComponent())
                boxEntity.components.set(
                    CollisionComponent(
                        collisionShape = listOf(ShapeResource.createBox(Vector3(0.1f, 0.1f, 0.1f))),
                        physicsMaterial = PhysicsMaterialResource(),
                    )
                )
                content.addEntity(boxEntity)
            },
            update = { content, _ ->
                // Convert the coordinate system of `rotate` from ViewCoordinateSpace to SpatialCoordinateSpace
                val currentRotate =
                    content.convertRotation(
                        rotate.toQuaternion(),
                        ViewCoordinateSpace.Global,
                        content.localSpatialCoordinateSpace,
                    )

                // Apply the rotation to the 3D entity
                content.entities
                    .first()
                    .components[TransformComponent::class.java]
                    ?.setQuaternion(currentRotate)
            },
        )
    }
}
```

### Scaling: SpatialScaleGesture
SpatialScaleGesture is a scaling gesture capability provided by PICO OS 6, used to scale 2D and 3D content in spatial scenarios. You can call the `detectSpatialScaleGesture()` function to capture this gesture.
Compared to 2D gestures based on planar touch in Android / Compose, SpatialScaleGesture uses three-dimensional spatial gestures for interaction, supports scaling models in space, and can accurately identify the target entity being interacted with.
The following example code demonstrates how to use the `detectSpatialScaleGesture()` function to obtain the scale value from the gesture, and then scale the object based on this value.
```Kotlin
@Composable
fun SpatialScaleSampleForUI() {
    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val context = LocalContext.current
        // Define the scale state
        var scale by remember { mutableFloatStateOf(1f) }
        Box(
            modifier =
                Modifier.size(250.dp)
                     // Apply the scale to the 2D UI
                     .scale(scale)
                     .background(Color.Red)
                     .pointerInput(Unit) {
                        // Listen for the scale value of the gesture
                        detectSpatialScaleGesture(context) { 
                            // Update the scale state
                            scale *= it.scaleValue 
                        }
                    }
        )
    }
}
```

### Spatial transformation: SpatialTransformGesture
SpatialTransformGesture is a spatial transformation gesture capability provided by PICO OS 6, allowing users to use both hands to simultaneously translate, rotate, and scale 2D or 3D objects. Triggered when the user pinches the target object with both hands. SpatialTransformGesture supports all interaction methods on PICO OS 6, including ray, eye-hand coordination, and near-field poke. The user can specify the target `entity` for interaction and set constraint axes for rotation operations.
Compared to 2D gesture based on planar touch in Jetpack Compose, SpatialTransformGesture enables interaction using three-dimensional gesture, allowing free translation, rotation, and scaling of models in space, and accurately identifying the target entity being interacted with.
You can call the `detectSpatialTransformGesture()` function to capture this gesture. This function returns a `SpatialTransformValue` object, which contains incremental data for translation, rotation, and scaling.
If only one hand is used for operation, `SpatialTransformValue` will contain only the translation delta.

#### Implement spatial transformation of 2D content based on gesture
The following sample code demonstrates how to use the `detectSpatialTransformGesture` function to capture spatial transformation gesture for 2D objects, and perform corresponding translation, rotation, and scaling operations on 2D objects based on the returned incremental data.
```Kotlin
@Composable
fun SpatialTransformOn2DView() {
    val context = LocalContext.current
    // 1.define rotate、drag、scale state
    var rotate by remember { mutableStateOf(Rotation3D.identity()) }
    var drag by remember { mutableStateOf(Offset3D.Zero) }
    var scale by remember { mutableFloatStateOf(1f) }
    Box(modifier = Modifier.fillMaxSize()) {
        Box(
            modifier =
                // 4.apply drag
                Modifier.graphicsLayer {
                    // dragAmount is in pixels
                    translationX = dragAmount.x
                    translationY = dragAmount.y
                }
                    .pointerInput(Unit) {
                      // 2. detect spatial transform gesture
                        detectSpatialTransformGesture(
                            context,
                        ) { value ->
                            //3.Update Scale、rotate、drag
                            scale *= value.scaleValue
                            rotate = rotate.rotateBy(value.rotation)
                            // dragAmount is in pixels
                            drag += value.dragAmount
                        }
                    }
                    // 4.apply scale and rotate
                    .graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                        rotationX = rotate.toQuaternion().toEulerAngles().pitch
                        rotationY = rotate.toQuaternion().toEulerAngles().yaw
                        rotationZ = rotate.toQuaternion().toEulerAngles().roll
                    }
                    .size(300.dp)
                    .background(Color.Yellow),
            contentAlignment = Alignment.Center,
        ) {
            Text(text = "Transform 2D", style = PicoTheme.typography.titleLarge)
        }
    }
}
```

#### Implement spatial transformation of 3D content based on gesture
The following sample code demonstrates how to use the `detectSpatialTransformGesture` function to capture spatial transformation gesture for 3D objects, and perform corresponding translation, rotation, and scaling operations on 3D objects based on the returned incremental data.
```Kotlin
@Composable
fun SpatialTransformOn3DDemo() {
    val context = LocalContext.current
    val density = LocalDensity.current
    val converter = LocalPhysicalLengthConverter.current

    // 1. define rotate、scale、drag state
    var rotate by remember { mutableStateOf(Rotation3D.identity()) }
    var dragAmount by remember { mutableStateOf(Offset3D.Zero) }
    var scale by remember { mutableFloatStateOf(1f) }
    
    SpatialView(
        modifier =
            Modifier
                .fillMaxSize()
                .pointerInput(Unit) {
                    // 2. detect spatial transform gesture
                    detectSpatialTransformGesture(
                        context,
                        targetedToEntity = TargetEntity.any()
                    ) {
                        // 3. update rotate、scale、drag state
                        scale *= it.scaleValue
                        rotate = rotate.rotateBy(it.rotation)
                        // dragAmount is in pixels
                        dragAmount += it.dragAmount
                    }
                },
        initial = { content, _ ->
            val boxEntity = BoxEntity(0.1f)
            boxEntity.components.set(InteractableComponent())
            boxEntity.components.set(
                CollisionComponent(
                    collisionShape = listOf(ShapeResource.createBox(Vector3(0.1f, 0.1f, 0.1f))),
                    physicsMaterial = PhysicsMaterialResource(),
                )
            )
            content.addEntity(boxEntity)
        },
        update = { content, _ ->
            // 4. apply rotate、scale、drag state to entity
            val currentRotate =
                content.convertRotation(
                    rotate.toQuaternion(),
                    ViewCoordinateSpace.Global,
                    content.localSpatialCoordinateSpace,
                )
            content.entities
                .first()
                .components[TransformComponent::class.java]?.setScaleVector(Vector3(scale, scale, scale))
                ?.setQuaternion(currentRotate)
                ?.setPosition(
                    // dragAmount is in pixels and needs to be converted to meters
                    Vector3(
                        x = convertPxToMeter(dragAmount.x, density, converter),
                        y = convertPxToMeter(-dragAmount.y, density, converter),
                        z = convertPxToMeter(dragAmount.z, density, converter),
                    )
                )
        }
    )
}
```

### Consumption rules for gesture events
When handling gesture with `PointerInput`, you need to pay attention to its event consumption rules. Within the same `pointerInput` modifier:

* Multiple gestures (such as tap and drag) share the same event stream.
* Once a gesture recognizes and consumes an event, that event will not be passed to other gestures.

Therefore, if you define gestures for different objects within the same `pointerInput`, conflicts may occur, resulting in only one gesture taking effect, for example:
```Kotlin
Modifier
.pointerInput(Unit) {
detectSpatialTapGesture(context = context, targetedToEntity = TargetEntity.any {it != baseBody}) {...}
detectSpatialDragGesture(context = context, targetedToEntity = TargetEntity.any { it == baseBody }) {...}
}
```

It is recommended to split different gestures into separate `pointerInput` instances to avoid event consumption conflicts, allowing different gestures to take effect independently within their respective scopes, for example:
```Kotlin
Modifier
.pointerInput(Unit) {
detectSpatialTapGesture(context = context, targetedToEntity = TargetEntity.any {it != baseBody}) {...}
}
.pointerInput(baseBody) {
detectSpatialDragGesture(context = context, targetedToEntity = TargetEntity.any { it == baseBody }) {...}
}
```

## Automatically configure interaction components in SpatialModelView
To simplify the development process, in `SpatialModelView`, the system automatically adds the `InteractableComponent` component and the `CollisionComponent` component to the model entity (`modelEntity`) and all its child entities, making the model entity an interactable object.
If these components already exist on the model entity, they will not be overwritten.

When you use any of the following functions to capture spatial gesture events in `SpatialModelView`, if the `targetedToEntity` parameter of the function is set to `null` or `TargetEntity.any()`, you can interact with any 2D or 3D entity in `SpatialModelView` using the gesture.

* `detectSpatialTapGesture()`
* `detectSpatialDragGesture()`
* `detectSpatialRotateGesture()`
* `detectSpatialScaleGesture()`
* `detectSpatialTransformGesture()`
   When the `targetedToEntity` parameter is set to `null` or `TargetEntity.any()`, they represent:

   * `null`: No specific target entity is designated.
   * `TargetEntity.any()`: Any entity can be used as the interaction target.

### Sample code
The following sample code demonstrates how to use the `detectSpatialTapGesture()` function in `SpatialModelView` to capture tap events in 3D space. When the `targetedToEntity` parameter of the `detectSpatialTapGesture()` function is set to `null`, it means that no specific target entity is designated for interaction, so you can interact with any 2D or 3D entity in `SpatialModelView` using the gesture.
```Kotlin
SnackbarHost {
    val context = LocalContext.current
    val snackState = LocalSnackbarHostState.current
    val scope = rememberCoroutineScope()
    SpatialModelView(
        source = source,
        modifier =
            Modifier.size(150.dp).background(Color.Yellow).pointerInput(Unit) {
                detectSpatialTapGesture(context = context, targetedToEntity = null) {
                    Log.i(TAG, "tap on model: $it")
                    it.targetEntity?.let { targetEntity ->
                        scope.launch {
                            snackState.show(message = "Entity ${targetEntity.id} is tapped")
                        }
                    }
                }
            },
        resizability = Resizability.FitInside,
    ) { state ->
        when (state) {
            is ModelLoadingState.Loading ->
                Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator()
                }

            is ModelLoadingState.Error ->
                Text(text = "Load model failed: ${state.reason}", color = Color.Red)

            is ModelLoadingState.Success -> Model(model = state.model)
        }
    }
}
```


