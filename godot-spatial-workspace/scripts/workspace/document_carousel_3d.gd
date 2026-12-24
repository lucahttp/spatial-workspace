extends "res://scripts/ui/spatial_volume_root.gd"
## Document carousel: a cylindrical arrangement of reference cards with
## visionOS-style bottom GrabBar movement, prev/next navigation, magnetic snap
## and drop-zones (Archive/Trash).
##
## Interaction model:
## - Pinch or grip the bottom GrabBar pill to move the whole gallery in 6DoF.
## - Click the frosted CloseOrb to hide the gallery.
## - Tap/pinch a card to emit card_selected (never drags by accident).
## - Pull a card out to Archive/Trash with an explicit grip or a direct hand
##   grab within 0.10 m moved past 0.055 m.

signal card_moved(card_id: String)
signal card_added(card_id: String)
signal card_removed(card_id: String)
signal card_selected(card_id: String, title: String, badge: String, summary: String)
signal add_card_requested()
signal gallery_closed()

const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const PicoErgonomicsScript := preload("res://scripts/ui/pico_ergonomics.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")

## PICO comfort defaults. The old 0.42 m ring with a 0.38 rad step put cards in
## the 0.5-0.8 m near-field reading band and swung neighbours ~21.8 deg per
## step. 0.78 m (front card ~1.2 m from the eye) plus a 0.28 rad (~16 deg) step
## keeps the ring at a readable distance and even a 7-card ring inside the
## primary +/-33.5 deg cone. Both stay runtime-configurable through the exported
## properties below.
const CARD_RADIUS := 0.78
const CARD_ANGLE_STEP := 0.28
const CARD_WIDTH := 0.19
const CARD_HEIGHT := 0.24
## Main-scene placement of the carousel hub in front of the viewer.
const CARD_HUB_DISTANCE := 0.42
const ADD_BUTTON_DISTANCE := 0.38
const RAY_LENGTH := 10.0
const PINCH_DRAG_THRESHOLD := 0.022
const GRAB_BAR_DEADZONE := 0.022
const DIRECT_CARD_GRAB_RADIUS := 0.10
const DIRECT_CARD_PULL_DEADZONE := 0.055

const CARD_GLASS_COLOR := Color(0.0902, 0.0745, 0.1137, 0.94) # SURFACE_CARD @ 0.94
const CARD_BORDER_COLOR := Color(0.9490, 0.9412, 0.9608, 0.14) # BORDER_SPECULAR
const CARD_TITLE_COLOR := Color(0.9490, 0.9412, 0.9608, 1.0) # TEXT_PRIMARY
const CARD_BADGE_COLOR := Color(0.6039, 0.5804, 0.6510, 1.0) # TEXT_MUTED_AA
const NAV_GLASS_COLOR := Color(0.1490, 0.1333, 0.1647, 0.90) # SURFACE_MENU @ 0.90
const NAV_TEXT_COLOR := Color(0.9490, 0.9412, 0.9608, 0.94)
const GRAB_BAR_COLOR_IDLE := Color(0.9490, 0.9412, 0.9608, 0.56)
const GRAB_BAR_COLOR_HOVER := Color(0.9490, 0.9412, 0.9608, 0.90)
const GRAB_BAR_COLOR_DRAG := Color(0.9412, 0.9412, 0.9412, 1.0)
const CLOSE_ORB_COLOR_IDLE := Color(0.1490, 0.1333, 0.1647, 0.86)
const CLOSE_ORB_COLOR_HOVER := Color(1.0, 0.1882, 0.2824, 0.96)
const GRAB_BAR_POSITION := Vector3(0.0, -0.17, 0.02)
const GRAB_BAR_WIDTH := 0.24
const CLOSE_ORB_OFFSET := Vector3(-0.15, 0.0, 0.0)

const DEFAULT_CARDS := [
	{
		"id": "sensores-pico",
		"title": "Sensores PICO 4 Ultra",
		"badge": "HARDWARE",
		"summary": "Cámaras RGB estéreo L+R, tracking de 26 joints por mano, cuerpo 24 joints y malla XR_BD_spatial_mesh.",
	},
	{
		"id": "guia-gestos",
		"title": "Guía de Gestos XR",
		"badge": "GESTOS",
		"summary": "Barra inferior para mover ventanas y orbe. Dos manos para escalar/rotar. Manos bajas en reposo silencian microgestos.",
	},
	{
		"id": "mapa-entorno",
		"title": "Mapa 3D del Entorno",
		"badge": "ENTORNO",
		"summary": "Escaneo rápido de la habitación, oclusión MR, exportación PLY y anclaje magnético a paredes y mesas.",
	},
	{
		"id": "arquitectura-espacial",
		"title": "Arquitectura Espacial",
		"badge": "SISTEMA",
		"summary": "GPT Live por voz, Revolver 429 con tope diario, artefactos MCP movibles y registro 3D unificado.",
	},
]

