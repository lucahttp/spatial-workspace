class_name SpatialSpotlightWindow3D
extends "res://scripts/ui/spatial_window_3d.gd"
## Apple-style Spotlight Search & Actions window rendered as a compact visionOS
## frosted-glass floating bar (0.64 x 0.44 m / 960 x 660 px).
##
## Self-contained: builds its own SubViewport, glass quad, DropShadow, collider,
## SpatialViewportBridge and bottom GrabBar/CloseOrb chrome at runtime, so it can
## be spawned from any scene with a single script instance.
##
## Search pipeline:
##   - Instant fuzzy scoring over apps/surfaces (set_catalog_items), open
##     windows/volumes (set_open_windows), built-in quick actions and remote
##     files (set_remote_files, requested via debounced remote_search_requested).
##   - Smart fallbacks for non-empty queries: URL opener row at the top when the
##     query looks like a URL, and an "ask OpenCode (DeepSeek Flash)" row at the
##     bottom that emits action_triggered("ask_agent", {"prompt": query}).

signal action_triggered(action_kind: String, payload: Dictionary)
signal dictation_requested()
signal remote_search_requested(query: String)
signal close_requested()

const WINDOW_SIZE_M := Vector2(0.64, 0.44)
const VIEWPORT_SIZE_PX := Vector2i(960, 660)
const REMOTE_SEARCH_DEBOUNCE_SEC := 0.25
const MAX_RESULTS := 60
const DRAG_DEADZONE_M := 0.024
const SEARCH_PLACEHOLDER := "Buscar apps, archivos, acciones o preguntar a la IA..."
const DICT_IDLE_TEXT := "🎙️ Dictar"
const DICT_ACTIVE_TEXT := "🎙️ Grabando..."
const ACCENT_CORAL := Color(1.0, 0.1882, 0.2824)
const ACCENT_TRANSPARENT := Color(0.0, 0.0, 0.0, 0.0)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSGlassShader := preload("res://scripts/ui/visionos_panel_glass.gdshader")
const ViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const AppRegistryScript := preload("res://scripts/workspace/app_registry.gd")
const ContextChromeScript := preload("res://scripts/ui/context_chrome.gd")

const FILTER_CHIPS := [
	{"id": "all", "label": "Todo"},
	{"id": "apps", "label": "Apps"},
	{"id": "surfaces", "label": "Superficies"},
	{"id": "windows", "label": "Ventanas"},
	{"id": "files", "label": "Archivos"},
	{"id": "actions", "label": "Acciones"},
]

const FILTER_GROUPS := {
	"all": ["apps", "surfaces", "windows", "files", "actions"],
	"apps": ["apps"],
	"surfaces": ["surfaces"],
	"windows": ["windows"],
	"files": ["files"],
	"actions": ["actions"],
}

const BUILTIN_QUICK_ACTIONS := [
	{
		"id": "recenter",
		"title": "Recentrar espacio",
		"subtitle": "Centra ventanas y orbe frente a ti",
		"keywords": "recentrar centrar resetear reset espacio workspace",
	},
	{
		"id": "show_desktop",
		"title": "Mostrar escritorio",
		"subtitle": "Solo orbe y menú, oculta el resto de ventanas",
		"keywords": "escritorio desktop ocultar ventanas solo orbe menu",
	},
	{
		"id": "scan_room",
		"title": "Escanear habitación",
		"subtitle": "Escanea y ancla el espacio físico",
		"keywords": "escanear scan habitacion entorno room malla",
	},
	{
		"id": "toggle_space_mode",
		"title": "Cambiar Shared MR / Full VR",
		"subtitle": "Alterna entre espacio compartido y VR total",
		"keywords": "shared mr full vr espacio modo passthrough inmersivo",
	},
	{
		"id": "undo",
		"title": "Deshacer última acción",
		"subtitle": "Revierte el último cambio espacial",
		"keywords": "deshacer undo atras revertir",
	},
	{
		"id": "redo",
		"title": "Rehacer acción",
		"subtitle": "Reaplica la última acción deshecha",
		"keywords": "rehacer redo adelante reaplicar",
	},
	{
		"id": "new_thread",
		"title": "Nuevo hilo OpenCode",
		"subtitle": "Abre una conversación nueva con el agente",
		"keywords": "nuevo hilo thread new_thread opencode chat agente conversacion",
	},
	{
		"id": "toggle_mic_mute",
		"title": "Silenciar / Activar Mic IA",
		"subtitle": "Activa o silencia el micrófono del asistente",
		"keywords": "silenciar activar mic microfono mute unmute voz ia",
	},
	{
		"id": "search_3d_models",
		"title": "Buscar modelos 3D en internet",
		"subtitle": "Trae modelos GLB públicos frente a vos",
		"keywords": "buscar modelos 3d internet web glb gltf objetos traer descargar",
	},
	{
		"id": "create_3d_chair",
		"title": "Armar una silla en 3D",
		"subtitle": "Genera una silla 3D multi-parte frente a vos",
		"keywords": "armar crear silla chair mueble 3d generar construir objeto",
	},
]

const DEFAULT_T3_SURFACES := [
	{
		"id": "browser",
		"title": "Browser",
		"subtitle": "Navegador web espacial",
		"keywords": "browser web navegador preview pagina",
	},
	{
		"id": "terminal",
		"title": "Terminal",
		"subtitle": "Consola remota del agente",
		"keywords": "terminal consola shell comandos",
	},
	{
		"id": "files",
		"title": "Files",
		"subtitle": "Explorador de archivos del proyecto",
		"keywords": "files archivos explorador vfs",
	},
	{
		"id": "diff",
		"title": "Diff",
		"subtitle": "Cambios y diferencias de código",
		"keywords": "diff cambios diferencias patch",
	},
	{
		"id": "openscad",
		"title": "3D OpenSCAD",
		"subtitle": "Visor y editor 3D OpenSCAD",
		"keywords": "3d openscad scad modelo cad",
	},
	{
		"id": "side_chat",
		"title": "Side Chat",
		"subtitle": "Chat lateral con OpenCode",
		"keywords": "side chat lateral opencode agente",
	},
	{
		"id": "subagents",
		"title": "Subagents",
		"subtitle": "Subagentes en paralelo",
		"keywords": "subagents subagentes agentes tareas",
	},
	{
		"id": "device",
		"title": "Device",
		"subtitle": "Estado y control del dispositivo",
		"keywords": "device dispositivo hardware quest pico xr",
	},
	{
		"id": "pull_request",
		"title": "Pull Request",
		"subtitle": "Revisión de Pull Requests",
		"keywords": "pull request pr revision merge",
	},
	{
		"id": "linked_items",
		"title": "Linked Items",
		"subtitle": "Elementos vinculados del proyecto",
		"keywords": "linked items vinculados referencias",
	},
]

static var _shadow_texture: ImageTexture = null

var _built: bool = false
var _is_open: bool = false
var _xr_manager: Node = null

# 3D nodes
var _viewport: SubViewport = null
var _surface: MeshInstance3D = null
var _glass_material: ShaderMaterial = null
var _collider: Area3D = null
var _bridge: Node3D = null
var _shadow_mesh: MeshInstance3D = null

# 2D UI nodes
var _search_field: PanelContainer = null
var _search_edit: LineEdit = null
var _clear_btn: Button = null
var _dict_btn: Button = null
var _scope_button: Button = null
var _dictation_status_panel: PanelContainer = null
var _dictation_status_label: Label = null
var _results_scroll: ScrollContainer = null
var _results_list: VBoxContainer = null
var _footer: HBoxContainer = null
var _footer_label: Label = null
var _filter_chips: Dictionary = {}
var _chrome_context: Node = null

# Spotlight state
var _query: String = ""
var _active_filter: String = "all"
var _suppress_search_signal: bool = false
var _dictating: bool = false
var _dictation_status_text: String = ""
var _pending_remote_search: String = ""
var _remote_debounce: Timer = null
var _catalog_explicit: bool = false

# Data sources (normalized records)
var _catalog_items: Array[Dictionary] = []
var _open_windows: Array[Dictionary] = []
var _remote_files: Array[Dictionary] = []
var _builtin_actions: Array[Dictionary] = []
var _current_results: Array[Dictionary] = []

# Drag state (GrabBar drag via SpatialSurfaceChrome)
var _dragging: bool = false
var _drag_hand: int = -1
var _drag_via_pinch: bool = false
var _direct_grab: bool = false
var _drag_depth: float = 0.0
var _drag_offset: Vector3 = Vector3.ZERO
var _drag_start_point: Vector3 = Vector3.ZERO
var _single_drag_unlocked: bool = false


