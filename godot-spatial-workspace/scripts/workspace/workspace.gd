extends Node
## Workspace coordinator: owns the spatial panels and the rules that connect
## them (dock / undock, add card, passthrough mode).
##
## The Core never talks to a runtime directly: everything goes through the
## XR manager. This node wires the spatial panels, carousel, orb, idea graph,
## pads and system bars.

signal status_changed(status: String)

const PANEL_SCENE := preload("res://scenes/ui/spatial_panel_3d.tscn")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const SpatialNoteScript := preload("res://scripts/workspace/spatial_notes.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")
const ProviderRevolverScript := preload("res://scripts/ai/provider_revolver.gd")
const AgentOrchestratorBridgeScript := preload("res://scripts/ai/agent_orchestrator_bridge.gd")
const McpSpatialAppsRegistryScript := preload("res://scripts/ai/mcp_spatial_apps_registry.gd")
const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")

const SpatialSceneRegistryScript := preload("res://scripts/workspace/spatial_scene_registry.gd")
const SpatialObjectControllerScript := preload("res://scripts/workspace/spatial_object_controller.gd")
const SpatialVolume3DScript := preload("res://scripts/ui/spatial_volume_3d.gd")
const RuntimeMeshLoaderScript := preload("res://scripts/ui/runtime_mesh_loader.gd")
const SpatialMapDioramaScript := preload("res://scripts/ui/spatial_map_diorama.gd")
const SpatialQuickLookScript := preload("res://scripts/ui/spatial_quick_look.gd")
const SpatialWebPanel3DScript := preload("res://scripts/ui/spatial_web_panel_3d.gd")
const SpatialUiParserScript := preload("res://scripts/ui/spatial_ui_parser.gd")
const SpatialUiRenderer2DScript := preload("res://scripts/ui/spatial_ui_renderer_2d.gd")
const SpatialVolumeRenderer3DScript := preload("res://scripts/ui/spatial_volume_renderer_3d.gd")
const SensorLabPanelScript := preload("res://scripts/ui/sensor_lab_panel_3d.gd")
const AppRegistryScript := preload("res://scripts/workspace/app_registry.gd")
const LauncherVolumeScript := preload("res://scripts/workspace/launcher_volume.gd")
const SpaceControllerScript := preload("res://scripts/workspace/space_controller.gd")

const XR_LAYOUT_SAVE_PATH := "user://workspace_layout_xr.json"

## Seconds between two steps of the full demo showcase.
const DEMO_TOUR_STEP_DELAY := 1.8

## Generative placement ergonomics. The direct/indirect interaction hysteresis
## lives in the 0.50 m – 0.80 m band, so generated content never spawns there:
## normal placement stays at ~1.25 m (>= 0.85 m) and an explicit "near" hint
## keeps the part at direct reach (<= 0.48 m).
const GENERATIVE_PLACE_DEFAULT_M := 1.25
const GENERATIVE_PLACE_MIN_M := 0.85
const GENERATIVE_PLACE_DIRECT_M := 0.48
const GENERATIVE_PLACE_DIRECT_MIN_M := 0.25
const GENERATIVE_PLACE_BAND_MIN_M := 0.50
const GENERATIVE_PLACE_BAND_MAX_M := 0.80

## Anchor record keys: registered objects use their scene-graph id, detached or
## unregistered panels fall back to "panel:<node name>", notes use "note:<name>".
const ANCHOR_PANEL_KEY_PREFIX := "panel:"
const ANCHOR_NOTE_KEY_PREFIX := "note:"

## Texts used by the spatial notes spawned during the demo.
const DEMO_NOTE_TEXTS := [
	"Demo 100% local: mesh + cámara + NPU en el dispositivo",
	"SpatialLM: layout refinado de la habitación",
	"Nota ancla: se queda en el espacio, no en la pantalla",
	"Depth + YOLOv11 corriendo en la NPU Hexagon",
]

@export var studio_panel_path: NodePath
@export var preview_panel_path: NodePath
@export var carousel_path: NodePath
@export var system_bars_path: NodePath
@export var thinking_orb_path: NodePath
@export var idea_graph_path: NodePath
@export var pads_path: NodePath
@export var transcript_panel_path: NodePath
@export var spatial_lab_panel_path: NodePath
@export var orchestrator_hub_path: NodePath
@export var debug_label_path: NodePath = ^"../Overlay/DebugLabel"
@export var allow_bimanual_auto_recenter: bool = false

var _studio: Node3D
var _preview: Node3D
var _carousel: Node3D
var _bars: Node3D
var _orb: Node3D
var _graph: Node3D
var _pads: Node3D
var _transcript: Node3D
var _spatial_lab: Node3D
var _orchestrator_hub: Node3D
var _sensor_lab_panel: Node3D = null
var _debug_label: Label
var _detached: Dictionary = {}
var _initial_transforms: Dictionary = {}
var _xr_manager: XRManagerScript
var _provider_revolver: ProviderRevolverScript = null
var _agent_bridge: AgentOrchestratorBridgeScript = null
var _mcp_registry: McpSpatialAppsRegistryScript = null
var _showcase_timer: Timer = null
var _showcase_running: bool = false
var _showcase_step: int = 0
var _reduced_motion: bool = false
var _spatial_notes: Array[Node3D] = []
var _notes_host: Node3D = null
var _demo_tour_running: bool = false
var _demo_tour_step: int = 0
var _demo_tour_timer: Timer = null
var _note_counter: int = 0
var _hand_hud_timer: float = 0.0
var _fallback_settings_mgr: SpatialSettingsManagerScript = null
var _last_voice_settings_exec: Dictionary = {}
var _last_gauge_sync_ms: int = 0
var _last_microgesture_scroll_ms: int = 0

var _generative_host: Node3D = null
var _scene_registry: SpatialSceneRegistryScript = null
var _object_controller: SpatialObjectControllerScript = null
var _quick_look: SpatialQuickLookScript = null
var _generative_parts: Dictionary = {}
var _generative_order: Array[String] = []
var _generative_counter: int = 0
var _spatial_engines_initialized: bool = false
var _last_synced_hover_id: String = ""
var _spatial_env: Node3D = null
var _pending_surface_anchors: Dictionary = {}
var _launcher: Node3D = null
var _space: SpatialSpaceController = null
var _help_window: Node3D = null
var _launcher_signature: String = ""
var _clean_startup_done: bool = false

enum DeviceProfile {
	MR_XR_VR = 0,
	DESKTOP = 1,
	TABLET = 2,
	MOBILE = 3,
	TV = 4,
}

var current_profile: int = -1


func _ready() -> void:
	_studio = get_node_or_null(studio_panel_path) as Node3D
	_preview = get_node_or_null(preview_panel_path) as Node3D
	_carousel = get_node_or_null(carousel_path) as Node3D
	_bars = get_node_or_null(system_bars_path) as Node3D
	_orb = get_node_or_null(thinking_orb_path) as Node3D
	_graph = get_node_or_null(idea_graph_path) as Node3D
	_pads = get_node_or_null(pads_path) as Node3D
	_transcript = get_node_or_null(transcript_panel_path) as Node3D
	_spatial_lab = get_node_or_null(spatial_lab_panel_path) as Node3D
	_orchestrator_hub = get_node_or_null(orchestrator_hub_path) as Node3D
	_debug_label = get_node_or_null(debug_label_path) as Label

	for node in [_studio, _preview, _carousel, _orb, _graph, _pads, _transcript, _spatial_lab, _orchestrator_hub, _bars]:
		if node != null:
			_initial_transforms[node] = node.transform

	if _graph != null:
		_graph.visible = false
	if _pads != null:
		_pads.visible = false

	get_viewport().size_changed.connect(_on_viewport_size_changed)
	call_deferred("_initialize_responsive_layout")

	if _studio != null and _studio.has_signal("close_requested"):
		_studio.close_requested.connect(_on_studio_closed)
	if _preview != null and _preview.has_signal("close_requested"):
		_preview.close_requested.connect(_on_preview_closed)
	if _transcript != null and _transcript.has_signal("close_requested"):
		_transcript.close_requested.connect(func() -> void: _transcript.visible = false)
	if _spatial_lab != null and _spatial_lab.has_signal("close_requested"):
		_spatial_lab.close_requested.connect(func() -> void: _spatial_lab.visible = false)
	if _orchestrator_hub != null and _orchestrator_hub.has_signal("close_requested"):
		_orchestrator_hub.close_requested.connect(func() -> void: _orchestrator_hub.visible = false)

	for panel_node in _xr_layout_panels().values():
		var p3d := panel_node as Node3D
		if p3d != null:
			if p3d.has_signal("drag_ended"):
				p3d.connect("drag_ended", _on_panel_drag_ended)
			if p3d.has_signal("panel_focused"):
				p3d.connect("panel_focused", _on_panel_focused)
			if p3d.has_signal("placement_state_changed") and not p3d.is_connected("placement_state_changed", _on_panel_placement_state_changed):
				p3d.connect("placement_state_changed", _on_panel_placement_state_changed)

	if _carousel != null:
		if _carousel.has_signal("add_card_requested"):
			_carousel.add_card_requested.connect(_on_add_card_requested)
		if _carousel.has_signal("card_selected"):
			_carousel.card_selected.connect(_on_card_selected)
		if _pads != null:
			_carousel.set("pads_path", _carousel.get_path_to(_pads))

	if _graph != null and _graph.has_signal("source_selected"):
		_graph.connect("source_selected", _on_graph_source_selected)

	if _pads != null:
		if _pads.has_signal("card_archived"):
			_pads.connect("card_archived", _on_card_archived)
		if _pads.has_signal("card_discarded"):
			_pads.connect("card_discarded", _on_card_discarded)
		if _graph != null:
			_pads.set("idea_graph_path", _pads.get_path_to(_graph))

	if _bars != null:
		if _bars.has_signal("dock_item_pressed"):
			_bars.dock_item_pressed.connect(_on_dock_item_pressed)
		if _bars.has_signal("passthrough_mode_changed"):
			_bars.passthrough_mode_changed.connect(_on_passthrough_changed)
		if _bars.has_signal("settings_pressed"):
			_bars.settings_pressed.connect(_on_settings_pressed)

	var xr_mgr := get_tree().get_first_node_in_group("xr_manager")
	_xr_manager = xr_mgr as XRManagerScript
	if xr_mgr != null:
		if xr_mgr.has_signal("voice_trigger_pressed"):
			xr_mgr.connect("voice_trigger_pressed", _on_controller_voice_pressed)
		if xr_mgr.has_signal("controller_menu_toggled"):
			xr_mgr.connect("controller_menu_toggled", func(hand_idx: int) -> void:
				if hand_idx == 0:
					_toggle_palm_menu_hotkey()
				else:
					_toggle_right_gauge_menu_hotkey()
			)
		if xr_mgr.has_signal("controller_recenter_requested"):
			xr_mgr.connect("controller_recenter_requested", recenter)
		if xr_mgr.has_signal("passthrough_changed"):
			xr_mgr.connect("passthrough_changed", _on_xr_passthrough_signal)
		if xr_mgr.has_signal("passthrough_backend_changed"):
			xr_mgr.connect("passthrough_backend_changed", _on_xr_backend_changed)
		if xr_mgr.has_signal("bimanual_gesture_triggered"):
			xr_mgr.connect("bimanual_gesture_triggered", _on_bimanual_gesture)
		if xr_mgr.has_signal("spatial_settings_changed"):
			xr_mgr.connect("spatial_settings_changed", _on_xr_spatial_settings_changed)
		if xr_mgr.has_signal("live_json_reloaded"):
			xr_mgr.connect("live_json_reloaded", _on_live_json_updated)
		if xr_mgr.has_signal("interaction_mode_changed") and not xr_mgr.is_connected("interaction_mode_changed", _on_xr_interaction_mode_changed):
			xr_mgr.connect("interaction_mode_changed", _on_xr_interaction_mode_changed)
		if xr_mgr.has_signal("microgesture_triggered") and not xr_mgr.is_connected("microgesture_triggered", _on_xr_microgesture_triggered):
			xr_mgr.connect("microgesture_triggered", _on_xr_microgesture_triggered)
		if xr_mgr.has_signal("microgesture_scroll") and not xr_mgr.is_connected("microgesture_scroll", _on_xr_microgesture_scroll):
			xr_mgr.connect("microgesture_scroll", _on_xr_microgesture_scroll)

	call_deferred("_apply_persisted_spatial_settings_startup")
	call_deferred("_restore_surface_anchors_startup")

	if _orb != null and _orb.has_signal("voice_trigger_requested"):
		_orb.voice_trigger_requested.connect(_on_controller_voice_pressed)

	_connect_studio_content.call_deferred()
	_connect_transcript_content.call_deferred()
	_connect_orchestrator_hub_content.call_deferred()
	_connect_palm_menu.call_deferred()
	_connect_right_hand_gauge_menu.call_deferred()

	_setup_orchestrator_services()
	_init_spatial_ai_engines()
	_setup_desktop_shell()

	_demo_tour_timer = Timer.new()
	_demo_tour_timer.name = "DemoTourTimer"
	_demo_tour_timer.wait_time = DEMO_TOUR_STEP_DELAY
	_demo_tour_timer.one_shot = false
	_demo_tour_timer.autostart = false
	_demo_tour_timer.timeout.connect(_on_demo_tour_tick)
	add_child(_demo_tour_timer)

	_showcase_timer = Timer.new()
	_showcase_timer.name = "OrchestratorShowcaseTimer"
	_showcase_timer.wait_time = 1.5
	_showcase_timer.one_shot = false
	_showcase_timer.autostart = false
	_showcase_timer.timeout.connect(_on_orchestrator_showcase_tick)
	add_child(_showcase_timer)


# --- Desktop shell (visionOS model: Windows / Volumes / Spaces) ------------

func _setup_desktop_shell() -> void:
	if _space == null:
		_space = SpaceControllerScript.new()
		_space.name = "SpaceController"
		add_child(_space)
		_space.setup(self, _xr_manager)
	if _launcher == null:
		_launcher = LauncherVolumeScript.new()
		_launcher.name = "LauncherVolume"
		add_child(_launcher)
		if _launcher.has_signal("entry_activated"):
			_launcher.connect("entry_activated", _on_launcher_entry_activated)
		if _launcher.has_signal("close_requested"):
			_launcher.connect("close_requested", _on_launcher_close_requested)
		var cam: Camera3D = _active_spatial_camera()
		var origin := Vector3(0.0, 1.55, 0.0)
		var fwd := Vector3(0.0, 0.0, -1.0)
		if cam != null:
			origin = cam.global_position
			fwd = -cam.global_basis.z
			fwd.y = 0.0
			if fwd.length_squared() > 0.0001:
				fwd = fwd.normalized()
		var pos: Vector3 = origin + fwd * 1.15
		pos.y = origin.y - 0.22
		_launcher.global_position = pos
	if _help_window == null:
		_build_help_window()
	call_deferred("_apply_clean_desktop_state")


func _build_help_window() -> void:
	_help_window = PANEL_SCENE.instantiate() as Node3D
	if _help_window == null:
		return
	_help_window.name = "HelpWindow"
	_help_window.visible = false
	if _help_window.get("panel_size") != null:
		_help_window.set("panel_size", Vector2(0.78, 0.5))
	add_child(_help_window)
	if _help_window.has_signal("close_requested"):
		_help_window.connect("close_requested", func() -> void: _help_window.visible = false)
	var content: Control = _ensure_panel_content_root(_help_window)
	if content == null:
		return
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 26)
	content.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)
	var title := Label.new()
	title.text = "Cómo usar"
	title.add_theme_font_size_override("font_size", 26)
	col.add_child(title)
	var body := Label.new()
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 15)
	body.text = "Manos\n• Señalá con el índice (resto cerrado) para activar el puntero.\n• Pinchá pulgar-índice para hacer click.\n• Agarrá una ventana desde su barra inferior para moverla.\n• Dos manos: escalá y rotá.\n\nControles PICO\n• Trigger: click · Grip: mover · A / X: voz\n\nMenú\n• Abrí apps, enfocá ventanas abiertas o volvé a Mostrar escritorio."
	col.add_child(body)


func _apply_clean_desktop_state() -> void:
	_clean_startup_done = true
	for node in [_studio, _preview, _carousel, _graph, _pads, _transcript, _spatial_lab, _orchestrator_hub, _bars]:
		if node != null and node is Node3D:
			(node as Node3D).visible = false
	if _sensor_lab_panel != null and is_instance_valid(_sensor_lab_panel):
		_sensor_lab_panel.visible = false
	if _help_window != null and is_instance_valid(_help_window):
		_help_window.visible = false
	if _orb != null:
		_orb.visible = true
		_orb.position = Vector3(0.0, 1.56, -0.96)
		_orb.rotation = Vector3.ZERO
		_orb.scale = Vector3.ONE
	if _launcher != null:
		_launcher.visible = true
	_launcher_signature = ""
	_refresh_launcher_entries()


func show_desktop() -> void:
	for node in [_studio, _preview, _carousel, _graph, _pads, _transcript, _spatial_lab, _orchestrator_hub, _help_window]:
		if node != null and node is Node3D:
			(node as Node3D).visible = false
	if _sensor_lab_panel != null and is_instance_valid(_sensor_lab_panel):
		_sensor_lab_panel.visible = false
	for note in _spatial_notes:
		if note != null and is_instance_valid(note) and note is Node3D:
			(note as Node3D).visible = false
	if _launcher != null:
		_launcher.visible = true
	_launcher_signature = ""
	_refresh_launcher_entries()
	_status("Escritorio limpio")


func toggle_launcher() -> void:
	if _launcher == null:
		return
	_launcher.visible = not _launcher.visible
	_status("Menú %s" % ("abierto" if _launcher.visible else "cerrado"))


func _on_launcher_close_requested() -> void:
	if _launcher != null:
		_launcher.visible = false
	_status("Menú cerrado (decí “menú” o “escritorio” para reabrirlo)")


func _on_launcher_entry_activated(entry_id: String) -> void:
	var id: String = entry_id.strip_edges()
	match id:
		"desktop":
			show_desktop()
		"space_mode":
			if _space != null:
				_space.toggle_mode()
				_status("Espacio: %s" % ("compartido" if _space.is_shared_space() else "completo"))
		"scan":
			if _spatial_lab != null:
				_spatial_lab.visible = true
			start_quick_room_scan()
		_:
			open_app(id)
	_launcher_signature = ""
	_refresh_launcher_entries()


func _app_node(app_id: String) -> Node3D:
	match app_id:
		"web":
			return _preview
		"articles":
			return _carousel
		"ideas":
			return _graph
		"settings", "voice":
			return _transcript
		"help":
			return _help_window
		"sensors":
			if _sensor_lab_panel == null or not is_instance_valid(_sensor_lab_panel):
				_ensure_sensor_lab_panel()
			return _sensor_lab_panel
		"agents":
			return _orchestrator_hub
		"diagnostics":
			return _spatial_lab
		"code":
			return _studio
	return null


func _is_app_open(app_id: String) -> bool:
	match app_id:
		"notes":
			for note in _spatial_notes:
				if note != null and is_instance_valid(note) and note is Node3D and (note as Node3D).visible:
					return true
			return false
		"map":
			for rec_v in _generative_parts.values():
				if rec_v is Dictionary and String((rec_v as Dictionary).get("kind", "")) == "volume":
					var n_v: Variant = (rec_v as Dictionary).get("node", null)
					if n_v is Node3D and is_instance_valid(n_v as Node3D) and (n_v as Node3D).visible:
						return true
			return false
		"generate":
			for rec_v in _generative_parts.values():
				if rec_v is Dictionary:
					var n_v2: Variant = (rec_v as Dictionary).get("node", null)
					if n_v2 is Node3D and is_instance_valid(n_v2 as Node3D) and (n_v2 as Node3D).visible:
						return true
			return false
		"scan":
			return _space != null and _space.get_scan_state() != "idle" and _space.get_scan_state() != "unavailable"
	var node: Node3D = _app_node(app_id)
	return node != null and is_instance_valid(node) and node.visible


func _refresh_launcher_entries() -> void:
	if _launcher == null or not is_instance_valid(_launcher) or not _launcher.has_method("set_entries"):
		return
	var entries: Array = AppRegistryScript.get_launcher_entries(false)
	var sig_parts: Array[String] = []
	for entry_v in entries:
		var entry: Dictionary = entry_v as Dictionary
		var app_id: String = String(entry.get("id", ""))
		var is_open: bool = _is_app_open(app_id)
		entry["open"] = is_open
		if is_open:
			sig_parts.append(app_id)
	var sig: String = "v2:%d:%s" % [entries.size(), ",".join(sig_parts)]
	if sig == _launcher_signature:
		return
	_launcher_signature = sig
	_launcher.call("set_entries", entries)


func _update_launcher_if_needed() -> void:
	var parts: Array[String] = []
	var apps: Array = AppRegistryScript.get_launcher_entries(false)
	for app_v in apps:
		var app_id: String = String((app_v as Dictionary).get("id", ""))
		if _is_app_open(app_id):
			parts.append(app_id)
	var sig: String = "v2:%d:%s" % [apps.size(), ",".join(parts)]
	if sig != _launcher_signature:
		_refresh_launcher_entries()


