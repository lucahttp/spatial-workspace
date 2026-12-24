class_name SpatialFilesWindow
extends "res://scripts/ui/spatial_window_3d.gd"
## T3 Code style "Files" surface: breadcrumb path header, leading Up icon,
## search filter and scrollable file/folder rows backed by OpenCodeV2Client
## (`/api/fs/list` and `/api/fs/find`). Overflow "…" holds secondary actions and
## rows expose a pinch-and-hold context menu.

signal file_selected(path: String)
signal close_requested()
signal directory_changed(path: String)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const SpatialViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const ContextChromeScript := preload("res://scripts/ui/context_chrome.gd")

const ROW_LONGPRESS_SEC := 0.55

const PANEL_SIZE := Vector2(0.88, 0.56)
const VIEWPORT_SIZE := Vector2i(1320, 840)

const TEXT_PRIMARY := Color(0.9490, 0.9412, 0.9608, 1.0)
const TEXT_SECONDARY := Color(0.6980, 0.6745, 0.7294, 1.0)
const TEXT_MUTED := Color(0.6039, 0.5804, 0.6510, 1.0)
const ACCENT := Color(1.0, 0.1882, 0.2824, 1.0)
const OK_COLOR := Color(0.2902, 0.8706, 0.5020, 1.0)
const WARN_COLOR := Color(1.0, 0.7020, 0.2784, 1.0)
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
var _current_directory: String = ""
var _entries: Array[Dictionary] = []
var _search_results: Array[String] = []
var _filter_text: String = ""
var _rows: Array[Dictionary] = []

var _breadcrumb_label: Label = null
var _up_button: Button = null
var _search_input: LineEdit = null
var _count_label: Label = null
var _rows_box: VBoxContainer = null
var _empty_label: Label = null
var _overflow_button: Button = null
var _ornament_refresh_button: Button = null
var _chrome_context: Node = null
var _row_longpress_timer: Timer = null
var _longpress_button: Button = null
var _longpress_path: String = ""
var _longpress_is_dir: bool = false


