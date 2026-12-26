class_name VisionOSTheme extends RefCounted

const PicoTokens = preload("res://scripts/ui/pico_ui_tokens.gd")

const SKY := Color(0.80, 0.88, 0.97, 1.0)
const LAVENDER := Color(0.82, 0.87, 0.95, 1.0)
const MINT := Color(0.2902, 0.8706, 0.5020, 1.0)
const ACCENT := Color(1.0, 0.1882, 0.2824, 1.0)

# --- Aeri (ytm-rs) warm plum-obsidian MR design tokens ----------------------
const BG_OBSIDIAN := Color(0.0471, 0.0392, 0.0549, 1.0) # #0C0A0E
const BG_WELL := Color(0.0353, 0.0275, 0.0431, 1.0) # #09070B
const SURFACE_BASE := Color(0.1098, 0.0941, 0.1255, 1.0) # #1C1820
const SURFACE_MENU := Color(0.1490, 0.1333, 0.1647, 1.0) # #26222A
const SURFACE_CARD := Color(0.0902, 0.0745, 0.1137, 1.0) # #17131D
const TEXT_MUTED_AA := Color(0.6039, 0.5804, 0.6510, 1.0) # #9A94A6 (>= 4.5:1 on surface base)
const SURFACE_SIDEBAR := Color(0.0, 0.0, 0.0, 0.32)
const SURFACE_DRAWER := Color(0.0, 0.0, 0.0, 0.42)
const GLASS_BASE := Color(0.0471, 0.0392, 0.0549, 0.88)
const TEXT_PRIMARY := Color(0.9490, 0.9412, 0.9608, 1.0) # #F2F0F5
const TEXT_SECONDARY := Color(0.6980, 0.6745, 0.7294, 1.0) # #B2ACBA
const TEXT_MUTED := Color(0.6039, 0.5804, 0.6510, 1.0) # #9A94A6 (AA on dark surfaces)
const TEXT_ON_LIGHT := Color(0.0588, 0.0588, 0.0588, 1.0) # #0F0F0F
const TEXT_DISABLED := Color(0.9490, 0.9412, 0.9608, 0.55)
const ACCENT_PRIMARY := Color(1.0, 0.1882, 0.2824, 1.0) # #FF3048
const ACCENT_HOVER := Color(1.0, 0.3020, 0.3804, 1.0) # #FF4D61
const ACCENT_SOFT := Color(1.0, 0.1882, 0.2824, 0.18)
const PRIMARY_PILL_BG := Color(0.9412, 0.9412, 0.9412, 1.0) # #F0F0F0
const PRIMARY_PILL_HOVER := Color(0.9804, 0.9765, 0.9843, 1.0) # #FAF9FB (soft white, avoids #FFFFFF glare)
const SEMANTIC_OK := Color(0.2902, 0.8706, 0.5020, 1.0) # #4ADE80
const SEMANTIC_WARN := Color(1.0, 0.7020, 0.2784, 1.0) # #FFB347
const SEMANTIC_ERROR := Color(1.0, 0.3608, 0.4235, 1.0) # #FF5C6C
const SEMANTIC_LINK := Color(0.2431, 0.6510, 1.0, 1.0) # #3EA6FF
const BORDER_SPECULAR := Color(0.9490, 0.9412, 0.9608, 0.14)
const BORDER_SUBTLE := Color(0.9490, 0.9412, 0.9608, 0.08)
const CONTENT_MARGIN := 8.0
## Modal/overlay scrim for focused surfaces and Spotlight.
const SCRIM_BG := Color(0.0353, 0.0275, 0.0431, 0.72)

# --- Cross-platform spatial UI convergence (visionOS / PICO OS / Meta) ------
## Meta Horizon OS: 14 px is the legibility floor; 18 px is comfortable reading.
## PICO OS: 16 dmm minimum / 20 dmm recommended (~12.5 / 16 pt); visionOS default 17 pt.
const TEXT_MIN_PX := 14
const TEXT_READING_PX := 18
## visionOS 60 pt buttons/targets, Meta 60 dp primary hand targets, PICO 56 dp floor.
const SPATIAL_TARGET_MIN_PX := 60
## Meta Horizon OS compact hit target floor (48 dp).
const SPATIAL_TARGET_COMPACT_PX := 48
## Meta asymmetric hover timing: react fast, release slower to avoid peripheral flicker.
const HOVER_FADE_IN_SEC := 0.07
const HOVER_FADE_OUT_SEC := 0.14