func _init() -> void:
	visible = false
	_builtin_actions.clear()
	for action_v in BUILTIN_QUICK_ACTIONS:
		var action_d: Dictionary = action_v as Dictionary
		var action_id: String = String(action_d.get("id", ""))
		var title: String = String(action_d.get("title", ""))
		var payload := {
			"action_id": action_id,
			"id": action_id,
			"label": title,
		}
		_builtin_actions.append(_make_record(
			"actions",
			"quick_action",
			title,
			String(action_d.get("subtitle", "")),
			payload,
			String(action_d.get("keywords", "")),
			"ACCIÓN",
			"Ejecutar"
		))
	_catalog_items = _build_default_catalog()


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	_xr_manager = _get_xr_manager()
	_build_window()
	_sync_active_state()
	if visible:
		_is_open = true
		set_query_text(_query, true)
		_restart_remote_search_debounce()
	else:
		_rebuild_results()
	_update_dictation_ui()
	_update_footer_visibility()


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		var active: bool = is_visible_in_tree() if is_inside_tree() else visible
		if not active:
			_is_open = false
			_cancel_drag()
			if _remote_debounce != null:
				_remote_debounce.stop()
		_sync_active_state()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if not _dragging:
		_update_idle_facing(delta)
	if not _built:
		return
	var xr := _get_xr_manager()
	if xr == null:
		return
	if _dragging:
		_update_drag(xr, delta)
		get_surface_chrome().update_interaction(xr, self, true, false)
		return
	var state: Dictionary = get_surface_chrome().update_interaction(xr, self, false, false)
	if bool(state.get("close_requested", false)):
		request_close()
		return
	_try_begin_drag(xr)


func _input(event: InputEvent) -> void:
	if not is_inside_tree() or not is_visible_in_tree():
		return
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	# With the overflow popover open, ContextChrome owns Esc/Tab/arrows.
	if _chrome_context != null and bool(_chrome_context.call("is_menu_open")):
		return
	if key.pressed and not key.echo:
		if key.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			request_close()
			return
		var owner: Control = _viewport.gui_get_focus_owner() if _viewport != null else null
		var editing_search: bool = owner == _search_edit
		if key.keycode == KEY_TAB:
			# Let the inner viewport move focus through rows/chips/scope/close.
			_push_key_to_viewport(key)
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			if editing_search or owner == null:
				get_viewport().set_input_as_handled()
				trigger_top_result()
				return
			# A focused row/button handles Enter itself.
			_push_key_to_viewport(key)
			get_viewport().set_input_as_handled()
			return
		var typing: bool = key.unicode > 32 and key.unicode != 127 and not key.ctrl_pressed and not key.alt_pressed and not key.meta_pressed
		if not editing_search and typing and _search_edit != null:
			_search_edit.grab_focus()
	_push_key_to_viewport(key)
	get_viewport().set_input_as_handled()


func _push_key_to_viewport(key: InputEventKey) -> void:
	if _viewport == null or key == null:
		return
	var dup := key.duplicate() as InputEventKey
	if dup != null:
		_viewport.push_input(dup, true)


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Opens the Spotlight bar, optionally prefilled with [param initial_query].
func open_spotlight(initial_query: String = "") -> void:
	visible = true
	_is_open = true
	_sync_active_state()
	if _chrome_context != null and _chrome_context.has_method("close_menu"):
		_chrome_context.call("close_menu")
	if _built:
		_set_active_filter("all", false)
		set_query_text(initial_query, true)
		if _results_scroll != null:
			_results_scroll.scroll_vertical = 0
	else:
		_active_filter = "all"
		_query = initial_query
	if is_inside_tree() and get_tree() != null:
		SpatialAudioScript.play_spotlight(get_tree(), global_position)


## Hides the Spotlight bar and clears transient dictation/search state.
func close_spotlight() -> void:
	_is_open = false
	if _chrome_context != null and _chrome_context.has_method("close_menu"):
		_chrome_context.call("close_menu")
	_cancel_drag()
	if _remote_debounce != null:
		_remote_debounce.stop()
	_pending_remote_search = ""
	_remote_files.clear()
	_dictating = false
	_dictation_status_text = ""
	if _built:
		_update_dictation_ui()
	visible = false
	_sync_active_state()


## Requests window close (CloseOrb / Escape): hides then notifies listeners.
func request_close() -> void:
	close_spotlight()
	close_requested.emit()


## Sets the search text (used by callers and when STT dictation completes).
func set_query_text(text: String, auto_focus: bool = true) -> void:
	_query = text
	if _search_edit != null and _search_edit.text != text:
		_suppress_search_signal = true
		_search_edit.text = text
		_suppress_search_signal = false
	if _clear_btn != null:
		_clear_btn.visible = not _query.is_empty()
	if _query.strip_edges().is_empty() and not _remote_files.is_empty():
		_remote_files.clear()
	_rebuild_results()
	_restart_remote_search_debounce()
	if auto_focus and _built and _search_edit != null:
		_search_edit.grab_focus()
		_search_edit.caret_column = _search_edit.text.length()


## Shows/clears the active dictation state on the Dictar pill and status banner.
func set_dictating(active: bool, status_text: String = "") -> void:
	_dictating = active
	_dictation_status_text = status_text
	_update_dictation_ui()


## Feeds apps and T3 surfaces into the catalog (replaces previous catalog).
func set_catalog_items(items: Array) -> void:
	_catalog_explicit = true
	_catalog_items.clear()
	for i in range(items.size()):
		var rec := _normalize_catalog_item(items[i], i)
		if not rec.is_empty():
			_catalog_items.append(rec)
	_rebuild_results()


## Feeds open windows / volumes; activating a row emits focus_window.
func set_open_windows(items: Array) -> void:
	_open_windows.clear()
	for i in range(items.size()):
		var rec := _normalize_window_item(items[i], i)
		if not rec.is_empty():
			_open_windows.append(rec)
	_rebuild_results()


## Feeds remote file paths (strings or dictionaries) returned for the query.
func set_remote_files(paths: Array) -> void:
	_remote_files.clear()
	var seen: Dictionary = {}
	for raw_v in paths:
		var rec := _normalize_remote_file(raw_v)
		if rec.is_empty():
			continue
		var payload: Dictionary = rec.get("payload", {}) as Dictionary
		var key: String = String(payload.get("path", rec.get("title", "")))
		if seen.has(key):
			continue
		seen[key] = true
		_remote_files.append(rec)
	_rebuild_results()


## Activates the first visible result (Enter / text_submitted). Returns true if
## a result was activated.
func trigger_top_result() -> bool:
	var results: Array[Dictionary] = _compute_results()
	_current_results = results
	if results.is_empty():
		return false
	_activate_record(results[0])
	return true


func get_glass_material() -> ShaderMaterial:
	return _glass_material


func is_spotlight_open() -> bool:
	return _is_open


func is_dragging() -> bool:
	return _dragging


# ---------------------------------------------------------------------------
# 3D structure
# ---------------------------------------------------------------------------

func _build_window() -> void:
	if _built:
		return
	_build_viewport_and_surface()
	_build_collider_and_bridge()
	_build_drop_shadow()
	_build_chrome()
	_build_ui()
	_build_remote_debounce_timer()
	_built = true


func _build_viewport_and_surface() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "PanelViewport"
	_viewport.size = VIEWPORT_SIZE_PX
	_viewport.own_world_3d = false
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.gui_embed_subwindows = true
	_viewport.msaa_2d = Viewport.MSAA_DISABLED
	_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if visible else SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	_surface = MeshInstance3D.new()
	_surface.name = "Surface"
	var quad := QuadMesh.new()
	quad.size = WINDOW_SIZE_M
	_surface.mesh = quad
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := ShaderMaterial.new()
	mat.shader = VisionOSGlassShader
	mat.set_shader_parameter("content_tex", _viewport.get_texture())
	mat.set_shader_parameter("aspect_ratio", WINDOW_SIZE_M.x / maxf(WINDOW_SIZE_M.y, 0.01))
	mat.set_shader_parameter("corner_radius", 0.032)
	mat.set_shader_parameter("border_width", 0.004)
	mat.set_shader_parameter("border_color", Color(0.949, 0.941, 0.961, 0.14))
	mat.set_shader_parameter("glass_tint", Color(0.0471, 0.0392, 0.0549, 0.88))
	mat.set_shader_parameter("hover_mix", 0.0)
	mat.set_shader_parameter("focus_dim", 1.0)
	mat.set_shader_parameter("panel_alpha", 1.0)
	_surface.material_override = mat
	_glass_material = mat
	add_child(_surface)


func _build_collider_and_bridge() -> void:
	_collider = Area3D.new()
	_collider.name = "Collider"
	_collider.collision_layer = 2
	_collider.collision_mask = 0
	_collider.monitorable = true
	var shape := CollisionShape3D.new()
	shape.name = "ColliderShape"
	var box := BoxShape3D.new()
	box.size = Vector3(WINDOW_SIZE_M.x, WINDOW_SIZE_M.y, 0.02)
	shape.shape = box
	_collider.add_child(shape)
	add_child(_collider)

	_bridge = ViewportBridgeScript.new() as Node3D
	if _bridge != null:
		_bridge.name = "Bridge"
		_bridge.set("sub_viewport_path", NodePath("../PanelViewport"))
		_bridge.set("surface_path", NodePath("../Surface"))
		_bridge.set("collider_path", NodePath("../Collider"))
		add_child(_bridge)