func _ready() -> void:
	panel_size = PANEL_SIZE
	_build_window_nodes()
	if _root != null and _root.get_child_count() == 0:
		_build_ui(_root)
	_setup_chrome()
	_refresh_header()
	_refresh_rows()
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
		_clear_longpress()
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
	_chrome_context.set("menu_provider", Callable(self, "_build_files_menu_items"))
	_chrome_context.set("detail_provider", Callable(self, "_build_dwell_detail"))

	var col := VBoxContainer.new()
	col.name = "FilesColumn"
	col.add_theme_constant_override("separation", 12)
	backdrop.add_child(col)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 22)
	col.add_child(header)

	_up_button = Button.new()
	_up_button.name = "UpButton"
	_up_button.text = "↑"
	_up_button.tooltip_text = "Subir un nivel"
	_up_button.focus_mode = Control.FOCUS_ALL
	_up_button.custom_minimum_size = Vector2(66, 66)
	_up_button.add_theme_font_size_override("font_size", 24)
	VisionOSThemeScript.enforce_button_ergonomics(_up_button)
	_chrome_context.call("style_icon_button", _up_button, false)
	_up_button.pressed.connect(go_up)
	header.add_child(_up_button)

	var title := _make_label("Archivos", 20, TEXT_PRIMARY)
	header.add_child(title)

	_breadcrumb_label = _make_label("Raíz", 15, TEXT_SECONDARY)
	_breadcrumb_label.name = "Breadcrumbs"
	_breadcrumb_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_breadcrumb_label.clip_text = true
	_breadcrumb_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_breadcrumb_label)

	_overflow_button = _chrome_context.call("make_overflow_button", "OverflowButton") as Button
	header.add_child(_overflow_button)

	var search_row := HBoxContainer.new()
	search_row.name = "SearchRow"
	search_row.add_theme_constant_override("separation", 12)
	col.add_child(search_row)

	_search_input = LineEdit.new()
	_search_input.name = "SearchInput"
	_search_input.placeholder_text = "Filtrar o buscar archivos…"
	_search_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_input.custom_minimum_size = Vector2(0, 66)
	_search_input.add_theme_font_size_override("font_size", 18)
	_search_input.add_theme_color_override("font_color", TEXT_PRIMARY)
	_search_input.add_theme_color_override("font_placeholder_color", TEXT_MUTED)
	_search_input.add_theme_stylebox_override("normal", _style_panel(Color(0.0353, 0.0275, 0.0431, 0.72), Color(0.9490, 0.9412, 0.9608, 0.14), 22, 14))
	_search_input.add_theme_stylebox_override("focus", _style_panel(Color(0.0353, 0.0275, 0.0431, 0.82), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.85), 22, 14))
	_search_input.text_changed.connect(_on_search_text_changed)
	search_row.add_child(_search_input)

	_count_label = _make_label("", 14, TEXT_MUTED)
	_count_label.name = "CountLabel"
	search_row.add_child(_count_label)

	var scroll := ScrollContainer.new()
	scroll.name = "FileScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	_rows_box = VBoxContainer.new()
	_rows_box.name = "FileRows"
	_rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_box.add_theme_constant_override("separation", 22)
	scroll.add_child(_rows_box)

	_empty_label = _make_label("Sin archivos. Conectá OpenCode en :4096 o abrí el menú ⋯ para actualizar.", 15, TEXT_MUTED)
	_empty_label.name = "EmptyState"
	_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rows_box.add_child(_empty_label)

	_ornament_refresh_button = Button.new()
	_ornament_refresh_button.name = "OrnamentRefreshButton"
	_ornament_refresh_button.text = "↻"
	_ornament_refresh_button.tooltip_text = "Actualizar"
	_ornament_refresh_button.focus_mode = Control.FOCUS_ALL
	_ornament_refresh_button.add_theme_font_size_override("font_size", 24)
	_ornament_refresh_button.pressed.connect(refresh)
	_chrome_context.call("add_ornament_control", _ornament_refresh_button)
	_chrome_context.call("style_icon_button", _ornament_refresh_button, false)

	_row_longpress_timer = Timer.new()
	_row_longpress_timer.name = "RowLongPressTimer"
	_row_longpress_timer.one_shot = true
	_row_longpress_timer.wait_time = ROW_LONGPRESS_SEC
	_row_longpress_timer.timeout.connect(_on_row_longpress_timeout)
	host.add_child(_row_longpress_timer)


# --- Public API --------------------------------------------------------------

func bind_opencode_client(client: Node) -> void:
	if _client != null and is_instance_valid(_client):
		if _client.has_signal("fs_list_loaded") and _client.is_connected("fs_list_loaded", Callable(self, "_on_fs_list_loaded")):
			_client.disconnect("fs_list_loaded", Callable(self, "_on_fs_list_loaded"))
		if _client.has_signal("fs_find_loaded") and _client.is_connected("fs_find_loaded", Callable(self, "_on_fs_find_loaded")):
			_client.disconnect("fs_find_loaded", Callable(self, "_on_fs_find_loaded"))
	_client = client
	if _client == null:
		return
	if _client.has_signal("fs_list_loaded"):
		_client.connect("fs_list_loaded", Callable(self, "_on_fs_list_loaded"))
	if _client.has_signal("fs_find_loaded"):
		_client.connect("fs_find_loaded", Callable(self, "_on_fs_find_loaded"))


func get_current_directory() -> String:
	return _current_directory


func get_entries() -> Array[Dictionary]:
	return _entries.duplicate()


func get_visible_rows() -> Array[Dictionary]:
	return _rows.duplicate()


