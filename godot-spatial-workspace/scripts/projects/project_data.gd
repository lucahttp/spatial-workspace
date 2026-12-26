class_name SpatialProjectData
extends RefCounted
## Pure helpers shared by the native CABA project surfaces: SVG polygon parsing,
## score/rent/density color ramps, text folding and ranking.

static func parse_svg_polygon(d: String) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	if d.strip_edges().is_empty():
		return pts
	var re := RegEx.new()
	re.compile("-?\\d+(?:\\.\\d+)?|[MLZmlz]")
	var matches: Array = re.search_all(d)
	var has_x: bool = false
	var pending_x: float = 0.0
	for m_v in matches:
		var m: RegExMatch = m_v as RegExMatch
		var tok: String = m.get_string()
		if tok == "M" or tok == "L" or tok == "m" or tok == "l":
			continue
		if tok == "Z" or tok == "z":
			has_x = false
			continue
		var v: float = float(tok)
		if has_x:
			pts.append(Vector2(pending_x, v))
			has_x = false
		else:
			pending_x = v
			has_x = true
	if pts.size() >= 2 and pts[0].distance_to(pts[pts.size() - 1]) < 0.001:
		pts.remove_at(pts.size() - 1)
	return pts


static func fold_text(text: String) -> String:
	var s: String = text.to_lower()
	var out: String = ""
	for i in range(s.length()):
		var ch: String = s[i]
		match ch:
			"á", "à", "ä", "â", "ã":
				out += "a"
			"é", "è", "ë", "ê":
				out += "e"
			"í", "ì", "ï", "î":
				out += "i"
			"ó", "ò", "ö", "ô", "õ":
				out += "o"
			"ú", "ù", "ü", "û":
				out += "u"
			"ñ":
				out += "n"
			"ç":
				out += "c"
			_:
				out += ch
	return out


static func score_color(sn: float) -> Color:
	if sn >= 82.0:
		return Color.from_string("#15803d", Color.WHITE)
	if sn >= 75.0:
		return Color.from_string("#22c55e", Color.WHITE)
	if sn >= 68.0:
		return Color.from_string("#eab308", Color.WHITE)
	if sn >= 60.0:
		return Color.from_string("#f97316", Color.WHITE)
	return Color.from_string("#94a3b8", Color.WHITE)


static func rent_color(level: int) -> Color:
	match level:
		1:
			return Color.from_string("#22c55e", Color.WHITE)
		2:
			return Color.from_string("#84cc16", Color.WHITE)
		3:
			return Color.from_string("#f59e0b", Color.WHITE)
		4:
			return Color.from_string("#ef4444", Color.WHITE)
	return Color.from_string("#94a3b8", Color.WHITE)


static func density_color(dens: float) -> Color:
	if dens >= 28000.0:
		return Color.from_string("#991b1b", Color.WHITE)
	if dens >= 20000.0:
		return Color.from_string("#dc2626", Color.WHITE)
	if dens >= 15000.0:
		return Color.from_string("#f59e0b", Color.WHITE)
	if dens >= 11000.0:
		return Color.from_string("#60a5fa", Color.WHITE)
	return Color.from_string("#94a3b8", Color.WHITE)


static func barrios_array(data: Dictionary) -> Array:
	var v: Variant = data.get("barrios", [])
	if v is Array:
		return v as Array
	return []


static func models_dict(data: Dictionary) -> Dictionary:
	var v: Variant = data.get("modelos", {})
	if v is Dictionary:
		return v as Dictionary
	return {}


static func model_for_barrio(data: Dictionary, barrio: Dictionary) -> Dictionary:
	var models: Dictionary = models_dict(data)
	var cat: String = String(barrio.get("alt_cat", ""))
	var mv: Variant = models.get(cat, {})
	if mv is Dictionary:
		return mv as Dictionary
	return {}