@export var pads_path: NodePath
## Ring geometry (see CARD_RADIUS / CARD_ANGLE_STEP for the PICO defaults).
@export var card_radius: float = CARD_RADIUS
@export var card_angle_step: float = CARD_ANGLE_STEP
## Local override for users/tests that want reduced motion even when the
## global VisionOSMotion.reduced_motion switch is off.
@export var reduced_motion_override := false

@onready var _cards_root: Node3D = %Cards
@onready var _add_button: Node3D = %AddButton

var _xr: XRManagerScript
var _pads: Node3D
var _cards: Array[Node3D] = []
var _card_data: Array[Dictionary] = []
var _next_id := 0
var _project_mode := false

# Navigation
var _offset_index := 0.0
var _target_offset := 0.0
var _prev_btn: Node3D
var _next_btn: Node3D

# visionOS bottom GrabBar + CloseOrb
var _grab_bar_root: Node3D
var _grab_bar_mesh: MeshInstance3D
var _grab_bar_mat: StandardMaterial3D
var _grab_bar_area: Area3D
var _close_orb_mesh: MeshInstance3D
var _close_orb_mat: StandardMaterial3D
var _close_orb_area: Area3D
var _grab_bar_hovered := false
var _close_orb_hovered := false
var _close_consumed: Array[bool] = [false, false]

# Drag state
var _dragging_card: Node3D = null
var _dragging_group := false
var _drag_hand := -1
var _drag_depth := 0.0
var _drag_offset := Vector3.ZERO
var _direct_grab := false
var _drag_via_pinch := false
var _drag_unlocked := false
var _drag_start_point := Vector3.ZERO
var _trigger_consumed: Array[bool] = [false, false]

# Bare-hand click-vs-drag disambiguation
var _pending_pinch_hand := -1
var _pending_pinch_card: Node3D = null
var _pending_pinch_group := false
var _pending_pinch_start_pos := Vector3.ZERO
var _pending_pinch_hit_pos := Vector3.ZERO
var _pending_pinch_direct := false
var _pending_pinch_depth := 0.0


func _ready() -> void:
	_xr = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	_pads = get_node_or_null(pads_path) as Node3D
	_setup_nav_buttons()
	_setup_grab_bar()
	for data in DEFAULT_CARDS:
		_add_card(data["id"], data["title"], data["badge"], data["summary"])
	_layout_cards()
	_sync_colliders_enabled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_colliders_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			_cancel_all_drag_state()


func _set_area_enabled(area: Area3D, active: bool) -> void:
	if area == null or not is_instance_valid(area):
		return
	area.collision_layer = 2 if active else 0
	area.monitorable = active


func _sync_colliders_enabled() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	for btn in [_prev_btn, _next_btn]:
		if btn != null and is_instance_valid(btn):
			_set_area_enabled(btn.get_node_or_null("Collider") as Area3D, active)
	for card in _cards:
		if card != null and is_instance_valid(card):
			_set_area_enabled(card.get_node_or_null("Collider") as Area3D, active)
	if _add_button != null and is_instance_valid(_add_button):
		_set_area_enabled(_add_button.get_node_or_null("AddCollider") as Area3D, active and _add_button.visible)
	_set_area_enabled(_grab_bar_area, active)
	_set_area_enabled(_close_orb_area, active)
	# The invisible hub area must never steal grabs from the carousel.
	_set_area_enabled(get_node_or_null("Hub") as Area3D, false)


func _cancel_all_drag_state() -> void:
	if _xr != null and _drag_hand >= 0:
		if _drag_via_pinch:
			_xr.release_pinch(_drag_hand, self)
		else:
			_xr.release_grip(_drag_hand, self)
	_dragging_card = null
	_dragging_group = false
	_direct_grab = false
	_drag_via_pinch = false
	_drag_unlocked = false
	_drag_hand = -1
	_clear_pending_pinch()
	_update_grab_bar_visuals()


func _clear_pending_pinch() -> void:
	_pending_pinch_hand = -1
	_pending_pinch_card = null
	_pending_pinch_group = false
	_pending_pinch_start_pos = Vector3.ZERO
	_pending_pinch_hit_pos = Vector3.ZERO
	_pending_pinch_direct = false
	_pending_pinch_depth = 0.0


func _is_hand_over_ui_surface(hand: int) -> bool:
	if _xr != null and _xr.has_method("is_hand_over_ui_surface"):
		return bool(_xr.call("is_hand_over_ui_surface", hand))
	return false