## Reloads the current directory through OpenCodeV2Client.list_files().
func refresh() -> void:
	_search_results.clear()
	if _client != null and _client.has_method("list_files"):
		_client.call("list_files", _current_directory)
		var query: String = _filter_text.strip_edges()
		if not query.is_empty() and _client.has_method("find_files"):
			_client.call("find_files", query)
	else:
		_entries.clear()
		_refresh_rows()
		if _empty_label != null:
			_empty_label.text = "OpenCode offline: no se pudo listar %s" % (_current_directory if not _current_directory.is_empty() else "el proyecto")


## Navigates to a relative/absolute directory under the workspace location.
func navigate_to(path: String) -> void:
	var clean: String = _normalize_dir(path)
	_current_directory = clean
	_filter_text = ""
	if _search_input != null:
		_search_input.text = ""
	_refresh_header()
	directory_changed.emit(_current_directory)
	if _client != null and _client.has_method("list_files"):
		_client.call("list_files", _current_directory)


## Goes one directory up (no-op at the workspace root).
func go_up() -> void:
	var clean: String = _normalize_dir(_current_directory)
	if clean.is_empty():
		return
	var parts: PackedStringArray = clean.split("/", false)
	if parts.size() <= 1:
		navigate_to("")
	else:
		var parent_parts: PackedStringArray = PackedStringArray()
		for i in parts.size() - 1:
			parent_parts.append(parts[i])
		navigate_to("/".join(parent_parts))


## Sets list entries directly (used by fs_list_loaded and headless tests).
func set_entries(entries: Array, directory_path: String = "") -> void:
	if not directory_path.is_empty():
		_current_directory = _normalize_dir(directory_path)
	_entries.clear()
	for e_v: Variant in entries:
		if e_v is Dictionary:
			var d: Dictionary = e_v as Dictionary
			var p: String = String(d.get("path", ""))
			var t: String = String(d.get("type", "file"))
			if p.is_empty():
				continue
			_entries.append({"path": p, "type": t})
		elif e_v is String:
			var sp: String = String(e_v)
			if sp.is_empty():
				continue
			var st: String = "directory" if (sp.ends_with("/") or sp.ends_with("\\")) else "file"
			_entries.append({"path": sp, "type": st})
	_refresh_header()
	_refresh_rows()


func _on_fs_list_loaded(path: String, entries: Array) -> void:
	# Ignore late responses from a directory the user already navigated away from.
	if _normalize_dir(path) != _current_directory:
		return
	set_entries(entries, _current_directory)


func _on_fs_find_loaded(query: String, paths: Array) -> void:
	if _filter_text.strip_edges() != query.strip_edges():
		return
	_search_results.clear()
	for p_v: Variant in paths:
		_search_results.append(String(p_v))
	_refresh_rows()


func _normalize_dir(path: String) -> String:
	var p: String = path.strip_edges().replace("\\", "/")
	while p.begins_with("./"):
		p = p.substr(2)
	while p.ends_with("/"):
		p = p.substr(0, p.length() - 1)
	if p == ".":
		return ""
	return p


func _refresh_header() -> void:
	if _breadcrumb_label != null:
		var crumbs: PackedStringArray = PackedStringArray(["🏠 Raíz"])
		if not _current_directory.is_empty():
			for seg: String in _current_directory.split("/", false):
				crumbs.append(seg)
		_breadcrumb_label.text = " / ".join(crumbs)
		_breadcrumb_label.tooltip_text = _current_directory
	if _up_button != null:
		_up_button.disabled = _current_directory.is_empty()
	if _search_input != null:
		_search_input.placeholder_text = "Buscar en %s…" % (_current_directory if not _current_directory.is_empty() else "el proyecto")


