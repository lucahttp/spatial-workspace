extends SceneTree
## Headless test for ProjectCompareService (pure, no I/O).
## Run:
##   Godot --headless --xr-mode off --path godot-spatial-workspace \
##     --script res://scenes/dev/project_compare_service_test.gd

const ProjectCompareServiceScript := preload("res://scripts/projects/project_compare_service.gd")
const SpatialProjectDataScript := preload("res://scripts/projects/project_data.gd")
const SpatialProjectStoreScript := preload("res://scripts/projects/spatial_project_store.gd")

var passed: int = 0
var failed: int = 0

func _init() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	print("=== ProjectCompareService Test Suite ===")
	
	test_compare_barrios_synthetic()
	test_compare_barrios_real_caba()
	test_compare_locals_synthetic()
	test_compare_locals_real_caba()
	test_compare_unified()
	test_formatters()
	test_edge_cases()
	
	print("=== Results: %d passed, %d failed ===" % [passed, failed])
	if failed == 0:
		print("PROJECT_COMPARE_SERVICE_TEST_OK")
		quit(0)
	else:
		quit(1)

func _check(condition: bool, msg: String) -> void:
	if condition:
		passed += 1
		print("  ✓ %s" % msg)
	else:
		failed += 1
		print("  ✗ %s" % msg)


# --- Synthetic barrios test ---
func test_compare_barrios_synthetic() -> void:
	print("\n--- test_compare_barrios_synthetic ---")
	var data: Dictionary = {
		"barrios": [
			{"k": "villa crespo", "n": "Villa Crespo", "sn": 87, "alt_sc": 93, "alq": "$1.2M–$2.5M", "cnt": 31, "alt_cat": "DARK_KITCHEN"},
			{"k": "palermo", "n": "Palermo", "sn": 77, "alt_sc": 90, "alq": "$1.3M–$4.5M+", "cnt": 23, "alt_cat": "CAFE_SIN_4V"},
			{"k": "belgrano", "n": "Belgrano", "sn": 75, "alt_sc": 88, "alq": "$1.3M–$3.8M", "cnt": 16, "alt_cat": "CAFE_SIN_4V"},
			{"k": "almagro", "n": "Almagro", "sn": 82, "alt_sc": 94, "alq": "$950k–$2.2M", "cnt": 2, "alt_cat": "DARK_KITCHEN"},
		],
		"modelos": {
			"DARK_KITCHEN": {"short": "Dark Kitchen", "label": "Dark Kitchen Multi-Marca"},
			"CAFE_SIN_4V": {"short": "Café sin 4v", "label": "Café de especialidad / Bakery"},
		}
	}
	
	var res: Dictionary = ProjectCompareServiceScript.compare_barrios(data, ["villa crespo", "palermo", "belgrano"], 6)
	_check(res.get("ok", false), "ok=true")
	_check(res.get("kind") == "barrios", "kind=barrios")
	_check(res.get("best_key") == "villa crespo", "best_key=villa crespo")
	_check(res.get("best_score") == 87, "best_score=87")
	_check(res.get("rows").size() == 3, "3 rows returned")
	
	var rows: Array = res.get("rows", [])
	_check(String(rows[0].get("name")) == "Villa Crespo", "row 0: Villa Crespo")
	_check(int(rows[0].get("score")) == 87, "row 0 score=87")
	_check(int(rows[0].get("rank")) == 1, "row 0 rank=1")
	_check(int(rows[0].get("delta_vs_best")) == 0, "row 0 delta=0")
	_check(String(rows[0].get("model_short")) == "Dark Kitchen", "row 0 model_short")
	
	_check(String(rows[1].get("name")) == "Palermo", "row 1: Palermo (score 77)")
	_check(int(rows[1].get("score")) == 77, "row 1 score=77")
	_check(int(rows[1].get("rank")) == 2, "row 1 rank=2")
	_check(int(rows[1].get("delta_vs_best")) == -10, "row 1 delta=-10")
	
	_check(String(rows[2].get("name")) == "Belgrano", "row 2: Belgrano (score 75)")
	_check(int(rows[2].get("delta_vs_best")) == -12, "row 2 delta=-12")
	
	# Test with unknown barrios
	var res2: Dictionary = ProjectCompareServiceScript.compare_barrios(data, ["villa crespo", "noexiste", "palermo"], 6)
	_check(res2.get("ok", false), "ok with unknown")
	_check("noexiste" in res2.get("unknown", []), "unknown includes noexiste")
	_check(res2.get("rows").size() == 2, "2 valid rows")


