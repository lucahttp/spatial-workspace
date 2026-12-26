class_name SpatialTerminalWindow
extends "res://scripts/ui/spatial_window_3d.gd"
## T3 Code style "Terminal" surface: monospace scrollable output, command input
## with an embedded microphone icon, contextual Run / quick suggestions in the
## fixed bottom ornament, and an overflow "…" menu. Commands are emitted through
## `command_requested` (routed by the host through OpenCodeV2Client.run_shell()
## or the MCP bridge + SafetyGate).

signal command_requested(command: String)
signal close_requested()
signal dictation_requested()

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const SpatialViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const ContextChromeScript := preload("res://scripts/ui/context_chrome.gd")

const PANEL_SIZE := Vector2(0.84, 0.52)
const VIEWPORT_SIZE := Vector2i(1260, 780)
const QUICK_COMMANDS := ["git status", "git diff --stat", "ls", "clear"]

const TEXT_PRIMARY := Color(0.9490, 0.9412, 0.9608, 1.0)
const TEXT_SECONDARY := Color(0.6980, 0.6745, 0.7294, 1.0)
const TEXT_MUTED := Color(0.6039, 0.5804, 0.6510, 1.0)
const ACCENT := Color(1.0, 0.1882, 0.2824, 1.0)
const TERMINAL_OUTPUT := Color(0.9490, 0.9412, 0.9608, 1.0)
const TERMINAL_PROMPT := Color(0.2902, 0.8706, 0.5020, 1.0)
const TERMINAL_ERROR := Color(1.0, 0.3608, 0.4235, 1.0)
const PANEL_BG := Color(0.0353, 0.0275, 0.0431, 0.94)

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
var _dictating: bool = false
var _output_lines: Array[String] = []
var _output_bbcode: PackedStringArray = PackedStringArray()
var _output_scroll: ScrollContainer = null
var _output_view: RichTextLabel = null
var _command_input: LineEdit = null
var _run_button: Button = null
var _dictate_button: Button = null
var _mono_font: SystemFont = null
var _chrome_context: Node = null
var _overflow_button: Button = null
var _quick_chips: Array[Button] = []


