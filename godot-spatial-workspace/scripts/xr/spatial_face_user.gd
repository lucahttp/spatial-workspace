class_name SpatialFaceUser
extends RefCounted
## Keeps a spatial surface oriented toward the user's headset.
##
## Two behaviours, both frame-rate independent and safe to call every frame:
##
##   smooth_yaw()   - yaw-billboard: rotates the node around Y so its +Z front
##                    keeps pointing at the HMD, without any pitch/roll so text
##                    stays level and readable.
##   keep_in_view() - gentle orbit: when the surface sits far outside the gaze
##                    arc for a moment, it slides around the user (distance is
##                    preserved) until it re-enters a comfortable front arc.
##
## The orbit only moves nodes flagged with the `face_orbit` meta so objects the
## user placed on purpose (wall panels, pinned volumes) stay put.

const DEFAULT_FOLLOW_SPEED := 3.5
const DEADZONE_DEG := 0.8
const ARC_DEG := 58.0
const INNER_ARC_FACTOR := 0.7
const ORBIT_DELAY_S := 1.4
const ORBIT_SPEED_MPS := 0.6
const MIN_ORBIT_DIST := 0.45
const MAX_ORBIT_DIST := 3.6
## After an explicit user intent (place, pin, poke, menu action) the automatic
## billboard/orbit helpers stay hands-off for this long so they never fight a
## deliberate placement.
const EXPLICIT_INTENT_SUSPEND_MS := 800


## Records that the user just acted deliberately on `node`.
static func mark_explicit_intent(node: Node) -> void:
	if node == null:
		return
	node.set_meta("last_explicit_intent_ms", Time.get_ticks_msec())


## True when the auto-face helpers must leave `node` alone: the surface is
## locked/pinned, or the user expressed intent within the suspend window.
static func is_suspended(node: Node) -> bool:
	if node == null:
		return true
	if bool(node.get_meta("surface_locked", false)):
		return true
	var last_intent_ms: int = int(node.get_meta("last_explicit_intent_ms", -999999))
	return (Time.get_ticks_msec() - last_intent_ms) < EXPLICIT_INTENT_SUSPEND_MS


## Returns the camera the node is rendered through, when there is one.
static func camera_for(node: Node) -> Camera3D:
	if node == null or not node.is_inside_tree():
		return null
	var vp := node.get_viewport()
	if vp == null:
		return null
	return vp.get_camera_3d()

## Yaw of the node that makes its +Z front point at the camera.
static func yaw_toward_camera(node: Node3D, cam: Camera3D) -> float:
	var to_cam := cam.global_position - node.global_position
	to_cam.y = 0.0
	if to_cam.length_squared() < 0.0001:
		return node.global_rotation.y
	return atan2(to_cam.x, to_cam.z)

## Smoothly yaws the node toward the camera, skipping micro-corrections.
static func smooth_yaw(node: Node3D, cam: Camera3D, delta: float, speed: float = DEFAULT_FOLLOW_SPEED) -> void:
	if node == null or cam == null:
		return
	if is_suspended(node):
		return
	var target := yaw_toward_camera(node, cam)
	var diff := wrapf(target - node.global_rotation.y, -PI, PI)
	if absf(diff) < deg_to_rad(DEADZONE_DEG):
		return
	var blend := 1.0 - exp(-maxf(speed, 0.01) * delta)
	node.global_rotation.y = wrapf(node.global_rotation.y + diff * blend, -PI, PI)

## Advances the "bring me back into view" orbit. Returns the new timer value;
## callers keep it in a float field so each surface tracks its own dwell time.
static func keep_in_view(node: Node3D, cam: Camera3D, delta: float, timer: float, enabled: bool) -> float:
	if node == null or cam == null or not enabled:
		return 0.0
	if not bool(node.get_meta("face_orbit", false)):
		return 0.0
	if is_suspended(node):
		return 0.0

	var head := cam.global_position
	var gaze := -cam.global_basis.z
	gaze.y = 0.0
	if gaze.length_squared() < 0.0001:
		return 0.0
	gaze = gaze.normalized()

	var to_node := node.global_position - head
	to_node.y = 0.0
	var dist := to_node.length()
	if dist < MIN_ORBIT_DIST or dist > MAX_ORBIT_DIST:
		return 0.0

	var dir := to_node / dist
	var arc := deg_to_rad(ARC_DEG)
	var angle := atan2(gaze.cross(dir).y, gaze.dot(dir))
	if absf(angle) <= arc:
		return 0.0

	timer += delta
	if timer < ORBIT_DELAY_S:
		return timer

	var target_angle := signf(angle) * arc * INNER_ARC_FACTOR
	var target_pos := head + gaze.rotated(Vector3.UP, target_angle) * dist
	target_pos.y = node.global_position.y
	node.global_position = node.global_position.move_toward(target_pos, ORBIT_SPEED_MPS * delta)
	return 0.0