# --- Real CABA data test ---
func test_compare_barrios_real_caba() -> void:
	print("\n--- test_compare_barrios_real_caba ---")
	var store: RefCounted = SpatialProjectStoreScript.new()
	var load_res: Dictionary = store.call("load_project", "caba-locales")
	if not bool(load_res.get("ok", false)):
		print("  ⚠ Skipping real CABA test: project not loaded")
		return
	var project: Dictionary = load_res.get("project", {}) as Dictionary
	var data_sources: Dictionary = store.call("load_project_data", project)
	if not data_sources.has("barrios"):
		print("  ⚠ Skipping: barrios data not extracted")
		return
	var data: Dictionary = data_sources["barrios"] as Dictionary
	
	var res: Dictionary = ProjectCompareServiceScript.compare_barrios(data, ["villa crespo", "belgrano", "palermo"], 6)
	_check(res.get("ok", false), "real data: ok")
	_check(res.get("best_key") == "villa crespo", "real: best_key=villa crespo")
	_check(res.get("best_score") == 87, "real: best_score=87")
	_check(res.get("rows").size() == 3, "real: 3 rows")
	
	var rows: Array = res.get("rows", [])
	# Order by score DESC: Villa Crespo (87), Palermo (77), Belgrano (75)
	_check(String(rows[0].get("name")) == "Villa Crespo", "real: row 0 Villa Crespo")
	_check(int(rows[0].get("score")) == 87, "real: score 87")
	_check(int(rows[0].get("alt_score")) == 93, "real: alt_score 93")
	_check(int(rows[0].get("locales")) == 31, "real: locales 31")
	_check(String(rows[0].get("model_short")) == "Dark Kitchen", "real: model_short Dark Kitchen")
	
	_check(String(rows[1].get("name")) == "Palermo", "real: row 1 Palermo (score 77)")
	_check(int(rows[1].get("score")) == 77, "real: Palermo score 77")
	_check(int(rows[1].get("alt_score")) == 90, "real: Palermo alt 90")
	
	_check(String(rows[2].get("name")) == "Belgrano", "real: row 2 Belgrano (score 75)")
	_check(int(rows[2].get("score")) == 75, "real: Belgrano score 75")
	_check(int(rows[2].get("alt_score")) == 88, "real: Belgrano alt 88")
	
	# Check deltas
	_check(int(rows[1].get("delta_vs_best")) == -10, "Palermo delta -10")
	_check(int(rows[2].get("delta_vs_best")) == -12, "Belgrano delta -12")
	
	# Check ranks
	_check(int(rows[0].get("rank")) == 1, "rank 1")
	_check(int(rows[1].get("rank")) == 2, "rank 2")
	_check(int(rows[2].get("rank")) == 3, "rank 3")


