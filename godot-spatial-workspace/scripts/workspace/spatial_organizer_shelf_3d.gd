class_name SpatialOrganizerShelf3D
extends "res://scripts/ui/spatial_volume_root.gd"
## VisionOS Obsidian-Glass organizer shelf ("Bandeja").
##
## A 3D volume rendered from a 680x360 SubViewport (2D GUI through
## SpatialViewportBridge) that lists project windows/volumes/notes as compact
## cards, lets the user stow/unstow them, filter them and drop any window or 3D
## volume onto the shelf to save it. Movement uses the shared visionOS bottom
## GrabBar + CloseOrb chrome (SpatialSurfaceChrome): pinch/grip the GrabBar to
## drag the shelf in 6DoF (gently facing the camera), click CloseOrb to hide.

signal card_selected(card_id: String, title: String, badge: String, summary: String)
signal gallery_closed()
signal drag_ended()
signal item_stowed(item_id: String, meta: Dictionary)
signal item_unstowed(item_id: String, drop_pos: Vector3)
signal stow_requested_for_id(item_id: String)

const VisionOSThemeScript := preload("res://scripts/ui/visionos_theme.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const HoverDwellScript := preload("res://scripts/ui/spatial_hover_dwell.gd")
const SpatialViewportBridgeScript := preload("res://scripts/ui/spatial_viewport_bridge.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")

# --- Panel / viewport geometry ----------------------------------------------
const VIEWPORT_SIZE := Vector2i(680, 360)
const CARD_WIDTH := 132.0
const CARD_MIN_HEIGHT := 176.0
const CARD_GAP := 10.0
const VISIBLE_CARD_SLOTS := 4
const ARROW_WIDTH := 48.0
const REVEAL_SEC := 0.14
const GRAB_COLLISION_LAYER := 2
## Visible idle shelf content pulses a single UPDATE_ONCE at this period (2 Hz)
## instead of rendering its 680x360 UI every frame.
const IDLE_VIEWPORT_REFRESH_SEC := 0.5

# --- Drag tuning ------------------------------------------------------------
const PINCH_DRAG_THRESHOLD := 0.022
const SINGLE_DRAG_DEADZONE_M := 0.022
const GRAB_BAR_POSITION := Vector3(0.0, -0.224, 0.016)
const GRAB_BAR_WIDTH := 0.24
const GRAB_BAR_COLLIDER_WIDTH := 0.26
const GRAB_BAR_RADIUS := 0.007
const CLOSE_ORB_OFFSET_X := 0.042

# --- Drop zone bounds (local shelf space) -----------------------------------
const DROP_ZONE_HALF_X := 0.42
const DROP_ZONE_HALF_Y := 0.26
const DROP_ZONE_HALF_Z := 0.30

# --- visionOS Obsidian Glass palette ----------------------------------------
const SHELL_COLOR := Color(0.1098, 0.0941, 0.1255, 0.94)      # #1C1820 @ 0.94
const WELL_COLOR := Color(0.0902, 0.0745, 0.1137, 1.0)       # #17131D
const CARD_COLOR := Color(0.1490, 0.1333, 0.1647, 1.0)       # #26222A
const CARD_HOVER_COLOR := Color(0.1804, 0.1608, 0.1961, 1.0)
const CARD_PRESSED_COLOR := Color(0.2196, 0.1255, 0.1529, 1.0)
const SPECULAR_BORDER := Color(0.1882, 0.1647, 0.2118, 1.0)  # #302A36
const ACCENT := Color(1.0, 0.1882, 0.2824, 1.0)              # #FF3048
const ACCENT_HOVER := Color(1.0, 0.3020, 0.3804, 1.0)        # #FF4D61
const ACTIVE_CHIP_TINT := Color(0.2275, 0.0863, 0.1255, 1.0) # #3A1620
const ACCENT_TEXT := Color(1.0, 0.5412, 0.5961, 1.0)         # #FF8A98
const TEXT_PRIMARY := Color(0.9490, 0.9412, 0.9608, 1.0)     # #F2F0F5
const TEXT_SECONDARY := Color(0.6980, 0.6745, 0.7294, 1.0)   # #B2ACBA
const TEXT_MUTED := Color(0.6039, 0.5804, 0.6510, 1.0)       # #9A94A6 (TEXT_MUTED_AA)
const DROP_HALO_COLOR := Color(1.0, 0.19, 0.28, 0.82)

const ALLOWED_KINDS: PackedStringArray = [
	"web", "map", "dynui", "chat", "pdf", "volume", "window", "note",
]

@export var panel_size: Vector2 = Vector2(0.68, 0.36)

# --- Scene nodes ------------------------------------------------------------
var _scene_built: bool = false
var _ui_built: bool = false
var _viewport: SubViewport = null
var _root: Control = null
var _shell: PanelContainer = null
var _surface: MeshInstance3D = null
var _surface_material: StandardMaterial3D = null
var _collider: Area3D = null
var _bridge: Node = null
var _drop_halo: Node3D = null
var _drop_banner: PanelContainer = null
var _drop_banner_label: Label = null

# --- 2D chrome --------------------------------------------------------------
var _title_label: Label = null
var _count_pill: PanelContainer = null
var _count_label: Label = null
var _filter_row: HBoxContainer = null
var _filter_buttons: Dictionary = {}
var _prev_arrow: Button = null
var _next_arrow: Button = null
var _card_scroll: ScrollContainer = null
var _card_row: HBoxContainer = null
var _footer_strip: PanelContainer = null
var _detail_strip: PanelContainer = null
var _detail_label: Label = null
var _filter_tween: Tween = null
var _detail_tween: Tween = null

# --- Data -------------------------------------------------------------------
var _entries: Array[Dictionary] = []
var _filter_mode: String = "all"
var _project_mode: bool = false
var _scroll_target_px: float = 0.0
var _drop_hover_active: bool = false
var _drop_hover_title: String = ""

# --- Hover dwell ------------------------------------------------------------
var _hover_dwell: HoverDwellScript = null
var _panel_hovered: bool = false
var _focus_inside: bool = false

# --- Drag / chrome state ----------------------------------------------------
var _xr_cache: Node = null
var _dragging: bool = false
var _drag_hand: int = -1
var _direct_grab: bool = false
var _use_pinch: bool = false
var _drag_depth: float = 1.0
var _drag_offset: Vector3 = Vector3.ZERO
var _drag_unlocked: bool = false
var _drag_start_point: Vector3 = Vector3.ZERO
var _pending_pinch_hand: int = -1
var _pending_pinch_start: Vector3 = Vector3.ZERO
var _pending_pinch_hit: Vector3 = Vector3.ZERO
var _pending_pinch_direct: bool = false
var _pending_pinch_depth: float = 0.0


func _init() -> void:
	_hover_dwell = HoverDwellScript.new()
	_hover_dwell.brief_hover_changed.connect(_on_brief_hover_changed)
	_hover_dwell.detail_expanded_changed.connect(_on_detail_expanded_changed)


func _ready() -> void:
	_build_scene_nodes()
	_build_ui()
	_sync_colliders_enabled()
	_refresh_ui(true)
	_update_filter_reveal(true)
	_set_detail_strip_expanded(is_detail_expanded(), true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED:
		_sync_colliders_enabled()
		if is_inside_tree() and not is_visible_in_tree():
			_cancel_drag()


func _process(delta: float) -> void:
	_sync_viewport_rendering(delta)
	if not visible:
		return
	if not is_inside_tree():
		return
	if not is_visible_in_tree():
		_cancel_drag()
		return
	_update_dwell(delta)
	var xr: Node = _get_xr_manager()
	if xr == null:
		return
	var chrome_state: Dictionary = get_surface_chrome().update_interaction(xr, self, _dragging, false)
	if bool(chrome_state.get("close_requested", false)):
		_close_shelf()
		return
	_process_drag(delta)


# ============================================================================
# Public API (locked contract)
# ============================================================================

## Rebuilds the shelf entries from project cards. Accepts dicts with
## { id, item_id, title, badge, summary, kind, stowed, open, saved_transform }.
## Existing stowed/open/saved_transform state is preserved unless explicitly
## passed in the incoming dict.
func set_project_cards(cards: Array, project_mode: bool = true) -> void:
	_project_mode = project_mode
	var existing_by_id: Dictionary = {}
	for entry in _entries:
		var existing_id: String = String(entry.get("id", ""))
		if not existing_id.is_empty():
			existing_by_id[existing_id] = entry
	var rebuilt: Array[Dictionary] = []
	var seen: Dictionary = {}
	for raw_v: Variant in cards:
		if not (raw_v is Dictionary):
			continue
		var raw: Dictionary = raw_v as Dictionary
		var id: String = _extract_id(raw)
		if id.is_empty() or seen.has(id):
			continue
		seen[id] = true
		var existing: Dictionary = {}
		if existing_by_id.has(id) and existing_by_id[id] is Dictionary:
			existing = existing_by_id[id] as Dictionary
		var merged: Dictionary = raw.duplicate(true)
		if not merged.has("id"):
			merged["id"] = id
		if not raw.has("stowed") and existing.has("stowed"):
			merged["stowed"] = bool(existing.get("stowed", false))
		if not raw.has("open") and existing.has("open"):
			merged["open"] = bool(existing.get("open", false))
		if bool(merged.get("stowed", false)) and not raw.has("open"):
			merged["open"] = false
		if not raw.has("saved_transform") and existing.has("saved_transform"):
			var saved_v: Variant = existing.get("saved_transform", {})
			if saved_v is Dictionary:
				merged["saved_transform"] = (saved_v as Dictionary).duplicate(true)
		rebuilt.append(_normalize_entry(merged, existing))
	_entries = rebuilt
	_refresh_ui(true)


func get_card_count() -> int:
	return _entries.size()


## Steps the horizontal card strip by whole cards (negative = previous).
func step_card(offset_delta: int = 1) -> void:
	if offset_delta == 0:
		return
	var step_px: float = CARD_WIDTH + CARD_GAP
	_scroll_target_px = clampf(_scroll_target_px + float(offset_delta) * step_px, 0.0, _max_scroll_px())
	_apply_scroll_offset()
	_request_viewport_redraw()


func is_dragging() -> bool:
	return _dragging


## Replaces/updates the entry list with full entry dicts:
## { id, title, kind, badge, summary, stowed, open, saved_transform }.
func sync_entries(entries: Array[Dictionary]) -> void:
	var existing_by_id: Dictionary = {}
	for entry in _entries:
		var existing_id: String = String(entry.get("id", ""))
		if not existing_id.is_empty():
			existing_by_id[existing_id] = entry
	var rebuilt: Array[Dictionary] = []
	var seen: Dictionary = {}
	for raw: Dictionary in entries:
		if raw == null:
			continue
		var id: String = _extract_id(raw)
		if id.is_empty() or seen.has(id):
			continue
		seen[id] = true
		var existing: Dictionary = {}
		if existing_by_id.has(id) and existing_by_id[id] is Dictionary:
			existing = existing_by_id[id] as Dictionary
		var merged: Dictionary = raw.duplicate(true)
		if not merged.has("id"):
			merged["id"] = id
		rebuilt.append(_normalize_entry(merged, existing))
	_entries = rebuilt
	_refresh_ui(false)


## Marks an entry as stowed (or inserts it from meta if not present), refreshes
## the UI and emits item_stowed(item_id, entry_dict).
func stow_entry(item_id: String, meta: Dictionary = {}) -> Dictionary:
	var id: String = item_id.strip_edges()
	if id.is_empty():
		return {"ok": false, "error": "invalid_id", "id": item_id}
	var idx: int = _find_entry_index(id)
	if idx < 0:
		var raw: Dictionary = {}
		if meta != null:
			raw = meta.duplicate(true)
		raw["id"] = id
		raw["stowed"] = true
		raw["open"] = false
		_entries.append(_normalize_entry(raw))
		idx = _entries.size() - 1
	else:
		var cur: Dictionary = _entries[idx]
		cur["stowed"] = true
		cur["open"] = false
		if meta != null:
			if meta.has("title"):
				cur["title"] = String(meta.get("title", cur.get("title", id)))
			if meta.has("kind"):
				cur["kind"] = _normalize_kind(String(meta.get("kind", cur.get("kind", "window"))))
			if meta.has("badge"):
				cur["badge"] = String(meta.get("badge", cur.get("badge", "")))
			if meta.has("summary"):
				cur["summary"] = String(meta.get("summary", cur.get("summary", "")))
			if meta.has("saved_transform"):
				var saved_v: Variant = meta.get("saved_transform", {})
				if saved_v is Dictionary:
					cur["saved_transform"] = (saved_v as Dictionary).duplicate(true)
		_entries[idx] = cur
	var entry_copy: Dictionary = (_entries[idx] as Dictionary).duplicate(true)
	_refresh_ui(false)
	item_stowed.emit(id, entry_copy)
	return {"ok": true, "id": id, "stowed": true}


## Marks an entry as active again, refreshes the UI and emits
## item_unstowed(item_id, drop_world_pos).
func unstow_entry(item_id: String, drop_world_pos: Vector3 = Vector3.INF) -> Dictionary:
	var id: String = item_id.strip_edges()
	var idx: int = _find_entry_index(id)
	if idx < 0:
		return {"ok": false, "error": "entry_not_found", "id": item_id}
	var cur: Dictionary = _entries[idx]
	cur["stowed"] = false
	cur["open"] = true
	_entries[idx] = cur
	_refresh_ui(false)
	item_unstowed.emit(id, drop_world_pos)
	return {"ok": true, "id": id, "stowed": false}


func remove_entry(item_id: String) -> void:
	var idx: int = _find_entry_index(item_id)
	if idx < 0:
		return
	_entries.remove_at(idx)
	_refresh_ui(false)


func is_stowed(item_id: String) -> bool:
	var idx: int = _find_entry_index(item_id)
	if idx < 0:
		return false
	return bool(_entries[idx].get("stowed", false))


func get_stowed_ids() -> Array[String]:
	var out: Array[String] = []
	for entry in _entries:
		if bool(entry.get("stowed", false)):
			out.append(String(entry.get("id", "")))
	return out


func get_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _entries:
		var copy: Dictionary = entry.duplicate(true)
		out.append(copy)
	return out


## Filter modes: "all" | "stowed" | "active" | "volumes".
## Anything invalid falls back to "all".
func set_filter(filter_mode: String) -> void:
	var mode: String = filter_mode.strip_edges().to_lower()
	if mode != "stowed" and mode != "active" and mode != "volumes":
		mode = "all"
	if _filter_mode == mode:
		_refresh_filter_buttons()
		_refresh_dwell_detail()
		return
	_filter_mode = mode
	_refresh_ui(true)


func get_filter() -> String:
	return _filter_mode


## True iff world_pos (converted to shelf-local space) lies inside the drop
## zone box around the shelf and the shelf is visible.
func is_point_in_drop_zone(world_pos: Vector3) -> bool:
	if not _is_effectively_visible():
		return false
	if not world_pos.is_finite():
		return false
	var local: Vector3
	if is_inside_tree():
		local = to_local(world_pos)
	else:
		local = transform.affine_inverse() * world_pos
	return absf(local.x) <= DROP_ZONE_HALF_X and absf(local.y) <= DROP_ZONE_HALF_Y and absf(local.z) <= DROP_ZONE_HALF_Z


## Toggles the 3D DropHalo border and the in-viewport crimson drop banner.
func set_drop_hover_target(title: String, active: bool) -> void:
	_drop_hover_active = active
	_drop_hover_title = title if active else ""
	if _drop_halo != null and is_instance_valid(_drop_halo):
		_drop_halo.visible = active
	if _drop_banner != null and is_instance_valid(_drop_banner):
		_drop_banner.visible = active
	if _drop_banner_label != null and is_instance_valid(_drop_banner_label):
		if active:
			var clean_title: String = title.strip_edges()
			if clean_title.is_empty():
				_drop_banner_label.text = "Soltá para guardar"
			else:
				_drop_banner_label.text = "Soltá para guardar: %s" % clean_title
		else:
			_drop_banner_label.text = ""
	_sync_viewport_rendering()


func get_shelf_state() -> Dictionary:
	var stowed_ids: Array[String] = get_stowed_ids()
	var counts: Dictionary = _counts()
	return {
		"visible": visible,
		"filter": _filter_mode,
		"total_count": _entries.size(),
		"stowed_count": stowed_ids.size(),
		"active_count": int(counts.get("active", 0)),
		"stowed_ids": stowed_ids,
		"drop_hover_active": _drop_hover_active,
		"entries": get_entries(),
	}


func get_dwell_state() -> String:
	if _hover_dwell == null:
		return "rest"
	return _hover_dwell.get_state_name()


func is_detail_expanded() -> bool:
	return _hover_dwell != null and _hover_dwell.is_detail_expanded()


# --- Dwell / focus test helpers (mirror ContextChrome / IdeaGraph3D) --------

func set_hover_dwell_delay_sec(sec: float) -> void:
	if _hover_dwell != null:
		_hover_dwell.set_detail_delay_sec(sec)


func set_detail_expanded(expanded: bool, reason: String = "api") -> void:
	if _hover_dwell == null:
		return
	_hover_dwell.set_focused_detail(expanded, reason)
	_refresh_dwell_detail()
	_update_filter_reveal()
	_set_detail_strip_expanded(_hover_dwell.is_detail_expanded())


func set_hovered_for_test(hovering: bool) -> void:
	_panel_hovered = hovering
	if _hover_dwell != null:
		_hover_dwell.set_hovering(hovering, _current_pointer_px())
	_update_filter_reveal()


func advance_hover_dwell_for_test(delta: float, pointer_px: Vector2 = Vector2(-1.0, -1.0)) -> String:
	if _hover_dwell == null:
		return "rest"
	_panel_hovered = true
	if not _hover_dwell.is_hovering():
		_hover_dwell.set_hovering(true, pointer_px)
	_hover_dwell.step(delta, pointer_px)
	_refresh_dwell_detail()
	_update_filter_reveal()
	return _hover_dwell.get_state_name()


# ============================================================================
# Scene construction
# ============================================================================

func _build_scene_nodes() -> void:
	if _scene_built:
		return
	_scene_built = true

	_viewport = SubViewport.new()
	_viewport.name = "PanelViewport"
	_viewport.size = VIEWPORT_SIZE
	_viewport.transparent_bg = true
	_viewport.handle_input_locally = true
	_viewport.gui_embed_subwindows = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.msaa_2d = Viewport.MSAA_DISABLED
	_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_viewport)
	_shelf_viewport_shown = false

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
	_surface_material = StandardMaterial3D.new()
	_surface_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_surface_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_surface_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_surface_material.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
	_surface_material.albedo_texture = _viewport.get_texture()
	_surface_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_surface.material_override = _surface_material
	_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_surface)

	_collider = Area3D.new()
	_collider.name = "PanelCollider"
	_collider.collision_layer = GRAB_COLLISION_LAYER
	_collider.collision_mask = 0
	_collider.monitorable = true
	_collider.monitoring = false
	var col_shape := CollisionShape3D.new()
	col_shape.name = "ColliderShape"
	var box := BoxShape3D.new()
	box.size = Vector3(panel_size.x, panel_size.y, 0.02)
	col_shape.shape = box
	_collider.add_child(col_shape)
	add_child(_collider)

	_bridge = SpatialViewportBridgeScript.new() as Node
	_bridge.name = "Bridge"
	_bridge.set("sub_viewport_path", NodePath("../PanelViewport"))
	_bridge.set("surface_path", NodePath("../PanelSurface"))
	_bridge.set("collider_path", NodePath("../PanelCollider"))
	add_child(_bridge)
	if _bridge.has_signal("hover_changed") and not _bridge.is_connected("hover_changed", Callable(self, "_on_bridge_hover_changed")):
		_bridge.connect("hover_changed", Callable(self, "_on_bridge_hover_changed"))

	_build_drop_halo()

	var chrome_root: Node3D = setup_volume_chrome(
		GRAB_BAR_POSITION,
		GRAB_BAR_WIDTH,
		GRAB_BAR_COLLIDER_WIDTH,
		true,
		GRAB_BAR_RADIUS,
		CLOSE_ORB_OFFSET_X
	)
	if chrome_root != null:
		chrome_root.name = "GrabBar"


