extends SceneTree
## Headless regression test for the "deslop UI" pass (26 dic 2026).
##
## Rules adapted from Addy Osmani / Gokhan Egri / Grant Evans ("How to unslop
## your UI"): plain literal copy, no separator characters joining words, no
## decorative emojis/status dots, no all-caps eyebrows or technical jargon,
## badges only for exceptions, minimal borders (no colored left accent bar),
## and clear action labels.
##
## Covers:
##   - source hygiene guard on user-facing UI scripts (no emoji icons, no " · "
##     separators in code strings, no legacy jargon/eyebrow strings);
##   - AppRegistry plain Spanish descriptions;
##   - Bandeja (OrganizerShelf) title/count/kind/status/action copy;
##   - ProjectInsightsPanel fallback title, labels, 14 px floor, no accent bars;
##   - Spotlight ask/url rows, plain category label, footer/dictation copy;
##   - Agent Studio surfaces, connection pills, dictation and tool pill copy;
##   - Sensor Lab titles/labels, hand docks labels and launcher copy;
##   - OrbResultCard / SpatialVisibilityCuller summary separators.

const AppRegistryScript := preload("res://scripts/workspace/app_registry.gd")
const ShelfScript := preload("res://scripts/workspace/spatial_organizer_shelf_3d.gd")
const InsightsScript := preload("res://scripts/ui/project/project_insights_panel.gd")
const SpotlightScript := preload("res://scripts/ui/spotlight_window_3d.gd")
const AgentStudioScript := preload("res://scripts/ui/agent_studio_window.gd")
const SensorLabScript := preload("res://scripts/ui/sensor_lab_panel_3d.gd")
const HandPalmScript := preload("res://scripts/xr/hand_palm_menu.gd")
const HandGaugeScript := preload("res://scripts/xr/hand_gauge_menu.gd")
const CullerScript := preload("res://scripts/workspace/spatial_visibility_culler.gd")
const OrbResultScript := preload("res://scripts/workspace/orb_result_card.gd")

const FORBIDDEN_GLYPHS := [
	"🔍", "📁", "📄", "✨", "🔐", "🎙", "🌐", "🗂", "🧩", "📡", "🔗",
	"🪄", "🎛", "⚠️", "✅", "❌", "🔧", "⚙", "⏳", "⏹", "●", "○",
]

