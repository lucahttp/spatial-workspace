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

const XR_LAYOUT_SAVE_PATH := "user://workspace_layout_xr.json"

## Seconds between two steps of the full demo showcase.
const DEMO_TOUR_STEP_DELAY := 1.8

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

	call_deferred("_apply_persisted_spatial_settings_startup")

	if _orb != null and _orb.has_signal("voice_trigger_requested"):
		_orb.voice_trigger_requested.connect(_on_controller_voice_pressed)

	_connect_studio_content.call_deferred()
	_connect_transcript_content.call_deferred()
	_connect_orchestrator_hub_content.call_deferred()
	_connect_palm_menu.call_deferred()
	_connect_right_hand_gauge_menu.call_deferred()

	_setup_orchestrator_services()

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
	_status("Modelo Live configurado: %s (%s) con voz %s" % [provider_name, model_name, voice_id])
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
						_status("Voz: Sesión GPT Live / Orbe activada")
						return
					if child.has_method("get_orchestrator"):
						var orch: Object = child.get_orchestrator()
						if orch != null:
							orch.trigger_start_button()
							_status("Voz: Activado vía mando / dock")


func _on_studio_closed() -> void:
	if _studio != null:
		_studio.visible = false
	_status("Estudio de código cerrado")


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
	_status("Tarjeta %s anclada" % title)


func _on_add_card_requested() -> void:
	add_reference_card("Nueva Fuente", "NUEVO", "Anclada desde el boton + del carrusel.")


## Handles code execution triggered from wZed CodeStudio.
func _on_run_requested(file_name: String) -> void:
	_status("Ejecutando %s..." % file_name)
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
	_status("Tarjeta seleccionada: %s" % title)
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
	_status("Fuente del mapa: %s" % title)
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
	_status("Archivado: %s -> Tejiendo mapa" % card_data.get("title", ""))


func _on_card_discarded(card_data: Dictionary) -> void:
	_status("Descartado a la basura: %s" % card_data.get("title", ""))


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


func _on_passthrough_changed(mode: int) -> void:
	if mode != 0:
		_status("Modo XR: VR Espacio")
		return
	var backend := ""
	var chroma_hex := ""
	if _xr_manager != null:
		if _xr_manager.has_method("get_passthrough_backend"):
			backend = String(_xr_manager.call("get_passthrough_backend"))
		if _xr_manager.has_method("get_pcvr_chroma_hex"):
			chroma_hex = String(_xr_manager.call("get_pcvr_chroma_hex"))
	if backend == "pcvr_chroma":
		_status("Modo XR: MR Passthrough (PCVR Chroma %s · F8 color)" % chroma_hex)
	elif not backend.is_empty() and backend != "off":
		_status("Modo XR: MR Passthrough (%s)" % backend)
	else:
		_status("Modo XR cambiado: MR Passthrough")


func _on_settings_pressed() -> void:
	SpatialAudioScript.play_click(get_tree())
	_status("Ajustes: Configuración de Manos, XR y Voz")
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
	_status("Workspace recentrado frente a tu vista")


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
	if _spatial_lab != null:
		_spatial_lab.visible = true
	if _orb != null:
		_orb.position = Vector3(0.0, 1.86, -1.08)
		_orb.rotation = Vector3.ZERO
		_orb.scale = Vector3.ONE
	SpatialAudioScript.play_chime(get_tree())


func _process(delta: float) -> void:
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
	_show_settings_toast("📌 Gauges mano derecha fijados en el espacio" if pinned else "✋ Gauges vinculados de nuevo a la palma derecha")


func _on_right_gauge_preset_cycled(preset_name: String) -> void:
	_show_settings_toast("🎯 Preset (mano derecha): %s" % preset_name.capitalize())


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
		_status("Gesto bimanual: Espacio recentrado")


func _on_panel_focused(active_panel: Node3D) -> void:
	for panel_node in _xr_layout_panels().values():
		var p3d := panel_node as Node3D
		if p3d != null and p3d.visible and p3d.has_method("set_focus_dim"):
			p3d.call("set_focus_dim", p3d != active_panel)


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
	_status("PCVR MR Chroma: %s (%s)" % [preset, _xr_manager.get_pcvr_chroma_hex()])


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
	SpatialAudioScript.play_chime(get_tree(), note.global_position)
	return note


## Removes every spatial note spawned by the workspace.
func clear_spatial_notes() -> void:
	for note in _spatial_notes:
		if is_instance_valid(note):
			note.queue_free()
	_spatial_notes.clear()


