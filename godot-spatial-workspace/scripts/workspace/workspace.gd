extends Node
## Workspace coordinator: owns the spatial panels and the rules that connect
## them (dock / undock, add card, passthrough mode).
##
## The Core never talks to a runtime directly: everything goes through the
## XR manager. This node wires the spatial panels, carousel, orb, idea graph,
## pads and system bars.

signal status_changed(status: String)

## Human-readable build stamp printed at startup and exposed by telemetry so
## on-device tests can prove which APK is actually running (stale processes
## after install were masking fixes during PICO testing).
const BUILD_ID := "2026-12-23-perf-hotpaths"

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
const SpatialVisibilityCullerScript := preload("res://scripts/workspace/spatial_visibility_culler.gd")
const SpatialObjectControllerScript := preload("res://scripts/workspace/spatial_object_controller.gd")
const SpatialVolume3DScript := preload("res://scripts/ui/spatial_volume_3d.gd")
const RuntimeMeshLoaderScript := preload("res://scripts/ui/runtime_mesh_loader.gd")
const SpatialMapDioramaScript := preload("res://scripts/ui/spatial_map_diorama.gd")
const SpatialQuickLookScript := preload("res://scripts/ui/spatial_quick_look.gd")
const SpatialWebPanel3DScript := preload("res://scripts/ui/spatial_web_panel_3d.gd")
const SpatialUiParserScript := preload("res://scripts/ui/spatial_ui_parser.gd")
const SpatialUiRenderer2DScript := preload("res://scripts/ui/spatial_ui_renderer_2d.gd")
const SpatialVolumeRenderer3DScript := preload("res://scripts/ui/spatial_volume_renderer_3d.gd")
const SENSOR_LAB_SCRIPT_PATH := "res://scripts/ui/sensor_lab_panel_3d.gd"
const WorkspaceLayoutScript := preload("res://scripts/workspace/workspace_layout.gd")
const WorkspaceGenerativeHostScript := preload("res://scripts/workspace/workspace_generative_host.gd")
const WorkspaceVoiceToolsScript := preload("res://scripts/workspace/workspace_voice_tools.gd")
const WorkspaceDemoDirectorScript := preload("res://scripts/workspace/workspace_demo_director.gd")
const AppRegistryScript := preload("res://scripts/workspace/app_registry.gd")
const LauncherVolumeScript := preload("res://scripts/workspace/launcher_volume.gd")
const SpaceControllerScript := preload("res://scripts/workspace/space_controller.gd")
const WorkspaceAgentRuntimeScript := preload("res://scripts/workspace/workspace_agent_runtime.gd")
const SpatialProjectWorkspaceScript := preload("res://scripts/projects/project_workspace.gd")
const ProjectSessionScript := preload("res://scripts/projects/spatial_project_session.gd")
const OrbIntentParserScript := preload("res://scripts/workspace/orb_intent_parser.gd")
const OrbProposalCardScript := preload("res://scripts/workspace/orb_proposal_card.gd")
const OrbResultCardScript := preload("res://scripts/workspace/orb_result_card.gd")
const PicoCaptionCardScript := preload("res://scripts/ui/pico_caption_card.gd")
const Procedural3DBuilderScript := preload("res://scripts/ui/procedural_3d_builder.gd")
const PicoCapabilityProviderScript := preload("res://scripts/xr/pico_capability_provider.gd")
const MRSafeguardControllerScript := preload("res://scripts/ui/mr_safeguard_controller.gd")
const MRSafeguardVisualApplierScript := preload("res://scripts/ui/mr_safeguard_visual_applier.gd")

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

## Perf hot paths (WP-F): non-critical per-frame work is polled on a cadence
## instead of every rendered frame. Direct helper calls stay immediate.
const LAUNCHER_POLL_INTERVAL := 0.25
const POINTER_SAMPLE_INTERVAL := 0.033
var _launcher_poll_accum: float = LAUNCHER_POLL_INTERVAL
var _pointer_sample_accum: float = POINTER_SAMPLE_INTERVAL
var _cached_xr_camera: XRCamera3D = null

var _generative_host: Node3D = null
var _visibility_culler: Node3D = null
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
var _gesture_lab_window: Node3D = null
var _layout_helper: WorkspaceLayoutScript = WorkspaceLayoutScript.new()
var _gen_helper: WorkspaceGenerativeHostScript = WorkspaceGenerativeHostScript.new()
var _voice_helper: WorkspaceVoiceToolsScript = WorkspaceVoiceToolsScript.new()
var _demo_helper: WorkspaceDemoDirectorScript = WorkspaceDemoDirectorScript.new()
var _agent_runtime: WorkspaceAgentRuntimeScript = null
var _project_workspace: Node3D = null
var _project_autoload_done: bool = false
var _session: RefCounted = null
var _proposal_card: Node3D = null
var _result_card: Node3D = null
var _caption_card: Node3D = null
var _last_proposal_result: Dictionary = {}
var _project_signal_events: Dictionary = {"loaded": 0, "closed": 0, "barrio": 0, "local": 0, "focused": 0}
var _capabilities: RefCounted = null
var _mr_safeguard: RefCounted = null
var _mr_origin_initialized: bool = false
var _mr_last_translucent: bool = false
var _mr_last_applied_alpha: float = -1.0

enum DeviceProfile {
	MR_XR_VR = 0,
	DESKTOP = 1,
	TABLET = 2,
	MOBILE = 3,
	TV = 4,
}

var current_profile: int = -1


func _ready() -> void:
	print("SPATIAL_BUILD: %s" % BUILD_ID)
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
	_session = ProjectSessionScript.new()
	if _session != null and _session.has_signal("proposal_changed"):
		_session.connect("proposal_changed", _on_session_proposal_changed)
	_capabilities = PicoCapabilityProviderScript.new()
	if _capabilities != null:
		_capabilities.call("detect_profile", {
			"runtime_name": "pico" if OS.get_name() == "Android" else "desktop",
			"os_version": OS.get_version(),
		})
	_mr_safeguard = MRSafeguardControllerScript.new()
	if _mr_safeguard != null:
		_mr_safeguard.call("reset", Vector3.ZERO)
	call_deferred("_ensure_proposal_card")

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
		if xr_mgr.has_signal("hand_template_pose_changed") and not xr_mgr.is_connected("hand_template_pose_changed", _on_xr_hand_template_pose_changed):
			xr_mgr.connect("hand_template_pose_changed", _on_xr_hand_template_pose_changed)
		if xr_mgr.has_signal("hand_body_pose_event") and not xr_mgr.is_connected("hand_body_pose_event", _on_xr_hand_body_pose_event):
			xr_mgr.connect("hand_body_pose_event", _on_xr_hand_body_pose_event)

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
	_setup_visibility_culler()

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

func _workspace_spatial_parent() -> Node:
	if _orb != null and is_instance_valid(_orb) and _orb.get_parent() != null:
		return _orb.get_parent()
	var origin := _find_xr_origin()
	if origin != null:
		var ws_node := origin.get_node_or_null("Workspace")
		if ws_node != null:
			return ws_node
		return origin
	return self


func _setup_desktop_shell() -> void:
	if _space == null:
		_space = SpaceControllerScript.new()
		_space.name = "SpaceController"
		add_child(_space)
		_space.setup(self, _xr_manager)
	var spatial_parent: Node = _workspace_spatial_parent()
	if _launcher == null:
		_launcher = LauncherVolumeScript.new()
		_launcher.name = "LauncherVolume"
		spatial_parent.add_child(_launcher)
		if _launcher.has_signal("entry_activated"):
			_launcher.connect("entry_activated", _on_launcher_entry_activated)
		if _launcher.has_signal("advanced_toggled"):
			_launcher.connect("advanced_toggled", _on_launcher_advanced_toggled)
		if _launcher.has_signal("close_requested"):
			_launcher.connect("close_requested", _on_launcher_close_requested)
		_launcher.position = Vector3(0.0, 1.24, -1.18)
	if _help_window == null:
		_build_help_window()
	if _agent_runtime == null:
		_agent_runtime = WorkspaceAgentRuntimeScript.new()
		_agent_runtime.name = "WorkspaceAgentRuntime"
		add_child(_agent_runtime)
		_agent_runtime.setup(self)
	call_deferred("_apply_clean_desktop_state")
	call_deferred("_maybe_autoload_default_project")


func _maybe_autoload_default_project() -> void:
	if _project_autoload_done:
		return
	_project_autoload_done = true
	if DisplayServer.get_name() == "headless":
		return
	if OS.get_environment("SPATIAL_NO_PROJECT_AUTOLOAD") == "1":
		return
	if _project_workspace != null and is_instance_valid(_project_workspace) and bool(_project_workspace.call("is_loaded")):
		return
	open_project("caba-locales")


func _on_launcher_advanced_toggled(_show_adv: bool) -> void:
	_launcher_signature = ""
	_refresh_launcher_entries()


func _build_help_window() -> void:
	_help_window = PANEL_SCENE.instantiate() as Node3D
	if _help_window == null:
		return
	_tag_visibility_target(_help_window)
	_help_window.name = "HelpWindow"
	_help_window.visible = false
	if _help_window.get("panel_size") != null:
		_help_window.set("panel_size", Vector2(0.78, 0.5))
	_workspace_spatial_parent().add_child(_help_window)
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
	body.text = "Manos\nSeñalá con el índice, con el resto de los dedos cerrado, para activar el puntero.\nPinchá pulgar e índice para hacer clic.\nAgarrá una ventana desde su barra inferior para moverla.\nCon dos manos, escalá y rotá.\n\nControles PICO\nTrigger: hacer clic. Grip: mover. A o X: voz.\n\nMenú\nAbrí apps, enfocá ventanas abiertas o volvé a Mostrar escritorio."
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
		_orb.position = Vector3(0.0, 1.66, -1.06)
		_orb.rotation = Vector3.ZERO
		_orb.scale = Vector3.ONE
	if _launcher != null:
		_launcher.visible = false
		_launcher.position = Vector3(0.0, 1.24, -1.18)
		_launcher.rotation = Vector3.ZERO
		_launcher.scale = Vector3.ONE
	_launcher_signature = ""
	_refresh_launcher_entries()
	if _agent_runtime != null:
		_agent_runtime.sync_left_palm_menu_state()


