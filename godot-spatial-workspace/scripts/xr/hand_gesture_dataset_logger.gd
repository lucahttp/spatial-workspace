class_name XRHandGestureDatasetLogger
extends Node
## Logger de dataset para el clasificador ML de microgestos.
##
## Escribe filas CSV "label,f0..f7" con el mismo vector de 8 features que
## produce XRHandMicrogestureEngine.extract_features(), para luego entrenar
## con tools/hand_gesture_ml/train_mlp.py.
##
## Uso tipico:
##   var logger := XRHandGestureDatasetLogger.new()
##   add_child(logger)
##   logger.begin_recording()
##   logger.capture_from_joints(joints, 0.088, "thumb_tap")

const ENGINE_PATH := "res://scripts/xr/hand_microgesture_engine.gd"
const FEATURE_COUNT := 8
const JOINT_COUNT := 26
const HEADER := "label,f0,f1,f2,f3,f4,f5,f6,f7"
const LEFT_TRACKER_PATH := "/user/hand_tracker/left"
const RIGHT_TRACKER_PATH := "/user/hand_tracker/right"

@export var output_path: String = "user://hand_gesture_data.csv"
@export var auto_capture_on_action: bool = false
@export var capture_action: String = "ui_accept"
@export var pending_label: String = "thumb_tap"

var _recording: bool = false
var _engine_script: GDScript = null
var _joint_enums: Array[XRHand.Joint] = []


func _ready() -> void:
	var script_var: Resource = load(ENGINE_PATH)
	if script_var is GDScript:
		_engine_script = script_var
	_joint_enums.clear()
	var values: Array = XRHand.Joint.values()
	for i in range(JOINT_COUNT):
		if i < values.size():
			_joint_enums.append(values[i] as XRHand.Joint)


func begin_recording() -> void:
	_recording = true


func stop_recording() -> void:
	_recording = false


func is_recording() -> bool:
	return _recording


func clear_dataset() -> bool:
	if not FileAccess.file_exists(output_path):
		return true
	var abs_path: String = ProjectSettings.globalize_path(output_path)
	var err: Error = DirAccess.remove_absolute(abs_path)
	return err == OK


func append_row(features: PackedFloat32Array, label: String) -> bool:
	if features.size() != FEATURE_COUNT:
		push_warning("XRHandGestureDatasetLogger: se esperaban %d features, llegaron %d" % [FEATURE_COUNT, features.size()])
		return false
	if label.strip_edges().is_empty():
		push_warning("XRHandGestureDatasetLogger: etiqueta vacia, fila descartada")
		return false

	var base_dir: String = output_path.get_base_dir()
	if not base_dir.is_empty():
		var abs_dir: String = ProjectSettings.globalize_path(base_dir)
		if not DirAccess.dir_exists_absolute(abs_dir):
			var mk_err: Error = DirAccess.make_dir_recursive_absolute(abs_dir)
			if mk_err != OK:
				push_warning("XRHandGestureDatasetLogger: no se pudo crear %s (error %d)" % [abs_dir, mk_err])
				return false

	var file: FileAccess = null
	if FileAccess.file_exists(output_path):
		file = FileAccess.open(output_path, FileAccess.READ_WRITE)
		if file == null:
			push_warning("XRHandGestureDatasetLogger: no se pudo abrir %s" % output_path)
			return false
		file.seek_end()
	else:
		file = FileAccess.open(output_path, FileAccess.WRITE)
		if file == null:
			push_warning("XRHandGestureDatasetLogger: no se pudo crear %s" % output_path)
			return false
		file.store_line(HEADER)

	var parts: PackedStringArray = PackedStringArray()
	parts.append(label.strip_edges())
	for i in range(FEATURE_COUNT):
		parts.append("%.6f" % features[i])
	file.store_line(",".join(parts))
	file.flush()
	return true


func capture_from_joints(joints: Array[Vector3], palm_span: float, label: String) -> bool:
	if not _recording:
		return false
	if joints.size() != JOINT_COUNT:
		push_warning("XRHandGestureDatasetLogger: se esperaban %d joints, llegaron %d" % [JOINT_COUNT, joints.size()])
		return false
	if _engine_script == null:
		_try_load_engine()
	if _engine_script == null:
		push_warning("XRHandGestureDatasetLogger: no se pudo cargar %s" % ENGINE_PATH)
		return false

	var features_var: Variant = _engine_script.call("extract_features", joints, palm_span)
	if not (features_var is PackedFloat32Array):
		return false
	var features: PackedFloat32Array = features_var
	if features.size() != FEATURE_COUNT:
		return false
	return append_row(features, label)


func _try_load_engine() -> void:
	if _engine_script != null:
		return
	var script_var: Resource = load(ENGINE_PATH)
	if script_var is GDScript:
		_engine_script = script_var


func _read_joints(tracker: XRHandTracker) -> Array[Vector3]:
	var joints: Array[Vector3] = []
	if _joint_enums.size() != JOINT_COUNT:
		_joint_enums.clear()
		var values: Array = XRHand.Joint.values()
		for i in range(JOINT_COUNT):
			if i < values.size():
				_joint_enums.append(values[i] as XRHand.Joint)
	for i in range(JOINT_COUNT):
		if i >= _joint_enums.size():
			break
		var xform: Transform3D = tracker.get_hand_joint_transform(_joint_enums[i])
		joints.append(xform.origin)
	return joints


func _pick_tracker() -> XRHandTracker:
	var left_var: Variant = XRServer.get_tracker(LEFT_TRACKER_PATH)
	if left_var is XRHandTracker:
		var left_tracker: XRHandTracker = left_var
		if left_tracker.has_tracking_data:
			return left_tracker
	var right_var: Variant = XRServer.get_tracker(RIGHT_TRACKER_PATH)
	if right_var is XRHandTracker:
		var right_tracker: XRHandTracker = right_var
		if right_tracker.has_tracking_data:
			return right_tracker
	return null


func _unhandled_input(event: InputEvent) -> void:
	if not auto_capture_on_action:
		return
	if not _recording:
		return
	if not event.is_action_pressed(capture_action):
		return

	await get_tree().process_frame

	var tracker: XRHandTracker = _pick_tracker()
	if tracker == null:
		return
	var joints: Array[Vector3] = _read_joints(tracker)
	if joints.size() != JOINT_COUNT:
		return
	capture_from_joints(joints, 0.088, pending_label)
