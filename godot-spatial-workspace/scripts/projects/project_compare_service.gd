class_name ProjectCompareService
extends RefCounted
## Pure helpers for comparing CABA barrios and locales.
## No I/O, no scene tree, no side effects. All methods static.

const MAX_ITEMS_DEFAULT = 6
const MAX_ITEMS_MIN = 1
const MAX_ITEMS_MAX = 10

static func compare_barrios(data: Dictionary, keys: Array, max_items: int = MAX_ITEMS_DEFAULT) -> Dictionary:
	"""Compare up to max_items barrios by their score (sn)."""
	if not (keys is Array):
		return {"ok": false, "error": "barrio_keys_must_be_array"}
	
	var max_n: int = clamp(max_items, MAX_ITEMS_MIN, MAX_ITEMS_MAX)
	var rows: Array[Dictionary] = []
	var unknown: Array[String] = []
	var seen_keys: Dictionary = {}
	
	for k in keys:
		if not (k is String):
			continue
		var folded: String = SpatialProjectData.fold_text(k)
		var barrio: Dictionary = SpatialProjectData.find_barrio(data, folded)
		if barrio.is_empty():
			unknown.append(k)
			continue
		var barrio_key: String = String(barrio.get("k", "")).strip_edges()
		if seen_keys.has(barrio_key):
			continue
		seen_keys[barrio_key] = true
		
		var score: int = int(barrio.get("sn", 0))
		var alt_score: int = int(barrio.get("alt_sc", 0))
		var rent_str: String = String(barrio.get("alq", ""))
		var locales_count: int = int(barrio.get("cnt", 0))
		var model: Dictionary = SpatialProjectData.model_for_barrio(data, barrio)
		var model_short: String = String(model.get("short", ""))
		var model_label: String = String(model.get("label", ""))
		
		rows.append({
			"key": barrio_key,
			"name": String(barrio.get("n", "")).strip_edges(),
			"score": score,
			"alt_score": alt_score,
			"rent": rent_str,
			"locales": locales_count,
			"model_short": model_short,
			"model_label": model_label,
		})
	
	if rows.is_empty():
		return {"ok": false, "error": "no_valid_barrios", "unknown": unknown}
	
	rows.sort_custom(func(a: Variant, b: Variant) -> bool:
		var sa: int = int((a as Dictionary).get("score", 0))
		var sb: int = int((b as Dictionary).get("score", 0))
		if sa == sb:
			return String((a as Dictionary).get("name", "")) < String((b as Dictionary).get("name", ""))
		return sa > sb
	)
	
	var best: Dictionary = rows[0]
	var best_score: int = int(best.get("score", 0))
	var best_key: String = String(best.get("key", ""))
	
	for i in range(rows.size()):
		var r: Dictionary = rows[i]
		var s: int = int(r.get("score", 0))
		r["delta_vs_best"] = s - best_score
		r["rank"] = i + 1
	
	if rows.size() > max_n:
		rows.resize(max_n)
	
	return {
		"ok": true,
		"kind": "barrios",
		"rows": rows,
		"best_key": best_key,
		"best_score": best_score,
		"unknown": unknown,
	}


static func parse_price(price_str: String) -> int:
	"""Parse a price string like '$1.9M/mes', '1.200.000', '$ 1,200,000', '1.5k' to integer (pesos)."""
	if price_str.is_empty():
		return 0
	var s: String = price_str.strip_edges()
	s = s.replace("$", "").replace("US$", "").replace("USD", "")
	
	# Handle M/m (millions) and k/K (thousands) as suffixes on the number
	# Use regex to find number with optional decimal + suffix
	var re := RegEx.new()
	re.compile(r"([\d.,]+)\s*([MmKk])")
	var match := re.search(s)
	if match:
		var num_str: String = match.get_string(1)
		var suffix: String = match.get_string(2).to_lower()
		# Parse as float to handle decimals like "1.9"
		var base: float = float(num_str.replace(",", ""))
		match suffix:
			"m":
				return int(base * 1000000)
			"k":
				return int(base * 1000)
	
	# Fallback: strip common words and parse as integer
	s = s.replace("/mes", "").replace("/MES", "").replace("/Mes", "")
	s = s.replace("mes", "").replace("MES", "").replace("Mes", "")
	s = s.replace(".", "").replace(",", "").replace(" ", "")
	var num: int = int(s)
	return num


