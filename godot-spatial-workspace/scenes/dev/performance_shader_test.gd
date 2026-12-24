extends SceneTree
## Headless performance + fidelity guard for the VisionOS glass shader (WP-A).
##
## Verifies:
##   - no exp()/sin() (nor the old hash/FRAGCOORD grain) in the shader code
##   - every uniform a caller sets is still declared (surface_tex is a legacy
##     no-op that callers set and the shader never declared)
##   - the key visual uniforms still exist
##   - the polynomial ambient falloff stays visually close to the old curve
##   - the mask / circle / pure-content branches are still present
##
## Run: D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##      --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace ^
##      --script res://scenes/dev/performance_shader_test.gd

const SHADER_PATH := "res://scripts/ui/visionos_panel_glass.gdshader"
const CALLER_ROOT := "res://scripts"
## Parameters legacy callers set that the shader intentionally ignores.
const LEGACY_UNDECLARED_CALLER_PARAMS: PackedStringArray = ["surface_tex"]

const REQUIRED_UNIFORMS: PackedStringArray = [
	"content_tex",
	"corner_radius",
	"aspect_ratio",
	"border_width",
	"border_color",
	"glass_tint",
	"ambient_color_a",
	"ambient_color_b",
	"ambient_strength",
	"hover_mix",
	"focus_dim",
	"panel_alpha",
	"circle_mask",
	"pure_content_circle",
]

## Tokens that must not appear in the shader code (comments stripped).
const FORBIDDEN_TOKENS: PackedStringArray = ["exp(", "sin(", "_aeri_hash", "FRAGCOORD"]

## Behavior that must survive the optimization.
const KEPT_BEHAVIOR_TOKENS: PackedStringArray = [
	"pure_content_circle > 0.5",
	"circle_mask > 0.5",
	"mask = 1.0 - smoothstep",
	"border_band",
	"scrim = mix",
]

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PERF SHADER FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	var code := FileAccess.get_file_as_string(SHADER_PATH)
	_assert(not code.is_empty(), "shader file readable: %s" % SHADER_PATH)
	if code.is_empty():
		_finish()
		return

	var stripped := _strip_comments(code)
	_test_forbidden_tokens(stripped)
	_test_kept_behavior(stripped)

	var declared := _parse_uniform_names(code)
	_test_required_uniforms(declared)
	_test_caller_interface(declared)
	_test_ambient_falloff_fidelity()
	_finish()


func _finish() -> void:
	if _failures.is_empty():
		print("PERFORMANCE_SHADER_TEST_OK (%d checks)" % _checks)
		quit(0)
	else:
		printerr("PERFORMANCE SHADER TEST FAILED: %d/%d checks failed" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _strip_comments(code: String) -> String:
	var out := PackedStringArray()
	for line in code.split("\n"):
		var cut := line.find("//")
		out.append(line if cut < 0 else line.substr(0, cut))
	return "\n".join(out)


func _parse_uniform_names(code: String) -> PackedStringArray:
	var names := PackedStringArray()
	var re := RegEx.create_from_string("uniform\\s+\\w+\\s+(\\w+)")
	for m in re.search_all(code):
		names.append(m.get_string(1))
	return names


func _test_forbidden_tokens(stripped: String) -> void:
	for token in FORBIDDEN_TOKENS:
		_assert(not stripped.contains(token), "forbidden token in shader code: %s" % token)


func _test_kept_behavior(stripped: String) -> void:
	for token in KEPT_BEHAVIOR_TOKENS:
		_assert(stripped.contains(token), "kept shader behavior token: %s" % token)


func _test_required_uniforms(declared: PackedStringArray) -> void:
	for uniform_name in REQUIRED_UNIFORMS:
		_assert(declared.has(uniform_name), "required uniform declared: %s" % uniform_name)


func _test_caller_interface(declared: PackedStringArray) -> void:
	var set_params := _collect_caller_shader_params()
	_assert(set_params.size() > 0, "found callers setting glass shader parameters")
	for param in set_params:
		var known := declared.has(param) or LEGACY_UNDECLARED_CALLER_PARAMS.has(param)
		_assert(known, "caller parameter still declared by shader: %s" % param)


func _collect_caller_shader_params() -> PackedStringArray:
	var found := PackedStringArray()
	var re := RegEx.create_from_string("set_shader_parameter\\(\"([A-Za-z0-9_]+)\"")
	for path in _gd_files_under(CALLER_ROOT):
		var text := FileAccess.get_file_as_string(path)
		if not text.contains("visionos_panel_glass"):
			continue
		for m in re.search_all(text):
			var param := m.get_string(1)
			if not found.has(param):
				found.append(param)
	return found


func _gd_files_under(root: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(root)
	if dir == null:
		return out
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full := root.path_join(entry)
			if dir.current_is_dir():
				out.append_array(_gd_files_under(full))
			elif entry.ends_with(".gd"):
				out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
	return out


func _test_ambient_falloff_fidelity() -> void:
	# Mirrors the shader's _soft_blob() against the previous exp(-dot * decay)
	# profile. Ambient is scaled by ambient_strength (default 0.10), so a
	# 0.08 blob error is < 0.008 in final linear color (imperceptible).
	var blob_decays: PackedFloat32Array = [5.2, 4.4]
	for decay in blob_decays:
		var max_err := 0.0
		var core_err := 0.0
		for i in 151:
			var dist := float(i) * 0.01
			var x := dist * dist * decay
			var old_v := exp(-x)
			var t := clampf(1.0 - x * 0.25, 0.0, 1.0)
			var new_v := t * t * t * t
			max_err = maxf(max_err, absf(old_v - new_v))
			if absf(dist - 0.1) < 0.005:
				core_err = maxf(core_err, absf(old_v - new_v))
		_assert(max_err < 0.08, "falloff close to old profile for decay %.1f (max err %.4f)" % [decay, max_err])
		_assert(core_err < 0.002, "falloff matched near 0.1 UV for decay %.1f (err %.5f)" % [decay, core_err])