const COPY_FILES := [
	"res://scripts/ui/sensor_lab_panel_3d.gd",
	"res://scripts/ui/spotlight_window_3d.gd",
	"res://scripts/ui/agent_studio_window.gd",
	"res://scripts/ui/spatial_files_window.gd",
	"res://scripts/ui/spatial_terminal_window.gd",
	"res://scripts/ui/transcript_panel.gd",
	"res://scripts/ui/context_chrome.gd",
	"res://scripts/ui/spatial_web_panel_3d.gd",
	"res://scripts/xr/hand_gauge_menu.gd",
	"res://scripts/xr/hand_palm_menu.gd",
	"res://scripts/workspace/launcher_volume.gd",
	"res://scripts/workspace/spatial_organizer_shelf_3d.gd",
	"res://scripts/workspace/app_registry.gd",
	"res://scripts/workspace/spatial_visibility_culler.gd",
	"res://scripts/workspace/orb_result_card.gd",
	"res://scripts/workspace/document_carousel_3d.gd",
	"res://scripts/workspace/idea_graph_3d.gd",
	"res://scripts/projects/project_workspace.gd",
	"res://scripts/projects/project_idea_map.gd",
	"res://scripts/ui/project/project_insights_panel.gd",
	"res://scripts/ui/project/project_chat_panel.gd",
	"res://scripts/ui/project/project_map_panel.gd",
	"res://scripts/ui/project/project_listing_panel.gd",
]

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[UI DESLOP FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	_test_source_hygiene()
	_test_source_specific_rules()
	_test_app_registry()
	_test_hand_docks()
	_test_sensor_lab_constants()
	await _test_shelf_copy()
	await _test_insights_copy()
	await _test_spotlight_copy()
	await _test_agent_studio_copy()
	_test_culler_and_orb_copy()
	if _failures.is_empty():
		print("UI_DESLOP_TEST_OK (%d checks)" % _checks)
		quit(0)
	else:
		printerr("UI_DESLOP_TEST_FAILED: %d/%d checks" % [_failures.size(), _checks])
		for failure in _failures:
			printerr("  - ", failure)
		quit(1)


func _script_source(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _script_constants(path: String) -> Dictionary:
	var script := load(path) as Script
	if script == null:
		return {}
	return script.get_script_constant_map()


func _code_lines(path: String) -> PackedStringArray:
	var out := PackedStringArray()
	for line in _script_source(path).split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		out.append(line)
	return out


func _contains_forbidden_glyph(text: String) -> bool:
	for glyph in FORBIDDEN_GLYPHS:
		if text.contains(glyph):
			return true
	return false


func _collect_texts(node: Node, out: Array[String]) -> void:
	if node is Label:
		out.append((node as Label).text)
	elif node is Button:
		out.append((node as Button).text)
	elif node is Label3D:
		out.append((node as Label3D).text)
	elif node is RichTextLabel:
		out.append((node as RichTextLabel).text)
	for child in node.get_children():
		_collect_texts(child, out)


func _test_source_hygiene() -> void:
	for path in COPY_FILES:
		var source := _script_source(path)
		_assert(not source.is_empty(), "%s is readable" % path.get_file())
		var bad_glyph := ""
		var bad_line := ""
		for line in _code_lines(path):
			if bad_glyph.is_empty() and _contains_forbidden_glyph(line):
				bad_glyph = line.strip_edges()
			if bad_line.is_empty() and line.contains(" · "):
				bad_line = line.strip_edges()
		_assert(bad_glyph.is_empty(), "%s has no decorative emoji/status-dot glyphs (found: %s)" % [path.get_file(), bad_glyph])
		_assert(bad_line.is_empty(), "%s has no ' · ' separators in UI code (found: %s)" % [path.get_file(), bad_line])


func _test_source_specific_rules() -> void:
	var insights := _script_source("res://scripts/ui/project/project_insights_panel.gd")
	_assert(not insights.contains("DynUI") and not insights.contains("TIMELINE_ACCENTS"), "Insights panel drops DynUI/KPI jargon and colored timeline bars")
	_assert(not insights.contains("Top barrios · comparar") and not insights.contains("Historial del local ·"), "Insights copy drops separator-joined eyebrows")
	var chat := _script_source("res://scripts/ui/project/project_chat_panel.gd")
	_assert(not chat.contains("badge_style") and chat.contains("badge_text.capitalize()"), "Chat header badge is plain muted text, not a colored pill")
	var web := _script_source("res://scripts/ui/spatial_web_panel_3d.gd")
	var chrome := _script_source("res://scripts/ui/context_chrome.gd")
	_assert(not web.contains("\"DETALLE\"") and not chrome.contains("\"DETALLE\""), "Context detail badges use title case 'Detalle'")
	_assert(not web.contains("bridge en %s"), "WebPanel error copy no longer leaks bridge URL jargon")
	var sensor := _script_source("res://scripts/ui/sensor_lab_panel_3d.gd")
	_assert(not sensor.contains("\"PRUEBAS\"") and not sensor.contains("L+R") and sensor.contains("Pruebas"), "Sensor Lab drops all-caps heading and L+R shorthand")
	var files := _script_source("res://scripts/ui/spatial_files_window.gd")
	_assert(not files.contains("🏠") and not files.contains(":4096"), "Files window drops emoji breadcrumbs and port jargon")
	var terminal := _script_source("res://scripts/ui/spatial_terminal_window.gd")
	_assert(not terminal.contains("OpenCode offline") and terminal.contains("OpenCode sin conexión"), "Terminal uses plain 'sin conexión' status")
	var studio := _script_source("res://scripts/ui/agent_studio_window.gd")
	_assert(not studio.contains(":4096") and not studio.contains(":4130") and studio.contains("OpenCode conectado"), "Agent Studio hides internal ports from status pills")
	_assert(not studio.contains("Side chat ·") and studio.contains("Side chat: %s"), "Side chat title uses a colon instead of separator dot")
	var launcher := _script_source("res://scripts/workspace/launcher_volume.gd")
	_assert(not launcher.contains("Avanzado ●") and not launcher.contains("Shared MR") and not launcher.contains("· Abierto"), "Launcher drops status dots, separator subtitles and English space-mode jargon")
	var workspace := _script_source("res://scripts/workspace/workspace.gd")
	_assert(not workspace.contains("Shared MR") and not workspace.contains("Full VR"), "Workspace labels space modes in Spanish")
	var shelf := _script_source("res://scripts/workspace/spatial_organizer_shelf_3d.gd")
	_assert(not shelf.contains("Sin detalle adicional.") and not shelf.contains("\"DETALLE\""), "Shelf omits filler summary copy and all-caps detail tag")
	var carousel := _script_source("res://scripts/workspace/document_carousel_3d.gd")
	_assert(not carousel.contains("\"HARDWARE\"") and not carousel.contains("\"GESTOS\""), "Carousel card badges are title case")
	var graph := _script_source("res://scripts/workspace/idea_graph_3d.gd")
	_assert(not graph.contains("\"badge\": \"SPEC\"") and not graph.contains("\"badge\": \"WEB\""), "Idea graph source badges are plain title case")
	var caption := _script_source("res://scripts/ui/pico_caption_overlay.gd")
	var snack := _script_source("res://scripts/ui/pico_snack_bar.gd")
	_assert(not caption.contains("border_width_left = 4"), "Caption overlay drops decorative colored left border")
	_assert(not snack.contains("border_width_left = 4") and snack.contains("set_border_width_all(1)"), "Snack severity uses a full 1 px border instead of a left accent bar")
	var orb := _script_source("res://scripts/workspace/orb_result_card.gd")
	_assert(not orb.contains("\" · \".join(subtitle_parts)"), "Orb result subtitle no longer joins with separator dot")


func _test_app_registry() -> void:
	var jargon := ["SafetyGate", "WebView", "tracking", "Shared", "Full Space", "DynUI", "Streaming", "Browser"]
	for entry_v in AppRegistryScript.get_launcher_entries(true):
		var entry: Dictionary = entry_v as Dictionary
		var desc: String = String(entry.get("description", ""))
		var title: String = String(entry.get("title", ""))
		_assert(not desc.contains(" · "), "App '%s' description has no separator dot" % title)
		_assert(not desc.contains(" / "), "App '%s' description has no slash separator" % title)
		for word in jargon:
			_assert(not desc.contains(word) and not title.contains(word), "App '%s' avoids tech jargon '%s'" % [title, word])
	_assert(String((AppRegistryScript.get_app("web") as Dictionary).get("title", "")) == "Navegador", "App registry renames Browser to Navegador")
	_assert(String((AppRegistryScript.get_app("sensors") as Dictionary).get("title", "")) == "Sensor Lab", "App registry keeps Sensor Lab name")


func _test_hand_docks() -> void:
	var gauge_consts: Dictionary = _script_constants("res://scripts/xr/hand_gauge_menu.gd")
	var prefixes: Dictionary = gauge_consts.get("ACTOR_PREFIXES", {}) as Dictionary
	for actor in ["hand", "voice", "opencode_mcp", "system"]:
		var label: String = String(prefixes.get(actor, ""))
		_assert(not label.is_empty() and not _contains_forbidden_glyph(label), "Gauge actor prefix '%s' is plain text" % actor)
	_assert(String(prefixes.get("hand", "")) == "Mano" and String(prefixes.get("opencode_mcp", "")) == "OpenCode", "Gauge actor prefixes use plain names")
	var palm_consts: Dictionary = _script_constants("res://scripts/xr/hand_palm_menu.gd")
	var labels: Dictionary = palm_consts.get("ACTION_LABELS", {}) as Dictionary
	for key in ["spawn_note", "reset_layout", "mic_mute", "agent_studio", "sensor_lab"]:
		var text: String = String(labels.get(key, ""))
		_assert(not text.is_empty() and not text.begins_with("+") and not _contains_forbidden_glyph(text), "Palm action '%s' label is plain text (got '%s')" % [key, text])
	_assert(String(labels.get("spawn_note", "")) == "Nueva nota" and String(labels.get("reset_layout", "")) == "Restablecer", "Palm dock uses explicit Spanish action labels")
	_assert(String(labels.get("sensor_lab", "")) == "Sensor Lab", "Palm dock keeps Sensor Lab label")
	_assert(String(labels.get("mic_mute", "")) == "Micrófono", "Palm mic action drops 'IA' jargon")


func _test_sensor_lab_constants() -> void:
	var consts: Dictionary = _script_constants("res://scripts/ui/sensor_lab_panel_3d.gd")
	var labels: Dictionary = consts.get("TEST_LABELS", {}) as Dictionary
	var titles: Dictionary = consts.get("TEST_TITLES", {}) as Dictionary
	_assert(String(titles.get("cam_left", "")) == "Cámara RGB izquierda", "Sensor Lab camera title is plain Spanish")
	_assert(String(labels.get("stereo", "")) == "Estéreo", "Sensor Lab stereo tab drops L+R shorthand")
	for key in titles.keys():
		var title: String = String(titles[key])
		_assert(not title.contains(" · ") and not _contains_forbidden_glyph(title), "Sensor Lab title '%s' is clean" % key)
	for key in labels.keys():
		var label: String = String(labels[key])
		_assert(not label.contains(" · ") and not label.contains("L+R") and not _contains_forbidden_glyph(label), "Sensor Lab label '%s' is clean" % key)


func _test_shelf_copy() -> void:
	var shelf := ShelfScript.new() as Node3D
	root.add_child(shelf)
	await process_frame
	shelf.call("set_project_cards", [
		{"id": "map_main", "title": "Mapa CABA", "kind": "map", "summary": "Mapa de CABA"},
		{"id": "empty_item", "title": "Nota", "kind": "note", "summary": ""},
	], true)
	var entries: Array[Dictionary] = [
		{"id": "map_main", "title": "Mapa CABA", "kind": "map", "summary": "Mapa de CABA", "stowed": false, "open": true},
	]
	shelf.call("sync_entries", entries)
	await process_frame
	var title_lbl := shelf.find_child("HeaderTitle", true, false) as Label
	var count_lbl := shelf.find_child("CountLabel", true, false) as Label
	var kind_lbl := shelf.find_child("KindBadgeLabel", true, false) as Label
	var action_btn := shelf.find_child("ActionButton", true, false) as Button
	_assert(title_lbl != null and title_lbl.text == "Bandeja", "Shelf header is just 'Bandeja'")
	_assert(count_lbl != null and not count_lbl.text.contains(" · "), "Shelf count uses punctuation, not separators")
	_assert(kind_lbl != null and kind_lbl.text == "Mapa", "Shelf kind label is title case (got '%s')" % (kind_lbl.text if kind_lbl != null else ""))
	_assert(shelf.find_child("StatusLabel", true, false) == null, "Shelf active cards show no default status label")
	if action_btn != null:
		_assert(action_btn.text == "Guardar" or action_btn.text == "Sacar", "Shelf card action names the action (got '%s')" % action_btn.text)
	shelf.call("stow_entry", "map_main", {"title": "Mapa CABA", "kind": "map"})
	await process_frame
	var stowed_status := shelf.find_child("StatusLabel", true, false) as Label
	var stowed_action := shelf.find_child("ActionButton", true, false) as Button
	_assert(stowed_status != null and stowed_status.text == "Guardada", "Shelf shows status text only for stowed exception")
	_assert(stowed_action != null and stowed_action.text == "Sacar", "Shelf stowed card action reads 'Sacar'")
	var texts: Array[String] = []
	_collect_texts(shelf, texts)
	for t in texts:
		_assert(not _contains_forbidden_glyph(t), "Shelf text has no emoji/status dot: %s" % t)
		_assert(not t.contains(" · "), "Shelf text has no separator dot: %s" % t)
		_assert(t != "DETALLE" and not t.contains("Sin detalle adicional."), "Shelf has no all-caps eyebrow or filler summary")
		_assert(t.to_upper() != t or t.length() <= 3, "Shelf label has no all-caps word: %s" % t)
	shelf.queue_free()
	await process_frame


func _test_insights_copy() -> void:
	var panel := InsightsScript.new() as Control
	panel.call("configure", {}, "", {})
	root.add_child(panel)
	await process_frame
	var labels: Array[String] = []
	_collect_texts(panel, labels)
	var title_lbl := panel.get("_title_label") as Label
	_assert(title_lbl != null and title_lbl.text == "Historial y señales", "Insights fallback title drops DynUI jargon")
	for t in labels:
		_assert(not t.contains("DynUI") and not t.contains(" · ") and not t.contains("KPI") and not t.contains("score"), "Insights label is clean: %s" % t)
	for child in panel.find_children("*", "Label", true, false):
		var lbl := child as Label
		_assert(lbl.get_theme_font_size("font_size") >= 14, "Insights label '%s' respects 14 px floor" % lbl.text)
	panel.queue_free()
	await process_frame


func _test_spotlight_copy() -> void:
	var spot := SpotlightScript.new() as Node3D
	root.add_child(spot)
	await process_frame
	spot.call("set_catalog_items", [
		{"id": "agent_studio", "title": "Agente IA", "subtitle": "Chat con agentes", "group": "surfaces", "badge": "App"},
	])
	spot.call("open_spotlight", "resumen")
	await process_frame
	var results: Array = spot.get("_current_results") as Array
	_assert(not results.is_empty(), "Spotlight computes results for a text query")
	if not results.is_empty():
		var top: Dictionary = results[0] as Dictionary
		var ask_title: String = String(top.get("title", ""))
		_assert(ask_title == "Preguntar a OpenCode: \"resumen\"", "Spotlight ask row drops sparkle, model name and separator (got '%s')" % ask_title)
		_assert(not _contains_forbidden_glyph(ask_title), "Spotlight ask row has no decorative glyphs")
		_assert(String(top.get("badge", "")) == "IA", "Spotlight ask row keeps short IA badge")
	var texts: Array[String] = []
	_collect_texts(spot, texts)
	for t in texts:
		_assert(not _contains_forbidden_glyph(t), "Spotlight text has no emoji/status dot: %s" % t)
		_assert(not t.contains(" · "), "Spotlight text has no separator dot: %s" % t)
	var badge_node := spot.find_child("Badge", true, false)
	_assert(badge_node is Label, "Spotlight category is a plain muted Label, not a colored pill")
	spot.call("open_spotlight", "https://example.com")
	await process_frame
	var url_results: Array = spot.get("_current_results") as Array
	_assert(not url_results.is_empty(), "Spotlight computes URL fallback results")
	if not url_results.is_empty():
		var url_rec: Dictionary = url_results[0] as Dictionary
		_assert(String(url_rec.get("title", "")) == "Abrir en el navegador: https://example.com", "Spotlight URL row copy is plain Spanish")
		_assert(String(url_rec.get("badge", "")) == "Web", "Spotlight URL badge is title case")
	var footer_hint := spot.find_child("FooterHint", true, false) as Label
	_assert(footer_hint != null and not footer_hint.text.contains(" · ") and not _contains_forbidden_glyph(footer_hint.text), "Spotlight footer hint has no separator/glyph slop")
	var dict_btn := spot.get("_dict_btn") as Button
	_assert(dict_btn != null and (dict_btn.text == "Dictar" or dict_btn.text == "Detener"), "Spotlight dictation button names the action")
	spot.queue_free()
	await process_frame


func _test_agent_studio_copy() -> void:
	var window := AgentStudioScript.new() as Node
	root.add_child(window)
	await process_frame
	var surf_consts: Dictionary = _script_constants("res://scripts/ui/agent_studio_window.gd")
	var surfaces: Array = surf_consts.get("SURFACES", []) as Array
	_assert(not surfaces.is_empty(), "Agent Studio exposes surfaces")
	for def_v in surfaces:
		var def: Dictionary = def_v as Dictionary
		var label: String = String(def.get("label", ""))
		_assert(not label.is_empty() and not _contains_forbidden_glyph(label), "Agent Studio surface '%s' is plain text" % label)
		_assert(not def.has("glyph"), "Agent Studio surface '%s' no longer ships emoji glyph" % label)
	var conn_lbl := window.get("_connection_pill_label") as Label
	var mcp_lbl := window.get("_mcp_pill_label") as Label
	_assert(conn_lbl != null and conn_lbl.text == "OpenCode sin conexión", "Agent Studio connection pill hides port and speaks Spanish")
	_assert(mcp_lbl != null and mcp_lbl.text == "MCP sin conexión", "Agent Studio MCP pill hides port and speaks Spanish")
	var dict_btn := window.get("_dictate_button") as Button
	_assert(dict_btn != null and dict_btn.text == "Dictar", "Agent Studio dictate button labels the action")
	window.call("_handle_tool_event_ui", "s_test", "session.tool.called", {"name": "bash"})
	await process_frame
	var tool_btn := window.find_child("ToolButton", true, false) as Button
	_assert(tool_btn != null and tool_btn.text == "bash: llamando", "Agent Studio tool pill copy is 'tool: status'")
	window.queue_free()
	await process_frame
	var side := AgentStudioScript.new() as Node
	root.add_child(side)
	await process_frame
	side.call("configure_compact_side_chat", "CABA Locales · Belgrano")
	await process_frame
	var header := side.get("_header_title_label") as Label
	_assert(header != null and header.text.begins_with("Side chat:") and not header.text.contains("Side chat ·"), "Side chat header uses colon, not separator dot")
	side.queue_free()
	await process_frame


func _test_culler_and_orb_copy() -> void:
	var culler := CullerScript.new() as Node3D
	root.add_child(culler)
	var summary := String(culler.call("get_debug_summary"))
	_assert(summary.contains("activos,") and not summary.contains(" · "), "Culler debug summary uses punctuation separators")
	culler.queue_free()
	var orb_source := _script_source("res://scripts/workspace/orb_result_card.gd")
	_assert(orb_source.contains("\", \".join(subtitle_parts)"), "Orb result subtitle joins provenance and kind with a comma")