static func _resolve_locals_from_ids(data: Dictionary, ids: Array) -> Array:
	"""Resolve an array of locale ID strings to full locale objects from data."""
	var data_locals_v: Variant = data.get("locales", data.get("locals", []))
	if not (data_locals_v is Array):
		return []
	var data_locals: Array = data_locals_v as Array
	var by_id: Dictionary = {}
	for loc_v in data_locals:
		if loc_v is Dictionary:
			var loc: Dictionary = loc_v as Dictionary
			var id_val: String = String(loc.get("id", loc.get("shortName", "")))
			if not id_val.is_empty():
				by_id[id_val] = loc
	
	var resolved: Array = []
	for id_str in ids:
		if by_id.has(id_str):
			resolved.append(by_id[id_str])
	return resolved


static func compare_locals(data: Dictionary, locals: Array, max_items: int = MAX_ITEMS_DEFAULT) -> Dictionary:
	"""Compare locales by price (rent/total) or name if price unavailable.
	   If `locals` is an array of strings (IDs), resolves them from data["locales"]/data["locals"]. """
	
	# If locals is array of strings (IDs), resolve from data
	if locals.size() > 0 and locals[0] is String:
		var resolved: Array = _resolve_locals_from_ids(data, locals)
		if resolved.size() > 0:
			locals = resolved
	
	if not (locals is Array) or locals.is_empty():
		var data_locals_v: Variant = data.get("locales", data.get("locals", []))
		if data_locals_v is Array:
			locals = data_locals_v as Array
		else:
			return {"ok": false, "error": "no_locales_provided"}
	
	var max_n: int = clamp(max_items, MAX_ITEMS_MIN, MAX_ITEMS_MAX)
	var rows: Array[Dictionary] = []
	var unknown: Array[String] = []
	
	for loc_v in locals:
		if not (loc_v is Dictionary):
			continue
		var loc: Dictionary = loc_v as Dictionary
		var id_val: String = String(loc.get("id", loc.get("shortName", loc.get("title", ""))))
		if id_val.is_empty():
			id_val = String(loc.get("address", "unknown"))
		var name: String = String(loc.get("title", loc.get("name", loc.get("label", loc.get("shortName", "")))))
		if name.is_empty():
			name = id_val
		var barrio_key: String = String(loc.get("barrio_key", loc.get("barrio", "")))
		var price: int = 0
		if loc.has("rent") and loc["rent"] is int:
			price = int(loc["rent"])
		elif loc.has("total") and loc["total"] is int:
			price = int(loc["total"])
		elif loc.has("price") and loc["price"] is int:
			price = int(loc["price"])
		elif loc.has("rent") and loc["rent"] is String:
			price = parse_price(String(loc["rent"]))
		elif loc.has("total") and loc["total"] is String:
			price = parse_price(String(loc["total"]))
		elif loc.has("price") and loc["price"] is String:
			price = parse_price(String(loc["price"]))
		
		rows.append({
			"id": id_val,
			"name": name,
			"barrio": barrio_key,
			"price": price,
			"lat": loc.get("lat", loc.get("coords", [])[1] if (loc.get("coords", []) is Array and (loc.get("coords", []) as Array).size() >= 2) else null),
			"lon": loc.get("lon", loc.get("coords", [])[0] if (loc.get("coords", []) is Array and (loc.get("coords", []) as Array).size() >= 2) else null),
		})
	
	if rows.is_empty():
		return {"ok": false, "error": "no_valid_locales"}
	
	var have_prices: bool = false
	for r in rows:
		if int(r.get("price", 0)) > 0:
			have_prices = true
			break
	
	if have_prices:
		rows.sort_custom(func(a: Variant, b: Variant) -> bool:
			var pa: int = int((a as Dictionary).get("price", 0))
			var pb: int = int((b as Dictionary).get("price", 0))
			if pa == 0 and pb == 0:
				return String((a as Dictionary).get("name", "")) < String((b as Dictionary).get("name", ""))
			if pa == 0:
				return false
			if pb == 0:
				return true
			return pa < pb
		)
	else:
		rows.sort_custom(func(a: Variant, b: Variant) -> bool:
			return String((a as Dictionary).get("name", "")) < String((b as Dictionary).get("name", ""))
		)
	
	var best: Dictionary = rows[0]
	var best_id: String = String(best.get("id", ""))
	
	for i in range(rows.size()):
		rows[i]["rank"] = i + 1
	
	if rows.size() > max_n:
		rows.resize(max_n)
	
	return {
		"ok": true,
		"kind": "locales",
		"rows": rows,
		"best_id": best_id,
		"unknown": unknown,
	}


