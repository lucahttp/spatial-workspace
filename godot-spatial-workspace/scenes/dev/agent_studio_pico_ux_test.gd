extends SceneTree
## Headless test for the Agent Studio / Side Chat PICO P1 UX pass:
##   - context prefix getter/setter roundtrip
##   - Send/Stop mutual exclusivity (only one active at a time)
##   - composer hit areas >= 48 px and font sizes >= 12 px
##   - tooltips on icon-only composer buttons
##   - Side Chat context preserved + get_side_chat_context()
##
## Run: Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##      --path godot-spatial-workspace --script res://scenes/dev/agent_studio_pico_ux_test.gd

const AgentStudioWindowScript = preload("res://scripts/ui/agent_studio_window.gd")

const MIN_HIT_PX := 48.0
const MIN_FONT_PX := 12

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[AGENT STUDIO PICO UX FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _min_font_size(control: Control) -> int:
	var sizes: PackedInt32Array = []
	for item: String in ["font_size", "normal_font_size"]:
		if control.has_theme_font_size_override(item) or control.get_theme_font_size(item) > 0:
			sizes.append(control.get_theme_font_size(item))
	var out: int = 0
	for s: int in sizes:
		out = maxi(out, s)
	return out


func _run_checks() -> void:
	print("AGENT_STUDIO_PICO_UX_TEST: Starting...")

	var window: Node = AgentStudioWindowScript.new()
	window.name = "AgentStudioWindow_PicoUxTest"
	get_root().add_child(window)
	await process_frame

	window.set_context_prefix("CONTEXTO_XR\n- Proyecto: Test")
	_assert(window.get_context_prefix() == "CONTEXTO_XR\n- Proyecto: Test",
		"context prefix roundtrip failed: got '%s'" % window.get_context_prefix())

	var prompt_input: LineEdit = window._prompt_input as LineEdit
	var send_btn: Button = window._send_button as Button
	var stop_btn: Button = window._stop_button as Button
	var dictate_btn: Button = window._dictate_button as Button
	var model_sel: OptionButton = window._model_selector as OptionButton
	var composer: Control = prompt_input.get_parent() if prompt_input != null else null

	_assert(prompt_input != null, "composer prompt input missing")
	_assert(send_btn != null, "SendButton missing")
	_assert(stop_btn != null, "StopButton missing")
	_assert(dictate_btn != null, "DictateButton missing")
	_assert(model_sel != null, "ModelSelector missing")
	_assert(composer != null, "composer row missing")
	if prompt_input == null or send_btn == null or stop_btn == null or dictate_btn == null or model_sel == null:
		_finish()
		return

	# --- Idle state: Send active, Stop inactive (never both active) -------------
	_assert(not window.is_streaming(), "window should start idle")
	var send_active_idle: bool = send_btn.visible and not send_btn.disabled
	var stop_active_idle: bool = stop_btn.visible and not stop_btn.disabled
	_assert(send_active_idle, "Send should be visible+enabled in idle")
	_assert(not stop_active_idle, "Stop must not be active in idle")
	_assert(not (send_active_idle and stop_active_idle), "Send and Stop must never be active together (idle)")

	# --- Hit areas and typography ----------------------------------------------
	for pair: Array in [[send_btn, "Send"], [stop_btn, "Stop"], [dictate_btn, "Dictar"], [model_sel, "Modelo"]]:
		var control: Control = pair[0] as Control
		var label: String = String(pair[1])
		_assert(control.custom_minimum_size.y >= MIN_HIT_PX,
			"%s hit height %d < %d" % [label, control.custom_minimum_size.y, MIN_HIT_PX])
		_assert(control.custom_minimum_size.x >= MIN_HIT_PX,
			"%s hit width %d < %d" % [label, control.custom_minimum_size.x, MIN_HIT_PX])
		_assert(_min_font_size(control) >= MIN_FONT_PX,
			"%s font size %d < %d" % [label, _min_font_size(control), MIN_FONT_PX])

	# --- Tooltips on icon-only controls ----------------------------------------
	for pair: Array in [[send_btn, "Send"], [stop_btn, "Stop"], [dictate_btn, "Dictar"]]:
		var control: Control = pair[0] as Control
		_assert(not control.tooltip_text.strip_edges().is_empty(),
			"%s missing tooltip_text" % String(pair[1]))

	# --- Streaming state: Stop active, Send inactive ---------------------------
	window._set_streaming(true)
	await process_frame
	_assert(window.is_streaming(), "is_streaming() should be true after _set_streaming(true)")
	var send_active_stream: bool = send_btn.visible and not send_btn.disabled
	var stop_active_stream: bool = stop_btn.visible and not stop_btn.disabled
	_assert(stop_active_stream, "Stop should be visible+enabled while streaming")
	_assert(not send_active_stream, "Send must not be active while streaming")
	_assert(not (send_active_stream and stop_active_stream), "Send and Stop must never be active together (streaming)")

	# --- Restore idle ----------------------------------------------------------
	window._set_streaming(false)
	await process_frame
	_assert(not window.is_streaming(), "is_streaming() should be false after _set_streaming(false)")
	var send_active_restored: bool = send_btn.visible and not send_btn.disabled
	var stop_active_restored: bool = stop_btn.visible and not stop_btn.disabled
	_assert(send_active_restored, "Send should be active again after streaming ends")
	_assert(not stop_active_restored, "Stop must be inactive after streaming ends")

	# --- Tool pill is keyboard/gaze focusable with a visible ring ------------
	window.call("_handle_tool_event_ui", "s_test", "session.tool.called", {"name": "bash", "input": {"command": "ls"}})
	await process_frame
	var tool_btn := window.find_child("ToolButton", true, false) as Button
	_assert(tool_btn != null, "ToolButton created for tool event")
	if tool_btn != null:
		_assert(tool_btn.focus_mode == Control.FOCUS_ALL, "ToolButton is focusable")
		var tool_focus: StyleBoxFlat = tool_btn.get_theme_stylebox("focus") as StyleBoxFlat
		_assert(tool_focus != null and tool_focus.border_width_left >= 2, "ToolButton has visible focus ring")

	window.queue_free()
	await process_frame

	# --- Side Chat: context preserved, header intact ---------------------------
	var side_chat: Node = AgentStudioWindowScript.new()
	side_chat.name = "AgentStudioWindow_SideChatTest"
	get_root().add_child(side_chat)
	await process_frame

	side_chat.configure_compact_side_chat("CABA Locales · Belgrano")
	await process_frame
	_assert(side_chat.is_compact_side_chat(), "is_compact_side_chat() should be true")
	_assert(side_chat.has_method("get_side_chat_context"), "get_side_chat_context() missing")
	if side_chat.has_method("get_side_chat_context"):
		_assert(side_chat.get_side_chat_context() == "CABA Locales · Belgrano",
			"side chat context mismatch: got '%s'" % side_chat.get_side_chat_context())
	_assert(String(side_chat._side_chat_context) == "CABA Locales · Belgrano",
		"_side_chat_context not preserved")
	var header_title: Label = side_chat._header_title_label as Label
	_assert(header_title != null and header_title.text.contains("Side chat"),
		"side chat header should show 'Side chat' title")
	_assert(side_chat._sidebar == null or not side_chat._sidebar.visible,
		"sidebar should stay hidden in side chat")

	side_chat.queue_free()
	await process_frame

	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("AGENT_STUDIO_PICO_UX_TEST: %d checks passed." % _checks)
		print("AGENT_STUDIO_PICO_UX_TEST_OK")
		quit(0)
		return
	printerr("AGENT_STUDIO_PICO_UX_TEST: %d/%d checks failed:" % [_failures.size(), _checks])
	for failure: String in _failures:
		printerr("  - ", failure)
	quit(1)