func _ready() -> void:
	panel_size = PANEL_SIZE
	_build_window_nodes()
	if _root != null and _root.get_child_count() == 0:
		_build_ui(_root)
	_setup_chrome()
	_render_output()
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
	_chrome_context.set("menu_provider", Callable(self, "_build_terminal_menu_items"))
	_chrome_context.set("detail_provider", Callable(self, "_build_dwell_detail"))

	var col := VBoxContainer.new()
	col.name = "TerminalColumn"
	col.add_theme_constant_override("separation", 12)
	backdrop.add_child(col)

	var header := HBoxContainer.new()
	header.name = "Header"
	header.add_theme_constant_override("separation", 22)
	col.add_child(header)

	var title := _make_label("Terminal", 20, TEXT_PRIMARY)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	_overflow_button = _chrome_context.call("make_overflow_button", "OverflowButton") as Button
	header.add_child(_overflow_button)

	_mono_font = SystemFont.new()
	_mono_font.font_names = PackedStringArray(["Cascadia Mono", "Consolas", "DejaVu Sans Mono", "Liberation Mono", "monospace"])

	_output_scroll = ScrollContainer.new()
	_output_scroll.name = "TerminalScroll"
	_output_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_output_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_output_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(_output_scroll)

	_output_view = RichTextLabel.new()
	_output_view.name = "TerminalOutput"
	_output_view.bbcode_enabled = true
	_output_view.fit_content = true
	_output_view.scroll_active = false
	_output_view.selection_enabled = true
	_output_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_output_view.custom_minimum_size = Vector2(0, 240)
	_output_view.add_theme_font_override("normal_font", _mono_font)
	_output_view.add_theme_font_override("bold_font", _mono_font)
	_output_view.add_theme_font_size_override("normal_font_size", 16)
	_output_view.add_theme_font_size_override("bold_font_size", 16)
	_output_view.add_theme_color_override("default_color", TERMINAL_OUTPUT)
	_output_view.add_theme_stylebox_override("normal", _style_panel(Color(0.03, 0.04, 0.06, 0.72), Color(1.0, 1.0, 1.0, 0.08), 14, 10))
	_output_scroll.add_child(_output_view)

	var input_row := HBoxContainer.new()
	input_row.name = "CommandRow"
	input_row.add_theme_constant_override("separation", 12)
	col.add_child(input_row)

	var input_normal := _style_panel(Color(0.0353, 0.0275, 0.0431, 0.72), Color(0.9490, 0.9412, 0.9608, 0.14), 22, 14)
	input_normal.content_margin_right = 116.0
	var input_focus := _style_panel(Color(0.0353, 0.0275, 0.0431, 0.82), Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.85), 22, 14)
	input_focus.content_margin_right = 116.0
	_command_input = LineEdit.new()
	_command_input.name = "CommandInput"
	_command_input.placeholder_text = "Comando… (Enter para ejecutar)"
	_command_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_command_input.custom_minimum_size = Vector2(0, 72)
	_command_input.add_theme_font_override("font", _mono_font)
	_command_input.add_theme_font_size_override("font_size", 18)
	_command_input.add_theme_color_override("font_color", TEXT_PRIMARY)
	_command_input.add_theme_color_override("font_placeholder_color", TEXT_MUTED)
	_command_input.add_theme_stylebox_override("normal", input_normal)
	_command_input.add_theme_stylebox_override("focus", input_focus)
	_command_input.text_submitted.connect(_on_command_submitted)
	_command_input.text_changed.connect(_on_command_text_changed)
	_command_input.focus_entered.connect(_on_command_focus_changed)
	_command_input.focus_exited.connect(_on_command_focus_changed)
	input_row.add_child(_command_input)

	_dictate_button = Button.new()
	_dictate_button.name = "DictateButton"
	_dictate_button.text = "Dictar"
	_dictate_button.tooltip_text = "Dictar comando"
	_dictate_button.toggle_mode = true
	_dictate_button.focus_mode = Control.FOCUS_ALL
	_dictate_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_dictate_button.add_theme_font_size_override("font_size", 17)
	_dictate_button.toggled.connect(_on_dictate_toggled)
	_command_input.add_child(_dictate_button)
	_dictate_button.anchor_left = 1.0
	_dictate_button.anchor_right = 1.0
	_dictate_button.anchor_top = 0.0
	_dictate_button.anchor_bottom = 1.0
	_dictate_button.offset_left = -106.0
	_dictate_button.offset_right = -3.0
	_dictate_button.offset_top = 3.0
	_dictate_button.offset_bottom = -3.0
	VisionOSThemeScript.enforce_button_ergonomics(_dictate_button)
	_chrome_context.call("style_icon_button", _dictate_button, false)

	_run_button = Button.new()
	_run_button.name = "RunButton"
	_run_button.text = "Ejecutar"
	_run_button.tooltip_text = "Ejecutar comando (Enter)"
	_run_button.focus_mode = Control.FOCUS_NONE
	_run_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_run_button.custom_minimum_size = Vector2(128, 66)
	_run_button.add_theme_font_size_override("font_size", 18)
	_run_button.visible = false
	_run_button.pressed.connect(_on_run_pressed)
	_chrome_context.call("add_ornament_control", _run_button)
	_chrome_context.call("style_icon_button", _run_button, true)

	for cmd_v: Variant in QUICK_COMMANDS:
		var cmd: String = String(cmd_v)
		var chip := Button.new()
		chip.name = "QuickChip_%s" % cmd.replace(" ", "_")
		chip.text = cmd
		chip.tooltip_text = "Ejecutar: %s" % cmd
		chip.focus_mode = Control.FOCUS_NONE
		chip.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		chip.custom_minimum_size = Vector2(0, 66)
		chip.add_theme_font_size_override("font_size", 17)
		chip.pressed.connect(_on_quick_chip_pressed.bind(cmd))
		chip.focus_entered.connect(func() -> void: call_deferred("_update_context_controls"))
		chip.focus_exited.connect(func() -> void: call_deferred("_update_context_controls"))
		chip.visible = false
		_chrome_context.call("add_ornament_control", chip)
		_quick_chips.append(chip)


# --- Public API --------------------------------------------------------------

