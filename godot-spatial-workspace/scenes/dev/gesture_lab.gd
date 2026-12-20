extends Node3D
## Gesture Lab — standalone developer scene for live gesture diagnostics.
##
## Displays a world-space HUD (Label3D) with the current pose, template match,
## body-relative poses, last events and dataset status. Works on PICO 4 Ultra
## (OpenXR hand tracking) and on desktop (no runtime: just shows the overlay).
##
## Controls:
##   1..6 : choose the microgesture label for dataset capture
##   C    : toggle CSV dataset recording (user://hand_gesture_lab.csv, 20 Hz)
##   X    : clear the dataset CSV (when not recording)
##   F    : save the current tracked hand(s) as pose templates (user://hand_poses.json)
##   Q    : quit (desktop)

const XRManagerScript = preload("res://scripts/xr/xr_manager.gd")
const RecorderScript = preload("res://scripts/xr/hand_pose_recorder.gd")
const LoggerScript = preload("res://scripts/xr/hand_gesture_dataset_logger.gd")
const HandGeometryScript = preload("res://scripts/xr/hand_geometry.gd")
const DATASET_CAPTURE_INTERVAL_SEC: float = 0.05
const JOINT_COUNT: int = 26
const DATASET_LABELS: Array[String] = [
	"thumb_tap",
	"thumb_double_tap",
	"thumb_swipe_left",
	"thumb_swipe_right",
	"thumb_swipe_up",
	"thumb_swipe_down",
]
const MAX_LOG_LINES: int = 8
const HUD_REFRESH_SEC: float = 0.08

var _manager: Node = null
var _recorder: Node = null
var _logger: Node = null
var _hud: Label3D = null
var _hud_timer: float = 0.0
var _event_log: Array[String] = []
var _label_index: int = 0
var _capture_accum_sec: float = 0.0
var _sample_count: int = 0


func _ready() -> void:
	_ensure_xr_rig()
	_manager = get_tree().get_first_node_in_group("xr_manager")
	if _manager == null:
		_manager = XRManagerScript.new()
		_manager.name = "XRManager"
		_manager.add_to_group("xr_manager")
		_manager.set("auto_start_session", true)
		_manager.set("start_in_ar", false)
		add_child(_manager)
	_setup_modules()
	_connect_manager_signals()
	_build_hud()
	_push_log("Gesture Lab listo")


func _ensure_xr_rig() -> void:
	if get_tree().root.find_child("XROrigin3D", true, false) != null and get_tree().root.find_child("XRCamera3D", true, false) != null:
		return
	var origin := XROrigin3D.new()
	origin.name = "XROrigin3D"
	add_child(origin)
	var cam := XRCamera3D.new()
	cam.name = "XRCamera3D"
	cam.current = true
	origin.add_child(cam)


func _setup_modules() -> void:
	_recorder = RecorderScript.new()
	_recorder.name = "HandPoseRecorder"
	_recorder.set("pose_name", "lab_pose")
	if _recorder.has_signal("pose_captured"):
		_recorder.connect("pose_captured", Callable(self, "_on_pose_captured"))
	if _recorder.has_signal("capture_failed"):
		_recorder.connect("capture_failed", Callable(self, "_on_capture_failed"))
	add_child(_recorder)
	_logger = LoggerScript.new()
	_logger.name = "GestureDatasetLogger"
	_logger.set("output_path", "user://hand_gesture_lab.csv")
	_logger.set("pending_label", DATASET_LABELS[_label_index])
	add_child(_logger)


func _connect_manager_signals() -> void:
	if _manager == null:
		return
	var bindings: Array = [
		["hand_pose_changed", "_on_hand_pose_changed"],
		["hand_template_pose_changed", "_on_template_pose_changed"],
		["hand_body_pose_event", "_on_body_pose_event"],
		["microgesture_triggered", "_on_microgesture_triggered"],
		["trigger_changed", "_on_trigger_changed"],
		["grip_changed", "_on_grip_changed"],
	]
	for pair_var in bindings:
		var pair: Array = pair_var
		var sig: String = String(pair[0])
		var method: String = String(pair[1])
		if _manager.has_signal(sig):
			var cb := Callable(self, method)
			if not _manager.is_connected(sig, cb):
				_manager.connect(sig, cb)


