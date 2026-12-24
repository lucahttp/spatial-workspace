extends SceneTree
## Headless tests for the reusable PICO 2D components:
##   - PicoSnackBar  (bottom Snack, 32 dp margin, 480 dp max width, 4 s auto-close)
##   - PicoCoachMark (non-blocking coach mark, max 2 actions)
##
## Run: D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##      --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace ^
##      --script res://scenes/dev/pico_components_test.gd

# Preloaded (not referenced by global class name) so the suite also parses in a
# headless run without the editor's class cache.
const SnackBarScript = preload("res://scripts/ui/pico_snack_bar.gd")
const CoachMarkScript = preload("res://scripts/ui/pico_coach_mark.gd")

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0

var _snack: Control = null
var _coach: Control = null

var _snack_dismissed_fired: bool = false
var _snack_action_pressed_fired: bool = false
var _coach_action_selected_fired: bool = false
var _coach_action_id_received: String = ""
var _coach_step_id_received: String = ""
var _coach_step_dismissed_fired: bool = false
var _coach_dismissed_step_id: String = ""


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PICO COMPONENTS FAIL] ", msg)


func _assert_eq(actual, expected, msg: String) -> void:
	_checks += 1
	if actual != expected:
		_failures.append("%s: expected %s, got %s" % [msg, str(expected), str(actual)])
		printerr("[PICO COMPONENTS FAIL] ", _failures[-1])


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	_snack = SnackBarScript.new()
	root.add_child(_snack)
	_coach = CoachMarkScript.new()
	root.add_child(_coach)
	await process_frame

	_snack.dismissed.connect(_on_snack_dismissed)
	_snack.action_pressed.connect(_on_snack_action_pressed)
	_coach.action_selected.connect(_on_coach_action_selected)
	_coach.step_dismissed.connect(_on_coach_step_dismissed)

	# Snack
	_test_snack_basic_auto_dismiss()
	_test_snack_with_action_no_auto_dismiss()
	_test_snack_action_press()
	_test_snack_message_replacement()
	_test_snack_constants_and_focus()

	# Coach Mark
	_test_coach_max_two_actions()
	_test_coach_action_emits_signal()
	_test_coach_dismiss_emits_signal()
	_test_coach_auto_dismiss_timer()
	_test_coach_constants_and_nonblocking()

	if _failures.is_empty():
		print("PICO_COMPONENTS_TEST_OK")
		quit(0)
	else:
		printerr("PICO COMPONENTS TEST FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


# --- Snack -------------------------------------------------------------------

func _test_snack_basic_auto_dismiss() -> void:
	_snack_dismissed_fired = false
	_snack.show_message("Hello world")

	_assert(_snack.is_message_visible(), "Snack visible after show_message")
	_assert_eq(_snack.get_current_message(), "Hello world", "Snack message content")
	_assert_eq(_snack.get_action_label(), "", "No action label by default")

	# 3.9 s: still inside the 4 s window.
	_snack.advance_for_test(3.9)
	_assert(_snack.is_message_visible(), "Snack still visible at 3.9 s")

	# 0.2 s more crosses 4 s -> auto-dismiss + dismissed signal.
	_snack.advance_for_test(0.2)
	_assert(not _snack.is_message_visible(), "Snack dismissed after 4.1 s")
	_assert(_snack_dismissed_fired, "dismissed signal fired on auto-dismiss")


func _test_snack_with_action_no_auto_dismiss() -> void:
	_snack_dismissed_fired = false
	_snack.show_message("With action", {"action_label": "OK"})

	_assert(_snack.is_message_visible(), "Snack with action visible")
	_assert_eq(_snack.get_action_label(), "OK", "Action label set")

	# Past 4 s it must stay: an action keeps the Snack open.
	_snack.advance_for_test(4.5)
	_assert(_snack.is_message_visible(), "Snack with action stays visible past 4 s")
	_assert(not _snack_dismissed_fired, "dismissed NOT fired for action Snack at 4.5 s")


func _test_snack_action_press() -> void:
	_snack_action_pressed_fired = false
	_snack_dismissed_fired = false
	_snack.show_message("Press me", {"action_label": "Do it"})

	_snack.press_action_for_test()

	_assert(_snack_action_pressed_fired, "action_pressed signal fired")
	_assert(not _snack.is_message_visible(), "Snack dismissed after action press")
	_assert(_snack_dismissed_fired, "dismissed signal also fired after action")


func _test_snack_message_replacement() -> void:
	_snack_dismissed_fired = false
	_snack.show_message("First message")
	_snack.advance_for_test(2.0)
	_assert(_snack.is_message_visible(), "First message visible at 2 s")

	# A new message replaces the current one and restarts the timer.
	_snack.show_message("Second message")
	_assert_eq(_snack.get_current_message(), "Second message", "Message replaced")

	# If the timer had NOT restarted this would dismiss at 2 s from now.
	_snack.advance_for_test(3.9)
	_assert(_snack.is_message_visible(), "Second message survives 3.9 s (timer restarted)")

	_snack.advance_for_test(0.2)
	_assert(not _snack.is_message_visible(), "Second message dismisses after full duration")


func _test_snack_constants_and_focus() -> void:
	_assert_eq(SnackBarScript.AUTO_DISMISS_SEC, 4.0, "AUTO_DISMISS_SEC constant")
	_assert_eq(SnackBarScript.BOTTOM_MARGIN, 32.0, "BOTTOM_MARGIN constant")
	_assert_eq(SnackBarScript.MAX_WIDTH, 480.0, "MAX_WIDTH constant")
	_assert_eq(SnackBarScript.MIN_FONT_PX, 12, "MIN_FONT_PX constant")
	_assert(SnackBarScript.MAX_FONT_PX >= 18, "MAX_FONT_PX allows >= 18 px text")

	var panel: PanelContainer = _snack.get_node_or_null("Panel")
	var hbox: HBoxContainer = _snack.get_node_or_null("Panel/HBoxContainer")
	var label: Label = _snack.get_node_or_null("Panel/HBoxContainer/Label")
	var action_btn: Button = _snack.get_node_or_null("Panel/HBoxContainer/ActionButton")
	_assert(panel != null, "Snack panel exists")
	_assert(label != null, "Snack label exists")
	_assert(action_btn != null, "Snack action button exists")
	if panel != null:
		_assert_eq(panel.mouse_filter, Control.MOUSE_FILTER_IGNORE, "Panel mouse_filter IGNORE")
	if label != null:
		_assert_eq(label.mouse_filter, Control.MOUSE_FILTER_IGNORE, "Label mouse_filter IGNORE")
		_assert(label.autowrap_mode != TextServer.AUTOWRAP_OFF, "Label autowraps")
		_assert(label.get_theme_font_size("font_size") >= 18, "Snack font >= 18 px")
	if hbox != null:
		_assert_eq(hbox.mouse_filter, Control.MOUSE_FILTER_IGNORE, "HBox mouse_filter IGNORE")
	if action_btn != null:
		_assert_eq(action_btn.focus_mode, Control.FOCUS_ALL, "Action button is focusable for keyboard/gaze")
		_assert_eq(action_btn.mouse_filter, Control.MOUSE_FILTER_STOP, "Action button mouse_filter STOP")
		_assert(action_btn.custom_minimum_size.y >= 56.0, "Action button height >= 56 px")
	_assert(_snack.custom_minimum_size.x <= SnackBarScript.MAX_WIDTH, "Snack custom_minimum_size.x <= 480")


# --- Coach Mark ----------------------------------------------------------------

func _test_coach_max_two_actions() -> void:
	_coach.show_step({
		"id": "step1",
		"title": "Welcome",
		"body": "Three actions given, only the first two may render.",
		"actions": [
			{"id": "act1", "label": "Action 1"},
			{"id": "act2", "label": "Action 2"},
			{"id": "act3", "label": "Action 3"},
		],
	})

	_assert(_coach.is_showing(), "Coach mark visible")
	_assert_eq(_coach.get_step_id(), "step1", "Step id exposed")
	_assert_eq(_coach.get_visible_action_count(), 2, "Only 2 actions visible (MAX_ACTIONS)")

	var act1: Button = _coach.get_node_or_null("Panel/VBoxContainer/ActionsHBoxContainer/ActionButton_act1")
	var act2: Button = _coach.get_node_or_null("Panel/VBoxContainer/ActionsHBoxContainer/ActionButton_act2")
	var act3: Button = _coach.get_node_or_null("Panel/VBoxContainer/ActionsHBoxContainer/ActionButton_act3")
	_assert(act1 != null, "First action button exists")
	_assert(act2 != null, "Second action button exists")
	_assert(act3 == null, "Third action button NOT built (truncated)")


func _test_coach_action_emits_signal() -> void:
	_coach_action_selected_fired = false
	_coach_action_id_received = ""
	_coach_step_id_received = ""

	_coach.show_step({
		"id": "step_action_test",
		"title": "Test",
		"body": "Press an action.",
		"actions": [
			{"id": "primary_act", "label": "Primary", "primary": true},
			{"id": "secondary_act", "label": "Secondary"},
		],
	})

	_coach.press_action_for_test("primary_act")

	_assert(_coach_action_selected_fired, "action_selected signal fired")
	_assert_eq(_coach_action_id_received, "primary_act", "action_id passed correctly")
	_assert_eq(_coach_step_id_received, "step_action_test", "step_id passed correctly")
	_assert(not _coach.is_showing(), "Coach dismissed after action")


func _test_coach_dismiss_emits_signal() -> void:
	_coach_step_dismissed_fired = false
	_coach_dismissed_step_id = ""

	_coach.show_step({
		"id": "step_dismiss_test",
		"title": "Dismiss Me",
		"body": "Calling dismiss().",
		"actions": [],
	})
	_coach.dismiss()

	_assert(_coach_step_dismissed_fired, "step_dismissed signal fired")
	_assert_eq(_coach_dismissed_step_id, "step_dismiss_test", "step id passed to step_dismissed")
	_assert(not _coach.is_showing(), "Coach not showing after dismiss")


func _test_coach_auto_dismiss_timer() -> void:
	_coach_step_dismissed_fired = false
	_coach_dismissed_step_id = ""

	_coach.show_step({
		"id": "step_timer_test",
		"title": "Auto Dismiss",
		"body": "Should dismiss after 2 s.",
		"actions": [],
	}, {"duration_sec": 2.0})

	_assert(_coach.is_showing(), "Coach visible initially")
	_coach.advance_for_test(1.9)
	_assert(_coach.is_showing(), "Coach visible at 1.9 s")

	_coach.advance_for_test(0.2)
	_assert(not _coach.is_showing(), "Coach dismissed after 2.1 s")
	_assert(_coach_step_dismissed_fired, "step_dismissed fired on auto-dismiss")
	_assert_eq(_coach_dismissed_step_id, "step_timer_test", "Correct step id on auto-dismiss")


func _test_coach_constants_and_nonblocking() -> void:
	_assert_eq(CoachMarkScript.MAX_ACTIONS, 2, "MAX_ACTIONS constant")
	_assert_eq(CoachMarkScript.MIN_FONT_PX, 12, "MIN_FONT_PX constant")
	_assert(
		CoachMarkScript.DEFAULT_MAX_WIDTH == 420.0 or CoachMarkScript.DEFAULT_MAX_WIDTH == 480.0,
		"DEFAULT_MAX_WIDTH documented (420 or 480)"
	)

	# Show a step with actions so the buttons can be inspected.
	_coach.show_step({
		"id": "layout_check",
		"title": "Layout",
		"body": "Checking the non-blocking contract.",
		"actions": [
			{"id": "lay_a", "label": "A", "primary": true},
			{"id": "lay_b", "label": "B"},
		],
	})

	var panel: PanelContainer = _coach.get_node_or_null("Panel")
	var vbox: VBoxContainer = _coach.get_node_or_null("Panel/VBoxContainer")
	var title: Label = _coach.get_node_or_null("Panel/VBoxContainer/TitleLabel")
	var body: Label = _coach.get_node_or_null("Panel/VBoxContainer/BodyLabel")
	var actions_hbox: HBoxContainer = _coach.get_node_or_null("Panel/VBoxContainer/ActionsHBoxContainer")

	_assert(panel != null and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Panel IGNORE (non-blocking)")
	_assert(vbox != null and vbox.mouse_filter == Control.MOUSE_FILTER_IGNORE, "VBox IGNORE")
	_assert(title != null and title.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Title IGNORE")
	_assert(body != null and body.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Body IGNORE")
	_assert(actions_hbox != null and actions_hbox.mouse_filter == Control.MOUSE_FILTER_IGNORE, "Actions row IGNORE")
	_assert(title != null and title.get_theme_font_size("font_size") >= 20, "Coach title >= 20 px")
	_assert(body != null and body.get_theme_font_size("font_size") >= 16, "Coach body >= 16 px")
	_assert(_coach.custom_minimum_size.x <= CoachMarkScript.DEFAULT_MAX_WIDTH, "Coach custom_minimum_size.x capped")

	if actions_hbox != null:
		var button_count := 0
		for child in actions_hbox.get_children():
			if child is Button:
				button_count += 1
				_assert_eq(child.mouse_filter, Control.MOUSE_FILTER_STOP, "Action button mouse_filter STOP")
				_assert_eq(child.focus_mode, Control.FOCUS_ALL, "Action button is focusable for keyboard/gaze")
				_assert(child.custom_minimum_size.y >= 56.0, "Action button height >= 56 px")
		_assert_eq(button_count, 2, "Two action buttons inspected")


# --- Signal handlers -----------------------------------------------------------

func _on_snack_dismissed() -> void:
	_snack_dismissed_fired = true


func _on_snack_action_pressed() -> void:
	_snack_action_pressed_fired = true


func _on_coach_action_selected(action_id: String, step_id: String) -> void:
	_coach_action_selected_fired = true
	_coach_action_id_received = action_id
	_coach_step_id_received = step_id


func _on_coach_step_dismissed(step_id: String) -> void:
	_coach_step_dismissed_fired = true
	_coach_dismissed_step_id = step_id