func _is_blocked_by_ui_surface(hand: int) -> bool:
	if not _is_hand_over_ui_surface(hand):
		return false
	if _xr != null and _xr.has_method("get_hovered_collider_node"):
		var hovered: Variant = _xr.call("get_hovered_collider_node", hand)
		if hovered != null:
			if hovered == _grab_bar_area or hovered == _close_orb_area:
				return false
			for card in _cards:
				if is_instance_valid(card) and hovered == card.get_node_or_null("Collider"):
					return false
	return true


func _setup_nav_buttons() -> void:
	_prev_btn = _build_nav_button("<", Vector3(-0.48, 0, -0.36), -1.0)
	_next_btn = _build_nav_button(">", Vector3(0.48, 0, -0.36), 1.0)
	add_child(_prev_btn)
	add_child(_next_btn)


func _build_nav_button(label_str: String, pos: Vector3, _dir: float) -> Node3D:
	var btn := Node3D.new()
	btn.name = "NavBtn_" + label_str
	btn.position = pos

	var surface := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.045, 0.045)
	surface.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.albedo_color = NAV_GLASS_COLOR
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.material_override = mat
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	btn.add_child(surface)

	var label := Label3D.new()
	label.text = label_str
	label.font_size = 32
	label.pixel_size = 0.0004
	label.position = Vector3(0, 0, 0.002)
	label.modulate = NAV_TEXT_COLOR
	btn.add_child(label)

	var col := Area3D.new()
	col.name = "Collider"
	col.collision_layer = 2
	col.collision_mask = 0
	col.monitorable = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.05, 0.05, 0.02)
	shape.shape = box
	col.add_child(shape)
	btn.add_child(col)

	return btn


# --- visionOS GrabBar + CloseOrb -------------------------------------------

func _setup_grab_bar() -> void:
	var existing := get_node_or_null("GrabBar") as Node3D
	if existing != null:
		existing.queue_free()
	var chrome := get_surface_chrome()
	chrome.attach(self, GRAB_BAR_POSITION, GRAB_BAR_WIDTH, GRAB_BAR_WIDTH + 0.02, true, 0.007, 0.030)
	_grab_bar_root = chrome.root
	_grab_bar_root.name = "GrabBar"
	_grab_bar_mesh = chrome.grab_bar_mesh
	_grab_bar_mat = chrome.grab_bar_mat
	_grab_bar_area = chrome.grab_bar_area
	_close_orb_mesh = chrome.close_orb_mesh
	_close_orb_mat = chrome.close_orb_mat
	_close_orb_area = chrome.close_orb_area
	_update_grab_bar_visuals()


func _make_unshaded_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	return mat


func _update_grab_bar_visuals() -> void:
	get_surface_chrome().apply_visuals(_dragging_group)


func _update_grab_bar_and_close() -> bool:
	var state: Dictionary = get_surface_chrome().update_interaction(_xr, self, _dragging_group, false)
	_grab_bar_hovered = bool(state.get("hovered_bar", false))
	_close_orb_hovered = bool(state.get("hovered_close", false))
	if bool(state.get("close_requested", false)):
		_close_gallery()
		return true
	return false


func _close_gallery() -> void:
	_cancel_all_drag_state()
	if _close_orb_mesh != null and is_instance_valid(_close_orb_mesh):
		SpatialAudioScript.play_click(get_tree(), _close_orb_mesh.global_position)
	elif is_inside_tree():
		SpatialAudioScript.play_click(get_tree(), global_position)
	visible = false
	_sync_colliders_enabled()
	gallery_closed.emit()


func _hit_on_grab_bar(hand: int) -> Dictionary:
	var hit: Dictionary = get_surface_chrome().hit_grab_bar(_xr, hand, self, false, 0.010, 0.032, 0.048)
	if not hit.is_empty():
		hit["group"] = true
	return hit


func _hit_on_close_orb(hand: int) -> bool:
	return get_surface_chrome().hit_close_orb(_xr, hand, self)


# --- Cards -----------------------------------------------------------------

func _add_card(card_id: String, title: String, badge: String, summary: String) -> Node3D:
	var card := _build_card(card_id, title, badge, summary)
	_cards_root.add_child(card)
	_cards.append(card)
	_card_data.append({
		"id": card_id,
		"title": title,
		"badge": badge,
		"summary": summary,
	})
	_sync_colliders_enabled()
	return card


