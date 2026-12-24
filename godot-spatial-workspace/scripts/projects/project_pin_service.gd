class_name ProjectPinService
extends RefCounted
## Pure static helpers for validating, creating and formatting project pins.
## No state, no I/O; suitable for headless tests and runtime use.

const ProjectDataScript := preload("res://scripts/projects/project_data.gd")

const CABA_LAT_MIN: float = -34.75
const CABA_LAT_MAX: float = -34.50
const CABA_LON_MIN: float = -58.60
const CABA_LON_MAX: float = -58.30
const SLUG_CHARS: String = "abcdefghijklmnopqrstuvwxyz0123456789"

static func _slugify(text: String) -> String:
	var s: String = ProjectDataScript.fold_text(text)
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s[i]
		if SLUG_CHARS.contains(ch):
			out += ch
		elif ch in [" ", "-", "_", "."]:
			out += "-"
	var re := RegEx.new()
	re.compile("-+")
	out = re.sub(out, "-", true)
	while out.begins_with("-"):
		out = out.substr(1)
	while out.ends_with("-"):
		out = out.substr(0, out.length() - 1)
	if out.is_empty():
		out = "pin"
	return out

static func validate_pin(pin: Dictionary, bounds: Dictionary = {}) -> Dictionary:
	## Validate a pin dictionary.
	## Returns {ok: bool, error?: String, pin?: Dictionary} with normalized pin if ok.
	var lat_min: float = float(bounds.get("lat_min", CABA_LAT_MIN))
	var lat_max: float = float(bounds.get("lat_max", CABA_LAT_MAX))
	var lon_min: float = float(bounds.get("lon_min", CABA_LON_MIN))
	var lon_max: float = float(bounds.get("lon_max", CABA_LON_MAX))

	if not pin.has("lat") or not pin.has("lon"):
		return {"ok": false, "error": "Missing lat/lon"}
	var lat_v: Variant = pin["lat"]
	var lon_v: Variant = pin["lon"]
	if not (lat_v is float or lat_v is int) or not (lon_v is float or lon_v is int):
		return {"ok": false, "error": "lat/lon must be numeric"}
	var lat: float = float(lat_v)
	var lon: float = float(lon_v)
	if lat < lat_min or lat > lat_max:
		return {"ok": false, "error": "lat out of bounds (%.4f..%.4f)" % [lat_min, lat_max]}
	if lon < lon_min or lon > lon_max:
		return {"ok": false, "error": "lon out of bounds (%.4f..%.4f)" % [lon_min, lon_max]}

	if not pin.has("label") and not pin.has("title"):
		return {"ok": false, "error": "Missing label or title"}
	var label: String = String(pin.get("label", pin.get("title", ""))).strip_edges()
	if label.is_empty():
		return {"ok": false, "error": "label/title cannot be empty"}

	var normalized: Dictionary = pin.duplicate(true)
	normalized["lat"] = lat
	normalized["lon"] = lon
	normalized["label"] = label
	var raw_id: String = String(normalized.get("id", "")).strip_edges()
	normalized["id"] = "pin_%s" % _slugify(label) if raw_id.is_empty() else raw_id
	if not normalized.has("source"):
		normalized["source"] = "custom"
	if not normalized.has("barrio_key"):
		normalized["barrio_key"] = ""
	if not normalized.has("local_id"):
		normalized["local_id"] = ""
	if not normalized.has("price"):
		normalized["price"] = 0
	if not normalized.has("url"):
		normalized["url"] = ""
	if not normalized.has("color"):
		normalized["color"] = Color(0.98, 0.75, 0.14, 1.0) # default gold

	return {"ok": true, "pin": normalized}

static func make_pin(args: Dictionary, data: Dictionary = {}) -> Dictionary:
	## Build a normalized custom pin dictionary from minimal args.
	## args may contain: lat, lon, label/title, barrio_key, local_id, price, url, color, source.
	## If barrio_key is missing but lat/lon given, attempts simple barrio lookup via data.
	var pin: Dictionary = args.duplicate(true)
	if not pin.has("label") and pin.has("title"):
		pin["label"] = pin["title"]
	if not pin.has("id") or String(pin.get("id", "")).strip_edges().is_empty():
		var base: String = String(pin.get("label", pin.get("title", "pin")))
		pin["id"] = "pin_custom_%s" % _slugify(base)
	if not pin.has("source"):
		pin["source"] = "custom"
	if not pin.has("barrio_key") or String(pin.get("barrio_key", "")).strip_edges().is_empty():
		if pin.has("lat") and pin.has("lon"):
			pin["barrio_key"] = barrio_for_latlon(float(pin["lat"]), float(pin["lon"]), data)
	if not pin.has("local_id"):
		pin["local_id"] = ""
	if not pin.has("price"):
		pin["price"] = 0
	if not pin.has("url"):
		pin["url"] = ""
	if not pin.has("color"):
		pin["color"] = Color(0.98, 0.75, 0.14, 1.0)
	# Normalize numeric fields when the pin is valid; otherwise hand it back as-is
	# so the caller can surface the validation error.
	var res: Dictionary = validate_pin(pin)
	if bool(res.get("ok", false)):
		return res["pin"] as Dictionary
	return pin

