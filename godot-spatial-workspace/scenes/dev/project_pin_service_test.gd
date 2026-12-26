extends SceneTree
## Headless test for ProjectPinService + custom pin overlays on the project maps.
##
## Run:
##   Godot --headless --xr-mode off --path godot-spatial-workspace \
##     --script res://scenes/dev/project_pin_service_test.gd

const PinServiceScript := preload("res://scripts/projects/project_pin_service.gd")
const CabaMapScript := preload("res://scripts/ui/project/caba_barrios_map.gd")
const ProjectMapPanelScript := preload("res://scripts/ui/project/project_map_panel.gd")
const ProjectMapViewScript := preload("res://scripts/ui/project/project_maplibre_map.gd")

var _failures: PackedStringArray = PackedStringArray()
var _passed: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(cond: bool, label: String) -> void:
	if cond:
		_passed += 1
	else:
		_failures.append(label)
		printerr("[PIN TEST FAIL] %s" % label)


func _run() -> void:
	_test_validation()
	_test_merge_remove_and_source_node()
	_test_map_panel_custom_pins()
	_test_caba_barrios_map_custom_pins()
	_test_maplibre_view_custom_pins()
	if _failures.is_empty():
		print("PROJECT_PIN_SERVICE_TEST_OK (%d checks)" % _passed)
		quit(0)
	else:
		printerr("PROJECT_PIN_SERVICE_TEST_FAILED: %d passed, %d failed" % [_passed, _failures.size()])
		quit(1)


func _test_validation() -> void:
	var out_of_range: Dictionary = PinServiceScript.validate_pin({"lat": -34.90, "lon": -58.45, "label": "Fuera"})
	_check(not bool(out_of_range.get("ok", true)), "validate_pin rejects lat out of CABA bounds")
	var bad_lon: Dictionary = PinServiceScript.validate_pin({"lat": -34.60, "lon": -58.90, "label": "Fuera"})
	_check(not bool(bad_lon.get("ok", true)), "validate_pin rejects lon out of CABA bounds")
	var empty_label: Dictionary = PinServiceScript.validate_pin({"lat": -34.60, "lon": -58.45, "label": "   "})
	_check(not bool(empty_label.get("ok", true)), "validate_pin rejects empty label")
	var no_label: Dictionary = PinServiceScript.validate_pin({"lat": -34.60, "lon": -58.45})
	_check(not bool(no_label.get("ok", true)), "validate_pin rejects missing label/title")
	var non_numeric: Dictionary = PinServiceScript.validate_pin({"lat": "sur", "lon": -58.45, "label": "X"})
	_check(not bool(non_numeric.get("ok", true)), "validate_pin rejects non numeric lat/lon")

	var valid: Dictionary = PinServiceScript.validate_pin({"lat": -34.60, "lon": -58.45, "label": "Mi Pin Ñandú"})
	_check(bool(valid.get("ok", false)), "validate_pin accepts a valid pin")
	var vpin: Dictionary = valid.get("pin", {}) as Dictionary
	_check(String(vpin.get("id", "")) == "pin_mi-pin-nandu", "validate_pin normalizes missing id to pin_<slug> (got %s)" % String(vpin.get("id", "")))
	_check(is_equal_approx(float(vpin.get("lat", 0.0)), -34.60) and is_equal_approx(float(vpin.get("lon", 0.0)), -58.45), "validate_pin keeps numeric lat/lon")
	_check(String(vpin.get("source", "")) == "custom", "validate_pin defaults source=custom")
	_check(vpin.has("barrio_key") and vpin.has("local_id") and vpin.has("price") and vpin.has("url") and vpin.has("color"), "validate_pin fills optional fields")

	var bounds: Dictionary = {"lat_min": 9.0, "lat_max": 11.0, "lon_min": 19.0, "lon_max": 21.0}
	var override_res: Dictionary = PinServiceScript.validate_pin({"lat": 10.0, "lon": 20.0, "label": "Override"}, bounds)
	_check(bool(override_res.get("ok", false)), "validate_pin honors custom bounds override")

	var data: Dictionary = {
		"barrios": [],
		"geojson": {
			"type": "FeatureCollection",
			"features": [{
				"type": "Feature",
				"properties": {"key": "test-barrio"},
				"geometry": {
					"type": "Polygon",
					"coordinates": [[[-58.46, -34.61], [-58.44, -34.61], [-58.44, -34.59], [-58.46, -34.59], [-58.46, -34.61]]],
				},
			}],
		},
	}
	var made: Dictionary = PinServiceScript.make_pin({"lat": -34.60, "lon": -58.45, "label": "Dentro"}, data)
	_check(String(made.get("id", "")).begins_with("pin_custom_"), "make_pin proposes pin_custom_ id prefix")
	_check(String(made.get("barrio_key", "")) == "test-barrio", "make_pin resolves barrio from geojson polygon")
	var outside: Dictionary = PinServiceScript.make_pin({"lat": -34.60, "lon": -58.35, "label": "Fuera"}, data)
	_check(String(outside.get("barrio_key", "")) == "", "make_pin leaves barrio empty outside polygons")
	var no_geo: String = PinServiceScript.barrio_for_latlon(-34.60, -58.45, {"barrios": []})
	_check(no_geo == "", "barrio_for_latlon returns '' without polygons/centroids")


