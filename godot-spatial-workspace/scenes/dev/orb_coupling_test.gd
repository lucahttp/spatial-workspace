extends SceneTree
## Headless integration test for the Orb proposal/"Dale" flow, project session
## coupling, real focus + reverse Idea Map highlight, cross-origin context
## strips, selection history and agent context injection.
##
## Run:
##   Godot --headless --xr-mode off --path godot-spatial-workspace \
##     --script res://scenes/dev/orb_coupling_test.gd

const ActionRegistryScript := preload("res://scripts/workspace/spatial_action_registry.gd")

var _failures: PackedStringArray = PackedStringArray()


func _target_has_node(idea: Node3D, item_id: String, node_id: String) -> bool:
	var v: Variant = idea.call("get_nodes_for_target", item_id)
	return v is Array and (v as Array).has(node_id)


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[ORB COUPLING FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	var user_root := "user://projects"
	var project_dir := user_root.path_join("caba-locales.spatialworkspace")
	var backup_dir := "user://orb_coupling_backup_tmp"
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

	var open_res: Dictionary = coord.call("open_project", "caba-locales") as Dictionary
	_assert(bool(open_res.get("ok", false)), "open_project succeeds")
	var pw: Node3D = coord.call("get_project_workspace") as Node3D
	_assert(pw != null and bool(pw.call("is_loaded")), "ProjectWorkspace loaded")
	if pw == null:
		main_inst.queue_free()
		_restore_backup(had_existing, abs_project, abs_backup)
		quit(1)
		return
	await process_frame
	await process_frame

	# --- Project signals connected + shared session ------------------------
	var ev0: Dictionary = coord.call("get_project_signal_events") as Dictionary
	_assert(int(ev0.get("loaded", 0)) >= 1, "workspace received project_loaded")
	var session: RefCounted = coord.call("get_session")
	_assert(session != null and session == pw.call("get_session"), "Workspace and ProjectWorkspace share one session")
	_assert(String(session.get("barrio_key")) == "villa crespo", "Session starts on Villa Crespo")
	_assert(String(session.get("local_id")) == "cdp-3756", "Session starts on local cdp-3756")

	# --- Cross-origin context strip + selection sync ------------------------
	var listing_panel: Node3D = pw.call("get_panel_for_item", "listing_cdp") as Node3D
	var chat_panel: Node3D = pw.call("get_panel_for_item", "chat_inmo") as Node3D
	var pdf_panel: Node3D = pw.call("get_panel_for_item", "doc_hab") as Node3D
	var dynui_panel: Node3D = pw.call("get_panel_for_item", "dynui_insights") as Node3D
	await process_frame
	var ctx0: String = String(listing_panel.call("get_project_context"))
	_assert(ctx0.contains("Villa Crespo") and ctx0.contains("cdp-3756"), "Listing panel shows native project context strip")
	_assert(String(chat_panel.call("get_project_context")).contains("Villa Crespo"), "Chat panel shows native context strip")
	_assert(String(pdf_panel.call("get_project_context")).contains("Villa Crespo"), "PDF panel shows native context strip")

	# --- Selection history undo/redo + voice barrio selection ---------------
	var rt: Node = coord.call("get_agent_runtime") as Node
	var sel_res: Dictionary = coord.call("project_select_barrio", "belgrano", "voice") as Dictionary
	_assert(bool(sel_res.get("ok", false)) and bool(sel_res.get("changed", false)), "Voice selects Belgrano")
	_assert(String(listing_panel.call("get_project_context")).contains("Belgrano"), "Listing context strip follows Belgrano")
	var sel_state: Dictionary = pw.call("get_state_summary") as Dictionary
	_assert(String((sel_state.get("selection", {}) as Dictionary).get("barrio_name", "")) == "Belgrano", "Project state reports Belgrano")
	var ev1: Dictionary = coord.call("get_project_signal_events") as Dictionary
	_assert(int(ev1.get("barrio", 0)) > int(ev0.get("barrio", 0)), "workspace received barrio_selection_changed")
	var undo_sel: Dictionary = rt.call("undo") as Dictionary
	_assert(bool(undo_sel.get("ok", false)) and String(pw.call("get_selection_barrio")) == "villa crespo", "Undo reverts barrio selection to Villa Crespo")
	var redo_sel: Dictionary = rt.call("redo") as Dictionary
	_assert(bool(redo_sel.get("ok", false)) and String(pw.call("get_selection_barrio")) == "belgrano", "Redo restores Belgrano selection")

	# Local selection sync + history
	var dyn_sel := {"local_id": "", "n": 0}
	# Use a synthetic web_event local_selected; project records history too.
	dynui_panel.emit_signal("web_event_received", {"type": "local_selected", "local_id": "local-test-2"})
	_assert(String(session.get("local_id")) == "local-test-2", "Local selection updates the session")
	_assert(String(listing_panel.call("get_project_context")).contains("local-test-2"), "Context strip follows local selection")
	var undo_local: Dictionary = rt.call("undo") as Dictionary
	_assert(bool(undo_local.get("ok", false)) and String(session.get("local_id")) == "cdp-3756", "Undo reverts local selection")

	# --- Real focus + reverse Idea Map highlight ----------------------------
	listing_panel.position = Vector3(6.0, 0.4, 2.0)
	var focus_res: Dictionary = coord.call("project_focus_item", "listing_cdp") as Dictionary
	_assert(bool(focus_res.get("ok", false)), "project_focus_item succeeds")
	_assert(bool(focus_res.get("brought_to_front", false)), "Far-away panel is brought into comfortable field of view")
	_assert(String(session.get("focused_item_id")) == "listing_cdp", "Focus updates session")
	var idea: Node3D = pw.call("get_idea_map") as Node3D
	var listing_nodes_v: Variant = idea.call("get_nodes_for_target", "listing_cdp") if idea != null else []
	_assert(listing_nodes_v is Array and (listing_nodes_v as Array).has("n_local"), "Idea Map links listing_cdp to n_local")
	_assert(String(idea.call("get_highlighted_target")) == "listing_cdp", "Focus sets reverse highlight on linked Idea Map target")
	await process_frame
	await process_frame
	var tether: Node3D = pw.call("get_tether_layer") as Node3D
	_assert(tether != null and bool(tether.call("is_showing")), "Reverse highlight draws dashed tethers for focused window")
	var ev2: Dictionary = coord.call("get_project_signal_events") as Dictionary
	_assert(int(ev2.get("focused", 0)) > int(ev1.get("focused", 0)), "workspace received item_focused")

	# --- Orb proposal / Dale (voice) ----------------------------------------
	var parts_before_search: int = (coord.call("get_generative_parts") as Array).size()
	var orb: Node3D = coord.get("_orb") as Node3D
	_assert(orb != null, "ThinkingOrb exists")
	var prop1_v: Variant = coord.call("submit_voice_command", "Buscame modelos 3D en internet")
	var prop1: Dictionary = prop1_v if prop1_v is Dictionary else {}
	_assert(bool(prop1.get("pending", false)) and String(prop1.get("intent", "")) == "search_3d_models", "Orb emits pending proposal for 3D search")
	_assert(not bool(prop1.get("executed", false)), "3D search is not executed before Dale")
	_assert((coord.call("get_generative_parts") as Array).size() == parts_before_search, "No 3D volume spawned before confirmation")
	_assert(bool(coord.call("has_pending_proposal")), "Workspace exposes pending proposal")
	var card: Node3D = coord.call("get_proposal_card") as Node3D
	_assert(card != null and bool(card.call("is_showing")), "Proposal card is visible")
	_assert(String(card.call("get_summary_text")).contains("modelos 3D"), "Proposal card summarizes the 3D search")
	_assert(String(orb.call("get_reply_bubble_text")) == "¿Dale?", "Orb asks for confirmation before executing")

	# New 3D voice command while pending replaces the proposal (no stacking).
	var prop_chair_v: Variant = coord.call("submit_voice_command", "Armame una silla en 3D")
	var prop_chair: Dictionary = prop_chair_v if prop_chair_v is Dictionary else {}
	_assert(bool(prop_chair.get("pending", false)) and String(prop_chair.get("intent", "")) == "create_object_3d", "Orb emits pending proposal for chair")
	_assert(String(prop_chair.get("proposal_id", "")) != String(prop1.get("proposal_id", "")), "New proposal replaces previous id")
	_assert(String(card.call("get_summary_text")).contains("Silla 3D"), "Card updates to chair proposal")

	# Context change invalidates pending proposal.
	coord.call("project_select_barrio", "almagro", "hand")
	_assert(not bool(coord.call("has_pending_proposal")), "Context change invalidates pending proposal")
	_assert(not bool(card.call("is_showing")), "Card hides when proposal is invalidated")
	var stale_confirm_v: Variant = coord.call("submit_voice_command", "dale")
	var stale_confirm: Dictionary = stale_confirm_v if stale_confirm_v is Dictionary else {}
	_assert(not bool(stale_confirm.get("ok", true)) and String(stale_confirm.get("reason", "")) == "no_pending", "Dale without valid proposal does nothing")

	# Focus changes do not cancel an in-flight proposal; selection changes do.
	coord.call("submit_voice_command", "Armame una silla en 3D")
	coord.call("project_focus_item", "map_main")
	_assert(bool(coord.call("has_pending_proposal")), "Focus change keeps pending proposal alive")
	coord.call("cancel_pending_proposal", "test", "test")

	# PICO captions: proposals and results are mirrored as spatial captions.
	var caption_mgr_v: Variant = coord.call("get_settings_manager")
	if caption_mgr_v != null and caption_mgr_v.has_method("set_setting"):
		caption_mgr_v.call("set_setting", "captions_enabled", true, false, "test")
		caption_mgr_v.call("set_setting", "captions_font_scale", 1.0, false, "test")

	# Confirm chair by voice.
	coord.call("submit_voice_command", "Armame una silla en 3D")
	var caption_card: Node3D = coord.call("get_caption_card") as Node3D
	var caption_overlay: Control = caption_card.call("get_overlay") as Control if caption_card != null else null
	_assert(caption_card != null and bool(caption_card.call("is_showing")), "Proposal shows the PICO caption card")
	_assert(caption_overlay != null and String(caption_overlay.call("get_current_caption")).contains("Dale"), "Proposal caption asks for Dale confirmation")
	var confirm_chair_v: Variant = coord.call("submit_voice_command", "dale")
	var confirm_chair: Dictionary = confirm_chair_v if confirm_chair_v is Dictionary else {}
	_assert(bool(confirm_chair.get("ok", false)) and bool(confirm_chair.get("executed", false)), "Voice 'dale' executes chair proposal")
	_assert(String(confirm_chair.get("intent", "")) == "create_object_3d", "Confirmed execution reports intent")
	_assert((coord.call("get_generative_parts") as Array).size() == parts_before_search + 1, "Exactly one 3D part spawned after Dale")
	_assert(not bool(coord.call("has_pending_proposal")), "Pending proposal cleared after confirm")
	_assert(String(orb.call("get_reply_bubble_text")) == "Dale", "Orb replies Dale after execution")
	_assert(caption_overlay != null and String(caption_overlay.call("get_current_caption")).begins_with("Listo:"), "Confirmed creation shows the result caption")
	var double_res_v: Variant = coord.call("submit_voice_command", "dale")
	var double_res: Dictionary = double_res_v if double_res_v is Dictionary else {}
	_assert(not bool(double_res.get("ok", true)) and String(double_res.get("reason", "")) == "no_pending", "Second Dale does not double-execute")
	_assert((coord.call("get_generative_parts") as Array).size() == parts_before_search + 1, "No duplicate 3D part after double Dale")

	# Cancel by voice: no execution.
	coord.call("submit_voice_command", "Buscame modelos 3D en internet")
	var cancel_v: Variant = coord.call("submit_voice_command", "cancelar")
	var cancel_res: Dictionary = cancel_v if cancel_v is Dictionary else {}
	_assert(bool(cancel_res.get("cancelled", false)), "Voice 'cancelar' cancels pending proposal")
	_assert(caption_overlay != null and String(caption_overlay.call("get_current_caption")).contains("cancelada"), "Cancel shows cancellation caption")
	_assert(not bool(cancel_res.get("executed", true)), "Cancelled proposal does not execute")
	_assert((coord.call("get_generative_parts") as Array).size() == parts_before_search + 1, "No 3D part spawned after cancel")

	# Confirm via 3D card button.
	coord.call("submit_voice_command", "Buscame modelos 3D en internet")
	card.call("press_for_test", "confirm")
	var last_res: Dictionary = coord.call("get_last_proposal_result") as Dictionary
	_assert(bool(last_res.get("ok", false)) and bool(last_res.get("executed", false)) and String(last_res.get("confirmed_by", "")) == "button", "Card Dale button confirms and executes")
	_assert((coord.call("get_generative_parts") as Array).size() > parts_before_search + 1, "Card button confirmation spawned 3D search models")

	# Gesture confirm only works with pending proposal.
	coord.call("submit_voice_command", "Armame una mesa en 3D")
	var gesture_ok_v: Variant = coord.get("_voice_helper").call("handle_gesture_intent", coord, {"acted": true, "intent": "confirm_action", "gesture": "thumbs_up"})
	_assert(bool(gesture_ok_v), "Thumbs-up confirms an active proposal")
	_assert(not bool(coord.call("has_pending_proposal")), "Gesture confirm clears pending proposal")
	var gesture_none_v: Variant = coord.get("_voice_helper").call("handle_gesture_intent", coord, {"acted": true, "intent": "confirm_action", "gesture": "thumbs_up"})
	_assert(not bool(gesture_none_v), "Thumbs-up without pending proposal does not trigger confirm_action")

	# STT orb target routes to the local parser (no longer a dead branch).
	rt.set("_dictation_target", "orb")
	rt.call("_on_stt_transcription_ready", "Armame una lámpara en 3D", "local", 120)
	_assert(bool(coord.call("has_pending_proposal")), "STT target 'orb' creates pending proposal")
	_assert(String((coord.call("get_pending_proposal") as Dictionary).get("intent", "")) == "create_object_3d", "STT orb transcript parsed as create_object_3d")
	coord.call("cancel_pending_proposal", "test", "test")

	# Quick actions execute directly (explicit click = consent, no double prompt).
	coord.call("clear_generative_parts")
	var parts_before_quick: int = (coord.call("get_generative_parts") as Array).size()
	rt.call("_on_spotlight_action", "quick_action", {"id": "create_3d_chair"})
	_assert(not bool(coord.call("has_pending_proposal")), "Quick action does not open a pending proposal")
	_assert((coord.call("get_generative_parts") as Array).size() == parts_before_quick + 1, "Quick action executes directly and spawns one part")
	_assert(String(orb.call("get_reply_bubble_text")) == "Dale", "Quick action shows Dale result")

	# --- Agent context injection --------------------------------------------
	var ctx_block: String = String(coord.call("build_agent_context_block"))
	_assert(ctx_block.contains("CONTEXTO_XR") and ctx_block.contains("Almagro"), "Context block includes project + selected barrio")
	_assert(ctx_block.contains("Foco"), "Context block includes focus line")
	var studio: Node3D = rt.call("open_agent_studio", "", "hand") as Node3D
	_assert(studio != null and String(studio.call("get_context_prefix")).contains("CONTEXTO_XR"), "Agent Studio receives context prefix")
	var side: Node3D = rt.call("open_side_chat", "", "", "hand") as Node3D
	_assert(side != null and String(side.call("get_context_prefix")).contains("CONTEXTO_XR"), "Side Chat receives context prefix")
	var side_ctx: String = String(side.call("get_side_chat_context")) if side.has_method("get_side_chat_context") else String(side.get("_side_chat_context"))
	_assert(side_ctx.contains("CABA Locales") and side_ctx != "Side Chat", "Side Chat header uses real project context, not a display-only label")

	# --- "Agregar al proyecto" from Spotlight/agent --------------------------
	var add_web_v: Variant = coord.call("project_add_web", "https://example.com/local?x=1", "Local Ejemplo", {"actor": "hand"})
	var add_web: Dictionary = add_web_v if add_web_v is Dictionary else {}
	_assert(bool(add_web.get("ok", false)), "project_add_web succeeds")
	var web_iid: String = String(add_web.get("item_id", ""))
	_assert(not web_iid.is_empty() and pw.call("get_panel_for_item", web_iid) != null, "Added web surface is spawned")
	var web_panel: Node3D = pw.call("get_panel_for_item", web_iid) as Node3D
	_assert(web_panel != null and String(web_panel.call("get_current_url")).begins_with("https://example.com/local"), "Added web surface loads its URL")
	var web_nodes_v: Variant = idea.call("get_nodes_for_target", web_iid)
	_assert(web_nodes_v is Array and (web_nodes_v as Array).has(String(add_web.get("node_id", ""))), "Added web gets an Idea Map source node")
	_assert(String(web_panel.call("get_project_context")).contains("Almagro"), "Added project web shows context strip")
	var undo_web: Dictionary = rt.call("undo") as Dictionary
	_assert(bool(undo_web.get("ok", false)) and pw.call("get_panel_for_item", web_iid) == null, "Undo removes added web surface")
	var web_nodes_after_undo_v: Variant = idea.call("get_nodes_for_target", web_iid)
	_assert(web_nodes_after_undo_v is Array and (web_nodes_after_undo_v as Array).is_empty(), "Undo removes linked Idea Map node")
	var redo_web: Dictionary = rt.call("redo") as Dictionary
	_assert(bool(redo_web.get("ok", false)) and pw.call("get_panel_for_item", web_iid) != null, "Redo restores added web surface")
	_assert(_target_has_node(idea, web_iid, String(add_web.get("node_id", ""))), "Redo restores linked Idea Map node")

	# Add a PDF from the project assets (persisted with Idea Map link).
	var add_pdf_v: Variant = coord.call("project_add_pdf", "assets/habilitacion-3756.pdf", "Planos extra", {"actor": "hand"})
	var add_pdf: Dictionary = add_pdf_v if add_pdf_v is Dictionary else {}
	var pdf_iid: String = String(add_pdf.get("item_id", ""))
	_assert(bool(add_pdf.get("ok", false)) and pw.call("get_panel_for_item", pdf_iid) != null, "project_add_pdf spawns a PDF surface from project assets")
	var pdf_extra_panel: Node3D = pw.call("get_panel_for_item", pdf_iid) as Node3D
	_assert(pdf_extra_panel != null and String(pdf_extra_panel.call("get_current_mode")) == "pdf", "Added PDF uses the native PDF surface")
	_assert(pdf_extra_panel != null and String(pdf_extra_panel.call("get_project_context")).contains("Almagro"), "Added PDF shows native context strip")
	_assert(_target_has_node(idea, pdf_iid, String(add_pdf.get("node_id", ""))), "Added PDF gets an Idea Map source node")
	var missing_pdf_v: Variant = coord.call("project_add_pdf", "assets/no-existe.pdf", "Nope", {"actor": "hand"})
	_assert(not bool((missing_pdf_v as Dictionary).get("ok", true)), "project_add_pdf rejects missing project assets")

	# Add a native DynUI surface and link it into the Idea Map.
	var add_dyn_v: Variant = coord.call("project_add_dynui", "DynUI extra", {"actor": "hand"})
	var add_dyn: Dictionary = add_dyn_v if add_dyn_v is Dictionary else {}
	var dyn_iid: String = String(add_dyn.get("item_id", ""))
	_assert(bool(add_dyn.get("ok", false)) and pw.call("get_panel_for_item", dyn_iid) != null, "project_add_dynui spawns a native DynUI surface")
	var dyn_panel: Node3D = pw.call("get_panel_for_item", dyn_iid) as Node3D
	_assert(dyn_panel != null and String(dyn_panel.get_meta("project_item_type", "")) == "dynui", "Added DynUI is a native project item")
	_assert(_target_has_node(idea, dyn_iid, String(add_dyn.get("node_id", ""))), "Added DynUI gets an Idea Map source node")

	# Add a custom geographic pin and link it into the map + Idea Map.
	var add_pin_v: Variant = coord.call("project_add_pin", {"label": "Local Belgrano", "lat": -34.563, "lon": -58.457, "barrio_key": "belgrano", "price": "$1.6M"}, {"actor": "hand"})
	var add_pin: Dictionary = add_pin_v if add_pin_v is Dictionary else {}
	var pin_id: String = String(add_pin.get("pin_id", ""))
	_assert(bool(add_pin.get("ok", false)) and not pin_id.is_empty(), "project_add_pin succeeds")
	var map_ctrl: Control = pw.call("get_content_for_item", "map_main") as Control
	var map_pins_v: Variant = map_ctrl.call("get_custom_pins") if map_ctrl != null and map_ctrl.has_method("get_custom_pins") else []
	var pin_on_map: bool = false
	if map_pins_v is Array:
		for mp_v in (map_pins_v as Array):
			if mp_v is Dictionary and String((mp_v as Dictionary).get("id", "")) == pin_id:
				pin_on_map = true
	_assert(pin_on_map, "Custom pin is forwarded to the project map panel")
	_assert(_target_has_node(idea, "map_main", String(add_pin.get("node_id", ""))), "Custom pin gets an Idea Map source node")
	var state_pins_v: Variant = (pw.call("get_state_summary") as Dictionary).get("pins", [])
	_assert(state_pins_v is Array and (state_pins_v as Array).size() == 1, "Project state summary includes the custom pin")
	var undo_pin: Dictionary = rt.call("undo") as Dictionary
	var map_pins_after_undo_v: Variant = map_ctrl.call("get_custom_pins") if map_ctrl != null and map_ctrl.has_method("get_custom_pins") else []
	_assert(bool(undo_pin.get("ok", false)) and (map_pins_after_undo_v as Array).is_empty(), "Undo removes the custom pin from map")
	var redo_pin: Dictionary = rt.call("redo") as Dictionary
	var map_pins_after_redo_v: Variant = map_ctrl.call("get_custom_pins") if map_ctrl != null and map_ctrl.has_method("get_custom_pins") else []
	_assert(bool(redo_pin.get("ok", false)) and (map_pins_after_redo_v as Array).size() == 1, "Redo restores the custom pin on the map")
	var invalid_pin_v: Variant = coord.call("project_add_pin", {"label": "Fuera", "lat": 10.0, "lon": -58.45}, {"actor": "hand"})
	_assert(not bool((invalid_pin_v as Dictionary).get("ok", true)), "project_add_pin rejects out-of-bounds coordinates")

	# Link an unlinked item to the Idea Map (and undo).
	var add_unlinked_v: Variant = coord.call("project_add_web", "https://example.org/doc", "Doc Ejemplo", {"actor": "hand", "link_idea": false})
	var add_unlinked: Dictionary = add_unlinked_v if add_unlinked_v is Dictionary else {}
	var unlinked_iid: String = String(add_unlinked.get("item_id", ""))
	_assert(bool(add_unlinked.get("ok", false)) and (idea.call("get_nodes_for_target", unlinked_iid) as Array).is_empty(), "Unlinked item starts without Idea Map node")
	var link_res_v: Variant = coord.call("project_link_idea", unlinked_iid, "Doc fuente", {"actor": "hand"})
	var link_res: Dictionary = link_res_v if link_res_v is Dictionary else {}
	var link_nid: String = String(link_res.get("node_id", ""))
	_assert(bool(link_res.get("ok", false)) and _target_has_node(idea, unlinked_iid, link_nid), "project_link_idea creates Idea Map link")
	var undo_link: Dictionary = rt.call("undo") as Dictionary
	_assert(bool(undo_link.get("ok", false)) and (idea.call("get_nodes_for_target", unlinked_iid) as Array).is_empty(), "Undo removes Idea Map link")
	var redo_link: Dictionary = rt.call("redo") as Dictionary
	_assert(bool(redo_link.get("ok", false)) and _target_has_node(idea, unlinked_iid, link_nid), "Redo restores Idea Map link")

	# --- Project compare (API, voice, MCP and Spotlight) --------------------
	var cmp_api_v: Variant = coord.call("project_compare", {"barrios": "villa crespo, palermo"})
	var cmp_api: Dictionary = cmp_api_v if cmp_api_v is Dictionary else {}
	var cmp_barrios_v: Variant = cmp_api.get("barrios", {})
	var cmp_rows: Array = []
	if cmp_barrios_v is Dictionary:
		cmp_rows = (cmp_barrios_v as Dictionary).get("rows", []) as Array
	_assert(bool(cmp_api.get("ok", false)) and String(cmp_api.get("kind", "")) == "barrios", "project_compare returns a barrio comparison")
	_assert(cmp_rows.size() == 2, "project_compare includes both requested barrios")
	_assert(String(cmp_api.get("summary", "")).contains("score"), "project_compare returns a Spanish summary")
	_assert(String(cmp_api.get("context_line", "")).contains("barrios:"), "project_compare returns a compact context line")
	var cmp_voice_v: Variant = coord.call("submit_voice_command", "compará villa crespo y palermo")
	var cmp_voice: Dictionary = cmp_voice_v if cmp_voice_v is Dictionary else {}
	_assert(bool(cmp_voice.get("ok", false)) and String(cmp_voice.get("handled", "")) == "project", "Voice compare routes to project compare")
	_assert(caption_overlay != null and String(caption_overlay.call("get_current_caption")).contains("score"), "Voice compare shows the summary caption")
	var cmp_mcp_v: Variant = rt.call("execute_mcp_tool", "project_compare", {"barrios": "villa crespo, palermo"})
	var cmp_mcp: Dictionary = cmp_mcp_v if cmp_mcp_v is Dictionary else {}
	_assert(bool(cmp_mcp.get("ok", false)) and String(cmp_mcp.get("kind", "")) == "barrios", "MCP project_compare tool executes")
	rt.call("_on_spotlight_action", "project_compare", {"barrios": "villa crespo, palermo"})
	_assert(caption_overlay != null and String(caption_overlay.call("get_current_caption")).contains("score"), "Spotlight project_compare updates the caption")

	# Added items persist in the project manifest.
	var add_flush: Dictionary = pw.call("flush_save") as Dictionary
	_assert(bool(add_flush.get("ok", false)), "Autosave after adding web items succeeds")
	var add_store: RefCounted = load("res://scripts/projects/spatial_project_store.gd").new()
	var add_reload: Dictionary = add_store.call("load_project", "caba-locales") as Dictionary
	var add_project: Dictionary = add_reload.get("project", {}) as Dictionary if bool(add_reload.get("ok", false)) else {}
	var found_web_item: bool = false
	for it_v in (add_project.get("items", []) as Array):
		if it_v is Dictionary and String((it_v as Dictionary).get("id", "")) == web_iid:
			found_web_item = String((((it_v as Dictionary).get("data", {}) as Dictionary)).get("url", "")) == "https://example.com/local?x=1"
	_assert(found_web_item, "Added web item and URL persist in manifest")

	# --- 3D provenance + anchor to project ----------------------------------
	coord.call("clear_generative_parts")
	coord.call("submit_voice_command", "Armame una silla en 3D")
	var chair_confirm_v: Variant = coord.call("submit_voice_command", "dale")
	var chair_confirm: Dictionary = chair_confirm_v if chair_confirm_v is Dictionary else {}
	_assert(bool(chair_confirm.get("ok", false)) and String(chair_confirm.get("generator", "")) == "procedural", "Procedural 3D reports generator")
	_assert(String(chair_confirm.get("provenance", "")).contains("Procedural"), "Procedural 3D reports honest provenance")
	var gen_order: Array = coord.get("_generative_order") as Array
	var chair_pid: String = String(gen_order[gen_order.size() - 1]) if not gen_order.is_empty() else ""
	var result_card: Node3D = coord.call("get_result_card") as Node3D
	_assert(result_card != null and bool(result_card.call("is_showing")), "3D result card shows after confirmed creation")
	_assert(String(result_card.call("get_result_part_id")) == chair_pid, "Result card carries the created part_id")
	_assert(String(result_card.call("get_summary_text")).to_lower().contains("procedural"), "Result card shows honest provenance")
	var anchor_v: Variant = coord.call("anchor_generated_part", chair_pid, {"actor": "voice", "link_idea": true})
	var anchor_res: Dictionary = anchor_v if anchor_v is Dictionary else {}
	var anchor_iid: String = String(anchor_res.get("item_id", ""))
	_assert(bool(anchor_res.get("ok", false)) and bool(anchor_res.get("anchored", false)), "anchor_generated_part anchors 3D into project")
	_assert(not (coord.get("_generative_parts") as Dictionary).has(chair_pid), "Anchored part leaves the ephemeral generative list")
	var anchored_panel: Node3D = pw.call("get_panel_for_item", anchor_iid) as Node3D
	_assert(anchored_panel != null and String(anchored_panel.get_meta("project_item_type", "")) == "3d", "Anchored 3D is a project item")
	_assert(String(anchored_panel.get_meta("provenance", "")) == "procedural", "Anchored 3D keeps provenance metadata")
	_assert(_target_has_node(idea, anchor_iid, String(anchor_res.get("node_id", ""))), "Anchored 3D gets an Idea Map source node")
	var anchor_flush: Dictionary = pw.call("flush_save") as Dictionary
	_assert(bool(anchor_flush.get("ok", false)), "Autosave after anchoring 3D succeeds")
	var anchor_reload: Dictionary = add_store.call("load_project", "caba-locales") as Dictionary
	var anchor_project: Dictionary = anchor_reload.get("project", {}) as Dictionary if bool(anchor_reload.get("ok", false)) else {}
	var persisted_3d_kind: String = ""
	for it_v in (anchor_project.get("items", []) as Array):
		if it_v is Dictionary and String((it_v as Dictionary).get("id", "")) == anchor_iid:
			persisted_3d_kind = String((((it_v as Dictionary).get("data", {}) as Dictionary)).get("kind", ""))
	_assert(persisted_3d_kind == "chair", "Anchored 3D persists as a manifest item with kind chair")
	var undo_anchor: Dictionary = rt.call("undo") as Dictionary
	_assert(bool(undo_anchor.get("ok", false)) and pw.call("get_panel_for_item", anchor_iid) == null, "Undo removes anchored 3D item")
	var gen_parts_after_undo: Dictionary = coord.get("_generative_parts") as Dictionary
	_assert(gen_parts_after_undo.has(chair_pid), "Undo of anchored 3D re-adopts part into ephemeral generative set")
	var restored_rec_v: Variant = gen_parts_after_undo.get(chair_pid, null)
	var restored_node_ok: bool = false
	if restored_rec_v is Dictionary:
		var restored_node_v: Variant = (restored_rec_v as Dictionary).get("node", null)
		var restored_node: Node3D = restored_node_v as Node3D
		var restored_extra_v: Variant = (restored_rec_v as Dictionary).get("extra", {})
		var restored_extra: Dictionary = restored_extra_v if restored_extra_v is Dictionary else {}
		restored_node_ok = restored_node != null and is_instance_valid(restored_node) and restored_node.is_inside_tree() and not pw.is_ancestor_of(restored_node) and bool(restored_extra.get("restored_from_project", false))
	_assert(restored_node_ok, "Restored generative node is alive, reparented and tagged as restored")
	var redo_anchor: Dictionary = rt.call("redo") as Dictionary
	_assert(bool(redo_anchor.get("ok", false)) and pw.call("get_panel_for_item", anchor_iid) != null, "Redo restores anchored 3D item")
	_assert(not (coord.get("_generative_parts") as Dictionary).has(chair_pid), "Redo consumes restored ephemeral copy to avoid duplicate")
	_assert(not (coord.get("_generative_order") as Array).has(chair_pid), "Redo removes restored ephemeral copy from generative order")

	# Result card actions: discard and variant.
	coord.call("clear_generative_parts")
	coord.call("submit_voice_command", "Armame una mesa en 3D")
	coord.call("submit_voice_command", "dale")
	var table_order: Array = coord.get("_generative_order") as Array
	var table_pid: String = String(table_order[table_order.size() - 1]) if not table_order.is_empty() else ""
	_assert(String(result_card.call("get_result_part_id")) == table_pid, "Result card follows the newest 3D result")
	result_card.call("press_for_test", "discard")
	_assert(not (coord.get("_generative_parts") as Dictionary).has(table_pid), "Result card Discard removes the generated part")
	_assert(not bool(result_card.call("is_showing")), "Result card hides after Discard")

	coord.call("clear_generative_parts")
	coord.call("submit_voice_command", "Armame una silla en 3D")
	coord.call("submit_voice_command", "dale")
	var variant_before: int = (coord.call("get_generative_parts") as Array).size()
	result_card.call("press_for_test", "variant")
	_assert((coord.call("get_generative_parts") as Array).size() == variant_before + 1, "Result card Variant spawns another object")
	_assert(bool(result_card.call("is_showing")), "Result card stays visible with the variant result")

	# MR safeguard / capability integration (headless state only).
	var caps: Dictionary = coord.call("get_xr_capabilities") as Dictionary
	_assert(caps.has("profile") and caps.has("capabilities") and caps.has("pointer_mode"), "Workspace exposes PICO capability provider summary")
	_assert(not bool(caps.get("gaze_pinch", true)) or String(caps.get("profile", "")) != "pico4_ultra", "Capability provider never claims gaze pinch on PICO 4 Ultra")
	var mr_state: Dictionary = coord.call("get_mr_safeguard_state") as Dictionary
	_assert(bool(mr_state.get("passthrough_visible", false)), "MR safeguard always keeps passthrough visible")

	# System gesture harness/pause integration on the real XRManager.
	var xr_mgr: Node = coord.get("_xr_manager") as Node
	if xr_mgr == null:
		xr_mgr = get_first_node_in_group("xr_manager") as Node
	_assert(xr_mgr != null and xr_mgr.has_method("set_system_gesture_active"), "Workspace XRManager exposes the system gesture hook")
	if xr_mgr != null and xr_mgr.has_method("set_system_gesture_active"):
		xr_mgr.call("set_system_gesture_active", true)
		_assert(bool(xr_mgr.call("is_system_gesture_active")), "System gesture active state is reported")
		_assert(bool(xr_mgr.call("is_app_interaction_paused_by_system_gesture")), "System gesture pauses app interaction")
		xr_mgr.call("set_system_gesture_active", false)
		_assert(not bool(xr_mgr.call("is_system_gesture_active")), "System gesture release clears active state")
		await create_timer(0.5).timeout
		_assert(not bool(xr_mgr.call("is_app_interaction_paused_by_system_gesture")), "Interaction resumes after system gesture grace period")

	# Reload the project and verify dynamic web/PDF/DynUI/3D/pin items restore.
	var reopen_res: Dictionary = coord.call("open_project", "caba-locales") as Dictionary
	_assert(bool(reopen_res.get("ok", false)), "Project reopens with dynamic items")
	var pw_reopen: Node3D = coord.call("get_project_workspace") as Node3D
	_assert(pw_reopen != null and pw_reopen.call("get_panel_for_item", web_iid) != null, "Added web item restores after project reload")
	_assert(pw_reopen != null and pw_reopen.call("get_panel_for_item", pdf_iid) != null, "Added PDF item restores after project reload")
	_assert(pw_reopen != null and pw_reopen.call("get_panel_for_item", dyn_iid) != null, "Added DynUI item restores after project reload")
	var reopened_anchor: Node3D = pw_reopen.call("get_panel_for_item", anchor_iid) as Node3D if pw_reopen != null else null
	_assert(reopened_anchor != null and String(reopened_anchor.get_meta("project_item_type", "")) == "3d", "Anchored 3D item restores after project reload")
	var reopened_map: Control = pw_reopen.call("get_content_for_item", "map_main") as Control if pw_reopen != null else null
	var reopened_pins_v: Variant = reopened_map.call("get_custom_pins") if reopened_map != null and reopened_map.has_method("get_custom_pins") else []
	var reopened_pin_ok: bool = false
	if reopened_pins_v is Array:
		for rp_v in (reopened_pins_v as Array):
			if rp_v is Dictionary and String((rp_v as Dictionary).get("id", "")) == pin_id:
				reopened_pin_ok = true
	_assert(reopened_pin_ok, "Custom pin restores on the map after project reload")
	var reopened_pins_state: Array = ((pw_reopen.call("get_state_summary") as Dictionary).get("pins", []) as Array) if pw_reopen != null else []
	_assert(reopened_pins_state.size() == 1, "Custom pin persists in the reloaded manifest")

	# Quick-action registry resolves every Spotlight builtin id.
	for qa in ["recenter", "show_desktop", "scan_room", "toggle_space_mode", "undo", "redo", "new_thread", "toggle_mic_mute", "search_3d_models", "create_3d_chair"]:
		_assert(bool((ActionRegistryScript.resolve_quick_action(qa) as Dictionary).get("ok", false)), "ActionRegistry resolves quick action '%s'" % qa)
	var qa_3d: Dictionary = ActionRegistryScript.resolve_quick_action("create_3d_chair") as Dictionary
	_assert(String(qa_3d.get("intent", "")) == "create_object_3d", "ActionRegistry maps quick action to orb intent")

	# Cleanup + restore user data.
	coord.call("cancel_pending_proposal", "test", "test")
	main_inst.queue_free()
	for _j in range(3):
		await process_frame
	_restore_backup(had_existing, abs_project, abs_backup)
	if _failures.is_empty():
		print("ORB_COUPLING_TEST_OK")
		quit(0)
	else:
		printerr("ORB_COUPLING_TEST_FAILED (%d failures)" % _failures.size())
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