func _place_node_in_front(node: Node3D, is_volume: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	var cam: Camera3D = _active_spatial_camera()
	var origin := Vector3(0.0, 1.55, 0.0)
	var fwd := Vector3(0.0, 0.0, -1.0)
	if cam != null:
		origin = cam.global_position
		fwd = -cam.global_basis.z
		fwd.y = 0.0
		if fwd.length_squared() > 0.0001:
			fwd = fwd.normalized()
	var dist: float = 1.05 if is_volume else 1.25
	var target: Vector3 = origin + fwd * dist
	target.y = origin.y - (0.10 if is_volume else 0.05)
	node.global_position = target
	var to_user: Vector3 = origin - target
	to_user.y = 0.0
	if to_user.length_squared() > 0.0001:
		node.rotation.y = atan2(to_user.x, to_user.z)


func open_app(app_id: String) -> void:
	match app_id:
		"notes":
			spawn_spatial_note()
		"settings":
			if _transcript != null:
				_transcript.visible = true
			_open_transcript_settings("xr")
		"voice":
			if _transcript != null:
				_transcript.visible = true
		"scan":
			if _spatial_lab != null:
				_spatial_lab.visible = true
			start_quick_room_scan()
		"map":
			var has_map := false
			for rec_v in _generative_parts.values():
				if rec_v is Dictionary and String((rec_v as Dictionary).get("kind", "")) == "volume":
					has_map = true
					break
			if not has_map:
				show_spatial_map("", {"title": "Mapa 3D"})
		"generate":
			var has_gen := false
			for rec_v in _generative_parts.values():
				if rec_v is Dictionary:
					has_gen = true
					break
			if not has_gen:
				var demo_spec := {
					"schema_version": 1,
					"part_id": "demo_ui",
					"title": "Panel generado",
					"container": "window",
					"root": {"type": "stack", "children": [
						{"type": "heading", "text": "Sistema listo"},
						{"type": "text", "text": "Interfaz generada en tiempo real."},
					]},
				}
				render_spatial_part(demo_spec, {"title": "Panel generado"})
			else:
				for rec_v in _generative_parts.values():
					if rec_v is Dictionary:
						var gn_v: Variant = (rec_v as Dictionary).get("node", null)
						if gn_v is Node3D and is_instance_valid(gn_v as Node3D):
							(gn_v as Node3D).visible = true
							_place_node_in_front(gn_v as Node3D, String((rec_v as Dictionary).get("kind", "")) == "volume")
		_:
			var node: Node3D = _app_node(app_id)
			if node == null or not is_instance_valid(node):
				return
			if not node.visible:
				node.visible = true
				var is_vol: bool = app_id == "articles" or app_id == "ideas"
				_place_node_in_front(node, is_vol)
			elif app_id in ["web", "articles", "ideas", "help"]:
				# Already open: bring it back in front as the focused window/volume.
				_place_node_in_front(node, app_id == "articles" or app_id == "ideas")
			SpatialAudioScript.play_click(get_tree(), node.global_position if node.is_inside_tree() else Vector3.ZERO)
	_status("App: %s" % app_id)
	_launcher_signature = ""
	_refresh_launcher_entries()


## Wires CodeStudio 2D signals (detach views, run code).
func _connect_studio_content() -> void:
	if _studio == null:
		return
	var viewport := _studio.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return
	for child in host.get_children():
		if child.has_signal("detach_view_requested"):
			child.detach_view_requested.connect(detach_view)
		if child.has_signal("run_requested"):
			child.run_requested.connect(_on_run_requested)
		if child.has_signal("remote_file_requested"):
			child.remote_file_requested.connect(_on_remote_file_requested)


## Wires TranscriptPanel quick delegation buttons.
func _connect_transcript_content() -> void:
	if _transcript == null:
		return
	var viewport := _transcript.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return
	for child in host.get_children():
		if child.has_method("get_orchestrator"):
			var orch = child.get_orchestrator()
			if orch != null:
				if orch.has_method("set_coordinator"):
					orch.set_coordinator(self)
				if orch.has_method("attach_runtime_services"):
					orch.call("attach_runtime_services", _agent_bridge, _mcp_registry, _provider_revolver)
				if orch.has_signal("workspace_action_requested") and not orch.workspace_action_requested.is_connected(_on_workspace_action_requested):
					orch.workspace_action_requested.connect(_on_workspace_action_requested)
		if child.has_signal("run_wzed_requested"):
			child.connect("run_wzed_requested", func() -> void: _on_run_requested("index.js"))
		if child.has_signal("create_module_requested"):
			child.connect("create_module_requested", func() -> void: add_reference_card("Nuevo Módulo 3D", "SPATIAL", "Generado por voz."))
		if child.has_signal("list_vfs_requested"):
			child.connect("list_vfs_requested", func() -> void: open_provider_file_viewer("auto"))
		if child.has_signal("voice_command_submitted"):
			child.connect("voice_command_submitted", _on_voice_command_submitted)
		if child.has_signal("model_configured"):
			child.connect("model_configured", _on_model_configured)
		if child.has_signal("open_browser_requested"):
			child.connect("open_browser_requested", _on_open_browser_requested)
		if child.has_signal("recenter_requested"):
			child.connect("recenter_requested", recenter)
		if child.has_signal("orb_state_changed"):
			child.connect("orb_state_changed", func(st: int) -> void:
				if _orb != null and _orb.has_method("set_state"):
					_orb.set_state(st)
			)
		if child.has_signal("mic_volume_meter_updated"):
			child.connect("mic_volume_meter_updated", func(vol: float) -> void:
				if _orb != null and _orb.has_method("set_voice_level"):
					_orb.set_voice_level(vol)
			)
		if child.has_signal("live_audio_delta_received"):
			child.connect("live_audio_delta_received", func(pcm: PackedByteArray) -> void:
				if _orb != null and _orb.has_method("push_pcm16_audio"):
					_orb.call("push_pcm16_audio", pcm)
			)
		if child.has_signal("live_barge_in_requested"):
			child.connect("live_barge_in_requested", func() -> void:
				if _orb != null and _orb.has_method("stop_voice_playback"):
					_orb.call("stop_voice_playback")
			)
		if child.has_signal("live_tool_call_requested"):
			child.connect("live_tool_call_requested", _on_gpt_live_tool_call.bind(child))
		if child.has_signal("live_user_transcript_received"):
			child.connect("live_user_transcript_received", _on_gpt_live_user_transcript.bind(child))
		if child.has_signal("live_connection_changed"):
			child.connect("live_connection_changed", _on_live_connection_state_changed.bind(child))
		if child.has_method("bind_settings_manager"):
			child.call("bind_settings_manager", get_settings_manager())
		if child.has_method("get_audio_capture"):
			var ac: Variant = child.call("get_audio_capture")
			if ac != null and ac.has_method("apply_settings"):
				var smgr: SpatialSettingsManagerScript = get_settings_manager()
				if smgr != null:
					ac.call("apply_settings", smgr.get_all_settings())


func _on_voice_command_submitted(utterance: String) -> void:
	_status("Voz: %s" % utterance)
	var low := utterance.strip_edges().to_lower()
	if low.contains("escaneo"):
		start_quick_room_scan()
	elif low.contains("sensores"):
		toggle_sensor_lab()
	elif low.contains("galería") or low.contains("galeria"):
		if _carousel != null and is_instance_valid(_carousel):
			_carousel.visible = true
			_status("Galería abierta")
	elif low.contains("ordenar arco"):
		arrange_spatial_workspace("arc")
	elif low.contains("menú") or low.contains("menu") or low.contains("inicio"):
		toggle_launcher()
	elif low.contains("mostrar escritorio") or low.contains("escritorio"):
		show_desktop()
	elif low.contains("espacio completo") or low.contains("shared space"):
		if _space != null:
			_space.toggle_mode()
	if _orb != null and _orb.has_method("set_state"):
		_orb.set_state(_orb.State.LISTENING)
		SpatialAudioScript.play_listening_start(get_tree(), _orb.global_position)
		get_tree().create_timer(1.2).timeout.connect(func() -> void:
			if _orb != null:
				_orb.set_state(_orb.State.WORKING)
				SpatialAudioScript.play_voice_response(get_tree(), _orb.global_position)
			get_tree().create_timer(2.0).timeout.connect(func() -> void:
				if _orb != null and _orb.state == _orb.State.WORKING:
					_orb.set_state(_orb.State.BREATHING)
			)
		)


func _on_model_configured(provider_name: String, model_name: String, voice_id: String) -> void:
	_status("Live: %s/%s · voz %s" % [provider_name, model_name, voice_id])
	if _orb != null:
		SpatialAudioScript.play_chime(get_tree(), _orb.global_position)


func _on_open_browser_requested(url: String) -> void:
	if _preview != null:
		_preview.visible = true
		var preview_viewport := _preview.get_node_or_null("PanelViewport") as SubViewport
		if preview_viewport != null:
			var host := preview_viewport.get_node_or_null("Content")
			if host != null:
				for child in host.get_children():
					if child.has_method("_navigate_to"):
						child._navigate_to(url)


## Handles web search queries dispatched by Needle / GPT Live.
func _on_search_web_requested(query: String) -> void:
	_status("Búsqueda web: %s" % query)
	if _preview != null:
		_preview.visible = true
		var preview_viewport := _preview.get_node_or_null("PanelViewport") as SubViewport
		if preview_viewport != null:
			var host := preview_viewport.get_node_or_null("Content")
			if host != null:
				for child in host.get_children():
					if child.has_method("display_search_results"):
						child.display_search_results(query)


## Central dispatcher for high-level agent workspace actions from RealtimeAgentOrchestrator.
func _on_workspace_action_requested(action_name: String, params: Dictionary) -> void:
	match action_name:
		"run_wzed":
			var file_name: String = params.get("file", "index.js")
			_on_run_requested(file_name)
		"open_browser":
			var url: String = params.get("url", "http://localhost:5173/preview")
			_on_open_browser_requested(url)
		"search_web":
			var query: String = params.get("query", "")
			_on_search_web_requested(query)
		"recenter":
			recenter()
		"reset_layout":
			reset_layout()
		"set_layout_profile":
			var profile_id: int = params.get("profile", 1)
			var animated: bool = params.get("animated", false)
			apply_device_profile(profile_id, animated)
		"add_card":
			var title: String = params.get("title", "Nueva Fuente")
			var badge: String = params.get("badge", "VOZ")
			var summary: String = params.get("summary", "Generada por HeyBuddy")
			add_reference_card(title, badge, summary)
		"toggle_panel":
			var p_id: String = params.get("panel_id", "")
			var vis: bool = params.get("visible", true)
			var mapped_name := p_id
			if p_id == "code":
				mapped_name = "studio"
			elif p_id == "escaneo":
				mapped_name = "spatial_lab"
			var node_target = get("_%s" % mapped_name)
			if node_target != null:
				node_target.visible = vis
				_status("Panel %s %s" % [p_id, "visible" if vis else "oculto"])


func _on_controller_voice_pressed() -> void:
	if _transcript != null:
		_transcript.visible = true
		var viewport := _transcript.get_node_or_null("PanelViewport") as SubViewport
		if viewport != null:
			var host := viewport.get_node_or_null("Content")
			if host != null:
				for child in host.get_children():
					if child.has_method("trigger_voice_session"):
						child.call("trigger_voice_session")
						_status("Voz: GPT Live activado")
						return
					if child.has_method("get_orchestrator"):
						var orch: Object = child.get_orchestrator()
						if orch != null:
							orch.trigger_start_button()
							_status("Voz: activada")


func _on_studio_closed() -> void:
	if _studio != null:
		_studio.visible = false
	_status("Estudio cerrado")


func _on_preview_closed() -> void:
	if _preview != null:
		_preview.visible = false
	_status("Vista previa cerrada")


## Detaches a view of the studio into its own floating spatial panel.
func detach_view(view_id: String) -> void:
	if _detached.has(view_id):
		return
	var panel := PANEL_SCENE.instantiate() as Node3D
	panel.name = "Detached_%s" % view_id
	panel.content_scene = _studio.content_scene
	panel.content_solo_view = view_id
	panel.panel_size = Vector2(0.7, 0.44)
	panel.position = _studio.position + Vector3(0.95, 0.05, 0.35)
	add_child(panel)
	var smgr: SpatialSettingsManagerScript = get_settings_manager()
	if smgr != null and panel.has_method("apply_spatial_settings"):
		panel.call("apply_spatial_settings", smgr.get_all_settings())
	_detached[view_id] = panel
	if _studio.has_method("set_view_docked"):
		_studio.set_view_docked(view_id, false)
	_status("Vista %s desacoplada" % view_id)


## Brings a detached view back into the studio panel.
func dock_view(view_id: String) -> void:
	if not _detached.has(view_id):
		return
	var panel: Node = _detached[view_id]
	_detached.erase(view_id)
	if is_instance_valid(panel):
		panel.queue_free()
	if _studio != null and _studio.has_method("set_view_docked"):
		_studio.set_view_docked(view_id, true)
	_status("Vista %s acoplada" % view_id)


## Adds a reference card to the carousel.
func add_reference_card(title: String, badge: String, summary: String) -> void:
	if _carousel == null or not _carousel.has_method("add_card"):
		return
	var card_id: String = _carousel.add_card(title, badge, summary)
	_status("Tarjeta: %s" % title)


func _on_add_card_requested() -> void:
	add_reference_card("Nueva Fuente", "NUEVO", "Anclada desde el boton + del carrusel.")


## Handles code execution triggered from wZed CodeStudio.
func _on_run_requested(file_name: String) -> void:
	_status("Ejecutando %s…" % file_name)
	SpatialAudioScript.play_chime(get_tree(), _studio.global_position if _studio else Vector3.ZERO)

	if _orb != null and _orb.has_method("set_state"):
		_orb.set_state(_orb.State.SOLVING)
		get_tree().create_timer(3.0).timeout.connect(func() -> void:
			if _orb != null and _orb.state == _orb.State.SOLVING:
				_orb.set_state(_orb.State.BREATHING)
		)

	if _preview != null:
		_preview.visible = true
		var preview_viewport := _preview.get_node_or_null("PanelViewport") as SubViewport
		if preview_viewport != null:
			var host := preview_viewport.get_node_or_null("Content")
			if host != null:
				for child in host.get_children():
					if child.has_method("display_runner_output"):
						var summary := "Compilado wZed exitosamente para %s con nodos 3D activos." % file_name
						child.display_runner_output(file_name, summary)


## Handles card selection from DocumentCarousel: routes data to WebPreview.
func _on_card_selected(id: String, title: String, _badge: String, summary: String) -> void:
	_status("Tarjeta: %s" % title)
	if _orb != null and _orb.has_method("set_state"):
		_orb.set_state(_orb.State.WORKING)
		get_tree().create_timer(2.0).timeout.connect(func() -> void:
			if _orb != null and _orb.state == _orb.State.WORKING:
				_orb.set_state(_orb.State.BREATHING)
		)

	if _preview != null:
		_preview.visible = true
		var preview_viewport := _preview.get_node_or_null("PanelViewport") as SubViewport
		if preview_viewport != null:
			var host := preview_viewport.get_node_or_null("Content")
			if host != null:
				for child in host.get_children():
					if child.has_method("display_document"):
						child.display_document(title, summary, "doc://carousel/%s" % id)


func _on_graph_source_selected(_id: String, title: String, url: String) -> void:
	_status("Fuente: %s" % title)
	if _preview != null:
		_preview.visible = true
		var preview_viewport := _preview.get_node_or_null("PanelViewport") as SubViewport
		if preview_viewport != null:
			var host := preview_viewport.get_node_or_null("Content")
			if host != null:
				for child in host.get_children():
					if child.has_method("display_document"):
						child.display_document(title, "Fuente conectada en el Mapa de Ideas.", url)


func _on_card_archived(card_data: Dictionary) -> void:
	_status("Archivado: %s" % card_data.get("title", ""))


func _on_card_discarded(card_data: Dictionary) -> void:
	_status("Descartado: %s" % card_data.get("title", ""))


## Handles bottom dock buttons.
func _on_dock_item_pressed(id: String) -> void:
	SpatialAudioScript.play_click(get_tree())
	match id:
		"all":
			reset_layout()
			_status("Espacio restablecido")
		"code":
			if _studio != null:
				_studio.visible = not _studio.visible
				_status("wZed %s" % ("abierto" if _studio.visible else "cerrado"))
		"preview":
			if _preview != null:
				_preview.visible = not _preview.visible
				_status("Preview %s" % ("abierto" if _preview.visible else "cerrado"))
		"carousel":
			if _carousel != null:
				_carousel.visible = not _carousel.visible
				_status("Fuentes %s" % ("abiertas" if _carousel.visible else "cerradas"))
		"graph":
			if _graph != null:
				_graph.visible = not _graph.visible
				_status("Mapa de ideas %s" % ("abierto" if _graph.visible else "cerrado"))
		"pads":
			if _pads != null:
				_pads.visible = not _pads.visible
				_status("Bandejas %s" % ("abiertas" if _pads.visible else "cerradas"))
		"orchestrator":
			if _orchestrator_hub != null:
				_orchestrator_hub.visible = not _orchestrator_hub.visible
				_status("Orquestador %s" % ("abierto" if _orchestrator_hub.visible else "cerrado"))
		"orchestrator_demo":
			run_orchestrator_full_demo()
		"spatial_lab":
			if _spatial_lab != null:
				_spatial_lab.visible = not _spatial_lab.visible
				_status("Spatial Lab %s" % ("abierto" if _spatial_lab.visible else "cerrado"))
		"demo_tour":
			run_full_demo_showcase()
		"note":
			spawn_spatial_note()
		"voice":
			_on_controller_voice_pressed()
		"recenter":
			recenter()


func _on_xr_passthrough_signal(enabled: bool) -> void:
	_on_passthrough_changed(0 if enabled else 1)


func _on_xr_backend_changed(_backend: String, _chroma_hex: String) -> void:
	if _xr_manager != null:
		_on_passthrough_changed(0 if _xr_manager.is_passthrough_enabled() else 1)


## Hand interaction mode changed between direct touch ("direct") and ray-based
## ("indirect") targeting. Silent so lowering hands near panels never bloops.
func _on_xr_interaction_mode_changed(_hand: int, _mode: String) -> void:
	pass


## Best known world position of a hand, for spatialized feedback.
func _hand_reference_position(hand: int) -> Vector3:
	var xr_mgr: XRManagerScript = _get_xr_manager()
	if xr_mgr != null and xr_mgr.has_method("get_hand_grab_point"):
		var grab_var: Variant = xr_mgr.call("get_hand_grab_point", hand)
		if grab_var is Dictionary:
			var grab: Dictionary = grab_var
			if bool(grab.get("active", false)):
				var pos_var: Variant = grab.get("position", null)
				if pos_var is Vector3 and (pos_var as Vector3) != Vector3.ZERO:
					return pos_var as Vector3
	var cam: Camera3D = _active_spatial_camera()
	if cam != null and is_instance_valid(cam):
		return cam.global_position
	return Vector3.ZERO


# --- Thumb-index microgestures (tap, double tap, swipe, scroll) -------------

func _on_xr_microgesture_triggered(hand: int, event_name: String, world_pos: Vector3) -> void:
	var tree: SceneTree = get_tree()
	var acted: bool = false
	var is_swipe: bool = event_name.begins_with("thumb_swipe")
	match event_name:
		"thumb_tap":
			acted = _handle_microgesture_tap(hand, world_pos)
		"thumb_double_tap":
			acted = _handle_microgesture_double_tap(hand)
		"thumb_swipe_left":
			acted = _step_carousel_card(-1)
		"thumb_swipe_right":
			acted = _step_carousel_card(1)
		_:
			acted = false
	if acted:
		if is_swipe:
			SpatialAudioScript.play_microgesture_swipe(tree, world_pos)
		else:
			SpatialAudioScript.play_microgesture_tap(tree, world_pos)


func _handle_microgesture_tap(hand: int, _world_pos: Vector3) -> bool:
	var xr_mgr: XRManagerScript = _get_xr_manager()
	var hovered_obj: Object = null
	if xr_mgr != null and xr_mgr.has_method("get_hovered_collider_node"):
		var col_var: Variant = xr_mgr.call("get_hovered_collider_node", hand)
		if col_var is Object and is_instance_valid(col_var as Object):
			hovered_obj = col_var as Object
	var hovered_node: Node = hovered_obj as Node
	var volume: Node3D = _find_ancestor_spatial_volume(hovered_node)
	if volume != null:
		if volume.has_signal("volume_focused"):
			volume.emit_signal("volume_focused", volume)
		_status("Volumen: %s" % String(volume.name))
		return true
	var panel: Node3D = _find_ancestor_spatial_panel(hovered_node)
	if panel != null:
		if panel.has_signal("panel_focused"):
			panel.emit_signal("panel_focused", panel)
		_on_panel_focused(panel)
		_status("Panel: %s" % String(panel.name))
		return true
	return false


func _handle_microgesture_double_tap(_hand: int) -> bool:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	if _object_controller != null and _object_controller.get_undo_depth() > 0:
		var res: Dictionary = _object_controller.undo()
		var summary: String = str(res.get("summary", "Acción deshecha"))
		_show_settings_toast("Deshecho: " + summary)
		return true
	return false


func _step_carousel_card(offset_delta: int) -> bool:
	if _carousel == null or not is_instance_valid(_carousel) or not _carousel.visible:
		return false
	if _carousel.has_method("step_card"):
		_carousel.call("step_card", offset_delta)
		_status("Carrusel: %s" % ("anterior" if offset_delta > 0 else "siguiente"))
		return true
	var card_count: int = 0
	if _carousel.has_method("get_card_count"):
		var count_var: Variant = _carousel.call("get_card_count")
		if count_var is float or count_var is int:
			card_count = int(count_var)
	var target_var: Variant = _carousel.get("_target_offset")
	if not (target_var is float or target_var is int):
		return false
	var target: float = float(target_var)
	var max_offset: float = float(maxi(card_count - 1, 0)) if card_count > 0 else 8.0
	target = clampf(target + float(offset_delta), -max_offset, max_offset)
	_carousel.set("_target_offset", target)
	_status("Carrusel: %s" % ("anterior" if offset_delta > 0 else "siguiente"))
	return true


func _on_xr_microgesture_scroll(hand: int, scroll_rate: Vector2) -> void:
	if absf(scroll_rate.y) < 0.02:
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_microgesture_scroll_ms < 55:
		return
	var xr_mgr: XRManagerScript = _get_xr_manager()
	if xr_mgr == null:
		return
	var hovered_obj: Object = null
	if xr_mgr.has_method("get_hovered_collider_node"):
		var col_var: Variant = xr_mgr.call("get_hovered_collider_node", hand)
		if col_var is Object and is_instance_valid(col_var as Object):
			hovered_obj = col_var as Object
	if hovered_obj == null:
		var primary_hit: Dictionary = _primary_hovered_hit(xr_mgr)
		var hit_col_var: Variant = primary_hit.get("collider", null)
		if hit_col_var is Object and is_instance_valid(hit_col_var as Object):
			hovered_obj = hit_col_var as Object
	var hovered_node: Node = hovered_obj as Node
	if hovered_node == null:
		return
	var delta_px: float = scroll_rate.y * 140.0
	var steps: int = clampi(int(round(absf(scroll_rate.y) * 2.0)), 1, 3)
	if _dispatch_vertical_scroll(hovered_node, scroll_rate.y, delta_px, steps):
		_last_microgesture_scroll_ms = now_ms


func _dispatch_vertical_scroll(node: Node, rate_y: float, delta_px: float, steps: int) -> bool:
	var curr: Node = node
	var depth: int = 0
	while curr != null and depth < 16:
		if curr.has_method("scroll_vertical"):
			curr.call("scroll_vertical", delta_px)
			return true
		if curr.has_method("apply_scroll_delta"):
			curr.call("apply_scroll_delta", rate_y)
			return true
		if curr.has_method("scroll_web_up") and curr.has_method("scroll_web_down"):
			var scroll_down: bool = rate_y > 0.0
			for _i in range(steps):
				if scroll_down:
					curr.call("scroll_web_down")
				else:
					curr.call("scroll_web_up")
			return true
		if curr is ScrollContainer:
			var sc: ScrollContainer = curr as ScrollContainer
			var max_scroll: int = maxi(0, int(round(sc.get_v_scroll_bar().max_value - sc.get_v_scroll_bar().page)))
			sc.scroll_vertical = clampi(sc.scroll_vertical + int(round(delta_px)), 0, max_scroll)
			return true
		if curr is Node3D:
			var viewport: SubViewport = curr.get_node_or_null("PanelViewport") as SubViewport
			if viewport != null:
				var content: Node = viewport.get_node_or_null("Content")
				if content != null:
					var scroll_box: ScrollContainer = _find_scroll_container_descendant(content, 0)
					if scroll_box != null:
						var vbar: VScrollBar = scroll_box.get_v_scroll_bar()
						var max_v: int = maxi(0, int(round(vbar.max_value - vbar.page)))
						var next_scroll: int = clampi(scroll_box.scroll_vertical + int(round(delta_px)), 0, max_v)
						scroll_box.scroll_vertical = next_scroll
						return true
		curr = curr.get_parent()
		depth += 1
	return false


func _find_scroll_container_descendant(root_node: Node, depth: int) -> ScrollContainer:
	if root_node == null or depth > 8:
		return null
	if root_node is ScrollContainer:
		return root_node as ScrollContainer
	for child in root_node.get_children():
		var found: ScrollContainer = _find_scroll_container_descendant(child, depth + 1)
		if found != null:
			return found
	return null


func _find_ancestor_spatial_volume(node: Node) -> Node3D:
	var curr: Node = node
	var depth: int = 0
	while curr != null and depth < 16:
		if curr.has_method("force_pull_to_hand") and curr is Node3D:
			return curr as Node3D
		curr = curr.get_parent()
		depth += 1
	return null


func _find_ancestor_spatial_panel(node: Node) -> Node3D:
	var curr: Node = node
	var depth: int = 0
	while curr != null and depth < 16:
		if curr is Node3D and curr.has_signal("panel_focused"):
			return curr as Node3D
		curr = curr.get_parent()
		depth += 1
	return null


func _on_passthrough_changed(mode: int) -> void:
	if mode != 0:
		_status("XR: VR")
		return
	var backend := ""
	var chroma_hex := ""
	if _xr_manager != null:
		if _xr_manager.has_method("get_passthrough_backend"):
			backend = String(_xr_manager.call("get_passthrough_backend"))
		if _xr_manager.has_method("get_pcvr_chroma_hex"):
			chroma_hex = String(_xr_manager.call("get_pcvr_chroma_hex"))
	if backend == "pcvr_chroma":
		_status("XR: passthrough PCVR (%s)" % chroma_hex)
	elif not backend.is_empty() and backend != "off":
		_status("XR: passthrough MR (%s)" % backend)
	else:
		_status("XR: passthrough MR")


func _on_settings_pressed() -> void:
	SpatialAudioScript.play_click(get_tree())
	_status("Ajustes abiertos")
	_open_transcript_settings("xr")


func _open_transcript_settings(mode_or_tab: String = "xr") -> void:
	if _transcript != null and mode_or_tab != "close":
		_transcript.visible = true
	var child := _find_transcript_2d()
	if child == null or not child.has_method("show_settings"):
		return
	if mode_or_tab == "close":
		child.show_settings(false)
	else:
		child.show_settings(true, mode_or_tab)


## Recenters workspace directly in front of active viewpoint.
func recenter() -> void:
	if XRServer.primary_interface != null:
		XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
	SpatialAudioScript.play_chime(get_tree())
	_status("Espacio recentrado")


## Resets all panels and entities back to their initial ergonomic positions.
func reset_layout() -> void:
	if current_profile == DeviceProfile.MR_XR_VR:
		reset_xr_layout()
		return
	for node in [_studio, _preview, _carousel, _orb, _graph, _pads, _transcript, _spatial_lab, _orchestrator_hub]:
		if node != null and _initial_transforms.has(node):
			node.transform = _initial_transforms[node]
			node.visible = true
	SpatialAudioScript.play_chime(get_tree())


func _xr_layout_panels() -> Dictionary:
	return {
		"studio": _studio,
		"preview": _preview,
		"transcript": _transcript,
		"spatial_lab": _spatial_lab,
		"orchestrator_hub": _orchestrator_hub,
	}


func _on_panel_drag_ended() -> void:
	if current_profile == DeviceProfile.MR_XR_VR:
		save_xr_layout()
	save_locked_surface_anchors()


## Auto-saves the surface anchor as soon as a panel welds itself to a wall or
## table, so a restart can restore the same placement.
func _on_panel_placement_state_changed(state: String, _surface_meta: Dictionary) -> void:
	if state == "surface_locked":
		save_locked_surface_anchors()


func save_xr_layout() -> bool:
	var data := {}
	var panels := _xr_layout_panels()
	for key: String in panels.keys():
		var panel := panels[key] as Node3D
		if panel == null:
			continue
		data[key] = {
			"pos": [panel.position.x, panel.position.y, panel.position.z],
			"rot": [panel.rotation.x, panel.rotation.y, panel.rotation.z],
			"scale": [panel.scale.x, panel.scale.y, panel.scale.z],
			"visible": panel.visible,
		}
	var f := FileAccess.open(XR_LAYOUT_SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(data, "\t"))
	f.flush()
	return true


func load_xr_layout() -> bool:
	if not FileAccess.file_exists(XR_LAYOUT_SAVE_PATH):
		return false
	var raw_txt := FileAccess.get_file_as_string(XR_LAYOUT_SAVE_PATH)
	if raw_txt.is_empty():
		return false
	var parsed: Variant = JSON.parse_string(raw_txt)
	if not (parsed is Dictionary):
		return false
	var data: Dictionary = parsed
	var panels := _xr_layout_panels()
	for key: String in panels.keys():
		var panel := panels[key] as Node3D
		if panel == null or not data.has(key):
			continue
		var entry_var: Variant = data[key]
		if not (entry_var is Dictionary):
			continue
		var entry: Dictionary = entry_var
		var pos_arr: Variant = entry.get("pos", null)
		var rot_arr: Variant = entry.get("rot", null)
		var scl_arr: Variant = entry.get("scale", null)
		if pos_arr is Array and (pos_arr as Array).size() == 3:
			var p: Array = pos_arr
			panel.position = Vector3(float(p[0]), float(p[1]), float(p[2]))
		if rot_arr is Array and (rot_arr as Array).size() == 3:
			var r: Array = rot_arr
			panel.rotation = Vector3(float(r[0]), float(r[1]), float(r[2]))
		if scl_arr is Array and (scl_arr as Array).size() == 3:
			var s: Array = scl_arr
			panel.scale = Vector3(float(s[0]), float(s[1]), float(s[2]))
		if entry.has("visible"):
			panel.visible = bool(entry["visible"])
	return true


func reset_xr_layout() -> void:
	if FileAccess.file_exists(XR_LAYOUT_SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(XR_LAYOUT_SAVE_PATH))
	for node in [_studio, _preview, _carousel, _orb, _graph, _pads, _transcript, _spatial_lab, _orchestrator_hub, _bars]:
		if node != null and _initial_transforms.has(node):
			node.transform = _initial_transforms[node]
	if _studio != null:
		_studio.visible = false
	if _preview != null:
		_preview.visible = false
	if _transcript != null:
		_transcript.visible = true
	if _orchestrator_hub != null:
		_orchestrator_hub.visible = true
	if _help_window != null and is_instance_valid(_help_window):
		_help_window.visible = false
	if _launcher != null:
		_launcher.visible = true
	if _orb != null:
		_orb.position = Vector3(0.0, 1.56, -0.96)
		_orb.rotation = Vector3.ZERO
		_orb.scale = Vector3.ONE
		_orb.visible = true
	_launcher_signature = ""
	_refresh_launcher_entries()
	SpatialAudioScript.play_chime(get_tree())


func _process(delta: float) -> void:
	_update_launcher_if_needed()
	_sync_pointer_hover_samples()
	if _object_controller != null and _object_controller.get_deferred_count() > 0:
		var applied_deferred: Array[Dictionary] = _object_controller.process_deferred_queue(_active_spatial_camera())
		if not applied_deferred.is_empty():
			_status("Acciones diferidas: %d" % applied_deferred.size())
	if _xr_manager == null or _debug_label == null:
		return
	if not _xr_manager.is_session_active():
		return
	_hand_hud_timer += delta
	if _hand_hud_timer < 0.35:
		return
	_hand_hud_timer = 0.0
	if _xr_manager.has_method("get_hand_debug_summary"):
		_debug_label.text = String(_xr_manager.call("get_hand_debug_summary"))


## Feeds the temporal pointer buffer with the dominant hovered hit and keeps the
## scene-graph hover id in sync, so deixis ("esto", "esa pared") can resolve both
## spatial objects and room surfaces.
func _sync_pointer_hover_samples() -> void:
	if _scene_registry == null:
		return
	var xr_mgr: XRManagerScript = _get_xr_manager()
	if xr_mgr == null or not xr_mgr.has_method("get_hovered_hit"):
		return
	var hit: Dictionary = _primary_hovered_hit(xr_mgr)
	if hit.is_empty():
		if not _last_synced_hover_id.is_empty():
			_last_synced_hover_id = ""
			_scene_registry.set_hovered("")
		return
	var collider_var: Variant = hit.get("collider", null)
	if not (collider_var is Object) or not is_instance_valid(collider_var as Object):
		if not _last_synced_hover_id.is_empty():
			_last_synced_hover_id = ""
			_scene_registry.set_hovered("")
		return
	var collider_obj: Object = collider_var as Object
	var collider_node: Node = collider_obj as Node
	var hover_id: String = ""
	var surface_kind: String = ""
	if collider_node != null:
		hover_id = _scene_registry.get_node_id(collider_node)
		if hover_id.is_empty():
			surface_kind = _resolve_pointer_surface_kind(collider_node)
	var hand_id: int = 1
	var hand_raw: Variant = hit.get("hand", 1)
	if hand_raw is float or hand_raw is int:
		hand_id = int(hand_raw)
	var hit_pos: Vector3 = Vector3.ZERO
	var pos_raw: Variant = hit.get("position", Vector3.ZERO)
	if pos_raw is Vector3:
		hit_pos = pos_raw as Vector3
	var hit_normal: Vector3 = Vector3.UP
	var normal_raw: Variant = hit.get("normal", Vector3.UP)
	if normal_raw is Vector3:
		hit_normal = normal_raw as Vector3
	_scene_registry.record_pointer_sample(hand_id, collider_obj, hit_pos, hit_normal, -1, surface_kind)
	if hover_id != _last_synced_hover_id:
		_last_synced_hover_id = hover_id
	_scene_registry.set_hovered(hover_id)


## Primary hovered hit across both hands, dominant hand first. Polls the
## per-hand structured hits (`get_hovered_hit`) so the workspace stays robust
## even when the aggregated helper is unavailable in a given build.
func _primary_hovered_hit(xr_mgr: XRManagerScript) -> Dictionary:
	if xr_mgr == null or not xr_mgr.has_method("get_hovered_hit"):
		return {}
	var dominant_first: bool = str(xr_mgr.get_dominant_hand()) != "left"
	var first_hand: int = 1 if dominant_first else 0
	var second_hand: int = 0 if dominant_first else 1
	var hit: Dictionary = xr_mgr.get_hovered_hit(first_hand)
	if not hit.is_empty():
		return hit
	return xr_mgr.get_hovered_hit(second_hand)


## Semantic kind of a pointer target: explicit metadata first, then the semantic
## room surface / physical room mesh groups registered by the spatial runtime.
func _resolve_pointer_surface_kind(node: Node) -> String:
	var curr: Node = node
	var depth: int = 0
	while curr != null and depth < 12:
		var meta_kind: String = ""
		if curr.has_meta("surface_kind"):
			meta_kind = str(curr.get_meta("surface_kind", "")).strip_edges().to_lower()
		var meta_label: String = ""
		if curr.has_meta("semantic_label"):
			meta_label = str(curr.get_meta("semantic_label", "")).strip_edges().to_lower()
		if meta_label.is_empty() and curr.has_meta("semantic_name"):
			meta_label = str(curr.get_meta("semantic_name", "")).strip_edges().to_lower()
		if not meta_label.is_empty() and (meta_kind.is_empty() or meta_kind == "scene" or meta_kind == "unknown" or meta_kind == "keep_out"):
			return meta_label
		if not meta_kind.is_empty():
			return meta_kind
		if curr.is_in_group("semantic_room_surface"):
			return "semantic_room_surface"
		if curr.is_in_group("physical_room_mesh"):
			return "physical_room_mesh"
		curr = curr.get_parent()
		depth += 1
	return ""


func _status(text: String) -> void:
	if _debug_label != null:
		_debug_label.text = text
	status_changed.emit(text)


# --- Responsive Layout System (Mobile, Tablet, Desktop, TV, XR) ------------

func _initialize_responsive_layout() -> void:
	var profile := detect_device_profile()
	apply_device_profile(profile, false)


func detect_device_profile() -> int:
	var xr_mgr := get_tree().get_first_node_in_group("xr_manager")
	if xr_mgr != null and xr_mgr.has_method("is_session_active") and xr_mgr.is_session_active():
		return DeviceProfile.MR_XR_VR
	
	var vp := get_viewport()
	if vp == null:
		return DeviceProfile.DESKTOP
	var vp_size := vp.get_visible_rect().size
	if vp_size.x >= 2560 and vp_size.y >= 1440:
		return DeviceProfile.TV
	elif vp_size.y > vp_size.x * 1.05 or vp_size.x < 720:
		return DeviceProfile.MOBILE
	elif vp_size.x < 1150:
		return DeviceProfile.TABLET
	else:
		return DeviceProfile.DESKTOP


func _on_viewport_size_changed() -> void:
	var new_profile := detect_device_profile()
	if new_profile != current_profile:
		apply_device_profile(new_profile, true)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1:
				apply_device_profile(DeviceProfile.DESKTOP, true)
			KEY_2:
				apply_device_profile(DeviceProfile.TABLET, true)
			KEY_3:
				apply_device_profile(DeviceProfile.MOBILE, true)
			KEY_4:
				apply_device_profile(DeviceProfile.TV, true)
			KEY_5:
				apply_device_profile(DeviceProfile.MR_XR_VR, true)
			KEY_F7:
				_toggle_mr_passthrough_hotkey()
			KEY_F8:
				_cycle_pcvr_chroma_hotkey()
			KEY_F9:
				run_full_demo_showcase()
			KEY_F10:
				run_orchestrator_full_demo()
			KEY_N:
				spawn_spatial_note()
			KEY_M:
				_toggle_palm_menu_hotkey()
			KEY_J:
				_toggle_right_gauge_menu_hotkey()
			KEY_F6:
				toggle_sensor_lab()


func _connect_palm_menu() -> void:
	var origin := _find_xr_origin()
	if origin == null:
		return
	var menu := origin.get_node_or_null("HandPalmMenu3D")
	if menu != null and menu.has_signal("action_selected") and not menu.is_connected("action_selected", _on_palm_menu_action):
		menu.connect("action_selected", _on_palm_menu_action)


func _connect_right_hand_gauge_menu() -> void:
	var gmenu: Node3D = _get_right_gauge_menu()
	if gmenu == null:
		return
	if gmenu.has_method("bind_settings_manager"):
		gmenu.call("bind_settings_manager", get_settings_manager())
	if gmenu.has_signal("pin_toggled") and not gmenu.is_connected("pin_toggled", _on_right_gauge_pinned_changed):
		gmenu.connect("pin_toggled", _on_right_gauge_pinned_changed)
	if gmenu.has_signal("preset_cycled") and not gmenu.is_connected("preset_cycled", _on_right_gauge_preset_cycled):
		gmenu.connect("preset_cycled", _on_right_gauge_preset_cycled)
	if gmenu.has_signal("sensor_lab_requested") and not gmenu.is_connected("sensor_lab_requested", _on_sensor_lab_requested):
		gmenu.connect("sensor_lab_requested", _on_sensor_lab_requested)


func _on_sensor_lab_requested() -> void:
	toggle_sensor_lab()


## Creates the Sensor Lab panel on first use and keeps it under the XR origin
## so it travels with the play space like the other hand panels.
func _ensure_sensor_lab_panel() -> Node3D:
	if _sensor_lab_panel != null and is_instance_valid(_sensor_lab_panel):
		return _sensor_lab_panel
	var panel := SensorLabPanelScript.new() as Node3D
	if panel == null:
		return null
	panel.name = "SensorLabPanel3D"
	var origin := _find_xr_origin()
	if origin != null:
		origin.add_child(panel)
	else:
		add_child(panel)
	if panel.has_signal("closed") and not panel.is_connected("closed", _on_sensor_lab_closed):
		panel.connect("closed", _on_sensor_lab_closed)
	if panel.has_signal("panel_focused") and not panel.is_connected("panel_focused", _on_panel_focused):
		panel.connect("panel_focused", _on_panel_focused)
	var smgr: SpatialSettingsManagerScript = get_settings_manager()
	if smgr != null:
		if panel.has_method("apply_spatial_settings"):
			panel.call("apply_spatial_settings", smgr.get_all_settings())
		if panel.has_method("apply_interaction_rules"):
			panel.call("apply_interaction_rules", smgr.get_all_rules())
	_sensor_lab_panel = panel
	return panel


func get_sensor_lab_panel() -> Node3D:
	return _ensure_sensor_lab_panel()


func _on_sensor_lab_closed() -> void:
	_status("Sensor Lab cerrado")


## Opens or closes the Sensor Lab in front of the user (right-hand menu button
## or F6 on desktop).
func toggle_sensor_lab() -> void:
	var panel := _ensure_sensor_lab_panel()
	if panel == null:
		return
	if panel.has_method("is_panel_open") and bool(panel.call("is_panel_open")):
		panel.call("set_open", false)
		return
	var cam := _find_xr_camera()
	var xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.35, -0.9))
	if cam != null:
		xf.origin = cam.global_position - cam.global_basis.z * 0.82 - cam.global_basis.y * 0.02
	if panel.has_method("set_open"):
		panel.call("set_open", true, xf)
		SpatialAudioScript.play_chime(get_tree(), xf.origin)
		_status("Sensor Lab abierto")


