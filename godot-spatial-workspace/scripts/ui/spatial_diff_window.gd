class_name SpatialDiffWindow
extends "res://scripts/ui/spatial_window_3d.gd"
## T3 Code style "Diff" surface: header with file count badge plus a
## colour-coded unified diff viewer backed by OpenCodeV2Client.get_session_diff()
## or set_diff_text(). Refresh lives in the overflow "…" menu and the contextual
## bottom ornament.

signal close_requested()
signal diff_refreshed(file_count: int)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const SpatialViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const ContextChromeScript := preload("res://scripts/ui/context_chrome.gd")

const PANEL_SIZE := Vector2(0.92, 0.60)
const VIEWPORT_SIZE := Vector2i(1380, 900)

const TEXT_PRIMARY := Color(0.9490, 0.9412, 0.9608, 1.0)
const TEXT_SECONDARY := Color(0.6980, 0.6745, 0.7294, 1.0)
const TEXT_MUTED := Color(0.6039, 0.5804, 0.6510, 1.0)
const ACCENT := Color(1.0, 0.1882, 0.2824, 1.0)
const DIFF_ADDED := Color(0.2902, 0.8706, 0.5020, 1.0)      # Aeri green
const DIFF_REMOVED := Color(1.0, 0.3608, 0.4235, 1.0)      # Aeri red
const DIFF_HUNK := Color(0.2431, 0.6510, 1.0, 1.0)         # Aeri link blue
const DIFF_FILE := Color(0.9490, 0.9412, 0.9608, 1.0)
const DIFF_META := Color(0.6980, 0.6745, 0.7294, 0.95)
const PANEL_BG := Color(0.0353, 0.0275, 0.0431, 0.92)

var panel_size: Vector2 = PANEL_SIZE
var _viewport: SubViewport = null
var _root: Control = null
var _surface: MeshInstance3D = null
var _glass_material: ShaderMaterial = null
var _shadow_mesh: MeshInstance3D = null
var _collider: Area3D = null
var _bridge: Node = null

var _dragging: bool = false
var _drag_hand: int = -1
var _drag_depth: float = 1.0
var _drag_offset: Vector3 = Vector3.ZERO
var _xr_cache: Node = null
static var _shadow_texture: ImageTexture = null

var _client: Node = null
var _session_id: String = ""
var _diff_text: String = ""
var _title: String = "Diff"
var _file_count: int = 0
var _last_error: String = ""

var _title_label: Label = null
var _count_badge: PanelContainer = null
var _count_badge_label: Label = null
var _overflow_button: Button = null
var _ornament_refresh_button: Button = null
var _chrome_context: Node = null
var _diff_view: RichTextLabel = null
var _mono_font: SystemFont = null


func _ready() -> void:
	panel_size = PANEL_SIZE
	_build_window_nodes()
	if _root != null and _root.get_child_count() == 0:
		_build_ui(_root)
	_setup_chrome()
	_refresh_header()
	_render_diff()
	_sync_visibility_state()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_visibility_state()


func _process(_delta: float) -> void:
	if not is_visible_in_tree():
		return
	var xr: Node = _get_xr_manager()
	if xr == null:
		return
	_update_chrome_and_drag(xr)


func is_dragging() -> bool:
	return _dragging


func request_close() -> void:
	close_requested.emit()


# --- 3D window construction --------------------------------------------------