static func barrio_for_latlon(lat: float, lon: float, data: Dictionary) -> String:
	## Best-effort barrio lookup for a lat/lon.
	## 1) GeoJSON polygon hit-test when `data.geojson` features exist.
	## 2) Nearest barrio centroid when barrios carry centroid lat/lon.
	## Returns the barrio key or "" when the data has no geo information.
	var pt: Vector2 = Vector2(lon, lat)
	var geo_v: Variant = data.get("geojson", {})
	if geo_v is Dictionary:
		var feats_v: Variant = (geo_v as Dictionary).get("features", [])
		if feats_v is Array:
			for f_v in (feats_v as Array):
				if not (f_v is Dictionary):
					continue
				var f: Dictionary = f_v as Dictionary
				var props_v: Variant = f.get("properties", {})
				var key: String = ""
				if props_v is Dictionary:
					key = String((props_v as Dictionary).get("key", "")).strip_edges().to_lower()
				if key.is_empty():
					continue
				if _feature_contains_lonlat(f, pt):
					return key
	var best_key: String = ""
	var best_dist: float = 0.02 # ~2 km; only a coarse fallback.
	var barrios_v: Variant = data.get("barrios", [])
	if barrios_v is Array:
		for b_v in (barrios_v as Array):
			if not (b_v is Dictionary):
				continue
			var b: Dictionary = b_v as Dictionary
			var has_centroid: bool = b.has("centroid_lat") and b.has("centroid_lon")
			var has_latlon: bool = b.has("lat") and b.has("lon")
			if not has_centroid and not has_latlon:
				continue
			var clat: float = float(b.get("centroid_lat", b.get("lat", 0.0)))
			var clon: float = float(b.get("centroid_lon", b.get("lon", 0.0)))
			var dist: float = Vector2(clat - lat, clon - lon).length()
			if dist < best_dist:
				best_dist = dist
				best_key = String(b.get("k", b.get("key", ""))).strip_edges().to_lower()
	return best_key

static func _feature_contains_lonlat(feature: Dictionary, pt_lonlat: Vector2) -> bool:
	var geom_v: Variant = feature.get("geometry", {})
	if not (geom_v is Dictionary):
		return false
	var geom: Dictionary = geom_v as Dictionary
	var gtype: String = String(geom.get("type", ""))
	var coords_v: Variant = geom.get("coordinates", [])
	if not (coords_v is Array):
		return false
	var coords: Array = coords_v as Array
	if gtype == "Polygon":
		return _polygon_contains_lonlat(coords, pt_lonlat)
	if gtype == "MultiPolygon":
		for poly_v in coords:
			if poly_v is Array and _polygon_contains_lonlat(poly_v as Array, pt_lonlat):
				return true
	return false

static func _polygon_contains_lonlat(rings: Array, pt: Vector2) -> bool:
	if rings.is_empty():
		return false
	var outer: Variant = rings[0]
	if not (outer is Array):
		return false
	var poly := PackedVector2Array()
	for c_v in (outer as Array):
		if c_v is Array and (c_v as Array).size() >= 2:
			poly.append(Vector2(float((c_v as Array)[0]), float((c_v as Array)[1])))
	if poly.size() < 3:
		return false
	return Geometry2D.is_point_in_polygon(pt, poly)

static func make_source_node(pin: Dictionary) -> Dictionary:
	## Create an Idea Map source node dict linking to this pin.
	## {id: "n_" + pin.id, label: ..., subtitle: "Pin · <barrio/precio>", color, targets: [pin.id]}
	var pid: String = String(pin.get("id", ""))
	var barrio: String = String(pin.get("barrio_key", "")).strip_edges()
	var price: int = int(pin.get("price", 0))
	var subtitle_parts: Array[String] = ["Pin"]
	if not barrio.is_empty():
		subtitle_parts.append(barrio.capitalize())
	if price > 0:
		subtitle_parts.append("$%d" % price)
	var node: Dictionary = {
		"id": "n_%s" % pid,
		"label": String(pin.get("label", pid)),
		"subtitle": " · ".join(subtitle_parts),
		"color": pin.get("color", Color(0.98, 0.75, 0.14, 1.0)),
		"targets": [pid] if not pid.is_empty() else [],
	}
	return node

static func merge_manifest_pins(existing: Array, pin: Dictionary) -> Array:
	## Add pin to array if no duplicate id; returns new array.
	var pid: String = String(pin.get("id", ""))
	if pid.is_empty():
		return existing.duplicate()
	for p_v in existing:
		if p_v is Dictionary and String(p_v.get("id", "")) == pid:
			return existing.duplicate()
	var out: Array = existing.duplicate()
	out.append(pin.duplicate(true))
	return out

static func remove_manifest_pin(existing: Array, pin_id: String) -> Array:
	## Remove pin by id; returns new array.
	var out: Array = []
	for p_v in existing:
		if p_v is Dictionary and String(p_v.get("id", "")) != pin_id:
			out.append(p_v.duplicate(true))
	return out

static func format_pin_summary(pin: Dictionary) -> String:
	## Human-readable one-liner for UI.
	var label: String = String(pin.get("label", "?"))
	var barrio: String = String(pin.get("barrio_key", "")).strip_edges()
	var price: int = int(pin.get("price", 0))
	var parts: Array[String] = [label]
	if not barrio.is_empty():
		parts.append(barrio.capitalize())
	if price > 0:
		parts.append("$%d" % price)
	return " · ".join(parts)