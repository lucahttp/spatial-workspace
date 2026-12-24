extends Node3D
## Floating 3D confirmation card for Orb proposals ("Dale / Cancelar").
## Built from a SubViewport + QuadMesh + SpatialViewportBridge so the same
## buttons work with hand ray + pinch, direct poke and controller trigger.

signal confirmed(proposal_id: String)
signal cancelled(proposal_id: String)
signal change_requested(proposal_id: String)

const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")

const PANEL_SIZE := Vector2(0.42, 0.155)
const PIXEL_SIZE := Vector2i(840, 310)
const ANCHOR_RIGHT_OFFSET_M := 0.275
const ANCHOR_DOWN_OFFSET_M := 0.125
const ANCHOR_TO_CAM_OFFSET_M := 0.02

var _anchor: Node3D = null
var _viewport: SubViewport = null
var _surface: MeshInstance3D = null
var _collider: Area3D = null
var _bridge: Node = null
var _title_lbl: Label = null
var _summary_lbl: Label = null
var _confirm_btn: Button = null
var _cancel_btn: Button = null
var _change_btn: Button = null
var _proposal_id: String = ""
var _built: bool = false


func _ready() -> void:
	_build()
	visible = false
	_sync_active(false)


func set_anchor(anchor: Node3D) -> void:
	_anchor = anchor


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and _built:
		_sync_active(is_visible_in_tree())


func _build() -> void:
	if _built:
		return
	_built = true
	_viewport = SubViewport.new()
	_viewport.name = "CardViewport"
	_viewport.size = PIXEL_SIZE
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	var root_panel := PanelContainer.new()
	root_panel.name = "CardRoot"
	root_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_panel.add_theme_stylebox_override(
		"panel",
		VisionOSThemeScript.make_unified_card_style(false, 28, 0.0, 0.0)
	)
	_viewport.add_child(root_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 18)
	root_panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	_title_lbl = Label.new()
	_title_lbl.name = "ProposalTitle"
	_title_lbl.text = "Propuesta"
	_title_lbl.add_theme_font_size_override("font_size", 26)
	_title_lbl.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
	col.add_child(_title_lbl)

	_summary_lbl = Label.new()
	_summary_lbl.name = "ProposalSummary"
	_summary_lbl.text = ""
	_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_summary_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_summary_lbl.add_theme_font_size_override("font_size", 21)
	_summary_lbl.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
	col.add_child(_summary_lbl)

	var row := HBoxContainer.new()
	row.name = "ProposalActions"
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 22)
	col.add_child(row)

	_change_btn = _make_button("Cambiar", "secondary")
	_change_btn.name = "ProposalChangeButton"
	_change_btn.pressed.connect(func() -> void: _on_pressed("change"))
	row.add_child(_change_btn)

	_cancel_btn = _make_button("Cancelar", "secondary")
	_cancel_btn.name = "ProposalCancelButton"
	_cancel_btn.pressed.connect(func() -> void: _on_pressed("cancel"))
	row.add_child(_cancel_btn)

	_confirm_btn = _make_button("Dale", "primary")
	_confirm_btn.name = "ProposalConfirmButton"
	_confirm_btn.pressed.connect(func() -> void: _on_pressed("confirm"))
	row.add_child(_confirm_btn)

	_surface = MeshInstance3D.new()
	_surface.name = "CardSurface"
	var quad := QuadMesh.new()
	quad.size = PANEL_SIZE
	_surface.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _viewport.get_texture()
	_surface.material_override = mat
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_surface)

	_collider = Area3D.new()
	_collider.name = "CardCollider"
	_collider.collision_layer = 0
	_collider.collision_mask = 0
	_collider.monitorable = false
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(PANEL_SIZE.x, PANEL_SIZE.y, 0.025)
	shape.shape = box
	_collider.add_child(shape)
	add_child(_collider)

	_bridge = ViewportBridgeScript.new() as Node
	_bridge.name = "CardBridge"
	_bridge.set("sub_viewport_path", NodePath("../CardViewport"))
	_bridge.set("surface_path", NodePath("../CardSurface"))
	_bridge.set("collider_path", NodePath("../CardCollider"))
	add_child(_bridge)