func bind_opencode_client(client: Node) -> void:
	if _client != null and is_instance_valid(_client):
		if _client.has_signal("shell_result") and _client.is_connected("shell_result", Callable(self, "_on_shell_result")):
			_client.disconnect("shell_result", Callable(self, "_on_shell_result"))
	_client = client
	if _client != null and _client.has_signal("shell_result"):
		_client.connect("shell_result", Callable(self, "_on_shell_result"))


## Binds the active OpenCode session used by run_shell().
func set_session(session_id: String) -> void:
	_session_id = session_id


func get_session_id() -> String:
	return _session_id


## Appends text to the terminal output (error lines are tinted coral red).
func append_output(text: String, is_error: bool = false) -> void:
	if text.is_empty():
		return
	var color: String = TERMINAL_ERROR.to_html(false) if is_error else TERMINAL_OUTPUT.to_html(false)
	for line: String in text.split("\n"):
		_output_lines.append(line)
		var escaped: String = line.replace("[", "[lb]")
		_output_bbcode.append("[color=#%s]%s[/color]" % [color, escaped])
	_render_output()
	_scroll_to_bottom()


## Clears all terminal output.
func clear_output() -> void:
	_output_lines.clear()
	_output_bbcode = PackedStringArray()
	_render_output()


func get_output_text() -> String:
	return "\n".join(_output_lines)


## Submits a command: echoes it, emits command_requested and routes it through
## OpenCodeV2Client.run_shell() when a client + session are bound.
func submit_command(command: String) -> void:
	var clean: String = command.strip_edges()
	if clean.is_empty():
		return
	if clean == "clear":
		clear_output()
		return
	_append_prompt_line(clean)
	command_requested.emit(clean)
	if _client != null and _client.has_method("run_shell"):
		if _session_id.is_empty():
			append_output("Sin sesión activa de OpenCode. Abrí un hilo nuevo para ejecutar comandos.", true)
		else:
			_client.call("run_shell", _session_id, clean)
	else:
		append_output("OpenCode sin conexión: no hay cliente conectado. Iniciá el servidor o abrí un hilo.", true)


func set_dictating(active: bool) -> void:
	_dictating = active
	if _dictate_button != null and is_instance_valid(_dictate_button):
		_dictate_button.set_pressed_no_signal(active)
	_apply_dictate_button_visuals()


func append_dictated_text(text: String, auto_send: bool = false) -> void:
	var clean: String = text.strip_edges()
	if clean.is_empty():
		return
	if _command_input != null:
		var current: String = _command_input.text
		if current.is_empty():
			_command_input.text = clean
		elif not current.ends_with(" "):
			_command_input.text = current + " " + clean
		else:
			_command_input.text = current + clean
		_command_input.caret_column = _command_input.text.length()
		_update_context_controls()
		if auto_send:
			submit_command(_command_input.text)
	elif auto_send:
		submit_command(clean)


func _append_prompt_line(command: String) -> void:
	var escaped: String = command.replace("[", "[lb]")
	var line: String = "❯ %s" % command
	var bb: String = "[color=#%s]❯ %s[/color]" % [TERMINAL_PROMPT.to_html(false), escaped]
	_output_lines.append(line)
	_output_bbcode.append(bb)
	_render_output()
	_scroll_to_bottom()


func _render_output() -> void:
	if _output_view == null:
		return
	if _output_bbcode.is_empty():
		_output_view.text = "[color=#%s]Terminal lista. Escribí un comando o abrí el menú ⋯.[/color]" % TEXT_MUTED.to_html(false)
		return
	_output_view.text = "\n".join(_output_bbcode)


func _scroll_to_bottom() -> void:
	if _output_scroll == null or not is_instance_valid(_output_scroll):
		return
	call_deferred("_do_scroll_to_bottom")


func _do_scroll_to_bottom() -> void:
	if _output_scroll == null or not is_instance_valid(_output_scroll):
		return
	var bar: VScrollBar = _output_scroll.get_v_scroll_bar()
	if bar != null:
		_output_scroll.scroll_vertical = int(bar.max_value)


func _on_shell_result(session_id: String, output: String, ok: bool) -> void:
	if not _session_id.is_empty() and not session_id.is_empty() and session_id != _session_id:
		return
	if not output.is_empty():
		append_output(output, not ok)
	elif not ok:
		append_output("El comando falló o no devolvió salida.", true)