func _build_card(_card_id: String, title: String, badge: String, _summary: String) -> Node3D:
	var card := Node3D.new()
	card.name = "Card_%s" % _card_id

	var border := MeshInstance3D.new()
	border.name = "Border"
	var border_mesh := QuadMesh.new()
	border_mesh.size = Vector2(CARD_WIDTH + 0.008, CARD_HEIGHT + 0.008)
	border.mesh = border_mesh
	border.position = Vector3(0.0, 0.0, -0.001)
	var border_mat := _make_unshaded_mat(CARD_BORDER_COLOR)
	border.material_override = border_mat
	border.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.add_child(border)

	var surface := MeshInstance3D.new()
	surface.mesh = QuadMesh.new()
	(surface.mesh as QuadMesh).size = Vector2(CARD_WIDTH, CARD_HEIGHT)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = CARD_GLASS_COLOR
	surface.material_override = material
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	card.add_child(surface)

	var title_label := Label3D.new()
	title_label.text = title
	title_label.font_size = 40
	title_label.pixel_size = 0.00042
	title_label.width = 320
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.position = Vector3(0, 0.045, 0.002)
	title_label.modulate = CARD_TITLE_COLOR
	card.add_child(title_label)

	var badge_label := Label3D.new()
	badge_label.text = badge
	badge_label.font_size = 26
	badge_label.pixel_size = 0.00042
	badge_label.position = Vector3(0, -0.082, 0.002)
	badge_label.modulate = CARD_BADGE_COLOR
	card.add_child(badge_label)

	var collider := Area3D.new()
	collider.name = "Collider"
	collider.collision_layer = 2
	collider.collision_mask = 0
	collider.monitorable = true
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(CARD_WIDTH, CARD_HEIGHT, 0.02)
	shape.shape = box
	collider.add_child(shape)
	card.add_child(collider)

	return card


func _layout_cards() -> void:
	var count := _cards.size()
	if count == 0:
		return
	var mid := (count - 1) * 0.5
	for index in count:
		var card := _cards[index]
		if card == _dragging_card:
			continue
		var angle := (float(index) - mid + _offset_index) * card_angle_step
		var target_pos := Vector3(sin(angle) * card_radius, 0.0, -cos(angle) * card_radius)
		card.position = target_pos
		card.rotation = Vector3(0, angle, 0)


func _process(delta: float) -> void:
	if _xr == null:
		return
	if not is_visible_in_tree():
		_cancel_all_drag_state()
		return
	_update_add_button()
	if _update_grab_bar_and_close():
		return
	_check_add_button()
	_check_nav_buttons()
	_process_active_drag(delta)
	_process_pending_pinch()
	_process_new_grabs()

	# Smooth navigation scroll lerp (snaps instantly under reduced motion)
	_offset_index = compute_motion_offset(_offset_index, _target_offset, delta)

	# Smooth magnetic snapping for resting cards
	var count := _cards.size()
	var mid := (count - 1) * 0.5
	var weight := compute_card_lerp_weight(delta)
	for index in range(count):
		var card := _cards[index]
		if card == _dragging_card:
			continue
		var angle := (float(index) - mid + _offset_index) * card_angle_step
		var target_pos := Vector3(sin(angle) * card_radius, 0.0, -cos(angle) * card_radius)
		card.position = card.position.lerp(target_pos, weight)
		card.rotation.y = lerpf(card.rotation.y, angle, weight)


func _process_active_drag(delta: float) -> void:
	if _dragging_card == null and not _dragging_group:
		return
	var holding: bool = _xr.is_trigger_pressed(_drag_hand) if _drag_via_pinch else _xr.is_grip_pressed(_drag_hand)
	if not holding:
		if _drag_via_pinch:
			_xr.release_pinch(_drag_hand, self)
		else:
			_xr.release_grip(_drag_hand, self)
		if _dragging_card != null:
			_end_card_drag()
		_dragging_card = null
		_dragging_group = false
		_direct_grab = false
		_drag_via_pinch = false
		_drag_unlocked = false
		_drag_hand = -1
		_update_grab_bar_visuals()
		return
	_update_drag(_drag_hand, delta)


func _process_pending_pinch() -> void:
	if _dragging_card != null or _dragging_group or _pending_pinch_hand < 0:
		return
	var h: int = _pending_pinch_hand
	if not _xr.is_trigger_pressed(h):
		_trigger_consumed[h] = false
		var card: Node3D = _pending_pinch_card
		var was_group: bool = _pending_pinch_group
		_clear_pending_pinch()
		if not was_group and card != null and is_instance_valid(card):
			_emit_card_selection(card)
		return
	var cur_pt: Vector3 = _current_hand_or_ray_point(h, _pending_pinch_direct, _pending_pinch_depth)
	if _pending_pinch_group:
		if cur_pt.distance_to(_pending_pinch_start_pos) >= GRAB_BAR_DEADZONE and _xr.can_claim_pinch(h, self):
			if _xr.claim_pinch(h, self):
				var bar_hit := {
					"position": _pending_pinch_hit_pos,
					"direct": _pending_pinch_direct,
					"group": true,
					"unlocked": true,
				}
				_clear_pending_pinch()
				_begin_drag(h, bar_hit, true)
	elif _pending_pinch_direct and _pending_pinch_card != null and is_instance_valid(_pending_pinch_card):
		if _is_blocked_by_ui_surface(h):
			return
		if cur_pt.distance_to(_pending_pinch_start_pos) >= DIRECT_CARD_PULL_DEADZONE and _xr.can_claim_pinch(h, self):
			if _xr.claim_pinch(h, self):
				var card_hit := {
					"card": _pending_pinch_card,
					"position": _pending_pinch_hit_pos,
					"direct": true,
					"group": false,
					"unlocked": true,
				}
				_clear_pending_pinch()
				_begin_drag(h, card_hit, true)