func _make_button(text_value: String, variant: String) -> Button:
	var btn := Button.new()
	btn.text = text_value
	btn.custom_minimum_size = Vector2(150.0, 66.0)
	VisionOSThemeScript.apply_unified_button_style(btn, variant, 18, 999)
	VisionOSThemeScript.enforce_button_ergonomics(btn, VisionOSThemeScript.GAZE_TARGET_MIN_PX)
	btn.custom_minimum_size.y = maxf(btn.custom_minimum_size.y, VisionOSThemeScript.GAZE_TARGET_MIN_PX)
	return btn


func show_proposal(proposal: Dictionary) -> void:
	_build()
	_proposal_id = String(proposal.get("id", ""))
	if _title_lbl != null:
		_title_lbl.text = String(proposal.get("title", "Propuesta"))
	if _summary_lbl != null:
		_summary_lbl.text = String(proposal.get("summary", ""))
	if _confirm_btn != null:
		_confirm_btn.text = String(proposal.get("confirm_label", "Dale"))
	if _cancel_btn != null:
		_cancel_btn.text = String(proposal.get("cancel_label", "Cancelar"))
	var change_label: String = String(proposal.get("change_label", "")).strip_edges()
	if _change_btn != null:
		_change_btn.text = change_label
		_change_btn.visible = not change_label.is_empty()
	visible = true
	_sync_active(true)
	_update_pose()


func hide_card() -> void:
	_proposal_id = ""
	visible = false
	_sync_active(false)


func is_showing() -> bool:
	return visible and not _proposal_id.is_empty()


func get_proposal_id() -> String:
	return _proposal_id


func get_confirm_button() -> Button:
	return _confirm_btn


func get_cancel_button() -> Button:
	return _cancel_btn


func get_change_button() -> Button:
	return _change_btn


func get_summary_text() -> String:
	return _summary_lbl.text if _summary_lbl != null else ""


func press_for_test(action: String) -> void:
	_on_pressed(action)


func _on_pressed(action: String) -> void:
	if _proposal_id.is_empty():
		return
	var pid: String = _proposal_id
	match action:
		"confirm":
			confirmed.emit(pid)
		"cancel":
			cancelled.emit(pid)
		"change":
			change_requested.emit(pid)


func _process(_delta: float) -> void:
	if not visible:
		return
	_update_pose()


func _update_pose() -> void:
	if not is_inside_tree():
		return
	var anchor_pos: Vector3 = Vector3(-0.45, 1.36, -0.95)
	if _anchor != null and is_instance_valid(_anchor) and _anchor.is_inside_tree():
		anchor_pos = _anchor.global_position
	var cam := get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam == null or not is_instance_valid(cam):
		global_transform = Transform3D(Basis.IDENTITY, anchor_pos + Vector3(ANCHOR_RIGHT_OFFSET_M, -ANCHOR_DOWN_OFFSET_M, 0.05))
		return
	var cam_pos: Vector3 = cam.global_position
	var to_cam: Vector3 = cam_pos - anchor_pos
	if to_cam.length_squared() < 0.0001:
		to_cam = Vector3(0.0, 0.0, 1.0)
	var flat: Vector3 = Vector3(to_cam.x, 0.0, to_cam.z)
	if flat.length_squared() < 0.0001:
		flat = cam.global_basis.z
		flat.y = 0.0
	flat = flat.normalized()
	var cam_right: Vector3 = cam.global_basis.x
	cam_right.y = 0.0
	if cam_right.length_squared() < 0.0001:
		cam_right = Vector3(1.0, 0.0, 0.0)
	cam_right = cam_right.normalized()
	var card_pos: Vector3 = anchor_pos + cam_right * ANCHOR_RIGHT_OFFSET_M + Vector3(0.0, -ANCHOR_DOWN_OFFSET_M, 0.0) + flat * ANCHOR_TO_CAM_OFFSET_M
	var look_dir: Vector3 = card_pos - cam_pos
	if look_dir.length_squared() < 0.0001:
		look_dir = flat
	var facing_basis := Basis.looking_at(look_dir.normalized(), Vector3.UP)
	global_transform = Transform3D(facing_basis, card_pos)


func _sync_active(active: bool) -> void:
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _collider != null and is_instance_valid(_collider):
		_collider.collision_layer = 2 if active else 0
		_collider.monitorable = active
		_collider.visible = active