func show_desktop() -> void:
	var previously_visible: Array[WeakRef] = []
	for node in [_studio, _preview, _carousel, _graph, _pads, _transcript, _spatial_lab, _orchestrator_hub, _help_window]:
		if node != null and node is Node3D:
			var n3: Node3D = node as Node3D
			if n3.visible:
				previously_visible.append(weakref(n3))
			n3.visible = false
	if _sensor_lab_panel != null and is_instance_valid(_sensor_lab_panel):
		if _sensor_lab_panel.visible:
			previously_visible.append(weakref(_sensor_lab_panel))
		_sensor_lab_panel.visible = false
	if _gesture_lab_window != null and is_instance_valid(_gesture_lab_window):
		if _gesture_lab_window.visible:
			previously_visible.append(weakref(_gesture_lab_window))
		_gesture_lab_window.visible = false
	if _project_workspace != null and is_instance_valid(_project_workspace):
		if (_project_workspace as Node3D).visible:
			previously_visible.append(weakref(_project_workspace))
		(_project_workspace as Node3D).visible = false
	for note in _spatial_notes:
		if note != null and is_instance_valid(note) and note is Node3D:
			var nn: Node3D = note as Node3D
			if nn.visible:
				previously_visible.append(weakref(nn))
			nn.visible = false
	for rec_v in _generative_parts.values():
		if rec_v is Dictionary:
			var gn_v: Variant = (rec_v as Dictionary).get("node", null)
			if gn_v is Node3D and is_instance_valid(gn_v as Node3D):
				var gn: Node3D = gn_v as Node3D
				if gn.visible:
					previously_visible.append(weakref(gn))
				gn.visible = false
	if _agent_runtime != null:
		for mw: Node3D in _agent_runtime.get_managed_windows():
			if mw != null and is_instance_valid(mw) and mw.visible:
				previously_visible.append(weakref(mw))
		_agent_runtime.hide_all_managed_windows()
		if not previously_visible.is_empty():
			_agent_runtime.record_action("hand", "Mostrar escritorio", func() -> void:
				for r: WeakRef in previously_visible:
					var obj: Variant = r.get_ref()
					if obj is Node3D and is_instance_valid(obj):
						(obj as Node3D).visible = true
			, func() -> void:
				for r: WeakRef in previously_visible:
					var obj: Variant = r.get_ref()
					if obj is Node3D and is_instance_valid(obj):
						(obj as Node3D).visible = false
			)
	if _launcher != null:
		_launcher.visible = false
	_launcher_signature = ""
	_refresh_launcher_entries()
	if _agent_runtime != null:
		_agent_runtime.sync_left_palm_menu_state()
	_status("Escritorio limpio")


func toggle_launcher() -> void:
	if _launcher == null:
		return
	_launcher.visible = not _launcher.visible
	if _launcher.visible:
		_place_node_in_front(_launcher, true, -0.08, 1.12)
		_launcher_signature = ""
		_refresh_launcher_entries()
	if _agent_runtime != null:
		_agent_runtime.sync_left_palm_menu_state()
	_status("Menú %s" % ("abierto" if _launcher.visible else "cerrado"))


func _on_launcher_close_requested() -> void:
	if _launcher != null:
		_launcher.visible = false
	if _agent_runtime != null:
		_agent_runtime.sync_left_palm_menu_state()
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
			# Route through open_app("scan") so the scan demo always switches
			# occlusion -> wireframe and opens Spatial Lab before scanning.
			open_app("scan")
		_:
			open_app(id)
	_launcher_signature = ""
	_refresh_launcher_entries()


func get_build_id() -> String:
	return BUILD_ID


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
		"gestures":
			return _ensure_gesture_lab_window()
		"code":
			return _studio
	return null


func _is_app_open(app_id: String) -> bool:
	if _agent_runtime != null and _agent_runtime.is_managed_app_open(app_id):
		return true
	match app_id:
		"caba_locales":
			return _project_workspace != null and is_instance_valid(_project_workspace) and bool(_project_workspace.call("is_loaded"))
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
		"sensors":
			# Never instantiate the lazy Sensor Lab just to poll launcher state.
			return _sensor_lab_panel != null and is_instance_valid(_sensor_lab_panel) and _sensor_lab_panel.visible
	var node: Node3D = _app_node(app_id)
	return node != null and is_instance_valid(node) and node.visible


func _refresh_launcher_entries() -> void:
	if _launcher == null or not is_instance_valid(_launcher) or not _launcher.has_method("set_entries"):
		return
	var show_adv: bool = bool(_launcher.call("is_show_advanced")) if _launcher.has_method("is_show_advanced") else false
	var entries: Array = AppRegistryScript.get_launcher_entries(show_adv)
	var is_shared: bool = _space == null or _space.is_shared_space()
	if _launcher.has_method("set_space_mode_label"):
		_launcher.call("set_space_mode_label", "Realidad mixta" if is_shared else "Realidad virtual")
	var sig_parts: Array[String] = []
	for entry_v in entries:
		var entry: Dictionary = entry_v as Dictionary
		var app_id: String = String(entry.get("id", ""))
		if app_id == "space_mode":
			entry["title"] = "Espacio: MR" if is_shared else "Espacio: VR"
			entry["open"] = not is_shared
		else:
			var is_open: bool = _is_app_open(app_id)
			entry["open"] = is_open
		if bool(entry.get("open", false)):
			sig_parts.append(app_id)
	var sig: String = "v3:%s:%s:%d:%s" % [str(show_adv), str(is_shared), entries.size(), ",".join(sig_parts)]
	if sig == _launcher_signature:
		return
	_launcher_signature = sig
	_launcher.call("set_entries", entries)


## Polled on a cadence: computing the launcher signature walks every app entry
## (and can lazily build app nodes), which is far too costly for every frame.
## A direct call with no argument still runs one immediate poll.
func _update_launcher_if_needed(delta: float = LAUNCHER_POLL_INTERVAL) -> void:
	if _launcher == null or not is_instance_valid(_launcher):
		return
	if not _launcher.is_visible_in_tree():
		# Re-poll immediately once the launcher is visible again.
		_launcher_poll_accum = LAUNCHER_POLL_INTERVAL
		return
	_launcher_poll_accum += delta
	if _launcher_poll_accum < LAUNCHER_POLL_INTERVAL:
		return
	_launcher_poll_accum = 0.0
	var show_adv: bool = bool(_launcher.call("is_show_advanced")) if _launcher.has_method("is_show_advanced") else false
	var is_shared: bool = _space == null or _space.is_shared_space()
	var parts: Array[String] = []
	var apps: Array = AppRegistryScript.get_launcher_entries(show_adv)
	for app_v in apps:
		var app_id: String = String((app_v as Dictionary).get("id", ""))
		var is_open: bool = (not is_shared) if app_id == "space_mode" else _is_app_open(app_id)
		if is_open:
			parts.append(app_id)
	var sig: String = "v3:%s:%s:%d:%s" % [str(show_adv), str(is_shared), apps.size(), ",".join(parts)]
	if sig != _launcher_signature:
		_refresh_launcher_entries()


func _place_node_in_front(node: Node3D, is_volume: bool, y_offset: float = 0.04, dist_override: float = -1.0) -> void:
	if node == null or not is_instance_valid(node):
		return
	var cam: Camera3D = _active_spatial_camera()
	var origin := Vector3(0.0, 1.55, 0.0)
	var fwd := Vector3(0.0, 0.0, -1.0)
	if cam != null:
		var cam_pos: Vector3 = cam.global_position
		if cam_pos.length_squared() > 0.01:
			origin = cam_pos
		fwd = -cam.global_basis.z
		fwd.y = 0.0
		if fwd.length_squared() > 0.0001:
			fwd = fwd.normalized()
	var dist: float = dist_override if dist_override > 0.0 else (1.08 if is_volume else 1.26)
	var target: Vector3 = origin + fwd * dist
	target.y = clampf(origin.y + y_offset, 0.75, 2.2)
	node.global_position = target
	var to_user: Vector3 = origin - target
	to_user.y = 0.0
	if to_user.length_squared() > 0.0001:
		node.rotation.y = atan2(to_user.x, to_user.z)


func open_app(app_id: String) -> void:
	if _agent_runtime != null and _agent_runtime.handle_open_app(app_id, {}, "hand"):
		_status("App: %s" % app_id)
		_launcher_signature = ""
		_refresh_launcher_entries()
		return
	match app_id:
		"caba_locales":
			open_project("caba-locales")
		"notes":
			var note := spawn_spatial_note()
			if note != null:
				_place_node_in_front(note, false, 0.08, 1.05)
				if _agent_runtime != null:
					_agent_runtime.record_visibility_toggle(note, false, true, "hand", "Nueva nota")
		"settings":
			if _transcript != null:
				var was_vis_s: bool = _transcript.visible
				_transcript.visible = true
				_place_node_in_front(_transcript, false, 0.06, 1.24)
				if _agent_runtime != null:
					_agent_runtime.record_visibility_toggle(_transcript, was_vis_s, true, "hand", "Abrir Ajustes")
			_open_transcript_settings("xr")
		"voice":
			if _transcript != null:
				var was_vis_v: bool = _transcript.visible
				_transcript.visible = true
				_place_node_in_front(_transcript, false, 0.06, 1.24)
				if _agent_runtime != null:
					_agent_runtime.record_visibility_toggle(_transcript, was_vis_v, true, "hand", "Abrir Voz")
		"scan":
			if _spatial_lab != null:
				_spatial_lab.visible = true
				_place_node_in_front(_spatial_lab, false, 0.06, 1.24)
			var scan_mesh: Node3D = _get_pico_mesh_manager()
			if scan_mesh != null and scan_mesh.has_method("set_visual_mode") \
					and scan_mesh.has_method("get_visual_mode") \
					and int(scan_mesh.call("get_visual_mode")) == 0:
				# The scan demo opens with wireframe so live mesh blocks are
				# immediately visible; occlusion stays the default elsewhere.
				scan_mesh.call("set_visual_mode", 3)
			start_quick_room_scan()
		"sensors":
			toggle_sensor_lab()
		"map":
			var map_node: Node3D = null
			for rec_v in _generative_parts.values():
				if rec_v is Dictionary and String((rec_v as Dictionary).get("kind", "")) == "volume":
					var n_v: Variant = (rec_v as Dictionary).get("node", null)
					if n_v is Node3D and is_instance_valid(n_v as Node3D):
						map_node = n_v as Node3D
						break
			if map_node == null:
				show_spatial_map("", {"title": "Mapa 3D"})
			else:
				map_node.visible = true
				_place_node_in_front(map_node, true, 0.04, 1.08)
		"generate":
			var has_gen := false
			for rec_v in _generative_parts.values():
				if rec_v is Dictionary and String((rec_v as Dictionary).get("kind", "")) == "window":
					var gn_v: Variant = (rec_v as Dictionary).get("node", null)
					if gn_v is Node3D and is_instance_valid(gn_v as Node3D):
						has_gen = true
						(gn_v as Node3D).visible = true
						_place_node_in_front(gn_v as Node3D, false, 0.06, 1.24)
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
		_:
			var node: Node3D = _app_node(app_id)
			if node == null or not is_instance_valid(node):
				return
			var was_vis: bool = node.visible
			var is_vol: bool = app_id == "articles" or app_id == "ideas"
			node.visible = true
			_place_node_in_front(node, is_vol, 0.06, 1.18 if is_vol else 1.26)
			if _agent_runtime != null:
				_agent_runtime.record_visibility_toggle(node, was_vis, true, "hand", "Abrir %s" % app_id)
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
	submit_voice_command(utterance)