# --- Synthetic locales test ---
func test_compare_locals_synthetic() -> void:
	print("\n--- test_compare_locals_synthetic ---")
	var locals: Array = [
		{"id": "cdp-1100", "shortName": "CdP 1100", "barrio": "Belgrano", "rent": 1800000},
		{"id": "cdp-3756", "shortName": "CdP 3756", "barrio": "Villa Crespo", "rent": 1900000},
		{"id": "cdp-2000", "shortName": "CdP 2000", "barrio": "Palermo", "rent": 2500000},
	]
	
	var res: Dictionary = ProjectCompareServiceScript.compare_locals({}, locals, 6)
	_check(res.get("ok", false), "ok")
	_check(res.get("kind") == "locales", "kind=locales")
	_check(res.get("best_id") == "cdp-1100", "best_id=cdp-1100 (lowest price)")
	_check(res.get("rows").size() == 3, "3 rows")
	
	var rows: Array = res.get("rows", [])
	_check(int(rows[0].get("price")) == 1800000, "row 0 price 1.8M")
	_check(int(rows[0].get("rank")) == 1, "row 0 rank 1")
	_check(int(rows[1].get("price")) == 1900000, "row 1 price 1.9M")
	_check(int(rows[2].get("price")) == 2500000, "row 2 price 2.5M")
	
	# Test parse_price
	_check(ProjectCompareServiceScript.parse_price("$1.9M/mes") == 1900000, "parse $1.9M/mes")
	_check(ProjectCompareServiceScript.parse_price("1.200.000") == 1200000, "parse 1.200.000")
	_check(ProjectCompareServiceScript.parse_price("$ 1,200,000") == 1200000, "parse $ 1,200,000")
	_check(ProjectCompareServiceScript.parse_price("1.5k") == 1500, "parse 1.5k")
	_check(ProjectCompareServiceScript.parse_price("") == 0, "parse empty = 0")
	
	# Test with string prices
	var locals_str: Array = [
		{"id": "a", "title": "A", "rent": "$1.9M/mes"},
		{"id": "b", "title": "B", "rent": "1.200.000"},
	]
	var res2: Dictionary = ProjectCompareServiceScript.compare_locals({}, locals_str, 6)
	_check(res2.get("ok", false), "string prices ok")
	_check(int(res2.get("rows")[0].get("price")) == 1200000, "string parse 1.2M")
	_check(int(res2.get("rows")[1].get("price")) == 1900000, "string parse 1.9M")
	
	# Test without prices (sort by name)
	var locals_no_price: Array = [
		{"id": "c", "title": "Charlie"},
		{"id": "a", "title": "Alpha"},
		{"id": "b", "title": "Bravo"},
	]
	var res3: Dictionary = ProjectCompareServiceScript.compare_locals({}, locals_no_price, 6)
	_check(res3.get("ok", false), "no price ok")
	_check(String(res3.get("rows")[0].get("name")) == "Alpha", "sort by name: Alpha first")


# --- Real locales20 test ---
func test_compare_locals_real_caba() -> void:
	print("\n--- test_compare_locals_real_caba ---")
	var store: RefCounted = SpatialProjectStoreScript.new()
	var load_res: Dictionary = store.call("load_project", "caba-locales")
	if not bool(load_res.get("ok", false)):
		print("  ⚠ Skipping: project not loaded")
		return
	var project: Dictionary = load_res.get("project", {}) as Dictionary
	var data_sources: Dictionary = store.call("load_project_data", project)
	if not data_sources.has("barrios"):
		print("  ⚠ Skipping: barrios data missing")
		return
	var data: Dictionary = data_sources["barrios"] as Dictionary
	
	var locales_json: String = store.call("read_asset_text", "caba-locales", "assets/locales20.json")
	if locales_json.is_empty():
		print("  ⚠ Skipping: locales20.json not found")
		return
	var locals_data: Variant = JSON.parse_string(locales_json)
	if not (locals_data is Array):
		print("  ⚠ Skipping: locales20.json not array")
		return
	var locals: Array = locals_data as Array
	
	var test_ids: Array = ["cdp-1100", "cdp-3756", "cdp-2000"]
	var filtered: Array = []
	for loc_v in locals:
		if loc_v is Dictionary:
			var loc: Dictionary = loc_v as Dictionary
			if String(loc.get("id", "")) in test_ids:
				filtered.append(loc)
	
	if filtered.size() < 3:
		print("  ⚠ Only %d of 3 test locales found, using available" % filtered.size())
	
	var res: Dictionary = ProjectCompareServiceScript.compare_locals(data, filtered, 6)
	_check(res.get("ok", false), "real locales ok")
	_check(res.get("rows").size() > 0, "has rows")
	
	var rows: Array = res.get("rows", [])
	for r in rows:
		var price: int = int(r.get("price", 0))
		if price > 0:
			_check(price >= 300000 and price <= 5000000, "price %d in reasonable range" % price)
	
	print("  best_id: %s" % res.get("best_id", ""))