func _build_window_nodes() -> void:
	if get_node_or_null("PanelViewport") != null:
		return

	_viewport = SubViewport.new()
	_viewport.name = "PanelViewport"
	_viewport.size = VIEWPORT_SIZE
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.msaa_2d = Viewport.MSAA_DISABLED
	_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_viewport)

	_root = Control.new()
	_root.name = "PanelRoot"
	_root.mouse_filter = Control.MOUSE_FILTER_PASS
	_root.theme = VisionOSThemeScript.make_button_theme(ACCENT)
	_viewport.add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_surface = MeshInstance3D.new()
	_surface.name = "PanelSurface"
	var quad := QuadMesh.new()
	quad.size = panel_size
	_surface.mesh = quad
	_glass_material = ShaderMaterial.new()
	_glass_material.shader = VisionOSGlassShader
	_glass_material.set_shader_parameter("content_tex", _viewport.get_texture())
	_glass_material.set_shader_parameter("aspect_ratio", panel_size.x / maxf(panel_size.y, 0.01))
	_glass_material.set_shader_parameter("corner_radius", 0.032)
	_glass_material.set_shader_parameter("border_width", 0.004)
	_glass_material.set_shader_parameter("border_color", Color(0.949, 0.941, 0.961, 0.14))
	_glass_material.set_shader_parameter("glass_tint", Color(0.0471, 0.0392, 0.0549, 0.88))
	_glass_material.set_shader_parameter("hover_mix", 0.0)
	_glass_material.set_shader_parameter("focus_dim", 1.0)
	_glass_material.set_shader_parameter("panel_alpha", 1.0)
	_surface.material_override = _glass_material
	add_child(_surface)

	_shadow_mesh = MeshInstance3D.new()
	_shadow_mesh.name = "DropShadow"
	var shadow_quad := QuadMesh.new()
	shadow_quad.size = panel_size + Vector2(0.08, 0.08)
	_shadow_mesh.mesh = shadow_quad
	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shadow_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	shadow_mat.albedo_texture = _get_shadow_texture()
	shadow_mat.albedo_color = Color(0.0, 0.02, 0.06, 0.42)
	_shadow_mesh.material_override = shadow_mat
	_shadow_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow_mesh.position = Vector3(0.0, -0.008, -0.014)
	add_child(_shadow_mesh)

	_collider = Area3D.new()
	_collider.name = "PanelCollider"
	_collider.collision_layer = 2
	_collider.collision_mask = 0
	_collider.monitorable = true
	var collider_shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(panel_size.x, panel_size.y, 0.02)
	collider_shape.shape = box_shape
	_collider.add_child(collider_shape)
	add_child(_collider)

	_bridge = SpatialViewportBridgeScript.new() as Node
	_bridge.name = "Bridge"
	_bridge.set("sub_viewport_path", NodePath("../PanelViewport"))
	_bridge.set("surface_path", NodePath("../PanelSurface"))
	_bridge.set("collider_path", NodePath("../PanelCollider"))
	add_child(_bridge)


static func _get_shadow_texture() -> ImageTexture:
	if _shadow_texture != null:
		return _shadow_texture
	var sz: int = 64
	var img := Image.create_empty(sz, sz, false, Image.FORMAT_RGBA8)
	var half := Vector2(float(sz) * 0.5, float(sz) * 0.5)
	var inner: Vector2 = half * 0.68
	var rad: float = float(sz) * 0.14
	for y in sz:
		for x in sz:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - half
			var q := Vector2(maxf(absf(p.x) - (inner.x - rad), 0.0), maxf(absf(p.y) - (inner.y - rad), 0.0))
			var d: float = q.length() + minf(maxf(absf(p.x) - (inner.x - rad), absf(p.y) - (inner.y - rad)), 0.0) - rad
			var t: float = clampf(1.0 - (d / (float(sz) * 0.28)), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, t * t * 0.85))
	_shadow_texture = ImageTexture.create_from_image(img)
	return _shadow_texture


func _setup_chrome() -> void:
	var bar_w: float = clampf(panel_size.x * 0.34, 0.18, 0.34)
	var col_w: float = maxf(bar_w + 0.06, clampf(panel_size.x * 0.50, 0.28, 0.48))
	var chrome := get_surface_chrome()
	chrome.attach(self, Vector3(0.0, -panel_size.y * 0.5 - 0.044, 0.016), bar_w, col_w, true, 0.0075, 0.042)
	if chrome.root != null:
		chrome.root.name = "GrabBar"


func _sync_visibility_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	if _viewport != null and is_instance_valid(_viewport):
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _collider != null and is_instance_valid(_collider):
		_collider.collision_layer = 2 if active else 0
		_collider.monitorable = active
	get_surface_chrome().set_colliders_enabled(active)
	if not active:
		if _chrome_context != null and _chrome_context.has_method("close_menu"):
			_chrome_context.call("close_menu")
		if _dragging:
			_release_drag()


func _get_xr_manager() -> Node:
	if _xr_cache != null and is_instance_valid(_xr_cache):
		return _xr_cache
	if not is_inside_tree():
		return null
	_xr_cache = get_tree().get_first_node_in_group("xr_manager")
	return _xr_cache