func submit_voice_command(utterance: String) -> Dictionary:
	_status("Voz: %s" % utterance)
	var low: String = utterance.strip_edges().to_lower()
	var norm: String = OrbIntentParserScript.normalize(utterance)
	var parsed: Dictionary = OrbIntentParserScript.parse(utterance)
	var intent: String = String(parsed.get("intent", "none"))
	var has_pending: bool = _session != null and _session.has_pending_proposal()
	if intent == "confirm" or intent == "cancel":
		if has_pending:
			if intent == "confirm":
				return _confirm_pending_proposal("voice")
			return _cancel_pending_proposal("voice", "voice")
		_status("No hay ninguna propuesta pendiente")
		return {"ok": false, "reason": "no_pending", "handled": intent, "utterance": utterance}
	if intent == "search_3d_models" or intent == "create_object_3d":
		var model_args: Dictionary = (parsed.get("args", {}) as Dictionary).duplicate(true)
		return _propose_orb_action(intent, model_args, "orb_voice")

	# Anchor the most recent generated 3D part into the active project.
	if norm.contains("anclar") and (norm.contains("proyecto") or norm.contains("3d") or norm.contains("objeto") or norm.contains("silla") or norm.contains("modelo")):
		if _generative_order.is_empty():
			_status("Orbe: no hay ningún objeto 3D para anclar")
			return {"ok": false, "error": "nothing_to_anchor"}
		var last_part_id: String = _generative_order[_generative_order.size() - 1]
		return anchor_generated_part(last_part_id, {"actor": "voice"})

	# Map horizontal/vertical tilt voice commands ("pone el mapa paralelo al piso" / "levanta el mapa")
	if norm.contains("mapa"):
		var wants_flat := norm.contains("paralelo") or norm.contains("piso") or norm.contains("acost") or norm.contains("horizontal") or norm.contains("plano") or norm.contains("mesa") or norm.contains("flat")
		var wants_upright := norm.contains("levant") or norm.contains("vertical") or norm.contains("parado") or norm.contains("de frente") or norm.contains("upright")
		if wants_flat or wants_upright:
			if _project_workspace != null and is_instance_valid(_project_workspace) and bool(_project_workspace.call("is_loaded")):
				var map_node: Node3D = _project_workspace.call("get_panel_for_item", "map_main") as Node3D
				if map_node != null and map_node.has_method("set_horizontal_flat"):
					var target_flat: bool = wants_flat and not wants_upright
					map_node.call("set_horizontal_flat", target_flat, true)
					if _orb != null and _orb.has_method("show_reply_bubble"):
						_orb.call("show_reply_bubble", "Dale", 3.0)
					_status("Mapa: %s" % ("paralelo al piso" if target_flat else "vertical"))
					return {"ok": true, "handled": "map_tilt", "flat": target_flat, "reply": "Dale"}

	if _try_handle_project_voice_command(low):
		return {"ok": true, "handled": "project", "utterance": utterance}
	if low.contains("escaneo"):
		# open_app("scan") switches the mesh to wireframe + opens Spatial Lab.
		open_app("scan")
	elif low.contains("sensores") or low.contains("sensor lab") or low.contains("sensorlab"):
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
	return {"ok": true, "handled": "voice", "utterance": utterance}


func _propose_orb_action(intent: String, args: Dictionary, source: String = "orb_voice") -> Dictionary:
	var session: RefCounted = _ensure_session()
	var clean_args: Dictionary = args.duplicate(true)
	var options: Dictionary = {
		"origin": source,
		"risk": "low",
		"confirm_label": "Dale",
		"cancel_label": "Cancelar",
		"ttl_sec": 18.0,
	}
	if intent == "search_3d_models":
		var query: String = String(clean_args.get("query", "")).strip_edges()
		if query.is_empty():
			query = "modelos 3D"
		var count: int = clampi(int(clean_args.get("count", 3)), 1, 4)
		clean_args["query"] = query
		clean_args["count"] = count
		options["title"] = "Buscar modelos 3D"
		options["summary"] = "Buscar %d modelo%s 3D abiertos (CC0) y traerlos a tu arco." % [count, "" if count == 1 else "s"]
		options["change_label"] = "Cambiar búsqueda"
		options["preview"] = {"provider": "catalogo_cc0", "count": count, "query": query}
	elif intent == "create_object_3d":
		var description: String = String(clean_args.get("description", "silla en 3D")).strip_edges()
		if description.is_empty():
			description = "silla en 3D"
		var kind: String = Procedural3DBuilderScript.detect_object_kind(description)
		var obj_title: String = String(clean_args.get("title", "")).strip_edges()
		if obj_title.is_empty():
			obj_title = Procedural3DBuilderScript.get_title_for_kind(kind)
		clean_args["description"] = description
		clean_args["kind"] = kind
		options["title"] = "Crear %s" % obj_title
		options["summary"] = "Armar %s procedural multiparte frente a vos." % obj_title
		options["change_label"] = "Elegir objeto"
		options["preview"] = {"kind": kind, "title": obj_title, "procedural": true}
	else:
		return {"ok": false, "error": "unknown_intent", "intent": intent}
	var proposal: Dictionary = session.propose(intent, clean_args, String(options.get("summary", "")), options)
	_status("Orbe: propuesta lista / %s" % String(options.get("summary", "")))
	return {
		"ok": true,
		"pending": true,
		"proposal_id": String(proposal.get("id", "")),
		"intent": intent,
		"summary": String(proposal.get("summary", "")),
		"expires_at_ms": int(proposal.get("expires_at_ms", 0)),
		"reply": "¿Dale?",
	}


func execute_orb_action(intent: String, args: Dictionary, actor: String = "quick_action") -> Dictionary:
	var hist_actor: String = _orb_history_actor(actor)
	var out: Dictionary = {}
	if intent == "search_3d_models":
		var query: String = String(args.get("query", "modelos 3D")).strip_edges()
		if query.is_empty():
			query = "modelos 3D"
		var count: int = clampi(int(args.get("count", 3)), 1, 4)
		if _orb != null and _orb.has_method("show_reply_bubble"):
			_orb.call("show_reply_bubble", "Dale", 3.4)
		if _orb != null and _orb.has_method("set_state"):
			_orb.set_state(_orb.State.SEARCHING)
			if is_inside_tree():
				SpatialAudioScript.play_voice_response(get_tree(), _orb.global_position)
		var web_res: Dictionary = search_3d_models_web(query, count, {"actor": hist_actor})
		out = web_res.duplicate(true)
		out["ok"] = bool(web_res.get("ok", true))
		out["executed"] = true
		out["intent"] = intent
		out["actor"] = hist_actor
		out["reply"] = "Dale"
		var ids: Array[String] = []
		var models_v: Variant = web_res.get("models", [])
		if models_v is Array:
			for m_v in (models_v as Array):
				if m_v is Dictionary and not String((m_v as Dictionary).get("part_id", "")).is_empty():
					ids.append(String((m_v as Dictionary).get("part_id", "")))
		if not ids.is_empty():
			out["part_id"] = String(ids[0])
			out["part_ids"] = ids
			if String(out.get("title", "")).is_empty():
				out["title"] = "Modelos 3D (%d)" % ids.size()
			if String(out.get("kind", "")).is_empty():
				out["kind"] = "modelos"
		_show_orb_result(out)
		show_caption("Listo: %d modelos 3D encontrados" % int(web_res.get("count", 0)), {"speaker": "Orbe"})
		_status("Orbe: Dale / %d modelos 3D" % int(web_res.get("count", 0)))
	elif intent == "create_object_3d":
		var description: String = String(args.get("description", "silla en 3D")).strip_edges()
		if description.is_empty():
			description = "silla en 3D"
		var title_arg: String = String(args.get("title", "")).strip_edges()
		if _orb != null and _orb.has_method("show_reply_bubble"):
			_orb.call("show_reply_bubble", "Dale", 3.4)
		if _orb != null and _orb.has_method("set_state"):
			_orb.set_state(_orb.State.SHAPING)
			if is_inside_tree():
				SpatialAudioScript.play_voice_response(get_tree(), _orb.global_position)
		var obj_res: Dictionary = create_3d_object(description, {"title": title_arg, "actor": hist_actor})
		out = obj_res.duplicate(true)
		out.erase("node")
		out["ok"] = bool(obj_res.get("ok", true))
		out["executed"] = true
		out["intent"] = intent
		out["actor"] = hist_actor
		out["reply"] = "Dale"
		if not description.is_empty():
			out["description"] = description
		_show_orb_result(out)
		show_caption("Listo: %s" % String(obj_res.get("title", "Objeto 3D")), {"speaker": "Orbe"})
		_status("Orbe: Dale / %s" % String(obj_res.get("title", "Objeto 3D")))
	else:
		return {"ok": false, "error": "unknown_intent", "intent": intent}
	_orb_reset_later(1.8)
	return out


func _orb_history_actor(actor: String) -> String:
	var s: String = actor.strip_edges().to_lower()
	if s == "orb_voice" or s == "gpt_live" or s == "voice":
		return "voice"
	if s == "opencode_mcp" or s == "mcp":
		return "opencode_mcp"
	if s == "hand" or s == "quick_action" or s == "spotlight" or s == "button" or s == "gesture":
		return "hand"
	if s == "system":
		return "system"
	return "hand"


func _orb_reset_later(seconds: float = 1.8) -> void:
	if not is_inside_tree():
		return
	get_tree().create_timer(seconds).timeout.connect(func() -> void:
		if _orb != null and is_instance_valid(_orb) and _orb.has_method("set_state"):
			if _session == null or not _session.has_pending_proposal():
				_orb.call("set_state", _orb.State.BREATHING)
	)


func _confirm_pending_proposal(actor: String = "button") -> Dictionary:
	var session: RefCounted = _ensure_session()
	if session == null:
		return {"ok": false, "error": "session_unavailable"}
	var res: Dictionary = session.confirm_pending(Time.get_ticks_msec(), actor)
	if not bool(res.get("ok", false)):
		var reason: String = String(res.get("reason", "not_pending"))
		if reason == "timeout":
			_status("Orbe: la propuesta expiró")
		elif reason == "context_changed":
			_status("Orbe: el contexto cambió, pedime de nuevo")
		else:
			_status("Orbe: no hay propuesta para confirmar")
		return {"ok": false, "executed": false, "reason": reason, "reply": ""}
	var proposal: Dictionary = res.get("proposal", {}) as Dictionary
	var intent: String = String(proposal.get("intent", ""))
	var args: Dictionary = (proposal.get("args", {}) as Dictionary).duplicate(true)
	var origin: String = String(proposal.get("origin", "orb_voice"))
	var exec_res: Dictionary = execute_orb_action(intent, args, origin)
	var out: Dictionary = exec_res.duplicate(true)
	out["ok"] = bool(exec_res.get("ok", false))
	out["executed"] = bool(exec_res.get("executed", false))
	out["proposal_id"] = String(proposal.get("id", ""))
	out["confirmed_by"] = actor
	out["intent"] = intent
	out["pending"] = false
	_last_proposal_result = out.duplicate(true)
	return out


func _cancel_pending_proposal(reason: String = "user", actor: String = "button") -> Dictionary:
	var session: RefCounted = _ensure_session()
	if session == null or not session.has_pending_proposal():
		return {"ok": false, "reason": "no_pending", "cancelled": false}
	var res: Dictionary = session.cancel_pending(reason, actor, Time.get_ticks_msec())
	var proposal: Dictionary = res.get("proposal", {}) as Dictionary
	show_caption("Propuesta cancelada", {"speaker": "Orbe"})
	_status("Orbe: propuesta cancelada")
	return {
		"ok": true,
		"cancelled": true,
		"executed": false,
		"proposal_id": String(proposal.get("id", "")),
		"reason": reason,
	}