func _refresh_rows() -> void:
	if _rows_box == null:
		return
	_clear_longpress()
	for child in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.queue_free()
	_rows.clear()
	var filter: String = _filter_text.strip_edges().to_lower()
	if not filter.is_empty() and not _search_results.is_empty():
		for p: String in _search_results:
			_rows.append({"path": p, "type": "file"})
	elif not filter.is_empty():
		# Local filter while the remote find request is in flight (or offline).
		for entry: Dictionary in _entries:
			var ep: String = String(entry.get("path", ""))
			if ep.to_lower().contains(filter):
				_rows.append(entry.duplicate())
	else:
		for entry: Dictionary in _entries:
			_rows.append(entry.duplicate())
	if _rows.is_empty():
		var empty_text: String = "Sin resultados para “%s”." % _filter_text if not filter.is_empty() else "Carpeta vacía o sin conexión con OpenCode."
		if _client == null and filter.is_empty():
			empty_text = "OpenCode offline: no se pudo listar %s" % (_current_directory if not _current_directory.is_empty() else "el proyecto")
		_empty_label = _make_label(empty_text, 15, TEXT_MUTED)
		_empty_label.name = "EmptyState"
		_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_rows_box.add_child(_empty_label)
		if _count_label != null:
			_count_label.text = "0 ítems"
		return
	for row: Dictionary in _rows:
		_rows_box.add_child(_make_row_button(row))
	if _count_label != null:
		_count_label.text = "%d ítem%s" % [_rows.size(), "" if _rows.size() == 1 else "s"]


func _make_row_button(row: Dictionary) -> Button:
	var entry_path: String = String(row.get("path", ""))
	var entry_type: String = String(row.get("type", "file"))
	var is_dir: bool = entry_type == "directory"
	var clean_path: String = entry_path.replace("\\", "/")
	while clean_path.ends_with("/"):
		clean_path = clean_path.substr(0, clean_path.length() - 1)
	var display_name: String = clean_path.get_file()
	if display_name.is_empty():
		display_name = clean_path
	var btn := Button.new()
	btn.name = "Row_%s" % display_name.replace(".", "_")
	btn.set_meta("path", clean_path)
	btn.set_meta("entry_type", entry_type)
	btn.set_meta("long_press_consumed", false)
	btn.text = "%s  %s%s" % ["📁" if is_dir else "📄", display_name, "/" if is_dir else ""]
	btn.tooltip_text = "%s\nMantené presionado para más opciones" % clean_path
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.focus_mode = Control.FOCUS_ALL
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 66)
	btn.add_theme_font_size_override("font_size", 17)
	btn.add_theme_color_override("font_color", TEXT_PRIMARY if is_dir else Color(0.88, 0.92, 0.98, 1.0))
	btn.add_theme_stylebox_override("normal", _style_panel(Color(1.0, 1.0, 1.0, 0.045), Color(1.0, 1.0, 1.0, 0.08), 18, 14))
	btn.add_theme_stylebox_override("hover", _style_panel(Color(1.0, 1.0, 1.0, 0.11), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.5), 18, 14))
	btn.add_theme_stylebox_override("pressed", _style_panel(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.22), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.6), 18, 14))
	btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 18, 2, 3.0))
	VisionOSThemeScript.enforce_button_ergonomics(btn)
	btn.button_down.connect(_on_row_button_down.bind(btn, clean_path, is_dir))
	btn.button_up.connect(_on_row_button_up.bind(btn))
	btn.pressed.connect(_on_row_pressed.bind(clean_path, is_dir, btn))
	return btn


func _on_row_pressed(path: String, is_dir: bool, source_btn: Button = null) -> void:
	if source_btn != null and is_instance_valid(source_btn) and bool(source_btn.get_meta("long_press_consumed", false)):
		source_btn.set_meta("long_press_consumed", false)
		return
	if is_dir:
		var base: String = _current_directory
		var next_dir: String = path
		if not base.is_empty() and not next_dir.begins_with(base + "/") and not next_dir.begins_with(base):
			next_dir = base + "/" + next_dir
		navigate_to(next_dir)
	else:
		file_selected.emit(path)