func _release_drag() -> void:
	release_window_drag(_xr_cache)
	_dragging = false
	_drag_hand = -1


func _update_chrome_and_drag(xr: Node) -> void:
	_dragging = update_chrome_and_window_drag(xr, Callable(self, "request_close"))
	_drag_hand = _win_drag_hand


# --- 2D UI -------------------------------------------------------------------

func _style_panel(bg: Color, border: Color, radius: int = 16, margin: int = 10) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.set_bg_color(bg)
	style.set_border_width_all(1)
	style.set_border_color(border)
	style.set_corner_radius_all(radius)
	style.content_margin_left = float(margin)
	style.content_margin_right = float(margin)
	style.content_margin_top = float(margin)
	style.content_margin_bottom = float(margin)
	style.set_anti_aliased(true)
	style.set_corner_detail(4)
	return style


func _make_label(text: String, font_size: int = 16, color: Color = TEXT_PRIMARY) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _build_ui(host: Control) -> void:
	var backdrop := PanelContainer.new()
	backdrop.name = "Backdrop"
	backdrop.add_theme_stylebox_override("panel", _style_panel(Color(0.0902, 0.0745, 0.1137, 0.76), Color(0.9490, 0.9412, 0.9608, 0.14), 28, 14))
	host.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_chrome_context = ContextChromeScript.new()
	_chrome_context.name = "ContextChrome"
	host.add_child(_chrome_context)
	_chrome_context.call("setup", host, _bridge, 82.0)
	_chrome_context.set("menu_provider", Callable(self, "_build_diff_menu_items"))
	_chrome_context.set("detail_provider", Callable(self, "_build_dwell_detail"))

	var col := VBoxContainer.new()
	col.name = "DiffColumn"
	col.add_theme_constant_override("separation", 12)
	backdrop.add_child(col)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 22)
	col.add_child(header)

	var title := _make_label("Diff", 20, TEXT_PRIMARY)
	header.add_child(title)

	_title_label = _make_label("", 16, TEXT_SECONDARY)
	_title_label.name = "DiffTitle"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.clip_text = true
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_title_label)

	_count_badge = PanelContainer.new()
	_count_badge.name = "FileCountBadge"
	_count_badge.add_theme_stylebox_override("panel", _style_panel(Color(0.0902, 0.0745, 0.1137, 0.86), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.55), 999, 8))
	_count_badge_label = _make_label("0 archivos", 14, TEXT_PRIMARY)
	_count_badge.add_child(_count_badge_label)
	header.add_child(_count_badge)

	_overflow_button = _chrome_context.call("make_overflow_button", "OverflowButton") as Button
	header.add_child(_overflow_button)

	var scroll := ScrollContainer.new()
	scroll.name = "DiffScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	col.add_child(scroll)

	_mono_font = SystemFont.new()
	_mono_font.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "DejaVu Sans Mono", "Liberation Mono", "monospace"])

	_diff_view = RichTextLabel.new()
	_diff_view.name = "DiffView"
	_diff_view.bbcode_enabled = true
	_diff_view.fit_content = true
	_diff_view.scroll_active = false
	_diff_view.selection_enabled = true
	_diff_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_diff_view.custom_minimum_size = Vector2(0, 200)
	_diff_view.add_theme_font_override("normal_font", _mono_font)
	_diff_view.add_theme_font_override("bold_font", _mono_font)
	_diff_view.add_theme_font_size_override("normal_font_size", 16)
	_diff_view.add_theme_font_size_override("bold_font_size", 16)
	_diff_view.add_theme_color_override("default_color", TEXT_PRIMARY)
	_diff_view.add_theme_constant_override("line_separation", 2)
	scroll.add_child(_diff_view)

	_ornament_refresh_button = Button.new()
	_ornament_refresh_button.name = "OrnamentRefreshButton"
	_ornament_refresh_button.text = "↻"
	_ornament_refresh_button.tooltip_text = "Actualizar diff"
	_ornament_refresh_button.focus_mode = Control.FOCUS_ALL
	_ornament_refresh_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_ornament_refresh_button.add_theme_font_size_override("font_size", 24)
	_ornament_refresh_button.pressed.connect(refresh)
	_chrome_context.call("add_ornament_control", _ornament_refresh_button)
	_chrome_context.call("style_icon_button", _ornament_refresh_button, false)