func _build_drop_halo() -> void:
	_drop_halo = Node3D.new()
	_drop_halo.name = "DropHalo"
	_drop_halo.position = Vector3(0.0, 0.0, 0.008)
	_drop_halo.visible = false
	add_child(_drop_halo)

	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	halo_mat.albedo_color = DROP_HALO_COLOR

	var thickness: float = 0.008
	var half_x: float = panel_size.x * 0.5
	var half_y: float = panel_size.y * 0.5
	var bar_defs: Array[Dictionary] = [
		{
			"node_name": "HaloTop",
			"bar_size": Vector2(panel_size.x + thickness * 2.0, thickness),
			"bar_pos": Vector3(0.0, half_y + thickness * 0.5, 0.0),
		},
		{
			"node_name": "HaloBottom",
			"bar_size": Vector2(panel_size.x + thickness * 2.0, thickness),
			"bar_pos": Vector3(0.0, -half_y - thickness * 0.5, 0.0),
		},
		{
			"node_name": "HaloLeft",
			"bar_size": Vector2(thickness, panel_size.y + thickness * 2.0),
			"bar_pos": Vector3(-half_x - thickness * 0.5, 0.0, 0.0),
		},
		{
			"node_name": "HaloRight",
			"bar_size": Vector2(thickness, panel_size.y + thickness * 2.0),
			"bar_pos": Vector3(half_x + thickness * 0.5, 0.0, 0.0),
		},
	]
	for def: Dictionary in bar_defs:
		var bar := MeshInstance3D.new()
		bar.name = String(def.get("node_name", "HaloBar"))
		var bar_quad := QuadMesh.new()
		var bar_size: Vector2 = def.get("bar_size", Vector2.ONE) as Vector2
		bar_quad.size = bar_size
		bar.mesh = bar_quad
		bar.material_override = halo_mat
		bar.position = def.get("bar_pos", Vector3.ZERO) as Vector3
		bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_drop_halo.add_child(bar)