## Runs the full demo showcase: demo mode, room refinement, the three layout
## visual modes, NIM analysis, PLY export, a spatial note and back to normal.
func run_full_demo_showcase() -> void:
	if _demo_tour_running:
		_status("Demo Tour ya está en marcha")
		return
	if not is_inside_tree() or _demo_tour_timer == null:
		return
	if _spatial_lab != null and is_instance_valid(_spatial_lab):
		_spatial_lab.visible = true
	_demo_tour_running = true
	_demo_tour_step = 0
	_demo_tour_timer.start()
	_status("Demo Tour: 8 pasos en marcha (F9)")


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
		_status("Demo Tour completado · %d/%d capacidades probadas" % [counts.x, counts.y])
	else:
		_status("Demo Tour completado")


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
			_status("Showcase 1/7 · Free Tier Revolver + Room Twin Demo activos")
		1:
			trigger_voice_demo_command("Hey Buddy, simula un limite 429 en el free revolver")
			_status("Showcase 2/7 · HTTP 429 Failover automático -> Cost Telemetry 3D")
		2:
			if _agent_bridge != null:
				_agent_bridge.dispatch_expert_task("opencode", "spatial_coder", "Optimizar SpatialPanel3D & OpenXR shaders", _provider_revolver)
			_status("Showcase 3/7 · OpenCode Coder Expert -> PR Board 3D")
		3:
			if _agent_bridge != null:
				_agent_bridge.dispatch_expert_task("t3code", "mcp_researcher", "Mapear MCP Apps y Spatial Artifacts 3D", _provider_revolver)
			_status("Showcase 4/7 · T3Code Research Expert -> Grafo + Carrusel")
		4:
			if _agent_bridge != null:
				_agent_bridge.dispatch_expert_task("orca", "scene_architect", "Construir Room Twin 3D con SpatialLM", _provider_revolver)
			spawn_spatial_note("MCP Spatial Artifact + Nota 3D activos", Color("#e0f2fe"))
			_status("Showcase 5/7 · Orca Scene Architect -> Room Twin 3D + Nota")
		5:
			if _agent_bridge != null:
				_agent_bridge.dispatch_expert_task("orca", "cost_analyst", "Verificar ahorro Free Tier & Budget Cap", _provider_revolver)
			_status("Showcase 6/7 · Cost Control Audit ($0.00 tier gratuito)")
		6:
			_showcase_running = false
			if _showcase_timer != null:
				_showcase_timer.stop()
			if _mcp_registry != null:
				_status("Showcase 7/7 completado · %d Spatial Artifacts 3D activos" % _mcp_registry.get_artifacts_count())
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
	_status("Demo Tour 1/8 · Modo Demo activado")


## Step 2: asks the environment for a refined room layout (SpatialLM).
func _tour_step_refinement() -> void:
	var env := _find_spatial_environment()
	if env == null:
		_status("Demo Tour 2/8 · SpatialEnvironment no disponible")
		return
	if env.has_method("trigger_demo_room_refinement"):
		env.call("trigger_demo_room_refinement")
		_tour_mark_capability("Layout")
		_status("Demo Tour 2/8 · Refinado de layout (SpatialLM)")
		return
	_status("Demo Tour 2/8 · Refinado de layout no disponible")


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
	_status("Demo Tour · Layout visual: %s" % label)


## Step 5: runs the NIM VLM analysis of the current view.
func _tour_step_nim() -> void:
	var env := _find_spatial_environment()
	if env == null:
		_status("Demo Tour 5/8 · NIM VLM no disponible")
		return
	if env.has_method("trigger_demo_nim_analysis"):
		env.call("trigger_demo_nim_analysis")
		_tour_mark_capability("NIM")
		_status("Demo Tour 5/8 · NIM VLM analizando la vista")
		return
	_status("Demo Tour 5/8 · NIM VLM no disponible")


## Step 6: exports the local room mesh as PLY.
func _tour_step_ply() -> void:
	var env := _find_spatial_environment()
	if env == null or not env.has_method("export_local_room_ply"):
		_status("Demo Tour 6/8 · Export PLY no disponible")
		return
	var result: Dictionary = env.call("export_local_room_ply", "room_scan.ply")
	if bool(result.get("ok", false)):
		_tour_mark_capability("PLY")
		_status("Demo Tour 6/8 · PLY exportado (%d bytes)" % int(result.get("bytes", 0)))
	else:
		_status("Demo Tour 6/8 · PLY: %s" % String(result.get("error", "sin mesh local")))


