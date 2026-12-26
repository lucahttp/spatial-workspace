extends SceneTree
## Headless PICO ergonomics tests for the launcher/carousel comfort package.
##
## Covers:
##   - pure angular math and FOV classification (PicoErgonomics)
##   - launcher tile angular budget at MIN_SCALE (visual >= 2.5 deg, hit >= 3 deg)
##   - carousel ring metrics (out of the 0.5-0.8 m near-field band, safe cone)
##   - reduced motion snapping the carousel instead of continuous lerps
##
## Run:
##   Godot_v4.7.2-stable_win64_console.exe --headless --xr-mode off ^
##     --path godot-spatial-workspace --script res://scenes/dev/pico_ergonomics_test.gd

const PicoErgonomicsScript := preload("res://scripts/ui/pico_ergonomics.gd")
const LauncherVolumeScript := preload("res://scripts/workspace/launcher_volume.gd")
const DocumentCarouselScript := preload("res://scripts/workspace/document_carousel_3d.gd")
const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const CarouselScene := preload("res://scenes/workspace/document_carousel_3d.tscn")

var _failures: PackedStringArray = PackedStringArray()
var _checks := 0


func _assert(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures.append(msg)
		printerr("[PICO ERGO FAIL] ", msg)


func _assert_approx(value: float, expected: float, tolerance: float, msg: String) -> void:
	_assert(
		absf(value - expected) <= tolerance,
		"%s (got %.4f, expected %.4f +/- %.4f)" % [msg, value, expected, tolerance]
	)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	_test_angular_math()
	_test_fov_status()
	_test_targets_and_distance()
	_test_panel_metrics()
	_test_snack_anchor()
	_test_launcher_math()
	_test_carousel_math()
	_test_launcher_instance()
	_test_carousel_instance()
	VisionOSMotionScript.reduced_motion = false
	if _failures.is_empty():
		print("PICO_ERGONOMICS_TEST_OK")
		quit(0)
	else:
		printerr("PICO_ERGONOMICS_TEST_FAILED: %d/%d checks" % [_failures.size(), _checks])
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _test_angular_math() -> void:
	_assert_approx(PicoErgonomicsScript.angular_size_deg(0.94, 1.25), 41.24, 0.2, "0.94 m panel at 1.25 m is ~41.2 deg wide")
	_assert_approx(PicoErgonomicsScript.angular_size_deg(0.58, 1.25), 26.13, 0.2, "0.58 m panel at 1.25 m is ~26.1 deg tall")
	_assert_approx(PicoErgonomicsScript.angular_size_deg(0.94, 1.75), 30.08, 0.2, "0.94 m panel at 1.75 m is ~30.1 deg wide")
	_assert_approx(PicoErgonomicsScript.angular_component_deg(0.94, 1.25), 20.62, 0.1, "panel half-width at 1.25 m is ~20.6 deg")
	_assert(PicoErgonomicsScript.angular_size_deg(0.1, 0.0) == 0.0, "zero distance is rejected")
	_assert(PicoErgonomicsScript.angular_size_deg(0.0, 1.0) == 0.0, "zero size is rejected")
	_assert(PicoErgonomicsScript.angular_size_deg(NAN, 1.0) == 0.0, "NaN size is rejected")
	_assert(PicoErgonomicsScript.angular_component_deg(0.2, INF) == 0.0, "infinite distance is rejected")


func _test_fov_status() -> void:
	_assert(PicoErgonomicsScript.fov_status(20.6, 13.1) == "safe", "panel at 1.25 m fits the safe FOV")
	_assert(PicoErgonomicsScript.fov_status(33.5, 20.0) == "safe", "exact safe boundaries are safe")
	_assert(PicoErgonomicsScript.fov_status(34.0, 19.0) == "max", "just past safe H is max")
	_assert(PicoErgonomicsScript.fov_status(33.0, 21.0) == "max", "just past safe V is max")
	_assert(PicoErgonomicsScript.fov_status(42.5, 10.0) == "outside", "past max H is outside")
	_assert(PicoErgonomicsScript.fov_status(10.0, 23.0) == "outside", "past max V is outside")
	_assert(PicoErgonomicsScript.fov_status(-34.0, -19.0) == "max", "negative angles use magnitude")
	_assert(PicoErgonomicsScript.fov_status(NAN, 0.0) == "outside", "NaN angle is outside")


func _test_targets_and_distance() -> void:
	_assert_approx(PicoErgonomicsScript.hit_target_angle_deg(0.072, 1.18), 3.49, 0.1, "full tile is ~3.5 deg at rest distance")
	_assert(PicoErgonomicsScript.hit_target_ok(0.072, 1.18), "full-size tile passes the 3 deg budget")
	_assert(not PicoErgonomicsScript.hit_target_ok(0.072 * 0.55, 1.18), "old MIN_SCALE 0.55 failed the 3 deg budget")
	_assert(PicoErgonomicsScript.hit_target_ok(0.072 * 0.78, 1.18, 2.5), "new MIN_SCALE keeps the visual tile >= 2.5 deg")
	_assert(PicoErgonomicsScript.distance_band_status(0.65) == "warn", "0.65 m is in the warn band")
	_assert(PicoErgonomicsScript.distance_band_status(0.5) == "warn", "0.5 m band edge warns")
	_assert(PicoErgonomicsScript.distance_band_status(0.8) == "warn", "0.8 m band edge warns")
	_assert(PicoErgonomicsScript.distance_band_status(0.45) == "ok", "direct-touch distance is ok")
	_assert(PicoErgonomicsScript.distance_band_status(1.25) == "ok", "reading distance is ok")
	_assert(PicoErgonomicsScript.recommended_panel_distance_m() == 1.75, "recommended panel distance is 1.75 m")
	_assert_approx(PicoErgonomicsScript.min_target_size_m(1.18), 0.0618, 0.001, "3 deg at 1.18 m needs ~6.2 cm")


func _test_panel_metrics() -> void:
	var near_panel: Dictionary = PicoErgonomicsScript.panel_metrics(Vector2(0.94, 0.58), 1.25)
	_assert(String(near_panel.get("fov_status", "")) == "safe", "0.94x0.58 panel at 1.25 m is in the safe FOV")
	_assert(String(near_panel.get("distance_band", "")) == "ok", "1.25 m panel is outside the warn band")
	var far_panel: Dictionary = PicoErgonomicsScript.panel_metrics(Vector2(0.94, 0.58), 1.75)
	_assert(String(far_panel.get("fov_status", "")) == "safe", "0.94x0.58 panel at 1.75 m is in the safe FOV")
	_assert(bool(far_panel.get("hit_ok", false)), "panel buttons at 1.75 m still hit 3 deg for a 6.2 cm target")
	var close_panel: Dictionary = PicoErgonomicsScript.panel_metrics(Vector2(0.94, 0.58), 0.65)
	_assert(String(close_panel.get("fov_status", "")) == "outside", "panel inside the warn band exceeds the vertical FOV")


func _test_snack_anchor() -> void:
	_assert(PicoErgonomicsScript.snack_anchor_ok(600.0, 632.0), "snack 32 dp above the bottom edge passes")
	_assert(PicoErgonomicsScript.snack_anchor_ok(598.0, 632.0), "snack within tolerance passes")
	_assert(not PicoErgonomicsScript.snack_anchor_ok(560.0, 632.0), "snack too high fails")
	_assert(not PicoErgonomicsScript.snack_anchor_ok(NAN, 632.0), "NaN snack anchor fails")


func _test_launcher_math() -> void:
	var full: Dictionary = PicoErgonomicsScript.launcher_tile_metrics(1.0)
	_assert_approx(float(full.get("angle_h_deg", 0.0)), 3.49, 0.1, "launcher tile is ~3.5 deg at scale 1")
	var min_metrics: Dictionary = PicoErgonomicsScript.launcher_tile_metrics(0.78)
	_assert(float(min_metrics.get("angle_h_deg", 0.0)) >= 2.5, "MIN_SCALE keeps the visual tile >= 2.5 deg")
	_assert(float(min_metrics.get("hit_angle_h_deg", 0.0)) >= 3.0, "MIN_SCALE hit area keeps >= 3 deg")
	_assert(bool(min_metrics.get("visual_ok", false)), "MIN_SCALE visual budget passes")
	_assert(bool(min_metrics.get("hit_ok", false)), "MIN_SCALE hit budget passes")
	_assert(not bool(PicoErgonomicsScript.launcher_tile_metrics(0.55).get("visual_ok", true)), "old 0.55 scale was below the 2.5 deg floor")


func _test_carousel_math() -> void:
	var old_ring: Dictionary = PicoErgonomicsScript.carousel_card_angles(0.42, 0.38, 0.19, 0.24, 0.42, 5)
	_assert(bool(old_ring.get("near_field", false)), "old 0.42 m ring sits in the near-field warn band")
	var new_ring: Dictionary = PicoErgonomicsScript.carousel_card_angles(0.78, 0.28, 0.19, 0.24, 0.42, 5)
	_assert(not bool(new_ring.get("near_field", true)), "new ring leaves the 0.5-0.8 m band")
	_assert(bool(new_ring.get("all_in_safe_cone", false)), "5-card ring stays in the safe cone")
	_assert(float(new_ring.get("max_bearing_deg", 99.0)) < 33.5, "5-card ring max bearing < 33.5 deg")
	_assert_approx(float(new_ring.get("front_distance_m", 0.0)), 1.20, 0.01, "front card sits ~1.2 m from the eye")
	_assert(float(new_ring.get("step_deg", 99.0)) < 20.0, "step is calmer than the old 21.8 deg")
	var wide_ring: Dictionary = PicoErgonomicsScript.carousel_card_angles(0.78, 0.28, 0.19, 0.24, 0.42, 7)
	_assert(bool(wide_ring.get("all_in_safe_cone", false)), "even a 7-card ring stays in the safe cone")


func _test_launcher_instance() -> void:
	var launcher: Node3D = LauncherVolumeScript.new() as Node3D
	_assert(launcher != null, "LauncherVolume instantiates")
	if launcher == null:
		return
	root.add_child(launcher)
	launcher.call("set_entries", [{"id": "test_app", "title": "Test App", "kind": "Ventana"}])
	_assert(LauncherVolumeScript.MIN_SCALE >= 0.72, "MIN_SCALE raised to at least 0.72")
	var ergo: Dictionary = launcher.call("get_ergonomics_report")
	_assert(bool(ergo.get("min_scale_visual_ok", false)), "launcher MIN_SCALE visual tile >= 2.5 deg")
	_assert(bool(ergo.get("min_scale_hit_ok", false)), "launcher MIN_SCALE hit target >= 3 deg")
	_assert_approx(float(launcher.call("get_tile_hit_angular_height_deg", LauncherVolumeScript.MIN_SCALE)), 3.27, 0.15, "launcher hit angle at MIN_SCALE")
	_assert(float(launcher.call("get_tile_angular_height_deg", 0.55)) < 2.5, "old MIN_SCALE was below the floor")
	var area: Area3D = launcher.find_child("TileCollider_test_app", true, false) as Area3D
	_assert(area != null, "app tile collider exists")
	if area != null:
		var shape_node: CollisionShape3D = area.get_child(0) as CollisionShape3D
		var box: BoxShape3D = shape_node.shape as BoxShape3D
		_assert(box != null, "tile collider uses a box shape")
		if box != null:
			_assert(absf(box.size.y - 0.072 * 1.20) < 0.0005, "tile hit area is 20% taller than the visual tile")
	launcher.queue_free()


func _test_carousel_instance() -> void:
	var carousel: Node3D = CarouselScene.instantiate() as Node3D
	_assert(carousel != null, "DocumentCarousel scene instantiates")
	if carousel == null:
		return
	root.add_child(carousel)
	_assert(carousel.has_signal("card_selected"), "card_selected signal preserved")
	_assert(int(carousel.call("get_card_count")) == 4, "default cards still built")
	_assert(float(carousel.get("card_radius")) >= 0.75, "PICO card radius default applied")
	_assert(float(carousel.get("card_angle_step")) <= 0.30, "PICO card step default applied")
	var report: Dictionary = carousel.call("get_comfort_report", 0.42)
	_assert(bool(report.get("ok", false)), "carousel comfort report is clean: %s" % str(report.get("issues", [])))
	var metrics: Dictionary = report.get("metrics", {})
	_assert(not bool(metrics.get("near_field", true)), "carousel leaves the near-field band")
	_assert(bool(metrics.get("all_in_safe_cone", false)), "carousel cards stay in the safe cone")
	# Reduced motion: snap instead of continuous lerps.
	VisionOSMotionScript.reduced_motion = true
	_assert(bool(carousel.call("is_reduced_motion")), "global reduced motion reaches the carousel")
	_assert(is_equal_approx(float(carousel.call("compute_motion_offset", 0.0, 5.0, 0.016)), 5.0), "reduced motion snaps the ring offset")
	_assert(is_equal_approx(float(carousel.call("compute_card_lerp_weight", 0.016)), 1.0), "reduced motion snaps card placement")
	VisionOSMotionScript.reduced_motion = false
	carousel.set("reduced_motion_override", true)
	_assert(bool(carousel.call("is_reduced_motion")), "local override enables reduced motion")
	carousel.set("reduced_motion_override", false)
	var partial: float = float(carousel.call("compute_motion_offset", 0.0, 5.0, 0.016))
	_assert(partial > 0.0 and partial < 5.0, "normal motion still lerps")
	carousel.queue_free()
