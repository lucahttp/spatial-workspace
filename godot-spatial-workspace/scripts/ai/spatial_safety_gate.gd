class_name SpatialSafetyGate
extends RefCounted
## Freefall safety gate for spatial agent tool calls.
##
## Deterministic rules on top of any model decision:
##   * User hands win: while the user is manipulating, mutating calls defer.
##   * Deterministic destructive floor: delete/remove/reset/exec_shell/
##     terminal_run/pay/send/share ALWAYS require confirmation.
##   * Mode enforcement: DRY_RUN previews mutations, GUIDE only allows
##     observe/inspect/guide, DRIVE lets known reversible actions pass fast
##     because every execution is recorded in SpatialActionHistory (Undo).

enum Mode { DRY_RUN, GUIDE, DRIVE }

const DESTRUCTIVE_SINGLE_TOKENS := [
	"delete", "remove", "reset", "pay", "send", "share",
]
const DESTRUCTIVE_COMPOUND_TOKENS := [
	"exec_shell", "terminal_run", "shell_exec", "run_shell", "run_command",
	"exec_command", "delete_object", "remove_object", "reset_workspace",
]
const DESTRUCTIVE_ACTIONS := [
	"delete", "remove", "reset", "delete_object", "remove_object", "wipe", "erase",
]
const READ_ONLY_TOOLS := ["spatial_observe", "spatial_inspect", "spatial_history", "project_get_state", "project_compare", "xr_test_capture", "xr_test_scene_dump", "xr_test_telemetry", "xr_test_hand_diagnostics"]
const NON_MUTATING_TOOLS := ["spatial_observe", "spatial_inspect", "spatial_history", "spatial_guide", "project_get_state", "project_compare", "xr_test_capture", "xr_test_scene_dump", "xr_test_telemetry", "xr_test_hand_diagnostics"]
const GUIDE_ALLOWED_TOOLS := ["spatial_observe", "spatial_inspect", "spatial_guide", "spatial_set_mode", "project_get_state", "project_compare", "xr_test_capture", "xr_test_scene_dump", "xr_test_telemetry", "xr_test_hand_diagnostics"]
const XR_TEST_INPUT_TOOLS := ["xr_test_set_hand_pose", "xr_test_move_window", "xr_test_close_window", "xr_test_click_hand_menu", "xr_test_clear_overrides", "xr_test_mesh", "xr_test_set_system_gesture"]

const REVERSIBLE_SPATIAL_ACTIONS := {
	"move": 0.12,
	"place": 0.12,
	"resize": 0.10,
	"scale": 0.10,
	"snap_surface": 0.12,
	"snap_wall": 0.12,
	"snap_table": 0.12,
	"focus": 0.05,
	"close": 0.16,
	"hide": 0.16,
	"open": 0.10,
	"show": 0.10,
	"toggle": 0.10,
	"arrange": 0.24,
	"pin": 0.05,
	"unpin": 0.05,
	"minimize": 0.05,
	"rotate": 0.08,
	"set_flat": 0.08,
	"set_upright": 0.08,
	"toggle_flat": 0.08,
	"tilt": 0.08,
	"expand_detail": 0.05,
	"dwell_expand": 0.05,
	"collapse_detail": 0.05,
	"dwell_collapse": 0.05,
	"advance_dwell": 0.05,
	"stow": 0.08,
	"dock_to_shelf": 0.08,
	"unstow": 0.08,
	"undock_from_shelf": 0.08,
}

const REVERSIBLE_SURFACE_TOOLS := {
	"surface_open_browser": 0.20,
	"surface_open_file_preview": 0.15,
	"surface_create_3d_openscad": 0.24,
	"surface_search_3d_models": 0.18,
	"surface_create_3d_object": 0.16,
	"orb_voice_command": 0.20,
	"surface_open_files": 0.10,
	"surface_open_diff": 0.08,
	"surface_open_side_chat": 0.12,
	"surface_open_subagents": 0.08,
	"project_open": 0.10,
	"project_close": 0.10,
	"project_focus_item": 0.05,
	"project_select_barrio": 0.05,
	"project_add_web": 0.18,
	"project_add_pdf": 0.16,
	"project_add_pin": 0.12,
	"project_add_dynui": 0.16,
	"project_link_idea": 0.12,
}