# --- Ergonomic constants (T5 gaze targets + P2 readability) -----------------
## Minimum gaze/pinch target size: 3 degrees at 1.25 m of arm's-length UI.
const GAZE_TARGET_MIN_PX := 66
## Minimum gap between two interactive targets: >= 1 degree (>= 12 mm @ 1.25 m).
const TARGET_SPACING_MIN_PX := 22
## Body copy sizes for the three canonical reading distances.
const BODY_FONT_MID_PX := 18
const BODY_FONT_WALL_25M_PX := 26
const BODY_FONT_FAR_32M_PX := 34

# --- PICO Design Token aliases (non-breaking, additive) -----------------------
## PICO minimum font floor (12 sp) for legible text; VisionOSTheme keeps 18 px floor for body.
const PICO_MIN_FONT_PX := 12
## PICO hotspot target (56 dp) for primary interactive controls.
const PICO_HOTSPOT_DP := 56
## PICO motion feedback ceiling (< 300 ms).
const PICO_MOTION_FEEDBACK_MS := 300
## PICO transition range for large/framework elements (300–800 ms).
const PICO_MOTION_TRANSITION_MIN_MS := 300
const PICO_MOTION_TRANSITION_MAX_MS := 800
## PICO toolbar elevation (16 dp).
const PICO_TOOLBAR_ELEVATION_DP := 16
## PICO augment margin from window edge (≤ 32 dp).
const PICO_AUGMENT_MARGIN_DP := 32
## PICO snack bottom margin (32 dp) and auto-dismiss (4 s).
const PICO_SNACK_BOTTOM_DP := 32
const PICO_SNACK_AUTO_DISMISS_MS := 4000

## Control class names that share the Button theme item namespace.
const TOGGLE_TYPES: PackedStringArray = ["CheckBox", "CheckButton"]
const SLIDER_TYPES: PackedStringArray = ["HSlider", "VSlider"]


## Body font size that stays legible at the given viewing distance.
static func recommended_font_px_for_distance(distance_m: float) -> int:
	if distance_m <= 1.4:
		return BODY_FONT_MID_PX
	if distance_m <= 2.6:
		return BODY_FONT_WALL_25M_PX
	return BODY_FONT_FAR_32M_PX


## PICO typography token by name (delegates to PicoUiTokens via preload so a
## stale global class cache can never break theme loading).
## token: "display_l" | "display_m" | "display_s" | "headline_l" | "headline_m" |
##        "headline_s" | "title_l" | "title_m" | "title_s" | "label_l" | "label_m" |
##        "body_l" | "body_m" | "body_s"
static func pico_font_px(token: String) -> int:
	return PicoTokens.pico_font_px(token)


## Clamp a font size to the PICO minimum (12 px). Does not affect VisionOSTheme's 18 px body floor.
static func clamp_font_px_pico(px: int) -> int:
	return maxi(px, PICO_MIN_FONT_PX)


## Raises a button to the minimum gaze-target size and body font floor so it
## can be hit comfortably with a direct poke or a short ray-pinch.
static func enforce_button_ergonomics(btn: Button, min_px: int = GAZE_TARGET_MIN_PX) -> void:
	if btn == null:
		return
	var target: float = float(maxi(min_px, 1))
	btn.custom_minimum_size = Vector2(
		maxf(btn.custom_minimum_size.x, target),
		maxf(btn.custom_minimum_size.y, target)
	)
	if btn.get_theme_font_size("font_size") < BODY_FONT_MID_PX:
		btn.add_theme_font_size_override("font_size", BODY_FONT_MID_PX)


static func make_platter_style(color: Color, radius: int = 22) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_bg_color(color.lerp(GLASS_BASE, 0.35))
	style.set_border_width_all(1)
	style.set_border_color(BORDER_SPECULAR)
	style.set_corner_radius_all(radius)
	style.content_margin_left = CONTENT_MARGIN
	style.content_margin_top = CONTENT_MARGIN
	style.content_margin_right = CONTENT_MARGIN
	style.content_margin_bottom = CONTENT_MARGIN
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	style.shadow_size = 10
	style.set_anti_aliased(true)
	style.set_corner_detail(4)
	return style