func _process_new_grabs() -> void:
	if _dragging_card != null or _dragging_group:
		return
	for hand: int in [0, 1]:
		if not _xr.is_trigger_pressed(hand):
			_trigger_consumed[hand] = false
	# Explicit grip: GrabBar moves the whole gallery, grip on a card pulls it out.
	for hand: int in [0, 1]:
		if _xr.has_method("has_valid_aim") and not bool(_xr.call("has_valid_aim", hand)):
			continue
		if _xr.can_claim_grip_press(hand, self):
			var bar_hit := _hit_on_grab_bar(hand)
			if not bar_hit.is_empty() and _xr.claim_grip(hand, self):
				_begin_drag(hand, bar_hit, false)
				return
			if _is_blocked_by_ui_surface(hand):
				continue
			var card_hit := _near_card_under_hand(hand, DIRECT_CARD_GRAB_RADIUS)
			if card_hit.is_empty():
				card_hit = _hit_card_under_ray(hand)
			if not card_hit.is_empty() and _xr.claim_grip(hand, self):
				_clear_pending_pinch()
				_begin_drag(hand, card_hit, false)
				return
	# Trigger/pinch: bar starts group drag, card click selects, direct card pull needs 5.5 cm.
	for hand: int in [0, 1]:
		if _xr.has_method("has_valid_aim") and not bool(_xr.call("has_valid_aim", hand)):
			continue
		if not _xr.is_trigger_just_pressed(hand):
			continue
		if _trigger_consumed[hand]:
			continue
		if _xr.is_using_bare_hand(hand):
			if not _xr.can_claim_pinch_press(hand, self):
				continue
			var bar_hit := _hit_on_grab_bar(hand)
			if not bar_hit.is_empty():
				_pending_pinch_hand = hand
				_pending_pinch_group = true
				_pending_pinch_card = null
				_pending_pinch_direct = bool(bar_hit.get("direct", false))
				_pending_pinch_hit_pos = bar_hit["position"] as Vector3
				_pending_pinch_depth = 0.0 if _pending_pinch_direct else maxf(_xr.get_aim_origin(hand).distance_to(_pending_pinch_hit_pos), 0.12)
				_pending_pinch_start_pos = _current_hand_or_ray_point(hand, _pending_pinch_direct, _pending_pinch_depth)
				return
			# Selecting a card is a pointer click: needs the pointing gesture first.
			if _xr.has_method("is_hand_pointer_armed") and not bool(_xr.call("is_hand_pointer_armed", hand)):
				continue
			var card_hit := _hit_card_under_ray(hand)
			if not card_hit.is_empty():
				_pending_pinch_hand = hand
				_pending_pinch_group = false
				_pending_pinch_card = card_hit.get("card") as Node3D
				_pending_pinch_direct = bool(card_hit.get("direct", false))
				_pending_pinch_hit_pos = card_hit["position"] as Vector3
				_pending_pinch_depth = 0.0 if _pending_pinch_direct else maxf(_xr.get_aim_origin(hand).distance_to(_pending_pinch_hit_pos), 0.12)
				_pending_pinch_start_pos = _current_hand_or_ray_point(hand, _pending_pinch_direct, _pending_pinch_depth)
				return
		else:
			var card_hit := _hit_card_under_ray(hand)
			if not card_hit.is_empty():
				_trigger_consumed[hand] = true
				_emit_card_selection(card_hit["card"] as Node3D)
				return