var mode: Mode = Mode.DRIVE
var _user_manipulating: bool = false
var _interaction_router: Object = null


func _init(initial_mode: Mode = Mode.DRIVE) -> void:
	mode = initial_mode


# --- Mode API ---------------------------------------------------------------

func set_mode(new_mode: Mode) -> void:
	mode = new_mode


func set_mode_name(mode_name: String) -> bool:
	match mode_name.strip_edges().to_lower():
		"dry_run", "dry-run", "dryrun", "preview":
			mode = Mode.DRY_RUN
			return true
		"guide":
			mode = Mode.GUIDE
			return true
		"drive", "active":
			mode = Mode.DRIVE
			return true
	return false


func get_mode() -> Mode:
	return mode


func get_mode_name() -> String:
	match mode:
		Mode.DRY_RUN:
			return "dry_run"
		Mode.GUIDE:
			return "guide"
		_:
			return "drive"


# --- User-hands-win state ---------------------------------------------------

func set_user_manipulating(active: bool) -> void:
	_user_manipulating = active


func set_interaction_router(router: Object) -> void:
	_interaction_router = router


func is_user_manipulating() -> bool:
	if _user_manipulating:
		return true
	if _interaction_router != null and is_instance_valid(_interaction_router):
		if _interaction_router.has_method("is_user_manipulating"):
			return bool(_interaction_router.call("is_user_manipulating"))
	return false


# --- Deterministic destructive floor ---------------------------------------

static func _normalize_tool_name(tool_name: String) -> String:
	var lower: String = tool_name.strip_edges().to_lower()
	var re := RegEx.new()
	if re.compile("[^a-z0-9]+") == OK:
		lower = re.sub(lower, "_", true)
	while lower.contains("__"):
		lower = lower.replace("__", "_")
	return lower.strip_edges().trim_prefix("_").trim_suffix("_")


