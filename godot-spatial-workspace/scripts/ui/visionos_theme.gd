class_name VisionOSTheme extends RefCounted

const SKY := Color(0.87843137, 0.94901961, 0.99607843)
const LAVENDER := Color(0.92941176, 0.91372549, 0.99607843)
const MINT := Color(0.81960784, 0.98039216, 0.89803922)
const ACCENT := Color(0.05490196, 0.64705882, 0.91372549)
const TEXT_PRIMARY := Color(0.05882353, 0.09019608, 0.16470588)
const BORDER_SPECULAR := Color(1.0, 1.0, 1.0, 0.65)
const BORDER_SUBTLE := Color(1.0, 1.0, 1.0, 0.22)
const CONTENT_MARGIN := 8.0

static func make_platter_style(color: Color, radius: int = 22) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color.lerp(Color(0.0, 0.0, 0.0, 1.0), 0.15)
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = BORDER_SPECULAR
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_right = radius
	style.corner_radius_bottom_left = radius
	style.content_margin_left = CONTENT_MARGIN
	style.content_margin_top = CONTENT_MARGIN
	style.content_margin_right = CONTENT_MARGIN
	style.content_margin_bottom = CONTENT_MARGIN
	return style


static func make_glass_style(color: Color, alpha: float = 0.55, radius: int = 28) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color.r, color.g, color.b, alpha)
	style.border_width_left = 1
	style.border_width_top = 1
	style.border_width_right = 1
	style.border_width_bottom = 1
	style.border_color = BORDER_SUBTLE
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_right = radius
	style.corner_radius_bottom_left = radius
	style.content_margin_left = CONTENT_MARGIN + 4.0
	style.content_margin_top = CONTENT_MARGIN + 4.0
	style.content_margin_right = CONTENT_MARGIN + 4.0
	style.content_margin_bottom = CONTENT_MARGIN + 4.0
	return style


static func make_button_style(base_color: Color, text_color: Color, border_alpha: float = 0.6) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = base_color
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color(1.0, 1.0, 1.0, border_alpha)
	style.corner_radius_top_left = 12
	style.corner_radius_top_right = 12
	style.corner_radius_bottom_right = 12
	style.corner_radius_bottom_left = 12
	style.content_margin_left = 14.0
	style.content_margin_top = 10.0
	style.content_margin_right = 14.0
	style.content_margin_bottom = 10.0
	return style


static func make_button_theme(accent: Color) -> Theme:
	var theme := Theme.new()

	var normal_base := make_button_style(
		Color(accent.r, accent.g, accent.b, 0.22),
		TEXT_PRIMARY, 0.25
	)
	theme.set_stylebox("normal", "Button", normal_base)

	var hover_base := make_button_style(
		Color(accent.r, accent.g, accent.b, 0.4),
		TEXT_PRIMARY, 0.5
	)
	theme.set_stylebox("hover", "Button", hover_base)

	var pressed_base := make_button_style(
		Color(accent.r * 0.8, accent.g * 0.8, accent.b * 0.8, 0.6),
		Color(1.0, 1.0, 1.0), 0.7
	)
	theme.set_stylebox("pressed", "Button", pressed_base)

	var focus_style := pressed_base.duplicate()
	focus_style.border_color = accent
	theme.set_stylebox("focus", "Button", focus_style)

	var disabled_base := make_button_style(
		Color(0.5, 0.5, 0.5, 0.15),
		Color(0.6, 0.6, 0.6), 0.1
	)
	theme.set_stylebox("disabled", "Button", disabled_base)

	var normal_font_color := TEXT_PRIMARY
	var hover_font_color := TEXT_PRIMARY
	var pressed_font_color := Color(1.0, 1.0, 1.0)
	var disabled_font_color := Color(0.6, 0.6, 0.6)

	theme.set_color("font_color", "Button", normal_font_color)
	theme.set_color("font_hover_color", "Button", hover_font_color)
	theme.set_color("font_pressed_color", "Button", pressed_font_color)
	theme.set_color("font_disabled_color", "Button", disabled_font_color)
	theme.set_color("font_focus_color", "Button", pressed_font_color)

	return theme


static func make_slider_theme(accent: Color) -> Theme:
	var theme := Theme.new()

	var grab := StyleBoxFlat.new()
	grab.bg_color = accent
	grab.corner_radius_top_left = 6
	grab.corner_radius_top_right = 6
	grab.corner_radius_bottom_right = 6
	grab.corner_radius_bottom_left = 6

	var grab_normal := grab.duplicate()
	grab_normal.content_margin_left = 6.0
	grab_normal.content_margin_top = 2.0
	grab_normal.content_margin_right = 6.0
	grab_normal.content_margin_bottom = 2.0
	theme.set_stylebox("grabber", "HSlider", grab_normal)

	var grab_hover := grab.duplicate()
	grab_hover.bg_color = Color(accent.r * 1.1, accent.g * 1.1, accent.b * 1.1, 1.0)
	grab_hover.content_margin_left = 7.0
	grab_hover.content_margin_top = 3.0
	grab_hover.content_margin_right = 7.0
	grab_hover.content_margin_bottom = 3.0
	theme.set_stylebox("grabber_highlight", "HSlider", grab_hover)

	var grab_disabled := StyleBoxFlat.new()
	grab_disabled.bg_color = Color(0.5, 0.5, 0.5, 0.5)
	grab_disabled.corner_radius_top_left = 6
	grab_disabled.corner_radius_top_right = 6
	grab_disabled.corner_radius_bottom_right = 6
	grab_disabled.corner_radius_bottom_left = 6
	grab_disabled.content_margin_left = 6.0
	grab_disabled.content_margin_top = 2.0
	grab_disabled.content_margin_right = 6.0
	grab_disabled.content_margin_bottom = 2.0
	theme.set_stylebox("grabber_disabled", "HSlider", grab_disabled)

	var groove := StyleBoxFlat.new()
	groove.bg_color = Color(0.12, 0.12, 0.15, 0.7)
	groove.corner_radius_top_left = 3
	groove.corner_radius_top_right = 3
	groove.corner_radius_bottom_right = 3
	groove.corner_radius_bottom_left = 3
	groove.content_margin_left = 0.0
	groove.content_margin_top = 6.0
	groove.content_margin_right = 0.0
	groove.content_margin_bottom = 6.0
	theme.set_stylebox("slider", "HSlider", groove)

	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	fill.corner_radius_top_left = 3
	fill.corner_radius_top_right = 3
	fill.corner_radius_bottom_right = 3
	fill.corner_radius_bottom_left = 3
	fill.content_margin_left = 0.0
	fill.content_margin_top = 6.0
	fill.content_margin_right = 0.0
	fill.content_margin_bottom = 6.0
	theme.set_stylebox("grabber_area", "HSlider", fill)

	theme.set_color("accent_color", "HSlider", accent)

	theme.set_stylebox("grabber", "VSlider", grab_normal)
	theme.set_stylebox("grabber_highlight", "VSlider", grab_hover)
	theme.set_stylebox("grabber_disabled", "VSlider", grab_disabled)
	theme.set_color("accent_color", "VSlider", accent)

	return theme