func _get_right_gauge_menu() -> Node3D:
	var xr_mgr := _get_xr_manager()
	if xr_mgr != null and xr_mgr.has_method("get_right_hand_gauge_menu"):
		var g_var: Variant = xr_mgr.call("get_right_hand_gauge_menu")
		if g_var is Node3D:
			return g_var as Node3D
	var origin := _find_xr_origin()
	if origin != null:
		return origin.get_node_or_null("HandGaugeMenu3D") as Node3D
	return null


func _on_right_gauge_pinned_changed(pinned: bool) -> void:
	_show_settings_toast("Gauges fijados" if pinned else "Gauges en la palma")


func _on_right_gauge_preset_cycled(preset_name: String) -> void:
	_show_settings_toast("Preset: %s" % preset_name.capitalize())


func _toggle_right_gauge_menu_hotkey() -> void:
	var gmenu: Node3D = _get_right_gauge_menu()
	if gmenu == null or not gmenu.has_method("set_menu_open"):
		return
	var is_open := bool(gmenu.call("is_menu_open"))
	var cam := _find_xr_camera()
	var xf := Transform3D.IDENTITY
	if cam != null:
		xf.origin = cam.global_position + cam.global_basis.x * 0.24 - cam.global_basis.z * 0.48 - cam.global_basis.y * 0.08
	if is_open and gmenu.has_method("is_pinned") and bool(gmenu.call("is_pinned")):
		gmenu.call("set_pinned", false)
	if is_open:
		gmenu.call("set_menu_open", false, Transform3D.IDENTITY, true)
	else:
		gmenu.call("set_menu_open", true, xf)