var _shelf_viewport_shown: bool = false
var _shelf_viewport_active: bool = false
var _shelf_viewport_idle_timer: float = 0.0
var _shelf_viewport_mode_applied: int = -1
var _culling_suspended: bool = false


## Suspends/restores the shelf SubViewport without changing colliders, drag
## state or logical visibility. Driven by SpatialVisibilityCuller.
func set_culling_suspended(suspended: bool) -> void:
	if _culling_suspended == suspended:
		return
	_culling_suspended = suspended
	_sync_viewport_rendering(0.0)


func is_culling_suspended() -> bool:
	return _culling_suspended


func is_culling_exempt() -> bool:
	if _dragging or _drop_hover_active or _panel_hovered or _focus_inside:
		return true
	if _hover_dwell != null and (
		_hover_dwell.is_hovering()
		or _hover_dwell.is_brief_hover_active()
		or _hover_dwell.is_detail_expanded()
	):
		return true
	return false


func get_culling_local_aabb() -> AABB:
	var w: float = maxf(panel_size.x, 0.1)
	var h: float = maxf(panel_size.y, 0.1)
	return AABB(Vector3(-w * 0.5, -h * 0.5, -0.08), Vector3(w, h, 0.16))


## True while the shelf UI can change on its own or under the pointer: hover,
## dwell reveal, drag, keyboard focus and drop-target feedback.
func _shelf_needs_active_render() -> bool:
	if _dragging or _drop_hover_active or _panel_hovered or _focus_inside:
		return true
	if _hover_dwell != null and (
		_hover_dwell.is_hovering()
		or _hover_dwell.is_brief_hover_active()
		or _hover_dwell.is_detail_expanded()
	):
		return true
	return false


func _apply_shelf_viewport_mode(mode: SubViewport.UpdateMode, force: bool = false) -> void:
	if _viewport == null or not is_instance_valid(_viewport):
		return
	if not force and int(mode) == _shelf_viewport_mode_applied:
		return
	_shelf_viewport_mode_applied = int(mode)
	_viewport.render_target_update_mode = mode


## Keeps the shelf viewport in sync with the real visibility of the node.
## `is_visible_in_tree()` is the source of truth (hidden ancestors included),
## so a closed gallery never keeps its UI rendering: it used to start in
## UPDATE_ONCE and never be disabled because the cached shown state already
## matched the hidden state. Visible idle content pulses at 2 Hz; hover, dwell,
## drag and drop feedback keep it at full rate.
func _sync_viewport_rendering(delta: float = 0.0) -> void:
	if _viewport == null or not is_instance_valid(_viewport):
		return
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	if not vis or _culling_suspended:
		_shelf_viewport_shown = false
		_shelf_viewport_active = false
		_shelf_viewport_idle_timer = 0.0
		_apply_shelf_viewport_mode(SubViewport.UPDATE_DISABLED)
		return
	var active := _shelf_needs_active_render()
	if not _shelf_viewport_shown or active != _shelf_viewport_active:
		_shelf_viewport_shown = true
		_shelf_viewport_active = active
		_shelf_viewport_idle_timer = 0.0
		_apply_shelf_viewport_mode(SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_ONCE)
		return
	if active:
		return
	_shelf_viewport_idle_timer += delta
	if _shelf_viewport_idle_timer >= IDLE_VIEWPORT_REFRESH_SEC:
		_shelf_viewport_idle_timer = 0.0
		# The previous UPDATE_ONCE may already have been consumed by the
		# viewport, so the pulse is always re-applied.
		_apply_shelf_viewport_mode(SubViewport.UPDATE_ONCE, true)


