extends SceneTree
## Headless integration smoke test for the native `.spatialworkspace` host:
## loads main.tscn, opens the seeded caba-locales project, checks the map
## fallback, real WebView/PDF surfaces, gallery tab switcher, legacy Idea Map
## tethers (pointer-only), autosave and reload.
##
## Run:
##   Godot --headless --xr-mode off --path godot-spatial-workspace \
##     --script res://scenes/dev/project_workspace_smoke_test.gd

const StoreScript := preload("res://scripts/projects/spatial_project_store.gd")
const AppRegistryScript := preload("res://scripts/workspace/app_registry.gd")
const SpatialVolume3DScript := preload("res://scripts/ui/spatial_volume_3d.gd")

var _failures: PackedStringArray = PackedStringArray()


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[PROJECT SMOKE FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	var user_root := "user://projects"
	var project_dir := user_root.path_join("caba-locales.spatialworkspace")
	var backup_dir := "user://project_smoke_backup_tmp"
	var abs_project: String = ProjectSettings.globalize_path(project_dir)
	var abs_backup: String = ProjectSettings.globalize_path(backup_dir)
	_rm_tree_abs(abs_backup)
	var had_existing: bool = DirAccess.dir_exists_absolute(abs_project)
	if had_existing:
		_copy_tree_abs(abs_project, abs_backup)
		_rm_tree_abs(abs_project)

	var main_scene := load("res://scenes/main.tscn") as PackedScene
	_assert(main_scene != null, "main.tscn loads")
	if main_scene == null:
		_restore_backup(had_existing, abs_project, abs_backup)
		quit(1)
		return
	var main_inst := main_scene.instantiate()
	root.add_child(main_inst)
	for _i in range(6):
		await process_frame
	var coord := main_inst.get_node_or_null("Coordinator")
	_assert(coord != null, "Coordinator exists")
	if coord == null:
		main_inst.queue_free()
		_restore_backup(had_existing, abs_project, abs_backup)
		quit(1)
		return

	var pre_ws: Variant = coord.call("get_project_workspace")
	_assert(pre_ws == null, "Headless startup does not auto-open the project")

	var open_res: Dictionary = coord.call("open_project", "caba-locales") as Dictionary
	_assert(bool(open_res.get("ok", false)), "Coordinator.open_project succeeds")
	var pw: Node3D = coord.call("get_project_workspace") as Node3D
	_assert(pw != null and bool(pw.call("is_loaded")), "ProjectWorkspace is loaded")
	if pw == null:
		main_inst.queue_free()
		_restore_backup(had_existing, abs_project, abs_backup)
		quit(1)
		return

	# All project surfaces are instantiated; headless uses the static map
	# fallback and real WebPanel surfaces for the web/PDF windows.
	for iid in ["map_main", "dynui_insights", "listing_cdp", "chat_inmo", "doc_hab", "gallery_tabs"]:
		var panel: Node3D = pw.call("get_panel_for_item", iid) as Node3D
		_assert(panel != null, "Surface exists for %s" % iid)
		if panel != null and iid != "gallery_tabs":
			_assert(panel.get_node_or_null("PanelViewport") != null, "Window viewport exists for %s" % iid)
	_assert(not bool(pw.call("_can_use_native_maplibre")), "Headless cannot load native MapLibre widget")

	var map_panel: Control = pw.call("get_content_for_item", "map_main") as Control
	_assert(map_panel != null and String(map_panel.call("get_selected_barrio")) == "villa crespo", "Map fallback panel starts on Villa Crespo")
	_assert(String(map_panel.call("get_mode")) == "nuestra", "Map panel starts in nuestra mode")

	var dynui_panel: Node3D = pw.call("get_panel_for_item", "dynui_insights") as Node3D
	var listing_panel: Node3D = pw.call("get_panel_for_item", "listing_cdp") as Node3D
	var chat_panel: Node3D = pw.call("get_panel_for_item", "chat_inmo") as Node3D
	var pdf_panel: Node3D = pw.call("get_panel_for_item", "doc_hab") as Node3D
	_assert(String(dynui_panel.get_meta("project_item_type", "")) == "web", "DynUI is a real WebPanel surface")
	_assert(String(dynui_panel.call("get_current_mode")) == "html", "DynUI WebPanel loaded HTML")
	_assert(String(dynui_panel.get("_target_html")).contains("DynUI"), "DynUI HTML payload is local web page")
	_assert(String(listing_panel.call("get_current_mode")) == "url" and String(listing_panel.call("get_current_url")).begins_with("https://"), "Website window loads a real URL in WebView mode")
	_assert(String(listing_panel.call("get_current_url")).contains("zonaprop.com.ar"), "Website window points at the real listing page")
	_assert(String(chat_panel.call("get_current_mode")) == "url" and String(chat_panel.call("get_current_url")) == "https://web.whatsapp.com/", "Chat window loads the real WhatsApp Web URL")
	var chat_url_row: Variant = chat_panel.get("_url_row")
	var chat_ornament: Variant = chat_panel.get("_ornament_web")
	var chat_overflow: Variant = chat_panel.get("_overflow_menu")
	_assert(chat_url_row is CanvasItem and not (chat_url_row as CanvasItem).visible, "Compact web window folds URL row so the page keeps its area")
	_assert(chat_ornament != null and (chat_ornament as CanvasItem).visible and not bool(chat_ornament.call("is_revealed")), "Web contextual toolbar stays hidden at rest")
	chat_ornament.call("set_active", true)
	_assert(bool(chat_ornament.call("is_revealed")), "Web contextual toolbar reveals on hover/focus")
	chat_ornament.call("set_active", false)
	_assert(chat_overflow != null and int(chat_overflow.call("get_item_count")) >= 5 and chat_overflow.call("has_item", "pin") and chat_overflow.call("has_item", "reload") and chat_overflow.call("has_item", "toggle_detail"), "Web window exposes browser and dwell detail actions in overflow menu")
	_assert(chat_overflow != null and chat_overflow.call("has_item", "edit_url"), "Compact web overflow exposes Editar URL")
	chat_panel.call("_begin_url_edit")
	_assert(chat_url_row is CanvasItem and (chat_url_row as CanvasItem).visible, "Editing URL temporarily reveals the compact URL row")
	chat_panel.call("_finish_url_edit")
	_assert(chat_url_row is CanvasItem and not (chat_url_row as CanvasItem).visible, "Finishing URL edit folds the URL row again")
	_assert(not bool(dynui_panel.call("is_detail_expanded")), "DynUI starts collapsed in rest state")
	chat_panel.call("advance_dwell_for_test", 8.1)
	_assert(bool(chat_panel.call("is_detail_expanded")), "Chat panel expands detail overlay after +8s dwell")
	listing_panel.call("advance_dwell_for_test", 8.1)
	_assert(bool(listing_panel.call("is_detail_expanded")) and not bool(chat_panel.call("is_detail_expanded")), "Expanding listing dwell preempts chat dwell (single active)")
	listing_panel.call("set_detail_expanded", false, "smoke_reset")
	_assert(String(pdf_panel.call("get_current_mode")) == "pdf", "PDF window uses the real native PDF renderer surface")
	var pdf_web_toolbar: Variant = pdf_panel.get("_toolbar_container")
	var pdf_page_row: Variant = pdf_panel.get("_pdf_controls_row")
	_assert(pdf_web_toolbar is CanvasItem and not (pdf_web_toolbar as CanvasItem).visible, "PDF window hides browser toolbar in PDF mode")
	_assert(pdf_page_row is CanvasItem and (pdf_page_row as CanvasItem).visible, "PDF window shows minimal page header in PDF mode")
	_assert(pdf_panel.find_child("WindowControls", true, false) == null, "Minimal chrome removes legacy traffic light WindowControls")

	# Browser features: editable URL navigation, history, home and bookmarks.
	var chat_home_url: String = String(chat_panel.call("get_current_url"))
	chat_panel.call("load_url", "https://example.com/", "Example")
	_assert(String(chat_panel.call("get_current_url")) == "https://example.com/", "Browser load_url navigates to a new URL")
	chat_panel.call("go_back")
	_assert(String(chat_panel.call("get_current_url")) == chat_home_url and bool(chat_panel.call("can_go_forward")), "Browser go_back returns to previous URL and fills forward history")
	chat_panel.call("go_forward")
	_assert(String(chat_panel.call("get_current_url")) == "https://example.com/", "Browser go_forward follows history")
	chat_panel.call("go_home")
	_assert(String(chat_panel.call("get_current_url")) == chat_home_url, "Browser go_home returns to the panel home URL")
	dynui_panel.call("load_url", "https://example.org/", "Example Org")
	dynui_panel.call("go_home")
	_assert(String(dynui_panel.call("get_current_mode")) == "html" and String(dynui_panel.call("get_current_url")) == "https://caba.local/dynui", "Browser home returns local HTML web app to its home page")
	chat_panel.call("set_pinned", true)

	var gallery: Node3D = pw.call("get_panel_for_item", "gallery_tabs") as Node3D
	_assert(gallery != null and int(gallery.call("get_card_count")) == 5, "Old gallery hosts 5 project tab cards")
	_assert(gallery.has_signal("card_selected"), "Project gallery keeps card_selected signal")
	# Project HTML assets exist in the seeded user copy.
	_assert(FileAccess.file_exists(ProjectSettings.globalize_path(user_root.path_join("caba-locales.spatialworkspace/assets/web/dynui.html"))), "DynUI web asset seeded to user://")
	_assert(FileAccess.file_exists(ProjectSettings.globalize_path(user_root.path_join("caba-locales.spatialworkspace/assets/habilitacion-3756.pdf"))), "PDF asset seeded to user://")
	_assert(FileAccess.file_exists(ProjectSettings.globalize_path(user_root.path_join("caba-locales.spatialworkspace/assets/map_style_nuestra.json"))), "Native MapLibre style asset seeded")

	# Input MapLibre native asset metadata (geojson + locales + styles).
	var geo_text: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path(user_root.path_join("caba-locales.spatialworkspace/assets/caba_barrios.geojson")))
	var geo_data: Variant = JSON.parse_string(geo_text)
	_assert(geo_data is Dictionary and ((geo_data as Dictionary).get("features", []) as Array).size() == 48, "Enriched barrios GeoJSON has 48 features")
	var locals_text: String = FileAccess.get_file_as_string(ProjectSettings.globalize_path(user_root.path_join("caba-locales.spatialworkspace/assets/locales20.json")))
	var locals_data: Variant = JSON.parse_string(locals_text)
	_assert(locals_data is Array and (locals_data as Array).size() == 20, "Locales dataset has 20 geocoded spots")

	var idea: Node3D = pw.call("get_idea_map") as Node3D
	var tether: Node3D = pw.call("get_tether_layer") as Node3D
	_assert(idea != null and idea.get_parent() == pw, "Project Idea Map uses legacy IdeaGraph3D (parented to workspace)")
	_assert(tether != null, "Tether layer exists")
	_assert(int(idea.call("get_node_count")) == 5, "Legacy Idea Map has 5 project nodes")
	_assert(idea.get_node_or_null("IdeaCrystal") != null and idea.get_node_or_null("Halo") != null, "Legacy Idea Map keeps crystal + halo visuals")
	_assert(idea.get_node_or_null("GrabBar") != null, "Legacy Idea Map keeps its GrabBar")

	# Web selection event -> global selection -> native map + dynui propagation.
	dynui_panel.emit_signal("web_event_received", {"type": "select_barrio", "key": "belgrano"})
	_assert(String(pw.call("get_selection_barrio")) == "belgrano", "Web dynui select_barrio event updates project selection")
	_assert(String(map_panel.call("get_selected_barrio")) == "belgrano", "Map panel follows web selection")
	var state: Dictionary = pw.call("get_state_summary") as Dictionary
	var sel_info: Dictionary = state.get("selection", {}) as Dictionary
	_assert(String(sel_info.get("barrio_name", "")) == "Belgrano", "Project state reports Belgrano selection")

	# Tethers: hidden by default, shown only while a node is locked/hovered.
	await process_frame
	_assert(not bool(tether.call("is_showing")), "Tethers hidden with no hovered/locked node")
	idea.call("set_locked_node", "n_local")
	await process_frame
	await process_frame
	_assert(bool(tether.call("is_showing")), "Tethers visible while an Idea Map node is locked")
	_assert(int(tether.call("get_active_target_count")) == 2, "n_local draws two tethers (listing + chat)")
	idea.call("set_locked_node", "")
	await process_frame
	await process_frame
	_assert(not bool(tether.call("is_showing")), "Tethers hide again after releasing node")

	# Close web panel -> hidden; gallery card -> reopened.
	listing_panel.emit_signal("close_requested")
	_assert(not listing_panel.visible, "Closing project web panel hides it")
	var st_closed: Dictionary = pw.call("get_state_summary") as Dictionary
	var found_closed: bool = false
	for it_v in (st_closed.get("items", []) as Array):
		if it_v is Dictionary and String((it_v as Dictionary).get("id", "")) == "listing_cdp":
			found_closed = not bool((it_v as Dictionary).get("open", true))
	_assert(found_closed, "Project state records closed item")
	gallery.emit_signal("card_selected", "listing_cdp", "Website", "WEB", "")
	_assert(listing_panel.visible, "Old gallery card reopens its linked web panel")

	# Organizer shelf: stow / persist / unstow project items and undo/redo.
	var shelf: Node3D = pw.call("get_organizer_shelf") as Node3D
	_assert(shelf != null and shelf == gallery, "Organizer shelf replaces the legacy gallery surface")
	_assert(shelf != null and shelf.has_method("get_shelf_state"), "Organizer shelf exposes get_shelf_state")
	var saved_listing_pos := Vector3(0.63, 1.37, -1.21)
	listing_panel.position = saved_listing_pos
	var shelf_rt: Node = coord.call("get_agent_runtime") as Node
	var hist_before_depth: int = 0
	if shelf_rt != null and shelf_rt.has_method("get_action_history"):
		var h_before: Variant = shelf_rt.call("get_action_history")
		if h_before != null and h_before.has_method("get_status"):
			hist_before_depth = int((h_before.call("get_status") as Dictionary).get("undo_depth", 0))
	var stow_res: Dictionary = pw.call("stow_surface", "listing_cdp", listing_panel, "hand") as Dictionary
	_assert(bool(stow_res.get("ok", false)) and not listing_panel.visible, "stow_surface hides listing_cdp")
	var st_stowed: Dictionary = pw.call("get_state_summary") as Dictionary
	var stowed_ids: Array = []
	if st_stowed.get("stowed_ids", null) is Array:
		stowed_ids = st_stowed["stowed_ids"] as Array
	_assert(stowed_ids.has("listing_cdp"), "get_state_summary().stowed_ids includes listing_cdp")
	var shelf_stowed_v: Variant = shelf.call("get_stowed_ids") if shelf != null else []
	_assert(shelf_stowed_v is Array and (shelf_stowed_v as Array).has("listing_cdp"), "Organizer shelf get_stowed_ids includes listing_cdp")
	var hist_after_depth: int = hist_before_depth
	if shelf_rt != null and shelf_rt.has_method("get_action_history"):
		var h_after: Variant = shelf_rt.call("get_action_history")
		if h_after != null and h_after.has_method("get_status"):
			hist_after_depth = int((h_after.call("get_status") as Dictionary).get("undo_depth", 0))
	_assert(hist_after_depth == hist_before_depth + 1, "stow_surface records a reversible action in history")

	# Persist stowed state into gallery_tabs.data.stowed and verify reload.
	var shelf_flush: Dictionary = pw.call("flush_save") as Dictionary
	_assert(bool(shelf_flush.get("ok", false)), "Autosave after stow succeeds")
	var store_shelf: RefCounted = StoreScript.new()
	var reload_shelf_res: Dictionary = store_shelf.call("load_project", "caba-locales") as Dictionary
	_assert(bool(reload_shelf_res.get("ok", false)), "Manifest with stowed entry reloads")
	var reloaded_shelf: Dictionary = reload_shelf_res.get("project", {}) as Dictionary
	var persisted_stowed: Array = []
	for item_v in (reloaded_shelf.get("items", []) as Array):
		if item_v is Dictionary and String((item_v as Dictionary).get("id", "")) == "gallery_tabs":
			var gdata: Dictionary = (item_v as Dictionary).get("data", {}) as Dictionary
			if gdata.get("stowed", null) is Array:
				persisted_stowed = gdata["stowed"] as Array
	var first_stowed_id: String = ""
	if not persisted_stowed.is_empty() and persisted_stowed[0] is Dictionary:
		first_stowed_id = String((persisted_stowed[0] as Dictionary).get("id", ""))
	_assert(persisted_stowed.size() == 1 and first_stowed_id == "listing_cdp", "Stowed entry persists in gallery_tabs.data.stowed")

	# Undo/redo of stow via agent runtime history.
	if shelf_rt != null:
		var und_res: Dictionary = shelf_rt.call("undo") as Dictionary
		_assert(bool(und_res.get("ok", false)) and listing_panel.visible, "Undo of stow restores listing_cdp visibility")
		var st_undone: Dictionary = pw.call("get_state_summary") as Dictionary
		var undone_ids: Array = []
		if st_undone.get("stowed_ids", null) is Array:
			undone_ids = st_undone["stowed_ids"] as Array
		_assert(not undone_ids.has("listing_cdp"), "Undo clears listing_cdp from stowed_ids")
		var red_res: Dictionary = shelf_rt.call("redo") as Dictionary
		_assert(bool(red_res.get("ok", false)) and not listing_panel.visible, "Redo of stow hides listing_cdp again")

	# Unstow restores visibility and saved position.
	var unstow_res: Dictionary = pw.call("unstow_surface", "listing_cdp", Vector3.INF, "hand") as Dictionary
	_assert(bool(unstow_res.get("ok", false)) and listing_panel.visible, "unstow_surface restores listing_cdp visibility")
	_assert(listing_panel.position.distance_to(saved_listing_pos) < 0.001, "unstow_surface restores saved position")
	var st_unstowed: Dictionary = pw.call("get_state_summary") as Dictionary
	var unstowed_ids: Array = []
	if st_unstowed.get("stowed_ids", null) is Array:
		unstowed_ids = st_unstowed["stowed_ids"] as Array
	_assert(not unstowed_ids.has("listing_cdp"), "unstow removes listing_cdp from stowed_ids")

	# External SpatialVolume3D can be stowed/unstowed through the same surface API.
	var test_vol := SpatialVolume3DScript.new() as Node3D
	test_vol.name = "SmokeTestVolume3D"
	test_vol.set("volume_id", "smoke_test_volume")
	test_vol.set("volume_title", "Volumen de prueba")
	var vol_pos := Vector3(0.34, 1.18, -1.34)
	test_vol.position = vol_pos
	root.add_child(test_vol)
	var shelf_reg: Variant = coord.call("get_scene_registry") if coord.has_method("get_scene_registry") else null
	if shelf_reg != null and shelf_reg.has_method("register_object"):
		shelf_reg.call("register_object", "smoke_test_volume", test_vol, "volume", "Volumen de prueba", [])
	pw.call("sync_organizer_shelf")
	var vol_stow: Dictionary = pw.call("stow_surface", "smoke_test_volume", test_vol, "hand") as Dictionary
	_assert(bool(vol_stow.get("ok", false)) and not test_vol.visible, "stow_surface hides external SpatialVolume3D")
	var shelf_vol_ids_v: Variant = shelf.call("get_stowed_ids") if shelf != null else []
	_assert(shelf_vol_ids_v is Array and (shelf_vol_ids_v as Array).has("smoke_test_volume"), "Organizer shelf tracks stowed external volume")
	var vol_unstow: Dictionary = pw.call("unstow_surface", "smoke_test_volume", Vector3.INF, "hand") as Dictionary
	_assert(bool(vol_unstow.get("ok", false)) and test_vol.visible, "unstow_surface restores external SpatialVolume3D visibility")
	_assert(test_vol.position.distance_to(vol_pos) < 0.001, "External volume restores its saved position")
	if shelf_reg != null and shelf_reg.has_method("unregister_object"):
		shelf_reg.call("unregister_object", "smoke_test_volume")
	test_vol.queue_free()

	# Chat message event persists into manifest; save and reload restores state.
	chat_panel.emit_signal("web_event_received", {"type": "chat_message", "role": "me", "text": "¿Hay expensas?"})
	var flush_res: Dictionary = pw.call("flush_save") as Dictionary
	_assert(bool(flush_res.get("ok", false)), "Project autosave flush succeeds")
	var store: RefCounted = StoreScript.new()
	var reload_res: Dictionary = store.call("load_project", "caba-locales") as Dictionary
	_assert(bool(reload_res.get("ok", false)), "Saved project manifest reloads")
	var reloaded: Dictionary = reload_res.get("project", {}) as Dictionary
	_assert(String((reloaded.get("selection", {}) as Dictionary).get("barrio_key", "")) == "belgrano", "Saved selection persists")
	var chat_msgs: Array = []
	var chat_bookmarked: bool = false
	var chat_bookmark_url: String = ""
	for item_v in (reloaded.get("items", []) as Array):
		if item_v is Dictionary and String((item_v as Dictionary).get("id", "")) == "chat_inmo":
			var cdata: Dictionary = (item_v as Dictionary).get("data", {}) as Dictionary
			if cdata.get("messages", null) is Array:
				chat_msgs = cdata["messages"] as Array
			chat_bookmarked = bool(cdata.get("bookmarked", false))
			chat_bookmark_url = String(cdata.get("bookmark_url", ""))
	_assert(chat_msgs.size() == 4, "New chat message persists in manifest")
	_assert(chat_bookmarked and chat_bookmark_url == chat_home_url, "Browser bookmark persists in project manifest")

	var re_res: Dictionary = coord.call("open_project", "caba-locales") as Dictionary
	_assert(bool(re_res.get("ok", false)) and String(re_res.get("selection", "")) == "belgrano", "Project reopens with saved selection")
	var pw2: Node3D = coord.call("get_project_workspace") as Node3D
	var map2: Control = pw2.call("get_content_for_item", "map_main") as Control
	_assert(String(map2.call("get_selected_barrio")) == "belgrano", "Reopened map panel restores saved barrio")

	var spot_items: Array = coord.call("get_project_spotlight_items") as Array
	_assert(spot_items.size() >= 6, "Spotlight gets project, item and barrio entries")
	var app_entry: Dictionary = AppRegistryScript.get_app("caba_locales")
	_assert(not app_entry.is_empty(), "AppRegistry exposes caba_locales project entry")

	# Spotlight action handlers route to the project host.
	var rt: Node = coord.call("get_agent_runtime") as Node
	rt.call("_on_spotlight_action", "project_select_barrio", {"project_id": "caba-locales", "barrio_key": "palermo"})
	var st_spot: Dictionary = coord.call("get_project_state") as Dictionary
	_assert(String((st_spot.get("selection", {}) as Dictionary).get("barrio_name", "")) == "Palermo", "Spotlight project_select_barrio selects Palermo")
	rt.call("_on_spotlight_action", "project_focus_item", {"project_id": "caba-locales", "item_id": "map_main"})
	_assert(bool((coord.call("get_project_state") as Dictionary).get("ok", false)), "project_focus_item Spotlight action keeps project available")

	coord.call("close_project")
	_assert(coord.call("get_project_workspace") == null or not bool((coord.call("get_project_workspace") as Object).call("is_loaded")), "close_project unloads project")
	rt.call("_on_spotlight_action", "project_select_barrio", {"project_id": "caba-locales", "barrio_key": "almagro"})
	_assert(coord.call("get_project_workspace") == null or bool((coord.call("get_project_workspace") as Object).call("is_loaded")), "Spotlight barrio action opens the project when closed")

	main_inst.queue_free()
	for _j in range(3):
		await process_frame
	_restore_backup(had_existing, abs_project, abs_backup)
	if _failures.is_empty():
		print("PROJECT_WORKSPACE_SMOKE_TEST_OK")
		quit(0)
	else:
		printerr("PROJECT_WORKSPACE_SMOKE_TEST_FAILED (%d failures)" % _failures.size())
		quit(1)


func _restore_backup(had_existing: bool, abs_project: String, abs_backup: String) -> void:
	_rm_tree_abs(abs_project)
	if had_existing:
		_copy_tree_abs(abs_backup, abs_project)
	_rm_tree_abs(abs_backup)


func _rm_tree_abs(abs_path: String) -> void:
	var dir := DirAccess.open(abs_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var p: String = abs_path.path_join(entry)
			if dir.current_is_dir():
				_rm_tree_abs(p)
			else:
				DirAccess.remove_absolute(p)
		entry = dir.get_next()
	dir.list_dir_end()
	DirAccess.remove_absolute(abs_path)


func _copy_tree_abs(src: String, dst: String) -> void:
	DirAccess.make_dir_recursive_absolute(dst)
	var dir := DirAccess.open(src)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var s: String = src.path_join(entry)
			var d: String = dst.path_join(entry)
			if dir.current_is_dir():
				_copy_tree_abs(s, d)
			else:
				var bytes: PackedByteArray = FileAccess.get_file_as_bytes(s)
				var f := FileAccess.open(d, FileAccess.WRITE)
				if f != null:
					f.store_buffer(bytes)
					f.close()
		entry = dir.get_next()
	dir.list_dir_end()