func _build_drop_shadow() -> void:
	if _shadow_mesh != null:
		return
	var shadow := MeshInstance3D.new()
	shadow.name = "DropShadow"
	var quad := QuadMesh.new()
	quad.size = WINDOW_SIZE_M + Vector2(0.08, 0.08)
	shadow.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = _get_shadow_texture()
	mat.albedo_color = Color(0.0, 0.02, 0.06, 0.42)
	shadow.material_override = mat
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.position = Vector3(0.0, -0.008, -0.014)
	add_child(shadow)
	_shadow_mesh = shadow


static func _get_shadow_texture() -> ImageTexture:
	if _shadow_texture != null:
		return _shadow_texture
	var sz := 64
	var img := Image.create_empty(sz, sz, false, Image.FORMAT_RGBA8)
	var half := Vector2(float(sz) * 0.5, float(sz) * 0.5)
	var inner := half * 0.68
	var rad := float(sz) * 0.14
	for y in sz:
		for x in sz:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5) - half
			var q := Vector2(
				maxf(absf(p.x) - (inner.x - rad), 0.0),
				maxf(absf(p.y) - (inner.y - rad), 0.0)
			)
			var d: float = q.length() + minf(
				maxf(absf(p.x) - (inner.x - rad), absf(p.y) - (inner.y - rad)),
				0.0
			) - rad
			var t := clampf(1.0 - (d / (float(sz) * 0.28)), 0.0, 1.0)
			var alpha := t * t * 0.85
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	_shadow_texture = ImageTexture.create_from_image(img)
	return _shadow_texture


func _build_chrome() -> void:
	var bar_w: float = clampf(WINDOW_SIZE_M.x * 0.34, 0.18, 0.34)
	var col_w: float = maxf(bar_w + 0.06, clampf(WINDOW_SIZE_M.x * 0.50, 0.28, 0.48))
	var chrome := get_surface_chrome()
	chrome.attach(
		self,
		Vector3(0.0, -WINDOW_SIZE_M.y * 0.5 - 0.044, 0.016),
		bar_w,
		col_w,
		true,
		0.0075,
		0.042
	)
	chrome.half_width = clampf(WINDOW_SIZE_M.x * 0.24, 0.14, 0.23)
	if chrome.root != null:
		chrome.root.name = "GrabBar"


func _build_remote_debounce_timer() -> void:
	_remote_debounce = Timer.new()
	_remote_debounce.name = "RemoteSearchDebounce"
	_remote_debounce.wait_time = REMOTE_SEARCH_DEBOUNCE_SEC
	_remote_debounce.one_shot = true
	_remote_debounce.timeout.connect(_on_remote_search_debounce_timeout)
	add_child(_remote_debounce)


func _sync_active_state() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	if _viewport != null:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if _collider != null:
		_collider.collision_layer = 2 if active else 0
		_collider.monitorable = active
	get_surface_chrome().set_visible(active)


# ---------------------------------------------------------------------------
# 2D UI construction
# ---------------------------------------------------------------------------

func _build_theme() -> Theme:
	var t: Theme = VisionOSThemeScript.make_button_theme(Color(0.72, 0.84, 1.0))
	var track := _make_stylebox(Color(1.0, 1.0, 1.0, 0.05), ACCENT_TRANSPARENT, 4, 0.0, 0.0, 0)
	track.content_margin_left = 3.0
	track.content_margin_right = 3.0
	var grabber := _make_stylebox(Color(1.0, 1.0, 1.0, 0.26), ACCENT_TRANSPARENT, 4, 0.0, 0.0, 0)
	grabber.content_margin_left = 3.0
	grabber.content_margin_right = 3.0
	var grabber_hl := _make_stylebox(Color(1.0, 1.0, 1.0, 0.50), ACCENT_TRANSPARENT, 4, 0.0, 0.0, 0)
	grabber_hl.content_margin_left = 3.0
	grabber_hl.content_margin_right = 3.0
	t.set_stylebox("scroll", "VScrollBar", track)
	t.set_stylebox("grabber", "VScrollBar", grabber)
	t.set_stylebox("grabber_highlight", "VScrollBar", grabber_hl)
	t.set_stylebox("grabber_pressed", "VScrollBar", grabber_hl)
	t.set_color("font_color", "Label", VisionOSThemeScript.TEXT_PRIMARY)
	t.set_font_size("font_size", "Label", 16)
	return t


func _build_ui() -> void:
	var root := Control.new()
	root.name = "SpotlightRoot"
	root.theme = _build_theme()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_viewport.add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_chrome_context = ContextChromeScript.new()
	_chrome_context.name = "ContextChrome"
	root.add_child(_chrome_context)
	_chrome_context.call("setup", root, _bridge, 18.0)
	_chrome_context.call("set_dwell_exempt", true)
	_chrome_context.set("menu_provider", Callable(self, "_build_scope_menu_items"))

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_bottom", 140)
	root.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var column := VBoxContainer.new()
	column.name = "MainColumn"
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 12)
	margin.add_child(column)

	# --- Top search bar ---------------------------------------------------
	var search_bar := HBoxContainer.new()
	search_bar.name = "SearchBar"
	search_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	search_bar.custom_minimum_size = Vector2(0.0, 86.0)
	search_bar.add_theme_constant_override("separation", 10)
	column.add_child(search_bar)

	_search_field = PanelContainer.new()
	_search_field.name = "SearchField"
	_search_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_search_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_field.size_flags_vertical = Control.SIZE_FILL
	_search_field.add_theme_stylebox_override("panel", _make_stylebox(
		Color(1.0, 1.0, 1.0, 0.10),
		Color(1.0, 1.0, 1.0, 0.22),
		22,
		14.0,
		10.0
	))
	search_bar.add_child(_search_field)

	var search_row := HBoxContainer.new()
	search_row.name = "SearchRow"
	search_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	search_row.add_theme_constant_override("separation", 8)
	_search_field.add_child(search_row)

	var glass_icon := Label.new()
	glass_icon.name = "SearchIcon"
	glass_icon.text = "🔍"
	glass_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glass_icon.add_theme_font_size_override("font_size", 24)
	glass_icon.add_theme_color_override("font_color", Color(0.90, 0.93, 0.98, 0.90))
	glass_icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glass_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	search_row.add_child(glass_icon)

	_search_edit = LineEdit.new()
	_search_edit.name = "SearchEdit"
	_search_edit.placeholder_text = SEARCH_PLACEHOLDER
	_search_edit.flat = true
	_search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search_edit.size_flags_vertical = Control.SIZE_FILL
	_search_edit.caret_blink = true
	_search_edit.caret_blink_interval = 0.6
	_search_edit.select_all_on_focus = false
	_search_edit.max_length = 256
	_search_edit.add_theme_font_size_override("font_size", 22)
	_search_edit.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
	_search_edit.add_theme_color_override(
		"font_placeholder_color",
		Color(0.70, 0.74, 0.80, 0.80)
	)
	_search_edit.add_theme_color_override("font_selected_color", VisionOSThemeScript.TEXT_PRIMARY)
	_search_edit.add_theme_color_override("caret_color", Color(0.88, 0.94, 1.0, 1.0))
	_search_edit.add_theme_color_override("selection_color", Color(0.55, 0.72, 0.98, 0.36))
	_search_edit.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	_search_edit.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_search_edit.add_theme_stylebox_override("read_only", StyleBoxEmpty.new())
	_search_edit.text = _query
	_search_edit.text_changed.connect(_on_search_text_changed)
	_search_edit.text_submitted.connect(_on_search_text_submitted)
	_search_edit.focus_entered.connect(_on_search_focus_changed.bind(true))
	_search_edit.focus_exited.connect(_on_search_focus_changed.bind(false))
	search_row.add_child(_search_edit)

	_clear_btn = Button.new()
	_clear_btn.name = "ClearButton"
	_clear_btn.text = "×"
	_clear_btn.focus_mode = Control.FOCUS_ALL
	_clear_btn.custom_minimum_size = Vector2(66.0, 66.0)
	_clear_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_clear_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_clear_btn.tooltip_text = "Limpiar búsqueda"
	_clear_btn.add_theme_font_size_override("font_size", 28)
	VisionOSThemeScript.enforce_button_ergonomics(_clear_btn)
	_apply_clear_button_styles()
	_clear_btn.pressed.connect(_on_clear_pressed)
	_clear_btn.visible = not _query.is_empty()
	search_row.add_child(_clear_btn)

	_dict_btn = Button.new()
	_dict_btn.name = "DictateButton"
	_dict_btn.text = "🎙"
	_dict_btn.focus_mode = Control.FOCUS_ALL
	_dict_btn.custom_minimum_size = Vector2(66.0, 66.0)
	_dict_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dict_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_dict_btn.tooltip_text = "Dictar búsqueda por voz"
	_dict_btn.add_theme_font_size_override("font_size", 24)
	_dict_btn.pressed.connect(_on_dictate_pressed)
	VisionOSThemeScript.enforce_button_ergonomics(_dict_btn)
	_apply_dict_button_styles()
	search_row.add_child(_dict_btn)

	# --- Dictation status banner -----------------------------------------
	_dictation_status_panel = PanelContainer.new()
	_dictation_status_panel.name = "DictationStatus"
	_dictation_status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dictation_status_panel.add_theme_stylebox_override("panel", _make_stylebox(
		Color(ACCENT_CORAL.r, ACCENT_CORAL.g, ACCENT_CORAL.b, 0.20),
		Color(ACCENT_CORAL.r, ACCENT_CORAL.g, ACCENT_CORAL.b, 0.55),
		14,
		14.0,
		8.0
	))
	_dictation_status_panel.visible = false
	column.add_child(_dictation_status_panel)

	var status_row := HBoxContainer.new()
	status_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_row.add_theme_constant_override("separation", 8)
	_dictation_status_panel.add_child(status_row)

	var status_dot := Label.new()
	status_dot.name = "DictationDot"
	status_dot.text = "●"
	status_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_dot.add_theme_font_size_override("font_size", 16)
	status_dot.add_theme_color_override("font_color", Color(0.92, 0.52, 0.54, 1.0))
	status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	status_row.add_child(status_dot)

	_dictation_status_label = Label.new()
	_dictation_status_label.name = "DictationStatusLabel"
	_dictation_status_label.text = ""
	_dictation_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dictation_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dictation_status_label.add_theme_font_size_override("font_size", 16)
	_dictation_status_label.add_theme_color_override("font_color", Color(0.95, 0.91, 0.92, 0.96))
	_dictation_status_label.clip_text = true
	_dictation_status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status_row.add_child(_dictation_status_label)

	# --- Scope selector (single popover trigger replaces the 6 chips) -----
	var filter_row := HBoxContainer.new()
	filter_row.name = "FilterRow"
	filter_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	filter_row.add_theme_constant_override("separation", 22)
	column.add_child(filter_row)

	_filter_chips.clear()
	_scope_button = _chrome_context.call("make_menu_button", "ScopeMenu", "Todo ▾", "Alcance y acciones") as Button
	_scope_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_scope_button.custom_minimum_size = Vector2(190.0, 66.0)
	filter_row.add_child(_scope_button)

	# --- Scrollable results ----------------------------------------------
	_results_scroll = ScrollContainer.new()
	_results_scroll.name = "ResultsScroll"
	_results_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_results_scroll.custom_minimum_size = Vector2(0.0, 180.0)
	_results_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_results_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_results_scroll.follow_focus = true
	column.add_child(_results_scroll)

	_results_list = VBoxContainer.new()
	_results_list.name = "ResultsList"
	_results_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_results_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_results_list.add_theme_constant_override("separation", 22)
	_results_scroll.add_child(_results_list)

	# --- Footer (fades in only while the search field has focus) ----------
	var footer := HBoxContainer.new()
	footer.name = "Footer"
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_constant_override("separation", 10)
	footer.modulate = Color(1.0, 1.0, 1.0, 0.0)
	column.add_child(footer)
	_footer = footer

	_footer_label = Label.new()
	_footer_label.name = "FooterStatus"
	_footer_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer_label.add_theme_font_size_override("font_size", 14)
	_footer_label.add_theme_color_override("font_color", Color(0.74, 0.78, 0.84, 0.85))
	_footer_label.clip_text = true
	_footer_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	footer.add_child(_footer_label)

	var footer_hint := Label.new()
	footer_hint.name = "FooterHint"
	footer_hint.text = "🎙 Voz: Dictar · ↵ Enter · Esc cerrar"
	footer_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_hint.add_theme_font_size_override("font_size", 14)
	footer_hint.add_theme_color_override("font_color", Color(0.74, 0.78, 0.84, 0.72))
	footer_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	footer.add_child(footer_hint)

	var ornament_close := Button.new()
	ornament_close.name = "OrnamentCloseButton"
	ornament_close.text = "✕"
	ornament_close.tooltip_text = "Cerrar Spotlight (Esc)"
	ornament_close.focus_mode = Control.FOCUS_NONE
	ornament_close.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ornament_close.add_theme_font_size_override("font_size", 24)
	ornament_close.pressed.connect(request_close)
	_chrome_context.call("add_ornament_control", ornament_close)
	_chrome_context.call("style_icon_button", ornament_close, false)