# --- Unified compare() test ---
func test_compare_unified() -> void:
	print("\n--- test_compare_unified ---")
	var data: Dictionary = {
		"barrios": [
			{"k": "villa crespo", "n": "Villa Crespo", "sn": 87, "alt_sc": 93, "alq": "$1.2M–$2.5M", "cnt": 31},
			{"k": "palermo", "n": "Palermo", "sn": 77, "alt_sc": 90, "alq": "$1.3M–$4.5M+", "cnt": 23},
		],
		"locales": [
			{"id": "cdp-1100", "title": "CdP 1100", "rent": 1800000},
			{"id": "cdp-3756", "title": "CdP 3756", "rent": 1900000},
		]
	}
	
	# Both barrios and locals - pass locale IDs as strings, should resolve from data
	var res: Dictionary = ProjectCompareServiceScript.compare(data, {"barrios": ["villa crespo", "palermo"], "locals": ["cdp-1100", "cdp-3756"]})
	_check(res.get("ok", false), "mixed ok")
	_check(res.get("kind") == "mixed", "kind=mixed")
	_check(res.has("barrios"), "has barrios")
	_check(res.has("locales"), "has locales")
	_check(res.get("barrios").get("best_key") == "villa crespo", "barrios best_key")
	_check(res.get("locales").get("best_id") == "cdp-1100", "locales best_id")
	
	# Only barrios as comma string - best_key is in barrios sub-object
	var res2: Dictionary = ProjectCompareServiceScript.compare(data, {"barrios": "villa crespo, palermo"})
	_check(res2.get("ok", false), "barrios only ok")
	_check(res2.get("kind") == "barrios", "kind=barrios")
	_check(res2.get("barrios").get("best_key") == "villa crespo", "barrios best_key")
	
	# Only locals as comma string - best_id is in locales sub-object
	var res3: Dictionary = ProjectCompareServiceScript.compare(data, {"locals": "cdp-1100, cdp-3756"})
	_check(res3.get("ok", false), "locals only ok")
	_check(res3.get("kind") == "locales", "kind=locales")
	_check(res3.get("locales").get("best_id") == "cdp-1100", "locales best_id")
	
	# max_items clamp to 10
	var res4: Dictionary = ProjectCompareServiceScript.compare(data, {"barrios": ["villa crespo", "palermo"], "max_items": 20})
	_check(res4.get("barrios").get("rows").size() == 2, "max_items clamped to 10 but only 2 available")
	
	# max_items 0 clamped to 1 -> returns 1 row
	var res5: Dictionary = ProjectCompareServiceScript.compare(data, {"barrios": ["villa crespo", "palermo"], "max_items": 0})
	_check(res5.get("barrios").get("rows").size() == 1, "max_items 0 clamped to 1 returns 1 row")
	
	# no_valid_targets
	var res6: Dictionary = ProjectCompareServiceScript.compare(data, {})
	_check(not res6.get("ok", true), "empty args -> ok=false")
	_check(res6.get("error") == "no_valid_targets", "error=no_valid_targets")


