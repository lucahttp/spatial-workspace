<!-- Fuente: https://developer.picoxr.com/llmstxt/document/spatial/en/spatial-sdk_tracking_hand-tracking.md | Fecha de consulta: 2026-12-22 -->

Hand Tracking retrieves the user's hand pose information, including the position and rotation of the palm, wrist, and each finger joint. You can use this data to identify the user's current hand pose, and enable interactions with objects in the virtual scene based on the hand pose or hand position.
## Recommended content
It is recommended to read the "[Use DataProvider](./spatial-sdk_tracking_use-dataprovider.md)" to learn how to use `DataProvider` to obtain tracking data, determine data availability and the state of `DataProvider`.
## Prerequisites

* The app is in Full Space state.
* The app must first request the `com.picovr.permission.HAND_TRACKING` permission. The app can only access the user's hand data after obtaining user authorization. This is a runtime permission and must be requested dynamically while the app is running. For the complete request and handling process, refer to the [official Android Developers documentation](https://developer.android.com/training/permissions/requesting). The following is a code example:
   ```Kotlin
   if (
       ContextCompat.checkSelfPermission(activity!!, "com.picovr.permission.HAND_TRACKING") !=
           PackageManager.PERMISSION_GRANTED
   ) {
       ActivityCompat.requestPermissions(
           activity,
           arrayOf("com.picovr.permission.HAND_TRACKING"),
           YOUR_REQUEST_CODE,
       )
   }
   ```


##
## Steps
Hand Tracking enables you to obtain the real-time pose data of the hand and apply it to an entity in the virtual scene, achieving synchronized motions between the real hand and the virtual hand. The overall development procedure is as follows:

1. Create a `HandTrackingProvider` instance.
   ```Kotlin
   @Composable
   fun HandTrackingSample() {
       val handTrackingProvider = remember { HandTrackingProvider() }
       // ...
   }
   ```

2. Call `start()` to start `HandTrackingProvider`, and call `stop()` when it is no longer needed.
   ```Kotlin
   @Composable
   fun HandTrackingSample() {
       // ...
       DisposableEffect(handTrackingProvider) {
           handTrackingProvider.start()
           onDispose { handTrackingProvider.stop() }
       }
       // ...
   }
   ```

3. Use `dataFlow` to retrieve the pose data of the hand.
   You can choose different methods to retrieve data based on the specific scenario. For example, in a Composable function, you can use `dataFlow` to retrieve data; in ECS, you can use `latestData` to retrieve the latest data.

   ```Kotlin
   @Composable
   fun HandTrackingSample() {
       // ...
       val handTrackingData by
           handTrackingProvider.dataFlow.collectAsState(initial = HandTrackingData(null, null, 0L))
       // ...
   }
   ```

4. Read the pose data of the right index fingertip, convert the data's coordinate system, and apply the result to an `Entity`.
   ```Kotlin
   @Composable
   fun HandTrackingSample() {
       // ...
       val rootEntity: Entity = remember { Entity() }
       val rightIndexTipEntity: Entity = remember { Entity() }
       
       SpatialView(
           update = { _, _ ->
               handTrackingData.right?.let { right ->
                   val indexTipJoint = right[HandJoint.Index.INDEX_TIP]
                   val transformComponent = rightIndexTipEntity.components[TransformComponent::class.java]
                   transformComponent?.apply {
                       val position = rootEntity.convertPositionFrom(indexTipJoint.position, null)
                       val rotation = rootEntity.convertRotationFrom(indexTipJoint.rotation, null)
                       setPosition(position)
                       setQuaternion(rotation)
                   }
               }
           }
       ) { content, _ ->
           rootEntity.addChild(rightIndexTipEntity)
           content.addEntity(rootEntity)
       }
       // ...
   }
   ```