static func compare(data: Dictionary, args: Dictionary = {}) -> Dictionary:
	"""Unified compare: accepts barrio_keys/barrios (array or comma string) and local_ids/locals (array or string)."""
	var max_items: int = int(args.get("max_items", MAX_ITEMS_DEFAULT))
	max_items = clamp(max_items, MAX_ITEMS_MIN, MAX_ITEMS_MAX)
	
	var barrio_keys_raw: Variant = args.get("barrio_keys", args.get("barrios", []))
	var local_ids_raw: Variant = args.get("local_ids", args.get("locals", []))
	
	var barrio_keys: Array = []
	if barrio_keys_raw is String:
		for part in (barrio_keys_raw as String).split(","):
			var trimmed: String = part.strip_edges()
			if not trimmed.is_empty():
				barrio_keys.append(trimmed)
	elif barrio_keys_raw is Array:
		for v in barrio_keys_raw:
			if v is String:
				barrio_keys.append(v.strip_edges())
	
	var local_ids: Array = []
	if local_ids_raw is String:
		for part in (local_ids_raw as String).split(","):
			var trimmed: String = part.strip_edges()
			if not trimmed.is_empty():
				local_ids.append(trimmed)
	elif local_ids_raw is Array:
		for v in local_ids_raw:
			if v is String:
				local_ids.append(v.strip_edges())
	
	var have_barrios: bool = not barrio_keys.is_empty()
	var have_locals: bool = not local_ids.is_empty()
	
	if not have_barrios and not have_locals:
		return {"ok": false, "error": "no_valid_targets"}
	
	var out: Dictionary = {"ok": true}
	
	if have_barrios:
		var barrios_res: Dictionary = compare_barrios(data, barrio_keys, max_items)
		out["barrios"] = barrios_res
	
	if have_locals:
		var locals_res: Dictionary = compare_locals(data, local_ids, max_items)
		out["locales"] = locals_res
	
	if have_barrios and not have_locals:
		out["kind"] = "barrios"
	elif have_locals and not have_barrios:
		out["kind"] = "locales"
	else:
		out["kind"] = "mixed"
	
	return out


static func format_summary(result: Dictionary) -> String:
	"""Short Spanish summary (<= 240 chars) for status/toast/agent."""
	if not result.get("ok", false):
		return "Sin resultados válidos."
	
	var parts: Array[String] = []
	var kind: String = result.get("kind", "")
	
	if kind == "barrios" or result.has("barrios"):
		var b: Dictionary = result.get("barrios", result)
		var rows: Array = b.get("rows", [])
		if not rows.is_empty():
			var best: Dictionary = rows[0]
			var name: String = String(best.get("name", ""))
			var score: int = int(best.get("score", 0))
			var alt: int = int(best.get("alt_score", 0))
			parts.append("%s (score %d, alt %d)" % [name, score, alt])
	
	if kind == "locales" or result.has("locales"):
		var l: Dictionary = result.get("locales", result)
		var rows: Array = l.get("rows", [])
		if not rows.is_empty():
			var best: Dictionary = rows[0]
			var name: String = String(best.get("name", ""))
			var price: int = int(best.get("price", 0))
			if price > 0:
				parts.append("%s ($%s)" % [name, _fmt_price(price)])
			else:
				parts.append(name)
	
	var out: String = ", ".join(parts)
	if out.length() > 240:
		out = out.substr(0, 237) + "..."
	return out


static func format_context_line(result: Dictionary) -> String:
	"""Compact line for agent prompt context."""
	if not result.get("ok", false):
		return "compare: no results"
	
	var parts: Array[String] = []
	var kind: String = result.get("kind", "")
	
	if kind == "barrios" or result.has("barrios"):
		var b: Dictionary = result.get("barrios", result)
		var rows: Array = b.get("rows", [])
		if not rows.is_empty():
			var names: Array[String] = []
			for r in rows:
				names.append("%s(%d)" % [String(r.get("name", "")), int(r.get("score", 0))])
			parts.append("barrios: %s" % [", ".join(names)])
	
	if kind == "locales" or result.has("locales"):
		var l: Dictionary = result.get("locales", result)
		var rows: Array = l.get("rows", [])
		if not rows.is_empty():
			var names: Array[String] = []
			for r in rows:
				var p: int = int(r.get("price", 0))
				if p > 0:
					names.append("%s($%s)" % [String(r.get("name", "")), _fmt_price(p)])
				else:
					names.append(String(r.get("name", "")))
			parts.append("locales: %s" % [", ".join(names)])
	
	return "; ".join(parts)


static func _fmt_price(n: int) -> String:
	if n >= 1000000:
		return "%.1fM" % [float(n) / 1000000.0]
	elif n >= 1000:
		return "%.0fk" % [float(n) / 1000.0]
	return str(n)