# --- Formatter tests ---
func test_formatters() -> void:
	print("\n--- test_formatters ---")
	var data: Dictionary = {
		"barrios": [
			{"k": "villa crespo", "n": "Villa Crespo", "sn": 87, "alt_sc": 93, "alq": "$1.2M–$2.5M", "cnt": 31},
			{"k": "palermo", "n": "Palermo", "sn": 77, "alt_sc": 90, "alq": "$1.3M–$4.5M+", "cnt": 23},
		],
		"locales": [
			{"id": "cdp-1100", "title": "CdP 1100", "rent": 1800000},
			{"id": "cdp-3756", "title": "CdP 3756", "rent": 1900000},
		]
	}
	
	# Both barrios and locales - pass locale IDs as strings
	var res: Dictionary = ProjectCompareServiceScript.compare(data, {"barrios": ["villa crespo", "palermo"], "locals": ["cdp-1100"]})
	var summary: String = ProjectCompareServiceScript.format_summary(res)
	print("  summary: %s" % summary)
	_check(summary.length() <= 240, "summary <= 240 chars")
	_check("Villa Crespo" in summary, "summary contains Villa Crespo")
	_check("87" in summary, "summary contains score")
	_check("CdP 1100" in summary, "summary contains locale")
	
	var ctx: String = ProjectCompareServiceScript.format_context_line(res)
	print("  context: %s" % ctx)
	_check("barrios:" in ctx, "context has barrios")
	_check("Villa Crespo(87)" in ctx, "context has score")
	_check("locales:" in ctx, "context has locales")
	_check("$1.8M" in ctx, "context has price")
	
	# Error case
	var err_res: Dictionary = {"ok": false, "error": "test"}
	var err_summary: String = ProjectCompareServiceScript.format_summary(err_res)
	_check("Sin resultados" in err_summary, "error summary")
	var err_ctx: String = ProjectCompareServiceScript.format_context_line(err_res)
	_check("no results" in err_ctx, "error context")


# --- Edge cases ---
func test_edge_cases() -> void:
	print("\n--- test_edge_cases ---")
	var data: Dictionary = {"barrios": []}
	
	# Empty barrios array
	var res: Dictionary = ProjectCompareServiceScript.compare_barrios(data, ["villa crespo"])
	_check(not res.get("ok", true), "empty data -> ok=false")
	_check(res.get("error") == "no_valid_barrios", "error=no_valid_barrios")
	
	# Empty locales passed directly (not from data) - falls back to data, then returns no_valid_locales
	var res2: Dictionary = ProjectCompareServiceScript.compare_locals({}, [])
	_check(not res2.get("ok", true), "empty locales -> ok=false")
	_check(res2.get("error") == "no_valid_locales", "error=no_valid_locales")
	
	# Unknown barrios
	var data3: Dictionary = {"barrios": [{"k": "palermo", "n": "Palermo", "sn": 77}]}
	var res3: Dictionary = ProjectCompareServiceScript.compare_barrios(data3, ["villa crespo", "belgrano"])
	_check(not res3.get("ok", true), "all unknown -> ok=false")
	_check("villa crespo" in res3.get("unknown", []), "unknown tracked")
	_check("belgrano" in res3.get("unknown", []), "unknown tracked 2")
	
	# Case-insensitive + fold_text matching (dedupes)
	var res4: Dictionary = ProjectCompareServiceScript.compare_barrios(data3, ["PALERMO", "Palermo", "palermo"])
	_check(res4.get("ok", false), "case variants ok")
	_check(res4.get("rows").size() == 1, "deduped to 1")
	
	# Test with accents
	var data5: Dictionary = {"barrios": [{"k": "villa crespo", "n": "Villa Crespo", "sn": 87}]}
	var res5: Dictionary = ProjectCompareServiceScript.compare_barrios(data5, ["Villa Crespo", "villa crespo", "VILLA CRESPO"])
	_check(res5.get("ok", false), "fold_text matching works")
	_check(res5.get("rows").size() == 1, "deduped")
	
	# Test compare_locals with string IDs that don't exist in data
	var res6: Dictionary = ProjectCompareServiceScript.compare_locals({}, ["nonexistent"])
	_check(not res6.get("ok", true), "unknown locale IDs -> ok=false")
	_check(res6.get("error") == "no_valid_locales", "error=no_valid_locales")


func _ready() -> void:
	pass