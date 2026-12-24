class_name XRWebcamHandBridge
extends Node
## Desktop webcam -> hand input bridge (rehearse gestures without the headset).
##
## Listens for UDP JSON datagrams from tools/hand_webcam_bridge/webcam_sender.py
## carrying 26 hand joints in Godot camera-local space, runs them through the
## same XRHandPoseEngine used on PICO, and feeds the result into XRManager's
## desktop test-override layer (pinch/grip/aim/grab_point/pointing/index_tip).
## PICO 4 Ultra in standalone keeps using native OpenXR hand tracking; this node
## stays inactive on Android/iOS.

const PoseEngineScript := preload("res://scripts/xr/hand_pose_engine.gd")
const HandGeometryScript := preload("res://scripts/xr/hand_geometry.gd")
const JOINT_COUNT := 26
const DEFAULT_UDP_PORT := 42424
const HOLD_TIMEOUT_MS := 650

@export var enabled: bool = true
@export var udp_port: int = DEFAULT_UDP_PORT
@export var listen_host: String = "127.0.0.1"

var _udp: PacketPeerUDP = null
var _listening: bool = false
var _manager: Node = null
var _engines: Array = []
var _valid_flags: PackedInt64Array = PackedInt64Array()
var _overrides: Array[Dictionary] = [{}, {}]
var _last_seen_ms: Array[int] = [-100000, -100000]
var _owned: Array[bool] = [false, false]


func _ready() -> void:
	var os_name: String = OS.get_name()
	if not enabled or (os_name != "Windows" and os_name != "macOS" and os_name != "Linux"):
		set_process(false)
		return
	_engines = [PoseEngineScript.new(), PoseEngineScript.new()]
	_valid_flags.resize(JOINT_COUNT)
	var pos_mask: int = XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID | XRHandTracker.HAND_JOINT_FLAG_POSITION_TRACKED
	for i in range(JOINT_COUNT):
		_valid_flags[i] = pos_mask
	_udp = PacketPeerUDP.new()
	var err: Error = _udp.bind(udp_port, listen_host)
	_listening = err == OK
	set_process(_listening)
	if not _listening:
		print("[WebcamHandBridge] UDP %s:%d no disponible (err %d); bridge inactivo" % [listen_host, udp_port, err])


func _exit_tree() -> void:
	_release_owned_overrides()
	if _udp != null:
		_udp.close()
		_udp = null
	_listening = false


func is_listening() -> bool:
	return _listening


func _camera_xf() -> Transform3D:
	if not is_inside_tree():
		return Transform3D.IDENTITY
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam != null:
		return cam.global_transform
	return Transform3D.IDENTITY


func _process(_delta: float) -> void:
	if not _listening or not enabled or _udp == null:
		return
	if _manager == null or not is_instance_valid(_manager):
		_manager = get_tree().get_first_node_in_group("xr_manager")
	if _manager == null:
		return
	while _udp.get_available_packet_count() > 0:
		var bytes: PackedByteArray = _udp.get_packet()
		ingest_packet(bytes)
	_push_overrides()


## Parses one UDP datagram (JSON object for one hand or {"hands": [...]}).
func ingest_packet(bytes: PackedByteArray) -> int:
	if bytes.is_empty():
		return 0
	var text: String = bytes.get_string_from_utf8()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return 0
	return ingest_payload(parsed as Dictionary, _camera_xf())


## Converts an already parsed payload into per-hand override dictionaries.
func ingest_payload(payload: Dictionary, camera_xf: Transform3D = Transform3D.IDENTITY) -> int:
	var updated: int = 0
	if payload.has("hands") and payload["hands"] is Array:
		for entry_var in (payload["hands"] as Array):
			if entry_var is Dictionary:
				updated += _ingest_hand_entry(entry_var as Dictionary, camera_xf)
	else:
		updated += _ingest_hand_entry(payload, camera_xf)
	return updated