## Re-renders the shelf once after a UI state change while idle.
func _request_viewport_redraw() -> void:
	if _culling_suspended:
		return
	if _viewport == null or not is_instance_valid(_viewport):
		return
	var vis: bool = is_visible_in_tree() if is_inside_tree() else visible
	if not vis:
		return
	_shelf_viewport_idle_timer = 0.0
	_apply_shelf_viewport_mode(SubViewport.UPDATE_ALWAYS if _shelf_viewport_active else SubViewport.UPDATE_ONCE, true)


func _sync_colliders_enabled() -> void:
	var active: bool = is_visible_in_tree() if is_inside_tree() else visible
	if _collider != null and is_instance_valid(_collider):
		_collider.collision_layer = GRAB_COLLISION_LAYER if active else 0
		_collider.monitorable = active
	get_surface_chrome().set_colliders_enabled(active)


# ============================================================================
# 2D UI construction
# ============================================================================

func _build_ui() -> void:
	if _ui_built or _root == null or not is_instance_valid(_root):
		return
	if _root.get_child_count() > 0:
		_ui_built = true
		return
	_ui_built = true

	_shell = PanelContainer.new()
	_shell.name = "Shell"
	_shell.mouse_filter = Control.MOUSE_FILTER_STOP
	_shell.add_theme_stylebox_override(
		"panel",
		_flat_style(SHELL_COLOR, SPECULAR_BORDER, 26, Vector4(16.0, 10.0, 16.0, 10.0), 1)
	)
	_root.add_child(_shell)
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var main_col := VBoxContainer.new()
	main_col.name = "MainColumn"
	main_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_col.add_theme_constant_override("separation", 4)
	_shell.add_child(main_col)

	# --- Header ---------------------------------------------------------------
	var header := HBoxContainer.new()
	header.name = "Header"
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 10)
	header.custom_minimum_size = Vector2(0.0, 30.0)
	main_col.add_child(header)

	_title_label = _make_label("Bandeja", 18, TEXT_PRIMARY)
	_title_label.name = "HeaderTitle"
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_title_label.clip_text = true
	_title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_title_label)

	_count_pill = PanelContainer.new()
	_count_pill.name = "CountPill"
	_count_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_count_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_count_pill.add_theme_stylebox_override(
		"panel",
		_flat_style(WELL_COLOR, SPECULAR_BORDER, 999, Vector4(10.0, 3.0, 10.0, 3.0), 1)
	)
	header.add_child(_count_pill)

	_count_label = _make_label("0 guardadas, 0 activas", 14, TEXT_SECONDARY)
	_count_label.name = "CountLabel"
	_count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_count_pill.add_child(_count_label)

	# --- Contextual filter row (opacity-revealed, static height) ------------
	_filter_row = HBoxContainer.new()
	_filter_row.name = "FilterRow"
	_filter_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_filter_row.add_theme_constant_override("separation", 8)
	_filter_row.custom_minimum_size = Vector2(0.0, 48.0)
	_filter_row.modulate.a = 0.0
	main_col.add_child(_filter_row)

	var filter_defs: Array[Array] = [
		["all", "Todo", "FilterAll"],
		["stowed", "Guardadas", "FilterStowed"],
		["volumes", "Volúmenes", "FilterVolumes"],
		["active", "En escena", "FilterActive"],
	]
	for def: Array in filter_defs:
		var mode: String = String(def[0])
		var btn := Button.new()
		btn.name = String(def[2])
		btn.text = String(def[1])
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.custom_minimum_size = Vector2(0.0, 48.0)
		btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		btn.add_theme_font_size_override("font_size", 14)
		btn.pressed.connect(_on_filter_pressed.bind(mode))
		_filter_row.add_child(btn)
		_filter_buttons[mode] = btn

	# --- Horizontal card strip ----------------------------------------------
	var strip_row := HBoxContainer.new()
	strip_row.name = "CardStripRow"
	strip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip_row.add_theme_constant_override("separation", 6)
	strip_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_col.add_child(strip_row)

	_prev_arrow = _make_arrow_button("PrevCardButton", "‹", "Anterior")
	_prev_arrow.pressed.connect(_on_arrow_pressed.bind(-1))
	strip_row.add_child(_prev_arrow)

	_card_scroll = ScrollContainer.new()
	_card_scroll.name = "CardScroll"
	_card_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_card_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_scroll.clip_contents = true
	_card_scroll.focus_mode = Control.FOCUS_NONE
	strip_row.add_child(_card_scroll)

	_card_row = HBoxContainer.new()
	_card_row.name = "CardRow"
	_card_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_row.add_theme_constant_override("separation", int(CARD_GAP))
	_card_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_row.custom_minimum_size = Vector2(0.0, CARD_MIN_HEIGHT)
	_card_scroll.add_child(_card_row)

	_next_arrow = _make_arrow_button("NextCardButton", "›", "Siguiente")
	_next_arrow.pressed.connect(_on_arrow_pressed.bind(1))
	strip_row.add_child(_next_arrow)

	# --- Empty / drop hint footer strip -------------------------------------
	_footer_strip = PanelContainer.new()
	_footer_strip.name = "DropHintStrip"
	_footer_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_footer_strip.custom_minimum_size = Vector2(0.0, 26.0)
	_footer_strip.add_theme_stylebox_override(
		"panel",
		_flat_style(WELL_COLOR, Color(0.0, 0.0, 0.0, 0.0), 10, Vector4(10.0, 3.0, 10.0, 3.0), 0)
	)
	main_col.add_child(_footer_strip)

	var hint_label := _make_label("Arrastrá cualquier ventana o volumen 3D aquí para guardarlo", 11, TEXT_SECONDARY)
	hint_label.name = "DropHintLabel"
	hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hint_label.clip_text = true
	hint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_footer_strip.add_child(hint_label)

	# --- Compact +8s dwell detail strip (opacity-revealed) ------------------
	_detail_strip = PanelContainer.new()
	_detail_strip.name = "DwellDetailStrip"
	_detail_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_strip.custom_minimum_size = Vector2(0.0, 34.0)
	_detail_strip.modulate.a = 0.0
	_detail_strip.add_theme_stylebox_override(
		"panel",
		_flat_style(WELL_COLOR, SPECULAR_BORDER, 12, Vector4(10.0, 4.0, 10.0, 4.0), 1)
	)
	main_col.add_child(_detail_strip)

	var detail_row := HBoxContainer.new()
	detail_row.name = "DwellDetailRow"
	detail_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_row.add_theme_constant_override("separation", 8)
	_detail_strip.add_child(detail_row)

	var dwell_tag := _make_label("Detalle", 14, TEXT_SECONDARY)
	dwell_tag.name = "DwellTag"
	dwell_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	detail_row.add_child(dwell_tag)

	_detail_label = _make_label("", 12, TEXT_SECONDARY)
	_detail_label.name = "DwellDetailLabel"
	_detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_detail_label.clip_text = true
	_detail_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	detail_row.add_child(_detail_label)

	# --- Crimson drop banner overlay (in-viewport) --------------------------
	_drop_banner = PanelContainer.new()
	_drop_banner.name = "DropBanner"
	_drop_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drop_banner.z_index = 30
	_drop_banner.visible = false
	_drop_banner.anchor_left = 0.14
	_drop_banner.anchor_right = 0.86
	_drop_banner.anchor_top = 0.0
	_drop_banner.anchor_bottom = 0.0
	_drop_banner.offset_left = 0.0
	_drop_banner.offset_right = 0.0
	_drop_banner.offset_top = 42.0
	_drop_banner.offset_bottom = 82.0
	_drop_banner.add_theme_stylebox_override(
		"panel",
		_flat_style(
			Color(1.0, 0.19, 0.28, 0.92),
			Color(1.0, 0.55, 0.62, 0.85),
			999,
			Vector4(18.0, 6.0, 18.0, 6.0),
			1
		)
	)
	_root.add_child(_drop_banner)

	_drop_banner_label = _make_label("", 14, Color(1.0, 0.98, 0.98, 1.0))
	_drop_banner_label.name = "DropBannerLabel"
	_drop_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drop_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_drop_banner_label.clip_text = true
	_drop_banner_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_drop_banner.add_child(_drop_banner_label)