# ---------------------------------------------------------------------------
# Styling helpers
# ---------------------------------------------------------------------------

func _make_stylebox(
	bg: Color,
	border: Color,
	radius: int,
	margin_h: float,
	margin_v: float,
	border_width: int = 1
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin_h
	sb.content_margin_right = margin_h
	sb.content_margin_top = margin_v
	sb.content_margin_bottom = margin_v
	sb.set_anti_aliased(true)
	sb.set_corner_detail(6)
	return sb


func _apply_clear_button_styles() -> void:
	if _clear_btn == null:
		return
	_clear_btn.add_theme_stylebox_override("normal", _make_stylebox(Color(1.0, 1.0, 1.0, 0.0), ACCENT_TRANSPARENT, 33, 0.0, 0.0, 0))
	_clear_btn.add_theme_stylebox_override("hover", _make_stylebox(Color(1.0, 1.0, 1.0, 0.16), Color(1.0, 1.0, 1.0, 0.24), 33, 0.0, 0.0))
	_clear_btn.add_theme_stylebox_override("pressed", _make_stylebox(Color(1.0, 1.0, 1.0, 0.26), Color(1.0, 1.0, 1.0, 0.34), 33, 0.0, 0.0))
	_clear_btn.add_theme_stylebox_override("hover_pressed", _make_stylebox(Color(1.0, 1.0, 1.0, 0.30), Color(1.0, 1.0, 1.0, 0.40), 33, 0.0, 0.0))
	_clear_btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(VisionOSThemeScript.TEXT_PRIMARY, 33, 2, 3.0))
	_clear_btn.add_theme_color_override("font_color", Color(0.86, 0.90, 0.95, 0.86))
	_clear_btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0, 1.0))
	_clear_btn.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0, 1.0))
	_clear_btn.add_theme_color_override("font_hover_pressed_color", Color(1.0, 1.0, 1.0, 1.0))


func _apply_chip_styles(chip: Button) -> void:
	if chip == null:
		return
	chip.add_theme_stylebox_override("normal", VisionOSThemeScript.make_chip_style(false, Vector4(10.0, 8.0, 10.0, 8.0)))
	chip.add_theme_stylebox_override("hover", _make_stylebox(Color(1.0, 1.0, 1.0, 0.16), ACCENT_TRANSPARENT, 10, 10.0, 8.0, 0))
	chip.add_theme_stylebox_override("pressed", VisionOSThemeScript.make_chip_style(true, Vector4(10.0, 8.0, 10.0, 8.0)))
	chip.add_theme_stylebox_override("hover_pressed", VisionOSThemeScript.make_chip_style(true, Vector4(10.0, 8.0, 10.0, 8.0)))
	chip.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(VisionOSThemeScript.TEXT_PRIMARY, 10, 2, 3.0))
	chip.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_SECONDARY)
	chip.add_theme_color_override("font_hover_color", VisionOSThemeScript.TEXT_PRIMARY)
	chip.add_theme_color_override("font_pressed_color", VisionOSThemeScript.TEXT_ON_LIGHT)
	chip.add_theme_color_override("font_hover_pressed_color", VisionOSThemeScript.TEXT_ON_LIGHT)


func _apply_dict_button_styles() -> void:
	if _dict_btn == null:
		return
	if _chrome_context != null and is_instance_valid(_chrome_context):
		_chrome_context.call("style_icon_button", _dict_btn, _dictating)


func _badge_accent_for_group(group: String) -> Color:
	match group:
		"apps":
			return Color(0.64, 0.82, 1.0, 1.0)
		"surfaces":
			return Color(0.68, 0.92, 0.86, 1.0)
		"windows":
			return Color(0.82, 0.78, 1.0, 1.0)
		"files":
			return Color(0.98, 0.86, 0.62, 1.0)
		"actions":
			return Color(0.96, 0.76, 0.78, 1.0)
		"url":
			return Color(0.64, 0.88, 0.98, 1.0)
		"agent":
			return Color(0.90, 0.84, 1.0, 1.0)
		_:
			return Color(0.86, 0.90, 0.96, 1.0)


func _make_badge(
	text: String,
	text_color: Color,
	bg_color: Color,
	min_width: float,
	font_size: int
) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(min_width, 34.0)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	panel.add_theme_stylebox_override("panel", _make_stylebox(
		bg_color,
		Color(text_color.r, text_color.g, text_color.b, 0.34),
		12,
		6.0,
		4.0
	))
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", text_color)
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	panel.add_child(lbl)
	return panel


# ---------------------------------------------------------------------------
# UI callbacks
# ---------------------------------------------------------------------------

func _on_search_text_changed(new_text: String) -> void:
	if _suppress_search_signal:
		return
	_query = new_text
	if _clear_btn != null:
		_clear_btn.visible = not _query.is_empty()
	if _query.strip_edges().is_empty() and not _remote_files.is_empty():
		_remote_files.clear()
	_rebuild_results()
	_restart_remote_search_debounce()


func _on_search_text_submitted(_new_text: String) -> void:
	trigger_top_result()


func _on_clear_pressed() -> void:
	set_query_text("", true)


func _on_dictate_pressed() -> void:
	dictation_requested.emit()


func _on_filter_chip_toggled(toggled_on: bool, chip_id: String) -> void:
	if not toggled_on:
		return
	_on_filter_chip_pressed(chip_id)