func has_pending_proposal() -> bool:
	return _session != null and _session.has_pending_proposal()


## Public wrappers used by gesture intents, Spotlight, MCP and tests.
func confirm_pending_proposal(actor: String = "api") -> Dictionary:
	return _confirm_pending_proposal(actor)


func cancel_pending_proposal(reason: String = "user", actor: String = "api") -> Dictionary:
	return _cancel_pending_proposal(reason, actor)


func get_pending_proposal() -> Dictionary:
	return _session.get_pending_proposal() if _session != null else {}


func get_last_proposal_result() -> Dictionary:
	return _last_proposal_result.duplicate(true)


func get_session() -> RefCounted:
	return _ensure_session()


func _ensure_session() -> RefCounted:
	if _session == null:
		_session = ProjectSessionScript.new()
		if _session != null and _session.has_signal("proposal_changed"):
			_session.connect("proposal_changed", _on_session_proposal_changed)
	return _session


func get_proposal_card() -> Node3D:
	return _ensure_proposal_card()


func _ensure_proposal_card() -> Node3D:
	if _proposal_card != null and is_instance_valid(_proposal_card):
		return _proposal_card
	if not is_inside_tree():
		return null
	var card := OrbProposalCardScript.new() as Node3D
	if card == null:
		return null
	card.name = "OrbProposalCard"
	var parent: Node = _workspace_spatial_parent()
	if parent == null:
		parent = self
	parent.add_child(card)
	if card.has_signal("confirmed"):
		card.connect("confirmed", _on_proposal_card_confirmed)
	if card.has_signal("cancelled"):
		card.connect("cancelled", _on_proposal_card_cancelled)
	if card.has_signal("change_requested"):
		card.connect("change_requested", _on_proposal_card_change)
	if _orb != null and card.has_method("set_anchor"):
		card.call("set_anchor", _orb)
	_proposal_card = card
	return card


func _on_session_proposal_changed(proposal: Dictionary) -> void:
	var status: String = String(proposal.get("status", "pending"))
	if status == "pending" and not proposal.is_empty():
		_hide_orb_result_card()
		var card: Node3D = _ensure_proposal_card()
		if card != null and card.has_method("show_proposal"):
			card.call("show_proposal", proposal)
		if _orb != null and _orb.has_method("show_reply_bubble"):
			_orb.call("show_reply_bubble", "¿Dale?", 0.0)
		if _orb != null and _orb.has_method("set_state"):
			_orb.set_state(_orb.State.LISTENING)
		show_caption("¿Dale para %s?" % String(proposal.get("title", "la propuesta")), {"speaker": "Orbe"})
	else:
		if _proposal_card != null and is_instance_valid(_proposal_card) and _proposal_card.has_method("hide_card"):
			_proposal_card.call("hide_card")
		if _orb != null and _orb.has_method("hide_reply_bubble"):
			_orb.call("hide_reply_bubble")
		if _orb != null and _orb.has_method("set_state"):
			_orb.set_state(_orb.State.BREATHING)


func _on_proposal_card_confirmed(proposal_id: String) -> void:
	if _session == null or not _session.has_pending_proposal():
		return
	var pending: Dictionary = _session.get_pending_proposal()
	if String(pending.get("id", "")) != proposal_id:
		return
	_confirm_pending_proposal("button")


func _on_proposal_card_cancelled(proposal_id: String) -> void:
	if _session == null or not _session.has_pending_proposal():
		return
	var pending: Dictionary = _session.get_pending_proposal()
	if String(pending.get("id", "")) != proposal_id:
		return
	_cancel_pending_proposal("button", "button")


func _on_proposal_card_change(proposal_id: String) -> void:
	if _session == null or not _session.has_pending_proposal():
		return
	var pending: Dictionary = _session.get_pending_proposal()
	if String(pending.get("id", "")) != proposal_id:
		return
	_cancel_pending_proposal("change_requested", "button")
	_on_controller_voice_pressed()


func _tick_pending_proposal() -> void:
	if _session == null or not _session.has_pending_proposal():
		return
	var res: Dictionary = _session.expire_if_needed(Time.get_ticks_msec())
	if not bool(res.get("ok", true)) and String(res.get("reason", "")) == "timeout":
		_status("Orbe: la propuesta expiró")


func _on_model_configured(provider_name: String, model_name: String, voice_id: String) -> void:
	_status("Live: %s/%s, voz %s" % [provider_name, model_name, voice_id])
	if _orb != null:
		SpatialAudioScript.play_chime(get_tree(), _orb.global_position)


func _on_open_browser_requested(url: String) -> void:
	if _agent_runtime != null and _agent_runtime.has_method("open_real_browser"):
		_agent_runtime.call("open_real_browser", url, "Browser", "", "hand")
		return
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
	# Orb push-to-talk: deterministic 3-tier STT + local parser first. Falls
	# back to the GPT Live transcript pipeline when no capture is available.
	if _agent_runtime != null and _agent_runtime.has_method("start_dictation_for"):
		var started_v: Variant = _agent_runtime.call("start_dictation_for", "orb")
		if started_v is bool and bool(started_v):
			if _transcript != null:
				_transcript.visible = true
			if _orb != null and _orb.has_method("set_state"):
				_orb.set_state(_orb.State.LISTENING)
			_status("Voz: escuchando (STT local ES/EN)...")
			return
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
		# Route microgesture thumb-scroll directly to map zoom on any map surface.
		if curr.has_method("handle_map_gesture"):
			curr.call("handle_map_gesture", {"zoom": -rate_y * 0.40})
			return true
		if curr.has_meta("project_item_type") and String(curr.get_meta("project_item_type")).strip_edges().to_lower() == "map":
			var map_bridge: Node = curr.get("_web_bridge") as Node
			if map_bridge == null:
				map_bridge = curr.get_node_or_null("Bridge")
			if map_bridge != null and map_bridge.has_method("_dispatch_map_gesture"):
				map_bridge.call("_dispatch_map_gesture", {"zoom": -rate_y * 0.40})
				return true
			if curr.has_method("eval_js"):
				var dz: float = -rate_y * 0.40
				curr.call("eval_js", "(function(){try{if(window.spatialMapHandleGesture)window.spatialMapHandleGesture({zoom:%f});}catch(e){}})();" % dz)
				return true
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
				var map_target: Control = _find_map_target_descendant(viewport, 0)
				if map_target != null:
					map_target.call("handle_map_gesture", {"zoom": -rate_y * 0.40})
					return true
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


func _find_map_target_descendant(root_node: Node, depth: int) -> Control:
	if root_node == null or depth > 8:
		return null
	if root_node is Control and root_node.has_method("supports_map_gesture") and root_node.has_method("handle_map_gesture"):
		return root_node as Control
	for child in root_node.get_children():
		var found: Control = _find_map_target_descendant(child, depth + 1)
		if found != null:
			return found
	return null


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
	_mr_origin_initialized = false
	SpatialAudioScript.play_chime(get_tree())
	_status("Espacio recentrado")


## PICO PXRC MR Safeguard state: passthrough always stays visible; the scene
## requests translucency when the user moves more than 1 m from the origin.
func _update_mr_safeguard(delta: float) -> void:
	if _mr_safeguard == null:
		return
	var cam: Camera3D = _active_spatial_camera()
	if cam == null or not is_instance_valid(cam):
		return
	var pos: Vector3 = cam.global_position
	if not _mr_origin_initialized:
		_mr_safeguard.call("reset", pos)
		_mr_origin_initialized = true
	var st_v: Variant = _mr_safeguard.call("update_position", pos, delta)
	if not (st_v is Dictionary):
		return
	var st: Dictionary = st_v as Dictionary
	var translucent: bool = bool(st.get("translucent", false))
	var scene_alpha: float = float(st.get("scene_alpha", 1.0))
	if absf(scene_alpha - _mr_last_applied_alpha) > 0.002:
		MRSafeguardVisualApplierScript.apply_alpha(self, scene_alpha)
		_mr_last_applied_alpha = scene_alpha
	if translucent != _mr_last_translucent:
		_mr_last_translucent = translucent
		# PXRC MR Safeguard: passthrough stays visible; panels become
		# translucent via MRSafeguardVisualApplier while the user is >1 m away.
		if translucent:
			_status("MR Safeguard: escena translúcida (>1 m del origen)")
		else:
			_status("MR Safeguard: escena restaurada")


func get_xr_capabilities() -> Dictionary:
	if _capabilities == null:
		return {}
	return {
		"profile": String(_capabilities.call("get_profile")),
		"capabilities": _capabilities.call("get_capabilities"),
		"pointer_mode": String(_capabilities.call("recommended_pointer_mode", false)),
		"gaze_pinch": bool(_capabilities.call("gaze_pinch_available")),
		"summary": String(_capabilities.call("format_summary")),
	}


func get_pointer_mode_recommendation() -> String:
	if _capabilities == null:
		return "hand_ray"
	return String(_capabilities.call("recommended_pointer_mode", false))


func get_mr_safeguard_state() -> Dictionary:
	if _mr_safeguard == null:
		return {"enabled": false, "passthrough_visible": true}
	return _mr_safeguard.call("get_state") as Dictionary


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
	return _layout_helper._xr_layout_panels(self)

func _on_panel_drag_ended() -> void:
	_layout_helper._on_panel_drag_ended(self)

func _on_panel_placement_state_changed(state: String, _surface_meta: Dictionary) -> void:
	_layout_helper._on_panel_placement_state_changed(self, state, _surface_meta)

func save_xr_layout() -> bool:
	return _layout_helper.save_xr_layout(self)

func load_xr_layout() -> bool:
	return _layout_helper.load_xr_layout(self)

func reset_xr_layout() -> void:
	_layout_helper.reset_xr_layout(self)


func _process(delta: float) -> void:
	_tick_pending_proposal()
	var xr_mgr: XRManagerScript = _get_xr_manager()
	var session_active: bool = xr_mgr != null and xr_mgr.is_session_active()
	# MR safeguard and pointer-hover sampling only have data to consume while
	# an XR session feeds hands/controllers; the desktop shell skips both.
	if session_active:
		_update_mr_safeguard(delta)
		_pointer_sample_accum += delta
		if _pointer_sample_accum >= POINTER_SAMPLE_INTERVAL:
			_pointer_sample_accum = 0.0
			_sync_pointer_hover_samples()
	else:
		_pointer_sample_accum = POINTER_SAMPLE_INTERVAL
	_update_launcher_if_needed(delta)
	if _object_controller != null and _object_controller.get_deferred_count() > 0:
		var applied_deferred: Array[Dictionary] = _object_controller.process_deferred_queue(_active_spatial_camera())
		if not applied_deferred.is_empty():
			_status("Acciones diferidas: %d" % applied_deferred.size())
	if xr_mgr == null or _debug_label == null:
		return
	if not session_active:
		return
	if not _debug_label.is_visible_in_tree():
		return
	_hand_hud_timer += delta
	if _hand_hud_timer < 0.35:
		return
	_hand_hud_timer = 0.0
	if xr_mgr.has_method("get_hand_debug_summary"):
		_debug_label.text = String(xr_mgr.call("get_hand_debug_summary"))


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
	var collider_obj: Object = null
	if not hit.is_empty():
		var collider_var: Variant = hit.get("collider", null)
		if collider_var is Object and is_instance_valid(collider_var as Object):
			collider_obj = collider_var as Object
	if collider_obj == null:
		# No hoverable target: only touch the registry on the transition.
		if not _last_synced_hover_id.is_empty():
			_last_synced_hover_id = ""
			_scene_registry.set_hovered("")
		return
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
			KEY_K:
				if event.ctrl_pressed:
					toggle_spotlight()
			KEY_F6:
				toggle_sensor_lab()
			KEY_F4:
				_toggle_visibility_culling_debug()