# --- Public API --------------------------------------------------------------

func bind_opencode_client(client: Node) -> void:
	if _client != null and is_instance_valid(_client):
		if _client.has_signal("diff_loaded") and _client.is_connected("diff_loaded", Callable(self, "_on_diff_loaded")):
			_client.disconnect("diff_loaded", Callable(self, "_on_diff_loaded"))
	_client = client
	if _client != null and _client.has_signal("diff_loaded"):
		_client.connect("diff_loaded", Callable(self, "_on_diff_loaded"))


## Sets the session whose diff is fetched by refresh() / get_session_diff().
func set_session(session_id: String) -> void:
	_session_id = session_id


func get_session_id() -> String:
	return _session_id


## Requests the session diff from OpenCodeV2Client.get_session_diff().
func refresh() -> void:
	if _client != null and _client.has_method("get_session_diff") and not _session_id.is_empty():
		_last_error = ""
		_client.call("get_session_diff", _session_id)
	else:
		if _client == null:
			_last_error = "OpenCode offline"
		elif _session_id.is_empty():
			_last_error = "Sin sesión activa"
		_render_diff()


## Renders a raw unified diff text with an optional title.
func set_diff_text(diff_text: String, title: String = "") -> void:
	_diff_text = diff_text
	_last_error = ""
	if not title.is_empty():
		_title = title
	_file_count = _count_files_in_diff(diff_text)
	_refresh_header()
	_render_diff()
	diff_refreshed.emit(_file_count)


## Renders structured diff data (Array of FileDiff.Info or {data: [...]}) or raw text.
func set_diff_data(diff_data: Variant, title: String = "") -> void:
	if not title.is_empty():
		_title = title
	if diff_data is String:
		set_diff_text(String(diff_data), title)
		return
	if diff_data is Dictionary:
		var d: Dictionary = diff_data as Dictionary
		if bool(d.get("ok", true)) == false or d.has("error"):
			_diff_text = ""
			_file_count = 0
			_last_error = String(d.get("error", "Error al cargar el diff"))
			_refresh_header()
			_render_diff()
			diff_refreshed.emit(0)
			return
		if d.has("data"):
			set_diff_data(d["data"], title)
			return
		if d.has("patch") or d.has("file"):
			set_diff_data([d], title)
			return
	if diff_data is Array:
		var files: Array = diff_data as Array
		var sections: PackedStringArray = PackedStringArray()
		var count: int = 0
		for item_v: Variant in files:
			if not (item_v is Dictionary):
				continue
			var item: Dictionary = item_v as Dictionary
			var file_path: String = String(item.get("file", item.get("path", "")))
			var patch: String = String(item.get("patch", item.get("diff", "")))
			if file_path.is_empty() and patch.is_empty():
				continue
			count += 1
			var additions: int = int(item.get("additions", 0))
			var deletions: int = int(item.get("deletions", 0))
			var status: String = String(item.get("status", "modified"))
			var header_lines: PackedStringArray = PackedStringArray()
			header_lines.append("diff --git a/%s b/%s" % [file_path, file_path])
			header_lines.append("# %s · %s · +%d -%d" % [file_path, status, additions, deletions])
			if not patch.is_empty():
				header_lines.append(patch)
			sections.append("\n".join(header_lines))
		_diff_text = "\n".join(sections)
		_file_count = count
		_last_error = ""
		_refresh_header()
		_render_diff()
		diff_refreshed.emit(_file_count)
		return
	# Unknown/null payload: show empty state.
	_diff_text = ""
	_file_count = 0
	_last_error = ""
	_refresh_header()
	_render_diff()
	diff_refreshed.emit(0)


func get_diff_text() -> String:
	return _diff_text


func get_file_count() -> int:
	return _file_count