func _on_filter_chip_pressed(chip_id: String) -> void:
	if _active_filter == chip_id:
		return
	_set_active_filter(chip_id, true)


func _build_scope_menu_items() -> Array:
	var items: Array = []
	items.append({"header": "Alcance"})
	for chip_def_v: Variant in FILTER_CHIPS:
		if not (chip_def_v is Dictionary):
			continue
		var chip_def: Dictionary = chip_def_v as Dictionary
		var chip_id: String = String(chip_def.get("id", "all"))
		var label_text: String = String(chip_def.get("label", chip_id))
		var prefix: String = "✓ " if chip_id == _active_filter else ""
		items.append({
			"text": prefix + label_text,
			"callback": Callable(self, "_on_filter_chip_pressed").bind(chip_id),
		})
	items.append({"header": "Acciones"})
	items.append({
		"text": "■ Detener dictado" if _dictating else "🎙 Dictar",
		"callback": Callable(self, "_on_dictate_pressed"),
	})
	items.append({
		"text": "× Limpiar búsqueda",
		"callback": Callable(self, "_on_clear_pressed"),
	})
	return items


func _set_active_filter(filter_id: String, rebuild: bool = true) -> void:
	_active_filter = filter_id
	if _scope_button != null and is_instance_valid(_scope_button):
		var label_text: String = filter_id
		for chip_def_v in FILTER_CHIPS:
			if chip_def_v is Dictionary and String((chip_def_v as Dictionary).get("id", "")) == filter_id:
				label_text = String((chip_def_v as Dictionary).get("label", filter_id))
				break
		_scope_button.text = label_text + " ▾"
	if not rebuild:
		return
	_rebuild_results()
	if _results_scroll != null:
		_results_scroll.scroll_vertical = 0


func _on_search_focus_changed(focused: bool) -> void:
	_update_footer_visibility()
	if _search_field == null:
		return
	if focused:
		_search_field.add_theme_stylebox_override("panel", _make_stylebox(
			Color(1.0, 1.0, 1.0, 0.13),
			Color(0.82, 0.90, 1.0, 0.50),
			22,
			14.0,
			10.0
		))
		if _glass_material != null:
			_glass_material.set_shader_parameter("hover_mix", 1.0)
	else:
		_search_field.add_theme_stylebox_override("panel", _make_stylebox(
			Color(1.0, 1.0, 1.0, 0.10),
			Color(1.0, 1.0, 1.0, 0.22),
			22,
			14.0,
			10.0
		))
		if _glass_material != null:
			_glass_material.set_shader_parameter("hover_mix", 0.0)


func _update_footer_visibility() -> void:
	if _footer == null or not is_instance_valid(_footer):
		return
	var focused: bool = _search_edit != null and _search_edit.has_focus()
	_footer.modulate.a = 1.0 if focused else 0.0


func _update_dictation_ui() -> void:
	if not _built:
		return
	if _dict_btn != null:
		_dict_btn.text = "■" if _dictating else "🎙"
		_dict_btn.tooltip_text = "Detener dictado" if _dictating else "Dictar búsqueda por voz"
	_apply_dict_button_styles()
	if _dictation_status_panel != null:
		var show_status: bool = _dictating or not _dictation_status_text.strip_edges().is_empty()
		_dictation_status_panel.visible = show_status
		if show_status and _dictation_status_label != null:
			var txt: String = _dictation_status_text.strip_edges()
			if txt.is_empty():
				txt = "Escuchando… habla ahora · pulsa Dictar de nuevo para detener"
			_dictation_status_label.text = txt


func _on_result_pressed(index: int) -> void:
	if index < 0 or index >= _current_results.size():
		return
	_activate_record(_current_results[index])


func _activate_record(rec: Dictionary) -> void:
	var kind: String = String(rec.get("action_kind", ""))
	var payload: Dictionary = {}
	var raw_payload: Variant = rec.get("payload", null)
	if raw_payload is Dictionary:
		payload = (raw_payload as Dictionary).duplicate(true)
	close_spotlight()
	if is_inside_tree() and get_tree() != null:
		SpatialAudioScript.play_click(get_tree(), global_position)
	action_triggered.emit(kind, payload)


func _restart_remote_search_debounce() -> void:
	var q: String = _query.strip_edges()
	_pending_remote_search = q
	if _remote_debounce == null:
		return
	_remote_debounce.stop()
	if q.is_empty():
		return
	_remote_debounce.start(REMOTE_SEARCH_DEBOUNCE_SEC)


func _on_remote_search_debounce_timeout() -> void:
	var q: String = _query.strip_edges()
	if q.is_empty() or q != _pending_remote_search:
		return
	remote_search_requested.emit(q)


# ---------------------------------------------------------------------------
# Result computation & rendering
# ---------------------------------------------------------------------------

func _rebuild_results() -> void:
	_current_results = _compute_results()
	if not _built or _results_list == null:
		return
	for child in _results_list.get_children():
		_results_list.remove_child(child)
		child.queue_free()
	var query_trimmed: String = _query.strip_edges()
	if _current_results.is_empty():
		_results_list.add_child(_make_empty_row())
	else:
		var last_header: String = ""
		for i in range(_current_results.size()):
			var rec: Dictionary = _current_results[i]
			if query_trimmed.is_empty():
				var header_txt: String = _section_title_for_group(String(rec.get("group", "")))
				if not header_txt.is_empty() and header_txt != last_header:
					last_header = header_txt
					_results_list.add_child(_make_section_header(header_txt))
			_results_list.add_child(_make_result_row(rec, i))
	if _footer_label != null:
		var count: int = _current_results.size()
		if query_trimmed.is_empty():
			_footer_label.text = "%d elementos · escribe o dicta para filtrar" % count
		else:
			_footer_label.text = "%d resultados · ↵ abre el primero · Esc cierra" % count
	if _results_scroll != null:
		_results_scroll.scroll_vertical = 0


func _compute_results() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw_query: String = _query.strip_edges()
	var folded_query: String = _fold_text(raw_query)
	var tokens: PackedStringArray = folded_query.split(" ", false)
	var allowed_groups: Array = FILTER_GROUPS.get(_active_filter, FILTER_GROUPS["all"]) as Array

	# Smart URL fallback (top row) for non-empty queries that look like a URL.
	if not raw_query.is_empty() and _looks_like_url(raw_query):
		var url: String = _normalize_url(raw_query)
		var url_rec: Dictionary = _make_record(
			"url",
			"open_url",
			"🌐 Abrir en Browser: %s" % url,
			"Abrir enlace en el navegador espacial",
			{"url": url},
			"web url navegador browser abrir enlace link %s" % raw_query,
			"WEB",
			"Browser"
		)
		out.append(url_rec)
		out.append(_make_record(
			"url",
			"project_add_web",
			"Agregar al proyecto: %s" % url,
			"Crea una ventana web vinculada al proyecto y al Idea Map",
			{"url": url, "title": ""},
			"proyecto proyecto agregar sumar web fuente idea map url %s" % raw_query,
			"PROYECTO",
			"Agregar"
		))

	if raw_query.is_empty():
		if allowed_groups.has("apps") or allowed_groups.has("surfaces"):
			for rec_v in _catalog_items:
				var rec: Dictionary = rec_v as Dictionary
				if allowed_groups.has(String(rec.get("group", ""))):
					out.append(rec.duplicate(true))
		if allowed_groups.has("windows"):
			for rec_v in _open_windows:
				out.append((rec_v as Dictionary).duplicate(true))
		if allowed_groups.has("actions"):
			for rec_v in _builtin_actions:
				out.append((rec_v as Dictionary).duplicate(true))
		return out

	var scored: Array[Dictionary] = []
	var candidates: Array[Dictionary] = []
	if allowed_groups.has("apps") or allowed_groups.has("surfaces"):
		for rec_v in _catalog_items:
			var rec: Dictionary = rec_v as Dictionary
			if allowed_groups.has(String(rec.get("group", ""))):
				candidates.append(rec)
	if allowed_groups.has("windows"):
		for rec_v in _open_windows:
			candidates.append(rec_v as Dictionary)
	if allowed_groups.has("files"):
		for rec_v in _remote_files:
			candidates.append(rec_v as Dictionary)
	if allowed_groups.has("actions"):
		for rec_v in _builtin_actions:
			candidates.append(rec_v as Dictionary)

	var order_counter: int = 0
	for rec_v in candidates:
		var rec: Dictionary = rec_v as Dictionary
		var score: float = _score_candidate(rec, folded_query, tokens)
		if score < 0.0:
			continue
		var item: Dictionary = rec.duplicate(true)
		item["score"] = score
		item["_order"] = order_counter
		order_counter += 1
		scored.append(item)

	scored.sort_custom(_sort_scored)
	var max_scored: int = maxi(0, MAX_RESULTS - 1 - out.size())
	for i in range(mini(scored.size(), max_scored)):
		out.append(scored[i])

	# Smart ask-agent fallback (always present when the query is non-empty).
	var prompt_text: String = raw_query
	var ask_rec: Dictionary = _make_record(
		"agent",
		"ask_agent",
		"✨ Preguntar a OpenCode (DeepSeek Flash): \"%s\"" % prompt_text,
		"Enviar esta consulta al agente con DeepSeek Flash",
		{"prompt": prompt_text},
		"ia agente opencode deepseek flash preguntar ask chat asistente",
		"IA",
		"OpenCode"
	)
	out.append(ask_rec)
	return out