func _check_nav_buttons() -> void:
	for hand: int in [0, 1]:
		var armed: bool = true
		if _xr.is_using_bare_hand(hand) and _xr.has_method("is_hand_pointer_armed"):
			armed = bool(_xr.call("is_hand_pointer_armed", hand))
		if armed and _xr.is_trigger_just_pressed(hand):
			if not _trigger_consumed[hand]:
				var origin := _xr.get_aim_origin(hand)
				var dir := _xr.get_aim_direction(hand)
				if dir != Vector3.ZERO:
					var hit := _raycast(origin, origin + dir * RAY_LENGTH)
					if not hit.is_empty():
						var col: Object = hit.get("collider")
						if _prev_btn != null and _prev_btn.get_node_or_null("Collider") == col:
							_trigger_consumed[hand] = true
							_target_offset += 1.0
							SpatialAudioScript.play_click(get_tree(), _prev_btn.global_position)
							return
						elif _next_btn != null and _next_btn.get_node_or_null("Collider") == col:
							_trigger_consumed[hand] = true
							_target_offset -= 1.0
							SpatialAudioScript.play_click(get_tree(), _next_btn.global_position)
							return
		elif not _xr.is_trigger_pressed(hand):
			_trigger_consumed[hand] = false


func _current_hand_or_ray_point(hand: int, direct: bool, depth: float) -> Vector3:
	if direct and _xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	var origin := _xr.get_aim_origin(hand)
	var dir := _xr.get_aim_direction(hand)
	if dir.length_squared() > 0.0001:
		return origin + dir.normalized() * depth
	return origin


func _emit_card_selection(card: Node3D) -> void:
	if card == null or not is_instance_valid(card):
		return
	var raw_id: String = card.name.trim_prefix("Card_")
	for data in _card_data:
		if data["id"] == raw_id:
			card_selected.emit(data["id"], data["title"], data["badge"], data["summary"])
			SpatialAudioScript.play_chime(get_tree(), card.global_position)
			return


func _begin_drag(hand: int, hit: Dictionary, via_pinch: bool) -> void:
	if hit.is_empty():
		return
	_drag_hand = hand
	_drag_via_pinch = via_pinch
	_direct_grab = bool(hit.get("direct", false))
	_drag_unlocked = bool(hit.get("unlocked", false))
	var card: Node3D = hit.get("card", null) as Node3D
	var pos: Vector3 = hit.get("position", global_position) as Vector3
	_drag_depth = 0.0 if _direct_grab else maxf(_drag_depth_from_hit(hand, pos), 0.12)
	if card != null:
		_dragging_card = card
		_dragging_group = false
		_drag_offset = card.global_position - pos
	else:
		_dragging_card = null
		_dragging_group = true
		_drag_offset = global_position - pos
	_drag_start_point = _current_hand_or_ray_point(hand, _direct_grab, _drag_depth)
	if _drag_unlocked and _direct_grab:
		var gp := _current_hand_or_ray_point(hand, true, 0.0)
		if gp != Vector3.ZERO:
			_drag_start_point = gp
			if _dragging_card != null:
				_drag_offset = _dragging_card.global_position - gp
			else:
				_drag_offset = global_position - gp
	SpatialAudioScript.play_grab(get_tree(), pos)
	_update_grab_bar_visuals()


func _drag_depth_from_hit(hand: int, pos: Vector3) -> float:
	return _xr.get_aim_origin(hand).distance_to(pos)


func _update_drag(hand: int, delta: float) -> void:
	if not _direct_grab and _xr.has_method("get_thumbstick") and _xr.is_physical_controller_active(hand):
		var stick: Vector2 = _xr.call("get_thumbstick", hand)
		if absf(stick.y) > 0.2:
			_drag_depth = clampf(_drag_depth + stick.y * delta * 1.6, 0.42, 3.2)
	var point := Vector3.ZERO
	if _direct_grab and _xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
		if bool(grab_info.get("active", false)):
			point = grab_info.get("position", Vector3.ZERO) as Vector3
	if point == Vector3.ZERO:
		var origin := _xr.get_aim_origin(hand)
		var direction := _xr.get_aim_direction(hand)
		if direction.length_squared() < 0.0001:
			return
		point = origin + direction.normalized() * _drag_depth
	var deadzone: float = GRAB_BAR_DEADZONE
	if _dragging_card != null:
		deadzone = PINCH_DRAG_THRESHOLD
	if not _drag_unlocked:
		if point.distance_to(_drag_start_point) < deadzone:
			return
		_drag_unlocked = true
		if _dragging_card != null:
			_drag_offset = _dragging_card.global_position - point
		else:
			_drag_offset = global_position - point
	if _dragging_card != null:
		_dragging_card.global_position = point + _drag_offset
		card_moved.emit(_dragging_card.name)
	elif _dragging_group:
		global_position = point + _drag_offset
		var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
		if cam != null:
			var to_cam: Vector3 = cam.global_position - global_position
			to_cam.y = 0.0
			if to_cam.length_squared() > 0.0001:
				var target_yaw: float = atan2(to_cam.x, to_cam.z)
				var cur_rot: Vector3 = global_rotation
				var next_yaw: float = lerp_angle(cur_rot.y, target_yaw, clampf(delta * 3.5, 0.0, 1.0))
				global_rotation = Vector3(cur_rot.x, next_yaw, cur_rot.z)