func _setup_visibility_culler() -> void:
	if _visibility_culler != null and is_instance_valid(_visibility_culler):
		return
	var culler := SpatialVisibilityCullerScript.new() as Node3D
	if culler == null:
		return
	culler.name = "SpatialVisibilityCuller"
	add_child(culler)
	_visibility_culler = culler
	if culler.has_method("set_camera_provider"):
		culler.call("set_camera_provider", Callable(self, "_active_spatial_camera"))
	for node in [_studio, _preview, _transcript, _spatial_lab, _orchestrator_hub, _help_window]:
		_tag_visibility_target(node as Node)


## Adds a render-heavy panel/shelf to the visibility culler's target group.
func _tag_visibility_target(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if not node.has_method("set_culling_suspended"):
		return
	if not node.is_in_group("spatial_cull_target"):
		node.add_to_group("spatial_cull_target")


func get_visibility_culler() -> Node3D:
	_setup_visibility_culler()
	return _visibility_culler


func _toggle_visibility_culling_debug() -> void:
	_setup_visibility_culler()
	if _visibility_culler == null:
		return
	var enabled: bool = bool(_visibility_culler.call("toggle_debug_overlay"))
	_status("Culling visual %s. %s" % ["activado" if enabled else "desactivado", String(_visibility_culler.call("get_debug_summary"))])


func _connect_palm_menu() -> void:
	var origin := _find_xr_origin()
	if origin == null:
		return
	var menu := origin.get_node_or_null("HandPalmMenu3D")
	if menu != null and menu.has_signal("action_selected") and not menu.is_connected("action_selected", _on_palm_menu_action):
		menu.connect("action_selected", _on_palm_menu_action)
	if menu != null and menu.has_method("set_sensor_lab_open"):
		menu.call("set_sensor_lab_open", is_sensor_lab_open())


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
	if gmenu.has_method("set_sensor_lab_open"):
		gmenu.call("set_sensor_lab_open", is_sensor_lab_open())
	if _agent_runtime != null:
		_agent_runtime.bind_hand_menus()


func _on_sensor_lab_requested() -> void:
	toggle_sensor_lab()


## Creates the Sensor Lab panel on first use and keeps it under the XR origin
## so it travels with the play space like the other hand panels.
func _ensure_sensor_lab_panel() -> Node3D:
	if _sensor_lab_panel != null and is_instance_valid(_sensor_lab_panel):
		return _sensor_lab_panel
	var sensor_script := load(SENSOR_LAB_SCRIPT_PATH) as GDScript
	if sensor_script == null:
		return null
	var panel := sensor_script.new() as Node3D
	if panel == null:
		return null
	panel.name = "SensorLabPanel3D"
	_tag_visibility_target(panel)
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
	_sync_hand_menu_sensor_state()
	_status("Sensor Lab cerrado")


## True while the lazy Sensor Lab panel exists and is open.
func is_sensor_lab_open() -> bool:
	return _sensor_lab_panel != null and is_instance_valid(_sensor_lab_panel) \
		and _sensor_lab_panel.visible and _sensor_lab_panel.has_method("is_panel_open") \
		and bool(_sensor_lab_panel.call("is_panel_open"))


## Keeps the Sensor Lab pill highlighted on both hand docks while it is open.
func _sync_hand_menu_sensor_state() -> void:
	var open: bool = is_sensor_lab_open()
	var origin := _find_xr_origin()
	if origin != null:
		var palm := origin.get_node_or_null("HandPalmMenu3D")
		if palm != null and palm.has_method("set_sensor_lab_open"):
			palm.call("set_sensor_lab_open", open)
	var gmenu: Node3D = _get_right_gauge_menu()
	if gmenu != null and gmenu.has_method("set_sensor_lab_open"):
		gmenu.call("set_sensor_lab_open", open)


## Opens or closes the Sensor Lab in front of the user. Reachable with one tap
## from the left palm quick dock and the right-hand launcher row.
func toggle_sensor_lab() -> void:
	var panel := _ensure_sensor_lab_panel()
	if panel == null:
		return
	if panel.has_method("is_panel_open") and bool(panel.call("is_panel_open")):
		panel.call("set_open", false)
		_sync_hand_menu_sensor_state()
		return
	var cam := _find_xr_camera()
	var xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 1.35, -0.9))
	if cam != null:
		xf.origin = cam.global_position - cam.global_basis.z * 0.82 - cam.global_basis.y * 0.02
	if panel.has_method("set_open"):
		panel.call("set_open", true, xf)
		_sync_hand_menu_sensor_state()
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
		"menu":
			toggle_launcher()
		"spotlight":
			toggle_spotlight()
		"mic_mute":
			toggle_mic_mute()
		"desktop":
			show_desktop()
		"agent", "agent_studio":
			open_app("agent_studio")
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
		"sensor_lab", "sensors":
			toggle_sensor_lab()
	if _agent_runtime != null:
		_agent_runtime.sync_left_palm_menu_state()


func _on_bimanual_gesture(gesture_name: String) -> void:
	if gesture_name == "bimanual_recenter" and allow_bimanual_auto_recenter:
		recenter()
		_status("Espacio recentrado")


func _on_panel_focused(active_panel: Node3D) -> void:
	var focus_panels: Array = _xr_layout_panels().values()
	if _project_workspace != null and is_instance_valid(_project_workspace) and _project_workspace.has_method("get_all_panels"):
		var project_panels_v: Variant = _project_workspace.call("get_all_panels")
		if project_panels_v is Array:
			focus_panels.append_array(project_panels_v as Array)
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
		if _project_workspace != null and is_instance_valid(_project_workspace) and bool(_project_workspace.call("is_loaded")):
			var ptitle: String = String(_project_workspace.call("get_project_title"))
			var pnotes := [
				"Proyecto activo: %s" % ptitle,
				"Revisar ubicación y costos en el mapa",
				"Nota ancla: se queda junto al proyecto",
				"Decir 'armame una silla en 3D' al Orbe",
			]
			text = pnotes[_note_counter % pnotes.size()]
		else:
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
	_demo_helper.run_full_demo_showcase(self)

func _on_demo_tour_tick() -> void:
	_demo_helper._on_demo_tour_tick(self)

func _tour_finish() -> void:
	_demo_helper._tour_finish(self)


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
			_status("Escaneo congelado: %s, %.0f%%" % [String(space_res.get("scan_state", "")), float(space_res.get("coverage_ratio", 0.0)) * 100.0])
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
		_status("Escaneo congelado: %s, %.0f%%" % [scan_state, coverage * 100.0])
	return {"ok": frozen_ok, "scan_state": scan_state, "coverage_ratio": coverage}


## Stable persistence key for a panel: its scene-graph id when registered.
func _panel_anchor_key(panel: Node3D) -> String:
	return _layout_helper._panel_anchor_key(self, panel)

func _anchorable_spatial_nodes() -> Array[Node3D]:
	return _layout_helper._anchorable_spatial_nodes(self)

func _find_anchor_panel(key: String) -> Node3D:
	return _layout_helper._find_anchor_panel(self, key)

func save_locked_surface_anchors() -> bool:
	return _layout_helper.save_locked_surface_anchors(self)

func restore_locked_surface_anchors() -> int:
	return _layout_helper.restore_locked_surface_anchors(self)

func _apply_pending_surface_anchor(panel: Node3D) -> void:
	_layout_helper._apply_pending_surface_anchor(self, panel)

func _apply_note_anchor_record(note_key: String, rec: Dictionary) -> bool:
	return _layout_helper._apply_note_anchor_record(self, note_key, rec)

func _restore_surface_anchors_startup() -> void:
	_layout_helper._restore_surface_anchors_startup(self)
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
	return _gen_helper.get_generative_parts(self)

func clear_generative_parts() -> int:
	if _result_card != null and is_instance_valid(_result_card) and _result_card.has_method("hide_card"):
		_result_card.call("hide_card")
	return _gen_helper.clear_generative_parts(self)


## Anchors a generated 3D part into the active `.spatialworkspace` manifest
## (persistent item + Idea Map source + Banner/Spotlight card + Undo entry).
func anchor_generated_part(part_id: String, options: Dictionary = {}) -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var pid: String = part_id.strip_edges()
	if pid.is_empty() or not _generative_parts.has(pid):
		return {"ok": false, "error": "generative_part_not_found", "part_id": pid}
	var rec_v: Variant = _generative_parts.get(pid, null)
	if not (rec_v is Dictionary):
		return {"ok": false, "error": "generative_part_invalid", "part_id": pid}
	var rec: Dictionary = rec_v as Dictionary
	var node_v: Variant = rec.get("node", null)
	if not (node_v is Node3D) or not is_instance_valid(node_v as Node3D):
		return {"ok": false, "error": "generative_node_missing", "part_id": pid}
	var node: Node3D = node_v as Node3D
	var extra_v: Variant = rec.get("extra", {})
	var extra: Dictionary = extra_v as Dictionary if extra_v is Dictionary else {}
	var kind: String = String(extra.get("kind", extra.get("fallback_kind", "cube"))).strip_edges()
	if kind.is_empty():
		kind = String(node.get_meta("object_kind", "cube"))
	var title: String = String(rec.get("title", "Objeto 3D"))
	var provenance: String = String(node.get_meta("provenance", "procedural"))
	var generator: String = String(node.get_meta("generator", "procedural"))
	var opts: Dictionary = options.duplicate(true)
	opts["provenance"] = provenance
	opts["generator"] = generator
	opts["source_url"] = String(extra.get("url", ""))
	opts["scad_code"] = String(node.get_meta("scad_code", extra.get("scad_code", "")))
	opts["description"] = String(extra.get("description", title))
	if not opts.has("actor"):
		opts["actor"] = "voice" if String(rec.get("actor", "")) == "voice" else "hand"
	var res_v: Variant = _project_workspace.call("anchor_generated_node", pid, node, title, kind, opts)
	var res: Dictionary = res_v if res_v is Dictionary else {"ok": false, "error": "anchor_failed"}
	if bool(res.get("ok", false)):
		_unregister_generative_part(pid, false)
		res["anchored"] = true
		res["part_id"] = pid
		_hide_orb_result_card()
		if _orb != null and _orb.has_method("show_reply_bubble"):
			_orb.call("show_reply_bubble", "Dale", 3.0)
		_status("Orbe: %s anclado al proyecto" % title)
	return res