func _on_quick_chip_pressed(command: String) -> void:
	submit_command(command)


func _build_terminal_menu_items() -> Array:
	var items: Array = []
	items.append({"header": "Comandos rápidos"})
	for cmd_v: Variant in QUICK_COMMANDS:
		var cmd: String = String(cmd_v)
		items.append({
			"text": cmd,
			"callback": Callable(self, "_on_quick_chip_pressed").bind(cmd),
		})
	items.append({"header": "Acciones"})
	items.append({
		"text": "Limpiar salida",
		"callback": Callable(self, "clear_output"),
	})
	items.append({
		"text": "Detener dictado" if _dictating else "Dictar",
		"callback": Callable(self, "_on_menu_dictate"),
	})
	return items


func _on_menu_dictate() -> void:
	var next: bool = not _dictating
	if _dictate_button != null and is_instance_valid(_dictate_button):
		_dictate_button.set_pressed_no_signal(next)
	_on_dictate_toggled(next)


func _on_command_text_changed(_new_text: String) -> void:
	_update_context_controls()


func _on_command_focus_changed() -> void:
	# Focus moving input -> quick chip fires exit before enter; defer so the
	# ornament is not collapsed mid-click (which used to swallow chip presses).
	call_deferred("_update_context_controls")


func _update_context_controls() -> void:
	if _command_input == null or not is_instance_valid(_command_input):
		return
	if not is_inside_tree():
		return
	var has_text: bool = not _command_input.text.strip_edges().is_empty()
	var focused: bool = _command_input.has_focus()
	var chip_focused: bool = false
	for chip: Button in _quick_chips:
		if chip != null and is_instance_valid(chip) and chip.has_focus():
			chip_focused = true
			break
	var controls_focused: bool = focused or chip_focused
	if _run_button != null and is_instance_valid(_run_button):
		_run_button.visible = has_text
	for chip: Button in _quick_chips:
		if chip != null and is_instance_valid(chip):
			chip.visible = (not has_text) and controls_focused
	if _chrome_context != null and is_instance_valid(_chrome_context):
		_chrome_context.call("set_forced_reveal", has_text or chip_focused)
		_chrome_context.call("refresh_reveal")


func _on_command_submitted(text: String) -> void:
	if _command_input != null:
		_command_input.text = ""
	_update_context_controls()
	submit_command(text)


func _on_run_pressed() -> void:
	var text: String = _command_input.text if _command_input != null else ""
	if _command_input != null:
		_command_input.text = ""
	_update_context_controls()
	submit_command(text)


func _apply_dictate_button_visuals() -> void:
	if _dictate_button == null or not is_instance_valid(_dictate_button):
		return
	_dictate_button.text = "Detener" if _dictating else "Dictar"
	_dictate_button.tooltip_text = "Detener dictado" if _dictating else "Dictar comando"
	if _chrome_context != null and is_instance_valid(_chrome_context):
		_chrome_context.call("style_icon_button", _dictate_button, _dictating)


func _on_dictate_toggled(pressed: bool) -> void:
	_dictating = pressed
	_apply_dictate_button_visuals()
	dictation_requested.emit()


func _build_dwell_detail() -> Dictionary:
	var lines: Array[String] = []
	lines.append("Sesión: %s" % (_session_id if not _session_id.is_empty() else "local"))
	lines.append("Líneas de salida: %d" % _output_lines.size())
	lines.append("Dictado: %s" % ("activo" if _dictating else "en espera"))
	return {"title": "Terminal", "lines": lines}


func get_dwell_state() -> String:
	return String(_chrome_context.call("get_dwell_state")) if _chrome_context != null and is_instance_valid(_chrome_context) else "rest"


func is_detail_expanded() -> bool:
	return bool(_chrome_context.call("is_detail_expanded")) if _chrome_context != null and is_instance_valid(_chrome_context) else false


func set_detail_expanded(expanded: bool, reason: String = "api") -> void:
	if _chrome_context != null and is_instance_valid(_chrome_context):
		_chrome_context.call("set_detail_expanded", expanded, reason)


func advance_dwell_for_test(delta: float, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> String:
	return String(_chrome_context.call("advance_dwell_for_test", delta, pointer_px)) if _chrome_context != null and is_instance_valid(_chrome_context) else "rest"