func _make_label(text: String, font_size: int, color: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", maxi(font_size, VisionOSThemeScript.TEXT_MIN_PX))
	lbl.add_theme_color_override("font_color", color)
	return lbl


func _make_arrow_button(btn_name: String, glyph: String, tooltip: String) -> Button:
	var btn := Button.new()
	btn.name = btn_name
	btn.text = glyph
	btn.tooltip_text = tooltip
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.custom_minimum_size = Vector2(ARROW_WIDTH, 64.0)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.visible = false
	btn.add_theme_font_size_override("font_size", 22)
	btn.add_theme_stylebox_override(
		"normal",
		_flat_style(Color(1.0, 1.0, 1.0, 0.07), SPECULAR_BORDER, 16, Vector4(6.0, 4.0, 6.0, 4.0), 1)
	)
	btn.add_theme_stylebox_override(
		"hover",
		_flat_style(ACTIVE_CHIP_TINT, ACCENT, 16, Vector4(6.0, 4.0, 6.0, 4.0), 1)
	)
	btn.add_theme_stylebox_override(
		"pressed",
		_flat_style(Color(0.28, 0.10, 0.14, 1.0), ACCENT_HOVER, 16, Vector4(6.0, 4.0, 6.0, 4.0), 1)
	)
	btn.add_theme_stylebox_override(
		"hover_pressed",
		_flat_style(Color(0.32, 0.12, 0.17, 1.0), ACCENT_HOVER, 16, Vector4(6.0, 4.0, 6.0, 4.0), 1)
	)
	btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 12, 2, 3.0))
	btn.add_theme_color_override("font_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_hover_color", ACCENT_TEXT)
	btn.add_theme_color_override("font_pressed_color", ACCENT_TEXT)
	btn.add_theme_color_override("font_hover_pressed_color", ACCENT_TEXT)
	btn.add_theme_color_override("font_focus_color", TEXT_PRIMARY)
	btn.add_theme_color_override("font_disabled_color", Color(TEXT_MUTED.r, TEXT_MUTED.g, TEXT_MUTED.b, 0.5))
	return btn


static func _flat_style(
	bg: Color,
	border: Color,
	radius: int,
	margin: Vector4,
	border_width: int = 0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_bg_color(bg)
	sb.set_border_width_all(border_width)
	sb.set_border_color(border)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = margin.x
	sb.content_margin_top = margin.y
	sb.content_margin_right = margin.z
	sb.content_margin_bottom = margin.w
	sb.set_anti_aliased(true)
	sb.set_corner_detail(4)
	return sb


# ============================================================================
# UI refresh
# ============================================================================

func _refresh_ui(reset_scroll: bool = false) -> void:
	if reset_scroll:
		_scroll_target_px = 0.0
	_refresh_header()
	_refresh_filter_buttons()
	_refresh_dwell_detail()
	_rebuild_cards()
	_clamp_scroll()
	_apply_scroll_offset()
	_update_overflow_arrows()
	_request_viewport_redraw()
	if is_inside_tree():
		call_deferred("_after_cards_layout")


func _after_cards_layout() -> void:
	if not is_inside_tree():
		return
	_clamp_scroll()
	_apply_scroll_offset()
	_update_overflow_arrows()


func _refresh_header() -> void:
	if _count_label == null or not is_instance_valid(_count_label):
		return
	var counts: Dictionary = _counts()
	_count_label.text = "%d guardadas, %d activas" % [
		int(counts.get("stowed", 0)),
		int(counts.get("active", 0)),
	]


func _refresh_dwell_detail() -> void:
	if _detail_label == null or not is_instance_valid(_detail_label):
		return
	var counts: Dictionary = _counts()
	_detail_label.text = "%d ítems, %d guardadas, %d activas" % [
		_entries.size(),
		int(counts.get("stowed", 0)),
		int(counts.get("active", 0)),
	]
	_detail_label.tooltip_text = "Arrastrá desde la barra y usá ‹ › para recorrer"


func _refresh_filter_buttons() -> void:
	for mode_v: Variant in _filter_buttons.keys():
		var mode: String = String(mode_v)
		var btn_v: Variant = _filter_buttons.get(mode, null)
		if not (btn_v is Button):
			continue
		var btn: Button = btn_v as Button
		if not is_instance_valid(btn):
			continue
		_style_filter_button(btn, mode == _filter_mode)


func _style_filter_button(btn: Button, selected: bool) -> void:
	var normal_bg: Color = ACTIVE_CHIP_TINT if selected else Color(1.0, 1.0, 1.0, 0.06)
	var normal_border: Color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.55) if selected else Color(0.0, 0.0, 0.0, 0.0)
	var hover_bg: Color = Color(0.30, 0.12, 0.16, 1.0) if selected else Color(1.0, 1.0, 1.0, 0.13)
	var hover_border: Color = ACCENT_HOVER if selected else SPECULAR_BORDER
	var pressed_bg: Color = Color(0.34, 0.13, 0.18, 1.0)
	var font_col: Color = ACCENT_TEXT if selected else TEXT_SECONDARY
	var hover_col: Color = ACCENT_HOVER if selected else TEXT_PRIMARY
	btn.add_theme_stylebox_override("normal", _flat_style(normal_bg, normal_border, 999, Vector4(12.0, 4.0, 12.0, 4.0), 1 if selected else 0))
	btn.add_theme_stylebox_override("hover", _flat_style(hover_bg, hover_border, 999, Vector4(12.0, 4.0, 12.0, 4.0), 1))
	btn.add_theme_stylebox_override("pressed", _flat_style(pressed_bg, ACCENT_HOVER, 999, Vector4(12.0, 4.0, 12.0, 4.0), 1))
	btn.add_theme_stylebox_override("hover_pressed", _flat_style(pressed_bg, ACCENT_HOVER, 999, Vector4(12.0, 4.0, 12.0, 4.0), 1))
	btn.add_theme_stylebox_override("disabled", _flat_style(Color(1.0, 1.0, 1.0, 0.03), Color(0.0, 0.0, 0.0, 0.0), 999, Vector4(12.0, 4.0, 12.0, 4.0), 0))
	btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 12, 2, 3.0))
	btn.add_theme_color_override("font_color", font_col)
	btn.add_theme_color_override("font_hover_color", hover_col)
	btn.add_theme_color_override("font_pressed_color", hover_col)
	btn.add_theme_color_override("font_hover_pressed_color", hover_col)
	btn.add_theme_color_override("font_focus_color", font_col)
	btn.add_theme_color_override("font_disabled_color", Color(TEXT_MUTED.r, TEXT_MUTED.g, TEXT_MUTED.b, 0.5))
	btn.add_theme_constant_override("h_separation", 0)
	btn.add_theme_constant_override("outline_size", 0)


func _rebuild_cards() -> void:
	if _card_row == null or not is_instance_valid(_card_row):
		return
	for child: Node in _card_row.get_children():
		_card_row.remove_child(child)
		child.queue_free()
	var filtered: Array[Dictionary] = _filtered_entries()
	if filtered.is_empty():
		_card_row.add_child(_build_empty_state())
		return
	for entry: Dictionary in filtered:
		_card_row.add_child(_build_card(entry))


func _build_empty_state() -> PanelContainer:
	var empty := PanelContainer.new()
	empty.name = "EmptyState"
	empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	empty.custom_minimum_size = Vector2(0.0, CARD_MIN_HEIGHT)
	empty.add_theme_stylebox_override(
		"panel",
		_flat_style(WELL_COLOR, SPECULAR_BORDER, 16, Vector4(16.0, 14.0, 16.0, 14.0), 1)
	)
	var center := CenterContainer.new()
	center.name = "EmptyCenter"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	empty.add_child(center)
	var col := VBoxContainer.new()
	col.name = "EmptyColumn"
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 4)
	center.add_child(col)
	var headline: String = "No hay elementos para mostrar"
	if _filter_mode == "stowed":
		headline = "No hay elementos guardados"
	elif _filter_mode == "active":
		headline = "No hay elementos en escena"
	elif _filter_mode == "volumes":
		headline = "No hay volúmenes 3D"
	var title_lbl := _make_label(headline, 14, TEXT_SECONDARY)
	title_lbl.name = "EmptyTitle"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title_lbl)
	var sub_text: String = "Guardá ventanas o volúmenes para verlos acá."
	if _filter_mode != "all":
		sub_text = "Probá con otro filtro o guardá una ventana."
	var sub_lbl := _make_label(sub_text, 11, TEXT_MUTED)
	sub_lbl.name = "EmptySubtitle"
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(sub_lbl)
	return empty