## Undo/removal hook for anchored 3D project items: re-adopts the node into the
## ephemeral generative set so Undo("Anclar") returns the object to the Orb
## flow instead of deleting it. Called by ProjectWorkspace._remove_custom_item.
func _restore_anchored_part_to_generative(item: Dictionary, node: Node3D) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var data_v: Variant = item.get("data", {})
	var data: Dictionary = data_v as Dictionary if data_v is Dictionary else {}
	var title: String = String(item.get("title", data.get("title", "Objeto 3D"))).strip_edges()
	if title.is_empty():
		title = "Objeto 3D"
	var kind: String = String(data.get("kind", "cube")).strip_edges().to_lower()
	if kind.is_empty():
		kind = "cube"
	var orig_pid: String = String(data.get("from_part_id", "")).strip_edges()
	var part_id: String = orig_pid
	if part_id.is_empty() or _generative_parts.has(part_id):
		_generative_counter += 1
		part_id = "obj3d_%s_%d" % [kind, _generative_counter]
	var host: Node3D = _get_generative_host()
	if host == null:
		return false
	var global_xf: Transform3D = node.global_transform
	var old_parent: Node = node.get_parent()
	if old_parent != null and old_parent != host:
		old_parent.remove_child(node)
	if node.get_parent() == null:
		host.add_child(node)
	node.global_transform = global_xf
	node.visible = true
	if "volume_id" in node:
		node.set("volume_id", part_id)
	if "volume_title" in node:
		node.set("volume_title", title)
	for meta_key in ["project_id", "item_id", "project_item", "project_item_type"]:
		if node.has_meta(meta_key):
			node.remove_meta(meta_key)
	node.set_meta("object_kind", kind)
	node.set_meta("procedural_3d", true)
	if not _generative_parts.has(part_id):
		_track_generative_part(part_id, node, "volume", title, [part_id, title, kind, "3d"], {
			"kind": kind,
			"description": String(data.get("description", title)),
			"url": String(data.get("source_url", "")),
			"restored_from_project": true,
		})
	_apply_settings_to_generative_node(node)
	return true


## Redo of an anchored 3D item creates a fresh project volume; drop the
## ephemeral copy that Undo restored to the generative set so it isn't duplicated.
func _consume_restored_generative_for_item(item: Dictionary) -> void:
	var data_v: Variant = item.get("data", {})
	if not (data_v is Dictionary):
		return
	var origin_pid: String = String((data_v as Dictionary).get("from_part_id", "")).strip_edges()
	if origin_pid.is_empty() or not _generative_parts.has(origin_pid):
		return
	_unregister_generative_part(origin_pid, true)


func get_result_card() -> Node3D:
	return _ensure_result_card()


# --- PICO accessible captions / subtitles ----------------------------------

func get_caption_card() -> Node3D:
	return _ensure_caption_card()


func _ensure_caption_card() -> Node3D:
	if _caption_card != null and is_instance_valid(_caption_card):
		return _caption_card
	if not is_inside_tree():
		return null
	var card := PicoCaptionCardScript.new() as Node3D
	if card == null:
		return null
	card.name = "PicoCaptionCard"
	var parent: Node = _workspace_spatial_parent()
	if parent == null:
		parent = self
	parent.add_child(card)
	_caption_card = card
	_sync_caption_settings()
	return card


func _sync_caption_settings() -> void:
	if _caption_card == null or not is_instance_valid(_caption_card):
		return
	var enabled: bool = true
	var scale: float = 1.0
	var smgr: Variant = get_settings_manager()
	if smgr != null:
		if smgr.has_method("get_bool"):
			enabled = bool(smgr.call("get_bool", "captions_enabled"))
		if smgr.has_method("get_float"):
			scale = float(smgr.call("get_float", "captions_font_scale"))
	if _caption_card.has_method("set_captions_enabled"):
		_caption_card.call("set_captions_enabled", enabled)
	if _caption_card.has_method("set_font_scale"):
		_caption_card.call("set_font_scale", scale)


func show_caption(text: String, options: Dictionary = {}) -> void:
	var clean: String = text.strip_edges()
	if clean.is_empty():
		return
	var card: Node3D = _ensure_caption_card()
	if card == null:
		return
	_sync_caption_settings()
	var cam: Camera3D = _active_spatial_camera()
	if cam != null and is_instance_valid(cam) and card.has_method("set_anchor"):
		card.call("set_anchor", cam)
	card.call("show_caption", clean, options)


func hide_caption() -> void:
	if _caption_card != null and is_instance_valid(_caption_card) and _caption_card.has_method("dismiss"):
		_caption_card.call("dismiss")


func _ensure_result_card() -> Node3D:
	if _result_card != null and is_instance_valid(_result_card):
		return _result_card
	if not is_inside_tree():
		return null
	var card := OrbResultCardScript.new() as Node3D
	if card == null:
		return null
	card.name = "OrbResultCard"
	var parent: Node = _workspace_spatial_parent()
	if parent == null:
		parent = self
	parent.add_child(card)
	if card.has_signal("action_selected"):
		card.connect("action_selected", _on_orb_result_action)
	if _orb != null and card.has_method("set_anchor"):
		card.call("set_anchor", _orb)
	_result_card = card
	return card