func _test_merge_remove_and_source_node() -> void:
	var pin_a: Dictionary = PinServiceScript.validate_pin({"lat": -34.60, "lon": -58.45, "label": "Pin A"})["pin"] as Dictionary
	var pin_b: Dictionary = PinServiceScript.validate_pin({"lat": -34.61, "lon": -58.46, "label": "Pin B"})["pin"] as Dictionary
	var merged: Array = PinServiceScript.merge_manifest_pins([], pin_a)
	_check(merged.size() == 1, "merge_manifest_pins adds first pin")
	merged = PinServiceScript.merge_manifest_pins(merged, pin_a)
	_check(merged.size() == 1, "merge_manifest_pins does not duplicate ids")
	merged = PinServiceScript.merge_manifest_pins(merged, pin_b)
	_check(merged.size() == 2, "merge_manifest_pins adds a second pin")
	var removed: Array = PinServiceScript.remove_manifest_pin(merged, String(pin_a.get("id", "")))
	_check(removed.size() == 1 and String((removed[0] as Dictionary).get("id", "")) == String(pin_b.get("id", "")), "remove_manifest_pin removes only the target id")
	var unchanged: Array = PinServiceScript.remove_manifest_pin(removed, "nope")
	_check(unchanged.size() == 1, "remove_manifest_pin ignores unknown ids")

	var source_pin: Dictionary = {
		"id": "pin_test",
		"label": "Local Test",
		"barrio_key": "belgrano",
		"price": 1500000,
		"color": Color(0.2, 0.7, 0.9, 1.0),
	}
	var node: Dictionary = PinServiceScript.make_source_node(source_pin)
	_check(String(node.get("id", "")) == "n_pin_test", "make_source_node prefixes node id with n_")
	_check(String(node.get("label", "")) == "Local Test", "make_source_node keeps pin label")
	_check(String(node.get("subtitle", "")).contains("Pin") and String(node.get("subtitle", "")).contains("Belgrano") and String(node.get("subtitle", "")).contains("1500000"), "make_source_node builds Pin subtitle with barrio/price")
	var targets: Array = node.get("targets", []) as Array
	_check(targets.size() == 1 and String(targets[0]) == "pin_test", "make_source_node targets the pin id")

	var summary: String = PinServiceScript.format_pin_summary(source_pin)
	_check(summary.contains("Local Test") and summary.contains("Belgrano") and summary.contains("$1500000"), "format_pin_summary includes label/barrio/price")


func _test_map_panel_custom_pins() -> void:
	var panel: Control = ProjectMapPanelScript.new() as Control
	panel.call("configure", {"barrios": []}, "", {})
	panel.size = Vector2(680.0, 680.0)
	root.add_child(panel)
	_check(bool(panel.call("add_custom_pin", {"lat": -34.60, "lon": -58.45, "label": "Panel Pin"})), "ProjectMapPanel adds a custom pin")
	_check(not bool(panel.call("add_custom_pin", {"lat": -34.60, "lon": -58.45, "label": "Panel Pin"})), "ProjectMapPanel rejects duplicate pin id")
	_check(not bool(panel.call("add_custom_pin", {"lat": -99.0, "lon": -58.45, "label": "Bad"})), "ProjectMapPanel rejects invalid pin")
	var pins: Array = panel.call("get_custom_pins") as Array
	_check(pins.size() == 1, "ProjectMapPanel stores one custom pin")
	var inner: Variant = panel.get("_map")
	var inner_count: int = 0
	if inner != null and (inner as Object).has_method("get_custom_pins"):
		inner_count = ((inner as Object).call("get_custom_pins") as Array).size()
	_check(inner_count == 1, "ProjectMapPanel forwards pin to inner map control")
	_check(bool(panel.call("remove_custom_pin", "pin_panel-pin")), "ProjectMapPanel removes a custom pin")
	_check((panel.call("get_custom_pins") as Array).is_empty(), "ProjectMapPanel pin list empty after remove")
	_check(not bool(panel.call("remove_custom_pin", "pin_panel-pin")), "ProjectMapPanel remove returns false for unknown pin")
	panel.queue_free()


func _test_caba_barrios_map_custom_pins() -> void:
	var cmap: Control = CabaMapScript.new() as Control
	cmap.size = Vector2(480.0, 480.0)
	root.add_child(cmap)
	cmap.call("configure", {"barrios": []}, "nuestra")
	_check(bool(cmap.call("add_custom_pin", {"lat": -34.60, "lon": -58.45, "label": "Caba Pin"})), "CabaBarriosMap adds a custom pin")
	_check(not bool(cmap.call("add_custom_pin", {"lat": -34.60, "lon": -58.45, "label": "Caba Pin"})), "CabaBarriosMap rejects duplicate pin id")
	_check((cmap.call("get_custom_pins") as Array).size() == 1, "CabaBarriosMap stores one custom pin")
	var local: Vector2 = cmap.call("latlon_to_local", -34.6037, -58.3816)
	_check(local.x >= 0.0 and local.x <= 480.0 and local.y >= 0.0 and local.y <= 480.0, "CabaBarriosMap projects lat/lon inside its disc")
	_check(bool(cmap.call("remove_custom_pin", "pin_caba-pin")), "CabaBarriosMap removes a custom pin")
	_check((cmap.call("get_custom_pins") as Array).is_empty(), "CabaBarriosMap pin list empty after remove")
	cmap.queue_free()


func _test_maplibre_view_custom_pins() -> void:
	var view: Control = ProjectMapViewScript.new() as Control
	view.size = Vector2(640.0, 640.0)
	root.add_child(view)
	view.call("configure", {"geojson": {"type": "FeatureCollection", "features": []}, "locals": [], "style_urls": {}}, "", "nuestra")
	_check(bool(view.call("add_custom_pin", {"lat": -34.60, "lon": -58.45, "label": "View Pin"})), "ProjectMapLibreView stores a pin without native map")
	_check((view.call("get_custom_pins") as Array).size() == 1, "ProjectMapLibreView get_custom_pins returns it")
	view.call("clear_custom_pins")
	_check((view.call("get_custom_pins") as Array).is_empty(), "ProjectMapLibreView clear_custom_pins empties storage")
	view.queue_free()