func _make_empty_row() -> Control:
	var panel := PanelContainer.new()
	panel.name = "EmptyState"
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.custom_minimum_size = Vector2(0.0, 96.0)
	panel.add_theme_stylebox_override("panel", _make_stylebox(
		Color(1.0, 1.0, 1.0, 0.05),
		Color(1.0, 1.0, 1.0, 0.10),
		18,
		16.0,
		14.0
	))
	var lbl := Label.new()
	lbl.text = "Sin resultados · prueba con otro término o pregunta a la IA"
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 17)
	lbl.add_theme_color_override("font_color", Color(0.78, 0.82, 0.88, 0.88))
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(lbl)
	return panel


func _make_section_header(text: String) -> Label:
	var lbl := Label.new()
	lbl.name = "SectionHeader"
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.custom_minimum_size = Vector2(0.0, 26.0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(0.72, 0.77, 0.84, 0.88))
	return lbl


func _make_result_row(rec: Dictionary, index: int) -> Button:
	var query_active: bool = not _query.strip_edges().is_empty()
	var is_top: bool = query_active and index == 0
	var row := Button.new()
	row.name = "ResultRow_%d" % index
	row.focus_mode = Control.FOCUS_ALL
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	row.custom_minimum_size = Vector2(0.0, 66.0)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.text = ""
	var bg_normal := Color(1.0, 1.0, 1.0, 0.12 if is_top else 0.055)
	var border_normal := Color(1.0, 1.0, 1.0, 0.24 if is_top else 0.09)
	row.add_theme_stylebox_override("normal", _make_stylebox(bg_normal, border_normal, 18, 0.0, 0.0))
	row.add_theme_stylebox_override("hover", _make_stylebox(Color(1.0, 1.0, 1.0, 0.20), Color(1.0, 1.0, 1.0, 0.34), 18, 0.0, 0.0))
	row.add_theme_stylebox_override("pressed", _make_stylebox(Color(1.0, 1.0, 1.0, 0.28), Color(1.0, 1.0, 1.0, 0.44), 18, 0.0, 0.0))
	row.add_theme_stylebox_override("hover_pressed", _make_stylebox(Color(1.0, 1.0, 1.0, 0.32), Color(1.0, 1.0, 1.0, 0.50), 18, 0.0, 0.0))
	row.add_theme_stylebox_override("disabled", _make_stylebox(bg_normal, border_normal, 18, 0.0, 0.0))
	row.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(VisionOSThemeScript.TEXT_PRIMARY, 18, 2, 3.0))
	row.focus_entered.connect(func() -> void:
		if _results_scroll != null and is_instance_valid(_results_scroll) and _results_scroll.has_method("ensure_control_visible"):
			_results_scroll.call("ensure_control_visible", row)
	)
	row.pressed.connect(_on_result_pressed.bind(index))

	var margin := MarginContainer.new()
	margin.name = "RowMargin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_bottom", 6)
	row.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var hbox := HBoxContainer.new()
	hbox.name = "RowContent"
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_theme_constant_override("separation", 12)
	margin.add_child(hbox)

	var index_badge := _make_badge(
		str(index + 1),
		Color(0.94, 0.96, 1.0, 0.92),
		Color(1.0, 1.0, 1.0, 0.10),
		36.0,
		13
	)
	hbox.add_child(index_badge)

	var group: String = String(rec.get("group", ""))
	var accent: Color = _badge_accent_for_group(group)
	var badge_text: String = String(rec.get("badge", ""))
	var badge := _make_badge(
		badge_text,
		accent,
		Color(accent.r, accent.g, accent.b, 0.20),
		110.0,
		13
	)
	hbox.add_child(badge)

	var text_col := VBoxContainer.new()
	text_col.name = "TextColumn"
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_col.clip_contents = true
	text_col.add_theme_constant_override("separation", 2)
	hbox.add_child(text_col)

	var title_lbl := Label.new()
	title_lbl.name = "Title"
	title_lbl.text = String(rec.get("title", ""))
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.clip_text = true
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.add_theme_font_size_override("font_size", 21)
	title_lbl.add_theme_color_override("font_color", VisionOSThemeScript.TEXT_PRIMARY)
	text_col.add_child(title_lbl)

	var subtitle_text: String = String(rec.get("subtitle", ""))
	if not subtitle_text.is_empty():
		var sub_lbl := Label.new()
		sub_lbl.name = "Subtitle"
		sub_lbl.text = subtitle_text
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub_lbl.clip_text = true
		sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sub_lbl.add_theme_font_size_override("font_size", 14)
		sub_lbl.add_theme_color_override("font_color", Color(0.70, 0.74, 0.80, 0.92))
		text_col.add_child(sub_lbl)

	var hint_text: String = String(rec.get("hint", ""))
	if is_top and not hint_text.is_empty():
		hint_text = "↵ " + hint_text
	if not hint_text.is_empty():
		var hint_lbl := Label.new()
		hint_lbl.name = "Hint"
		hint_lbl.text = hint_text
		hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		hint_lbl.add_theme_font_size_override("font_size", 14)
		hint_lbl.add_theme_color_override("font_color", Color(0.84, 0.88, 0.94, 0.78))
		hbox.add_child(hint_lbl)
	return row


func _section_title_for_group(group: String) -> String:
	match group:
		"apps":
			return "Apps"
		"surfaces":
			return "Superficies"
		"windows":
			return "Ventanas abiertas"
		"files":
			return "Archivos remotos"
		"actions":
			return "Acciones rápidas"
		_:
			return ""


# ---------------------------------------------------------------------------
# Records & normalization
# ---------------------------------------------------------------------------

func _make_record(
	group: String,
	action_kind: String,
	title: String,
	subtitle: String,
	payload: Dictionary,
	keywords: String,
	badge: String,
	hint: String
) -> Dictionary:
	var clean_title: String = title.strip_edges()
	var clean_subtitle: String = subtitle.strip_edges()
	var clean_badge: String = badge.strip_edges()
	if clean_badge.is_empty():
		clean_badge = _default_badge(group)
	var clean_hint: String = hint.strip_edges()
	if clean_hint.is_empty():
		clean_hint = _default_hint_for_group(group)
	var clean_kw: String = keywords.strip_edges()
	var title_f: String = _fold_text(clean_title)
	var subtitle_f: String = _fold_text(clean_subtitle)
	var kw_f: String = _fold_text(clean_kw)
	var badge_f: String = _fold_text(clean_badge)
	return {
		"group": group,
		"action_kind": action_kind,
		"title": clean_title,
		"subtitle": clean_subtitle,
		"badge": clean_badge,
		"hint": clean_hint,
		"payload": payload,
		"keywords": clean_kw,
		"title_folded": title_f,
		"blob_folded": title_f + " " + subtitle_f + " " + kw_f + " " + badge_f,
	}


func _build_default_catalog() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for app_v in AppRegistryScript.APPS:
		var app: Dictionary = app_v as Dictionary
		var kind_val: int = int(app.get("kind", AppRegistryScript.Kind.WINDOW))
		if kind_val == AppRegistryScript.Kind.SPACE_ACTION:
			continue
		var app_id: String = String(app.get("id", ""))
		var title: String = String(app.get("title", app_id))
		var desc: String = String(app.get("description", ""))
		var category: String = String(app.get("category", ""))
		var subtitle: String = desc if not desc.is_empty() else category
		var badge: String = "VOLUMEN" if kind_val == AppRegistryScript.Kind.VOLUME else "APP"
		out.append(_make_record(
			"apps",
			"open_app",
			title,
			subtitle,
			{"id": app_id, "app_id": app_id},
			"%s %s %s app aplicacion" % [category, desc, app_id],
			badge,
			"Abrir"
		))
	for surface_v in DEFAULT_T3_SURFACES:
		var surface: Dictionary = surface_v as Dictionary
		var s_id: String = String(surface.get("id", ""))
		var s_title: String = String(surface.get("title", s_id))
		var s_sub: String = String(surface.get("subtitle", ""))
		out.append(_make_record(
			"surfaces",
			"open_surface",
			s_title,
			s_sub,
			{"id": s_id, "surface_id": s_id, "surface": s_id},
			"%s t3 superficie surface %s" % [String(surface.get("keywords", "")), s_id],
			"SUPERFICIE",
			"Abrir"
		))
	return out