func _ingest_hand_entry(entry: Dictionary, camera_xf: Transform3D) -> int:
	var hand_label: String = String(entry.get("handedness", entry.get("hand", "right"))).strip_edges().to_lower()
	var hand: int = 0 if hand_label.begins_with("l") else 1
	var joints_var: Variant = entry.get("joints", null)
	if not (joints_var is Array) or (joints_var as Array).size() != JOINT_COUNT:
		return 0
	var joints_world: Array[Vector3] = []
	joints_world.resize(JOINT_COUNT)
	var joints_local: Array = joints_var as Array
	for i in range(JOINT_COUNT):
		var jv: Variant = joints_local[i]
		var local_p := Vector3.ZERO
		if jv is Array and (jv as Array).size() >= 3:
			var arr: Array = jv as Array
			local_p = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
		elif jv is Dictionary:
			var d: Dictionary = jv as Dictionary
			local_p = Vector3(float(d.get("x", 0.0)), float(d.get("y", 0.0)), float(d.get("z", 0.0)))
		else:
			return 0
		if not local_p.is_finite():
			return 0
		joints_world[i] = camera_xf * local_p
	_update_hand_override(hand, joints_world, camera_xf)
	return 1


func _update_hand_override(hand: int, joints_world: Array[Vector3], camera_xf: Transform3D) -> void:
	if _engines.is_empty():
		return
	var engine: Variant = _engines[hand]
	var res: Dictionary = engine.call("update_hand", hand, joints_world, camera_xf.origin, 0.016, PackedFloat32Array(), _valid_flags)
	var aim: Dictionary = HandGeometryScript.compute_index_pointing_ray(joints_world)
	var aim_valid: bool = bool(aim.get("valid", false))
	var index_tip: Vector3 = joints_world[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP]
	var grab_point: Vector3 = res.get("grab_point", joints_world[XRHandTracker.HAND_JOINT_PALM]) as Vector3
	if not grab_point.is_finite() or grab_point == Vector3.ZERO:
		grab_point = index_tip
	var pointing: bool = bool(res.get("is_point_poke", false)) or float(res.get("index_curl", 1.0)) < 0.34
	var ov: Dictionary = {
		"active": true,
		"mode": "bare_hand",
		"has_valid_aim": aim_valid,
		"pinch": bool(res.get("trigger", false)),
		"grip": bool(res.get("grip", false)),
		"pointing": pointing,
		"pointer_armed": true,
		"index_tip": index_tip,
		"grab_point": grab_point,
		"palm_normal": res.get("palm_normal", Vector3.UP) as Vector3,
	}
	if aim_valid:
		ov["aim_origin"] = aim.get("origin", index_tip) as Vector3
		ov["aim_direction"] = aim.get("direction", Vector3.FORWARD) as Vector3
	_overrides[hand] = ov
	_last_seen_ms[hand] = Time.get_ticks_msec()
	_owned[hand] = true


func _push_overrides() -> void:
	if _manager == null or not _manager.has_method("set_test_override"):
		return
	var now_ms: int = Time.get_ticks_msec()
	for hand: int in [0, 1]:
		var ov: Dictionary = _overrides[hand]
		if ov.is_empty():
			continue
		if now_ms - _last_seen_ms[hand] <= HOLD_TIMEOUT_MS:
			_manager.call("set_test_override", hand, ov)
		else:
			_overrides[hand] = {}
			_manager.call("set_test_override", hand, {
				"active": false,
				"pinch": false,
				"grip": false,
				"pointing": false,
				"pointer_armed": false,
				"has_valid_aim": false,
			})


func _release_owned_overrides() -> void:
	if _manager == null or not is_instance_valid(_manager) or not _manager.has_method("set_test_override"):
		return
	for hand: int in [0, 1]:
		if _owned[hand]:
			_manager.call("set_test_override", hand, {
				"active": false,
				"pinch": false,
				"grip": false,
				"pointing": false,
				"pointer_armed": false,
				"has_valid_aim": false,
			})
		_owned[hand] = false
		_overrides[hand] = {}


func get_override(hand: int) -> Dictionary:
	if hand < 0 or hand > 1:
		return {}
	return (_overrides[hand] as Dictionary).duplicate(true)


func get_last_seen_age_sec(hand: int) -> float:
	if hand < 0 or hand > 1:
		return INF
	if _last_seen_ms[hand] <= 0:
		return INF
	return float(Time.get_ticks_msec() - _last_seen_ms[hand]) * 0.001