static func find_barrio(data: Dictionary, key: String) -> Dictionary:
	var needle: String = key.strip_edges().to_lower()
	if needle.is_empty():
		return {}
	for b_v in barrios_array(data):
		if b_v is Dictionary:
			var b: Dictionary = b_v as Dictionary
			if String(b.get("k", "")).to_lower() == needle:
				return b
	return {}


static func sort_barrios_by_score(data: Dictionary) -> Array:
	var arr: Array = barrios_array(data).duplicate()
	arr.sort_custom(func(a: Variant, b: Variant) -> bool:
		var sa: int = int((a as Dictionary).get("sn", 0))
		var sb: int = int((b as Dictionary).get("sn", 0))
		if sa == sb:
			return String((a as Dictionary).get("n", "")) < String((b as Dictionary).get("n", ""))
		return sa > sb
	)
	return arr


static func barrio_fill_color(data: Dictionary, barrio: Dictionary, mode: String) -> Color:
	match mode:
		"alt":
			var m: Dictionary = model_for_barrio(data, barrio)
			return Color.from_string(String(m.get("color", "#94a3b8")), Color.from_string("#94a3b8", Color.WHITE))
		"alq":
			return rent_color(int(barrio.get("alq_lvl", 0)))
		"dens":
			return density_color(float(barrio.get("dens", 0.0)))
		_:
			return score_color(float(barrio.get("sn", 0.0)))


static func legend_entries(data: Dictionary, mode: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	match mode:
		"alt":
			var models: Dictionary = models_dict(data)
			for mk in models.keys():
				var mv: Variant = models[mk]
				if mv is Dictionary:
					var m: Dictionary = mv as Dictionary
					out.append({
						"color": Color.from_string(String(m.get("color", "#94a3b8")), Color.WHITE),
						"label": String(m.get("short", m.get("label", String(mk)))),
					})
		"alq":
			out = [
				{"color": Color.from_string("#22c55e", Color.WHITE), "label": "$ Bajo"},
				{"color": Color.from_string("#84cc16", Color.WHITE), "label": "$$ Medio-bajo"},
				{"color": Color.from_string("#f59e0b", Color.WHITE), "label": "$$$ Medio-alto"},
				{"color": Color.from_string("#ef4444", Color.WHITE), "label": "$$$$ Alto/USD"},
			]
		"dens":
			out = [
				{"color": Color.from_string("#991b1b", Color.WHITE), "label": "28k+"},
				{"color": Color.from_string("#dc2626", Color.WHITE), "label": "20–28k"},
				{"color": Color.from_string("#f59e0b", Color.WHITE), "label": "15–20k"},
				{"color": Color.from_string("#60a5fa", Color.WHITE), "label": "11–15k"},
				{"color": Color.from_string("#94a3b8", Color.WHITE), "label": "<11k"},
			]
		_:
			out = [
				{"color": Color.from_string("#15803d", Color.WHITE), "label": "82+ Top"},
				{"color": Color.from_string("#22c55e", Color.WHITE), "label": "75–81"},
				{"color": Color.from_string("#eab308", Color.WHITE), "label": "68–74"},
				{"color": Color.from_string("#f97316", Color.WHITE), "label": "60–67"},
				{"color": Color.from_string("#94a3b8", Color.WHITE), "label": "<60"},
			]
	return out


static func vec3_from_array(arr: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if arr is Array and (arr as Array).size() >= 3:
		var a: Array = arr as Array
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func array_from_vec3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func stats(data: Dictionary) -> Dictionary:
	var sv: Variant = data.get("stats", {})
	if sv is Dictionary:
		return sv as Dictionary
	return {}


static func total_locales(data: Dictionary) -> int:
	var kept: int = int(stats(data).get("kept", 0))
	if kept > 0:
		return kept
	var total: int = 0
	for b_v in barrios_array(data):
		if b_v is Dictionary:
			total += int((b_v as Dictionary).get("cnt", 0))
	return total
