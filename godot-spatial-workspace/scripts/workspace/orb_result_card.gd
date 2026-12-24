extends Node3D
## Floating 3D result card for Orb 3D actions (search_3d_models_web / create_3d_object).
## Built from a SubViewport + QuadMesh + SpatialViewportBridge so the same
## buttons work with hand ray + pinch, direct poke and controller trigger.
##
## The integrator (workspace.gd) instantiates this card, connects the signal,
## calls set_anchor(_orb) and show_result(result) when a generative action finishes.

signal action_selected(action: String, result: Dictionary)
## Emitted when the user presses any action button.
## action: "shelve" | "anchor" | "variant" | "discard"
## result: the full result dictionary passed to show_result().

const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")

const PANEL_SIZE := Vector2(0.42, 0.16)
const PIXEL_SIZE := Vector2i(840, 320)
const ANCHOR_RIGHT_OFFSET_M := 0.275
const ANCHOR_DOWN_OFFSET_M := 0.125
const ANCHOR_TO_CAM_OFFSET_M := 0.02

var _anchor: Node3D = null
var _viewport: SubViewport = null
var _surface: MeshInstance3D = null
var _collider: Area3D = null
var _bridge: Node = null
var _title_lbl: Label = null
var _subtitle_lbl: Label = null
var _shelve_btn: Button = null
var _anchor_btn: Button = null
var _variant_btn: Button = null
var _discard_btn: Button = null
var _result: Dictionary = {}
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
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	root_panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	margin.add_child(col)

	_title_lbl = Label.new()
	_title_lbl.name = "ResultTitle"
	_title_lbl.text = "Resultado"
	_title_lbl.add_theme_font_size_override("font_size", 26)
	_title_lbl.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
	col.add_child(_title_lbl)

	_subtitle_lbl = Label.new()
	_subtitle_lbl.name = "ResultSubtitle"
	_subtitle_lbl.text = ""
	_subtitle_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_subtitle_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_subtitle_lbl.add_theme_font_size_override("font_size", 20)
	_subtitle_lbl.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
	col.add_child(_subtitle_lbl)

	var row := HBoxContainer.new()
	row.name = "ResultActions"
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 22)
	col.add_child(row)

	# Shelve - always shown
	_shelve_btn = _make_button("Guardar en bandeja", "primary")
	_shelve_btn.name = "ResultShelveButton"
	_shelve_btn.pressed.connect(func() -> void: _on_pressed("shelve"))
	row.add_child(_shelve_btn)

	# Anchor - shown when part_id exists
	_anchor_btn = _make_button("Anclar al proyecto", "secondary")
	_anchor_btn.name = "ResultAnchorButton"
	_anchor_btn.pressed.connect(func() -> void: _on_pressed("anchor"))
	_anchor_btn.visible = false
	row.add_child(_anchor_btn)

	# Variant - shown when can_variant is true
	_variant_btn = _make_button("Otra variante", "secondary")
	_variant_btn.name = "ResultVariantButton"
	_variant_btn.pressed.connect(func() -> void: _on_pressed("variant"))
	_variant_btn.visible = false
	row.add_child(_variant_btn)

	# Discard - always shown, destructive coral pill
	_discard_btn = _make_button("Descartar", "destructive")
	_discard_btn.name = "ResultDiscardButton"
	_discard_btn.pressed.connect(func() -> void: _on_pressed("discard"))
	row.add_child(_discard_btn)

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


func show_result(result: Dictionary) -> void:
	_build()
	_result = result.duplicate(true)

	var title: String = String(result.get("title", "Resultado"))
	if _title_lbl != null:
		_title_lbl.text = title

	var provenance: String = String(result.get("provenance", result.get("generator", result.get("provider", ""))))
	var kind: String = String(result.get("kind", ""))
	var subtitle_parts: Array[String] = []
	if not provenance.is_empty():
		subtitle_parts.append(provenance)
	if not kind.is_empty():
		subtitle_parts.append(kind.capitalize())
	if _subtitle_lbl != null:
		_subtitle_lbl.text = " · ".join(subtitle_parts)

	var has_part_id: bool = result.has("part_id") and not String(result.get("part_id", "")).is_empty()
	if _anchor_btn != null:
		_anchor_btn.visible = has_part_id

	var can_variant: bool = bool(result.get("can_variant", true))
	if _variant_btn != null:
		_variant_btn.visible = can_variant

	visible = true
	_sync_active(true)
	_update_pose()


func hide_card() -> void:
	_result = {}
	if _title_lbl != null:
		_title_lbl.text = "Resultado"
	if _subtitle_lbl != null:
		_subtitle_lbl.text = ""
	visible = false
	_sync_active(false)


func is_showing() -> bool:
	return visible and not _result.is_empty()


func get_result() -> Dictionary:
	return _result.duplicate(true)


func get_result_part_id() -> String:
	return String(_result.get("part_id", ""))


func get_summary_text() -> String:
	return _subtitle_lbl.text if _subtitle_lbl != null else ""


func get_action_button(action: String) -> Button:
	match action:
		"shelve":
			return _shelve_btn
		"anchor":
			return _anchor_btn
		"variant":
			return _variant_btn
		"discard":
			return _discard_btn
	return null


func press_for_test(action: String) -> void:
	_on_pressed(action)


func _on_pressed(action: String) -> void:
	if _result.is_empty():
		return
	var res_copy: Dictionary = _result.duplicate(true)
	action_selected.emit(action, res_copy)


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
	set_process(active)
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _collider != null and is_instance_valid(_collider):
		_collider.collision_layer = 2 if active else 0
		_collider.monitorable = active
		_collider.visible = active