func _build_card(entry: Dictionary) -> Button:
	var id: String = String(entry.get("id", ""))
	var title: String = String(entry.get("title", id))
	var summary: String = String(entry.get("summary", ""))
	var kind: String = String(entry.get("kind", "window"))
	var stowed: bool = bool(entry.get("stowed", false))
	var is_open: bool = bool(entry.get("open", false))

	var card := Button.new()
	card.name = "Card_%s" % _safe_node_name(id)
	card.custom_minimum_size = Vector2(CARD_WIDTH, CARD_MIN_HEIGHT)
	card.size_flags_horizontal = Control.SIZE_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.clip_contents = true
	card.focus_mode = Control.FOCUS_ALL
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.tooltip_text = summary if not summary.strip_edges().is_empty() else title
	card.add_theme_stylebox_override("normal", _flat_style(CARD_COLOR, SPECULAR_BORDER, 14, Vector4.ZERO, 1))
	card.add_theme_stylebox_override("hover", _flat_style(CARD_HOVER_COLOR, Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.55), 14, Vector4.ZERO, 1))
	card.add_theme_stylebox_override("pressed", _flat_style(CARD_PRESSED_COLOR, ACCENT, 14, Vector4.ZERO, 1))
	card.add_theme_stylebox_override("hover_pressed", _flat_style(CARD_PRESSED_COLOR, ACCENT_HOVER, 14, Vector4.ZERO, 1))
	card.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 14, 2, 3.0))
	card.add_theme_stylebox_override("disabled", _flat_style(CARD_COLOR, SPECULAR_BORDER, 14, Vector4.ZERO, 1))
	card.pressed.connect(_on_card_body_pressed.bind(id))

	var margin := MarginContainer.new()
	margin.name = "CardMargin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	card.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var col := VBoxContainer.new()
	col.name = "CardColumn"
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 4)
	margin.add_child(col)

	# Top row: kind badge pill + status indicator.
	var top_row := HBoxContainer.new()
	top_row.name = "CardTopRow"
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 5)
	col.add_child(top_row)

	var kind_pill := PanelContainer.new()
	kind_pill.name = "KindBadge"
	kind_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	kind_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	kind_pill.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	top_row.add_child(kind_pill)
	var kind_lbl := _make_label(_kind_badge_text(kind), 14, TEXT_MUTED)
	kind_lbl.name = "KindBadgeLabel"
	kind_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	kind_pill.add_child(kind_lbl)

	var top_spacer := Control.new()
	top_spacer.name = "TopSpacer"
	top_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(top_spacer)

	# Concise title with ellipsis.
	var title_lbl := _make_label(title, 14, TEXT_PRIMARY)
	title_lbl.name = "CardTitle"
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_lbl.max_lines_visible = 2
	title_lbl.clip_text = true
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(title_lbl)

	# Summary (fills remaining card height, clipped/ellipsized).
	var summary_text: String = summary.strip_edges()
	if summary_text.is_empty():
		var summary_spacer := Control.new()
		summary_spacer.name = "CardSummarySpacer"
		summary_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		summary_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		summary_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.add_child(summary_spacer)
	else:
		var summary_lbl := _make_label(summary_text, 14, TEXT_SECONDARY)
		summary_lbl.name = "CardSummary"
		summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		summary_lbl.max_lines_visible = 2
		summary_lbl.clip_text = true
		summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		summary_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		summary_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
		summary_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		summary_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(summary_lbl)

	# Bottom row: compact action pill button.
	var bottom_row := HBoxContainer.new()
	bottom_row.name = "CardBottomRow"
	bottom_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_theme_constant_override("separation", 4)
	col.add_child(bottom_row)

	# Status text is reserved for the exception (stowed); active/closed cards
	# rely on the title and the explicit action button.
	if stowed:
		var status_lbl := _make_label("Guardada", 14, ACCENT_TEXT)
		status_lbl.name = "StatusLabel"
		status_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		status_lbl.clip_text = true
		status_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		status_lbl.tooltip_text = status_lbl.text
		bottom_row.add_child(status_lbl)

	var bottom_spacer := Control.new()
	bottom_spacer.name = "BottomSpacer"
	bottom_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(bottom_spacer)

	var action_btn := Button.new()
	action_btn.name = "ActionButton"
	action_btn.text = "Sacar" if stowed else "Guardar"
	action_btn.tooltip_text = "Sacar a escena" if stowed else "Guardar en bandeja"
	action_btn.focus_mode = Control.FOCUS_ALL
	action_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	action_btn.custom_minimum_size = Vector2(48.0, 48.0)
	action_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	action_btn.size_flags_vertical = Control.SIZE_SHRINK_END
	action_btn.add_theme_font_size_override("font_size", 14)
	_style_action_button(action_btn, stowed)
	action_btn.pressed.connect(_on_card_action_pressed.bind(id))
	bottom_row.add_child(action_btn)

	return card


func _style_action_button(btn: Button, stowed: bool) -> void:
	var normal_bg: Color = ACTIVE_CHIP_TINT if stowed else Color(1.0, 1.0, 1.0, 0.08)
	var normal_border: Color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.55) if stowed else SPECULAR_BORDER
	var hover_bg: Color = Color(0.30, 0.12, 0.16, 1.0) if stowed else ACTIVE_CHIP_TINT
	var pressed_bg: Color = Color(0.34, 0.13, 0.18, 1.0)
	var normal_font: Color = ACCENT_TEXT if stowed else TEXT_PRIMARY
	var hover_font: Color = ACCENT_HOVER if stowed else ACCENT_TEXT
	btn.add_theme_stylebox_override("normal", _flat_style(normal_bg, normal_border, 12, Vector4(5.0, 2.0, 5.0, 2.0), 1))
	btn.add_theme_stylebox_override("hover", _flat_style(hover_bg, ACCENT_HOVER, 12, Vector4(5.0, 2.0, 5.0, 2.0), 1))
	btn.add_theme_stylebox_override("pressed", _flat_style(pressed_bg, ACCENT_HOVER, 12, Vector4(5.0, 2.0, 5.0, 2.0), 1))
	btn.add_theme_stylebox_override("hover_pressed", _flat_style(pressed_bg, ACCENT_HOVER, 12, Vector4(5.0, 2.0, 5.0, 2.0), 1))
	btn.add_theme_stylebox_override("focus", VisionOSThemeScript.make_focus_ring_style(TEXT_PRIMARY, 12, 2, 3.0))
	btn.add_theme_color_override("font_color", normal_font)
	btn.add_theme_color_override("font_hover_color", hover_font)
	btn.add_theme_color_override("font_pressed_color", ACCENT_TEXT)
	btn.add_theme_color_override("font_hover_pressed_color", ACCENT_TEXT)
	btn.add_theme_color_override("font_focus_color", normal_font)
	btn.add_theme_constant_override("h_separation", 0)
	btn.add_theme_constant_override("outline_size", 0)


func _update_overflow_arrows() -> void:
	if _prev_arrow == null or not is_instance_valid(_prev_arrow):
		return
	if _next_arrow == null or not is_instance_valid(_next_arrow):
		return
	var count: int = _filtered_entries().size()
	var overflowing: bool = count > VISIBLE_CARD_SLOTS
	if not overflowing and _card_scroll != null and is_instance_valid(_card_scroll) and _card_scroll.size.x > 1.0:
		var content_w: float = _content_width_px(count)
		overflowing = content_w > _card_scroll.size.x + 1.0
	_prev_arrow.visible = overflowing
	_next_arrow.visible = overflowing


func _content_width_px(count: int) -> float:
	if count <= 0:
		return 0.0
	return float(count) * CARD_WIDTH + float(maxi(count - 1, 0)) * CARD_GAP


func _max_scroll_px() -> float:
	var count: int = _filtered_entries().size()
	if count <= 0:
		return 0.0
	var content_w: float = _content_width_px(count)
	var view_w: float = 0.0
	if _card_scroll != null and is_instance_valid(_card_scroll) and _card_scroll.size.x > 1.0:
		view_w = _card_scroll.size.x
	else:
		view_w = 648.0 - (2.0 * (ARROW_WIDTH + 6.0) if count > VISIBLE_CARD_SLOTS else 0.0)
	return maxf(0.0, content_w - view_w)


func _clamp_scroll() -> void:
	var max_px: float = _max_scroll_px()
	_scroll_target_px = clampf(_scroll_target_px, 0.0, max_px)


func _apply_scroll_offset() -> void:
	if _card_scroll != null and is_instance_valid(_card_scroll):
		_card_scroll.scroll_horizontal = int(round(_scroll_target_px))


# ============================================================================
# Card / filter callbacks
# ============================================================================

func _on_filter_pressed(mode: String) -> void:
	_play_click_sfx()
	set_filter(mode)


func _on_arrow_pressed(direction: int) -> void:
	_play_click_sfx()
	step_card(direction)


func _on_card_body_pressed(entry_id: String) -> void:
	var idx: int = _find_entry_index(entry_id)
	if idx < 0:
		return
	var entry: Dictionary = _entries[idx]
	var id: String = String(entry.get("id", entry_id))
	var title: String = String(entry.get("title", id))
	var badge: String = String(entry.get("badge", ""))
	var summary: String = String(entry.get("summary", ""))
	_play_click_sfx()
	if bool(entry.get("stowed", false)):
		unstow_entry(id, Vector3.INF)
	card_selected.emit(id, title, badge, summary)


