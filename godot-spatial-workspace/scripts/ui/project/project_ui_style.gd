class_name ProjectUiStyle
extends RefCounted
## Shared native-Godot styling for the project workspace surfaces.
##
## Unified with VisionOSTheme (Aeri / Plum Obsidian): one surface ladder, one
## specular hairline, coral reserved for the primary/brand accent, AA muted text.
## Constant names are kept for API compatibility with existing project panels.

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")

const COL_BG := Color(0.0471, 0.0392, 0.0549, 0.94)       # VisionOSTheme.BG_OBSIDIAN
const COL_CARD := Color(0.0902, 0.0745, 0.1137, 0.94)     # VisionOSTheme.SURFACE_CARD (MR-safe alpha)
const COL_CARD_STRONG := Color(0.1490, 0.1333, 0.1647, 0.96) # VisionOSTheme.SURFACE_MENU
const COL_BORDER := Color(0.9490, 0.9412, 0.9608, 0.14)   # VisionOSTheme.BORDER_SPECULAR
const COL_BORDER_SOFT := Color(0.9490, 0.9412, 0.9608, 0.08) # VisionOSTheme.BORDER_SUBTLE
const COL_TEXT := Color(0.9490, 0.9412, 0.9608, 1.0)      # VisionOSTheme.TEXT_PRIMARY
const COL_MUTED := Color(0.6039, 0.5804, 0.6510, 1.0)     # VisionOSTheme.TEXT_MUTED_AA
const COL_DIM := Color(0.6039, 0.5804, 0.6510, 0.92)      # AA muted (no sub-4.5 dim text)
# Meta Horizon OS legibility floor (14 px) and compact hand target (48 dp).
const TEXT_MIN_PX := VisionOSThemeScript.TEXT_MIN_PX
const COMPACT_TARGET_HEIGHT := VisionOSThemeScript.SPATIAL_TARGET_COMPACT_PX
const COL_TEAL := Color(0.2902, 0.8706, 0.5020, 1.0)      # semantic success
const COL_BLUE := Color(1.0, 0.1882, 0.2824, 1.0)         # VisionOSTheme.ACCENT_PRIMARY (legacy alias)
const COL_ACCENT := Color(1.0, 0.1882, 0.2824, 1.0)       # preferred name: brand/destructive coral
const COL_VIOLET := Color(0.7137, 0.6118, 1.0, 1.0)
const COL_AMBER := Color(1.0, 0.7020, 0.2784, 1.0)        # VisionOSTheme.SEMANTIC_WARN
const COL_GREEN := Color(0.2902, 0.8706, 0.5020, 1.0)     # VisionOSTheme.SEMANTIC_OK
const COL_RED := Color(1.0, 0.3608, 0.4235, 1.0)          # VisionOSTheme.SEMANTIC_ERROR


static func glass_style(
	bg: Color = COL_BG,
	radius: int = 24,
	margin_px: float = 14.0,
	border: Color = COL_BORDER,
	border_width: int = 1
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_px
	style.content_margin_top = margin_px
	style.content_margin_right = margin_px
	style.content_margin_bottom = margin_px
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.24)
	style.shadow_size = 8
	style.anti_aliasing = true
	style.corner_detail = 4
	return style


static func card_style(
	bg: Color = COL_CARD,
	radius: int = 16,
	margin_h: float = 10.0,
	margin_v: float = 8.0,
	border: Color = COL_BORDER_SOFT
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_h
	style.content_margin_top = margin_v
	style.content_margin_right = margin_h
	style.content_margin_bottom = margin_v
	style.anti_aliasing = true
	style.corner_detail = 3
	return style


## Adds the shared rounded dark backdrop + margin + VBox to a panel content
## Control. Returns the VBox container to fill with widgets.
static func create_shell(owner: Control, margin_px: float = 14.0, separation: int = 7, radius: int = 24) -> VBoxContainer:
	var backdrop := Panel.new()
	backdrop.name = "Backdrop"
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	owner.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.add_theme_stylebox_override("panel", glass_style(COL_BG, radius, 0.0))
	var margin := MarginContainer.new()
	margin.name = "Margin"
	owner.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", int(round(margin_px)))
	margin.add_theme_constant_override("margin_top", int(round(margin_px)))
	margin.add_theme_constant_override("margin_right", int(round(margin_px)))
	margin.add_theme_constant_override("margin_bottom", int(round(margin_px)))
	var vbox := VBoxContainer.new()
	vbox.name = "Body"
	vbox.add_theme_constant_override("separation", separation)
	margin.add_child(vbox)
	return vbox


static func make_label(
	text: String,
	font_size: int = 13,
	color: Color = COL_TEXT,
	wrap: bool = false
) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", maxi(font_size, TEXT_MIN_PX))
	label.add_theme_color_override("font_color", color)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func make_clip_label(
	text: String,
	font_size: int = 14,
	color: Color = COL_MUTED
) -> Label:
	var label := make_label(text, font_size, color)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


static func make_pill_button(
	text: String,
	accent: Color = COL_ACCENT,
	font_size: int = 14,
	min_height: float = COMPACT_TARGET_HEIGHT,
	toggle_mode: bool = false,
	variant: String = ""
) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_ALL
	btn.toggle_mode = toggle_mode
	btn.custom_minimum_size = Vector2(44.0, maxf(min_height, COMPACT_TARGET_HEIGHT))
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var px: int = maxi(font_size, TEXT_MIN_PX)
	btn.add_theme_font_size_override("font_size", px)
	apply_button_styles(btn, accent, false, px, variant)
	return btn


static func apply_button_styles(
	btn: Button,
	accent: Color,
	active: bool,
	font_size: int = 14,
	variant: String = ""
) -> void:
	if btn == null:
		return
	var chosen: String = variant.strip_edges().to_lower()
	if chosen.is_empty():
		chosen = "primary" if active else "secondary"
	# One action hierarchy across project panels and the Orb (visionOS/Aeri):
	# primary = light pill + dark ink, secondary = ghost pill, destructive = coral.
	VisionOSThemeScript.apply_unified_button_style(btn, chosen, maxi(font_size, TEXT_MIN_PX), 999)
	# Keep the caller's accent readable for legacy callers that pass it explicitly.
	if chosen == "destructive":
		btn.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_ON_LIGHT)
		btn.add_theme_color_override("font_hover_color", VisionOSThemeScript.TEXT_ON_LIGHT)
		btn.add_theme_color_override("font_pressed_color", VisionOSThemeScript.TEXT_ON_LIGHT)


static func _button_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 12.0
	style.content_margin_right = 12.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	style.anti_aliasing = true
	style.corner_detail = 3
	return style


static func make_bar(
	ratio: float,
	fill_color: Color,
	height: float = 6.0
) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = clampf(ratio * 100.0, 0.0, 100.0)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0.0, height)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.9490, 0.9412, 0.9608, 0.12)
	bg.set_corner_radius_all(int(ceil(height * 0.5)))
	bg.content_margin_top = 0.0
	bg.content_margin_bottom = 0.0
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(int(ceil(height * 0.5)))
	fill.content_margin_top = 0.0
	fill.content_margin_bottom = 0.0
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


static func make_card(margin_h: float = 10.0, margin_v: float = 8.0, radius: int = 16) -> PanelContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", card_style(COL_CARD, radius, margin_h, margin_v))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return card


static func make_divider(color: Color = COL_BORDER_SOFT) -> ColorRect:
	var line := ColorRect.new()
	line.color = color
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return line