static func make_glass_style(color: Color, alpha: float = 0.86, radius: int = 28) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_bg_color(Color(color.r, color.g, color.b, alpha))
	style.set_border_width_all(1)
	style.set_border_color(BORDER_SUBTLE)
	style.set_corner_radius_all(radius)
	style.content_margin_left = CONTENT_MARGIN + 4.0
	style.content_margin_top = CONTENT_MARGIN + 4.0
	style.content_margin_right = CONTENT_MARGIN + 4.0
	style.content_margin_bottom = CONTENT_MARGIN + 4.0
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.18)
	style.shadow_size = 8
	style.set_anti_aliased(true)
	style.set_corner_detail(6)
	return style

static func _flat_style(
	bg: Color,
	border: Color,
	radius: int,
	margin: Vector4,
	border_width: int = 1
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_bg_color(bg)
	style.set_border_width_all(border_width)
	style.set_border_color(border)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin.x
	style.content_margin_top = margin.y
	style.content_margin_right = margin.z
	style.content_margin_bottom = margin.w
	style.set_anti_aliased(true)
	style.set_corner_detail(4)
	return style

static func _focus_ring(accent: Color, radius: int = 12) -> StyleBoxFlat:
	var ring := StyleBoxFlat.new()
	ring.set_bg_color(Color(0, 0, 0, 0))
	ring.set_draw_center(false)
	ring.set_border_width_all(1)
	ring.set_border_color(accent)
	ring.set_corner_radius_all(radius)
	ring.set_expand_margin_all(3.0)
	ring.set_anti_aliased(true)
	ring.set_corner_detail(4)
	return ring

static func _circle_texture(
	size: int,
	fill: Color,
	edge: Color,
	edge_width: float = 2.0
) -> ImageTexture:
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	var outer := half - 0.5
	var inner := outer - edge_width
	for y in size:
		for x in size:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - Vector2(half, half)
			var dist := p.length()
			var aa_outer := clampf(1.0 - (dist - outer), 0.0, 1.0)
			var aa_inner := clampf(1.0 - (dist - inner), 0.0, 1.0) if inner > 0.0 else 0.0
			if aa_outer <= 0.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			# Ring (edge) on the outside, fill on the inside, anti-aliased both.
			var ring := clampf(aa_outer - aa_inner, 0.0, 1.0)
			var col := fill.lerp(edge, ring)
			img.set_pixel(x, y, Color(col.r, col.g, col.b, aa_outer * col.a))
	return ImageTexture.create_from_image(img)

static func _switch_texture(
	width: int,
	height: int,
	on: bool,
	track_off: Color,
	track_on: Color,
	knob: Color
) -> ImageTexture:
	var img := Image.create_empty(width, height, false, Image.FORMAT_RGBA8)
	var half_h := float(height) * 0.5
	var track_r := half_h - 0.5
	var knob_r := track_r - 2.0
	var knob_cx := knob_r + half_h if not on else float(width) - knob_r - half_h
	var track := track_on if on else track_off
	for y in height:
		for x in width:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			# Rounded track: clamped distance to the capsule spine.
			var q := Vector2(clampf(p.x, half_h, float(width) - half_h), half_h)
			var aa_track := clampf(1.0 - ((p - q).length() - track_r), 0.0, 1.0)
			var aa_knob := clampf(1.0 - ((p - Vector2(knob_cx, half_h)).length() - knob_r), 0.0, 1.0)
			img.set_pixel(x, y, Color(0, 0, 0, 0))
			# Draw the track at < 0.5, then the opaque knob over it.
			var a := aa_track * track.a
			if a > 0.0:
				img.set_pixel(x, y, Color(track.r, track.g, track.b, a))
			if aa_knob > 0.0:
				img.set_pixel(x, y, Color(knob.r, knob.g, knob.b, aa_knob * knob.a))
	return ImageTexture.create_from_image(img)

static func _check_texture(
	size: int,
	checked: bool,
	box_color: Color,
	mark: Color
) -> ImageTexture:
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	var box_r := half - 1.0
	var stroke := 2.0
	var inner := box_r - stroke
	var a0 := Vector2(-box_r * 0.62, 0.0)
	var b0 := Vector2(-box_r * 0.18, box_r * 0.45)
	var c0 := Vector2(box_r * 0.62, -box_r * 0.48)
	var sw := float(size) * 0.14
	for y in size:
		for x in size:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - Vector2(half, half)
			var q := Vector2(clampf(p.x, -box_r, box_r), clampf(p.y, -box_r, box_r))
			var aa_box := clampf(1.0 - (p - q).length(), 0.0, 1.0)
			var q_in := Vector2(clampf(p.x, -inner, inner), clampf(p.y, -inner, inner))
			var aa_in := clampf(1.0 - (p - q_in).length(), 0.0, 1.0)
			# Checked = accent-filled rounded box; unchecked = hollow ring only.
			var col := box_color
			var a: float = aa_in if checked else clampf(aa_box - aa_in, 0.0, 1.0)
			var c := Color(col.r, col.g, col.b, a * col.a)
			img.set_pixel(x, y, c)
	for y in size:
		for x in size:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - Vector2(half, half)
			var d := minf(_seg_dist(p, a0, b0), _seg_dist(p, b0, c0))
			var t := clampf((sw * 0.5 + 0.5) - d, 0.0, 1.0)
			if t <= 0.0:
				continue
			# Source-over composite of the mark onto whatever is underneath.
			var cur := img.get_pixel(x, y)
			var out_a := cur.a * (1.0 - t) + t * mark.a
			if out_a <= 0.0001:
				continue
			var r := (cur.r * cur.a * (1.0 - t) + mark.r * t * mark.a) / out_a
			var g := (cur.g * cur.a * (1.0 - t) + mark.g * t * mark.a) / out_a
			var b := (cur.b * cur.a * (1.0 - t) + mark.b * t * mark.a) / out_a
			img.set_pixel(x, y, Color(r, g, b, out_a))
	return ImageTexture.create_from_image(img)

static func _seg_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 <= 0.0001:
		return (p - a).length()
	return (p - (a + ab * clampf((p - a).dot(ab) / len2, 0.0, 1.0))).length()

static func make_button_theme(accent: Color) -> Theme:
	var theme := Theme.new()
	# Comfortable content margins: together with the body font this keeps every
	# themed button at (or above) the 44-48 px ergonomic height floor.
	var margin := Vector4(18.0, 14.0, 18.0, 14.0)
	var pill_radius: int = 16

	# Aeri borderless translucent fill ladder (0.05..0.24, zero inner borders).
	# Pressed/hover-pressed pick up the supplied accent as a 1 px feedback edge.
	var accent_edge := Color(accent.r, accent.g, accent.b, 0.55)
	var normal := _flat_style(
		Color(1.0, 1.0, 1.0, 0.10),
		Color(0.0, 0.0, 0.0, 0.0),
		pill_radius,
		margin,
		0
	)
	var hover := _flat_style(
		Color(1.0, 1.0, 1.0, 0.18),
		Color(0.0, 0.0, 0.0, 0.0),
		pill_radius,
		margin,
		0
	)
	var pressed := _flat_style(
		Color(1.0, 1.0, 1.0, 0.24),
		accent_edge,
		pill_radius,
		margin,
		1
	)
	var hover_pressed := _flat_style(
		Color(1.0, 1.0, 1.0, 0.26),
		accent_edge,
		pill_radius,
		margin,
		1
	)
	var disabled := _flat_style(
		Color(1.0, 1.0, 1.0, 0.05),
		Color(0.0, 0.0, 0.0, 0.0),
		pill_radius,
		margin,
		0
	)
	var focus := make_focus_ring_style(TEXT_PRIMARY, pill_radius, 2, 3.0)

	theme.set_stylebox("normal", "Button", normal)
	theme.set_stylebox("hover", "Button", hover)
	theme.set_stylebox("pressed", "Button", pressed)
	theme.set_stylebox("hover_pressed", "Button", hover_pressed)
	theme.set_stylebox("disabled", "Button", disabled)
	theme.set_stylebox("focus", "Button", focus)
	# Non-RTL layouts, mirrored variants of the same styleboxes.
	theme.set_stylebox("normal_mirrored", "Button", normal)
	theme.set_stylebox("hover_mirrored", "Button", hover)
	theme.set_stylebox("pressed_mirrored", "Button", pressed)
	theme.set_stylebox("hover_pressed_mirrored", "Button", hover_pressed)
	theme.set_stylebox("disabled_mirrored", "Button", disabled)
	theme.set_stylebox("focus_mirrored", "Button", focus)

	theme.set_color("font_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_hover_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_pressed_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_hover_pressed_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_focus_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_disabled_color", "Button", TEXT_DISABLED)
	theme.set_color("font_outline_color", "Button", Color(0, 0, 0, 0))

	theme.set_constant("h_separation", "Button", 14)
	theme.set_constant("icon_max_width", "Button", 0)
	theme.set_constant("outline_size", "Button", 0)
	theme.set_constant("align_to_largest_stylebox", "Button", 0)
	# Icons only; no embeded bitmaps shipped for this port.
	theme.set_icon("icon", "Button", null)

	return theme

static func make_slider_theme(accent: Color) -> Theme:
	var theme := Theme.new()
	var thickness := 6.0
	var margins := Vector4(0.0, thickness * 0.5, 0.0, thickness * 0.5)

	var track := _flat_style(
		Color(0.07, 0.08, 0.10, 0.72),
		Color(1.0, 1.0, 1.0, 0.14),
		roundi(thickness * 0.5),
		margins,
		1
	)
	var grabber_area := _flat_style(
		Color(accent.r, accent.g, accent.b, 0.85),
		Color(1.0, 1.0, 1.0, 0.24),
		roundi(thickness * 0.5),
		margins,
		1
	)
	var grabber_area_highlight := _flat_style(
		Color(accent.r, accent.g, accent.b, 1.0),
		Color(1.0, 1.0, 1.0, 0.38),
		roundi(thickness * 0.5),
		margins,
		1
	)
	var knob_size := 24
	var grabber := _circle_texture(knob_size, accent, Color(1.0, 1.0, 1.0, 1.0), 2.0)
	var grabber_highlight := _circle_texture(
		knob_size,
		accent.lerp(Color(1.0, 1.0, 1.0, 1.0), 0.18),
		Color(1.0, 1.0, 1.0, 1.0),
		2.0
	)
	var grabber_disabled := _circle_texture(
		knob_size,
		Color(0.38, 0.40, 0.46, 0.85),
		Color(1.0, 1.0, 1.0, 0.35),
		2.0
	)

	for slider_type in SLIDER_TYPES:
		theme.set_stylebox("slider", slider_type, track)
		theme.set_stylebox("grabber_area", slider_type, grabber_area)
		theme.set_stylebox("grabber_area_highlight", slider_type, grabber_area_highlight)
		theme.set_icon("grabber", slider_type, grabber)
		theme.set_icon("grabber_highlight", slider_type, grabber_highlight)
		theme.set_icon("grabber_disabled", slider_type, grabber_disabled)
		theme.set_constant("center_grabber", slider_type, 1)

	return theme

static func make_toggle_theme(accent: Color) -> Theme:
	var theme := Theme.new()
	var margin := Vector4(6.0, 4.0, 8.0, 4.0)

	var normal := _flat_style(
		Color(0, 0, 0, 0),
		Color(1.0, 1.0, 1.0, 0.16),
		12,
		margin,
		1
	)
	var pressed := _flat_style(
		Color(accent.r, accent.g, accent.b, 0.22),
		Color(1.0, 1.0, 1.0, 0.32),
		12,
		margin,
		1
	)
	var hover := _flat_style(
		Color(1.0, 1.0, 1.0, 0.08),
		Color(1.0, 1.0, 1.0, 0.24),
		12,
		margin,
		1
	)
	var hover_pressed := _flat_style(
		Color(accent.r, accent.g, accent.b, 0.28),
		Color(1.0, 1.0, 1.0, 0.40),
		12,
		margin,
		1
	)
	var disabled := _flat_style(
		Color(0, 0, 0, 0),
		Color(1.0, 1.0, 1.0, 0.08),
		12,
		margin,
		1
	)
	var focus := make_focus_ring_style(TEXT_PRIMARY, 12, 2, 3.0)

	# CheckBox icon set: rounded box with / without a check mark.
	var box_unchecked := _check_texture(24, false, Color(1.0, 1.0, 1.0, 0.35), TEXT_PRIMARY)
	var box_unchecked_disabled := _check_texture(24, false, Color(1.0, 1.0, 1.0, 0.10), TEXT_DISABLED)
	var box_checked := _check_texture(24, true, accent, Color(1.0, 1.0, 1.0, 1.0))
	var box_grey := Color(0.42, 0.44, 0.50, 0.85)
	var box_checked_disabled := _check_texture(24, true, box_grey, Color(1.0, 1.0, 1.0, 0.55))

	# CheckButton icon set: pill switch with a knob.
	var white := Color(1.0, 1.0, 1.0, 1.0)
	var track_grey := Color(0.30, 0.33, 0.40, 0.80)
	var disabled_grey := Color(0.22, 0.24, 0.28, 0.60)
	var sw_on := _switch_texture(42, 24, true, accent, accent, white)
	var sw_off := _switch_texture(42, 24, false, track_grey, accent, white)
	var sw_on_disabled := _switch_texture(42, 24, true, accent, accent, Color(1, 1, 1, 0.55))
	var sw_off_disabled := _switch_texture(42, 24, false, disabled_grey, accent, Color(1, 1, 1, 0.55))

	for toggle_type in TOGGLE_TYPES:
		theme.set_stylebox("normal", toggle_type, normal)
		theme.set_stylebox("pressed", toggle_type, pressed)
		theme.set_stylebox("disabled", toggle_type, disabled)
		theme.set_stylebox("hover", toggle_type, hover)
		theme.set_stylebox("hover_pressed", toggle_type, hover_pressed)
		theme.set_stylebox("focus", toggle_type, focus)

		theme.set_color("font_color", toggle_type, TEXT_PRIMARY)
		theme.set_color("font_hover_color", toggle_type, TEXT_PRIMARY)
		theme.set_color("font_pressed_color", toggle_type, TEXT_PRIMARY)
		theme.set_color("font_hover_pressed_color", toggle_type, TEXT_PRIMARY)
		theme.set_color("font_focus_color", toggle_type, TEXT_PRIMARY)
		theme.set_color("font_disabled_color", toggle_type, TEXT_DISABLED)
		theme.set_color("font_outline_color", toggle_type, Color(0, 0, 0, 0))

		theme.set_constant("h_separation", toggle_type, 8)
		theme.set_constant("check_v_offset", toggle_type, 0)
		theme.set_constant("outline_size", toggle_type, 0)

	# CheckBox: checked / unchecked (+ disabled, and the RTL-mirrored leftovers).
	theme.set_icon("checked", "CheckBox", box_checked)
	theme.set_icon("unchecked", "CheckBox", box_unchecked)
	theme.set_icon("checked_disabled", "CheckBox", box_checked_disabled)
	theme.set_icon("unchecked_disabled", "CheckBox", box_unchecked_disabled)

	# CheckButton: pill switch, drawn left / right of the label per layout direction.
	theme.set_icon("checked", "CheckButton", sw_on)
	theme.set_icon("unchecked", "CheckButton", sw_off)
	theme.set_icon("checked_disabled", "CheckButton", sw_on_disabled)
	theme.set_icon("unchecked_disabled", "CheckButton", sw_off_disabled)
	theme.set_icon("checked_mirrored", "CheckButton", sw_off)
	theme.set_icon("unchecked_mirrored", "CheckButton", sw_on)
	theme.set_icon("checked_disabled_mirrored", "CheckButton", sw_off_disabled)
	theme.set_icon("unchecked_disabled_mirrored", "CheckButton", sw_on_disabled)

	# Radio mode (the same CheckBox with radio_resource assigned).
	var radio_on := _circle_texture(24, accent, Color(1.0, 1.0, 1.0, 1.0), 2.5)
	var radio_off := _circle_texture(24, Color(0, 0, 0, 0), Color(1.0, 1.0, 1.0, 0.35), 2.5)
	var radio_grey := Color(0.42, 0.44, 0.50, 0.85)
	var radio_on_disabled := _circle_texture(24, radio_grey, Color(1.0, 1.0, 1.0, 0.55), 2.5)
	var radio_off_disabled := _circle_texture(24, Color(0, 0, 0, 0), Color(1.0, 1.0, 1.0, 0.10), 2.5)

	theme.set_icon("radio_checked", "CheckBox", radio_on)
	theme.set_icon("radio_unchecked", "CheckBox", radio_off)
	theme.set_icon("radio_checked_disabled", "CheckBox", radio_on_disabled)
	theme.set_icon("radio_unchecked_disabled", "CheckBox", radio_off_disabled)

	return theme


# --- Aeri (ytm-rs) reusable stylebox helpers -------------------------------

static func make_primary_pill_style(hover: bool = false, margin: Vector4 = Vector4(18.0, 10.0, 18.0, 10.0)) -> StyleBoxFlat:
	return _flat_style(PRIMARY_PILL_HOVER if hover else PRIMARY_PILL_BG, Color(0, 0, 0, 0), 999, margin, 0)


static func make_danger_pill_style(hover: bool = false, margin: Vector4 = Vector4(18.0, 10.0, 18.0, 10.0)) -> StyleBoxFlat:
	return _flat_style(ACCENT_HOVER if hover else ACCENT_PRIMARY, Color(0, 0, 0, 0), 999, margin, 0)


static func make_chip_style(selected: bool, margin: Vector4 = Vector4(12.0, 8.0, 12.0, 8.0)) -> StyleBoxFlat:
	if selected:
		return _flat_style(TEXT_PRIMARY, Color(0, 0, 0, 0), 10, margin, 0)
	return _flat_style(Color(1.0, 1.0, 1.0, 0.09), Color(0, 0, 0, 0), 10, margin, 0)


static func make_nav_row_style(active: bool, hovered: bool = false, margin: Vector4 = Vector4(12.0, 8.0, 12.0, 8.0)) -> StyleBoxFlat:
	var bg := Color(1.0, 1.0, 1.0, 0.10 if active else (0.05 if hovered else 0.0))
	var sb := _flat_style(bg, Color(0, 0, 0, 0), 11, margin, 0)
	if active:
		sb.border_width_left = 3
		sb.border_color = ACCENT_PRIMARY
	return sb


static func make_input_style(focused: bool = false, margin: Vector4 = Vector4(16.0, 10.0, 16.0, 10.0)) -> StyleBoxFlat:
	var bg := Color(1.0, 1.0, 1.0, 0.14 if focused else 0.09)
	var border := Color(1.0, 1.0, 1.0, 0.25) if focused else Color(0, 0, 0, 0)
	return _flat_style(bg, border, 999, margin, 1 if focused else 0)


static func make_panel_surface_style(elevated: bool = false, radius: int = 14, margin: float = 10.0) -> StyleBoxFlat:
	var bg := SURFACE_MENU if elevated else SURFACE_BASE
	return _flat_style(bg, BORDER_SUBTLE, radius, Vector4(margin, margin, margin, margin), 1)


static func make_well_style(radius: int = 10, margin: float = 10.0) -> StyleBoxFlat:
	return _flat_style(BG_WELL, Color(0, 0, 0, 0), radius, Vector4(margin, margin, margin, margin), 0)


# --- Unified UI kit (Aeri / Plum Obsidian presentation) ---------------------

## High-visibility focus ring shared by panels, cards and project controls.
static func make_focus_ring_style(
	accent: Color = ACCENT_PRIMARY,
	radius: int = 12,
	width: int = 2,
	expand: float = 3.0
) -> StyleBoxFlat:
	var ring := _flat_style(Color(0, 0, 0, 0), accent, radius, Vector4.ZERO, width)
	ring.set_draw_center(false)
	ring.set_border_width_all(width)
	ring.set_expand_margin_all(expand)
	# Dark outer halo keeps the light ring legible over bright passthrough/glass.
	ring.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	ring.shadow_size = 3
	return ring


## One card/panel surface for every native surface (project panels, orb cards,
## tool cards): plum surface + specular hairline, optional elevated state.
static func make_unified_card_style(
	elevated: bool = false,
	radius: int = 24,
	margin_h: float = 0.0,
	margin_v: float = 0.0
) -> StyleBoxFlat:
	var base: Color = SURFACE_MENU if elevated else SURFACE_CARD
	var bg := Color(base.r, base.g, base.b, 0.97)
	return _flat_style(bg, BORDER_SPECULAR, radius, Vector4(margin_h, margin_v, margin_h, margin_v), 1)


## Floating glass pill for ornaments, docks and system bars (visionOS glass /
## PICO Cloud Crystal / Meta Horizon OS panel control bar). Keeps a specular
## hairline and soft shadow so the chrome stays readable over passthrough.
static func make_unified_glass_style(
	elevated: bool = true,
	radius: int = 999,
	margin: Vector4 = Vector4(12.0, 8.0, 12.0, 8.0)
) -> StyleBoxFlat:
	var base: Color = SURFACE_MENU if elevated else SURFACE_CARD
	var alpha: float = 0.90 if elevated else 0.94
	var style := _flat_style(Color(base.r, base.g, base.b, alpha), BORDER_SPECULAR, radius, margin, 1)
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.28)
	style.shadow_size = 10
	style.set_anti_aliased(true)
	style.set_corner_detail(8)
	return style


