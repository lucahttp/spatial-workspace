class_name SpatialDiffWindow
extends "res://scripts/ui/spatial_window_3d.gd"
## T3 Code style "Diff" surface: header with Refresh button and file count
## badge, plus a colour-coded unified diff viewer backed by
## OpenCodeV2Client.get_session_diff() or set_diff_text().

signal close_requested()
signal diff_refreshed(file_count: int)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const SpatialViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")

const PANEL_SIZE := Vector2(0.92, 0.60)
const VIEWPORT_SIZE := Vector2i(1380, 900)

const TEXT_PRIMARY := Color(0.96, 0.97, 0.99, 1.0)
const TEXT_SECONDARY := Color(0.72, 0.76, 0.84, 0.95)
const TEXT_MUTED := Color(0.58, 0.62, 0.70, 0.9)
const ACCENT := Color(0.56, 0.76, 1.0, 1.0)
const DIFF_ADDED := Color(0.62, 0.90, 0.74, 1.0)      # soft mint green
const DIFF_REMOVED := Color(1.0, 0.64, 0.64, 1.0)      # soft coral red
const DIFF_HUNK := Color(0.58, 0.80, 1.0, 1.0)         # soft sky blue
const DIFF_FILE := Color(0.86, 0.82, 0.98, 1.0)        # soft lavender
const DIFF_META := Color(0.62, 0.66, 0.74, 0.95)
const PANEL_BG := Color(1.0, 1.0, 1.0, 0.045)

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
var _refresh_button: Button = null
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
	_viewport.msaa_2d = Viewport.MSAA_2X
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
	_glass_material.set_shader_parameter("corner_radius", 0.045)
	_glass_material.set_shader_parameter("border_width", 0.007)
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
	if not active and _dragging:
		_release_drag()


func _get_xr_manager() -> Node:
	if _xr_cache != null and is_instance_valid(_xr_cache):
		return _xr_cache
	if not is_inside_tree():
		return null
	_xr_cache = get_tree().get_first_node_in_group("xr_manager")
	return _xr_cache


func _release_drag() -> void:
	if _dragging and _drag_hand >= 0 and _xr_cache != null and is_instance_valid(_xr_cache) and _xr_cache.has_method("release_grip"):
		_xr_cache.call("release_grip", _drag_hand, self)
	_dragging = false
	_drag_hand = -1


func _update_chrome_and_drag(xr: Node) -> void:
	var chrome := get_surface_chrome()
	if _dragging:
		var held: bool = bool(xr.call("is_grip_pressed", _drag_hand)) if xr.has_method("is_grip_pressed") else false
		if not held:
			_release_drag()
		elif xr.has_method("get_aim_origin") and xr.has_method("get_aim_direction"):
			var origin: Vector3 = xr.call("get_aim_origin", _drag_hand) as Vector3
			var dir: Vector3 = xr.call("get_aim_direction", _drag_hand) as Vector3
			if dir.length_squared() > 0.0001:
				global_position = origin + dir.normalized() * _drag_depth + _drag_offset
	else:
		for hand: int in [0, 1]:
			if not (xr.has_method("can_claim_grip_press") and bool(xr.call("can_claim_grip_press", hand, self))):
				continue
			var hit: Dictionary = chrome.hit_grab_bar(xr, hand, self, false, 0.012, 0.038, 0.05)
			if hit.is_empty():
				continue
			var claimed: bool = true
			if xr.has_method("claim_grip"):
				claimed = bool(xr.call("claim_grip", hand, self))
			if not claimed:
				continue
			var hit_pos: Vector3 = hit.get("position", global_position) as Vector3
			var origin: Vector3 = global_position
			if xr.has_method("get_aim_origin"):
				origin = xr.call("get_aim_origin", hand) as Vector3
			_drag_hand = hand
			_drag_depth = maxf(origin.distance_to(hit_pos), 0.25)
			_drag_offset = global_position - hit_pos
			_dragging = true
			break
	var state: Dictionary = chrome.update_interaction(xr, self, _dragging, false)
	if bool(state.get("close_requested", false)):
		request_close()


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
	backdrop.add_theme_stylebox_override("panel", _style_panel(Color(0.065, 0.075, 0.10, 0.66), Color(1.0, 1.0, 1.0, 0.10), 28, 14))
	host.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var col := VBoxContainer.new()
	col.name = "DiffColumn"
	col.add_theme_constant_override("separation", 10)
	backdrop.add_child(col)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 10)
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
	_count_badge.add_theme_stylebox_override("panel", _style_panel(Color(0.18, 0.30, 0.46, 0.72), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.55), 999, 8))
	_count_badge_label = _make_label("0 archivos", 14, TEXT_PRIMARY)
	_count_badge.add_child(_count_badge_label)
	header.add_child(_count_badge)

	_refresh_button = Button.new()
	_refresh_button.name = "RefreshButton"
	_refresh_button.text = "↻ Actualizar"
	_refresh_button.focus_mode = Control.FOCUS_NONE
	_refresh_button.custom_minimum_size = Vector2(0, 46)
	_refresh_button.add_theme_font_size_override("font_size", 15)
	_refresh_button.pressed.connect(refresh)
	header.add_child(_refresh_button)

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
		_diff_view.text = "[color=#%s]Sin cambios para mostrar. Presioná ↻ Actualizar o abrí un diff desde OpenCode.[/color]" % TEXT_MUTED.to_html(false)
		return
	_diff_view.text = format_diff_bbcode(_diff_text)