func _on_palm_menu_action(action_id: String) -> void:
	match action_id:
		"voice":
			_on_controller_voice_pressed()
		"settings":
			_on_settings_pressed()
		"recenter":
			recenter()
		"toggle_mr":
			_toggle_mr_passthrough_hotkey()
		"spawn_note":
			spawn_spatial_note()
		"reset_layout":
			reset_layout()


func _on_bimanual_gesture(gesture_name: String) -> void:
	if gesture_name == "bimanual_recenter" and allow_bimanual_auto_recenter:
		recenter()
		_status("Espacio recentrado")


func _on_panel_focused(active_panel: Node3D) -> void:
	var focus_panels: Array = _xr_layout_panels().values()
	if _sensor_lab_panel != null and is_instance_valid(_sensor_lab_panel):
		focus_panels.append(_sensor_lab_panel)
	for panel_node in focus_panels:
		var p3d := panel_node as Node3D
		if p3d != null and p3d.visible and p3d.has_method("set_focus_dim"):
			p3d.call("set_focus_dim", p3d != active_panel)
	for rec_v in _generative_parts.values():
		if rec_v is Dictionary:
			var gn_var: Variant = (rec_v as Dictionary).get("node", null)
			if gn_var is Node3D and is_instance_valid(gn_var as Node3D):
				var gn: Node3D = gn_var as Node3D
				if gn.visible and gn.has_method("set_focus_dim"):
					gn.call("set_focus_dim", gn != active_panel)
	if _scene_registry != null and active_panel != null and is_instance_valid(active_panel):
		var fid: String = _scene_registry.get_node_id(active_panel)
		if not fid.is_empty():
			_scene_registry.set_focused(fid)


func _toggle_palm_menu_hotkey() -> void:
	var origin := _find_xr_origin()
	if origin == null:
		return
	var menu := origin.get_node_or_null("HandPalmMenu3D")
	if menu == null or not menu.has_method("set_menu_open"):
		return
	var is_open := bool(menu.call("is_menu_open"))
	var cam := _find_xr_camera()
	var xf := Transform3D.IDENTITY
	if cam != null:
		xf.origin = cam.global_position - cam.global_basis.z * 0.52 - cam.global_basis.y * 0.10
	menu.call("set_menu_open", not is_open, xf)


func _toggle_mr_passthrough_hotkey() -> void:
	if _xr_manager == null:
		return
	var next_enabled := not _xr_manager.is_passthrough_enabled()
	if _xr_manager.is_session_active():
		_xr_manager.set_passthrough(next_enabled)
	else:
		_xr_manager.apply_pcvr_chroma_passthrough(next_enabled)


func _cycle_pcvr_chroma_hotkey() -> void:
	if _xr_manager == null:
		return
	var preset: String = _xr_manager.cycle_pcvr_chroma_preset()
	if _xr_manager.get_passthrough_backend() != "pcvr_chroma":
		_xr_manager.apply_pcvr_chroma_passthrough(true)
	_status("Chroma PCVR: %s (%s)" % [preset, _xr_manager.get_pcvr_chroma_hex()])


# --- Spatial Notes and Demo Showcase --------------------------------------

## Spawns an anchored spatial note in front of the user and keeps track of it.
## Empty text picks one of the demo texts; the color tints the card.
func spawn_spatial_note(text: String = "", color: Color = Color("#fef3c7")) -> Node3D:
	if not is_inside_tree():
		return null
	var note: SpatialNoteScript = SpatialNoteScript.new()
	_note_counter += 1
	note.name = "SpatialNote%d" % _note_counter
	if text.is_empty():
		text = DEMO_NOTE_TEXTS[_note_counter % DEMO_NOTE_TEXTS.size()]
	note.note_text = text
	note.set_color(color)
	_get_notes_host().add_child(note)
	note.global_position = _note_spawn_position()
	note.global_rotation = _note_spawn_rotation()
	_spatial_notes.append(note)
	if _scene_registry != null:
		_scene_registry.register_object(note.name, note, "note", "Nota: %s" % text.substr(0, 28), ["nota", "note", "postit"])
	SpatialAudioScript.play_chime(get_tree(), note.global_position)
	return note


## Removes every spatial note spawned by the workspace.
func clear_spatial_notes() -> void:
	for note in _spatial_notes:
		if is_instance_valid(note):
			if _scene_registry != null:
				_scene_registry.unregister_object(note.name)
			note.queue_free()
	_spatial_notes.clear()


## Runs the full demo showcase: demo mode, room refinement, the three layout
## visual modes, NIM analysis, PLY export, a spatial note and back to normal.
func run_full_demo_showcase() -> void:
	if _demo_tour_running:
		_status("Demo Tour en curso")
		return
	if not is_inside_tree() or _demo_tour_timer == null:
		return
	if _spatial_lab != null and is_instance_valid(_spatial_lab):
		_spatial_lab.visible = true
	_demo_tour_running = true
	_demo_tour_step = 0
	_demo_tour_timer.start()
	_status("Demo Tour iniciado (F9)")


## One step of the demo showcase, driven by the tour timer.
func _on_demo_tour_tick() -> void:
	match _demo_tour_step:
		0:
			_tour_step_demo_mode()
		1:
			_tour_step_refinement()
		2:
			_tour_step_layout_mode(1)
		3:
			_tour_step_layout_mode(2)
		4:
			_tour_step_nim()
		5:
			_tour_step_ply()
		6:
			_tour_step_note()
		7:
			_tour_step_layout_mode(0)
			_tour_finish()
			return
		_:
			_tour_finish()
			return
	_demo_tour_step += 1


## Ends the demo showcase and leaves the workspace in occlusion mode.
func _tour_finish() -> void:
	_demo_tour_running = false
	if _demo_tour_timer != null:
		_demo_tour_timer.stop()
	var counts := Vector2i.ZERO
	var panel := _find_spatial_lab_panel()
	if panel != null and panel.has_method("capability_count"):
		var raw = panel.call("capability_count")
		if raw is Vector2i:
			counts = raw
	if counts.y > 0:
		_status("Demo completado: %d/%d" % [counts.x, counts.y])
	else:
		_status("Demo completado")


# --- Spatial Orchestrator Services (Revolver + Agent Bridge + MCP 3D) ------

func _setup_orchestrator_services() -> void:
	if _provider_revolver == null:
		_provider_revolver = ProviderRevolverScript.new()

	if _agent_bridge == null or not is_instance_valid(_agent_bridge):
		_agent_bridge = AgentOrchestratorBridgeScript.new()
		_agent_bridge.name = "AgentOrchestratorBridge"
		add_child(_agent_bridge)
		_agent_bridge.set_revolver(_provider_revolver)
		if _agent_bridge.has_signal("provider_files_received"):
			_agent_bridge.connect("provider_files_received", _on_provider_files_received)
		if _agent_bridge.has_signal("provider_file_content_received"):
			_agent_bridge.connect("provider_file_content_received", _on_provider_file_content_received)
		if _agent_bridge.has_signal("provider_preview_received"):
			_agent_bridge.connect("provider_preview_received", _on_provider_preview_received)
		if _agent_bridge.has_signal("task_completed"):
			_agent_bridge.connect("task_completed", _on_bridge_task_completed_for_viewers)

	if _mcp_registry == null or not is_instance_valid(_mcp_registry):
		_mcp_registry = McpSpatialAppsRegistryScript.new()
		_mcp_registry.name = "McpSpatialAppsRegistry"
		_mcp_registry.set_coordinator(self)
		var host := _orchestrator_hub.get_parent() if _orchestrator_hub != null else _find_xr_origin()
		if host != null:
			host.add_child(_mcp_registry)
		else:
			add_child(_mcp_registry)


func _get_generative_host() -> Node3D:
	if _generative_host != null and is_instance_valid(_generative_host):
		return _generative_host
	_generative_host = Node3D.new()
	_generative_host.name = "GenerativeSpatialParts"
	var host_parent: Node = null
	if _orchestrator_hub != null and is_instance_valid(_orchestrator_hub):
		host_parent = _orchestrator_hub.get_parent()
	if host_parent == null:
		host_parent = _find_xr_origin()
	if host_parent == null and get_parent() is Node3D:
		host_parent = get_parent()
	if host_parent != null and is_instance_valid(host_parent):
		host_parent.add_child(_generative_host)
	else:
		add_child(_generative_host)
	return _generative_host


func _active_spatial_camera() -> Camera3D:
	var xr_mgr := _get_xr_manager()
	if xr_mgr != null and xr_mgr.is_session_active():
		var xr_cam: XRCamera3D = _find_xr_camera()
		if xr_cam != null and is_instance_valid(xr_cam):
			return xr_cam
	var vp: Viewport = get_viewport()
	if vp != null:
		var cam3d: Camera3D = vp.get_camera_3d()
		if cam3d != null and is_instance_valid(cam3d):
			return cam3d
	return _find_xr_camera()


func _init_spatial_ai_engines() -> void:
	if _spatial_engines_initialized:
		return
	var host_3d: Node3D = _get_generative_host()

	_scene_registry = SpatialSceneRegistryScript.new()
	_object_controller = SpatialObjectControllerScript.new()
	_object_controller.configure(_scene_registry, host_3d, _get_xr_manager())

	var smgr: SpatialSettingsManagerScript = get_settings_manager()
	var sidecar_url: String = "http://127.0.0.1:4120"
	if smgr != null:
		var cfg_url: String = smgr.get_string("openscad_sidecar_url").strip_edges()
		if not cfg_url.is_empty():
			sidecar_url = cfg_url

	_quick_look = SpatialQuickLookScript.new()
	_quick_look.configure(host_3d, _mcp_registry, sidecar_url)
	if not _quick_look.preview_spawned.is_connected(_on_quick_look_spawned):
		_quick_look.preview_spawned.connect(_on_quick_look_spawned)
	if not _quick_look.preview_closed.is_connected(_on_quick_look_closed):
		_quick_look.preview_closed.connect(_on_quick_look_closed)
	if not _quick_look.pop_out_requested.is_connected(_on_quick_look_pop_out):
		_quick_look.pop_out_requested.connect(_on_quick_look_pop_out)

	_spatial_engines_initialized = true
	_register_builtin_objects()


func _register_builtin_objects() -> void:
	if _scene_registry == null:
		return
	if _studio != null and is_instance_valid(_studio):
		_scene_registry.register_object("studio", _studio, "window", "CodeStudio", ["codigo", "código", "editor", "wzed", "ide"], {"builtin": true})
	if _preview != null and is_instance_valid(_preview):
		_scene_registry.register_object("preview", _preview, "web", "Web Preview", ["navegador", "browser", "vista previa", "web"], {"builtin": true})
	if _transcript != null and is_instance_valid(_transcript):
		_scene_registry.register_object("transcript", _transcript, "window", "Transcripción", ["transcripcion", "voz", "chat", "gpt live"], {"builtin": true})
	if _spatial_lab != null and is_instance_valid(_spatial_lab):
		_scene_registry.register_object("spatial_lab", _spatial_lab, "window", "Spatial Lab", ["escaneo", "habitacion", "habitación", "lab"], {"builtin": true})
	if _orchestrator_hub != null and is_instance_valid(_orchestrator_hub):
		_scene_registry.register_object("orchestrator_hub", _orchestrator_hub, "window", "Orchestrator Hub", ["orquestador", "hub", "agentes"], {"builtin": true})
	if _carousel != null and is_instance_valid(_carousel):
		_scene_registry.register_object("carousel", _carousel, "artifact", "Carousel", ["carrusel", "fuentes", "tarjetas"], {"builtin": true})
	if _graph != null and is_instance_valid(_graph):
		_scene_registry.register_object("graph", _graph, "artifact", "Mapa de Ideas", ["idea graph", "mapa de ideas", "grafo"], {"builtin": true})
	if _pads != null and is_instance_valid(_pads):
		_scene_registry.register_object("pads", _pads, "artifact", "Bandejas Espaciales", ["bandejas", "pads", "basura", "archivo"], {"builtin": true})
	if _orb != null and is_instance_valid(_orb):
		_scene_registry.register_object("orb", _orb, "artifact", "Orbe Cognitivo", ["orbe", "orb", "asistente"], {"builtin": true})


# --- Room scan, surface anchors & MR rule propagation ----------------------

## The SpatialEnvironment of the running scene, cached between calls.
func _get_spatial_environment() -> Node3D:
	if _spatial_env != null and is_instance_valid(_spatial_env):
		return _spatial_env
	_spatial_env = _find_spatial_environment()
	return _spatial_env


## The PICO spatial mesh manager owned by the environment, when present.
func _get_pico_mesh_manager() -> Node3D:
	var env: Node3D = _get_spatial_environment()
	if env == null or not env.has_method("get_pico_mesh_manager"):
		return null
	var mgr_var: Variant = env.call("get_pico_mesh_manager")
	if mgr_var is Node3D and is_instance_valid(mgr_var as Node3D):
		return mgr_var as Node3D
	return null


## Starts a guided quick room scan. A negative duration resolves the
## `mesh_auto_freeze_sec` interaction rule (default 10 s).
func start_quick_room_scan(duration_sec: float = -1.0) -> Dictionary:
	if _space != null:
		var space_res: Dictionary = _space.start_scan(duration_sec)
		if bool(space_res.get("ok", false)):
			_status("Escaneo: %.0f s (%s)" % [float(space_res.get("duration_sec", 10.0)), String(space_res.get("scan_state", "scanning"))])
		else:
			_status("Escaneo no disponible")
		_launcher_signature = ""
		return space_res
	var duration: float = duration_sec
	if duration < 0.0:
		var mgr: SpatialSettingsManagerScript = get_settings_manager()
		if mgr != null:
			var rules: Dictionary = mgr.get_all_rules()
			var freeze_raw: Variant = rules.get("mesh_auto_freeze_sec", 10.0)
			if freeze_raw is float or freeze_raw is int:
				duration = float(freeze_raw)
	if duration <= 0.0:
		duration = 10.0
	var mesh: Node3D = _get_pico_mesh_manager()
	if mesh == null or not mesh.has_method("start_quick_scan"):
		return {"ok": false, "duration_sec": duration, "scan_state": "unavailable"}
	mesh.call("start_quick_scan", duration)
	var scan_state: String = "scanning"
	if mesh.has_method("get_scan_state"):
		scan_state = str(mesh.call("get_scan_state"))
	var scan_ok: bool = scan_state != "degraded"
	if scan_ok:
		_status("Escaneo: %.0f s (%s)" % [duration, scan_state])
	else:
		_status("Escaneo no disponible")
	return {"ok": scan_ok, "duration_sec": duration, "scan_state": scan_state}


## Freezes the live room scan and reports its final coverage.
func freeze_room_scan() -> Dictionary:
	if _space != null:
		var space_res: Dictionary = _space.freeze_scan()
		if bool(space_res.get("ok", false)):
			_status("Escaneo congelado: %s · %.0f%%" % [String(space_res.get("scan_state", "")), float(space_res.get("coverage_ratio", 0.0)) * 100.0])
		_launcher_signature = ""
		return space_res
	var mesh: Node3D = _get_pico_mesh_manager()
	if mesh == null or not mesh.has_method("freeze_scanning"):
		return {"ok": false, "scan_state": "unavailable", "coverage_ratio": 0.0}
	mesh.call("freeze_scanning")
	var scan_state: String = ""
	if mesh.has_method("get_scan_state"):
		scan_state = str(mesh.call("get_scan_state"))
	var coverage: float = 0.0
	if mesh.has_method("get_scan_coverage"):
		var cov_raw: Variant = mesh.call("get_scan_coverage")
		if cov_raw is float or cov_raw is int:
			coverage = float(cov_raw)
	var frozen_ok: bool = scan_state != "degraded"
	if frozen_ok:
		_status("Escaneo congelado: %s · %.0f%%" % [scan_state, coverage * 100.0])
	return {"ok": frozen_ok, "scan_state": scan_state, "coverage_ratio": coverage}


## Stable persistence key for a panel: its scene-graph id when registered.
func _panel_anchor_key(panel: Node3D) -> String:
	if panel == null or not is_instance_valid(panel):
		return ""
	var key: String = ""
	if _scene_registry != null:
		key = _scene_registry.get_node_id(panel)
	if not key.is_empty():
		return key
	return "%s%s" % [ANCHOR_PANEL_KEY_PREFIX, String(panel.name)]


## Every panel/volume currently owned by the workspace, including detached
## panels and generative parts.
func _anchorable_spatial_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for panel_node in [_studio, _preview, _transcript, _spatial_lab, _orchestrator_hub, _carousel, _graph, _pads]:
		var p3d := panel_node as Node3D
		if p3d != null and is_instance_valid(p3d):
			out.append(p3d)
	for det_var in _detached.values():
		var det_p3d := det_var as Node3D
		if det_p3d != null and is_instance_valid(det_p3d):
			out.append(det_p3d)
	for rec_v in _generative_parts.values():
		if rec_v is Dictionary:
			var gn_var: Variant = (rec_v as Dictionary).get("node", null)
			if gn_var is Node3D and is_instance_valid(gn_var as Node3D):
				out.append(gn_var as Node3D)
	return out


## Finds an active panel by its persistence key.
func _find_anchor_panel(key: String) -> Node3D:
	if key.is_empty():
		return null
	for node in _anchorable_spatial_nodes():
		if _panel_anchor_key(node) == key:
			return node
	return null


## Persists the anchors of every panel or note currently welded to a surface.
func save_locked_surface_anchors() -> bool:
	var env: Node3D = _get_spatial_environment()
	if env == null or not env.has_method("save_surface_anchors"):
		return false
	var anchors: Dictionary = {}
	for node in _anchorable_spatial_nodes():
		if not node.has_method("get_placement_state") or not node.has_method("get_surface_anchor_record"):
			continue
		var state: String = str(node.call("get_placement_state"))
		if state != "surface_locked":
			continue
		var rec_var: Variant = node.call("get_surface_anchor_record")
		if not (rec_var is Dictionary):
			continue
		var rec: Dictionary = rec_var
		if rec.is_empty():
			continue
		var key: String = _panel_anchor_key(node)
		if key.is_empty():
			continue
		anchors[key] = {
			"type": "panel",
			"panel_id": key,
			"panel_name": String(node.name),
			"record": rec,
		}
	for note in _spatial_notes:
		if not is_instance_valid(note):
			continue
		if not note.has_method("is_surface_locked") or not bool(note.call("is_surface_locked")):
			continue
		if not note.has_method("get_anchor_data"):
			continue
		var note_rec_var: Variant = note.call("get_anchor_data")
		if not (note_rec_var is Dictionary):
			continue
		var note_rec: Dictionary = note_rec_var
		var note_key: String = "%s%s" % [ANCHOR_NOTE_KEY_PREFIX, String(note.name)]
		anchors[note_key] = {
			"type": "note",
			"note_id": String(note.name),
			"record": note_rec,
		}
	if anchors.is_empty():
		return false
	if _space != null:
		return _space.save_anchors(anchors)
	return bool(env.call("save_surface_anchors", anchors))


