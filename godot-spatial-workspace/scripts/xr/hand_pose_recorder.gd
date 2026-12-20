class_name XRHandPoseRecorder
extends Node
## Records live OpenXR hand poses into an XRHandPoseLibrary.
##
## Bind `capture_action` in the input map to capture the currently tracked
## hands. Captured templates are added to `library` and written to
## `library_path` (user:// by default).

signal pose_captured(template: XRHandPoseTemplate)
signal capture_failed(hand_name: String)

@export var library: XRHandPoseLibrary
@export var library_path: String = "user://hand_poses.json"
@export var capture_action: String = "capture_pose"
@export var pose_name: String = "new_pose"


func _ready() -> void:
	if library == null:
		library = _make_fallback_library()


static func _make_fallback_library() -> XRHandPoseLibrary:
	var loaded := XRHandPoseLibrary.new()
	if FileAccess.file_exists(XRHandPoseLibrary.DEFAULT_LIBRARY_PATH):
		if loaded.load_from_file(XRHandPoseLibrary.DEFAULT_LIBRARY_PATH) == OK:
			return loaded
	return XRHandPoseLibrary.make_default_library()


## Loads `path` (library_path by default). The current library is kept on error.
func load_library(path: String = "") -> Error:
	var target: String = library_path if path.is_empty() else path
	var loaded := XRHandPoseLibrary.new()
	var err: Error = loaded.load_from_file(target)
	if err == OK:
		library = loaded
	return err


func save_library(path: String = "") -> Error:
	if library == null:
		return ERR_UNCONFIGURED
	var target: String = library_path if path.is_empty() else path
	return library.save_to_file(target)


## Captures a template from raw joints, adds it to the library and optionally saves.
func capture_from_joints(joints: Array[Vector3], is_right: bool, template_name: String, save: bool = true) -> XRHandPoseTemplate:
	var template: XRHandPoseTemplate = XRHandPoseTemplate.capture_from_joints(joints, is_right, template_name)
	if template == null:
		return null
	if library == null:
		library = XRHandPoseLibrary.new()
	if not library.add_template(template):
		return null
	if save:
		save_library()
	pose_captured.emit(template)
	return template


## Captures one hand from the live OpenXR tracker ("left" / "right").
func capture_hand_from_tracker(hand_name: String, template_name: String, save: bool = true) -> XRHandPoseTemplate:
	var tracker := XRServer.get_tracker("/user/hand_tracker/" + hand_name) as XRHandTracker
	if tracker == null or not tracker.has_tracking_data:
		capture_failed.emit(hand_name)
		return null
	var joints: Array[Vector3] = []
	joints.resize(XRHandPoseTemplate.JOINT_COUNT)
	for i in range(XRHandPoseTemplate.JOINT_COUNT):
		var joint_transform: Transform3D = tracker.get_hand_joint_transform(i)
		joints[i] = joint_transform.origin
	return capture_from_joints(joints, hand_name == "right", template_name, save)


static func _has_hand_data(hand_name: String) -> bool:
	var tracker := XRServer.get_tracker("/user/hand_tracker/" + hand_name) as XRHandTracker
	return tracker != null and tracker.has_tracking_data


func _unhandled_input(event: InputEvent) -> void:
	if capture_action.is_empty() or Engine.is_editor_hint():
		return
	if not InputMap.has_action(capture_action):
		return
	if not event.is_action_pressed(capture_action):
		return
	_capture_both_hands()


## Waits one frame (so the joints are from the capture frame) and records every
## tracked hand. When both hands are tracked the right one is suffixed "_r".
func _capture_both_hands() -> void:
	var tree := get_tree()
	if tree == null:
		return
	await tree.process_frame
	if not is_inside_tree():
		return
	var left_ready: bool = _has_hand_data("left")
	var right_ready: bool = _has_hand_data("right")
	if not left_ready and not right_ready:
		capture_failed.emit("")
		return
	var captured: bool = false
	if left_ready:
		captured = capture_hand_from_tracker("left", pose_name, false) != null or captured
	if right_ready:
		var right_name: String = pose_name + "_r" if left_ready else pose_name
		captured = capture_hand_from_tracker("right", right_name, false) != null or captured
	if captured:
		save_library()