func _near_card_under_hand(hand: int, radius: float) -> Dictionary:
	if _xr == null or not _xr.has_method("get_hand_grab_point"):
		return {}
	var grab_info: Dictionary = _xr.call("get_hand_grab_point", hand)
	if not bool(grab_info.get("active", false)):
		return {}
	var gpos: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
	if gpos == Vector3.ZERO:
		return {}
	var best_card: Node3D = null
	var best_dist := 999.0
	for card in _cards:
		if not is_instance_valid(card):
			continue
		var local_p: Vector3 = card.to_local(gpos)
		if absf(local_p.x) <= CARD_WIDTH * 0.5 + radius and absf(local_p.y) <= CARD_HEIGHT * 0.5 + radius and absf(local_p.z) <= radius + 0.04:
			var d: float = gpos.distance_to(card.global_position)
			if d < best_dist:
				best_dist = d
				best_card = card
	if best_card != null:
		return {"card": best_card, "position": gpos, "group": false, "direct": true}
	return {}


func _hit_card_under_ray(hand: int) -> Dictionary:
	if _xr == null or get_world_3d() == null:
		return {}
	var origin := _xr.get_aim_origin(hand)
	var direction := _xr.get_aim_direction(hand)
	if direction.length_squared() < 0.0001:
		return {}
	var hit := _raycast(origin, origin + direction.normalized() * RAY_LENGTH)
	if hit.is_empty():
		return {}
	var collider: Object = hit["collider"]
	for card in _cards:
		if card == collider or card.get_node_or_null("Collider") == collider:
			return {"card": card, "position": hit["position"], "group": false, "direct": false}
	return {}


func _hit_under_ray(hand: int) -> Dictionary:
	var card_hit := _hit_card_under_ray(hand)
	if not card_hit.is_empty():
		return card_hit
	var bar_hit := _hit_on_grab_bar(hand)
	if not bar_hit.is_empty():
		return bar_hit
	return {}


func _end_card_drag() -> void:
	if _dragging_card == null or not is_instance_valid(_dragging_card):
		return
	var raw_id := _dragging_card.name.trim_prefix("Card_")
	var card_info := {}
	for data in _card_data:
		if data["id"] == raw_id:
			card_info = data
			break

	# Check magnetic drop zones (Archive / Trash)
	if _pads != null and not card_info.is_empty():
		if _pads.has_method("is_near_archive") and _pads.is_near_archive(_dragging_card.global_position):
			_pads.archive_card(card_info, _dragging_card.global_position)
			remove_card(_dragging_card)
			return
		elif _pads.has_method("is_near_trash") and _pads.is_near_trash(_dragging_card.global_position):
			_pads.discard_card(card_info)
			remove_card(_dragging_card)
			return

	SpatialAudioScript.play_release(get_tree(), _dragging_card.global_position)


func remove_card(card: Node3D) -> void:
	if card == null or not is_instance_valid(card):
		return
	var idx := _cards.find(card)
	if idx >= 0:
		_cards.remove_at(idx)
		if idx < _card_data.size():
			_card_data.remove_at(idx)
	var card_name: String = card.name
	card.queue_free()
	_layout_cards()
	card_removed.emit(card_name)


func _raycast(from: Vector3, to: Vector3) -> Dictionary:
	if get_world_3d() == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, 0x0002)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	return get_world_3d().direct_space_state.intersect_ray(query)


func _ray_depth(hand: int) -> float:
	var hit := _hit_under_ray(hand)
	if hit.is_empty():
		return 0.0
	return _xr.get_aim_origin(hand).distance_to(hit["position"])


func _update_add_button() -> void:
	if _add_button == null:
		return
	if _project_mode:
		_add_button.visible = false
		_set_area_enabled(_add_button.get_node_or_null("AddCollider") as Area3D, false)
		return
	var near := false
	for hand: int in [0, 1]:
		var origin := _xr.get_aim_origin(hand)
		if origin != Vector3.ZERO and origin.distance_to(_add_button.global_position) < ADD_BUTTON_DISTANCE:
			near = true
			break
	_add_button.visible = near
	_set_area_enabled(_add_button.get_node_or_null("AddCollider") as Area3D, near and is_visible_in_tree())