## Restores every persisted locked surface anchor that matches an active panel
## or note. Unmatched records stay queued until their panel is recreated.
func restore_locked_surface_anchors() -> int:
	var anchors: Dictionary = {}
	if _space != null:
		anchors = _space.load_anchors()
	else:
		var env: Node3D = _get_spatial_environment()
		if env == null or not env.has_method("load_surface_anchors"):
			return 0
		var anchors_var: Variant = env.call("load_surface_anchors")
		if not (anchors_var is Dictionary):
			return 0
		anchors = anchors_var as Dictionary
	var restored: int = 0
	for key_v in anchors.keys():
		var key: String = str(key_v)
		var entry_var: Variant = anchors[key_v]
		if not (entry_var is Dictionary):
			continue
		var entry: Dictionary = entry_var
		var rec_var: Variant = entry.get("record", null)
		if not (rec_var is Dictionary):
			continue
		var rec: Dictionary = rec_var
		if rec.is_empty():
			continue
		var kind: String = str(entry.get("type", "panel"))
		if kind == "note":
			if _apply_note_anchor_record(key, rec):
				restored += 1
			else:
				_pending_surface_anchors[key] = entry.duplicate(true)
			continue
		var panel: Node3D = _find_anchor_panel(key)
		if panel != null and panel.has_method("apply_surface_anchor_record"):
			panel.call("apply_surface_anchor_record", rec)
			restored += 1
		else:
			_pending_surface_anchors[key] = entry.duplicate(true)
	return restored


## Applies a queued anchor record once its panel exists again.
func _apply_pending_surface_anchor(panel: Node3D) -> void:
	if panel == null or not is_instance_valid(panel) or _pending_surface_anchors.is_empty():
		return
	var key: String = _panel_anchor_key(panel)
	if key.is_empty() or not _pending_surface_anchors.has(key):
		return
	var entry_var: Variant = _pending_surface_anchors.get(key, null)
	_pending_surface_anchors.erase(key)
	if not (entry_var is Dictionary):
		return
	var rec_var: Variant = (entry_var as Dictionary).get("record", null)
	if rec_var is Dictionary and panel.has_method("apply_surface_anchor_record"):
		panel.call("apply_surface_anchor_record", rec_var as Dictionary)


func _apply_note_anchor_record(note_key: String, rec: Dictionary) -> bool:
	var note_id: String = note_key.trim_prefix(ANCHOR_NOTE_KEY_PREFIX)
	for note in _spatial_notes:
		if not is_instance_valid(note):
			continue
		if String(note.name) != note_id:
			continue
		if note.has_method("apply_anchor_data"):
			note.call("apply_anchor_data", rec)
			return true
	return false


func _restore_surface_anchors_startup() -> void:
	if not is_inside_tree():
		return
	restore_locked_surface_anchors()


## Propagates mesh scanning cadence rules to the PICO spatial mesh manager.
func _propagate_mesh_scan_rules(rules: Dictionary) -> void:
	if rules.is_empty() or not rules.has("mesh_scan_query_ms"):
		return
	var mesh: Node3D = _get_pico_mesh_manager()
	if mesh == null or not mesh.has_method("set_query_interval_ms"):
		return
	var query_raw: Variant = rules.get("mesh_scan_query_ms", 300)
	if query_raw is float or query_raw is int:
		mesh.call("set_query_interval_ms", int(round(float(query_raw))))


## Propagates the spatial AI rules (tier / LAN URL) to the SpatialEnvironment and
## forwards the merged settings + interaction rules (including microgesture and
## indirect aim keys) to the XRManager.
func _propagate_spatial_ai_rules(rules: Dictionary) -> void:
	if rules.is_empty():
		return
	var env: Node3D = _get_spatial_environment()
	if env != null and env.has_method("apply_spatial_ai_rules"):
		env.call("apply_spatial_ai_rules", rules)
	var xr_mgr: XRManagerScript = _get_xr_manager()
	if xr_mgr != null and xr_mgr.has_method("apply_spatial_settings"):
		var merged: Dictionary = {}
		var smgr: SpatialSettingsManagerScript = get_settings_manager()
		if smgr != null:
			merged = smgr.get_all_settings()
			merged.merge(smgr.get_all_rules(), true)
		merged.merge(rules, true)
		xr_mgr.call("apply_spatial_settings", merged)


func _on_quick_look_spawned(record: Dictionary) -> void:
	var title: String = str(record.get("title", record.get("source", "Preview")))
	_status("QuickLook: %s" % title)
	var node_v: Variant = record.get("node", null)
	if not (node_v is Node3D) or not is_instance_valid(node_v as Node3D):
		return
	var node3d: Node3D = node_v as Node3D
	var pid: String = str(record.get("preview_id", ""))
	if pid.is_empty():
		_generative_counter += 1
		pid = "quicklook_%d" % _generative_counter
	var kind: String = "quick_look"
	if node3d.has_method("set_content_node"):
		kind = "volume"
	elif node3d.has_method("is_android_surface_active"):
		kind = "web"
	_track_generative_part(pid, node3d, kind, title, ["quicklook", title], {"source": str(record.get("source", "")), "from_quick_look": true})


func _on_quick_look_closed(preview_id: String) -> void:
	_unregister_generative_part(preview_id, false)
	_status("QuickLook cerrado: %s" % preview_id)


func _on_quick_look_pop_out(file_info: Dictionary) -> void:
	var path_str: String = str(file_info.get("path", file_info.get("source", "")))
	_status("Pop-out: %s" % path_str)
	if not path_str.is_empty() and _studio != null:
		_studio.visible = true
		var studio_2d := _find_code_studio_panel()
		if studio_2d != null and studio_2d.has_method("open_remote_file"):
			var txt: String = ""
			if FileAccess.file_exists(path_str):
				txt = FileAccess.get_file_as_string(path_str)
			studio_2d.call("open_remote_file", path_str, txt, "", "QuickLook")


func _connect_orchestrator_hub_content() -> void:
	if _orchestrator_hub == null:
		return
	var viewport := _orchestrator_hub.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return
	for child in host.get_children():
		if child.has_method("bind_services"):
			child.call("bind_services", _provider_revolver, _agent_bridge, _mcp_registry, self)


func get_provider_revolver() -> ProviderRevolverScript:
	return _provider_revolver


func get_agent_bridge() -> AgentOrchestratorBridgeScript:
	return _agent_bridge


func get_mcp_registry() -> McpSpatialAppsRegistryScript:
	return _mcp_registry


func get_scene_registry() -> SpatialSceneRegistryScript:
	return _scene_registry


func get_object_controller() -> SpatialObjectControllerScript:
	return _object_controller


func get_quick_look() -> SpatialQuickLookScript:
	return _quick_look


func get_generative_parts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pid in _generative_order:
		var rec_v: Variant = _generative_parts.get(pid, null)
		if rec_v is Dictionary:
			var rec: Dictionary = rec_v as Dictionary
			var n: Variant = rec.get("node", null)
			if n is Node3D and is_instance_valid(n as Node3D):
				out.append({
					"id": pid,
					"kind": str(rec.get("kind", "")),
					"title": str(rec.get("title", "")),
					"node": n,
				})
	return out


func clear_generative_parts() -> int:
	var count: int = 0
	var ids: Array[String] = _generative_order.duplicate()
	for pid in ids:
		if _unregister_generative_part(pid, true):
			count += 1
	_generative_parts.clear()
	_generative_order.clear()
	return count


func get_spatial_scene_snapshot(include_hidden: bool = true) -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	if _scene_registry == null:
		return {"ok": false, "objects": []}
	var cam: Camera3D = _active_spatial_camera()
	var snap: Dictionary = _scene_registry.build_egocentric_snapshot(cam)
	if include_hidden:
		var all_objs: Array[Dictionary] = _scene_registry.list_objects(false)
		var hidden_ids: Array[String] = []
		for entry in all_objs:
			if not bool(entry.get("visible", true)):
				hidden_ids.append(str(entry.get("id", "")))
		snap["hidden_ids"] = hidden_ids
	var semantic_surfaces: Array[Dictionary] = []
	var env: Node3D = _get_spatial_environment()
	if env != null and env.has_method("get_semantic_surfaces"):
		var surfaces_var: Variant = env.call("get_semantic_surfaces")
		if surfaces_var is Array:
			for surface_var in (surfaces_var as Array):
				if surface_var is Dictionary:
					semantic_surfaces.append(surface_var as Dictionary)
	snap["semantic_surfaces_count"] = semantic_surfaces.size()
	snap["compact_context"] = _scene_registry.build_compact_llm_context(cam, semantic_surfaces)
	if env != null and env.has_method("get_unified_semantic_scene_graph"):
		var unified_graph_var: Variant = env.call("get_unified_semantic_scene_graph")
		if unified_graph_var is Dictionary:
			snap["semantic_scene_graph"] = unified_graph_var
	var xr_mgr: XRManagerScript = _get_xr_manager()
	if xr_mgr != null:
		snap["interaction_modes"] = {
			"left": str(xr_mgr.get_interaction_mode(0)),
			"right": str(xr_mgr.get_interaction_mode(1)),
			"dominant_hand": str(xr_mgr.get_dominant_hand()),
			"one_handed_mode": bool(xr_mgr.is_one_handed_mode()),
			"targeting_priority": str(xr_mgr.get_targeting_priority()),
		}
	var snap_aim_mode: String = "hand_ray"
	var snap_micro_enabled: bool = true
	var snap_mgr: SpatialSettingsManagerScript = get_settings_manager()
	if snap_mgr != null:
		snap_aim_mode = snap_mgr.get_string("indirect_aim_mode")
		snap_micro_enabled = snap_mgr.get_bool("microgestures_enabled")
	if xr_mgr != null:
		if xr_mgr.has_method("get_indirect_aim_mode"):
			snap_aim_mode = str(xr_mgr.call("get_indirect_aim_mode"))
		if xr_mgr.has_method("is_microgestures_enabled"):
			snap_micro_enabled = bool(xr_mgr.call("is_microgestures_enabled"))
	snap["indirect_aim_mode"] = snap_aim_mode
	snap["microgestures_enabled"] = snap_micro_enabled
	var mesh: Node3D = _get_pico_mesh_manager()
	if mesh != null:
		var room_scan: Dictionary = {"scan_state": "unavailable", "coverage_ratio": 0.0}
		if mesh.has_method("get_scan_state"):
			room_scan["scan_state"] = str(mesh.call("get_scan_state"))
		if mesh.has_method("get_scan_coverage"):
			var cov_raw: Variant = mesh.call("get_scan_coverage")
			if cov_raw is float or cov_raw is int:
				room_scan["coverage_ratio"] = float(cov_raw)
		if mesh.has_method("get_stats"):
			var stats_var: Variant = mesh.call("get_stats")
			if stats_var is Dictionary:
				room_scan["stats"] = stats_var
		snap["room_scan"] = room_scan
	snap["ok"] = true
	snap["generative_count"] = _generative_parts.size()
	return snap


## Delegates semantic environment inspection to the SpatialEnvironment hybrid
## AI dispatcher (LAN broker / Gemini grounding / local scene graph fallback).
func inspect_environment_ai(prompt: String = "", tier: String = "") -> Dictionary:
	var env: Node3D = _get_spatial_environment()
	if env == null or not env.has_method("trigger_hybrid_environment_inspect"):
		return {
			"ok": false,
			"tier": tier,
			"dispatched_async": false,
			"scene_graph": {},
			"error": "SpatialEnvironment no disponible",
		}
	var result_var: Variant = env.call("trigger_hybrid_environment_inspect", prompt, tier)
	if result_var is Dictionary:
		return result_var as Dictionary
	return {
		"ok": false,
		"tier": tier,
		"dispatched_async": false,
		"scene_graph": {},
		"error": "Respuesta inválida de SpatialEnvironment",
	}


## Queries the unified semantic scene graph for objects matching `query`
## (case-insensitive substring over label/title/name/kind). Empty query returns
## every node.
func query_room_objects(query: String = "") -> Dictionary:
	var env: Node3D = _get_spatial_environment()
	var graph: Dictionary = {}
	if env != null and env.has_method("get_unified_semantic_scene_graph"):
		var graph_var: Variant = env.call("get_unified_semantic_scene_graph")
		if graph_var is Dictionary:
			graph = graph_var as Dictionary
	if graph.is_empty():
		var snap: Dictionary = get_spatial_scene_snapshot(false)
		var sg_var: Variant = snap.get("semantic_scene_graph", null)
		if sg_var is Dictionary:
			graph = sg_var as Dictionary
	var nodes: Array = []
	var nodes_var: Variant = graph.get("nodes", [])
	if nodes_var is Array:
		nodes = nodes_var as Array
	var clean_query: String = query.strip_edges().to_lower()
	var matches: Array = []
	for node_var in nodes:
		if not (node_var is Dictionary):
			continue
		var node_d: Dictionary = node_var as Dictionary
		if clean_query.is_empty() or _room_node_matches(node_d, clean_query):
			matches.append(node_d)
	return {
		"ok": true,
		"query": clean_query,
		"count": matches.size(),
		"total": nodes.size(),
		"objects": matches,
		"semantic_scene_graph": {
			"relations": graph.get("relations", []),
			"surfaces_count": int(graph.get("surfaces_count", 0)),
			"tracks_count": int(graph.get("tracks_count", 0)),
			"tier": str(graph.get("tier", "")),
			"lan_configured": bool(graph.get("lan_configured", false)),
			"gemini_configured": bool(graph.get("gemini_configured", false)),
		},
	}


func _room_node_matches(node_data: Dictionary, query_lower: String) -> bool:
	for key in ["label", "semantic_label", "title", "name", "kind", "surface_kind", "node_kind", "source"]:
		if node_data.has(key):
			var text: String = str(node_data.get(key, "")).to_lower()
			if not text.is_empty() and text.contains(query_lower):
				return true
	return false


func manipulate_spatial_object(params: Dictionary) -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	if _object_controller == null:
		return {"ok": false, "summary": "Controlador espacial no inicializado"}
	var cam: Camera3D = _active_spatial_camera()
	var utterance: String = str(params.get("utterance", "")).strip_edges()
	var anim: bool = bool(params.get("animate", DisplayServer.get_name() != "headless"))
	var res: Dictionary = {}
	if not utterance.is_empty() and str(params.get("action", "")).strip_edges().is_empty():
		res = _object_controller.parse_and_execute_voice(utterance, cam, anim)
	else:
		var clean_params: Dictionary = params.duplicate(true)
		if not clean_params.has("animate"):
			clean_params["animate"] = anim
		res = _object_controller.manipulate(clean_params, cam, true)
	var sum: String = str(res.get("summary", ""))
	if bool(res.get("ok", false)) and not sum.is_empty():
		_show_settings_toast(sum)
	return res


func arrange_spatial_workspace(mode: String, params: Dictionary = {}) -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	var clean_mode: String = mode.strip_edges().to_lower()
	if clean_mode == "clear_generative":
		var removed: int = clear_generative_parts()
		_show_settings_toast("Partes cerradas: %d" % removed)
		return {"ok": true, "mode": clean_mode, "cleared": removed, "summary": "Partes generativas limpiadas (%d)" % removed}
	if _object_controller == null:
		return {"ok": false, "summary": "Controlador espacial no inicializado"}
	var cam: Camera3D = _active_spatial_camera()
	var res: Dictionary = _object_controller.arrange_workspace(clean_mode, params, cam)
	var sum: String = str(res.get("summary", ""))
	if bool(res.get("ok", false)) and not sum.is_empty():
		_show_settings_toast(sum)
	return res


func undo_spatial_action() -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	if _object_controller == null:
		return {"ok": false, "summary": "Controlador espacial no inicializado"}
	return _object_controller.undo()


func redo_spatial_action() -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	if _object_controller == null:
		return {"ok": false, "summary": "Controlador espacial no inicializado"}
	return _object_controller.redo()


func render_spatial_part(spec_or_text: Variant, options: Dictionary = {}) -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	var parsed: Dictionary = SpatialUiParserScript.parse_spec(spec_or_text)
	if not bool(parsed.get("ok", false)):
		return {
			"ok": false,
			"error": str(parsed.get("error", "Especificación spatial-ui inválida")),
			"retry_prompt": str(parsed.get("retry_prompt", "")),
		}
	var spec: Dictionary = (parsed.get("spec", {}) as Dictionary).duplicate(true)
	var part_id: String = str(spec.get("part_id", options.get("part_id", ""))).strip_edges()
	if part_id.is_empty():
		_generative_counter += 1
		part_id = "part_%d" % _generative_counter
	spec["part_id"] = part_id

	var title: String = str(options.get("title", spec.get("title", "Parte Espacial"))).strip_edges()
	if title.is_empty():
		title = "Parte Espacial"
	var container: String = str(options.get("container", spec.get("container", "window"))).strip_edges().to_lower()
	if _generative_parts.has(part_id):
		_unregister_generative_part(part_id, true)
	_evict_generative_if_needed(part_id)

	var host_3d: Node3D = _get_generative_host()
	var smgr: SpatialSettingsManagerScript = get_settings_manager()

	if container == "web":
		var root_node: Variant = spec.get("root", {})
		var web_url: String = str(options.get("url", ""))
		var web_html: String = str(options.get("html", ""))
		if root_node is Dictionary:
			var rn: Dictionary = root_node as Dictionary
			if web_url.is_empty():
				web_url = str(rn.get("url", ""))
			if web_html.is_empty():
				web_html = str(rn.get("html", ""))
		return open_web_url(web_url, title, web_html)

	if container == "volume":
		var vol := SpatialVolume3DScript.new()
		vol.name = "GenVolume_%s" % part_id.replace(".", "_")
		vol.volume_id = part_id
		vol.volume_title = title
		var bounds_v: Variant = spec.get("bounds_m", null)
		if bounds_v is Vector3:
			vol.volume_bounds = bounds_v as Vector3
		elif bounds_v is Array and (bounds_v as Array).size() >= 3:
			var barr: Array = bounds_v as Array
			vol.volume_bounds = Vector3(maxf(float(barr[0]), 0.25), maxf(float(barr[1]), 0.25), maxf(float(barr[2]), 0.25))
		host_3d.add_child(vol)
		_place_generative_node(vol, _generative_order.size(), str(options.get("placement_hint", "")))

		var vol_scale: float = smgr.get_float("default_volume_scale") if smgr != null else 1.0
		vol.scale = Vector3.ONE * clampf(vol_scale, 0.4, 2.0)

		var renderer_3d := SpatialVolumeRenderer3DScript.new()
		renderer_3d.name = "VolumeRenderer3D"
		vol.add_child(renderer_3d)
		renderer_3d.set_volume(vol)
		var built_ok: bool = renderer_3d.render_spec(spec)
		if renderer_3d.has_signal("callout_clicked"):
			renderer_3d.callout_clicked.connect(_on_spatial_volume_callout_clicked)
		if renderer_3d.has_signal("sub_action_triggered"):
			renderer_3d.sub_action_triggered.connect(_on_spatial_volume_sub_action)
		if smgr != null and bool(smgr.get_bool("auto_tabletop_snap")):
			vol.snap_to_tabletop = true
			vol.snap_to_tabletop_surface()
		_apply_settings_to_generative_node(vol)
		_track_generative_part(part_id, vol, "volume", title, [part_id, title, "volumen"], {"container": "volume", "rendered_nodes": renderer_3d.get_rendered_node_count()})
		_show_settings_toast("Volumen: %s" % title)
		return {
			"ok": built_ok,
			"part_id": part_id,
			"container": "volume",
			"title": title,
			"rendered_nodes": renderer_3d.get_rendered_node_count(),
			"node": vol,
		}

	var panel := PANEL_SCENE.instantiate() as Node3D
	if panel == null:
		return {"ok": false, "error": "No se pudo instanciar PANEL_SCENE"}
	panel.name = "GenPanel_%s" % part_id.replace(".", "_")
	if panel.get("panel_size") != null:
		panel.set("panel_size", Vector2(0.88, 0.62))
	host_3d.add_child(panel)
	_place_generative_node(panel, _generative_order.size(), str(options.get("placement_hint", "")))

	var content_root: Control = _ensure_panel_content_root(panel)
	var renderer_2d := SpatialUiRenderer2DScript.new()
	renderer_2d.name = "SpatialUiRenderer2D"
	if content_root != null:
		var margin := MarginContainer.new()
		margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		margin.add_theme_constant_override("margin_left", 24)
		margin.add_theme_constant_override("margin_top", 22)
		margin.add_theme_constant_override("margin_right", 24)
		margin.add_theme_constant_override("margin_bottom", 22)
		content_root.add_child(margin)
		var scroll := ScrollContainer.new()
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		margin.add_child(scroll)
		scroll.add_child(renderer_2d)

	var ok_2d: bool = renderer_2d.render_spec(spec, true)
	if renderer_2d.has_signal("action_triggered"):
		renderer_2d.action_triggered.connect(_on_spatial_ui_action_triggered.bind(renderer_2d))
	if renderer_2d.has_signal("edit_requested"):
		renderer_2d.edit_requested.connect(_on_spatial_ui_edit_requested.bind(renderer_2d))
	_apply_settings_to_generative_node(panel)
	_track_generative_part(part_id, panel, "window", title, [part_id, title, "panel"], {"container": "window", "renderer_2d": renderer_2d})
	_show_settings_toast("UI: %s" % title)
	return {
		"ok": ok_2d,
		"part_id": part_id,
		"container": "window",
		"title": title,
		"node": panel,
		"renderer": renderer_2d,
	}