## Step 7: anchors a spatial note in the room.
func _tour_step_note() -> void:
	var note := spawn_spatial_note()
	if note == null:
		_status("Demo Tour 7/8 · No se pudo crear la nota 3D")
		return
	_tour_mark_capability("Nota3D")
	_status("Demo Tour 7/8 · Nota 3D anclada en el espacio")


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
			_status("Layout: MR/XR/VR 6DoF Espacial")
		DeviceProfile.DESKTOP:
			_apply_desktop_layout(tween)
			_status("Layout: Desktop Widescreen 3 Paneles")
		DeviceProfile.TABLET:
			_apply_tablet_layout(tween)
			_status("Layout: Tablet Foco Adaptativo")
		DeviceProfile.MOBILE:
			_apply_mobile_layout(tween)
			_status("Layout: Mobile Vertical Compacto")
		DeviceProfile.TV:
			_apply_tv_layout(tween)
			_status("Layout: TV Panorámica 10-Foot 4K")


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
		_transcript.visible = true
	if _orchestrator_hub != null:
		_orchestrator_hub.visible = true
	if _spatial_lab != null:
		_spatial_lab.visible = true
	if _orb != null:
		_animate_node(tween, _orb, Vector3(0.0, 1.86, -1.08), Vector3.ZERO, Vector3.ONE)
	if tween == null and FileAccess.file_exists(XR_LAYOUT_SAVE_PATH):
		load_xr_layout()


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
	_status("Visor de Archivos abierto (%s)" % backend.to_upper())


func open_provider_preview() -> void:
	if _preview != null:
		_preview.visible = true
	_status("Preview de proveedor visible")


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
	_status("Archivo abierto (%s): %s" % [backend, file_path.get_file()])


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
		_show_settings_toast("🎛️ " + summary)
	return res


func _apply_persisted_spatial_settings_startup() -> void:
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr == null:
		return
	_apply_all_spatial_settings(mgr.get_all_settings(), PackedStringArray())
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
		_show_settings_toast("📄 Perfil Live JSON recargado (%d cambios)" % changed_keys.size())
	elif actor == "right_hand_gauge" and not changed_keys.is_empty():
		var mgr: SpatialSettingsManagerScript = get_settings_manager()
		var last_key: String = str(changed_keys[changed_keys.size() - 1])
		var val_text: String = mgr.format_value(last_key) if mgr != null else ""
		_status("✋ Gauge derecha: %s = %s" % [last_key, val_text])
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
	for panel_node in [_studio, _preview, _transcript, _spatial_lab, _orchestrator_hub]:
		var p3d := panel_node as Node3D
		if p3d != null and is_instance_valid(p3d) and p3d.has_method("apply_interaction_rules"):
			p3d.call("apply_interaction_rules", rules)
	for det_var in _detached.values():
		var det_p3d := det_var as Node3D
		if det_p3d != null and is_instance_valid(det_p3d) and det_p3d.has_method("apply_interaction_rules"):
			det_p3d.call("apply_interaction_rules", rules)


func _apply_all_spatial_settings(settings: Dictionary, changed_keys: PackedStringArray = PackedStringArray()) -> void:
	SpatialAudioScript.apply_settings(settings)

	if settings.has("reduced_motion"):
		var rm: bool = bool(settings.get("reduced_motion", false))
		VisionOSMotionScript.reduced_motion = rm
		_reduced_motion = rm
	if settings.has("bimanual_auto_recenter"):
		allow_bimanual_auto_recenter = bool(settings.get("bimanual_auto_recenter", false))

	for panel_node in [_studio, _preview, _transcript, _spatial_lab, _orchestrator_hub]:
		var p3d := panel_node as Node3D
		if p3d != null and is_instance_valid(p3d) and p3d.has_method("apply_spatial_settings"):
			p3d.call("apply_spatial_settings", settings)
	for det_var in _detached.values():
		var det_p3d := det_var as Node3D
		if det_p3d != null and is_instance_valid(det_p3d) and det_p3d.has_method("apply_spatial_settings"):
			det_p3d.call("apply_spatial_settings", settings)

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
		_show_settings_toast("🎛️ " + summary)
	return res


func apply_structured_settings_tool(arguments: Dictionary) -> Dictionary:
	var mgr: SpatialSettingsManagerScript = get_settings_manager()
	if mgr == null:
		return {"ok": false, "handled": false, "summary": "Gestor de ajustes no disponible"}
	var res: Dictionary = mgr.apply_structured_tool_call(arguments, true)
	var summary: String = str(res.get("summary", ""))
	if bool(res.get("ok", false)) and not summary.is_empty():
		_show_settings_toast("🎛️ " + summary)
	return res


func _on_gpt_live_user_transcript(text: String, transcript_panel: Node) -> void:
	var res: Dictionary = apply_voice_settings_command(text, "gpt_live_transcript")
	if not bool(res.get("handled", false)):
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
