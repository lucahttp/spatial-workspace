class_name SpatialWorkspaceVoiceTools
extends RefCounted
## Owns GPT Live tool dispatch, voice-driven settings updates, live JSON
## sync, and routed hand-gesture desktop intents.

const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const SpatialObjectControllerScript := preload("res://scripts/workspace/spatial_object_controller.gd")
const SpatialSettingsManagerScript := preload("res://scripts/xr/spatial_settings_manager.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const XRManagerScript := preload("res://scripts/xr/xr_manager.gd")

func _on_gpt_live_tool_call(ws: Node, call_id: String, tool_name: String, arguments: Dictionary, transcript_panel: Node) -> void:
	var tool_result: Dictionary = {"ok": false, "tool": tool_name}
	match tool_name:
		"delegate_agent_task":
			if ws._agent_bridge != null:
				var backend: String = String(arguments.get("backend", "auto"))
				var role: String = String(arguments.get("role", "spatial_coder"))
				var prompt: String = String(arguments.get("prompt", ""))
				var dispatched: Dictionary = ws._agent_bridge.dispatch_expert_task(backend, role, prompt, ws._provider_revolver)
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
			if ws._studio != null:
				ws._studio.visible = true
			if ws._agent_bridge != null:
				ws._agent_bridge.fetch_remote_files(list_backend, dir_arg)
			tool_result = {"ok": true, "backend": list_backend, "viewer_opened": true}
		"open_file_viewer":
			var f_backend: String = String(arguments.get("backend", "auto"))
			var f_path: String = String(arguments.get("file_path", ""))
			if ws._studio != null:
				ws._studio.visible = true
			if ws._agent_bridge != null and not f_path.is_empty():
				ws._agent_bridge.fetch_remote_file_content(f_backend, f_path)
			tool_result = {"ok": true, "file_path": f_path}
		"control_workspace":
			var action_str: String = String(arguments.get("action", "recenter"))
			if action_str == "recenter":
				ws.recenter()
				tool_result = {"ok": true, "action": "recenter"}
			elif action_str == "reset_layout":
				ws.reset_layout()
				tool_result = {"ok": true, "action": "reset_layout"}
			elif action_str == "open_preview":
				ws.open_provider_preview()
				tool_result = {"ok": true, "action": "open_preview"}
			elif action_str == "toggle_panel":
				ws._on_workspace_action_requested("toggle_panel", arguments)
				tool_result = {"ok": true, "action": "toggle_panel"}
			elif action_str == "scan_room_quick":
				var scan_duration: float = -1.0
				var scan_dur_raw: Variant = arguments.get("duration_sec", -1.0)
				if scan_dur_raw is float or scan_dur_raw is int:
					scan_duration = float(scan_dur_raw)
				tool_result = ws.start_quick_room_scan(scan_duration)
				tool_result["action"] = "scan_room_quick"
			elif action_str == "freeze_room_scan":
				tool_result = ws.freeze_room_scan()
				tool_result["action"] = "freeze_room_scan"
			elif action_str == "inspect_environment":
				var inspect_prompt: String = String(arguments.get("query", arguments.get("prompt", "")))
				var inspect_tier: String = String(arguments.get("tier", ""))
				tool_result = ws.inspect_environment_ai(inspect_prompt, inspect_tier)
				tool_result["action"] = "inspect_environment"
				ws._status("Inspección IA (%s)" % String(tool_result.get("tier", "")))
			elif action_str == "query_room_objects":
				var room_query: String = String(arguments.get("query", ""))
				tool_result = ws.query_room_objects(room_query)
				tool_result["action"] = "query_room_objects"
				ws._status("Sala: %d objetos" % int(tool_result.get("count", 0)))
		"adjust_settings":
			var dedup_hit: Dictionary = _consume_voice_settings_dedup(ws, arguments)
			if not dedup_hit.is_empty():
				tool_result = dedup_hit
			else:
				tool_result = apply_structured_settings_tool(ws, arguments)
		"get_settings":
			var mgr_read: SpatialSettingsManagerScript = ws.get_settings_manager()
			tool_result = {
				"ok": true,
				"summary": mgr_read.get_human_summary() if mgr_read != null else "",
				"settings": mgr_read.get_all_settings() if mgr_read != null else {},
			}
		"get_live_interaction_json":
			var doc_snap: Dictionary = ws.get_live_interaction_json()
			var doc_rules: Dictionary = doc_snap.get("interaction_rules", {})
			tool_result = {
				"ok": not doc_snap.is_empty(),
				"document": doc_snap,
				"right_hand_gauges": doc_rules.get("right_hand_gauges", []),
				"live_json_path": SpatialSettingsManagerScript.LIVE_JSON_PATH,
			}
		"patch_live_interaction_json":
			var patch_reason: String = str(arguments.get("reason", "Ajuste GPT Live"))
			tool_result = ws.patch_live_interaction_json(arguments, "model", patch_reason)
		"get_spatial_scene":
			var include_hidden: bool = bool(arguments.get("include_hidden", true))
			tool_result = ws.get_spatial_scene_snapshot(include_hidden)
		"manipulate_spatial_object":
			tool_result = ws.manipulate_spatial_object(arguments)
		"arrange_workspace":
			var arrange_mode: String = str(arguments.get("mode", "arc"))
			tool_result = ws.arrange_spatial_workspace(arrange_mode, arguments)
		"render_spatial_part":
			var spec_input: Variant = arguments.get("spec", arguments.get("spec_json", arguments))
			tool_result = ws.render_spatial_part(spec_input, arguments)
		"preview_file":
			var path_arg: String = str(arguments.get("path_or_url", arguments.get("file_path", "")))
			tool_result = ws.preview_any_file(path_arg, arguments)
		"show_map":
			var map_query: String = str(arguments.get("query", ""))
			tool_result = ws.show_spatial_map(map_query, arguments)
		"open_web_url":
			var web_url: String = str(arguments.get("url", ""))
			var web_title: String = str(arguments.get("title", ""))
			var web_html: String = str(arguments.get("html", ""))
			tool_result = ws.open_web_url(web_url, web_title, web_html)
		"compile_openscad":
			var scad_code: String = str(arguments.get("scad_code", ""))
			var scad_title: String = str(arguments.get("title", "OpenSCAD 3D"))
			tool_result = ws.compile_openscad_part(scad_code, scad_title)
		"search_3d_models":
			if ws._orb != null and ws._orb.has_method("show_reply_bubble"):
				ws._orb.call("show_reply_bubble", "Dale", 3.4)
			var m_query: String = str(arguments.get("query", ""))
			var m_count: int = int(arguments.get("count", 3))
			tool_result = ws.search_3d_models_web(m_query, m_count, {"actor": "gpt_live"})
		"create_3d_object":
			if ws._orb != null and ws._orb.has_method("show_reply_bubble"):
				ws._orb.call("show_reply_bubble", "Dale", 3.4)
			var o_desc: String = str(arguments.get("description", "silla"))
			tool_result = ws.create_3d_object(o_desc, {
				"title": str(arguments.get("title", "")),
				"use_openscad": bool(arguments.get("use_openscad", false)),
				"actor": "gpt_live",
			})

	if transcript_panel != null and transcript_panel.has_method("get_gpt_live_client"):
		var client: Variant = transcript_panel.call("get_gpt_live_client")
		if client != null and client.has_method("send_tool_output"):
			client.call("send_tool_output", call_id, tool_result)

func _on_live_json_updated(ws: Node, changed_keys: PackedStringArray, document: Dictionary, actor: String) -> void:
	var settings_var: Variant = document.get("settings", {})
	var rules_var: Variant = document.get("interaction_rules", {})
	if settings_var is Dictionary:
		_apply_all_spatial_settings(ws, settings_var as Dictionary, changed_keys)
	if rules_var is Dictionary:
		_apply_live_rules_to_panels(ws, rules_var as Dictionary)

	if actor == "live_json_file":
		ws._show_settings_toast("Live JSON recargado (%d)" % changed_keys.size())
	elif actor == "right_hand_gauge" and not changed_keys.is_empty():
		var mgr: SpatialSettingsManagerScript = ws.get_settings_manager()
		var last_key: String = str(changed_keys[changed_keys.size() - 1])
		var val_text: String = mgr.format_value(last_key) if mgr != null else ""
		ws._status("Gauge: %s = %s" % [last_key, val_text])
		_sync_gauge_update_to_live_model(ws, changed_keys, document)


func _on_live_connection_state_changed(ws: Node, connected: bool, transcript_panel: Node) -> void:
	if not connected or transcript_panel == null or not transcript_panel.has_method("get_gpt_live_client"):
		return
	var client: Variant = transcript_panel.call("get_gpt_live_client")
	if client == null or not client.has_method("get_protocol_mode_name"):
		return
	if str(client.call("get_protocol_mode_name")) != "live_sessions":
		return
	var doc: Dictionary = ws.get_live_interaction_json()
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


func _sync_gauge_update_to_live_model(ws: Node, changed_keys: PackedStringArray, document: Dictionary) -> void:
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - ws._last_gauge_sync_ms < 1500:
		return
	var t2d: Node = ws._find_transcript_2d()
	if t2d == null or not t2d.has_method("get_gpt_live_client"):
		return
	var client: Variant = t2d.call("get_gpt_live_client")
	if client == null or not client.has_method("is_live_connected") or not bool(client.call("is_live_connected")):
		return
	if not client.has_method("get_protocol_mode_name") or str(client.call("get_protocol_mode_name")) != "live_sessions":
		return
	ws._last_gauge_sync_ms = now_ms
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


func _apply_live_rules_to_panels(ws: Node, rules: Dictionary) -> void:
	if rules.is_empty():
		return
	ws._propagate_mesh_scan_rules(rules)
	ws._propagate_spatial_ai_rules(rules)
	if ws._quick_look != null and rules.has("openscad_sidecar_url"):
		var sidecar_s: String = str(rules.get("openscad_sidecar_url", "")).strip_edges()
		if not sidecar_s.is_empty():
			ws._quick_look.set_sidecar_url(sidecar_s)
	for panel_node in [ws._studio, ws._preview, ws._transcript, ws._spatial_lab, ws._orchestrator_hub, ws._sensor_lab_panel]:
		var p3d := panel_node as Node3D
		if p3d != null and is_instance_valid(p3d) and p3d.has_method("apply_interaction_rules"):
			p3d.call("apply_interaction_rules", rules)
	for det_var in ws._detached.values():
		var det_p3d := det_var as Node3D
		if det_p3d != null and is_instance_valid(det_p3d) and det_p3d.has_method("apply_interaction_rules"):
			det_p3d.call("apply_interaction_rules", rules)
	for rec_v in ws._generative_parts.values():
		if rec_v is Dictionary:
			var gn_var: Variant = (rec_v as Dictionary).get("node", null)
			if gn_var is Node3D and is_instance_valid(gn_var as Node3D) and (gn_var as Node3D).has_method("apply_interaction_rules"):
				(gn_var as Node3D).call("apply_interaction_rules", rules)


func _apply_all_spatial_settings(ws: Node, settings: Dictionary, changed_keys: PackedStringArray = PackedStringArray()) -> void:
	SpatialAudioScript.apply_settings(settings)
	if ws.has_method("_sync_caption_settings"):
		ws.call("_sync_caption_settings")

	var settings_mgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	var all_rules: Dictionary = settings_mgr.get_all_rules() if settings_mgr != null else {}
	var merged: Dictionary = all_rules.duplicate(true)
	for key in settings.keys():
		merged[key] = settings[key]
	var xr_sync: XRManagerScript = ws._get_xr_manager()
	if xr_sync != null and xr_sync.has_method("apply_spatial_settings"):
		xr_sync.call("apply_spatial_settings", merged)
	ws._propagate_mesh_scan_rules(all_rules)
	var env_rules: Node3D = ws._get_spatial_environment()
	if env_rules != null and env_rules.has_method("apply_spatial_ai_rules"):
		env_rules.call("apply_spatial_ai_rules", all_rules)

	if settings.has("reduced_motion"):
		var rm: bool = bool(settings.get("reduced_motion", false))
		VisionOSMotionScript.reduced_motion = rm
		ws._reduced_motion = rm
	if settings.has("bimanual_auto_recenter"):
		ws.allow_bimanual_auto_recenter = bool(settings.get("bimanual_auto_recenter", false))

	for panel_node in [ws._studio, ws._preview, ws._transcript, ws._spatial_lab, ws._orchestrator_hub, ws._sensor_lab_panel]:
		var p3d := panel_node as Node3D
		if p3d != null and is_instance_valid(p3d) and p3d.has_method("apply_spatial_settings"):
			p3d.call("apply_spatial_settings", settings)
	for det_var in ws._detached.values():
		var det_p3d := det_var as Node3D
		if det_p3d != null and is_instance_valid(det_p3d) and det_p3d.has_method("apply_spatial_settings"):
			det_p3d.call("apply_spatial_settings", settings)
	for rec_v in ws._generative_parts.values():
		if rec_v is Dictionary:
			var gn_var: Variant = (rec_v as Dictionary).get("node", null)
			if gn_var is Node3D and is_instance_valid(gn_var as Node3D) and (gn_var as Node3D).has_method("apply_spatial_settings"):
				(gn_var as Node3D).call("apply_spatial_settings", settings)

	var t2d: Node = ws._find_transcript_2d()
	if t2d != null and t2d.has_method("get_audio_capture"):
		var ac: Variant = t2d.call("get_audio_capture")
		if ac != null and ac.has_method("apply_settings"):
			ac.call("apply_settings", settings)

	# Passthrough & Room Mesh Mode apply only when explicitly toggled so XR startup state is preserved
	if changed_keys.has("passthrough_enabled"):
		var want_pt: bool = bool(settings.get("passthrough_enabled", true))
		var xr_mgr: Variant = ws._get_xr_manager()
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
		ws._tour_apply_layout_mode(mode_idx)
		if mode_str == "collision_only":
			var env_v: Variant = ws._find_spatial_environment() if ws.has_method("_find_spatial_environment") else null
			if env_v != null and env_v.has_method("get_pico_mesh_manager"):
				var mgr: Variant = env_v.call("get_pico_mesh_manager")
				if mgr != null and mgr.has_method("set_visual_mode"):
					mgr.call("set_visual_mode", 4)
		var lab_panel: Node = ws._find_spatial_lab_panel()
		if lab_panel != null and lab_panel.has_method("set_layout_mode_display"):
			lab_panel.call("set_layout_mode_display", mode_idx)


func _set_right_hand_gauges_ui(ws: Node, ui_action: String) -> void:
	var gmenu: Node3D = ws._get_right_gauge_menu()
	if gmenu == null:
		return
	var cam: Variant = ws._find_xr_camera()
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


func apply_voice_settings_command(ws: Node, utterance: String, _source: String = "voice") -> Dictionary:
	var mgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	if mgr == null:
		return {"handled": false, "changed_keys": [], "summary": ""}
	var res: Dictionary = mgr.parse_and_apply_voice_command(utterance, true)
	if not bool(res.get("handled", false)):
		return res
	var ui_action: String = str(res.get("ui_action", ""))
	if ui_action == "open_settings":
		ws._open_transcript_settings("xr")
	elif ui_action == "close_settings":
		ws._open_transcript_settings("close")
	elif ui_action in ["open_gauges", "close_gauges", "pin_gauges", "unpin_gauges"]:
		_set_right_hand_gauges_ui(ws, ui_action)
	var summary: String = str(res.get("summary", ""))
	if not summary.is_empty():
		ws._show_settings_toast(summary)
	return res


func apply_structured_settings_tool(ws: Node, arguments: Dictionary) -> Dictionary:
	var mgr: SpatialSettingsManagerScript = ws.get_settings_manager()
	if mgr == null:
		return {"ok": false, "handled": false, "summary": "Gestor de ajustes no disponible"}
	var res: Dictionary = mgr.apply_structured_tool_call(arguments, true)
	var summary: String = str(res.get("summary", ""))
	if bool(res.get("ok", false)) and not summary.is_empty():
		ws._show_settings_toast(summary)
	return res


func _on_gpt_live_user_transcript(ws: Node, text: String, transcript_panel: Node) -> void:
	var res: Dictionary = apply_voice_settings_command(ws, text, "gpt_live_transcript")
	if not bool(res.get("handled", false)):
		if SpatialObjectControllerScript.looks_like_spatial_command(text):
			var sp_res: Dictionary = ws.manipulate_spatial_object({"utterance": text})
			if bool(sp_res.get("ok", false)):
				var sp_summary: String = str(sp_res.get("summary", ""))
				if transcript_panel != null and transcript_panel.has_method("append_log") and not sp_summary.is_empty():
					transcript_panel.call("append_log", "Resumen: " + sp_summary)
				if transcript_panel != null and transcript_panel.has_method("get_gpt_live_client"):
					var sp_client: Variant = transcript_panel.call("get_gpt_live_client")
					if sp_client != null and sp_client.has_method("get_protocol_mode_name") and str(sp_client.call("get_protocol_mode_name")) == "live_sessions":
						if sp_client.has_method("send_tool_output"):
							sp_client.call("send_tool_output", "", "Acción espacial ejecutada en el visor: %s." % sp_summary)
		return
	var summary: String = str(res.get("summary", ""))
	ws._last_voice_settings_exec = {
		"ts_ms": Time.get_ticks_msec(),
		"norm_text": SpatialSettingsManagerScript.normalize_text(text),
		"result": res,
	}
	if transcript_panel != null and transcript_panel.has_method("append_log"):
		transcript_panel.call("append_log", "Ajustes: " + summary)
	if transcript_panel != null and transcript_panel.has_method("get_gpt_live_client"):
		var client: Variant = transcript_panel.call("get_gpt_live_client")
		if client != null and client.has_method("get_protocol_mode_name") and str(client.call("get_protocol_mode_name")) == "live_sessions":
			if client.has_method("send_tool_output"):
				client.call("send_tool_output", "", "Ajuste aplicado en el visor: %s. Confírmale brevemente al usuario el valor actual." % summary)


func _consume_voice_settings_dedup(ws: Node, arguments: Dictionary) -> Dictionary:
	if ws._last_voice_settings_exec.is_empty():
		return {}
	var age_ms: int = Time.get_ticks_msec() - int(ws._last_voice_settings_exec.get("ts_ms", -999999))
	if age_ms < 0 or age_ms > 4000:
		ws._last_voice_settings_exec.clear()
		return {}
	var prev_res: Dictionary = ws._last_voice_settings_exec.get("result", {})
	var prev_norm: String = str(ws._last_voice_settings_exec.get("norm_text", ""))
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
	ws._last_voice_settings_exec.clear()
	return prev_res



## Routes confirmed hand template & body-pose intents from SpatialInteractionRouter
## into visionOS desktop actions (toggle launcher, voice, confirm, undo, pause).
func handle_gesture_intent(ws: Node, intent_rec: Dictionary) -> bool:
	if not bool(intent_rec.get("acted", false)):
		return false
	var intent: String = String(intent_rec.get("intent", ""))
	var gesture: String = String(intent_rec.get("gesture", ""))
	match intent:
		"toggle_launcher":
			ws.toggle_launcher()
			ws._status("Gesto (%s): menú" % gesture)
			return true
		"toggle_voice":
			ws._on_controller_voice_pressed()
			ws._status("Gesto (%s): voz" % gesture)
			return true
		"confirm_action":
			if ws.has_method("has_pending_proposal") and bool(ws.call("has_pending_proposal")) and ws.has_method("confirm_pending_proposal"):
				var cres_v: Variant = ws.call("confirm_pending_proposal", "gesture_%s" % gesture)
				var cres: Dictionary = cres_v if cres_v is Dictionary else {"ok": false}
				ws._status("Gesto (%s): %s" % [gesture, "confirmado" if bool(cres.get("ok", false)) else "no confirmado"])
				return bool(cres.get("ok", false))
			ws._status("Gesto (%s): sin propuesta pendiente" % gesture)
			return false
		"undo_spatial":
			var undo_res: Dictionary = ws.undo_spatial_action()
			ws._status("Gesto (%s): %s" % [gesture, "deshecho" if bool(undo_res.get("ok", false)) else "nada para deshacer"])
			return true
		"pause_or_dismiss":
			if ws._orb != null and ws._orb.has_method("stop_voice_playback"):
				ws._orb.call("stop_voice_playback")
			if ws.has_method("interrupt_active_agent"):
				ws.call("interrupt_active_agent")
			ws._status("Gesto (%s): pausa" % gesture)
			return true
	return false