func _build_hud() -> void:
	_hud = Label3D.new()
	_hud.name = "GestureLabHUD"
	_hud.font_size = 40
	_hud.pixel_size = 0.0007
	_hud.width = 1100.0
	_hud.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hud.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hud.no_depth_test = true
	_hud.modulate = Color(0.88, 0.96, 1.0, 1.0)
	_hud.outline_modulate = Color(0.02, 0.03, 0.08, 0.9)
	_hud.outline_size = 10
	_hud.text = "Gesture Lab"
	add_child(_hud)
	_update_hud()


func _hand_tag(hand: int) -> String:
	return "L" if hand == 0 else "R"


func _push_log(line: String) -> void:
	var stamp: String = Time.get_time_string_from_system()
	_event_log.append("%s  %s" % [stamp, line])
	while _event_log.size() > MAX_LOG_LINES:
		_event_log.remove_at(0)


func _on_hand_pose_changed(hand: int, pose_name: String, active: bool) -> void:
	_push_log("%s pose=%s active=%s" % [_hand_tag(hand), pose_name, str(active)])


func _on_template_pose_changed(hand: int, template_name: String, confidence: float) -> void:
	var shown: String = template_name if not template_name.is_empty() else "-"
	_push_log("%s template=%s (%.2f)" % [_hand_tag(hand), shown, confidence])


func _on_body_pose_event(hand: int, pose_name: String, phase: String, _info: Dictionary) -> void:
	if phase == "started" or phase == "ended":
		_push_log("%s body=%s %s" % [_hand_tag(hand), pose_name, phase])


func _on_microgesture_triggered(hand: int, event_name: String, _world_pos: Vector3) -> void:
	_push_log("%s micro=%s" % [_hand_tag(hand), event_name])


func _on_trigger_changed(hand: int, pressed: bool) -> void:
	if pressed:
		_push_log("%s trigger DOWN" % _hand_tag(hand))


func _on_grip_changed(hand: int, pressed: bool) -> void:
	if pressed:
		_push_log("%s grip DOWN" % _hand_tag(hand))


func _on_pose_captured(template: Variant) -> void:
	if template != null:
		_push_log("pose guardada: %s" % String(template.template_name))


func _on_capture_failed(hand_name: String) -> void:
	_push_log("captura fallida (%s)" % hand_name)


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if not (event is InputEventKey):
		return
	var key_event: InputEventKey = event
	if not key_event.pressed or key_event.echo:
		return
	var keycode: int = key_event.keycode
	if keycode >= KEY_1 and keycode <= KEY_6:
		_label_index = clampi(keycode - KEY_1, 0, DATASET_LABELS.size() - 1)
		if _logger != null:
			_logger.set("pending_label", DATASET_LABELS[_label_index])
		_push_log("label=%s" % DATASET_LABELS[_label_index])
	elif keycode == KEY_C:
		_toggle_dataset_recording()
	elif keycode == KEY_X:
		_clear_dataset()
	elif keycode == KEY_F:
		_capture_templates()
	elif keycode == KEY_Q:
		get_tree().quit()


func _toggle_dataset_recording() -> void:
	if _logger == null:
		return
	if bool(_logger.call("is_recording")):
		_logger.call("stop_recording")
		_push_log("dataset: OFF (%d muestras) -> %s" % [_sample_count, String(_logger.get("output_path"))])
	else:
		_capture_accum_sec = 0.0
		_sample_count = 0
		_logger.call("begin_recording")
		_push_log("dataset: REC label=%s" % DATASET_LABELS[_label_index])


func _clear_dataset() -> void:
	if _logger == null:
		return
	if bool(_logger.call("is_recording")):
		_logger.call("stop_recording")
	_logger.call("clear_dataset")
	_sample_count = 0
	_capture_accum_sec = 0.0
	_push_log("dataset limpio")


func _pick_hand_tracker() -> XRHandTracker:
	var left_var: Variant = XRServer.get_tracker("/user/hand_tracker/left")
	if left_var is XRHandTracker:
		var left_tracker: XRHandTracker = left_var
		if left_tracker.has_tracking_data:
			return left_tracker
	var right_var: Variant = XRServer.get_tracker("/user/hand_tracker/right")
	if right_var is XRHandTracker:
		var right_tracker: XRHandTracker = right_var
		if right_tracker.has_tracking_data:
			return right_tracker
	return null