func _normalize_catalog_item(raw: Variant, index: int) -> Dictionary:
	if raw is Dictionary:
		var d: Dictionary = raw as Dictionary
		var raw_id: String = str(d.get(
			"id",
			d.get("app_id", d.get("surface_id", d.get("surface", "")))
		)).strip_edges()
		if raw_id.is_empty():
			raw_id = "item_%d" % index
		var title: String = str(d.get("title", d.get("name", d.get("label", raw_id)))).strip_edges()
		if title.is_empty():
			title = raw_id
		var action_kind: String = str(d.get("action_kind", d.get("action", d.get("action_type", "")))).strip_edges()
		var group_hint: String = str(d.get(
			"group",
			d.get("section", d.get("filter", d.get("item_type", d.get("type", ""))))
		))
		var group: String = _normalize_group_key(group_hint)
		if group.is_empty() or group == "all":
			group = _normalize_group_key(action_kind)
		if group.is_empty() or group == "all":
			# Accept English kind tokens ("surface", "file", ...) but ignore
			# localized AppRegistry labels such as "Ventana"/"Volumen".
			var kind_raw: Variant = d.get("kind", null)
			if kind_raw is String:
				var kind_low: String = String(kind_raw).strip_edges().to_lower()
				if kind_low in ["app", "apps", "surface", "surfaces", "window", "windows", "file", "files", "action", "actions", "quick_action"]:
					group = _normalize_group_key(kind_low)
		if group.is_empty() or group == "all":
			if d.has("surface_id") or d.has("surface"):
				group = "surfaces"
			else:
				group = "apps"
		if action_kind.is_empty():
			action_kind = _action_kind_for_group(group)
		var subtitle: String = str(d.get("subtitle", d.get("description", ""))).strip_edges()
		var badge: String = str(d.get("badge", "")).strip_edges()
		if badge.is_empty():
			badge = _default_badge(group)
		var hint: String = str(d.get("hint", "")).strip_edges()
		if hint.is_empty():
			hint = _default_hint_for_group(group)
		var payload: Dictionary = {}
		var raw_payload: Variant = d.get("payload", null)
		if raw_payload is Dictionary:
			payload = (raw_payload as Dictionary).duplicate(true)
		if not payload.has("id"):
			payload["id"] = raw_id
		if not payload.has("title"):
			payload["title"] = title
		if d.has("node") and not payload.has("node"):
			payload["node"] = d.get("node")
		if d.has("target") and not payload.has("target"):
			payload["target"] = d.get("target")
		match group:
			"apps":
				if not payload.has("app_id"):
					payload["app_id"] = str(d.get("app_id", raw_id))
			"surfaces":
				var sid: String = str(d.get("surface_id", d.get("surface", raw_id)))
				if not payload.has("surface_id"):
					payload["surface_id"] = sid
				if not payload.has("surface"):
					payload["surface"] = sid
			"windows":
				if not payload.has("window_id"):
					payload["window_id"] = raw_id
			"files":
				if not payload.has("path"):
					payload["path"] = str(d.get("path", raw_id))
		var kw: String = _join_keywords(d.get("keywords", null))
		var aliases_kw: String = _join_keywords(d.get("aliases", null))
		if not aliases_kw.is_empty():
			kw = (kw + " " + aliases_kw).strip_edges()
		return _make_record(group, action_kind, title, subtitle, payload, kw, badge, hint)
	if raw is String:
		var s: String = String(raw).strip_edges()
		if s.is_empty():
			return {}
		return _make_record(
			"apps",
			"open_app",
			s,
			"",
			{"id": s, "app_id": s, "title": s},
			s,
			_default_badge("apps"),
			_default_hint_for_group("apps")
		)
	return {}


func _normalize_window_item(raw: Variant, index: int) -> Dictionary:
	if raw is Dictionary:
		var d: Dictionary = raw as Dictionary
		var raw_id: String = str(d.get("id", d.get("window_id", d.get("node_id", "")))).strip_edges()
		if raw_id.is_empty():
			raw_id = "window_%d" % index
		var title: String = str(d.get("title", d.get("name", d.get("label", raw_id)))).strip_edges()
		if title.is_empty():
			title = raw_id
		var subtitle: String = str(d.get("subtitle", d.get("description", d.get("kind", "")))).strip_edges()
		if subtitle.is_empty():
			subtitle = "Ventana abierta"
		var payload: Dictionary = {}
		var raw_payload: Variant = d.get("payload", null)
		if raw_payload is Dictionary:
			payload = (raw_payload as Dictionary).duplicate(true)
		if not payload.has("id"):
			payload["id"] = raw_id
		if not payload.has("window_id"):
			payload["window_id"] = str(d.get("window_id", raw_id))
		if not payload.has("title"):
			payload["title"] = title
		if d.has("node") and not payload.has("node"):
			payload["node"] = d.get("node")
		if d.has("target") and not payload.has("target"):
			payload["target"] = d.get("target")
		var badge: String = str(d.get("badge", "VENTANA")).strip_edges()
		if badge.is_empty():
			badge = "VENTANA"
		var hint: String = str(d.get("hint", "Enfocar")).strip_edges()
		if hint.is_empty():
			hint = "Enfocar"
		var kw: String = (_join_keywords(d.get("keywords", null)) + " ventana window enfocar focus").strip_edges()
		return _make_record("windows", "focus_window", title, subtitle, payload, kw, badge, hint)
	if raw is String:
		var s: String = String(raw).strip_edges()
		if s.is_empty():
			return {}
		return _make_record(
			"windows",
			"focus_window",
			s,
			"Ventana abierta",
			{"id": s, "window_id": s, "title": s},
			s + " ventana window enfocar focus",
			"VENTANA",
			"Enfocar"
		)
	if raw is Node:
		var target := raw as Node
		var node_id: String = String(target.name)
		var node_title: String = node_id
		if target.has_meta("title"):
			node_title = str(target.get_meta("title"))
		return _make_record(
			"windows",
			"focus_window",
			node_title,
			"Ventana abierta",
			{"id": node_id, "window_id": node_id, "title": node_title, "node": target, "target": target},
			node_title + " " + node_id + " ventana window enfocar focus",
			"VENTANA",
			"Enfocar"
		)
	return {}


func _normalize_remote_file(raw: Variant) -> Dictionary:
	var path: String = ""
	var title: String = ""
	var subtitle: String = ""
	var extra_payload: Dictionary = {}
	var extra_kw: String = ""
	if raw is Dictionary:
		var d: Dictionary = raw as Dictionary
		path = str(d.get("path", d.get("file", d.get("id", "")))).strip_edges()
		title = str(d.get("title", d.get("name", ""))).strip_edges()
		subtitle = str(d.get("subtitle", d.get("dir", ""))).strip_edges()
		var raw_payload: Variant = d.get("payload", null)
		if raw_payload is Dictionary:
			extra_payload = (raw_payload as Dictionary).duplicate(true)
		extra_kw = _join_keywords(d.get("keywords", null))
	elif raw is String:
		path = String(raw).strip_edges()
	if path.is_empty() and title.is_empty():
		return {}
	if path.is_empty():
		path = title
	if title.is_empty():
		title = path.get_file()
		if title.is_empty():
			title = path
	if subtitle.is_empty():
		var base_dir: String = path.get_base_dir()
		subtitle = base_dir if not base_dir.is_empty() else "Archivo remoto"
	var payload: Dictionary = extra_payload
	if not payload.has("id"):
		payload["id"] = path
	if not payload.has("path"):
		payload["path"] = path
	if not payload.has("title"):
		payload["title"] = title
	var kw: String = ("archivo file remoto remote %s %s" % [path, extra_kw]).strip_edges()
	return _make_record("files", "open_file", title, subtitle, payload, kw, "ARCHIVO", "Abrir")


func _join_keywords(raw: Variant) -> String:
	if raw == null:
		return ""
	var t: int = typeof(raw)
	if t == TYPE_STRING or t == TYPE_STRING_NAME:
		return String(raw).strip_edges()
	if t == TYPE_ARRAY or t == TYPE_PACKED_STRING_ARRAY:
		var parts: PackedStringArray = PackedStringArray()
		for v in raw:
			var s: String = str(v).strip_edges()
			if not s.is_empty():
				parts.append(s)
		return " ".join(parts)
	return str(raw).strip_edges()


func _normalize_group_key(raw_key: String) -> String:
	match raw_key.strip_edges().to_lower():
		"app", "apps", "aplicacion", "aplicaciones", "open_app":
			return "apps"
		"surface", "surfaces", "superficie", "superficies", "t3", "open_surface":
			return "surfaces"
		"window", "windows", "ventana", "ventanas", "open_window", "focus_window":
			return "windows"
		"file", "files", "archivo", "archivos", "remote_file", "open_file":
			return "files"
		"action", "actions", "accion", "acciones", "quick_action", "quick_actions":
			return "actions"
		"all", "todo", "todos":
			return "all"
	return ""


func _action_kind_for_group(group: String) -> String:
	match group:
		"surfaces":
			return "open_surface"
		"windows":
			return "focus_window"
		"files":
			return "open_file"
		"actions":
			return "quick_action"
		_:
			return "open_app"


func _default_badge(group: String) -> String:
	match group:
		"apps":
			return "APP"
		"surfaces":
			return "SUPERFICIE"
		"windows":
			return "VENTANA"
		"files":
			return "ARCHIVO"
		"actions":
			return "ACCIÓN"
		"url":
			return "WEB"
		"agent":
			return "IA"
		_:
			return "ITEM"


func _default_hint_for_group(group: String) -> String:
	match group:
		"apps", "surfaces", "files":
			return "Abrir"
		"windows":
			return "Enfocar"
		"actions":
			return "Ejecutar"
		"url":
			return "Browser"
		"agent":
			return "OpenCode"
		_:
			return "Enter"