func preview_any_file(path_or_url: String, options: Dictionary = {}) -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	if _quick_look == null:
		return {"ok": false, "error": "SpatialQuickLook no inicializado"}
	var target: String = path_or_url.strip_edges()
	var img_query: String = str(options.get("query", "")).strip_edges()
	var res: Dictionary = {}
	if target.is_empty() and not img_query.is_empty():
		res = _quick_look.search_web_images(img_query, int(options.get("max_results", 8)), options)
	else:
		res = _quick_look.preview_file(target, options)
	return res


func show_spatial_map(query: String, options: Dictionary = {}) -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	var clean_query: String = query.strip_edges()
	var title: String = str(options.get("title", clean_query if not clean_query.is_empty() else "Diorama Topográfico 3D")).strip_edges()
	_generative_counter += 1
	var part_id: String = "map_%d" % _generative_counter
	_evict_generative_if_needed(part_id)

	var host_3d: Node3D = _get_generative_host()
	var vol := SpatialVolume3DScript.new()
	vol.name = "GenMapVolume_%d" % _generative_counter
	vol.volume_id = part_id
	vol.volume_title = title
	vol.volume_bounds = Vector3(0.68, 0.44, 0.68)
	host_3d.add_child(vol)
	_place_generative_node(vol, _generative_order.size())

	var smgr: SpatialSettingsManagerScript = get_settings_manager()
	var vol_scale: float = smgr.get_float("default_volume_scale") if smgr != null else 1.0
	vol.scale = Vector3.ONE * clampf(vol_scale, 0.4, 2.0)

	var diorama := SpatialMapDioramaScript.new()
	diorama.name = "SpatialMapDiorama"
	diorama.auto_load_on_ready = false
	diorama.allow_network = DisplayServer.get_name() != "headless"
	if not clean_query.is_empty():
		diorama.place_name = clean_query
	if options.has("zoom"):
		diorama.zoom = int(options.get("zoom", 14))
	vol.set_content_node(diorama, true)
	diorama.build_offline_demo_diorama()
	vol.auto_fit_content()

	if DisplayServer.get_name() != "headless":
		if options.has("lat") and options.has("lon"):
			diorama.load_coordinates(float(options["lat"]), float(options["lon"]), title)
		elif not clean_query.is_empty():
			diorama.load_place(clean_query)

	if smgr != null and bool(smgr.get_bool("auto_tabletop_snap")):
		vol.snap_to_tabletop = true
		vol.snap_to_tabletop_surface()
	_apply_settings_to_generative_node(vol)
	_track_generative_part(part_id, vol, "volume", title, [part_id, title, clean_query, "mapa", "map"], {"query": clean_query})
	_show_settings_toast("Mapa: %s" % title)
	return {
		"ok": true,
		"part_id": part_id,
		"title": title,
		"query": clean_query,
		"node": vol,
		"diorama": diorama,
	}


func open_web_url(url: String, title: String = "", html: String = "") -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	_generative_counter += 1
	var part_id: String = "web_%d" % _generative_counter
	_evict_generative_if_needed(part_id)

	var panel := SpatialWebPanel3DScript.new()
	panel.name = "GenWebPanel_%d" % _generative_counter
	var host_3d: Node3D = _get_generative_host()
	host_3d.add_child(panel)
	_place_generative_node(panel, _generative_order.size())

	var clean_url: String = url.strip_edges()
	var resolved_title: String = title.strip_edges()
	if not html.strip_edges().is_empty():
		if resolved_title.is_empty():
			resolved_title = "HTML Espacial"
		panel.load_html(html, resolved_title)
	else:
		if clean_url.is_empty():
			clean_url = "https://www.openstreetmap.org"
		if resolved_title.is_empty():
			resolved_title = clean_url
		panel.load_url(clean_url, resolved_title)

	_apply_settings_to_generative_node(panel)
	_track_generative_part(part_id, panel, "web", resolved_title, [part_id, resolved_title, "web", "navegador"], {"url": clean_url})
	_show_settings_toast("Web: %s" % resolved_title)
	return {
		"ok": true,
		"part_id": part_id,
		"title": resolved_title,
		"url": clean_url,
		"android_surface": panel.is_android_surface_active(),
		"node": panel,
	}


func compile_openscad_part(scad_code: String, title: String = "OpenSCAD 3D") -> Dictionary:
	if not _spatial_engines_initialized:
		_init_spatial_ai_engines()
	var resolved_title: String = title.strip_edges()
	if resolved_title.is_empty():
		resolved_title = "OpenSCAD 3D"
	_generative_counter += 1
	var part_id: String = "scad_%d" % _generative_counter
	_evict_generative_if_needed(part_id)

	var host_3d: Node3D = _get_generative_host()
	var vol := SpatialVolume3DScript.new()
	vol.name = "GenScadVolume_%d" % _generative_counter
	vol.volume_id = part_id
	vol.volume_title = resolved_title
	host_3d.add_child(vol)
	_place_generative_node(vol, _generative_order.size())

	var smgr: SpatialSettingsManagerScript = get_settings_manager()
	var sidecar_url: String = "http://127.0.0.1:4120"
	if smgr != null:
		var cfg_url: String = smgr.get_string("openscad_sidecar_url").strip_edges()
		if not cfg_url.is_empty():
			sidecar_url = cfg_url
		vol.scale = Vector3.ONE * clampf(smgr.get_float("default_volume_scale"), 0.4, 2.0)

	var compiled_started: bool = false
	if not scad_code.strip_edges().is_empty() and DisplayServer.get_name() != "headless":
		compiled_started = true
		RuntimeMeshLoaderScript.request_openscad_compile(host_3d, scad_code, sidecar_url, func(res: Dictionary) -> void:
			if not is_instance_valid(vol):
				return
			var n_var: Variant = res.get("node", null)
			if bool(res.get("ok", false)) and n_var is Node3D:
				vol.set_content_node(n_var as Node3D, true)
				_status("OpenSCAD: %s" % resolved_title)
			else:
				_status("Error OpenSCAD: %s" % str(res.get("error", "")))
		)

	_apply_settings_to_generative_node(vol)
	_track_generative_part(part_id, vol, "volume", resolved_title, [part_id, resolved_title, "openscad", "cad"], {"sidecar_url": sidecar_url})
	_show_settings_toast("OpenSCAD: %s" % resolved_title)
	return {
		"ok": true,
		"part_id": part_id,
		"title": resolved_title,
		"sidecar_url": sidecar_url,
		"compile_dispatched": compiled_started,
		"node": vol,
	}


func _ensure_panel_content_root(panel: Node3D) -> Control:
	if panel == null:
		return null
	var viewport := panel.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	var existing := viewport.get_node_or_null("Content") as Control
	if existing != null:
		return existing
	var content := Control.new()
	content.name = "Content"
	viewport.add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	viewport.move_child(content, 0)
	var panel_root := viewport.get_node_or_null("PanelRoot") as Control
	if panel_root != null:
		content.theme = panel_root.theme
	var demo := viewport.get_node_or_null("PanelRoot/Margin") as Control
	if demo != null:
		demo.visible = false
	return content


## Distance used for generative placement. Keeps generated panels/volumes out
## of the 0.50 m – 0.80 m direct/indirect hysteresis band.
func _resolve_generative_distance(requested_m: float, prefer_direct: bool) -> float:
	var distance: float = requested_m
	if prefer_direct:
		distance = clampf(distance, GENERATIVE_PLACE_DIRECT_MIN_M, GENERATIVE_PLACE_DIRECT_M)
		return distance
	distance = maxf(distance, GENERATIVE_PLACE_MIN_M)
	if distance > GENERATIVE_PLACE_BAND_MIN_M and distance < GENERATIVE_PLACE_BAND_MAX_M:
		distance = GENERATIVE_PLACE_MIN_M
	return distance


func _place_generative_node(node: Node3D, slot_idx: int, placement_hint: String = "") -> void:
	if node == null:
		return
	var cam: Camera3D = _active_spatial_camera()
	var origin: Vector3 = Vector3(0.0, 1.38, 0.0)
	var forward: Vector3 = Vector3(0.0, 0.0, -1.0)
	if cam != null and is_instance_valid(cam):
		origin = cam.global_position
		forward = -cam.global_basis.z
		forward.y = 0.0
		if forward.length_squared() < 0.0001:
			forward = Vector3(0.0, 0.0, -1.0)
		else:
			forward = forward.normalized()
	var hint: String = placement_hint.strip_edges().to_lower()
	if hint.is_empty() and node.has_meta("placement_hint"):
		hint = str(node.get_meta("placement_hint", "")).strip_edges().to_lower()
	var prefer_direct: bool = hint == "near" or hint == "direct" or hint == "reach" or hint == "hand" or hint == "cerca"
	var place_distance: float = _resolve_generative_distance(GENERATIVE_PLACE_DEFAULT_M, prefer_direct)
	var step_idx: int = slot_idx % 5
	var offset_i: int = step_idx - 2
	var angle_rad: float = deg_to_rad(float(offset_i) * 20.0)
	var rot_dir: Vector3 = forward.rotated(Vector3.UP, angle_rad)
	var pos: Vector3 = origin + rot_dir * place_distance
	pos.y = origin.y - 0.08 + float(slot_idx / 5) * 0.16
	node.global_position = pos
	var to_user: Vector3 = origin - pos
	to_user.y = 0.0
	if to_user.length_squared() > 0.0001:
		node.rotation = Vector3(0.0, atan2(to_user.x, to_user.z), 0.0)
	# Ambient parts also orbit back into the gaze arc when the user turns away.
	node.set_meta("face_orbit", true)


func _track_generative_part(part_id: String, node: Node3D, kind: String, title: String, aliases: Array = [], extra: Dictionary = {}) -> void:
	if node == null or not is_instance_valid(node):
		return
	_generative_parts[part_id] = {
		"id": part_id,
		"node": node,
		"kind": kind,
		"title": title,
		"extra": extra.duplicate(true),
	}
	if not _generative_order.has(part_id):
		_generative_order.append(part_id)
	if _scene_registry != null:
		_scene_registry.register_object(part_id, node, kind, title, aliases, extra)
	if node.has_signal("placement_state_changed") and not node.is_connected("placement_state_changed", _on_panel_placement_state_changed):
		node.connect("placement_state_changed", _on_panel_placement_state_changed)
	if node.has_signal("close_requested") and not node.is_connected("close_requested", _on_generative_part_close_requested.bind(part_id)):
		node.connect("close_requested", _on_generative_part_close_requested.bind(part_id))
	if node.has_signal("panel_focused") and not node.is_connected("panel_focused", _on_panel_focused):
		node.connect("panel_focused", _on_panel_focused)
	if node.has_signal("volume_focused") and not node.is_connected("volume_focused", _on_panel_focused):
		node.connect("volume_focused", _on_panel_focused)
	_apply_pending_surface_anchor(node)


func _unregister_generative_part(part_id: String, free_node: bool) -> bool:
	var existed: bool = _generative_parts.has(part_id)
	var rec_v: Variant = _generative_parts.get(part_id, null)
	_generative_parts.erase(part_id)
	_generative_order.erase(part_id)
	if _scene_registry != null:
		_scene_registry.unregister_object(part_id)
	if free_node and rec_v is Dictionary:
		var node_v: Variant = (rec_v as Dictionary).get("node", null)
		if node_v is Node and is_instance_valid(node_v as Node):
			(node_v as Node).queue_free()
	return existed


func _is_part_pinned(part_id: String) -> bool:
	var rec_v: Variant = _generative_parts.get(part_id, null)
	if not (rec_v is Dictionary):
		return false
	var node_v: Variant = (rec_v as Dictionary).get("node", null)
	if node_v is Node and is_instance_valid(node_v as Node):
		var node: Node = node_v as Node
		if node.has_method("is_pinned"):
			return bool(node.call("is_pinned"))
		if node.has_meta("pinned"):
			return bool(node.get_meta("pinned", false))
	return false


func _evict_generative_if_needed(incoming_id: String) -> void:
	var smgr: SpatialSettingsManagerScript = get_settings_manager()
	var limit: int = 8
	if smgr != null:
		limit = clampi(int(round(smgr.get_float("max_generative_parts"))), 1, 20)
	var safety: int = 32
	while _generative_order.size() >= limit and safety > 0:
		safety -= 1
		var candidate: String = ""
		for pid in _generative_order:
			if pid == incoming_id:
				continue
			if not _is_part_pinned(pid):
				candidate = pid
				break
		if candidate.is_empty():
			break
		_unregister_generative_part(candidate, true)


func _on_generative_part_close_requested(part_id: String) -> void:
	_unregister_generative_part(part_id, true)


func _apply_settings_to_generative_node(node: Node3D) -> void:
	if node == null or not is_instance_valid(node):
		return
	var smgr: SpatialSettingsManagerScript = get_settings_manager()
	if smgr == null:
		return
	if node.has_method("apply_spatial_settings"):
		node.call("apply_spatial_settings", smgr.get_all_settings())
	if node.has_method("apply_interaction_rules"):
		node.call("apply_interaction_rules", smgr.get_all_rules())


func _on_spatial_ui_action_triggered(part_id: String, action: Dictionary, collected_values: Dictionary, renderer_node: Variant) -> void:
	var act_type: String = str(action.get("type", "callback")).strip_edges().to_lower()
	match act_type:
		"dismiss":
			_unregister_generative_part(part_id, true)
			return
		"workspace_action":
			var act_name: String = str(action.get("action", action.get("event", "")))
			if act_name == "arrange":
				arrange_spatial_workspace(str(action.get("mode", "arc")), action)
			elif _object_controller != null:
				manipulate_spatial_object(action)
			else:
				_on_workspace_action_requested(act_name, action)
			return
		"patch_live_json":
			var patch_obj: Variant = action.get("patch", action)
			patch_live_interaction_json(patch_obj, "ui", "spatial_ui:%s" % part_id)
			return
		"open_file":
			preview_any_file(str(action.get("path", "")), action)
			return
		"open_url":
			open_web_url(str(action.get("url", "")), str(action.get("title", "")))
			return

	var ev_name: String = str(action.get("event", "action"))
	if renderer_node != null and is_instance_valid(renderer_node) and renderer_node.has_method("freeze_snapshot"):
		renderer_node.call("freeze_snapshot", ev_name)
	var pairs: Array[String] = []
	for k in collected_values.keys():
		pairs.append("%s: %s" % [str(k), str(collected_values[k])])
	var summary_msg: String = ("Responded with: %s" % ", ".join(pairs)) if not pairs.is_empty() else ("Pressed: %s" % ev_name)
	_status("%s -> %s" % [part_id, summary_msg])
	var t2d: Node = _find_transcript_2d()
	if t2d != null and t2d.has_method("get_gpt_live_client"):
		var client: Variant = t2d.call("get_gpt_live_client")
		if client != null and client.has_method("is_live_connected") and bool(client.call("is_live_connected")):
			if client.has_method("send_text_turn"):
				client.call("send_text_turn", "[UI %s] %s" % [part_id, summary_msg])


func _on_spatial_ui_edit_requested(part_id: String, _prior_spec: Dictionary, renderer_node: Variant) -> void:
	if renderer_node != null and is_instance_valid(renderer_node) and renderer_node.has_method("unfreeze"):
		renderer_node.call("unfreeze")
	_status("Editando %s" % part_id)


func _on_spatial_volume_callout_clicked(part_id: String, callout_id: String, payload: Dictionary) -> void:
	var lbl: String = str(payload.get("label", callout_id))
	_show_settings_toast("%s · %s" % [part_id, lbl])


func _on_spatial_volume_sub_action(part_id: String, action: Dictionary) -> void:
	_on_spatial_ui_action_triggered(part_id, action, {}, null)


func get_spatial_ui_parser() -> GDScript:
	return SpatialUiParserScript


func get_spatial_ui_renderer_script() -> GDScript:
	return SpatialUiRenderer2DScript


func get_spatial_volume_renderer_script() -> GDScript:
	return SpatialVolumeRenderer3DScript


func get_runtime_mesh_loader_script() -> GDScript:
	return RuntimeMeshLoaderScript


func get_spatial_map_diorama_script() -> GDScript:
	return SpatialMapDioramaScript


func get_orchestrator_hub_panel() -> Node3D:
	return _orchestrator_hub


func get_transcript_orchestrator() -> Object:
	if _transcript == null:
		return null
	var viewport := _transcript.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return null
	for child in host.get_children():
		if child.has_method("get_orchestrator"):
			return child.call("get_orchestrator")
	return null


func trigger_voice_demo_command(utterance: String) -> bool:
	var orch := get_transcript_orchestrator()
	if orch == null:
		return false
	if orch.has_method("attach_runtime_services"):
		orch.call("attach_runtime_services", _agent_bridge, _mcp_registry, _provider_revolver)
	if _transcript != null:
		_transcript.visible = true
	if orch.has_method("submit_user_utterance"):
		orch.call("submit_user_utterance", utterance)
		return true
	return false


func run_orchestrator_full_demo() -> void:
	if _showcase_running or _showcase_timer == null or not is_inside_tree():
		return
	if _orchestrator_hub != null:
		_orchestrator_hub.visible = true
	if _transcript != null:
		_transcript.visible = true
	if _spatial_lab != null:
		_spatial_lab.visible = true
	_showcase_running = true
	_showcase_step = 0
	_on_orchestrator_showcase_tick()
	_showcase_timer.start()


func _on_orchestrator_showcase_tick() -> void:
	var env := _find_spatial_environment()
	match _showcase_step:
		0:
			if _provider_revolver != null:
				_provider_revolver.set_routing_mode("free_revolver")
				_provider_revolver.set_budget_cap(1.00, true)
			if env != null and env.has_method("enable_demo_mode"):
				env.call("enable_demo_mode", true)
			_status("Showcase 1/7 · Revolver + Room Twin")
		1:
			trigger_voice_demo_command("Hey Buddy, simula un limite 429 en el free revolver")
			_status("Showcase 2/7 · Failover 429")
		2:
			if _agent_bridge != null:
				_agent_bridge.dispatch_expert_task("opencode", "spatial_coder", "Optimizar SpatialPanel3D & OpenXR shaders", _provider_revolver)
			_status("Showcase 3/7 · OpenCode -> PR Board")
		3:
			if _agent_bridge != null:
				_agent_bridge.dispatch_expert_task("t3code", "mcp_researcher", "Mapear MCP Apps y Spatial Artifacts 3D", _provider_revolver)
			_status("Showcase 4/7 · T3Code -> Mapa + Carrusel")
		4:
			if _agent_bridge != null:
				_agent_bridge.dispatch_expert_task("orca", "scene_architect", "Construir Room Twin 3D con SpatialLM", _provider_revolver)
			spawn_spatial_note("MCP Spatial Artifact + Nota 3D activos", Color("#e0f2fe"))
			_status("Showcase 5/7 · Orca -> Room Twin + Nota")
		5:
			if _agent_bridge != null:
				_agent_bridge.dispatch_expert_task("orca", "cost_analyst", "Verificar ahorro Free Tier & Budget Cap", _provider_revolver)
			_status("Showcase 6/7 · Auditoría de costos")
		6:
			_showcase_running = false
			if _showcase_timer != null:
				_showcase_timer.stop()
			if _mcp_registry != null:
				_status("Showcase 7/7 · %d artifacts 3D" % _mcp_registry.get_artifacts_count())
			else:
				_status("Showcase 7/7 completado")
			return
		_:
			_showcase_running = false
			if _showcase_timer != null:
				_showcase_timer.stop()
			return
	_showcase_step += 1


## Step 1: switches the spatial environment into demo mode.
func _tour_step_demo_mode() -> void:
	var panel := _find_spatial_lab_panel()
	if panel != null and panel.has_method("enable_demo_mode"):
		panel.call("enable_demo_mode", true)
	else:
		var env := _find_spatial_environment()
		if env != null:
			if env.has_method("enable_demo_mode"):
				env.call("enable_demo_mode", true)
			elif env.has_method("get_pico_mesh_manager"):
				var mgr := env.call("get_pico_mesh_manager") as Node3D
				if mgr != null and mgr.has_method("set_demo_mode"):
					mgr.call("set_demo_mode", true)
	_status("Demo 1/8 · Modo demo")


## Step 2: asks the environment for a refined room layout (SpatialLM).
func _tour_step_refinement() -> void:
	var env := _find_spatial_environment()
	if env == null:
		_status("Demo 2/8 · Sin entorno")
		return
	if env.has_method("trigger_demo_room_refinement"):
		env.call("trigger_demo_room_refinement")
		_tour_mark_capability("Layout")
		_status("Demo 2/8 · Layout refinado")
		return
	_status("Demo 2/8 · Refinado no disponible")