static func make_toggle_theme(accent: Color) -> Theme:
	var theme := Theme.new()

	var off_unchecked := make_button_style(
		Color(0.05, 0.07, 0.12, 0.7),
		TEXT_PRIMARY, 0.15
	)
	theme.set_stylebox("normal", "CheckBox", off_unchecked)
	theme.set_stylebox("off_normal", "CheckBox", off_unchecked)

	var on_checked := make_button_style(
		Color(accent.r, accent.g, accent.b, 0.7),
		Color(1.0, 1.0, 1.0), 0.4
	)
	theme.set_stylebox("on_normal", "CheckBox", on_checked)

	var off_hover := off_unchecked.duplicate()
	off_hover.bg_color = Color(0.08, 0.10, 0.18, 0.8)
	off_hover.border_color = Color(1.0, 1.0, 1.0, 0.35)
	theme.set_stylebox("hover", "CheckBox", off_hover)
	theme.set_stylebox("off_hover", "CheckBox", off_hover)

	var on_hover := on_checked.duplicate()
	on_hover.bg_color = Color(accent.r, accent.g, accent.b, 0.85)
	on_hover.border_color = Color(1.0, 1.0, 1.0, 0.6)
	theme.set_stylebox("on_hover", "CheckBox", on_hover)

	var off_pressed := off_hover.duplicate()
	theme.set_stylebox("pressed", "CheckBox", off_pressed)
	theme.set_stylebox("off_pressed", "CheckBox", off_pressed)

	var on_pressed := on_hover.duplicate()
	theme.set_stylebox("on_pressed", "CheckBox", on_pressed)

	var off_disabled := off_unchecked.duplicate()
	off_disabled.bg_color = Color(0.04, 0.04, 0.06, 0.4)
	off_disabled.border_color = Color(1.0, 1.0, 1.0, 0.08)
	theme.set_stylebox("disabled", "CheckBox", off_disabled)
	theme.set_stylebox("off_disabled", "CheckBox", off_disabled)

	var on_disabled := on_checked.duplicate()
	on_disabled.bg_color = Color(0.3, 0.3, 0.3, 0.3)
	on_disabled.border_color = Color(1.0, 1.0, 1.0, 0.08)
	theme.set_stylebox("on_disabled", "CheckBox", on_disabled)

	var focus_ring := StyleBoxFlat.new()
	focus_ring.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	focus_ring.draw_center = false
	focus_ring.border_width_left = 2
	focus_ring.border_width_top = 2
	focus_ring.border_width_right = 2
	focus_ring.border_width_bottom = 2
	focus_ring.border_color = accent
	focus_ring.corner_radius_top_left = 14
	focus_ring.corner_radius_top_right = 14
	focus_ring.corner_radius_bottom_right = 14
	focus_ring.corner_radius_bottom_left = 14
	focus_ring.expand_margin_left = 4.0
	focus_ring.expand_margin_top = 4.0
	focus_ring.expand_margin_right = 4.0
	focus_ring.expand_margin_bottom = 4.0
	theme.set_stylebox("focus", "CheckBox", focus_ring)

	theme.set_color("font_color", "CheckBox", TEXT_PRIMARY)
	theme.set_color("hover_color", "CheckBox", accent)
	theme.set_color("checked_color", "CheckBox", Color(1.0, 1.0, 1.0))

	var button_theme := make_button_theme(accent)
	theme.set_stylebox("normal", "Button", button_theme.get_stylebox("normal", "Button"))
	theme.set_stylebox("hover", "Button", button_theme.get_stylebox("hover", "Button"))
	theme.set_stylebox("pressed", "Button", button_theme.get_stylebox("pressed", "Button"))
	theme.set_stylebox("focus", "Button", button_theme.get_stylebox("focus", "Button"))
	theme.set_stylebox("disabled", "Button", button_theme.get_stylebox("disabled", "Button"))

	theme.set_color("font_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_hover_color", "Button", TEXT_PRIMARY)
	theme.set_color("font_pressed_color", "Button", Color(1.0, 1.0, 1.0))
	theme.set_color("font_disabled_color", "Button", Color(0.6, 0.6, 0.6))

	return theme