func _capture_dataset_sample() -> void:
	if _logger == null or not bool(_logger.call("is_recording")):
		return
	var tracker: XRHandTracker = _pick_hand_tracker()
	if tracker == null:
		return
	var joints: Array[Vector3] = []
	joints.resize(JOINT_COUNT)
	for i in range(JOINT_COUNT):
		joints[i] = tracker.get_hand_joint_transform(i).origin
	var span: float = HandGeometryScript.compute_palm_span(joints)
	if not is_finite(span) or span <= 0.01:
		span = 0.088
	var label: String = String(_logger.get("pending_label"))
	if bool(_logger.call("capture_from_joints", joints, span, label)):
		_sample_count += 1


func _capture_templates() -> void:
	if _recorder == null:
		return
	var left_t: Variant = _recorder.call("capture_hand_from_tracker", "left", "lab_pose_l", false)
	var right_t: Variant = _recorder.call("capture_hand_from_tracker", "right", "lab_pose_r", false)
	if left_t == null and right_t == null:
		_push_log("sin manos rastreadas para capturar")
		return
	_recorder.call("save_library")
	_push_log("poses guardadas en %s" % String(_recorder.get("library_path")))


func _process(delta: float) -> void:
	if _logger != null and bool(_logger.call("is_recording")):
		_capture_accum_sec += delta
		if _capture_accum_sec >= DATASET_CAPTURE_INTERVAL_SEC:
			# Drop excess time so frame hitches never duplicate the same frame.
			_capture_accum_sec = 0.0
			_capture_dataset_sample()
	if _hud == null:
		return
	_hud_timer += delta
	if _hud_timer >= HUD_REFRESH_SEC:
		_hud_timer = 0.0
		_update_hud()
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null:
		_hud.global_position = cam.global_transform * Vector3(0.0, 0.20, -1.35)


func _format_body_poses(hand: int) -> String:
	if _manager == null or not _manager.has_method("get_last_body_poses"):
		return "-"
	var arr_var: Variant = _manager.call("get_last_body_poses", hand)
	if not (arr_var is Array):
		return "-"
	var active_names: PackedStringArray = PackedStringArray()
	for ev_var in arr_var:
		if ev_var is Dictionary:
			var ev: Dictionary = ev_var
			if bool(ev.get("active", false)):
				active_names.append(String(ev.get("name", "?")))
	return "-" if active_names.is_empty() else ", ".join(active_names)


func _update_hud() -> void:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("GESTURE LAB   [1-6] etiqueta  [C] grabar dataset  [X] limpiar  [F] guardar pose  [Q] salir")
	if _manager != null:
		for hand in [0, 1]:
			var tag: String = _hand_tag(hand)
			var pose_name: String = "?"
			if _manager.has_method("get_hand_pose_name"):
				pose_name = String(_manager.call("get_hand_pose_name", hand))
			var template_name: String = "-"
			var template_conf: float = 0.0
			if _manager.has_method("get_template_pose_name"):
				template_name = String(_manager.call("get_template_pose_name", hand))
			if _manager.has_method("get_template_pose_confidence"):
				template_conf = float(_manager.call("get_template_pose_confidence", hand))
			var shown_template: String = template_name if not template_name.is_empty() else "-"
			lines.append("%s  pose=%s  template=%s (%.2f)  body=%s" % [tag, pose_name, shown_template, template_conf, _format_body_poses(hand)])
	else:
		lines.append("XRManager no disponible")
	var label_now: String = DATASET_LABELS[_label_index]
	var recording: bool = false
	if _logger != null:
		label_now = String(_logger.get("pending_label"))
		recording = bool(_logger.call("is_recording"))
	lines.append("dataset=%s%s  label=%s  poses=%s" % ["REC" if recording else "off", (" (%d)" % _sample_count) if recording else "", label_now, String(_recorder.get("library_path")) if _recorder != null else "-"])
	lines.append("--- eventos ---")
	for i in range(maxi(0, _event_log.size() - 6), _event_log.size()):
		lines.append(_event_log[i])
	_hud.text = "\n".join(lines)