## Steps 3, 4 and 8: switches the layout visual mode and mirrors it in the panel.
func _tour_step_layout_mode(mode: int) -> void:
	_tour_apply_layout_mode(mode)
	var panel := _find_spatial_lab_panel()
	if panel != null and panel.has_method("set_layout_mode_display"):
		panel.call("set_layout_mode_display", mode)
	_tour_mark_capability("Layout")
	var names := ["Oclusión MR", "Wireframe Debug", "Reskin Neón"]
	var label := "Oclusión MR"
	if mode >= 0 and mode < names.size():
		label = names[mode]
	_status("Demo · Layout: %s" % label)


## Step 5: runs the NIM VLM analysis of the current view.
func _tour_step_nim() -> void:
	var env := _find_spatial_environment()
	if env == null:
		_status("Demo 5/8 · No disponible")
		return
	if env.has_method("trigger_demo_nim_analysis"):
		env.call("trigger_demo_nim_analysis")
		_tour_mark_capability("NIM")
		_status("Demo 5/8 · NIM VLM")
		return
	_status("Demo 5/8 · No disponible")


## Step 6: exports the local room mesh as PLY.
func _tour_step_ply() -> void:
	var env := _find_spatial_environment()
	if env == null or not env.has_method("export_local_room_ply"):
		_status("Demo 6/8 · PLY no disponible")
		return
	var result: Dictionary = env.call("export_local_room_ply", "room_scan.ply")
	if bool(result.get("ok", false)):
		_tour_mark_capability("PLY")
		_status("Demo 6/8 · PLY (%d bytes)" % int(result.get("bytes", 0)))
	else:
		_status("Demo 6/8 · PLY: %s" % String(result.get("error", "sin mesh local")))


## Step 7: anchors a spatial note in the room.
func _tour_step_note() -> void:
	var note := spawn_spatial_note()
	if note == null:
		_status("Demo 7/8 · Sin nota")
		return
	_tour_mark_capability("Nota3D")
	_status("Demo 7/8 · Nota anclada")


## Applies a layout visual mode on the environment or on the layout builder.
func _tour_apply_layout_mode(mode: int) -> void:
	var env := _find_spatial_environment()
	if env == null:
		return
	if env.has_method("set_refined_layout_mode"):
		env.call("set_refined_layout_mode", mode)
		return
	if not env.has_method("get_room_layout_builder"):
		return
	var builder := env.call("get_room_layout_builder") as Node3D
	if builder != null and builder.has_method("set_visual_mode"):
		builder.call("set_visual_mode", mode)


## Marks a capability in the Spatial Lab panel, when the panel is loaded.
func _tour_mark_capability(cap_name: String) -> void:
	var panel := _find_spatial_lab_panel()
	if panel != null and panel.has_method("mark_capability"):
		panel.call("mark_capability", cap_name)


## The 2D Spatial Lab panel hosted by the 3D panel, when it is loaded.
func _find_spatial_lab_panel() -> Node:
	if _spatial_lab == null or not is_instance_valid(_spatial_lab):
		return null
	var viewport := _spatial_lab.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return null
	for child in host.get_children():
		if child.has_method("mark_capability"):
			return child
	return null


## The SpatialEnvironment of the running scene, when there is one.
func _find_spatial_environment() -> Node3D:
	if not is_inside_tree():
		return null
	var found := get_tree().get_first_node_in_group("spatial_environment") as Node3D
	if found != null:
		return found
	if get_tree().root == null:
		return null
	return get_tree().root.find_child("SpatialEnvironment", true, false) as Node3D


## Container for the spatial notes: parented to the XR origin when there is one.
func _get_notes_host() -> Node3D:
	if _notes_host != null and is_instance_valid(_notes_host):
		return _notes_host
	_notes_host = Node3D.new()
	_notes_host.name = "SpatialNotes"
	var origin := _find_xr_origin()
	if origin != null:
		origin.add_child(_notes_host)
	else:
		add_child(_notes_host)
	return _notes_host


## A position in front of the user; notes spread sideways so they never overlap.
func _note_spawn_position() -> Vector3:
	var camera := _find_xr_camera()
	if camera == null:
		return Vector3(0.0, 1.2, -0.9)
	var cam_basis := camera.global_transform.basis
	var side := float((_note_counter - 1) % 3 - 1) * 0.32
	var spawn_position := camera.global_position - cam_basis.z * 0.9 + cam_basis.x * side
	spawn_position.y = camera.global_position.y - 0.12
	return spawn_position


## Yaw that turns the note face towards the user.
func _note_spawn_rotation() -> Vector3:
	var camera := _find_xr_camera()
	if camera == null:
		return Vector3.ZERO
	var to_camera := camera.global_position - _note_spawn_position()
	to_camera.y = 0.0
	if to_camera.length_squared() < 0.001:
		return Vector3.ZERO
	return Vector3(0.0, atan2(to_camera.x, to_camera.z), 0.0)


func apply_device_profile(profile: int, animated: bool = true) -> void:
	current_profile = profile
	var tween: Tween = null
	if animated and is_inside_tree():
		tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	
	match profile:
		DeviceProfile.MR_XR_VR:
			_apply_xr_layout(tween)
			_status("Layout: XR 6DoF")
		DeviceProfile.DESKTOP:
			_apply_desktop_layout(tween)
			_status("Layout: Desktop")
		DeviceProfile.TABLET:
			_apply_tablet_layout(tween)
			_status("Layout: Tablet")
		DeviceProfile.MOBILE:
			_apply_mobile_layout(tween)
			_status("Layout: Mobile")
		DeviceProfile.TV:
			_apply_tv_layout(tween)
			_status("Layout: TV")


func _apply_desktop_layout(tween: Tween) -> void:
	_animate_node(tween, _preview, Vector3(0.0, 1.48, -1.65), Vector3.ZERO, Vector3.ONE)
	_animate_node(tween, _studio, Vector3(-1.35, 1.48, -1.65), Vector3(0, deg_to_rad(18), 0), Vector3.ONE)
	_animate_node(tween, _transcript, Vector3(-1.05, 1.48, -1.28), Vector3(0, deg_to_rad(16), 0), Vector3.ONE)
	_animate_node(tween, _orchestrator_hub, Vector3(0.0, 1.48, -1.25), Vector3.ZERO, Vector3.ONE)
	_animate_node(tween, _spatial_lab, Vector3(1.05, 1.48, -1.28), Vector3(0, deg_to_rad(-16), 0), Vector3.ONE)
	_animate_node(tween, _orb, Vector3(0.0, 1.98, -1.25), Vector3.ZERO, Vector3.ONE)
	_animate_node(tween, _carousel, Vector3(0.0, 0.96, -1.35), Vector3.ZERO, Vector3.ONE)
	_animate_node(tween, _bars, Vector3(0.0, 0.90, -1.15), Vector3.ZERO, Vector3.ONE)
	if _studio != null: _studio.visible = false
	if _preview != null: _preview.visible = false
	if _transcript != null: _transcript.visible = true
	if _orchestrator_hub != null: _orchestrator_hub.visible = true
	if _spatial_lab != null: _spatial_lab.visible = true
	if _graph != null: _graph.visible = false
	if _pads != null: _pads.visible = false


func _apply_tablet_layout(tween: Tween) -> void:
	var s := Vector3(0.85, 0.85, 0.85)
	_animate_node(tween, _preview, Vector3(0.0, 1.44, -1.45), Vector3.ZERO, s)
	_animate_node(tween, _studio, Vector3(-0.78, 1.44, -1.45), Vector3(0, deg_to_rad(22), 0), s)
	_animate_node(tween, _transcript, Vector3(-0.78, 1.44, -1.30), Vector3(0, deg_to_rad(22), 0), s)
	_animate_node(tween, _orchestrator_hub, Vector3(0.0, 1.44, -1.30), Vector3.ZERO, s)
	_animate_node(tween, _spatial_lab, Vector3(0.78, 1.44, -1.30), Vector3(0, deg_to_rad(-22), 0), s)
	_animate_node(tween, _orb, Vector3(0.0, 1.88, -1.30), Vector3.ZERO, Vector3(0.9, 0.9, 0.9))
	_animate_node(tween, _carousel, Vector3(0.0, 0.96, -1.25), Vector3.ZERO, s)
	_animate_node(tween, _bars, Vector3(0.0, 0.90, -1.15), Vector3.ZERO, s)
	if _studio != null: _studio.visible = false
	if _preview != null: _preview.visible = false
	if _transcript != null: _transcript.visible = true
	if _orchestrator_hub != null: _orchestrator_hub.visible = true
	if _spatial_lab != null: _spatial_lab.visible = true


func _apply_mobile_layout(tween: Tween) -> void:
	var s_prev := Vector3(0.72, 0.72, 0.72)
	var s_trans := Vector3(0.65, 0.65, 0.65)
	_animate_node(tween, _orb, Vector3(0.0, 1.95, -1.15), Vector3.ZERO, Vector3(0.8, 0.8, 0.8))
	_animate_node(tween, _orchestrator_hub, Vector3(0.0, 1.55, -1.18), Vector3.ZERO, s_prev)
	_animate_node(tween, _preview, Vector3(0.0, 1.55, -1.28), Vector3.ZERO, s_prev)
	_animate_node(tween, _transcript, Vector3(0.0, 1.08, -1.18), Vector3.ZERO, s_trans)
	_animate_node(tween, _studio, Vector3(-1.3, 1.45, -1.3), Vector3(0, deg_to_rad(30), 0), Vector3(0.6, 0.6, 0.6))
	_animate_node(tween, _bars, Vector3(0.0, 0.72, -1.10), Vector3.ZERO, Vector3(0.75, 0.75, 0.75))
	_animate_node(tween, _spatial_lab, Vector3(0.0, 1.32, -1.28), Vector3.ZERO, s_prev)
	if _preview != null: _preview.visible = false
	if _orchestrator_hub != null: _orchestrator_hub.visible = true
	if _transcript != null: _transcript.visible = true
	if _spatial_lab != null: _spatial_lab.visible = false


func _apply_tv_layout(tween: Tween) -> void:
	var s := Vector3(1.35, 1.35, 1.35)
	_animate_node(tween, _preview, Vector3(0.0, 1.55, -2.45), Vector3.ZERO, s)
	_animate_node(tween, _studio, Vector3(-1.85, 1.55, -2.35), Vector3(0, deg_to_rad(24), 0), s)
	_animate_node(tween, _transcript, Vector3(-1.55, 1.55, -2.15), Vector3(0, deg_to_rad(24), 0), s)
	_animate_node(tween, _orchestrator_hub, Vector3(0.0, 1.55, -2.15), Vector3.ZERO, s)
	_animate_node(tween, _spatial_lab, Vector3(1.55, 1.55, -2.15), Vector3(0, deg_to_rad(-24), 0), s)
	_animate_node(tween, _orb, Vector3(0.0, 2.30, -2.15), Vector3.ZERO, Vector3(1.4, 1.4, 1.4))
	_animate_node(tween, _carousel, Vector3(0.0, 0.95, -2.10), Vector3.ZERO, s)
	_animate_node(tween, _bars, Vector3(0.0, 0.85, -1.95), Vector3.ZERO, Vector3(1.3, 1.3, 1.3))
	if _studio != null: _studio.visible = false
	if _preview != null: _preview.visible = false
	if _transcript != null: _transcript.visible = true
	if _orchestrator_hub != null: _orchestrator_hub.visible = true
	if _spatial_lab != null: _spatial_lab.visible = true


func _apply_xr_layout(tween: Tween) -> void:
	for node in [_studio, _preview, _carousel, _orb, _graph, _pads, _transcript, _spatial_lab, _orchestrator_hub, _bars]:
		if node != null and _initial_transforms.has(node):
			var initial_t: Transform3D = _initial_transforms[node]
			_animate_node(tween, node, initial_t.origin, initial_t.basis.get_euler(), initial_t.basis.get_scale())
	if _studio != null:
		_studio.visible = false
	if _preview != null:
		_preview.visible = false
	if _transcript != null:
		_transcript.visible = false
	if _orchestrator_hub != null:
		_orchestrator_hub.visible = false
	if _spatial_lab != null:
		_spatial_lab.visible = false
	if _carousel != null:
		_carousel.visible = false
	if _graph != null:
		_graph.visible = false
	if _pads != null:
		_pads.visible = false
	if _bars != null:
		_bars.visible = false
	if _orb != null:
		_animate_node(tween, _orb, Vector3(0.0, 1.56, -0.96), Vector3.ZERO, Vector3.ONE)
	# Desktop shell: saved layout only restores positions of the apps that the
	# user opens explicitly from the Menu (never forces dev panels on screen).
	if tween == null and FileAccess.file_exists(XR_LAYOUT_SAVE_PATH):
		load_xr_layout()
	call_deferred("_apply_clean_desktop_state")


func _animate_node(tween: Tween, node: Node3D, target_pos: Vector3, target_rot: Vector3, target_scale: Vector3) -> void:
	if node == null:
		return
	if tween != null:
		tween.tween_property(node, "position", target_pos, 0.45)
		tween.tween_property(node, "rotation", target_rot, 0.45)
		tween.tween_property(node, "scale", target_scale, 0.45)
	else:
		node.position = target_pos
		node.rotation = target_rot
		node.scale = target_scale


# --- Comfort, Passthrough and Space Recenter -------------------------------

## Turns the global reduced-motion preference on or off for the spatial UI.
func set_reduced_motion(enabled: bool) -> void:
	VisionOSMotionScript.reduced_motion = enabled
	_reduced_motion = enabled
	_status("Movimiento reducido: %s" % ("activado" if enabled else "desactivado"))


## True while the workspace runs with reduced motion enabled.
func get_reduced_motion() -> bool:
	return _reduced_motion


## Switches AR passthrough through the XR manager. False when unavailable.
func set_passthrough(enabled: bool) -> bool:
	var xr_mgr := _get_xr_manager()
	if xr_mgr == null:
		return false
	return xr_mgr.set_passthrough(enabled)


## Recenters the XR origin on the active camera through the XR manager.
func recenter_space() -> void:
	var xr_mgr := _get_xr_manager()
	if xr_mgr == null:
		return
	var origin := _find_xr_origin()
	var camera := _find_xr_camera()
	if origin == null or camera == null:
		return
	if not xr_mgr.has_method("reset_origin_to_camera"):
		return
	xr_mgr.call("reset_origin_to_camera", origin, camera)
	_status("Espacio XR recentrado")


## Returns the XR manager: group first, sibling node second. Null when absent.
func _get_xr_manager() -> XRManagerScript:
	if _xr_manager != null and is_instance_valid(_xr_manager):
		return _xr_manager
	if not is_inside_tree():
		return null
	var found: XRManagerScript = get_tree().get_first_node_in_group("xr_manager") as XRManagerScript
	if found == null:
		found = get_node_or_null(^"../XRManager") as XRManagerScript
	_xr_manager = found
	return _xr_manager


## First XROrigin3D found in the running scene tree.
func _find_xr_origin() -> XROrigin3D:
	if not is_inside_tree():
		return null
	var matches := get_tree().root.find_children("*", "XROrigin3D", true, false)
	if matches.is_empty():
		return null
	return matches[0] as XROrigin3D


## First XRCamera3D found in the running scene tree.
func _find_xr_camera() -> XRCamera3D:
	if not is_inside_tree():
		return null
	var matches := get_tree().root.find_children("*", "XRCamera3D", true, false)
	if matches.is_empty():
		return null
	return matches[0] as XRCamera3D


# --- Provider File Viewer, Output Preview & GPT Live Tool Dispatch ---------

func _find_code_studio_panel() -> Node:
	if _studio == null or not is_instance_valid(_studio):
		return null
	var viewport := _studio.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return null
	for child in host.get_children():
		if child.has_method("set_remote_files"):
			return child
	return null


func _find_web_preview_panel() -> Node:
	if _preview == null or not is_instance_valid(_preview):
		return null
	var viewport := _preview.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return null
	for child in host.get_children():
		if child.has_method("display_provider_preview"):
			return child
	return null


func open_provider_file_viewer(backend: String = "auto") -> void:
	if _studio != null:
		_studio.visible = true
	if _agent_bridge != null and _agent_bridge.has_method("fetch_remote_files"):
		_agent_bridge.call("fetch_remote_files", backend, "")
	_status("Visor de archivos (%s)" % backend.to_upper())


func open_provider_preview() -> void:
	if _preview != null:
		_preview.visible = true
	_status("Vista previa visible")


func _on_remote_file_requested(backend: String, file_path: String) -> void:
	if _agent_bridge != null and _agent_bridge.has_method("fetch_remote_file_content"):
		_agent_bridge.call("fetch_remote_file_content", backend, file_path)


func _on_provider_files_received(backend: String, files: Array) -> void:
	var studio_2d := _find_code_studio_panel()
	if studio_2d != null and studio_2d.has_method("set_remote_files"):
		studio_2d.call("set_remote_files", files, backend)


func _on_provider_file_content_received(backend: String, file_path: String, content: String, diff_text: String) -> void:
	if _studio != null:
		_studio.visible = true
	var studio_2d := _find_code_studio_panel()
	if studio_2d != null and studio_2d.has_method("open_remote_file"):
		studio_2d.call("open_remote_file", file_path, content, diff_text, backend)
	_status("Archivo: %s (%s)" % [file_path.get_file(), backend])


func _on_provider_preview_received(payload: Dictionary) -> void:
	var preview_2d := _find_web_preview_panel()
	if preview_2d != null and preview_2d.has_method("display_provider_preview"):
		var files_arg: Array = payload.get("files", [])
		preview_2d.call(
			"display_provider_preview",
			String(payload.get("title", "Provider Result")),
			String(payload.get("provider", "Agent")),
			String(payload.get("body", "")),
			String(payload.get("url", "")),
			files_arg
		)


func _on_bridge_task_completed_for_viewers(task: Dictionary) -> void:
	var studio_2d := _find_code_studio_panel()
	if studio_2d != null and studio_2d.has_method("append_provider_log"):
		studio_2d.call("append_provider_log", "[%s] %s · %s" % [
			String(task.get("backend_name", "Agent")),
			String(task.get("role", "")),
			String(task.get("stage", "OK")),
		])
	var ui_specs_v: Variant = task.get("spatial_ui_specs", [])
	if ui_specs_v is Array:
		for spec_item in (ui_specs_v as Array):
			if spec_item is Dictionary and not (spec_item as Dictionary).is_empty():
				render_spatial_part(spec_item)


