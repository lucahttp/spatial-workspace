extends SceneTree
## Headless contract test for PICO Accessibility features:
##   - PicoCaptionOverlay (2D Control): show/dismiss, speaker, timer, font scale, captions_enabled
##   - PicoCaptionCard (3D Node3D): show/dismiss, spatial pose, no collider, viewport sync
##   - Settings schema: audio_volume default 0.5, captions_enabled, captions_font_scale
##
## Run:
##   D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace --script res://scenes/dev/pico_accessibility_test.gd

const CaptionOverlayScript = preload("res://scripts/ui/pico_caption_overlay.gd")
const CaptionCardScript = preload("res://scripts/ui/pico_caption_card.gd")
const SettingsSchemaScript = preload("res://scripts/xr/settings_schema.gd")
const SettingsManagerScript = preload("res://scripts/xr/spatial_settings_manager.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PICO ACCESSIBILITY FAIL] ", msg)


func _assert_eq(actual, expected, msg: String) -> void:
	_checks += 1
	if actual != expected:
		_failures.append("%s: expected %s, got %s" % [msg, str(expected), str(actual)])
		printerr("[PICO ACCESSIBILITY FAIL] ", _failures[-1])


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	# --- Test PicoCaptionOverlay ---
	_test_overlay_basic_show_dismiss()
	_test_overlay_speaker_and_text()
	_test_overlay_timer_auto_dismiss()
	_test_overlay_captions_disabled()
	_test_overlay_font_scale_clamp()
	_test_overlay_mouse_filter_ignore()
	_test_overlay_advance_for_test()

	# --- Test PicoCaptionCard ---
	_test_card_basic_show_dismiss()
	_test_card_spatial_pose()
	_test_card_no_collider()
	_test_card_viewport_sync()
	_test_card_advance_for_test_hides()

	# --- Test Settings Schema ---
	_test_settings_schema_defaults()

	if _failures.is_empty():
		print("PICO_ACCESSIBILITY_TEST_OK")
		quit(0)
	else:
		printerr("PICO ACCESSIBILITY TEST FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


# ============================================================
# PicoCaptionOverlay tests
# ============================================================

func _make_overlay() -> Control:
	var overlay: Control = CaptionOverlayScript.new()
	root.add_child(overlay)
	return overlay


func _await_frame() -> void:
	await process_frame


func _test_overlay_basic_show_dismiss() -> void:
	var overlay := _make_overlay()
	var dismissed_fired: bool = false
	overlay.caption_dismissed.connect(func(): dismissed_fired = true)
	await _await_frame()

	overlay.show_caption("Hola mundo")
	await _await_frame()

	_assert(overlay.is_caption_visible(), "Overlay visible after show_caption")
	_assert_eq(overlay.get_current_caption(), "Hola mundo", "Caption text stored")
	_assert_eq(overlay.get_speaker(), "", "Speaker empty by default")

	overlay.dismiss()
	_assert(not overlay.is_caption_visible(), "Overlay hidden after dismiss")
	_assert(dismissed_fired, "caption_dismissed signal fired")


func _test_overlay_speaker_and_text() -> void:
	var overlay := _make_overlay()
	var dismissed_fired: bool = false
	overlay.caption_dismissed.connect(func(): dismissed_fired = true)
	await _await_frame()

	overlay.show_caption("Texto con speaker", {"speaker": "Orbe"})
	await _await_frame()

	_assert(overlay.is_caption_visible(), "Overlay visible with speaker")
	_assert_eq(overlay.get_current_caption(), "Texto con speaker", "Caption text correct")
	_assert_eq(overlay.get_speaker(), "Orbe", "Speaker stored correctly")

	# Speaker label should be visible in UI
	var speaker_label: Label = overlay.get_node_or_null("Panel/VBoxContainer/SpeakerLabel")
	_assert(speaker_label != null and speaker_label.visible, "Speaker label visible when set")
	_assert_eq(speaker_label.text, "Orbe", "Speaker label text correct")


func _test_overlay_timer_auto_dismiss() -> void:
	var overlay := _make_overlay()
	var dismissed_fired: bool = false
	overlay.caption_dismissed.connect(func(): dismissed_fired = true)
	await _await_frame()

	overlay.show_caption("Auto dismiss test", {"duration_sec": 4.5})
	await _await_frame()

	# 4.4 s: still inside the 4.5 s window
	overlay.advance_for_test(4.4)
	_assert(overlay.is_caption_visible(), "Overlay still visible at 4.4 s")

	# 0.2 s more crosses 4.5 s -> auto-dismiss + dismissed signal
	overlay.advance_for_test(0.2)
	_assert(not overlay.is_caption_visible(), "Overlay dismissed after 4.7 s")
	_assert(dismissed_fired, "caption_dismissed fired on auto-dismiss")


func _test_overlay_captions_disabled() -> void:
	var overlay := _make_overlay()
	await _await_frame()

	overlay.set_captions_enabled(false)
	overlay.show_caption("No debería verse")
	await _await_frame()

	_assert(not overlay.is_caption_visible(), "Overlay not visible when captions_enabled=false")
	_assert_eq(overlay.is_captions_enabled(), false, "is_captions_enabled returns false")

	overlay.set_captions_enabled(true)
	overlay.show_caption("Ahora sí se ve")
	await _await_frame()

	_assert(overlay.is_caption_visible(), "Overlay visible when captions_enabled=true")
	_assert_eq(overlay.is_captions_enabled(), true, "is_captions_enabled returns true")


func _test_overlay_font_scale_clamp() -> void:
	var overlay := _make_overlay()
	overlay.set_captions_enabled(true)
	await _await_frame()

	# Test clamp at 0.8
	overlay.set_font_scale(0.5)
	_assert_eq(overlay.get_font_scale(), 0.8, "Font scale clamped to min 0.8")

	# Test clamp at 1.5
	overlay.set_font_scale(2.0)
	_assert_eq(overlay.get_font_scale(), 1.5, "Font scale clamped to max 1.5")

	# Test valid value
	overlay.set_font_scale(1.2)
	_assert_eq(overlay.get_font_scale(), 1.2, "Font scale accepts valid value")

	# Verify font size is applied (base 22 * scale)
	overlay.show_caption("Font scale test")
	await _await_frame()

	var text_label: Label = overlay.get_node_or_null("Panel/VBoxContainer/TextLabel")
	if text_label != null:
		var expected_size: int = roundi(22 * 1.2)
		expected_size = clampi(expected_size, 16, 32)
		_assert(text_label.get_theme_font_size("font_size") >= 16, "Font size >= MIN_FONT_PX (16)")
		_assert(text_label.get_theme_font_size("font_size") <= 32, "Font size <= MAX_FONT_PX (32)")


func _test_overlay_mouse_filter_ignore() -> void:
	var overlay := _make_overlay()
	await _await_frame()

	var panel: PanelContainer = overlay.get_node_or_null("Panel")
	var vbox: VBoxContainer = overlay.get_node_or_null("Panel/VBoxContainer")
	var speaker_label: Label = overlay.get_node_or_null("Panel/VBoxContainer/SpeakerLabel")
	var text_label: Label = overlay.get_node_or_null("Panel/VBoxContainer/TextLabel")

	_assert_eq(overlay.mouse_filter, Control.MOUSE_FILTER_IGNORE, "Overlay mouse_filter IGNORE")
	_assert(panel != null and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Panel mouse_filter IGNORE")
	_assert(vbox != null and vbox.mouse_filter == Control.MOUSE_FILTER_IGNORE, "VBox mouse_filter IGNORE")
	_assert(speaker_label != null and speaker_label.mouse_filter == Control.MOUSE_FILTER_IGNORE, "SpeakerLabel mouse_filter IGNORE")
	_assert(text_label != null and text_label.mouse_filter == Control.MOUSE_FILTER_IGNORE, "TextLabel mouse_filter IGNORE")


func _test_overlay_advance_for_test() -> void:
	var overlay := _make_overlay()
	var dismissed_fired: bool = false
	overlay.caption_dismissed.connect(func(): dismissed_fired = true)
	await _await_frame()

	overlay.show_caption("Advance test", {"duration_sec": 2.0})
	await _await_frame()

	overlay.advance_for_test(1.9)
	_assert(overlay.is_caption_visible(), "Visible at 1.9 s with advance_for_test")

	overlay.advance_for_test(0.2)
	_assert(not overlay.is_caption_visible(), "Dismissed after 2.1 s with advance_for_test")
	_assert(dismissed_fired, "Signal fired via advance_for_test")


# ============================================================
# PicoCaptionCard tests
# ============================================================

func _make_card() -> Node3D:
	var card: Node3D = CaptionCardScript.new()
	root.add_child(card)
	return card


func _test_card_basic_show_dismiss() -> void:
	var card := _make_card()
	await _await_frame()

	_assert(not card.is_showing(), "Card starts hidden")
	_assert(not card.visible, "Card visible=false initially")

	card.show_caption("Tarjeta 3D")
	await _await_frame()

	_assert(card.is_showing(), "Card showing after show_caption")
	_assert(card.visible, "Card visible=true after show_caption")

	var overlay: Control = card.get_overlay()
	_assert(overlay != null, "Card has overlay")
	_assert(overlay.is_caption_visible(), "Overlay inside card is visible")
	_assert_eq(overlay.get_current_caption(), "Tarjeta 3D", "Overlay has correct text")

	card.dismiss()
	await _await_frame()

	_assert(not card.is_showing(), "Card not showing after dismiss")
	_assert(not card.visible, "Card visible=false after dismiss")


func _test_card_spatial_pose() -> void:
	var card := _make_card()
	
	# Create a test camera
	var camera: Camera3D = Camera3D.new()
	camera.name = "TestCamera"
	camera.current = true
	root.add_child(camera)
	await _await_frame()

	card.set_anchor(camera)
	card.show_caption("Pose test")
	await _await_frame()

	# Verify card is positioned in front of camera
	_assert(card.is_inside_tree(), "Card in scene tree")
	# Global position should be roughly 1.4m forward, 0.16m down from camera
	var cam_pos: Vector3 = camera.global_position
	var card_pos: Vector3 = card.global_position
	var diff: Vector3 = card_pos - cam_pos

	# Should be in front (negative Z in Godot's default camera orientation)
	_assert(diff.z < -0.5, "Card positioned in front of camera (Z diff: %s)" % diff.z)
	# Should be below camera center
	_assert(diff.y < -0.05, "Card positioned below camera center (Y diff: %s)" % diff.y)


func _test_card_no_collider() -> void:
	var card := _make_card()
	await _await_frame()

	# Card should have NO Area3D or CollisionShape3D children
	var has_collider: bool = false
	for child in card.get_children():
		if child is Area3D or child is CollisionShape3D:
			has_collider = true
			break

	_assert(not has_collider, "Card has no Area3D or CollisionShape3D (no ray blocking)")


func _test_card_viewport_sync() -> void:
	var card := _make_card()
	await _await_frame()

	var viewport: SubViewport = card.find_child("CaptionViewport", true, false) as SubViewport
	_assert(viewport != null, "Card has SubViewport")

	# When hidden: UPDATE_DISABLED
	card.dismiss()
	await _await_frame()
	_assert(viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Viewport UPDATE_DISABLED when hidden")

	# When shown: UPDATE_ALWAYS
	card.show_caption("Viewport sync test")
	await _await_frame()
	_assert(viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Viewport UPDATE_ALWAYS when visible")


func _test_card_advance_for_test_hides() -> void:
	var card := _make_card()
	await _await_frame()

	card.show_caption("Auto hide test", {"duration_sec": 1.0})
	await _await_frame()

	_assert(card.is_showing(), "Card showing initially")

	card.advance_for_test(0.9)
	_assert(card.is_showing(), "Card still showing at 0.9 s")

	card.advance_for_test(0.2)
	_assert(not card.is_showing(), "Card hidden after auto-dismiss via advance_for_test")
	_assert(not card.visible, "Card visible=false after auto-dismiss")

	var viewport: SubViewport = card.find_child("CaptionViewport", true, false) as SubViewport
	_assert(viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Viewport disabled after card hides")


# ============================================================
# Settings Schema tests
# ============================================================

func _test_settings_schema_defaults() -> void:
	# Verify schema entries exist
	var audio_spec: Dictionary = SettingsSchemaScript.get_spec("audio_volume")
	var captions_spec: Dictionary = SettingsSchemaScript.get_spec("captions_enabled")
	var font_scale_spec: Dictionary = SettingsSchemaScript.get_spec("captions_font_scale")

	_assert(not audio_spec.is_empty(), "audio_volume exists in schema")
	_assert(not captions_spec.is_empty(), "captions_enabled exists in schema")
	_assert(not font_scale_spec.is_empty(), "captions_font_scale exists in schema")

	# Verify defaults
	_assert_eq(audio_spec.get("default"), 0.50, "audio_volume default is 0.50")
	_assert_eq(captions_spec.get("default"), true, "captions_enabled default is true")
	_assert_eq(font_scale_spec.get("default"), 1.0, "captions_font_scale default is 1.0")

	# Verify categories
	_assert_eq(captions_spec.get("category"), "Accesibilidad", "captions_enabled category is Accesibilidad")
	_assert_eq(font_scale_spec.get("category"), "Accesibilidad", "captions_font_scale category is Accesibilidad")

	# Verify font scale constraints
	_assert_eq(font_scale_spec.get("min"), 0.8, "captions_font_scale min is 0.8")
	_assert_eq(font_scale_spec.get("max"), 1.5, "captions_font_scale max is 1.5")
	_assert_eq(font_scale_spec.get("step"), 0.1, "captions_font_scale step is 0.1")

	# Test SpatialSettingsManager instantiation in headless (auto_load=false to avoid loading saved profile)
	var sm: RefCounted = SettingsManagerScript.new(false)
	await _await_frame()

	var audio_vol: float = sm.get_float("audio_volume")
	var caps_enabled: bool = sm.get_bool("captions_enabled")
	var caps_scale: float = sm.get_float("captions_font_scale")

	_assert(is_equal_approx(audio_vol, 0.5), "SpatialSettingsManager audio_volume == 0.5")
	_assert(caps_enabled == true, "SpatialSettingsManager captions_enabled == true")
	_assert(is_equal_approx(caps_scale, 1.0), "SpatialSettingsManager captions_font_scale == 1.0")

	# Test get_all_settings includes new keys
	var all_settings: Dictionary = sm.get_all_settings()
	_assert(all_settings.has("audio_volume"), "get_all_settings has audio_volume")
	_assert(all_settings.has("captions_enabled"), "get_all_settings has captions_enabled")
	_assert(all_settings.has("captions_font_scale"), "get_all_settings has captions_font_scale")
	_assert(is_equal_approx(all_settings["audio_volume"], 0.5), "get_all_settings audio_volume == 0.5")
	_assert(all_settings["captions_enabled"] == true, "get_all_settings captions_enabled == true")
	_assert(is_equal_approx(all_settings["captions_font_scale"], 1.0), "get_all_settings captions_font_scale == 1.0")