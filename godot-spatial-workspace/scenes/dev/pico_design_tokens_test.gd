extends SceneTree
## Headless tests for the PICO design tokens + typography/motion foundation:
##   - PicoUiTokens constant values and pure helpers
##   - VisionOSTheme PICO aliases (existing constants untouched)
##   - VisionOSMotion PICO durations + reduced_motion behavior
##   - No font-size override below 12 px remains in the touched UI files
##   - Hotspot floor (56 dp) and button hit areas
##
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##      --path godot-spatial-workspace --script res://scenes/dev/pico_design_tokens_test.gd

const Tokens = preload("res://scripts/ui/pico_ui_tokens.gd")
const ThemeHelper = preload("res://scripts/ui/visionos_theme.gd")
const Motion = preload("res://scripts/ui/visionos_motion.gd")

## Files whose font-size overrides must respect the 12 px PICO minimum.
const FONT_AUDITED_FILES: PackedStringArray = [
	"res://scripts/ui/spatial_ui_renderer_2d.gd",
	"res://scripts/ui/spatial_web_panel_3d.gd",
	"res://scripts/ui/visionos_theme.gd",
	"res://scripts/ui/visionos_motion.gd",
	"res://scripts/ui/pico_ui_tokens.gd",
]

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PICO TOKENS FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	_test_fov_tokens()
	_test_window_tokens()
	_test_typography_tokens()
	_test_component_tokens()
	_test_motion_tokens()
	_test_helpers()
	_test_theme_aliases()
	_test_motion_reduced()
	_test_no_sub12_font_overrides()
	_test_hotspots()
	_test_cross_platform_guidelines()
	if _failures.is_empty():
		print("PICO_DESIGN_TOKENS_TEST_OK (%d checks)" % _checks)
		quit(0)
	else:
		printerr("PICO DESIGN TOKENS TEST FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _test_fov_tokens() -> void:
	_assert(is_equal_approx(Tokens.FOV_SAFE_H_DEG, 33.5), "FOV safe H is 33.5 deg (got %s)" % Tokens.FOV_SAFE_H_DEG)
	_assert(is_equal_approx(Tokens.FOV_SAFE_V_DEG, 20.0), "FOV safe V is 20 deg")
	_assert(is_equal_approx(Tokens.FOV_MAX_H_DEG, 42.0), "FOV max H is 42 deg")
	_assert(is_equal_approx(Tokens.FOV_MAX_V_DEG, 22.5), "FOV max V is 22.5 deg")
	_assert(Tokens.FOV_SAFE_H_DEG < Tokens.FOV_MAX_H_DEG, "safe FOV is inside absolute max (H)")
	_assert(Tokens.FOV_SAFE_V_DEG < Tokens.FOV_MAX_V_DEG, "safe FOV is inside absolute max (V)")


func _test_window_tokens() -> void:
	_assert(Tokens.PLANAR_DEFAULT_W_DP == 1280 and Tokens.PLANAR_DEFAULT_H_DP == 720, "planar default is 1280x720 dp")
	_assert(Tokens.PLANAR_DEPTH_DP == 640, "planar depth is fixed at 640 dp")
	_assert(is_equal_approx(Tokens.PLANAR_INITIAL_DISTANCE_M, 1.75), "planar launches at 1.75 m")
	_assert(Tokens.PLANAR_MIN_W_DP == 320 and Tokens.PLANAR_MIN_H_DP == 180, "planar minimum is 320x180 dp")
	_assert(Tokens.PLANAR_MAX_W_DP == 2700 and Tokens.PLANAR_MAX_H_DP == 1800, "planar maximum is 2700x1800 dp")
	_assert(Tokens.VOLUMETRIC_DEFAULT_DP == 960, "volumetric default is 960 dp")
	_assert(Tokens.VOLUMETRIC_MIN_DP == 320 and Tokens.VOLUMETRIC_MAX_DP == 2700, "volumetric min/max are 320/2700 dp")
	_assert(is_equal_approx(Tokens.DEFAULT_VOLUME, 0.5), "default audio volume is 0.5")


func _test_typography_tokens() -> void:
	_assert(Tokens.FONT_DISPLAY_L_PX == 40 and Tokens.FONT_DISPLAY_M_PX == 32 and Tokens.FONT_DISPLAY_S_PX == 28, "Display scale 40/32/28")
	_assert(Tokens.FONT_HEADLINE_L_PX == 24 and Tokens.FONT_HEADLINE_M_PX == 20 and Tokens.FONT_HEADLINE_S_PX == 16, "Headline scale 24/20/16")
	_assert(Tokens.FONT_TITLE_L_PX == 20 and Tokens.FONT_TITLE_M_PX == 16 and Tokens.FONT_TITLE_S_PX == 14, "Title scale 20/16/14")
	_assert(Tokens.FONT_LABEL_L_PX == 14 and Tokens.FONT_LABEL_M_PX == 12, "Label scale 14/12")
	_assert(Tokens.FONT_BODY_L_PX == 16 and Tokens.FONT_BODY_M_PX == 14 and Tokens.FONT_BODY_S_PX == 12, "Body scale 16/14/12")
	_assert(Tokens.MIN_FONT_PX == 12, "minimum font is 12 sp")
	_assert(Tokens.FONT_LABEL_M_PX >= Tokens.MIN_FONT_PX and Tokens.FONT_BODY_S_PX >= Tokens.MIN_FONT_PX, "smallest tokens meet the 12 sp floor")
	_assert(is_equal_approx(Tokens.LINE_HEIGHT_RATIO_SINGLE, 1.25), "single line height is 125%")
	_assert(Tokens.LINE_HEIGHT_RATIO_MULTI_MIN >= 1.5 and Tokens.LINE_HEIGHT_RATIO_MULTI_MAX <= 1.75, "multi-line height is within 150-175%")
	_assert(Tokens.LINE_HEIGHT_RATIO_MULTI_MIN <= Tokens.LINE_HEIGHT_RATIO_MULTI_MAX, "multi-line range is ordered")


func _test_component_tokens() -> void:
	_assert(Tokens.HOTSPOT_DP == 56, "hotspot is 56 dp")
	_assert(Tokens.TOOLBAR_ELEVATION_DP == 16, "tool bar elevation is 16 dp")
	_assert(Tokens.AUGMENT_MARGIN_DP == 32 and Tokens.AUGMENT_FORWARD_DP == 16, "augment margin 32 dp / forward 16 dp")
	_assert(Tokens.SNACK_BOTTOM_MARGIN_DP == 32 and Tokens.SNACK_FORWARD_DP == 32, "snack 32 dp bottom / 32 dp forward")
	_assert(Tokens.SNACK_MAX_WIDTH_DP == 480, "snack max width is 480 dp")
	_assert(Tokens.SNACK_AUTO_DISMISS_MS == 4000, "snack auto-dismiss is 4 s")
	_assert(Tokens.SHEET_ELEVATION_DP == 32 and Tokens.DIALOG_ALERT_ELEVATION_DP == 64, "sheet +32 dp / alert +64 dp")


func _test_motion_tokens() -> void:
	_assert(Tokens.MOTION_FEEDBACK_MS == 300, "feedback motion is 300 ms (ceiling < 300 ms spec)")
	_assert(Tokens.MOTION_TRANSITION_MIN_MS == 300 and Tokens.MOTION_TRANSITION_MAX_MS == 800, "transition range is 300-800 ms")
	_assert(Tokens.MOTION_REDUCED_MS > 0 and Tokens.MOTION_REDUCED_MS < Tokens.MOTION_TRANSITION_MIN_MS, "reduced motion is shorter than a large transition")
	_assert(Tokens.motion_ms("feedback") == 300, "motion_ms(feedback) == 300")
	_assert(Tokens.motion_ms("transition") == 800, "motion_ms(transition) == 800")
	_assert(Tokens.motion_ms("reduced") == Tokens.MOTION_REDUCED_MS, "motion_ms(reduced) returns reduced token")
	_assert(Tokens.motion_ms("unknown") == Tokens.MOTION_FEEDBACK_MS, "motion_ms unknown falls back to feedback")


func _test_helpers() -> void:
	# clamp_font_px
	_assert(Tokens.clamp_font_px(10) == 12, "clamp_font_px raises 10 to 12")
	_assert(Tokens.clamp_font_px(11) == 12, "clamp_font_px raises 11 to 12")
	_assert(Tokens.clamp_font_px(12) == 12, "clamp_font_px keeps 12")
	_assert(Tokens.clamp_font_px(24) == 24, "clamp_font_px keeps valid sizes")
	_assert(Tokens.clamp_font_px(8, 14) == 14, "clamp_font_px honors custom minimum")
	# line_height_for_lines
	_assert(Tokens.line_height_for_lines(1, 16) == 20, "one line at 16 px uses 125%% (got %d)" % Tokens.line_height_for_lines(1, 16))
	_assert(Tokens.line_height_for_lines(2, 16) == 20, "two lines at 16 px uses 125%")
	_assert(Tokens.line_height_for_lines(3, 16) == 28, "three lines at 16 px uses 175%% for reading (got %d)" % Tokens.line_height_for_lines(3, 16))
	_assert(Tokens.line_height_for_lines(3, 16, false) == 24, "three lines at 16 px uses 150% when not reading")
	_assert(Tokens.line_height_for_lines(5, 12) == 21, "five lines at 12 px uses 175%% (got %d)" % Tokens.line_height_for_lines(5, 12))
	# angular_size_deg: 1 m object at 1 m subtends 2*atan(0.5) = 53.13 deg
	var a: float = Tokens.angular_size_deg(1.0, 1.0)
	_assert(absf(a - 53.1301) < 0.01, "angular_size_deg(1 m, 1 m) ~= 53.13 deg (got %.4f)" % a)
	_assert(absf(Tokens.angular_size_deg(0.056, 1.0) - rad_to_deg(2.0 * atan(0.028))) < 0.001, "56 mm at 1 m matches manual formula")
	_assert(Tokens.angular_size_deg(1.0, 0.0) == 0.0, "angular_size_deg guards zero distance")
	_assert(Tokens.angular_size_deg(0.0, 1.0) == 0.0, "angular_size_deg of zero size is zero")
	var near_a: float = Tokens.angular_size_deg(0.056, 0.5)
	var far_a: float = Tokens.angular_size_deg(0.056, 2.0)
	_assert(near_a > far_a, "angular size shrinks with distance")
	# pico_font_px
	_assert(Tokens.pico_font_px("display_l") == 40, "pico_font_px display_l")
	_assert(Tokens.pico_font_px("headline_m") == 20, "pico_font_px headline_m")
	_assert(Tokens.pico_font_px("title_s") == 14, "pico_font_px title_s")
	_assert(Tokens.pico_font_px("body_s") == 12, "pico_font_px body_s")
	_assert(Tokens.pico_font_px("nope") == Tokens.MIN_FONT_PX, "pico_font_px unknown falls back to 12")


func _test_theme_aliases() -> void:
	# Existing constants must not change (tests elsewhere depend on them).
	_assert(ThemeHelper.BODY_FONT_MID_PX == 18, "VisionOSTheme keeps BODY_FONT_MID_PX == 18")
	_assert(ThemeHelper.BODY_FONT_WALL_25M_PX == 26, "VisionOSTheme keeps BODY_FONT_WALL_25M_PX == 26")
	_assert(ThemeHelper.BODY_FONT_FAR_32M_PX == 34, "VisionOSTheme keeps BODY_FONT_FAR_32M_PX == 34")
	_assert(ThemeHelper.GAZE_TARGET_MIN_PX == 66, "VisionOSTheme keeps GAZE_TARGET_MIN_PX == 66")
	# New PICO aliases.
	_assert(ThemeHelper.PICO_MIN_FONT_PX == 12, "theme PICO min font alias is 12")
	_assert(ThemeHelper.PICO_HOTSPOT_DP == 56, "theme PICO hotspot alias is 56")
	_assert(ThemeHelper.PICO_MOTION_FEEDBACK_MS == 300, "theme PICO feedback alias is 300")
	_assert(ThemeHelper.PICO_MOTION_TRANSITION_MIN_MS == 300 and ThemeHelper.PICO_MOTION_TRANSITION_MAX_MS == 800, "theme PICO transition aliases 300-800")
	_assert(ThemeHelper.PICO_TOOLBAR_ELEVATION_DP == 16, "theme PICO toolbar elevation alias 16")
	_assert(ThemeHelper.PICO_AUGMENT_MARGIN_DP == 32, "theme PICO augment margin alias 32")
	_assert(ThemeHelper.PICO_SNACK_BOTTOM_DP == 32, "theme PICO snack margin alias 32")
	_assert(ThemeHelper.PICO_SNACK_AUTO_DISMISS_MS == 4000, "theme PICO snack dismiss alias 4000")
	# Theme helper delegates to the token store.
	_assert(ThemeHelper.pico_font_px("body_m") == Tokens.FONT_BODY_M_PX, "theme pico_font_px delegates to tokens")
	_assert(ThemeHelper.pico_font_px("headline_l") == 24, "theme pico_font_px headline_l == 24")
	_assert(ThemeHelper.pico_font_px("unknown") == 12, "theme pico_font_px unknown is 12")
	_assert(ThemeHelper.clamp_font_px_pico(10) == 12 and ThemeHelper.clamp_font_px_pico(18) == 18, "theme clamp_font_px_pico")


func _test_motion_reduced() -> void:
	_assert(Motion.PICO_FEEDBACK_MS == 300, "motion PICO feedback token is 300")
	_assert(Motion.PICO_TRANSITION_MIN_MS == 300 and Motion.PICO_TRANSITION_MAX_MS == 800, "motion PICO transition range 300-800")
	_assert(Motion.PICO_REDUCED_MS == 120, "motion PICO reduced token is 120")
	_assert(is_equal_approx(Motion.pico_duration_sec("feedback"), 0.3), "pico_duration_sec feedback")
	_assert(is_equal_approx(Motion.pico_duration_sec("transition"), 0.8), "pico_duration_sec transition")
	_assert(is_equal_approx(Motion.pico_duration_sec("reduced"), 0.12), "pico_duration_sec reduced")
	# reduced_motion shortens large transitions and leaves small feedback untouched.
	Motion.reduced_motion = false
	var full: float = float(Motion._duration(0.8))
	var small: float = float(Motion._duration(0.2))
	_assert(is_equal_approx(full, 0.8), "full motion keeps an 800 ms transition")
	_assert(is_equal_approx(small, 0.2), "full motion keeps a 200 ms feedback")
	Motion.reduced_motion = true
	var reduced_full: float = float(Motion._duration(0.8))
	var reduced_small: float = float(Motion._duration(0.2))
	_assert(reduced_full <= Motion.PICO_REDUCED_MS / 1000.0 + 0.0001, "reduced motion shortens large transitions (got %.3f)" % reduced_full)
	_assert(reduced_full < full, "reduced motion is shorter than full motion for transitions")
	_assert(reduced_small <= 0.12 + 0.0001, "reduced motion keeps feedback short")
	Motion.reduced_motion = false


func _test_no_sub12_font_overrides() -> void:
	# Catch add_theme_font_size_override("<item>", 8..11) in the touched files.
	var re := RegEx.new()
	var err := re.compile("add_theme_font_size_override\\(\\s*\"[^\"]+\"\\s*,\\s*(\\d+)\\s*\\)")
	_assert(err == OK, "font override regex compiles")
	if err != OK:
		return
	for path in FONT_AUDITED_FILES:
		var f := FileAccess.open(path, FileAccess.READ)
		_assert(f != null, "can read %s" % path)
		if f == null:
			continue
		var text := f.get_as_text()
		f.close()
		var line_no := 0
		for line in text.split("\n"):
			line_no += 1
			for m in re.search_all(line):
				var px := int(m.get_string(1))
				_assert(px >= 12, "%s:%d font override %d px is below the PICO 12 px minimum" % [path, line_no, px])
	# The specific historic exceptions must be gone.
	var renderer := _read_file("res://scripts/ui/spatial_ui_renderer_2d.gd")
	_assert(not renderer.contains("add_theme_font_size_override(\"font_size\", 10)"), "renderer code tag no longer uses 10 px")
	var web := _read_file("res://scripts/ui/spatial_web_panel_3d.gd")
	_assert(not web.contains("add_theme_font_size_override(\"font_size\", 11"), "web panel no longer uses 11 px")
	_assert(web.contains("add_theme_font_size_override(\"font_size\", 12) # PICO minimum"), "web panel badge/hint use 12 px tokens")


func _test_hotspots() -> void:
	_assert(Tokens.hotspot_ok(56), "56 dp meets the hotspot floor")
	_assert(Tokens.hotspot_ok(66), "66 dp meets the hotspot floor")
	_assert(not Tokens.hotspot_ok(55), "55 dp is below the hotspot floor")
	_assert(not Tokens.hotspot_ok(38), "38 px compact buttons are below the hotspot floor")
	_assert(not Tokens.hotspot_ok(40), "40 px compact buttons are below the hotspot floor")
	# The web/PDF toolbar keeps the project's 66 px ergonomic floor (>= 56 dp).
	_assert(66.0 >= float(Tokens.HOTSPOT_DP), "web toolbar 66 px >= PICO 56 dp hotspot")
	# 56 dp at 1 m stays comfortably above the 3 deg target rule.
	var deg_56dp: float = Tokens.angular_size_deg(0.056, 1.0)
	_assert(deg_56dp >= 3.0, "56 mm at 1 m subtends >= 3 deg (got %.2f)" % deg_56dp)


func _test_cross_platform_guidelines() -> void:
	# Convergence round: visionOS 60 pt targets / Meta 14 px floor + 48 dp compact
	# targets / PICO 56 dp floor; asymmetric hover; soft whites (no #FFFFFF glare).
	_assert(ThemeHelper.TEXT_MIN_PX == 14, "cross-platform legibility floor is 14 px (Meta)")
	_assert(ThemeHelper.TEXT_READING_PX == 18, "comfortable reading size is 18 px")
	_assert(ThemeHelper.SPATIAL_TARGET_MIN_PX == 60, "primary spatial target is 60 px/pt/dp")
	_assert(ThemeHelper.SPATIAL_TARGET_COMPACT_PX == 48, "compact spatial target is 48 px/dp")
	_assert(is_equal_approx(ThemeHelper.HOVER_FADE_IN_SEC, 0.07) and is_equal_approx(ThemeHelper.HOVER_FADE_OUT_SEC, 0.14), "hover timing is asymmetric 70/140 ms")
	_assert(not ThemeHelper.PRIMARY_PILL_HOVER.is_equal_approx(Color(1.0, 1.0, 1.0, 1.0)), "primary pill hover avoids pure #FFFFFF")
	_assert(ThemeHelper.PRIMARY_PILL_HOVER.v > ThemeHelper.PRIMARY_PILL_BG.v, "primary pill hover is lighter than rest")
	_assert(is_equal_approx(Motion.HOVER_IN_SEC, ThemeHelper.HOVER_FADE_IN_SEC) and is_equal_approx(Motion.HOVER_OUT_SEC, ThemeHelper.HOVER_FADE_OUT_SEC), "motion hover tokens match theme")
	Motion.reduced_motion = false
	_assert(is_equal_approx(Motion.anim_sec(0.14), 0.14), "anim_sec keeps normal duration")
	Motion.reduced_motion = true
	_assert(is_equal_approx(Motion.anim_sec(0.14), 0.0), "anim_sec snaps to 0 under reduced motion")
	Motion.reduced_motion = false
	var ring: StyleBoxFlat = ThemeHelper.make_focus_ring_style(ThemeHelper.TEXT_PRIMARY, 12, 2, 3.0)
	_assert(ring != null and ring.border_width_left >= 2 and ring.draw_center == false, "focus ring is an outer-only 2 px ring")
	var glass: StyleBoxFlat = ThemeHelper.make_unified_glass_style(true, 999)
	_assert(glass != null and glass.corner_radius_top_left == 999 and glass.shadow_size > 0, "unified glass pill has radius + shadow")
	_assert(glass.bg_color.a >= 0.88 and glass.bg_color.a < 1.0, "glass pill stays translucent for MR")
	var selected: StyleBoxFlat = ThemeHelper.make_selected_style()
	_assert(selected != null and selected.border_width_left == 3, "selected state uses a 3 px indicator, not color alone")
	var scrim: StyleBoxFlat = ThemeHelper.make_scrim_style()
	_assert(scrim != null and scrim.bg_color.a < 1.0, "modal scrim dims background content")


func _read_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text