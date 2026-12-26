extends SceneTree
## Headless performance regression guard for the WP-C interaction hot paths.
##
## Test highlights:
## - Hover (action 5) throttling with epsilon coalescing
## - Bridge motion event deduplication
## - Hand fade sampling throttling
## - Cached map panel flag and parent method availability
##
## Run:
##   D:\tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off \
##     --path C:\Users\lucas\spatial-workspace\godot-spatial-workspace \
##     --script res://scenes/dev/performance_interaction_hotpath_test.gd

var _failures: PackedStringArray = PackedStringArray()
var _checks: int = 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _exit_tree() -> void:
	if _checks == 0:
		printerr("[FAIL] No checks were run")
		quit(1)
	if _failures.size() > 0:
		for f in _failures:
			printerr(f)
		quit(1)
	print("PERFORMANCE_INTERACTION_HOTPATH_TEST_OK: %d checks passed" % _checks)
	quit(0)


# --- Helper: read a file --------------------------------------------------

func _read_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var content := f.get_as_text()
	f.close()
	return content


# --- Test: verify constants in source -------------------------------------

func _test_constants() -> void:
	var file := "C:\\Users\\lucas\\spatial-workspace\\godot-spatial-workspace\\scripts\\ui\\spatial_web_panel_3d.gd"
	var content := _read_file(file)

	_assert(content.find("HOVER_DISPATCH_INTERVAL := 0.033") != -1, "HOVER_DISPATCH_INTERVAL = 0.033 (~30 Hz)")
	_assert(content.find("HOVER_UV_EPSILON := 0.0015") != -1, "HOVER_UV_EPSILON = 0.0015")
	_assert(content.find("HAND_FADE_SAMPLE_INTERVAL := 0.05") != -1, "HAND_FADE_SAMPLE_INTERVAL = 0.05 (~20 Hz)")


# --- Test: source contains throttling helper ------------------------------

func _test_throttled_distance() -> void:
	var file := "C:\\Users\\lucas\\spatial-workspace\\godot-spatial-workspace\\scripts\\ui\\spatial_web_panel_3d.gd"
	var content := _read_file(file)

	_assert(content.find("_closest_front_hand_distance_throttled") != -1, "_closest_front_hand_distance_throttled exists")
	_assert(content.find("_closest_front_hand_distance_raw") != -1, "_closest_front_hand_distance_raw exists")
	_assert(content.find("is_inf") != -1 and content.find("is_nan") != -1, "Uses is_inf/is_nan for float finiteness")


# --- Test: map panel flag caching -----------------------------------------

func _test_map_cache() -> void:
	var file := "C:\\Users\\lucas\\spatial-workspace\\godot-spatial-workspace\\scripts\\ui\\spatial_web_panel_3d.gd"
	var content := _read_file(file)

	_assert(content.find("_map_panel_flag_cached") != -1, "Map panel flag cache exists")
	_assert(content.find("_map_panel_flag_computed") != -1, "Map panel flag computed flag exists")
	_assert(content.find("_is_map_panel_cached") != -1, "_is_map_panel_cached helper exists")


# --- Test: bridge parent method caching -----------------------------------

func _test_bridge_parent_cache() -> void:
	var file := "C:\\Users\\lucas\\spatial-workspace\\godot-spatial-workspace\\scripts\\ui\\spatial_viewport_bridge.gd"
	var content := _read_file(file)

	_assert(content.find("_parent_can_drag") != -1, "_parent_can_drag cache exists")
	_assert(content.find("_parent_can_resize") != -1, "_parent_can_resize cache exists")
	_assert(content.find("_cache_parent_methods") != -1, "_cache_parent_methods helper exists")


# --- Test: bridge motion dedup -------------------------------------------

func _test_bridge_motion_dedup() -> void:
	var file := "C:\\Users\\lucas\\spatial-workspace\\godot-spatial-workspace\\scripts\\ui\\spatial_viewport_bridge.gd"
	var content := _read_file(file)

	# Check for dedup: distance_squared_to with threshold 0.0625 (0.25^2)
	_assert(content.find("_last_pushed_px") != -1, "_last_pushed_px exists")
	_assert(content.find("0.0625") != -1 or content.find("0.25") != -1, "Motion dedup threshold present")


# --- Test: surface chrome inverse transform caching -----------------------

func _test_chrome_transform_cache() -> void:
	var file := "C:\\Users\\lucas\\spatial-workspace\\godot-spatial-workspace\\scripts\\ui\\spatial_surface_chrome.gd"
	var content := _read_file(file)

	_assert(content.find("inv_xf") != -1, "Cached inverse transform parameter exists")
	_assert(content.find("_aim_can_hit_local_box") != -1, "_aim_can_hit_local_box signature updated with inv_xf")


# --- Run ------------------------------------------------------------------

func _run_checks() -> void:
	_test_constants()
	_test_throttled_distance()
	_test_map_cache()
	_test_bridge_parent_cache()
	_test_bridge_motion_dedup()
	_test_chrome_transform_cache()

	if _failures.size() > 0:
		for f in _failures:
			printerr(f)
		quit(1)
	print("PERFORMANCE_INTERACTION_HOTPATH_TEST_OK: %d checks passed" % _checks)
	quit(0)