func _on_gpt_live_tool_call(call_id: String, tool_name: String, arguments: Dictionary, transcript_panel: Node) -> void:
	var tool_result: Dictionary = {"ok": false, "tool": tool_name}
	match tool_name:
		"delegate_agent_task":
			if _agent_bridge != null:
				var backend: String = String(arguments.get("backend", "auto"))
				var role: String = String(arguments.get("role", "spatial_coder"))
				var prompt: String = String(arguments.get("prompt", ""))
				var dispatched: Dictionary = _agent_bridge.dispatch_expert_task(backend, role, prompt, _provider_revolver)
				tool_result = {
					"ok": true,
					"task_id": String(dispatched.get("id", "")),
					"backend": String(dispatched.get("backend_name", backend)),
					"model": String(dispatched.get("model", "")),
					"status": "dispatched",
				}
		"list_provider_files":
			var list_backend: String = String(arguments.get("backend", "auto"))
			var dir_arg: String = String(arguments.get("directory", ""))
			if _studio != null:
				_studio.visible = true
			if _agent_bridge != null:
				_agent_bridge.fetch_remote_files(list_backend, dir_arg)
			tool_result = {"ok": true, "backend": list_backend, "viewer_opened": true}
		"open_file_viewer":
			var f_backend: String = String(arguments.get("backend", "auto"))
			var f_path: String = String(arguments.get("file_path", ""))
			if _studio != null:
				_studio.visible = true
			if _agent_bridge != null and not f_path.is_empty():
				_agent_bridge.fetch_remote_file_content(f_backend, f_path)
			tool_result = {"ok": true, "file_path": f_path}
		"control_workspace":
			var action_str: String = String(arguments.get("action", "recenter"))
			if action_str == "recenter":
				recenter()
				tool_result = {"ok": true, "action": "recenter"}
			elif action_str == "reset_layout":
				reset_layout()
				tool_result = {"ok": true, "action": "reset_layout"}
			elif action_str == "open_preview":
				open_provider_preview()
				tool_result = {"ok": true, "action": "open_preview"}
			elif action_str == "toggle_panel":
				_on_workspace_action_requested("toggle_panel", arguments)
				tool_result = {"ok": true, "action": "toggle_panel"}
			elif action_str == "scan_room_quick":
				var scan_duration: float = -1.0
				var scan_dur_raw: Variant = arguments.get("duration_sec", -1.0)
				if scan_dur_raw is float or scan_dur_raw is int:
					scan_duration = float(scan_dur_raw)
				tool_result = start_quick_room_scan(scan_duration)
				tool_result["action"] = "scan_room_quick"
			elif action_str == "freeze_room_scan":
				tool_result = freeze_room_scan()
				tool_result["action"] = "freeze_room_scan"
			elif action_str == "inspect_environment":
				var inspect_prompt: String = String(arguments.get("query", arguments.get("prompt", "")))
				var inspect_tier: String = String(arguments.get("tier", ""))
				tool_result = inspect_environment_ai(inspect_prompt, inspect_tier)
				tool_result["action"] = "inspect_environment"
				_status("Inspección IA (%s)" % String(tool_result.get("tier", "")))
			elif action_str == "query_room_objects":
				var room_query: String = String(arguments.get("query", ""))
				tool_result = query_room_objects(room_query)
				tool_result["action"] = "query_room_objects"
				_status("Sala: %d objetos" % int(tool_result.get("count", 0)))
		"adjust_settings":
			var dedup_hit: Dictionary = _consume_voice_settings_dedup(arguments)
			if not dedup_hit.is_empty():
				tool_result = dedup_hit
			else:
				tool_result = apply_structured_settings_tool(arguments)
		"get_settings":
			var mgr_read: SpatialSettingsManagerScript = get_settings_manager()
			tool_result = {
				"ok": true,
				"summary": mgr_read.get_human_summary() if mgr_read != null else "",
				"settings": mgr_read.get_all_settings() if mgr_read != null else {},
			}
		"get_live_interaction_json":
			var doc_snap: Dictionary = get_live_interaction_json()
			var doc_rules: Dictionary = doc_snap.get("interaction_rules", {})
			tool_result = {
				"ok": not doc_snap.is_empty(),
				"document": doc_snap,
				"right_hand_gauges": doc_rules.get("right_hand_gauges", []),
				"live_json_path": SpatialSettingsManagerScript.LIVE_JSON_PATH,
			}
		"patch_live_interaction_json":
			var patch_reason: String = str(arguments.get("reason", "Ajuste GPT Live"))
			tool_result = patch_live_interaction_json(arguments, "model", patch_reason)
		"get_spatial_scene":
			var include_hidden: bool = bool(arguments.get("include_hidden", true))
			tool_result = get_spatial_scene_snapshot(include_hidden)
		"manipulate_spatial_object":
			tool_result = manipulate_spatial_object(arguments)
		"arrange_workspace":
			var arrange_mode: String = str(arguments.get("mode", "arc"))
			tool_result = arrange_spatial_workspace(arrange_mode, arguments)
		"render_spatial_part":
			var spec_input: Variant = arguments.get("spec", arguments.get("spec_json", arguments))
			tool_result = render_spatial_part(spec_input, arguments)
		"preview_file":
			var path_arg: String = str(arguments.get("path_or_url", arguments.get("file_path", "")))
			tool_result = preview_any_file(path_arg, arguments)
		"show_map":
			var map_query: String = str(arguments.get("query", ""))
			tool_result = show_spatial_map(map_query, arguments)
		"open_web_url":
			var web_url: String = str(arguments.get("url", ""))
			var web_title: String = str(arguments.get("title", ""))
			var web_html: String = str(arguments.get("html", ""))
			tool_result = open_web_url(web_url, web_title, web_html)
		"compile_openscad":
			var scad_code: String = str(arguments.get("scad_code", ""))
			var scad_title: String = str(arguments.get("title", "OpenSCAD 3D"))
			tool_result = compile_openscad_part(scad_code, scad_title)

	if transcript_panel != null and transcript_panel.has_method("get_gpt_live_client"):
		var client: Variant = transcript_panel.call("get_gpt_live_client")
		if client != null and client.has_method("send_tool_output"):
			client.call("send_tool_output", call_id, tool_result)


# --- Voice & Spatial Settings Engine Integration --------------------------

func get_settings_manager() -> SpatialSettingsManagerScript:
	var xr_mgr := _get_xr_manager()
	if xr_mgr != null and xr_mgr.has_method("get_settings_manager"):
		var mgr_var: Variant = xr_mgr.call("get_settings_manager")
		if mgr_var is SpatialSettingsManagerScript:
			return mgr_var as SpatialSettingsManagerScript
	if _fallback_settings_mgr == null:
		_fallback_settings_mgr = SpatialSettingsManagerScript.new(true)
	return _fallback_settings_mgr


func get_live_interaction_json() -> Dictionary:
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr == null:
		return {}
	return mgr.get_live_document()


func patch_live_interaction_json(patch: Variant, actor: String = "model", reason: String = "") -> Dictionary:
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr == null:
		return {"ok": false, "handled": false, "summary": "Gestor Live JSON no disponible"}
	var res: Dictionary = mgr.apply_live_json_patch(patch, true, actor, reason)
	var summary: String = str(res.get("summary", ""))
	if bool(res.get("ok", false)) and not summary.is_empty():
		_show_settings_toast(summary)
	return res


func _apply_persisted_spatial_settings_startup() -> void:
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr == null:
		return
	_connect_settings_manager_signal(mgr)
	_apply_all_spatial_settings(mgr.get_all_settings(), PackedStringArray())
	_apply_live_rules_to_panels(mgr.get_all_rules())


## Fallback wiring for the settings manager signal: XRManager already forwards
## `settings_changed` as `spatial_settings_changed`, so connect only once and
## only when that forwarding path is missing.
func _connect_settings_manager_signal(mgr: SpatialSettingsManagerScript) -> void:
	if mgr == null or not mgr.has_signal("settings_changed"):
		return
	if mgr.is_connected("settings_changed", _on_settings_manager_changed):
		return
	var xr_mgr: XRManagerScript = _get_xr_manager()
	if xr_mgr != null and xr_mgr.has_signal("spatial_settings_changed"):
		return
	mgr.connect("settings_changed", _on_settings_manager_changed)


func _on_settings_manager_changed(changed_keys: PackedStringArray, snapshot: Dictionary) -> void:
	_apply_all_spatial_settings(snapshot, changed_keys)
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr != null:
		_apply_live_rules_to_panels(mgr.get_all_rules())


func _on_xr_spatial_settings_changed(changed_keys: PackedStringArray, snapshot: Dictionary) -> void:
	_apply_all_spatial_settings(snapshot, changed_keys)
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr != null:
		_apply_live_rules_to_panels(mgr.get_all_rules())


func _on_live_json_updated(changed_keys: PackedStringArray, document: Dictionary, actor: String) -> void:
	var settings_var: Variant = document.get("settings", {})
	var rules_var: Variant = document.get("interaction_rules", {})
	if settings_var is Dictionary:
		_apply_all_spatial_settings(settings_var as Dictionary, changed_keys)
	if rules_var is Dictionary:
		_apply_live_rules_to_panels(rules_var as Dictionary)

	if actor == "live_json_file":
		_show_settings_toast("Live JSON recargado (%d)" % changed_keys.size())
	elif actor == "right_hand_gauge" and not changed_keys.is_empty():
		var mgr: SpatialSettingsManagerScript = get_settings_manager()
		var last_key: String = str(changed_keys[changed_keys.size() - 1])
		var val_text: String = mgr.format_value(last_key) if mgr != null else ""
		_status("Gauge: %s = %s" % [last_key, val_text])
		_sync_gauge_update_to_live_model(changed_keys, document)


func _on_live_connection_state_changed(connected: bool, transcript_panel: Node) -> void:
	if not connected or transcript_panel == null or not transcript_panel.has_method("get_gpt_live_client"):
		return
	var client: Variant = transcript_panel.call("get_gpt_live_client")
	if client == null or not client.has_method("get_protocol_mode_name"):
		return
	if str(client.call("get_protocol_mode_name")) != "live_sessions":
		return
	var doc: Dictionary = get_live_interaction_json()
	var profile_name: String = str(doc.get("profile_name", "balanceado"))
	var s: Dictionary = doc.get("settings", {})
	var rules_d: Dictionary = doc.get("interaction_rules", {})
	var gauges: Array = rules_d.get("right_hand_gauges", [])
	var adaptive_d: Dictionary = doc.get("adaptive_model", {})
	var hist_arr: Array = adaptive_d.get("history", [])
	if client.has_method("send_tool_output"):
		client.call("send_tool_output", "", "Estado inicial de live_interaction_profile.json (perfil=%s, cambios=%d): gauges_mano_derecha=%s; pinch_sensitivity=%.2f, grip_sensitivity=%.2f, pointer_smoothing=%.2f, direct_grab_radius_cm=%.1f, near_field_poke_cm=%.1f." % [
			profile_name,
			hist_arr.size(),
			str(gauges),
			float(s.get("pinch_sensitivity", 1.0)),
			float(s.get("grip_sensitivity", 1.0)),
			float(s.get("pointer_smoothing", 0.30)),
			float(s.get("direct_grab_radius_cm", 11.0)),
			float(s.get("near_field_poke_cm", 4.5)),
		])


func _sync_gauge_update_to_live_model(changed_keys: PackedStringArray, document: Dictionary) -> void:
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_gauge_sync_ms < 1500:
		return
	var t2d: Node = _find_transcript_2d()
	if t2d == null or not t2d.has_method("get_gpt_live_client"):
		return
	var client: Variant = t2d.call("get_gpt_live_client")
	if client == null or not client.has_method("is_live_connected") or not bool(client.call("is_live_connected")):
		return
	if not client.has_method("get_protocol_mode_name") or str(client.call("get_protocol_mode_name")) != "live_sessions":
		return
	_last_gauge_sync_ms = now_ms
	var profile_name: String = str(document.get("profile_name", "balanceado"))
	var s: Dictionary = document.get("settings", {})
	var rules_d: Dictionary = document.get("interaction_rules", {})
	var adaptive_d: Dictionary = document.get("adaptive_model", {})
	var hist_arr: Array = adaptive_d.get("history", [])
	var updates: Array[String] = []
	for k in changed_keys:
		if s.has(k):
			updates.append("%s=%s" % [k, str(s[k])])
		elif rules_d.has(k):
			updates.append("%s=%s" % [k, str(rules_d[k])])
	if client.has_method("send_tool_output") and not updates.is_empty():
		client.call("send_tool_output", "", "El usuario ajustó manualmente desde la barra de gauges de la mano derecha: %s (live_interaction_profile.json perfil=%s, cambios=%d)." % [
			", ".join(updates),
			profile_name,
			hist_arr.size(),
		])


func _apply_live_rules_to_panels(rules: Dictionary) -> void:
	if rules.is_empty():
		return
	_propagate_mesh_scan_rules(rules)
	_propagate_spatial_ai_rules(rules)
	if _quick_look != null and rules.has("openscad_sidecar_url"):
		var sidecar_s: String = str(rules.get("openscad_sidecar_url", "")).strip_edges()
		if not sidecar_s.is_empty():
			_quick_look.set_sidecar_url(sidecar_s)
	for panel_node in [_studio, _preview, _transcript, _spatial_lab, _orchestrator_hub, _sensor_lab_panel]:
		var p3d := panel_node as Node3D
		if p3d != null and is_instance_valid(p3d) and p3d.has_method("apply_interaction_rules"):
			p3d.call("apply_interaction_rules", rules)
	for det_var in _detached.values():
		var det_p3d := det_var as Node3D
		if det_p3d != null and is_instance_valid(det_p3d) and det_p3d.has_method("apply_interaction_rules"):
			det_p3d.call("apply_interaction_rules", rules)
	for rec_v in _generative_parts.values():
		if rec_v is Dictionary:
			var gn_var: Variant = (rec_v as Dictionary).get("node", null)
			if gn_var is Node3D and is_instance_valid(gn_var as Node3D) and (gn_var as Node3D).has_method("apply_interaction_rules"):
				(gn_var as Node3D).call("apply_interaction_rules", rules)


func _apply_all_spatial_settings(settings: Dictionary, changed_keys: PackedStringArray = PackedStringArray()) -> void:
	SpatialAudioScript.apply_settings(settings)

	var settings_mgr: SpatialSettingsManagerScript = get_settings_manager()
	var all_rules: Dictionary = settings_mgr.get_all_rules() if settings_mgr != null else {}
	var merged: Dictionary = all_rules.duplicate(true)
	for key in settings.keys():
		merged[key] = settings[key]
	var xr_sync: XRManagerScript = _get_xr_manager()
	if xr_sync != null and xr_sync.has_method("apply_spatial_settings"):
		xr_sync.call("apply_spatial_settings", merged)
	_propagate_mesh_scan_rules(all_rules)
	var env_rules: Node3D = _get_spatial_environment()
	if env_rules != null and env_rules.has_method("apply_spatial_ai_rules"):
		env_rules.call("apply_spatial_ai_rules", all_rules)

	if settings.has("reduced_motion"):
		var rm: bool = bool(settings.get("reduced_motion", false))
		VisionOSMotionScript.reduced_motion = rm
		_reduced_motion = rm
	if settings.has("bimanual_auto_recenter"):
		allow_bimanual_auto_recenter = bool(settings.get("bimanual_auto_recenter", false))

	for panel_node in [_studio, _preview, _transcript, _spatial_lab, _orchestrator_hub, _sensor_lab_panel]:
		var p3d := panel_node as Node3D
		if p3d != null and is_instance_valid(p3d) and p3d.has_method("apply_spatial_settings"):
			p3d.call("apply_spatial_settings", settings)
	for det_var in _detached.values():
		var det_p3d := det_var as Node3D
		if det_p3d != null and is_instance_valid(det_p3d) and det_p3d.has_method("apply_spatial_settings"):
			det_p3d.call("apply_spatial_settings", settings)
	for rec_v in _generative_parts.values():
		if rec_v is Dictionary:
			var gn_var: Variant = (rec_v as Dictionary).get("node", null)
			if gn_var is Node3D and is_instance_valid(gn_var as Node3D) and (gn_var as Node3D).has_method("apply_spatial_settings"):
				(gn_var as Node3D).call("apply_spatial_settings", settings)

	var t2d: Node = _find_transcript_2d()
	if t2d != null and t2d.has_method("get_audio_capture"):
		var ac: Variant = t2d.call("get_audio_capture")
		if ac != null and ac.has_method("apply_settings"):
			ac.call("apply_settings", settings)

	# Passthrough & Room Mesh Mode apply only when explicitly toggled so XR startup state is preserved
	if changed_keys.has("passthrough_enabled"):
		var want_pt: bool = bool(settings.get("passthrough_enabled", true))
		var xr_mgr := _get_xr_manager()
		if xr_mgr != null:
			if xr_mgr.is_session_active():
				xr_mgr.set_passthrough(want_pt)
			else:
				xr_mgr.apply_pcvr_chroma_passthrough(want_pt)

	if changed_keys.has("room_mesh_mode"):
		var mode_str: String = str(settings.get("room_mesh_mode", "occlusion"))
		var mode_idx: int = 0
		if mode_str == "wireframe":
			mode_idx = 1
		elif mode_str == "neon":
			mode_idx = 2
		_tour_apply_layout_mode(mode_idx)
		var lab_panel: Node = _find_spatial_lab_panel()
		if lab_panel != null and lab_panel.has_method("set_layout_mode_display"):
			lab_panel.call("set_layout_mode_display", mode_idx)


func _set_right_hand_gauges_ui(ui_action: String) -> void:
	var gmenu: Node3D = _get_right_gauge_menu()
	if gmenu == null:
		return
	var cam := _find_xr_camera()
	var xf := Transform3D.IDENTITY
	if cam != null:
		xf.origin = cam.global_position + cam.global_basis.x * 0.24 - cam.global_basis.z * 0.48 - cam.global_basis.y * 0.08
	match ui_action:
		"open_gauges":
			if gmenu.has_method("set_menu_open"):
				gmenu.call("set_menu_open", true, xf)
		"close_gauges":
			if gmenu.has_method("set_pinned"):
				gmenu.call("set_pinned", false)
			if gmenu.has_method("set_menu_open"):
				gmenu.call("set_menu_open", false, Transform3D.IDENTITY, true)
		"pin_gauges":
			if gmenu.has_method("set_menu_open") and not bool(gmenu.call("is_menu_open")):
				gmenu.call("set_menu_open", true, xf)
			if gmenu.has_method("set_pinned"):
				gmenu.call("set_pinned", true)
		"unpin_gauges":
			if gmenu.has_method("set_pinned"):
				gmenu.call("set_pinned", false)


func apply_voice_settings_command(utterance: String, _source: String = "voice") -> Dictionary:
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr == null:
		return {"handled": false, "changed_keys": [], "summary": ""}
	var res: Dictionary = mgr.parse_and_apply_voice_command(utterance, true)
	if not bool(res.get("handled", false)):
		return res
	var ui_action: String = str(res.get("ui_action", ""))
	if ui_action == "open_settings":
		_open_transcript_settings("xr")
	elif ui_action == "close_settings":
		_open_transcript_settings("close")
	elif ui_action in ["open_gauges", "close_gauges", "pin_gauges", "unpin_gauges"]:
		_set_right_hand_gauges_ui(ui_action)
	var summary: String = str(res.get("summary", ""))
	if not summary.is_empty():
		_show_settings_toast(summary)
	return res


func apply_structured_settings_tool(arguments: Dictionary) -> Dictionary:
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr == null:
		return {"ok": false, "handled": false, "summary": "Gestor de ajustes no disponible"}
	var res: Dictionary = mgr.apply_structured_tool_call(arguments, true)
	var summary: String = str(res.get("summary", ""))
	if bool(res.get("ok", false)) and not summary.is_empty():
		_show_settings_toast(summary)
	return res


func _on_gpt_live_user_transcript(text: String, transcript_panel: Node) -> void:
	var res: Dictionary = apply_voice_settings_command(text, "gpt_live_transcript")
	if not bool(res.get("handled", false)):
		if SpatialObjectControllerScript.looks_like_spatial_command(text):
			var sp_res: Dictionary = manipulate_spatial_object({"utterance": text})
			if bool(sp_res.get("ok", false)):
				var sp_summary: String = str(sp_res.get("summary", ""))
				if transcript_panel != null and transcript_panel.has_method("append_log") and not sp_summary.is_empty():
					transcript_panel.call("append_log", "🪄 " + sp_summary)
				if transcript_panel != null and transcript_panel.has_method("get_gpt_live_client"):
					var sp_client: Variant = transcript_panel.call("get_gpt_live_client")
					if sp_client != null and sp_client.has_method("get_protocol_mode_name") and str(sp_client.call("get_protocol_mode_name")) == "live_sessions":
						if sp_client.has_method("send_tool_output"):
							sp_client.call("send_tool_output", "", "Acción espacial ejecutada en el visor: %s." % sp_summary)
		return
	var summary: String = str(res.get("summary", ""))
	_last_voice_settings_exec = {
		"ts_ms": Time.get_ticks_msec(),
		"norm_text": SpatialSettingsManagerScript.normalize_text(text),
		"result": res,
	}
	if transcript_panel != null and transcript_panel.has_method("append_log"):
		transcript_panel.call("append_log", "🎛️ " + summary)
	if transcript_panel != null and transcript_panel.has_method("get_gpt_live_client"):
		var client: Variant = transcript_panel.call("get_gpt_live_client")
		if client != null and client.has_method("get_protocol_mode_name") and str(client.call("get_protocol_mode_name")) == "live_sessions":
			if client.has_method("send_tool_output"):
				client.call("send_tool_output", "", "Ajuste aplicado en el visor: %s. Confírmale brevemente al usuario el valor actual." % summary)


func _consume_voice_settings_dedup(arguments: Dictionary) -> Dictionary:
	if _last_voice_settings_exec.is_empty():
		return {}
	var age_ms: int = Time.get_ticks_msec() - int(_last_voice_settings_exec.get("ts_ms", -999999))
	if age_ms < 0 or age_ms > 4000:
		_last_voice_settings_exec.clear()
		return {}
	var prev_res: Dictionary = _last_voice_settings_exec.get("result", {})
	var prev_norm: String = str(_last_voice_settings_exec.get("norm_text", ""))
	var cmd_norm: String = SpatialSettingsManagerScript.normalize_text(str(arguments.get("command", "")))
	var setting_arg: String = str(arguments.get("setting", ""))
	var preset_arg: String = str(arguments.get("preset", ""))
	var changed_keys: Array = prev_res.get("changed_keys", [])
	var matched: bool = false
	if not cmd_norm.is_empty() and (cmd_norm == prev_norm or prev_norm.contains(cmd_norm) or cmd_norm.contains(prev_norm)):
		matched = true
	elif not setting_arg.is_empty() and (changed_keys.has(setting_arg) or (setting_arg == "all_sensitivity" and (changed_keys.has("pinch_sensitivity") or changed_keys.has("grip_sensitivity")))):
		matched = true
	elif not preset_arg.is_empty() and preset_arg == str(prev_res.get("preset", "")):
		matched = true
	if not matched:
		return {}
	_last_voice_settings_exec.clear()
	return prev_res


func _find_transcript_2d() -> Node:
	if _transcript == null or not is_instance_valid(_transcript):
		return null
	var viewport := _transcript.get_node_or_null("PanelViewport") as SubViewport
	if viewport == null:
		return null
	var host := viewport.get_node_or_null("Content")
	if host == null:
		return null
	for child in host.get_children():
		if child.has_method("show_settings"):
			return child
	return null


func _show_settings_toast(message: String) -> void:
	_status(message)
	if _bars != null and _bars.has_method("show_status_toast"):
		_bars.call("show_status_toast", message, 4.0)