func _show_orb_result(result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		return
	if String(result.get("part_id", "")).is_empty():
		return
	var card: Node3D = _ensure_result_card()
	if card != null and card.has_method("show_result"):
		card.call("show_result", result)


func _hide_orb_result_card() -> void:
	if _result_card != null and is_instance_valid(_result_card) and _result_card.has_method("hide_card"):
		_result_card.call("hide_card")


func _result_part_ids(result: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	var list_v: Variant = result.get("part_ids", [])
	if list_v is Array:
		for p_v in (list_v as Array):
			var s: String = String(p_v).strip_edges()
			if not s.is_empty() and not ids.has(s):
				ids.append(s)
	if ids.is_empty():
		var single: String = String(result.get("part_id", "")).strip_edges()
		if not single.is_empty():
			ids.append(single)
	return ids


func _on_orb_result_action(action: String, result: Dictionary) -> void:
	var ids: Array[String] = _result_part_ids(result)
	var intent: String = String(result.get("intent", ""))
	match action:
		"anchor":
			if ids.is_empty():
				return
			var anchored_count: int = 0
			for pid in ids:
				if not _generative_parts.has(pid):
					continue
				var ares_v: Variant = anchor_generated_part(pid, {"actor": "hand", "link_idea": true})
				if ares_v is Dictionary and bool((ares_v as Dictionary).get("ok", false)):
					anchored_count += 1
			if anchored_count > 0:
				_hide_orb_result_card()
				_status("Orbe: %d objeto(s) 3D anclado(s) al proyecto" % anchored_count)
		"shelve":
			if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
				_status("Orbe: abrí un proyecto para guardar en la bandeja")
				return
			var stowed_count: int = 0
			for pid in ids:
				var rec_v: Variant = _generative_parts.get(pid, null)
				if not (rec_v is Dictionary):
					continue
				var node_v: Variant = (rec_v as Dictionary).get("node", null)
				if not (node_v is Node3D) or not is_instance_valid(node_v as Node3D):
					continue
				var sres_v: Variant = _project_workspace.call("stow_surface", pid, node_v, "hand")
				if sres_v is Dictionary and bool((sres_v as Dictionary).get("ok", false)):
					stowed_count += 1
			if stowed_count > 0:
				_hide_orb_result_card()
				_status("Orbe: %d objeto(s) guardado(s) en la bandeja" % stowed_count)
		"variant":
			_hide_orb_result_card()
			if intent == "search_3d_models":
				execute_orb_action("search_3d_models", {
					"query": String(result.get("query", "modelos 3D")),
					"count": clampi(int(result.get("count", 3)), 1, 4),
				}, "quick_action")
			elif intent == "create_object_3d":
				execute_orb_action("create_object_3d", {
					"description": String(result.get("description", result.get("title", "silla en 3D"))),
				}, "quick_action")
		"discard":
			for pid in ids:
				if _generative_parts.has(pid):
					_unregister_generative_part(pid, true)
			_hide_orb_result_card()
			_status("Orbe: resultado 3D descartado")

func get_spatial_scene_snapshot(include_hidden: bool = true) -> Dictionary:
	return _gen_helper.get_spatial_scene_snapshot(self, include_hidden)

func inspect_environment_ai(prompt: String = "", tier: String = "") -> Dictionary:
	return _gen_helper.inspect_environment_ai(self, prompt, tier)

func query_room_objects(query: String = "") -> Dictionary:
	return _gen_helper.query_room_objects(self, query)

func _room_node_matches(node_data: Dictionary, query_lower: String) -> bool:
	return _gen_helper._room_node_matches(self, node_data, query_lower)

func manipulate_spatial_object(params: Dictionary) -> Dictionary:
	return _gen_helper.manipulate_spatial_object(self, params)

func arrange_spatial_workspace(mode: String, params: Dictionary = {}) -> Dictionary:
	return _gen_helper.arrange_spatial_workspace(self, mode, params)

func undo_spatial_action() -> Dictionary:
	if _agent_runtime != null:
		var h_res: Dictionary = _agent_runtime.undo()
		if bool(h_res.get("ok", false)):
			return h_res
	return _gen_helper.undo_spatial_action(self)

func redo_spatial_action() -> Dictionary:
	if _agent_runtime != null:
		var h_res: Dictionary = _agent_runtime.redo()
		if bool(h_res.get("ok", false)):
			return h_res
	return _gen_helper.redo_spatial_action(self)


func get_agent_runtime() -> WorkspaceAgentRuntimeScript:
	return _agent_runtime


# --- Native spatial projects (.spatialworkspace) ----------------------------

func open_project(project_id: String = "caba-locales") -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace):
		_project_workspace = SpatialProjectWorkspaceScript.new() as Node3D
		_project_workspace.name = "ProjectWorkspace"
		var host_parent: Node = _workspace_spatial_parent()
		if host_parent == null:
			host_parent = self
		host_parent.add_child(_project_workspace)
		if _project_workspace.has_method("setup"):
			_project_workspace.call("setup", self, _ensure_session())
		_connect_project_signals()
	var res_v: Variant = _project_workspace.call("open_project", project_id)
	var res: Dictionary = res_v if res_v is Dictionary else {"ok": false, "error": "project_host_failed"}
	if bool(res.get("ok", false)):
		_project_workspace.visible = true
		_status("Proyecto: %s, %s" % [String(res.get("title", project_id)), String(res.get("selection", ""))])
		_launcher_signature = ""
		_refresh_launcher_entries()
	else:
		_status("No se pudo abrir proyecto %s: %s" % [project_id, String(res.get("error", "error"))])
	return res


func close_project() -> void:
	if _project_workspace != null and is_instance_valid(_project_workspace) and _project_workspace.has_method("close_project"):
		_project_workspace.call("close_project", true)
		_launcher_signature = ""
		_refresh_launcher_entries()


func get_project_workspace() -> Node3D:
	if _project_workspace != null and is_instance_valid(_project_workspace):
		return _project_workspace
	return null


func project_select_barrio(key: String, source: String = "api") -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var res_v: Variant = _project_workspace.call("select_barrio", key, source)
	return res_v if res_v is Dictionary else {"ok": false, "error": "select_failed"}


func project_select_barrio_from_text(text: String) -> String:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return ""
	var res_v: Variant = _project_workspace.call("select_barrio_from_text", text)
	return String(res_v) if res_v != null else ""


func project_focus_item(item_id: String) -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var res_v: Variant = _project_workspace.call("focus_item", item_id, true)
	return res_v if res_v is Dictionary else {"ok": false, "error": "focus_failed"}


func project_focus_object(object_id: String) -> Dictionary:
	var oid: String = object_id.strip_edges()
	if not oid.begins_with("project:"):
		return {"ok": false, "error": "not_project_object"}
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var rest: String = oid.substr(8)
	var sep: int = rest.find(":")
	var item_id: String = rest.substr(sep + 1) if sep >= 0 else rest
	var res_v: Variant = _project_workspace.call("focus_item", item_id, true)
	return res_v if res_v is Dictionary else {"ok": false, "error": "focus_failed"}


func get_project_spotlight_items() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _project_workspace != null and is_instance_valid(_project_workspace) and bool(_project_workspace.call("is_loaded")):
		var res_v: Variant = _project_workspace.call("get_spotlight_items")
		if res_v is Array:
			for item_v in (res_v as Array):
				if item_v is Dictionary:
					out.append(item_v as Dictionary)
	return out


func project_add_web(url: String, title: String = "", options: Dictionary = {}) -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var opts: Dictionary = options.duplicate(true)
	if not opts.has("actor"):
		opts["actor"] = "voice" if String(opts.get("source", "")) == "voice" else "hand"
	var res_v: Variant = _project_workspace.call("add_project_web", url, title, opts)
	return res_v if res_v is Dictionary else {"ok": false, "error": "add_web_failed"}


func project_add_pdf(rel_path: String, title: String = "", options: Dictionary = {}) -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var opts: Dictionary = options.duplicate(true)
	if not opts.has("actor"):
		opts["actor"] = "hand"
	var res_v: Variant = _project_workspace.call("add_project_pdf", rel_path, title, opts)
	return res_v if res_v is Dictionary else {"ok": false, "error": "add_pdf_failed"}


func project_add_pin(args: Dictionary, options: Dictionary = {}) -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var opts: Dictionary = options.duplicate(true)
	if not opts.has("actor"):
		opts["actor"] = "hand"
	var res_v: Variant = _project_workspace.call("add_project_pin", args, opts)
	return res_v if res_v is Dictionary else {"ok": false, "error": "add_pin_failed"}


func project_add_dynui(title: String = "", options: Dictionary = {}) -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var opts: Dictionary = options.duplicate(true)
	if not opts.has("actor"):
		opts["actor"] = "hand"
	var res_v: Variant = _project_workspace.call("add_project_dynui", title, opts)
	return res_v if res_v is Dictionary else {"ok": false, "error": "add_dynui_failed"}


func project_compare(args: Dictionary) -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var res_v: Variant = _project_workspace.call("compare_project", args)
	return res_v if res_v is Dictionary else {"ok": false, "error": "compare_failed"}


func project_link_idea(item_id: String, label: String = "", options: Dictionary = {}) -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var opts: Dictionary = options.duplicate(true)
	if not opts.has("actor"):
		opts["actor"] = "hand"
	var res_v: Variant = _project_workspace.call("link_project_idea", item_id, label, opts)
	return res_v if res_v is Dictionary else {"ok": false, "error": "link_idea_failed"}


func get_project_state() -> Dictionary:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return {"ok": false, "error": "no_project_open"}
	var res_v: Variant = _project_workspace.call("get_state_summary")
	var summary: Dictionary = res_v if res_v is Dictionary else {}
	var out: Dictionary = {"ok": true}
	out.merge(summary, true)
	return out


func _connect_project_signals() -> void:
	if _project_workspace == null or not is_instance_valid(_project_workspace):
		return
	if _project_workspace.has_signal("project_loaded") and not _project_workspace.is_connected("project_loaded", _on_project_loaded):
		_project_workspace.connect("project_loaded", _on_project_loaded)
	if _project_workspace.has_signal("project_closed") and not _project_workspace.is_connected("project_closed", _on_project_closed):
		_project_workspace.connect("project_closed", _on_project_closed)
	if _project_workspace.has_signal("barrio_selection_changed") and not _project_workspace.is_connected("barrio_selection_changed", _on_project_barrio_changed):
		_project_workspace.connect("barrio_selection_changed", _on_project_barrio_changed)
	if _project_workspace.has_signal("local_selection_changed") and not _project_workspace.is_connected("local_selection_changed", _on_project_local_changed):
		_project_workspace.connect("local_selection_changed", _on_project_local_changed)
	if _project_workspace.has_signal("item_focused") and not _project_workspace.is_connected("item_focused", _on_project_item_focused):
		_project_workspace.connect("item_focused", _on_project_item_focused)


func _on_project_loaded(_project_id: String) -> void:
	_project_signal_events["loaded"] = int(_project_signal_events.get("loaded", 0)) + 1
	_sync_orb_context_chip()


func _on_project_closed(_project_id: String) -> void:
	_project_signal_events["closed"] = int(_project_signal_events.get("closed", 0)) + 1
	_sync_orb_context_chip()


func _on_project_barrio_changed(_key: String, _source: String) -> void:
	_project_signal_events["barrio"] = int(_project_signal_events.get("barrio", 0)) + 1
	_sync_orb_context_chip()


func _on_project_local_changed(_local_id: String, _source: String) -> void:
	_project_signal_events["local"] = int(_project_signal_events.get("local", 0)) + 1
	_sync_orb_context_chip()


func _on_project_item_focused(_item_id: String) -> void:
	_project_signal_events["focused"] = int(_project_signal_events.get("focused", 0)) + 1
	_sync_orb_context_chip()


func get_project_signal_events() -> Dictionary:
	return _project_signal_events.duplicate(true)


func get_context_text() -> String:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return ""
	if not _project_workspace.has_method("get_context_text"):
		return ""
	return String(_project_workspace.call("get_context_text"))


func get_context_title() -> String:
	if _project_workspace == null or not is_instance_valid(_project_workspace) or not bool(_project_workspace.call("is_loaded")):
		return "Spatial Workspace"
	var base: String = String(_project_workspace.call("get_project_title"))
	var ctx: String = get_context_text()
	if not ctx.is_empty():
		base += ", " + ctx
	var focused: String = String(_session.focused_item_id) if _session != null else ""
	if not focused.is_empty():
		base += ", foco: " + focused
	return base


func _sync_orb_context_chip() -> void:
	var text: String = get_context_title()
	if _orb != null and is_instance_valid(_orb) and _orb.has_method("set_context_text"):
		_orb.call("set_context_text", text)


func build_agent_context_block() -> String:
	var project_state: Dictionary = {}
	if _project_workspace != null and is_instance_valid(_project_workspace) and bool(_project_workspace.call("is_loaded")):
		var st_v: Variant = get_project_state()
		if st_v is Dictionary:
			project_state = st_v as Dictionary
	var recent: Array = []
	if _agent_runtime != null and _agent_runtime.has_method("get_recent_action_entries"):
		var r_v: Variant = _agent_runtime.call("get_recent_action_entries", 6)
		if r_v is Array:
			recent = r_v as Array
	var session: RefCounted = _ensure_session()
	if session == null:
		return ""
	var packet: Dictionary = session.build_context_packet(project_state, recent)
	return session.format_context_block(packet)


func _try_handle_project_voice_command(low: String) -> bool:
	var has_project_word: bool = low.contains("proyecto") or low.contains("proyect") or low.contains("caba")
	if has_project_word:
		if low.contains("cerrar") or low.contains("cerra") or low.contains("close"):
			if _project_workspace != null and is_instance_valid(_project_workspace) and bool(_project_workspace.call("is_loaded")):
				close_project()
				_status("Proyecto cerrado")
				return true
		if low.contains("abrí") or low.contains("abri") or low.contains("abre") or low.contains("abrir") or low.contains("open") or low.contains("proyecto") or low.contains("caba"):
			open_project("caba-locales")
			return true
	if _project_workspace != null and is_instance_valid(_project_workspace) and bool(_project_workspace.call("is_loaded")):
		if low.contains("compar"):
			var cmp_v: Variant = _project_workspace.call("compare_from_text", low)
			var cmp: Dictionary = cmp_v if cmp_v is Dictionary else {"ok": false}
			if bool(cmp.get("ok", false)):
				var summary: String = String(cmp.get("summary", "Comparación lista"))
				if _orb != null and _orb.has_method("show_reply_bubble"):
					_orb.call("show_reply_bubble", "Dale", 3.0)
				show_caption(summary, {"speaker": "Orbe"})
				_status("Proyecto: %s" % summary)
				return true
			if cmp.has("summary"):
				show_caption(String(cmp.get("summary", "")), {"speaker": "Orbe"})
		if low.contains("enfoc") or low.contains("mostra") or low.contains("abrí") or low.contains("abri"):
			for pair in [["mapa", "map_main"], ["dynui", "dynui_insights"], ["local", "listing_cdp"], ["consulta", "chat_inmo"], ["chat", "chat_inmo"], ["habilitaci", "doc_hab"], ["planos", "doc_hab"]]:
				if low.contains(String(pair[0])):
					project_focus_item(String(pair[1]))
					return true
		var key: String = project_select_barrio_from_text(low)
		if not key.is_empty():
			return true
	return false


func toggle_spotlight(initial_query: String = "") -> Node3D:
	if _agent_runtime != null:
		return _agent_runtime.toggle_spotlight(initial_query)
	return null


func toggle_mic_mute() -> bool:
	if _agent_runtime != null:
		return _agent_runtime.toggle_mic_mute()
	return false


func set_mic_muted(muted: bool) -> void:
	if _agent_runtime != null:
		_agent_runtime.set_mic_muted(muted)


func is_mic_muted() -> bool:
	if _agent_runtime != null:
		return _agent_runtime.is_mic_muted()
	return false


func interrupt_active_agent() -> void:
	if _agent_runtime != null:
		_agent_runtime.interrupt_active_agent()

func render_spatial_part(spec_or_text: Variant, options: Dictionary = {}) -> Dictionary:
	return _gen_helper.render_spatial_part(self, spec_or_text, options)

func preview_any_file(path_or_url: String, options: Dictionary = {}) -> Dictionary:
	return _gen_helper.preview_any_file(self, path_or_url, options)

func show_spatial_map(query: String, options: Dictionary = {}) -> Dictionary:
	return _gen_helper.show_spatial_map(self, query, options)

func open_web_url(url: String, title: String = "", html: String = "") -> Dictionary:
	return _gen_helper.open_web_url(self, url, title, html)

func compile_openscad_part(scad_code: String, title: String = "OpenSCAD 3D") -> Dictionary:
	return _gen_helper.compile_openscad_part(self, scad_code, title)

func search_3d_models_web(query: String = "", count: int = 3, options: Dictionary = {}) -> Dictionary:
	return _gen_helper.search_3d_models_web(self, query, count, options)

func create_3d_object(description: String, options: Dictionary = {}) -> Dictionary:
	return _gen_helper.create_3d_object(self, description, options)

func _ensure_panel_content_root(panel: Node3D) -> Control:
	return _gen_helper._ensure_panel_content_root(self, panel)

func _resolve_generative_distance(requested_m: float, prefer_direct: bool) -> float:
	return _gen_helper._resolve_generative_distance(self, requested_m, prefer_direct)

func _place_generative_node(node: Node3D, slot_idx: int, placement_hint: String = "") -> void:
	_gen_helper._place_generative_node(self, node, slot_idx, placement_hint)

func _track_generative_part(part_id: String, node: Node3D, kind: String, title: String, aliases: Array = [], extra: Dictionary = {}) -> void:
	_gen_helper._track_generative_part(self, part_id, node, kind, title, aliases, extra)

func _unregister_generative_part(part_id: String, free_node: bool) -> bool:
	return _gen_helper._unregister_generative_part(self, part_id, free_node)

func _is_part_pinned(part_id: String) -> bool:
	return _gen_helper._is_part_pinned(self, part_id)

func _evict_generative_if_needed(incoming_id: String) -> void:
	_gen_helper._evict_generative_if_needed(self, incoming_id)

func _on_generative_part_close_requested(part_id: String) -> void:
	_gen_helper._on_generative_part_close_requested(self, part_id)

func _apply_settings_to_generative_node(node: Node3D) -> void:
	_gen_helper._apply_settings_to_generative_node(self, node)

func _on_spatial_ui_action_triggered(part_id: String, action: Dictionary, collected_values: Dictionary, renderer_node: Variant) -> void:
	_gen_helper._on_spatial_ui_action_triggered(self, part_id, action, collected_values, renderer_node)

func _on_spatial_ui_edit_requested(part_id: String, _prior_spec: Dictionary, renderer_node: Variant) -> void:
	_gen_helper._on_spatial_ui_edit_requested(self, part_id, _prior_spec, renderer_node)

func _on_spatial_volume_callout_clicked(part_id: String, callout_id: String, payload: Dictionary) -> void:
	_gen_helper._on_spatial_volume_callout_clicked(self, part_id, callout_id, payload)

func _on_spatial_volume_sub_action(part_id: String, action: Dictionary) -> void:
	_gen_helper._on_spatial_volume_sub_action(self, part_id, action)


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
	_demo_helper.run_orchestrator_full_demo(self)

func _on_orchestrator_showcase_tick() -> void:
	_demo_helper._on_orchestrator_showcase_tick(self)

func _tour_step_demo_mode() -> void:
	_demo_helper._tour_step_demo_mode(self)

func _tour_step_refinement() -> void:
	_demo_helper._tour_step_refinement(self)

func _tour_step_layout_mode(mode: int) -> void:
	_demo_helper._tour_step_layout_mode(self, mode)

func _tour_step_nim() -> void:
	_demo_helper._tour_step_nim(self)

func _tour_step_ply() -> void:
	_demo_helper._tour_step_ply(self)

func _tour_step_note() -> void:
	_demo_helper._tour_step_note(self)

func _tour_apply_layout_mode(mode: int) -> void:
	_demo_helper._tour_apply_layout_mode(self, mode)

func _tour_mark_capability(cap_name: String) -> void:
	_demo_helper._tour_mark_capability(self, cap_name)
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
	_layout_helper.apply_device_profile(self, profile, animated)

func _apply_desktop_layout(tween: Tween) -> void:
	_layout_helper._apply_desktop_layout(self, tween)

func _apply_tablet_layout(tween: Tween) -> void:
	_layout_helper._apply_tablet_layout(self, tween)

func _apply_mobile_layout(tween: Tween) -> void:
	_layout_helper._apply_mobile_layout(self, tween)

func _apply_tv_layout(tween: Tween) -> void:
	_layout_helper._apply_tv_layout(self, tween)

func _apply_xr_layout(tween: Tween) -> void:
	_layout_helper._apply_xr_layout(self, tween)

func _animate_node(tween: Tween, node: Node3D, target_pos: Vector3, target_rot: Vector3, target_scale: Vector3) -> void:
	_layout_helper._animate_node(self, tween, node, target_pos, target_rot, target_scale)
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
	_mr_origin_initialized = false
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
##
## Cached: this used to run a full recursive tree scan from several per-frame
## paths (MR safeguard, deferred object queue). The cache revalidates the node
## and falls back to a fresh scan when it is freed or leaves the tree.
func _find_xr_camera() -> XRCamera3D:
	if not is_inside_tree():
		return null
	if _cached_xr_camera != null and is_instance_valid(_cached_xr_camera) and _cached_xr_camera.is_inside_tree():
		return _cached_xr_camera
	var matches := get_tree().root.find_children("*", "XRCamera3D", true, false)
	if matches.is_empty():
		return null
	_cached_xr_camera = matches[0] as XRCamera3D
	return _cached_xr_camera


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
		studio_2d.call("append_provider_log", "[%s] %s, %s" % [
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
	_voice_helper._on_gpt_live_tool_call(self, call_id, tool_name, arguments, transcript_panel)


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
	_voice_helper._on_live_json_updated(self, changed_keys, document, actor)

func _on_live_connection_state_changed(connected: bool, transcript_panel: Node) -> void:
	_voice_helper._on_live_connection_state_changed(self, connected, transcript_panel)

func _sync_gauge_update_to_live_model(changed_keys: PackedStringArray, document: Dictionary) -> void:
	_voice_helper._sync_gauge_update_to_live_model(self, changed_keys, document)

func _apply_live_rules_to_panels(rules: Dictionary) -> void:
	_voice_helper._apply_live_rules_to_panels(self, rules)
	if rules.has("hover_dwell_detail_sec") and _project_workspace != null and is_instance_valid(_project_workspace):
		var dwell_sec: float = float(rules.get("hover_dwell_detail_sec", 8.0))
		if _project_workspace.has_method("apply_interaction_rules"):
			_project_workspace.call("apply_interaction_rules", rules)
		var idea_map: Variant = _project_workspace.call("get_idea_map") if _project_workspace.has_method("get_idea_map") else null
		if idea_map is Node and is_instance_valid(idea_map) and (idea_map as Node).has_method("set_hover_dwell_delay_sec"):
			(idea_map as Node).call("set_hover_dwell_delay_sec", dwell_sec)
		var panels_v: Variant = _project_workspace.get("_panels")
		if panels_v is Dictionary:
			for pv in (panels_v as Dictionary).values():
				if pv is Node and is_instance_valid(pv) and (pv as Node).has_method("apply_interaction_rules"):
					(pv as Node).call("apply_interaction_rules", rules)

func _apply_all_spatial_settings(settings: Dictionary, changed_keys: PackedStringArray = PackedStringArray()) -> void:
	_voice_helper._apply_all_spatial_settings(self, settings, changed_keys)

func _set_right_hand_gauges_ui(ui_action: String) -> void:
	_voice_helper._set_right_hand_gauges_ui(self, ui_action)

func apply_voice_settings_command(utterance: String, _source: String = "voice") -> Dictionary:
	return _voice_helper.apply_voice_settings_command(self, utterance, _source)

func apply_structured_settings_tool(arguments: Dictionary) -> Dictionary:
	return _voice_helper.apply_structured_settings_tool(self, arguments)

func _on_gpt_live_user_transcript(text: String, transcript_panel: Node) -> void:
	if not text.strip_edges().is_empty():
		show_caption(text, {"speaker": "Vos"})
	_voice_helper._on_gpt_live_user_transcript(self, text, transcript_panel)

func _consume_voice_settings_dedup(arguments: Dictionary) -> Dictionary:
	return _voice_helper._consume_voice_settings_dedup(self, arguments)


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


# --- Hand Gesture Library & InteractionRouter Wiring -----------------------

func get_space_controller() -> SpatialSpaceController:
	return _space


func get_launcher_volume() -> Node3D:
	return _launcher


func _on_xr_hand_template_pose_changed(hand: int, template_name: String, confidence: float) -> void:
	if _xr_manager == null or not _xr_manager.has_method("get_interaction_router"):
		return
	var router: Variant = _xr_manager.call("get_interaction_router")
	if router == null or not router.has_method("route_template_pose"):
		return
	var routed: Dictionary = router.call("route_template_pose", hand, template_name, confidence)
	if bool(routed.get("acted", false)):
		_voice_helper.handle_gesture_intent(self, routed)


func _on_xr_hand_body_pose_event(hand: int, pose_name: String, phase: String, info: Dictionary) -> void:
	if _xr_manager == null or not _xr_manager.has_method("get_interaction_router"):
		return
	var router: Variant = _xr_manager.call("get_interaction_router")
	if router == null or not router.has_method("route_body_pose"):
		return
	var routed: Dictionary = router.call("route_body_pose", hand, pose_name, phase, info)
	if bool(routed.get("acted", false)):
		_voice_helper.handle_gesture_intent(self, routed)


func _ensure_gesture_lab_window() -> Node3D:
	if _gesture_lab_window != null and is_instance_valid(_gesture_lab_window):
		return _gesture_lab_window
	_gesture_lab_window = PANEL_SCENE.instantiate() as Node3D
	if _gesture_lab_window == null:
		return null
	_gesture_lab_window.name = "GestureLabWindow"
	_gesture_lab_window.visible = false
	if _gesture_lab_window.get("panel_size") != null:
		_gesture_lab_window.set("panel_size", Vector2(0.76, 0.52))
	_workspace_spatial_parent().add_child(_gesture_lab_window)
	if _gesture_lab_window.has_signal("close_requested"):
		_gesture_lab_window.connect("close_requested", func() -> void: _gesture_lab_window.visible = false)
	var content: Control = _ensure_panel_content_root(_gesture_lab_window)
	if content == null:
		return _gesture_lab_window
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	content.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)
	var title := Label.new()
	title.text = "Gestos Lab"
	title.add_theme_font_size_override("font_size", 24)
	col.add_child(title)
	var desc := Label.new()
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 14)
	desc.text = "Ocho poses manuales y poses corporales integradas al escritorio.\nVictoria: Voz. Pulgar arriba: Confirmar. Pulgar abajo: Deshacer.\nStop: Pausa. Mano arriba: Menú."
	col.add_child(desc)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	var toggle_tpl := Button.new()
	toggle_tpl.text = "Toggle Catálogo Poses"
	toggle_tpl.custom_minimum_size = Vector2(200, 48)
	toggle_tpl.pressed.connect(func() -> void:
		var smgr := get_settings_manager()
		if smgr != null:
			var next_val: bool = not smgr.get_rule_bool("pose_library_enabled")
			smgr.set_rule("pose_library_enabled", next_val, true, "user")
			_status("Catálogo de poses: %s" % ("ON" if next_val else "OFF"))
	)
	row.add_child(toggle_tpl)
	var toggle_body := Button.new()
	toggle_body.text = "Toggle Poses Corporales"
	toggle_body.custom_minimum_size = Vector2(200, 48)
	toggle_body.pressed.connect(func() -> void:
		var smgr := get_settings_manager()
		if smgr != null:
			var next_val: bool = not smgr.get_rule_bool("body_poses_enabled")
			smgr.set_rule("body_poses_enabled", next_val, true, "user")
			_status("Poses corporales: %s" % ("ON" if next_val else "OFF"))
	)
	row.add_child(toggle_body)
	return _gesture_lab_window