# ---------------------------------------------------------------------------
# Fuzzy matching
# ---------------------------------------------------------------------------

static func _fold_text(text: String) -> String:
	var s: String = text.strip_edges().to_lower()
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s[i]
		match ch:
			"á", "à", "ä", "â", "ã", "å":
				out += "a"
			"é", "è", "ë", "ê":
				out += "e"
			"í", "ì", "ï", "î":
				out += "i"
			"ó", "ò", "ö", "ô", "õ":
				out += "o"
			"ú", "ù", "ü", "û":
				out += "u"
			"ñ":
				out += "n"
			"ç":
				out += "c"
			_:
				out += ch
	return out


static func _is_subsequence(needle: String, haystack: String) -> bool:
	if needle.is_empty():
		return true
	var ni: int = 0
	var n_len: int = needle.length()
	for i in range(haystack.length()):
		if haystack[i] == needle[ni]:
			ni += 1
			if ni >= n_len:
				return true
	return false


static func _has_word_prefix(text: String, token: String) -> bool:
	if token.is_empty():
		return false
	var idx: int = text.find(token)
	while idx >= 0:
		if idx == 0:
			return true
		var prev: String = text.substr(idx - 1, 1)
		if prev == " " or prev == "/" or prev == "-" or prev == "_" or prev == ":" or prev == "." or prev == "(":
			return true
		idx = text.find(token, idx + 1)
	return false


func _score_candidate(rec: Dictionary, folded_query: String, tokens: PackedStringArray) -> float:
	if folded_query.is_empty():
		return 0.0
	var title: String = String(rec.get("title_folded", ""))
	var blob: String = String(rec.get("blob_folded", ""))
	var total: float = 0.0
	for token_v in tokens:
		var token: String = String(token_v)
		if token.is_empty():
			continue
		var matched: bool = false
		if title.contains(token):
			matched = true
			total += 60.0 + 40.0 * (float(token.length()) / maxf(float(title.length()), 1.0))
			if title.begins_with(token) or _has_word_prefix(title, token):
				total += 25.0
		elif blob.contains(token):
			matched = true
			total += 24.0
			if _has_word_prefix(blob, token):
				total += 8.0
		elif token.length() >= 3 and _is_subsequence(token, title):
			# Typo-tolerant subsequence matching stays restricted to the title so
			# long keyword blobs cannot spuriously match arbitrary queries.
			matched = true
			total += 8.0
		if not matched:
			return -1.0
	if title == folded_query:
		total += 1000.0
	elif title.begins_with(folded_query):
		total += 420.0
	elif _has_word_prefix(title, folded_query):
		total += 260.0
	elif title.contains(folded_query):
		total += 180.0
	elif blob.contains(folded_query):
		total += 70.0
	elif folded_query.length() >= 3 and _is_subsequence(folded_query, title):
		total += 30.0
	total -= minf(float(title.length()) * 0.15, 12.0)
	return total


static func _sort_scored(a: Dictionary, b: Dictionary) -> bool:
	var sa: float = float(a.get("score", 0.0))
	var sb: float = float(b.get("score", 0.0))
	if not is_equal_approx(sa, sb):
		return sa > sb
	return int(a.get("_order", 0)) < int(b.get("_order", 0))


static func _looks_like_url(raw_query: String) -> bool:
	var q: String = raw_query.strip_edges().to_lower()
	if q.is_empty():
		return false
	if q.begins_with("http://") or q.begins_with("https://"):
		return true
	if q.contains(" ") or q.contains("\t") or q.contains("\n"):
		return false
	if q.contains(".com") or q.contains(".org") or q.contains(".dev") or q.contains(".io"):
		return true
	return false


static func _normalize_url(raw_query: String) -> String:
	var q: String = raw_query.strip_edges()
	var lower: String = q.to_lower()
	if lower.begins_with("http://") or lower.begins_with("https://"):
		return q
	return "https://" + q


# ---------------------------------------------------------------------------
# GrabBar drag + facing
# ---------------------------------------------------------------------------

func _get_xr_manager() -> Node:
	if _xr_manager != null and is_instance_valid(_xr_manager):
		return _xr_manager
	if not is_inside_tree():
		return null
	_xr_manager = get_tree().get_first_node_in_group("xr_manager")
	return _xr_manager


func _update_idle_facing(delta: float) -> void:
	if not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var to_cam: Vector3 = cam.global_position - global_position
	to_cam.y = 0.0
	if to_cam.length_squared() < 0.0001:
		return
	var target_yaw: float = atan2(to_cam.x, to_cam.z)
	var diff: float = wrapf(target_yaw - rotation.y, -PI, PI)
	if absf(diff) < 0.001:
		return
	rotation.y = wrapf(rotation.y + diff * clampf(1.0 - exp(-6.0 * delta), 0.0, 1.0), -PI, PI)


func _hit_on_grab_bar(xr: Node, hand: int) -> Dictionary:
	var hit: Dictionary = get_surface_chrome().hit_grab_bar(xr, hand, self, false, 0.010, 0.032, 0.046)
	if hit.is_empty():
		return {}
	var is_direct: bool = bool(hit.get("direct", false))
	var hp: Vector3 = hit.get("position", global_position) as Vector3
	var depth: float = 0.0
	if not is_direct and xr.has_method("get_aim_origin"):
		var origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3
		depth = origin.distance_to(hp)
	hit["depth"] = depth
	return hit


func _try_begin_drag(xr: Node) -> void:
	for hand: int in [0, 1]:
		var pinch_ok: bool = xr.has_method("can_claim_pinch_press") and bool(xr.call("can_claim_pinch_press", hand, self))
		var grip_ok: bool = xr.has_method("can_claim_grip_press") and bool(xr.call("can_claim_grip_press", hand, self))
		if not pinch_ok and not grip_ok:
			continue
		var hit: Dictionary = _hit_on_grab_bar(xr, hand)
		if hit.is_empty():
			continue
		if pinch_ok and xr.has_method("claim_pinch") and bool(xr.call("claim_pinch", hand, self)):
			_begin_drag(xr, hand, hit, true)
			return
		if grip_ok and xr.has_method("claim_grip") and bool(xr.call("claim_grip", hand, self)):
			_begin_drag(xr, hand, hit, false)
			return


func _begin_drag(xr: Node, hand: int, hit: Dictionary, via_pinch: bool) -> void:
	_dragging = true
	_drag_hand = hand
	_drag_via_pinch = via_pinch
	_direct_grab = bool(hit.get("direct", false))
	_drag_depth = float(hit.get("depth", 0.0))
	var grab_pos: Vector3 = hit.get("position", global_position) as Vector3
	_drag_offset = global_position - grab_pos
	_single_drag_unlocked = _direct_grab or via_pinch
	_drag_start_point = _current_drag_point(xr, hand)
	if _drag_start_point == Vector3.ZERO:
		_drag_start_point = grab_pos


func _current_drag_point(xr: Node, hand: int) -> Vector3:
	if _direct_grab and xr.has_method("get_hand_grab_point"):
		var grab_info: Dictionary = xr.call("get_hand_grab_point", hand) as Dictionary
		if bool(grab_info.get("active", false)):
			var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
			if gp != Vector3.ZERO:
				return gp
	if not xr.has_method("get_aim_origin") or not xr.has_method("get_aim_direction"):
		return Vector3.ZERO
	var origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3
	var dir: Vector3 = xr.call("get_aim_direction", hand) as Vector3
	if dir.length_squared() > 0.0001:
		return origin + dir.normalized() * _drag_depth
	return origin


func _update_drag(xr: Node, delta: float) -> void:
	var holding: bool = false
	if _drag_via_pinch:
		if xr.has_method("is_trigger_pressed"):
			holding = bool(xr.call("is_trigger_pressed", _drag_hand))
	elif xr.has_method("is_grip_pressed"):
		holding = bool(xr.call("is_grip_pressed", _drag_hand))
	if not holding:
		var release_name: String = "release_pinch" if _drag_via_pinch else "release_grip"
		if xr.has_method(release_name):
			xr.call(release_name, _drag_hand, self)
		_dragging = false
		_drag_hand = -1
		_drag_via_pinch = false
		_direct_grab = false
		_single_drag_unlocked = false
		return
	var point: Vector3 = _current_drag_point(xr, _drag_hand)
	if point == Vector3.ZERO:
		return
	if not _single_drag_unlocked:
		if point.distance_to(_drag_start_point) < DRAG_DEADZONE_M:
			return
		_single_drag_unlocked = true
		_drag_offset = global_position - point
	var target: Vector3 = point + _drag_offset
	global_position = global_position.lerp(target, clampf(1.0 - exp(-18.0 * delta), 0.0, 1.0))


func _cancel_drag() -> void:
	if _dragging and _drag_hand >= 0:
		var xr := _get_xr_manager()
		if xr != null:
			var release_name: String = "release_pinch" if _drag_via_pinch else "release_grip"
			if xr.has_method(release_name):
				xr.call(release_name, _drag_hand, self)
	_dragging = false
	_drag_hand = -1
	_drag_via_pinch = false
	_direct_grab = false
	_single_drag_unlocked = false