## Sample code
The following code demonstrates how to apply the real-time tracking data of the right index fingertip to `rightIndexTipEntity` in the virtual scene, allowing `rightIndexTipEntity` to move and rotate in sync with the real fingertip during each frame of rendering.
```Kotlin
@Composable
fun HandTrackingSample() {
    // Create a HandTrackingProvider
    val handTrackingProvider = remember { HandTrackingProvider() }

    // Retrieve real-time tracking data from dataFlow
    val handTrackingData by
        handTrackingProvider.dataFlow.collectAsState(initial = HandTrackingData(null, null, 0L))

    // Using tracking data within the Composable's lifecycle
    DisposableEffect(handTrackingProvider) {
        handTrackingProvider.start()
        onDispose { handTrackingProvider.stop() }
    }
    
    // Create two entities in the scene: the root node and the right index fingertip node
    val rootEntity: Entity = remember { Entity() }
    val rightIndexTipEntity: Entity = remember { Entity() }

    SpatialView(
        update = { _, _ ->
            handTrackingData.right?.let { right ->
                // Get data for the right index fingertip joint
                val indexTipJoint = right[HandJoint.Index.INDEX_TIP]
                val transformComponent = rightIndexTipEntity.components[TransformComponent::class.java]
                transformComponent?.apply {
                    // Convert the tracking data to the coordinate system of the root node and set it to the right index fingertip node
                    val position = rootEntity.convertPositionFrom(indexTipJoint.position, null)
                    val rotation = rootEntity.convertRotationFrom(indexTipJoint.rotation, null)
                    setPosition(position)
                    setQuaternion(rotation)
                }
            }
        }
    ) { content, _ ->
        rootEntity.addChild(rightIndexTipEntity)
        content.addEntity(rootEntity)
    }
}
```

## Other features
### Get pinch and aim data
In addition to pose data for each joint, `HandTrackingData` also provides pinch and aim data. This helps you implement gesture-based ray interactions and selection operations. You can get the pinch and aim states of the left and right hands through the following fields:

* `leftPinch`/`rightPinch`: A `HandPinch` type that describes the pinch state of the hand. It contains:
   * `pinchPose`: A `PinchPose` type that provides the position (`position`) and rotation (`rotation`) of the pinch point.
   * `pinchValue`: A `Float` type that indicates the degree of pinching (0 indicates not pinched, and 1 indicates fully pinched).
   * `isReady`: A `Boolean` type that indicates whether the current pinch data is available.
* `leftAim`/`rightAim`: A `HandAim` type that describes the aiming state of the hand. It contains:
   * `aimPose`: An `AimPose` type that provides the start position (`position`) and rotation (`rotation`) of the aiming ray.
   * `aimValue`: A `Float` type that indicates the trigger level of the aiming gesture.
   * `isReady`: A `Boolean` type that indicates whether the current aiming data is available.

The following code shows how to read the pinch and aim data of the right hand:
```Kotlin
SpatialView(
    update = { _, _ ->
        // Get right hand pinch data
        handTrackingData.rightPinch?.let { pinch ->
            if (pinch.isReady && pinch.pinchValue > 0.9f) {
                val pinchPosition = pinch.pinchPose.position
                val pinchRotation = pinch.pinchPose.rotation
                // Implement interaction logic based on pinch pose
            }
        }

        // Get right hand aim data
        handTrackingData.rightAim?.let { aim ->
            if (aim.isReady) {
                val aimPosition = aim.aimPose.position
                val aimRotation = aim.aimPose.rotation
                // Implement interaction logic based on aim pose
            }
        }
    }
) { content, _ ->
    // ...
}
```

When you use the `HandTrackingData(left, right, timestamp)` constructor, the Pinch and Aim fields are null by default. The system only provides data for these fields when it recognizes the corresponding gestures. Therefore, you must use the `isReady` field to check if the data is available before using it.

## Hand joint reference
The Hand Tracking feature supports tracking 26 joints on both hands, as shown in the figure below:

## API reference
The `HandTrackingProvider` class provides interfaces for Hand Tracking. For more information, refer to the API Reference. Choose the documentation link for your geographical location.

* Chinese mainland: [https://developer-cn.picoxr.com/spatial-api/index.html](https://developer-cn.picoxr.com/spatial-api/index.html)
* Outside Chinese mainland: [https://developer.picoxr.com/spatial-api/index.html](https://developer.picoxr.com/spatial-api/index.html)

