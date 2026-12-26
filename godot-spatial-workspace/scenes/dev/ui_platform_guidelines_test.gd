extends SceneTree
## Headless checks for the cross-platform UI convergence round
## (visionOS / PICO OS / Meta Horizon OS -> Spatial Workspace).
##
## Run:
##   Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##     --path godot-spatial-workspace --script res://scenes/dev/ui_platform_guidelines_test.gd

const ProjectUiStyleScript := preload("res://scripts/ui/project/project_ui_style.gd")
const WindowControlsScript := preload("res://scripts/ui/window_controls.gd")
const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const SurfaceChromeScript := preload("res://scripts/ui/spatial_surface_chrome.gd")
const ContextChromeScript := preload("res://scripts/ui/context_chrome.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const ShelfScript := preload("res://scripts/workspace/spatial_organizer_shelf_3d.gd")
const OrbProposalCardScript := preload("res://scripts/workspace/orb_proposal_card.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[UI GUIDELINES FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	_test_project_controls()
	_test_window_controls()
	_test_glass_tokens()
	_test_contrast_tokens()
	_test_context_chrome_focus()
	_test_reduced_motion_elevate()
	_test_glass_and_shelf_surfaces()
	_test_orb_proposal_card_ergonomics()
	_test_copy_and_muted_cleanup()
	if _failures.is_empty():
		print("UI_PLATFORM_GUIDELINES_TEST_OK (%d checks)" % _checks)
		quit(0)
	else:
		printerr("UI PLATFORM GUIDELINES TEST FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _test_project_controls() -> void:
	_assert(ProjectUiStyleScript.TEXT_MIN_PX == 14, "project text floor raised to 14 px")
	_assert(ProjectUiStyleScript.COMPACT_TARGET_HEIGHT == 48, "project compact target height is 48 px")
	var label: Label = ProjectUiStyleScript.make_label("meta", 9, ProjectUiStyleScript.COL_MUTED)
	_assert(label != null and label.get_theme_font_size("font_size") == 14, "small project labels clamp to 14 px")
	var btn: Button = ProjectUiStyleScript.make_pill_button("Abrir", ProjectUiStyleScript.COL_BLUE, 10, 24.0, false)
	_assert(btn != null and btn.custom_minimum_size.y >= 48.0, "project pill button enforces 48 px height")
	_assert(btn != null and btn.get_theme_font_size("font_size") == 14, "project pill button enforces 14 px label")
	_assert(btn != null and btn.focus_mode == Control.FOCUS_ALL, "project pill button is focusable")
	var focus: StyleBoxFlat = btn.get_theme_stylebox("focus") as StyleBoxFlat if btn != null else null
	_assert(focus != null and focus.draw_center == false and focus.border_width_left >= 2, "project focus stylebox is a visible 2 px ring")
	_assert(ProjectUiStyleScript.COL_DIM.a >= 0.90 and ProjectUiStyleScript.COL_DIM.v >= 0.5, "project dim text meets AA luminance")
	_assert(ProjectUiStyleScript.COL_ACCENT.is_equal_approx(ProjectUiStyleScript.COL_BLUE), "COL_ACCENT is the preferred alias of the brand coral")
	# Project primary style must match the Orb/unified primary hierarchy.
	var p_btn := Button.new()
	var v_btn := Button.new()
	ProjectUiStyleScript.apply_button_styles(p_btn, ProjectUiStyleScript.COL_BLUE, true, 14)
	VisionOSThemeScript.apply_unified_button_style(v_btn, "primary", 14, 999)
	var p_sb: StyleBoxFlat = p_btn.get_theme_stylebox("normal") as StyleBoxFlat
	var v_sb: StyleBoxFlat = v_btn.get_theme_stylebox("normal") as StyleBoxFlat
	_assert(p_sb != null and v_sb != null and p_sb.bg_color.is_equal_approx(v_sb.bg_color) and p_sb.corner_radius_top_left == v_sb.corner_radius_top_left, "ProjectUiStyle primary matches apply_unified_button_style(primary)")
	p_btn.free()
	v_btn.free()


func _test_window_controls() -> void:
	var controls: HBoxContainer = WindowControlsScript.new() as HBoxContainer
	_assert(controls != null, "VisionOSWindowControls instantiates")
	if controls == null:
		return
	root.add_child(controls)
	_assert(controls.button_size.x >= 60.0 and controls.button_size.y >= 60.0, "window controls use 60 px targets")
	var close_btn: Button = controls.get_close_button()
	_assert(close_btn != null and close_btn.focus_mode == Control.FOCUS_ALL, "window close control keeps keyboard/gaze focus")
	_assert(close_btn != null and close_btn.custom_minimum_size.x >= 60.0, "window close control is 60 px")
	var focus: StyleBoxFlat = close_btn.get_theme_stylebox("focus") as StyleBoxFlat if close_btn != null else null
	_assert(focus != null and focus.border_width_left >= 2, "window control focus ring is visible")
	var hover: StyleBoxFlat = close_btn.get_theme_stylebox("hover") as StyleBoxFlat if close_btn != null else null
	_assert(hover != null and hover.bg_color.r > 0.8 and hover.bg_color.g < 0.35, "close hover uses coral danger affordance")
	controls.queue_free()


func _test_glass_tokens() -> void:
	_assert(SurfaceChromeScript.CLOSE_ORB_GLASS_HOVER.r > 0.8 and SurfaceChromeScript.CLOSE_ORB_GLASS_HOVER.g < 0.35, "close orb hover uses brand coral")
	_assert(SurfaceChromeScript.GRAB_BAR_GLASS_DRAG.r < 1.0, "grab bar drag uses soft white instead of pure #FFFFFF")
	_assert(VisionOSThemeScript.PRIMARY_PILL_HOVER.r < 1.0, "primary pill hover avoids pure white")
	var glass: StyleBoxFlat = VisionOSThemeScript.make_unified_glass_style(true, 999)
	_assert(glass != null and glass.shadow_size > 0 and glass.border_color.a > 0.0, "glass pill keeps specular hairline + shadow")
	_assert(VisionOSThemeScript.TEXT_MIN_PX >= 14 and VisionOSThemeScript.SPATIAL_TARGET_MIN_PX >= 60, "cross-platform targets are 14 px / 60 px")


func _luminance(c: Color) -> float:
	var lin := func(v: float) -> float:
		return v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4)
	return 0.2126 * lin.call(c.r) + 0.7152 * lin.call(c.g) + 0.0722 * lin.call(c.b)


func _contrast(a: Color, b: Color) -> float:
	var la: float = _luminance(a)
	var lb: float = _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func _test_contrast_tokens() -> void:
	_assert(_contrast(VisionOSThemeScript.TEXT_PRIMARY, VisionOSThemeScript.SURFACE_CARD) >= 7.0, "TEXT_PRIMARY on SURFACE_CARD >= 7:1")
	_assert(_contrast(VisionOSThemeScript.TEXT_SECONDARY, VisionOSThemeScript.SURFACE_CARD) >= 4.5, "TEXT_SECONDARY on SURFACE_CARD >= 4.5:1")
	_assert(_contrast(VisionOSThemeScript.TEXT_MUTED_AA, VisionOSThemeScript.SURFACE_CARD) >= 4.5, "TEXT_MUTED_AA on SURFACE_CARD >= 4.5:1")
	_assert(VisionOSThemeScript.TEXT_MUTED.is_equal_approx(VisionOSThemeScript.TEXT_MUTED_AA), "legacy TEXT_MUTED alias is AA too")
	_assert(_contrast(VisionOSThemeScript.TEXT_ON_LIGHT, VisionOSThemeScript.PRIMARY_PILL_BG) >= 7.0, "dark ink on primary pill >= 7:1")
	_assert(_contrast(VisionOSThemeScript.TEXT_ON_LIGHT, VisionOSThemeScript.ACCENT_PRIMARY) >= 4.5, "dark ink on coral destructive >= 4.5:1")
	_assert(_contrast(VisionOSThemeScript.SEMANTIC_OK, VisionOSThemeScript.SURFACE_CARD) >= 4.5, "semantic success text >= 4.5:1")
	_assert(_contrast(VisionOSThemeScript.SEMANTIC_WARN, VisionOSThemeScript.SURFACE_CARD) >= 4.5, "semantic warning text >= 4.5:1")
	_assert(_contrast(VisionOSThemeScript.SEMANTIC_ERROR, VisionOSThemeScript.SURFACE_CARD) >= 4.5, "semantic error text >= 4.5:1")
	var ring: StyleBoxFlat = VisionOSThemeScript.make_focus_ring_style(VisionOSThemeScript.TEXT_PRIMARY, 12, 2, 3.0)
	_assert(ring != null and ring.shadow_size > 0, "focus ring adds a dark halo for bright passthrough backgrounds")
	var disabled_over_card := Color(
		VisionOSThemeScript.TEXT_DISABLED.r * VisionOSThemeScript.TEXT_DISABLED.a + VisionOSThemeScript.SURFACE_CARD.r * (1.0 - VisionOSThemeScript.TEXT_DISABLED.a),
		VisionOSThemeScript.TEXT_DISABLED.g * VisionOSThemeScript.TEXT_DISABLED.a + VisionOSThemeScript.SURFACE_CARD.g * (1.0 - VisionOSThemeScript.TEXT_DISABLED.a),
		VisionOSThemeScript.TEXT_DISABLED.b * VisionOSThemeScript.TEXT_DISABLED.a + VisionOSThemeScript.SURFACE_CARD.b * (1.0 - VisionOSThemeScript.TEXT_DISABLED.a),
		1.0
	)
	_assert(_contrast(disabled_over_card, VisionOSThemeScript.SURFACE_CARD) >= 4.5, "disabled text composited over SURFACE_CARD >= 4.5:1")


func _test_context_chrome_focus() -> void:
	var host := Control.new()
	host.size = Vector2(800.0, 500.0)
	root.add_child(host)
	var anchor := Button.new()
	anchor.name = "AnchorButton"
	anchor.text = "..."
	anchor.focus_mode = Control.FOCUS_ALL
	anchor.custom_minimum_size = Vector2(66.0, 66.0)
	host.add_child(anchor)
	var chrome: Node = ContextChromeScript.new()
	host.add_child(chrome)
	chrome.call("setup", host)
	var btn: Button = chrome.call("make_overflow_button", "OverflowButton") as Button
	_assert(btn != null and btn.focus_mode == Control.FOCUS_ALL, "ContextChrome overflow button is focusable")
	var focus: StyleBoxFlat = btn.get_theme_stylebox("focus") as StyleBoxFlat if btn != null else null
	_assert(focus != null and focus.draw_center == false and focus.border_width_left >= 2, "ContextChrome icon button has a visible focus ring")
	if btn != null:
		btn.free()

	var ornament_btn := Button.new()
	ornament_btn.name = "OrnamentRunButton"
	ornament_btn.text = "Run"
	ornament_btn.focus_mode = Control.FOCUS_ALL
	chrome.call("add_ornament_control", ornament_btn)
	_assert(ornament_btn.focus_mode == Control.FOCUS_NONE, "hidden ornament control is not focusable")
	chrome.call("set_forced_reveal", true)
	_assert(ornament_btn.focus_mode == Control.FOCUS_ALL, "revealed ornament control is focusable")
	chrome.call("set_forced_reveal", false)
	_assert(ornament_btn.focus_mode == Control.FOCUS_NONE, "re-hidden ornament control is not focusable")

	var items := [{"text": "Uno", "name": "Item1"}, {"text": "Dos", "name": "Item2"}]
	chrome.call("open_menu", anchor, items)
	var f1: Control = host.get_viewport().gui_get_focus_owner()
	_assert(f1 != null and f1.name == "Item1", "popover focuses first item on open")
	chrome.call("_cycle_menu_focus", 1)
	var f2: Control = host.get_viewport().gui_get_focus_owner()
	_assert(f2 != null and f2.name == "Item2", "popover cycles focus inside menu")
	chrome.call("close_menu")
	_assert(host.get_viewport().gui_get_focus_owner() == anchor, "closing popover restores focus to anchor")
	host.free()


func _test_reduced_motion_elevate() -> void:
	var node := Node3D.new()
	root.add_child(node)
	var base_y: float = node.position.y
	VisionOSMotionScript.reduced_motion = true
	VisionOSMotionScript.elevate(node, 0.02)
	_assert(is_equal_approx(node.position.y, base_y), "elevate does not translate under reduced motion")
	VisionOSMotionScript.reduced_motion = false
	node.free()


func _test_glass_and_shelf_surfaces() -> void:
	var glass: StyleBoxFlat = VisionOSThemeScript.make_glass_style(VisionOSThemeScript.SURFACE_MENU)
	_assert(glass != null and glass.bg_color.a >= 0.86, "default glass style keeps MR-safe opacity")
	var card: StyleBoxFlat = VisionOSThemeScript.make_unified_card_style(false, 24)
	var bright := Color("#DADADA")
	var comp := Color(
		card.bg_color.r * card.bg_color.a + bright.r * (1.0 - card.bg_color.a),
		card.bg_color.g * card.bg_color.a + bright.g * (1.0 - card.bg_color.a),
		card.bg_color.b * card.bg_color.a + bright.b * (1.0 - card.bg_color.a),
		1.0
	)
	_assert(_contrast(VisionOSThemeScript.TEXT_PRIMARY, comp) >= 4.5, "unified card text over bright passthrough stays >= 4.5:1")
	_assert(_contrast(VisionOSThemeScript.TEXT_MUTED_AA, comp) >= 4.5, "unified card muted text over bright passthrough stays >= 4.5:1")
	var shelf: Node = ShelfScript.new()
	var label: Label = shelf.call("_make_label", "Guardada", 10, VisionOSThemeScript.TEXT_SECONDARY) as Label
	_assert(label != null and label.get_theme_font_size("font_size") >= 14, "shelf label floor clamps to 14 px")
	if label != null:
		label.free()
	shelf.free()


func _test_orb_proposal_card_ergonomics() -> void:
	var card: Node3D = OrbProposalCardScript.new() as Node3D
	root.add_child(card)
	var row := card.find_child("ProposalActions", true, false) as HBoxContainer
	_assert(row != null and row.get_theme_constant("separation") >= 22, "proposal card actions keep >= 22 px separation")
	if row != null:
		for child in row.get_children():
			if child is Button:
				_assert((child as Button).custom_minimum_size.y >= 66.0, "proposal card action is >= 66 px tall")
	card.free()


func _test_copy_and_muted_cleanup() -> void:
	for path in ["res://scripts/ui/context_chrome.gd", "res://scripts/workspace/spatial_organizer_shelf_3d.gd", "res://scripts/ui/spatial_web_panel_3d.gd", "res://scripts/ui/project/project_insights_panel.gd", "res://scripts/projects/project_workspace.gd"]:
		var f := FileAccess.open(path, FileAccess.READ)
		_assert(f != null, "can read %s" % path)
		if f == null:
			continue
		var text := f.get_as_text()
		f.close()
		_assert(not text.contains("DETALLE +8s"), "%s no longer exposes raw +8s jargon" % path)
		_assert(not text.contains("Hover +8s") and not text.contains("+8s hover"), "%s no longer exposes raw hover timing" % path)
	var tmp := ContextChromeScript.new()
	var tmp_btn: Button = tmp.call("make_overflow_button", "OverflowButton") as Button
	_assert(tmp_btn != null, "ContextChrome factory remains callable")
	if tmp_btn != null:
		tmp_btn.free()
	tmp.free()
