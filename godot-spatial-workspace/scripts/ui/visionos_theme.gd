class_name VisionOSTheme extends RefCounted

const SKY := Color(0.80, 0.88, 0.97, 1.0)
const LAVENDER := Color(0.82, 0.87, 0.95, 1.0)
const MINT := Color(0.72, 0.88, 0.82, 1.0)
const ACCENT := Color(0.78, 0.88, 1.0, 1.0)
const GLASS_BASE := Color(0.11, 0.12, 0.15, 0.78)
const TEXT_PRIMARY := Color(0.96, 0.97, 0.99, 1.0)
const TEXT_SECONDARY := Color(0.70, 0.74, 0.80, 0.92)
const TEXT_DISABLED := Color(0.96, 0.97, 0.99, 0.42)
const BORDER_SPECULAR := Color(1.0, 1.0, 1.0, 0.20)
const BORDER_SUBTLE := Color(1.0, 1.0, 1.0, 0.12)
const CONTENT_MARGIN := 8.0

# --- Ergonomic constants (T5 gaze targets + P2 readability) -----------------
## Minimum gaze/pinch target size: 3 degrees at 1.25 m of arm's-length UI.
const GAZE_TARGET_MIN_PX := 66
## Minimum gap between two interactive targets: >= 1 degree (>= 12 mm @ 1.25 m).
const TARGET_SPACING_MIN_PX := 22
## Body copy sizes for the three canonical reading distances.
const BODY_FONT_MID_PX := 18
const BODY_FONT_WALL_25M_PX := 26
const BODY_FONT_FAR_32M_PX := 34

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

static func make_glass_style(color: Color, alpha: float = 0.55, radius: int = 28) -> StyleBoxFlat:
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

	# Neutral visionOS frosted-glass pill states; keep accent available for
	# callers that pass semantic colors without bleeding neon into the chrome.
	var _accent_hint: Color = accent
	var normal := _flat_style(
		Color(1.0, 1.0, 1.0, 0.10),
		Color(1.0, 1.0, 1.0, 0.16),
		pill_radius,
		margin,
		1
	)
	var hover := _flat_style(
		Color(1.0, 1.0, 1.0, 0.20),
		Color(1.0, 1.0, 1.0, 0.32),
		pill_radius,
		margin,
		1
	)
	var pressed := _flat_style(
		Color(1.0, 1.0, 1.0, 0.30),
		Color(1.0, 1.0, 1.0, 0.40),
		pill_radius,
		margin,
		1
	)
	var hover_pressed := _flat_style(
		Color(1.0, 1.0, 1.0, 0.34),
		Color(1.0, 1.0, 1.0, 0.44),
		pill_radius,
		margin,
		1
	)
	var disabled := _flat_style(
		Color(1.0, 1.0, 1.0, 0.05),
		Color(1.0, 1.0, 1.0, 0.08),
		pill_radius,
		margin,
		1
	)
	var focus := _focus_ring(Color(0.88, 0.93, 1.0, 0.45), pill_radius)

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
	var focus := _focus_ring(Color(0.88, 0.93, 1.0, 0.45), 12)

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