## Converts diff text into BBCode with colour-coded `+`, `-` and `@@` lines.
static func format_diff_bbcode(diff_text: String) -> String:
	var add_hex: String = DIFF_ADDED.to_html(false)
	var del_hex: String = DIFF_REMOVED.to_html(false)
	var hunk_hex: String = DIFF_HUNK.to_html(false)
	var file_hex: String = DIFF_FILE.to_html(false)
	var meta_hex: String = DIFF_META.to_html(false)
	var out: PackedStringArray = PackedStringArray()
	for line: String in diff_text.split("\n"):
		var escaped: String = line.replace("[", "[lb]")
		var colored: String = ""
		if line.begins_with("diff --git") or line.begins_with("# ") or line.begins_with("+++ ") or line.begins_with("--- "):
			colored = "[color=#%s]%s[/color]" % [file_hex, escaped]
		elif line.begins_with("@@"):
			colored = "[color=#%s]%s[/color]" % [hunk_hex, escaped]
		elif line.begins_with("+"):
			colored = "[color=#%s]%s[/color]" % [add_hex, escaped]
		elif line.begins_with("-"):
			colored = "[color=#%s]%s[/color]" % [del_hex, escaped]
		elif line.begins_with("index ") or line.begins_with("new file") or line.begins_with("deleted file"):
			colored = "[color=#%s]%s[/color]" % [meta_hex, escaped]
		else:
			colored = escaped
		out.append(colored)
	return "\n".join(out)


func _count_files_in_diff(diff_text: String) -> int:
	if diff_text.strip_edges().is_empty():
		return 0
	var count: int = 0
	for line: String in diff_text.split("\n"):
		if line.begins_with("diff --git"):
			count += 1
	if count > 0:
		return count
	# Fallback for hand-written unified diffs without a `diff --git` header.
	for line: String in diff_text.split("\n"):
		if line.begins_with("+++ "):
			count += 1
	if count > 0:
		return count
	return 1


func _on_diff_loaded(session_id: String, diff_data: Variant) -> void:
	if not _session_id.is_empty() and not session_id.is_empty() and session_id != _session_id:
		return
	if _session_id.is_empty() and not session_id.is_empty():
		_session_id = session_id
	set_diff_data(diff_data, _title)


func _refresh_header() -> void:
	if _title_label != null:
		_title_label.text = _title if _title != "Diff" else ""
	if _count_badge_label != null:
		_count_badge_label.text = "%d archivo%s" % [_file_count, "" if _file_count == 1 else "s"]


func _render_diff() -> void:
	if _diff_view == null:
		return
	if not _last_error.is_empty():
		_diff_view.text = "[color=#%s]%s[/color]" % [DIFF_REMOVED.to_html(false), ("⚠️ " + _last_error).replace("[", "[lb]")]
		return
	if _diff_text.strip_edges().is_empty():
		_diff_view.text = "[color=#%s]Sin cambios para mostrar. Abrí el menú ⋯ o tocá ↻ para actualizar.[/color]" % TEXT_MUTED.to_html(false)
		return
	_diff_view.text = format_diff_bbcode(_diff_text)


func _build_diff_menu_items() -> Array:
	return [
		{
			"text": "↻ Actualizar",
			"name": "RefreshButton",
			"callback": Callable(self, "refresh"),
		},
	]


func _build_dwell_detail() -> Dictionary:
	var lines: Array[String] = []
	lines.append("Archivos modificados: %d" % _file_count)
	if not _session_id.is_empty():
		lines.append("Sesión: %s" % _session_id)
	if not _last_error.is_empty():
		lines.append("Estado: %s" % _last_error)
	return {"title": _title, "lines": lines}


func get_dwell_state() -> String:
	return String(_chrome_context.call("get_dwell_state")) if _chrome_context != null and is_instance_valid(_chrome_context) else "rest"


func is_detail_expanded() -> bool:
	return bool(_chrome_context.call("is_detail_expanded")) if _chrome_context != null and is_instance_valid(_chrome_context) else false


func set_detail_expanded(expanded: bool, reason: String = "api") -> void:
	if _chrome_context != null and is_instance_valid(_chrome_context):
		_chrome_context.call("set_detail_expanded", expanded, reason)


func advance_dwell_for_test(delta: float, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> String:
	return String(_chrome_context.call("advance_dwell_for_test", delta, pointer_px)) if _chrome_context != null and is_instance_valid(_chrome_context) else "rest"