func _check_add_button() -> void:
	if _add_button == null or not _add_button.visible:
		return
	var collider := _add_button.get_node_or_null("AddCollider") as Area3D
	if collider == null:
		return
	for hand: int in [0, 1]:
		if not _xr.is_trigger_just_pressed(hand):
			if not _xr.is_trigger_pressed(hand):
				_trigger_consumed[hand] = false
			continue
		if _trigger_consumed[hand]:
			continue
		var origin := _xr.get_aim_origin(hand)
		var direction := _xr.get_aim_direction(hand)
		if direction.length_squared() < 0.0001:
			continue
		var hit := _raycast(origin, origin + direction.normalized() * RAY_LENGTH)
		if not hit.is_empty() and hit.get("collider") == collider:
			_trigger_consumed[hand] = true
			add_card_requested.emit()
			return


func add_card(title: String, badge: String, summary: String) -> String:
	_next_id += 1
	var card_id := "card-%d" % _next_id
	var card := _add_card(card_id, title, badge, summary)
	_layout_cards()
	card_added.emit(card_id)
	SpatialAudioScript.play_chime(get_tree(), card.global_position)
	return card_id


func step_card(offset_delta: int = 1) -> void:
	var count := _cards.size()
	var max_offset: float = float(maxi(count - 1, 0)) if count > 0 else 8.0
	_target_offset = clampf(_target_offset + float(offset_delta), -max_offset, max_offset)


func get_card_count() -> int:
	return _cards.size()


## Replaces the default article cards with project tab cards (reusing the old
## gallery layout, navigation arrows, GrabBar and CloseOrb).
func set_project_cards(cards: Array, project_mode: bool = true) -> void:
	_project_mode = project_mode
	for card in _cards:
		if card != null and is_instance_valid(card):
			if card.get_parent() == _cards_root:
				_cards_root.remove_child(card)
			card.queue_free()
	_cards.clear()
	_card_data.clear()
	_offset_index = 0.0
	_target_offset = 0.0
	if _add_button != null:
		_add_button.visible = false
	for c_v in cards:
		if not (c_v is Dictionary):
			continue
		var c: Dictionary = c_v as Dictionary
		var cid: String = String(c.get("id", c.get("item_id", ""))).strip_edges()
		if cid.is_empty():
			continue
		_add_card(cid, String(c.get("title", cid)), String(c.get("badge", "TAB")), String(c.get("summary", "")))
	_layout_cards()
	_sync_colliders_enabled()


# --- PICO comfort ------------------------------------------------------------

## Reduced motion is active when the user preference (global VisionOSMotion
## switch) or the local override asks for it. Continuous ring motion is then
## replaced by instant placement; interactions keep working unchanged.
func is_reduced_motion() -> bool:
	return reduced_motion_override or bool(VisionOSMotionScript.reduced_motion)


## Frame-rate independent smoothing for the ring offset. Snaps to the target
## under reduced motion.
func compute_motion_offset(current: float, target: float, delta: float) -> float:
	if is_reduced_motion():
		return target
	return lerpf(current, target, clampf(delta * 8.0, 0.0, 1.0))


## Lerp weight for resting card position/rotation. 1.0 (instant) under reduced
## motion so no continuous animation runs in the periphery.
func compute_card_lerp_weight(delta: float) -> float:
	if is_reduced_motion():
		return 1.0
	return clampf(delta * 7.0, 0.0, 1.0)


## Geometry metrics for the current ring. [param hub_distance_m] is where the
## carousel hub sits in front of the viewer (main.tscn uses 0.42 m).
func get_card_metrics(hub_distance_m: float = CARD_HUB_DISTANCE) -> Dictionary:
	var count: int = _cards.size()
	var metrics: Dictionary = PicoErgonomicsScript.carousel_card_angles(
		card_radius,
		card_angle_step,
		CARD_WIDTH,
		CARD_HEIGHT,
		hub_distance_m,
		count if count > 0 else 5
	)
	metrics["card_count"] = count
	metrics["reduced_motion"] = is_reduced_motion()
	metrics["card_w_m"] = CARD_WIDTH
	metrics["card_h_m"] = CARD_HEIGHT
	return metrics


## Compact pass/fail report for tests/telemetry.
func get_comfort_report(hub_distance_m: float = CARD_HUB_DISTANCE) -> Dictionary:
	var metrics := get_card_metrics(hub_distance_m)
	var issues: Array[String] = []
	if not bool(metrics.get("all_in_safe_cone", false)):
		issues.append("cards_outside_safe_fov")
	if bool(metrics.get("near_field", false)):
		issues.append("cards_in_near_field_band")
	var min_distance: float = float(metrics.get("min_distance_m", 0.0))
	if not PicoErgonomicsScript.hit_target_ok(CARD_WIDTH, min_distance):
		issues.append("card_target_below_3deg")
	return {
		"ok": issues.is_empty(),
		"issues": issues,
		"metrics": metrics,
		"recommended_radius_m": CARD_RADIUS,
		"recommended_step_rad": CARD_ANGLE_STEP,
		"reduced_motion": is_reduced_motion(),
	}