func _on_card_action_pressed(entry_id: String) -> void:
	var idx: int = _find_entry_index(entry_id)
	if idx < 0:
		return
	var stowed: bool = bool(_entries[idx].get("stowed", false))
	_play_click_sfx()
	if stowed:
		unstow_entry(entry_id, Vector3.INF)
	else:
		stow_requested_for_id.emit(entry_id)


# ============================================================================
# Hover dwell / opacity reveal
# ============================================================================

func _on_bridge_hover_changed(hovering: bool) -> void:
	_panel_hovered = hovering
	if _hover_dwell != null:
		_hover_dwell.set_hovering(hovering, _current_pointer_px())
	_update_filter_reveal()
	_sync_viewport_rendering()


func _on_brief_hover_changed(_active: bool) -> void:
	_update_filter_reveal()
	_sync_viewport_rendering()


func _on_detail_expanded_changed(expanded: bool, _reason: String) -> void:
	_refresh_dwell_detail()
	_set_detail_strip_expanded(expanded)
	_sync_viewport_rendering()


func _current_pointer_px() -> Vector2:
	if _bridge != null and is_instance_valid(_bridge) and _bridge.has_method("get_pointer_position"):
		var pv: Variant = _bridge.call("get_pointer_position")
		if pv is Vector2:
			return pv as Vector2
	return Vector2(-1.0, -1.0)


func _update_dwell(delta: float) -> void:
	if _panel_hovered and _hover_dwell != null:
		_hover_dwell.step(delta, _current_pointer_px())
	var focus_inside: bool = false
	if _viewport != null and is_instance_valid(_viewport) and _root != null and is_instance_valid(_root):
		var focus_owner: Control = _viewport.gui_get_focus_owner()
		focus_inside = focus_owner != null and (focus_owner == _root or _root.is_ancestor_of(focus_owner))
	if focus_inside != _focus_inside:
		_focus_inside = focus_inside
		_update_filter_reveal()
		_sync_viewport_rendering()


func _update_filter_reveal(instant: bool = false) -> void:
	var brief: bool = _hover_dwell != null and _hover_dwell.is_brief_hover_active()
	var reveal: bool = _focus_inside or brief
	_set_filter_row_revealed(reveal, instant)


func _set_filter_row_revealed(reveal: bool, instant: bool = false) -> void:
	if _filter_row == null or not is_instance_valid(_filter_row):
		return
	var target: float = 1.0 if reveal else 0.0
	for mode_v: Variant in _filter_buttons.keys():
		var btn_v: Variant = _filter_buttons.get(mode_v, null)
		if btn_v is Button and is_instance_valid(btn_v as Button):
			var btn: Button = btn_v as Button
			btn.mouse_filter = Control.MOUSE_FILTER_STOP if reveal else Control.MOUSE_FILTER_IGNORE
			btn.focus_mode = Control.FOCUS_ALL if reveal else Control.FOCUS_NONE
	if instant or not is_inside_tree() or VisionOSMotionScript.reduced_motion:
		if _filter_tween != null and _filter_tween.is_valid():
			_filter_tween.kill()
		_filter_tween = null
		_filter_row.modulate.a = target
		return
	if is_equal_approx(_filter_row.modulate.a, target) and (_filter_tween == null or not _filter_tween.is_valid()):
		return
	if _filter_tween != null and _filter_tween.is_valid():
		_filter_tween.kill()
	_filter_tween = create_tween()
	_filter_tween.tween_property(_filter_row, "modulate:a", target, REVEAL_SEC)


func _set_detail_strip_expanded(expanded: bool, instant: bool = false) -> void:
	if _detail_strip == null or not is_instance_valid(_detail_strip):
		return
	var target: float = 1.0 if expanded else 0.0
	if instant or not is_inside_tree() or VisionOSMotionScript.reduced_motion:
		if _detail_tween != null and _detail_tween.is_valid():
			_detail_tween.kill()
		_detail_tween = null
		_detail_strip.modulate.a = target
		return
	if is_equal_approx(_detail_strip.modulate.a, target) and (_detail_tween == null or not _detail_tween.is_valid()):
		return
	if _detail_tween != null and _detail_tween.is_valid():
		_detail_tween.kill()
	_detail_tween = create_tween()
	_detail_tween.tween_property(_detail_strip, "modulate:a", target, REVEAL_SEC)


# ============================================================================
# Chrome drag & close
# ============================================================================

func _get_xr_manager() -> Node:
	if _xr_cache != null and is_instance_valid(_xr_cache):
		return _xr_cache
	if not is_inside_tree():
		return null
	_xr_cache = get_tree().get_first_node_in_group("xr_manager")
	return _xr_cache


func _hit_grab_bar(hand: int) -> Dictionary:
	if _xr_cache == null:
		return {}
	return get_surface_chrome().hit_grab_bar(_xr_cache, hand, self, false, 0.010, 0.032, 0.048)


func _process_drag(delta: float) -> void:
	if not _dragging:
		for hand: int in [0, 1]:
			if _try_start_grab(hand):
				return
		return
	if not _is_hand_holding(_drag_hand, _use_pinch):
		_end_drag()
		return
	_update_single_drag(delta)


func _try_start_grab(hand: int) -> bool:
	var xr: Node = _xr_cache
	if xr == null:
		return false
	if _pending_pinch_hand >= 0:
		if hand != _pending_pinch_hand:
			return false
		var holding: bool = bool(xr.call("is_trigger_pressed", hand)) if xr.has_method("is_trigger_pressed") else false
		if not holding:
			_pending_pinch_hand = -1
			return false
		var cur_pt: Vector3 = _hand_or_ray_point(hand, _pending_pinch_direct, _pending_pinch_depth)
		if cur_pt.distance_to(_pending_pinch_start) >= PINCH_DRAG_THRESHOLD and bool(xr.call("can_claim_pinch", hand, self)):
			if bool(xr.call("claim_pinch", hand, self)):
				var p_hit: Dictionary = {
					"position": _pending_pinch_hit,
					"direct": _pending_pinch_direct,
				}
				_pending_pinch_hand = -1
				_start_drag(hand, p_hit, _pending_pinch_direct, true)
				return true
		return false
	var bare: bool = xr.has_method("is_using_bare_hand") and bool(xr.call("is_using_bare_hand", hand))
	if bare and xr.has_method("can_claim_pinch_press") and bool(xr.call("can_claim_pinch_press", hand, self)):
		var bar_hit: Dictionary = _hit_grab_bar(hand)
		if not bar_hit.is_empty():
			var p_direct: bool = bool(bar_hit.get("direct", false))
			var p_pos: Vector3 = bar_hit.get("position", global_position) as Vector3
			_pending_pinch_hand = hand
			_pending_pinch_direct = p_direct
			_pending_pinch_hit = p_pos
			var aim_origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3 if xr.has_method("get_aim_origin") else global_position
			_pending_pinch_depth = 0.0 if p_direct else maxf(aim_origin.distance_to(p_pos), 0.25)
			_pending_pinch_start = _hand_or_ray_point(hand, p_direct, _pending_pinch_depth)
			return false
	if xr.has_method("can_claim_grip_press") and bool(xr.call("can_claim_grip_press", hand, self)):
		var hit: Dictionary = _hit_grab_bar(hand)
		if not hit.is_empty() and bool(xr.call("claim_grip", hand, self)):
			_pending_pinch_hand = -1
			_start_drag(hand, hit, bool(hit.get("direct", false)), false)
			return true
	return false


func _start_drag(hand: int, hit: Dictionary, direct: bool, use_pinch: bool) -> void:
	var xr: Node = _xr_cache
	var hit_pos: Vector3 = hit.get("position", global_position) as Vector3
	_dragging = true
	_drag_hand = hand
	_direct_grab = direct
	_use_pinch = use_pinch
	if direct or xr == null:
		_drag_depth = 0.0
	else:
		var origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3 if xr.has_method("get_aim_origin") else global_position
		_drag_depth = maxf(origin.distance_to(hit_pos), 0.30)
	_drag_offset = global_position - hit_pos
	_drag_unlocked = direct or use_pinch
	_drag_start_point = _hand_or_ray_point(hand, direct, _drag_depth)
	if direct and _drag_start_point != Vector3.ZERO:
		_drag_offset = global_position - _drag_start_point
	get_surface_chrome().apply_visuals(true)
	_play_grab_sfx()
	_sync_viewport_rendering()