static func _tokens_of(norm: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for part in norm.split("_", false):
		if not part.is_empty():
			out.append(part)
	return out


static func _looks_like_destructive_command(command: String) -> bool:
	var lower: String = command.strip_edges().to_lower()
	if lower.is_empty():
		return false
	var re := RegEx.new()
	if re.compile(
		"(^|[\\s;&|])(rm|rmdir|del|erase|format|mkfs|diskpart|shutdown|reboot|poweroff|" +
		"taskkill|stop-process|unlink|remove-item|drop\\s+table|truncate|kill|" +
		"git\\s+reset\\s+--hard|git\\s+clean\\s+-[a-z]*f|chmod\\s+-R\\s+777|" +
		"curl[^\\n]*\\s(-X|--request)\\s*(post|put|delete|patch)|" +
		"invoke-restmethod[^\\n]*-(method)\\s*(post|put|delete|patch)|" +
		"remove-item|del\\s+/[fsq])"
	) == OK:
		return re.search(lower) != null
	return false


func _destructive_reason(tool_norm: String, args: Dictionary) -> String:
	# Tool names like delete, remove, reset, exec_shell, terminal_run, pay,
	# send, share (plus prefixed variants like spatial_delete).
	var tokens: PackedStringArray = _tokens_of(tool_norm)
	for token in tokens:
		if DESTRUCTIVE_SINGLE_TOKENS.has(token):
			return "tool:" + token
	for compound in DESTRUCTIVE_COMPOUND_TOKENS:
		if tool_norm == compound or tool_norm.contains(compound):
			return "tool:" + compound

	# Action/verb arguments (e.g. spatial_act with action "delete").
	var action_candidates: Array[String] = []
	action_candidates.append(str(args.get("action", "")))
	action_candidates.append(str(args.get("verb", "")))
	action_candidates.append(str(args.get("operation", "")))
	var params_v: Variant = args.get("params", null)
	if params_v is Dictionary:
		var pd: Dictionary = params_v as Dictionary
		action_candidates.append(str(pd.get("action", "")))
		action_candidates.append(str(pd.get("verb", "")))
		action_candidates.append(str(pd.get("operation", "")))
	var args_v: Variant = args.get("args", null)
	if args_v is Dictionary:
		var ad: Dictionary = args_v as Dictionary
		action_candidates.append(str(ad.get("action", "")))
		action_candidates.append(str(ad.get("verb", "")))
	for raw_action in action_candidates:
		var action_norm: String = _normalize_tool_name(raw_action)
		if action_norm.is_empty():
			continue
		if DESTRUCTIVE_ACTIONS.has(action_norm) or DESTRUCTIVE_SINGLE_TOKENS.has(action_norm):
			return "action:" + action_norm
		for compound in DESTRUCTIVE_COMPOUND_TOKENS:
			if action_norm == compound or action_norm.contains(compound):
				return "action:" + compound

	# Terminal/shell arguments: any non-empty command requires confirmation;
	# destructive patterns are flagged explicitly in the reason.
	var command: String = str(args.get("command", args.get("cmd", ""))).strip_edges()
	if not command.is_empty():
		if tool_norm == "surface_open_terminal" or tool_norm == "spatial_open_terminal":
			if _looks_like_destructive_command(command):
				return "command:destructive"
			return "command:terminal"
		if tool_norm.contains("shell") or tool_norm.contains("terminal") or tokens.has("exec") or tokens.has("run"):
			return "command:shell"
		# Any command-bearing payload routed through a generic tool is gated too.
		return "command:" + ("destructive" if _looks_like_destructive_command(command) else "shell")

	if bool(args.get("destructive", false)):
		return "flag:destructive"
	return ""


# --- Risk assessment --------------------------------------------------------

static func _result(verdict: String, risk: float, reason: String, reversible: bool) -> Dictionary:
	return {
		"verdict": verdict,
		"risk": clampf(risk, 0.0, 1.0),
		"reason": reason,
		"reversible": reversible,
	}


func _ctx_user_manipulating(ctx: Dictionary) -> bool:
	if ctx.has("user_manipulating"):
		return bool(ctx.get("user_manipulating", false))
	if ctx.has("is_user_manipulating"):
		var raw_v: Variant = ctx.get("is_user_manipulating")
		if raw_v is bool:
			return bool(raw_v)
		if raw_v is Object and is_instance_valid(raw_v as Object) and (raw_v as Object).has_method("is_user_manipulating"):
			return bool((raw_v as Object).call("is_user_manipulating"))
		return bool(raw_v)
	var router_v: Variant = ctx.get("router", ctx.get("interaction_router", null))
	if router_v is Object and is_instance_valid(router_v as Object):
		var router_obj: Object = router_v as Object
		if router_obj.has_method("is_user_manipulating"):
			return bool(router_obj.call("is_user_manipulating"))
	return is_user_manipulating()


## Assesses a tool call. Returns:
## `{ verdict: "allow"|"confirm"|"preview_only"|"defer_user_active"|"deny",
##    risk: float, reason: String, reversible: bool }`
func assess(tool_name: String, args: Dictionary = {}, ctx: Dictionary = {}) -> Dictionary:
	var safe_args: Dictionary = args if args != null else {}
	var safe_ctx: Dictionary = ctx if ctx != null else {}
	var tool_norm: String = _normalize_tool_name(tool_name)
	var read_only: bool = READ_ONLY_TOOLS.has(tool_norm)
	var non_mutating: bool = NON_MUTATING_TOOLS.has(tool_norm)

	# 1. User hands win: never fight the user's active manipulation.
	if not non_mutating and _ctx_user_manipulating(safe_ctx):
		return _result("defer_user_active", 0.20, "user_hands_win: user is actively manipulating a spatial object", true)

	# 2. Deterministic destructive floor: always confirmation, in every mode.
	var destructive: String = _destructive_reason(tool_norm, safe_args)
	if not destructive.is_empty():
		var flag_destructive: bool = destructive.contains("destructive")
		return _result(
			"confirm",
			0.97 if flag_destructive else 0.92,
			"deterministic_destructive_floor:" + destructive,
			false
		)

	# 3. GUIDE mode: only observe / inspect / guide are allowed.
	if mode == Mode.GUIDE:
		if GUIDE_ALLOWED_TOOLS.has(tool_norm):
			return _result("allow", 0.05, "guide_mode_allowed:" + tool_norm, true)
		return _result("deny", 0.40, "guide_mode_read_only: '%s' is blocked in guide mode" % tool_norm, false)

	# 4. DRY_RUN mode: mutating calls become previews only.
	if mode == Mode.DRY_RUN:
		if non_mutating or tool_norm == "spatial_set_mode":
			return _result("allow", 0.05, "dry_run_read_only:" + tool_norm, true)
		var preview_reversible: bool = _is_known_reversible(tool_norm, safe_args)
		return _result("preview_only", 0.35, "dry_run_preview: '%s' would mutate the scene (no changes applied)" % tool_norm, preview_reversible)

	# 5. DRIVE mode: reversible actions with undo support pass fast.
	if read_only:
		return _result("allow", 0.05, "read_only:" + tool_norm, true)
	if tool_norm == "spatial_guide":
		return _result("allow", 0.05, "guide_annotation_non_mutating", true)
	if tool_norm == "spatial_set_mode":
		return _result("allow", 0.05, "mode_switch", true)
	if tool_norm == "spatial_undo" or tool_norm == "spatial_redo":
		return _result("allow", 0.12, "history_navigation:" + tool_norm, true)

	if tool_norm == "spatial_act":
		var action: String = _extract_action(safe_args)
		if REVERSIBLE_SPATIAL_ACTIONS.has(action):
			return _result(
				"allow",
				float(REVERSIBLE_SPATIAL_ACTIONS[action]),
				"reversible_action_with_undo:" + action,
				true
			)
		return _result(
			"confirm",
			0.65,
			"unknown_spatial_action_requires_confirmation:" + (action if not action.is_empty() else "(empty)"),
			false
		)

	if REVERSIBLE_SURFACE_TOOLS.has(tool_norm):
		return _result(
			"allow",
			float(REVERSIBLE_SURFACE_TOOLS[tool_norm]),
			"reversible_surface_with_undo:" + tool_norm,
			true
		)

	if tool_norm == "surface_open_terminal":
		return _result("allow", 0.30, "open_terminal_surface_reversible", true)

	if XR_TEST_INPUT_TOOLS.has(tool_norm):
		if OS.is_debug_build() or bool(safe_ctx.get("enable_xr_test_harness", false)):
			return _result("allow", 0.10, "xr_test_harness_debug_allowed:" + tool_norm, true)
		return _result("deny", 0.80, "xr_test_input_blocked_in_release:" + tool_norm, false)

	# Unknown tools are never fast-pathed.
	return _result("confirm", 0.60, "unknown_tool_requires_confirmation:" + tool_norm, false)


func _extract_action(args: Dictionary) -> String:
	var direct: String = _normalize_tool_name(str(args.get("action", args.get("verb", ""))))
	if not direct.is_empty():
		return direct
	var params_v: Variant = args.get("params", null)
	if params_v is Dictionary:
		var pd: Dictionary = params_v as Dictionary
		var nested: String = _normalize_tool_name(str(pd.get("action", pd.get("verb", ""))))
		if not nested.is_empty():
			return nested
	return ""


func _is_known_reversible(tool_norm: String, args: Dictionary) -> bool:
	if NON_MUTATING_TOOLS.has(tool_norm) or tool_norm == "spatial_set_mode" or tool_norm == "spatial_undo" or tool_norm == "spatial_redo":
		return true
	if tool_norm == "spatial_act":
		return REVERSIBLE_SPATIAL_ACTIONS.has(_extract_action(args))
	if REVERSIBLE_SURFACE_TOOLS.has(tool_norm) or tool_norm == "surface_open_terminal":
		return true
	return false