func _on_row_button_down(btn: Button, path: String, is_dir: bool) -> void:
	_clear_longpress()
	if _row_longpress_timer == null:
		return
	btn.set_meta("long_press_consumed", false)
	_longpress_button = btn
	_longpress_path = path
	_longpress_is_dir = is_dir
	_row_longpress_timer.start()


func _on_row_button_up(btn: Button) -> void:
	if _longpress_button == btn:
		_clear_longpress()


func _on_row_longpress_timeout() -> void:
	var btn: Button = _longpress_button
	if btn == null or not is_instance_valid(btn):
		_clear_longpress()
		return
	var path: String = _longpress_path
	var is_dir: bool = _longpress_is_dir
	btn.set_meta("long_press_consumed", true)
	_longpress_button = null
	_longpress_path = ""
	_longpress_is_dir = false
	if _chrome_context != null and _chrome_context.has_method("open_menu"):
		_chrome_context.call("open_menu", btn, _make_row_menu_items(path, is_dir))


func _clear_longpress() -> void:
	if _row_longpress_timer != null and is_instance_valid(_row_longpress_timer):
		_row_longpress_timer.stop()
	_longpress_button = null
	_longpress_path = ""
	_longpress_is_dir = false


func _make_row_menu_items(path: String, is_dir: bool) -> Array:
	var items: Array = []
	items.append({
		"text": "Abrir",
		"callback": Callable(self, "_on_row_pressed").bind(path, is_dir),
	})
	if not is_dir:
		items.append({
			"text": "Abrir en Quick Look",
			"callback": Callable(self, "_open_quick_look").bind(path),
		})
	items.append({
		"text": "Copiar ruta",
		"callback": Callable(self, "_copy_path").bind(path),
	})
	return items


func _open_quick_look(path: String) -> void:
	file_selected.emit(path)


func _copy_path(path: String) -> void:
	DisplayServer.clipboard_set(path)


func _build_files_menu_items() -> Array:
	var items: Array = []
	items.append({
		"text": "↻ Actualizar",
		"name": "RefreshButton",
		"callback": Callable(self, "refresh"),
	})
	items.append({
		"text": "↑ Subir un nivel",
		"callback": Callable(self, "go_up"),
		"disabled": _current_directory.is_empty(),
	})
	items.append({
		"text": "Copiar ruta actual",
		"callback": Callable(self, "_copy_path").bind(_current_directory),
		"disabled": _current_directory.is_empty(),
	})
	return items


func _on_search_text_changed(text: String) -> void:
	var query: String = text.strip_edges()
	_filter_text = text
	if query.is_empty():
		_search_results.clear()
		_refresh_rows()
		return
	# Instant local filter over current entries, then remote recursive find.
	_search_results.clear()
	_refresh_rows()
	if _client != null and _client.has_method("find_files"):
		_client.call("find_files", query)


func _build_dwell_detail() -> Dictionary:
	var lines: Array[String] = []
	lines.append("Ruta: %s" % (_current_directory if not _current_directory.is_empty() else "Raíz"))
	lines.append("Entradas: %d" % _entries.size())
	if not _filter_text.strip_edges().is_empty():
		lines.append("Filtro: %s (%d resultados)" % [_filter_text.strip_edges(), _search_results.size()])
	return {"title": "Archivos", "lines": lines}


func get_dwell_state() -> String:
	return String(_chrome_context.call("get_dwell_state")) if _chrome_context != null and is_instance_valid(_chrome_context) else "rest"


func is_detail_expanded() -> bool:
	return bool(_chrome_context.call("is_detail_expanded")) if _chrome_context != null and is_instance_valid(_chrome_context) else false


func set_detail_expanded(expanded: bool, reason: String = "api") -> void:
	if _chrome_context != null and is_instance_valid(_chrome_context):
		_chrome_context.call("set_detail_expanded", expanded, reason)


func advance_dwell_for_test(delta: float, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> String:
	return String(_chrome_context.call("advance_dwell_for_test", delta, pointer_px)) if _chrome_context != null and is_instance_valid(_chrome_context) else "rest"