func _update_single_drag(delta: float) -> void:
	var xr: Node = _xr_cache
	if xr == null:
		return
	if not _direct_grab and xr.has_method("is_physical_controller_active") and bool(xr.call("is_physical_controller_active", _drag_hand)):
		if xr.has_method("get_thumbstick"):
			var stick_v: Variant = xr.call("get_thumbstick", _drag_hand)
			if stick_v is Vector2:
				var stick: Vector2 = stick_v as Vector2
				if absf(stick.y) > 0.2:
					_drag_depth = clampf(_drag_depth + stick.y * delta * 1.6, 0.45, 3.0)
	var pt: Vector3 = _hand_or_ray_point(_drag_hand, _direct_grab, _drag_depth)
	if pt == Vector3.ZERO:
		return
	if not _drag_unlocked:
		if pt.distance_to(_drag_start_point) < SINGLE_DRAG_DEADZONE_M:
			return
		_drag_unlocked = true
		_drag_offset = global_position - pt
	var target: Vector3 = pt + _drag_offset
	global_position = global_position.lerp(target, clampf(1.0 - exp(-18.0 * delta), 0.0, 1.0))
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam != null:
		var to_cam: Vector3 = cam.global_position - global_position
		to_cam.y = 0.0
		if to_cam.length_squared() > 0.0001:
			var target_yaw: float = atan2(to_cam.x, to_cam.z)
			var cur_rot: Vector3 = global_rotation
			var next_yaw: float = lerp_angle(cur_rot.y, target_yaw, clampf(delta * 3.5, 0.0, 1.0))
			global_rotation = Vector3(cur_rot.x, next_yaw, cur_rot.z)


func _hand_or_ray_point(hand: int, direct: bool, depth: float) -> Vector3:
	var xr: Node = _xr_cache
	if xr == null:
		return global_position
	if direct:
		if xr.has_method("get_hand_grab_point"):
			var grab_v: Variant = xr.call("get_hand_grab_point", hand)
			if grab_v is Dictionary:
				var grab_info: Dictionary = grab_v as Dictionary
				if bool(grab_info.get("active", false)):
					var gp: Vector3 = grab_info.get("position", Vector3.ZERO) as Vector3
					if gp != Vector3.ZERO:
						return gp
		if xr.has_method("get_hand_index_tip_position"):
			var tip_v: Variant = xr.call("get_hand_index_tip_position", hand)
			if tip_v is Dictionary:
				var tip_info: Dictionary = tip_v as Dictionary
				if bool(tip_info.get("active", false)):
					var tp: Vector3 = tip_info.get("position", Vector3.ZERO) as Vector3
					if tp != Vector3.ZERO:
						return tp
	var origin: Vector3 = xr.call("get_aim_origin", hand) as Vector3 if xr.has_method("get_aim_origin") else Vector3.ZERO
	var dir: Vector3 = xr.call("get_aim_direction", hand) as Vector3 if xr.has_method("get_aim_direction") else Vector3.ZERO
	if dir.length_squared() > 0.0001:
		return origin + dir.normalized() * maxf(depth, 0.30)
	return origin


func _is_hand_holding(hand: int, use_pinch: bool) -> bool:
	var xr: Node = _xr_cache
	if xr == null or hand < 0 or hand > 1:
		return false
	if use_pinch:
		return bool(xr.call("is_trigger_pressed", hand)) if xr.has_method("is_trigger_pressed") else false
	return bool(xr.call("is_grip_pressed", hand)) if xr.has_method("is_grip_pressed") else false


func _release_hand_claim(hand: int, use_pinch: bool) -> void:
	var xr: Node = _xr_cache
	if xr == null or hand < 0:
		return
	if use_pinch:
		if xr.has_method("release_pinch"):
			xr.call("release_pinch", hand, self)
	else:
		if xr.has_method("release_grip"):
			xr.call("release_grip", hand, self)


func _end_drag() -> void:
	var was_dragging: bool = _dragging
	if _drag_hand >= 0:
		_release_hand_claim(_drag_hand, _use_pinch)
	_dragging = false
	_drag_hand = -1
	_direct_grab = false
	_use_pinch = false
	_drag_depth = 0.0
	_drag_offset = Vector3.ZERO
	_drag_unlocked = false
	_drag_start_point = Vector3.ZERO
	_pending_pinch_hand = -1
	get_surface_chrome().apply_visuals(false)
	if was_dragging:
		_play_release_sfx()
		drag_ended.emit()
	_sync_viewport_rendering()


func _cancel_drag() -> void:
	if _dragging:
		_end_drag()
	_pending_pinch_hand = -1


func _close_shelf() -> void:
	_cancel_drag()
	if is_inside_tree():
		var pos: Vector3 = global_position
		var chrome := get_surface_chrome()
		if chrome.close_orb_mesh != null and is_instance_valid(chrome.close_orb_mesh):
			pos = chrome.close_orb_mesh.global_position
		SpatialAudioScript.play_click(get_tree(), pos)
	visible = false
	_sync_colliders_enabled()
	gallery_closed.emit()


func _play_click_sfx() -> void:
	if not is_inside_tree():
		return
	SpatialAudioScript.play_click(get_tree(), global_position)


func _play_grab_sfx() -> void:
	if not is_inside_tree():
		return
	SpatialAudioScript.play_grab(get_tree(), global_position)


func _play_release_sfx() -> void:
	if not is_inside_tree():
		return
	SpatialAudioScript.play_release(get_tree(), global_position)


# ============================================================================
# Data helpers
# ============================================================================

func _extract_id(raw: Dictionary) -> String:
	var id: String = String(raw.get("id", "")).strip_edges()
	if id.is_empty():
		id = String(raw.get("item_id", "")).strip_edges()
	return id


func _normalize_kind(kind: String) -> String:
	var k: String = kind.strip_edges().to_lower()
	if k == "vol":
		k = "volume"
	elif k == "win":
		k = "window"
	elif k == "mapa":
		k = "map"
	if ALLOWED_KINDS.has(k):
		return k
	return "window"


func _kind_badge_text(kind: String) -> String:
	match kind:
		"web":
			return "Web"
		"pdf":
			return "PDF"
		"map":
			return "Mapa"
		"dynui":
			return "Señales"
		"chat":
			return "Chat"
		"volume":
			return "Volumen 3D"
		"note":
			return "Nota"
		_:
			return "Ventana"


func _normalize_entry(raw: Dictionary, existing: Dictionary = {}) -> Dictionary:
	var id: String = _extract_id(raw)
	if id.is_empty():
		id = String(existing.get("id", "")).strip_edges()
	var stowed: bool = false
	if raw.has("stowed"):
		stowed = bool(raw.get("stowed", false))
	elif existing.has("stowed"):
		stowed = bool(existing.get("stowed", false))
	var is_open: bool = false
	if raw.has("open"):
		is_open = bool(raw.get("open", false))
	elif existing.has("open"):
		is_open = bool(existing.get("open", false))
	var title: String = String(raw.get("title", existing.get("title", id)))
	if title.strip_edges().is_empty():
		title = id
	var kind: String = _normalize_kind(String(raw.get("kind", existing.get("kind", "window"))))
	var badge: String = String(raw.get("badge", existing.get("badge", "")))
	var summary: String = String(raw.get("summary", existing.get("summary", "")))
	var saved: Dictionary = {}
	var saved_v: Variant = raw.get("saved_transform", existing.get("saved_transform", {}))
	if saved_v is Dictionary:
		saved = (saved_v as Dictionary).duplicate(true)
	return {
		"id": id,
		"title": title,
		"kind": kind,
		"badge": badge,
		"summary": summary,
		"stowed": stowed,
		"open": is_open,
		"saved_transform": saved,
	}


func _find_entry_index(item_id: String) -> int:
	var clean: String = item_id.strip_edges()
	if clean.is_empty():
		return -1
	for i: int in _entries.size():
		if String(_entries[i].get("id", "")) == clean:
			return i
	return -1


func _entry_matches_filter(entry: Dictionary) -> bool:
	match _filter_mode:
		"stowed":
			return bool(entry.get("stowed", false))
		"active":
			return bool(entry.get("open", false)) and not bool(entry.get("stowed", false))
		"volumes":
			return String(entry.get("kind", "window")) == "volume"
		_:
			return true


func _filtered_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _entries:
		if _entry_matches_filter(entry):
			out.append(entry)
	return out


func _counts() -> Dictionary:
	var stowed: int = 0
	var active: int = 0
	for entry in _entries:
		var is_s: bool = bool(entry.get("stowed", false))
		var is_o: bool = bool(entry.get("open", false))
		if is_s:
			stowed += 1
		elif is_o:
			active += 1
	return {"stowed": stowed, "active": active}


func _is_effectively_visible() -> bool:
	if not visible:
		return false
	if is_inside_tree():
		return is_visible_in_tree()
	return true


func _safe_node_name(raw: String) -> String:
	var clean: String = raw.strip_edges()
	if clean.is_empty():
		return "entry"
	return clean.validate_node_name()