## Selected state with an accent indicator, paired with hover/pressed styles so
## selection is never communicated by color alone (Meta / PICO / visionOS).
static func make_selected_style(
	accent: Color = ACCENT_PRIMARY,
	radius: int = 12,
	margin: Vector4 = Vector4(12.0, 8.0, 12.0, 8.0)
) -> StyleBoxFlat:
	var style := _flat_style(Color(accent.r, accent.g, accent.b, 0.16), Color(accent.r, accent.g, accent.b, 0.58), radius, margin, 1)
	style.border_width_left = 3
	return style


## Modal/overlay scrim surface used behind Spotlight and focused dialogs.
static func make_scrim_style(radius: int = 0) -> StyleBoxFlat:
	return _flat_style(SCRIM_BG, Color(0.0, 0.0, 0.0, 0.0), radius, Vector4.ZERO, 0)


## Applies the unified action hierarchy to any Button:
##  - primary: light pill + dark ink (high contrast primary action)
##  - secondary: translucent ghost pill
##  - destructive: coral pill + dark ink (coral reserved for destruction)
## All variants get a visible focus ring and consistent state colors.
static func apply_unified_button_style(
	btn: Button,
	variant: String = "secondary",
	font_size: int = 18,
	radius: int = 999
) -> void:
	if btn == null:
		return
	var kind := variant.to_lower()
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_size_override("font_size", maxi(font_size, PICO_MIN_FONT_PX))
	var margin := Vector4(18.0, 10.0, 18.0, 10.0)
	var normal_bg: Color
	var hover_bg: Color
	var pressed_bg: Color
	var disabled_bg: Color
	var fg: Color
	var fg_disabled: Color = TEXT_DISABLED
	match kind:
		"primary":
			normal_bg = PRIMARY_PILL_BG
			hover_bg = PRIMARY_PILL_HOVER
			pressed_bg = Color(0.82, 0.82, 0.83, 1.0)
			disabled_bg = Color(1.0, 1.0, 1.0, 0.06)
			fg = TEXT_ON_LIGHT
		"destructive", "danger":
			normal_bg = ACCENT_PRIMARY
			hover_bg = ACCENT_HOVER
			pressed_bg = Color(0.82, 0.13, 0.22, 1.0)
			disabled_bg = Color(1.0, 1.0, 1.0, 0.05)
			fg = TEXT_ON_LIGHT
		_:
			normal_bg = Color(1.0, 1.0, 1.0, 0.10)
			hover_bg = Color(1.0, 1.0, 1.0, 0.18)
			pressed_bg = Color(1.0, 1.0, 1.0, 0.24)
			disabled_bg = Color(1.0, 1.0, 1.0, 0.04)
			fg = TEXT_PRIMARY
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg)
	btn.add_theme_color_override("font_pressed_color", fg)
	btn.add_theme_color_override("font_hover_pressed_color", fg)
	btn.add_theme_color_override("font_focus_color", fg)
	btn.add_theme_color_override("font_disabled_color", fg_disabled)
	btn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0))
	for state_name in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var bg := normal_bg
		if state_name == "hover":
			bg = hover_bg
		elif state_name == "pressed" or state_name == "hover_pressed":
			bg = pressed_bg
		elif state_name == "disabled":
			bg = disabled_bg
		var sb: StyleBoxFlat
		if state_name == "focus":
			sb = make_focus_ring_style(TEXT_PRIMARY, radius, 2, 3.0)
		else:
			sb = _flat_style(bg, Color(0, 0, 0, 0), radius, margin, 0)
		btn.add_theme_stylebox_override(state_name, sb)