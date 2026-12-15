class_name SpatialUiParser
extends RefCounted
## Tolerant parser for the `spatial-ui/v1` declarative generative UI schema.
##
## The LLM (GPT Live, T3 Code, OpenCode, Orca) answers with a fenced block:
##
##   ```spatial-ui
##   { "schema_version": 1, "container": "window", "root": { ... } }
##   ```
##
## Real answers are frequently imperfect: trailing commas, `//` comments, a
## UTF-8 BOM, or a JSON object that got cut off mid-flight. This class turns
## that noise into a normalized spec dictionary:
##
##   { "ok": bool, "spec": Dictionary, "error": String, "retry_prompt": String }
##
## Everything is static so the parser can be used from tools, tests and the
## orchestrator without instancing a node.

const SCHEMA_VERSION := 1

const CATALOG_PROMPT_SNIPPET := """
Spatial UI (schema_version=1) - Declarative generative UI for visionOS volumes/windows.
Spanish or English field names accepted. Always answer inside a ```spatial-ui``` block.

ROOT FIELDS:
- schema_version: int = 1
- part_id: string (unique; auto-generated when missing)
- container: "window" (2D Control) | "volume" (3D Node3D) | "ornament" | "web"
  - "volume" when: 3d / nodes / csg_group / node_graph_3d / bar_chart_3d /
    diorama_terrain / openscad / gltf_preview
  - "web" when: html / url
  - default: "window"
- mode: "spawn" (default) | "update"
- title: string
- bounds_m: Vector3 or [w, h, d] in meters (volumes)
- root: {type, children, ...} node tree
  - aliases: a bare "children" array wraps into "column"; "tree" also works;
    a top-level "type" is treated as the root node itself.

2D NODE TYPES (window):
- column, vbox: vertical container (gap: int)
- row, hbox: horizontal container (gap: int)
- grid: GridContainer (columns: int, default 2)
- card: PanelContainer (title, accent: "#rrggbb")
- tabs: [{label, children}, ...]
- scroll: ScrollContainer
- divider: HSeparator
- spacer: Control (width, height: int)
- text, markdown: Label/RichTextLabel (style: title|subtitle|body|caption|mono, value)
- badge, tag: pill Label (label, accent)
- stat, kpi: metric card (label, value, delta/trend)
- progress: ProgressBar (value: 0-1 or 0-100, label)
- bar_chart: Control drawing vertical bars (bars: [{label, value, color?}])
- radial_gauge: Control drawing an arc + centered value (value, min, max, label)
- table: GridContainer (columns: [name, ...], rows: [[cell, ...], ...])
- code_block: monospaced card (language, code/value)
- image_preview: TextureRect (url/path, caption)
- text_input, input: LineEdit (id, placeholder, value) - virtual keyboard disabled
- button: Button (label, style: primary|secondary|danger, action)
- chip_group: toggleable pills (id, options, selected, multi: bool)
- segmented: pill selector (id, options, selected, action)
- toggle, switch: CheckButton (id, label, value)
- slider: HSlider (id, label, min, max, step, value)
- stepper: - / value / + row (id, label, min, max, step, value)
- countdown, timer: live Timer (seconds, label, callback on completion)

3D NODE TYPES (volume):
- group, volume_root, column: Node3D container (pos: [x,y,z], rot_deg, scale, children)
- csg_group: CSGCombiner3D (operation: union|subtraction|intersection)
- box, sphere, cylinder, capsule, torus, plane: MeshInstance3D primitive, or a
  CSG*3D primitive when csg: true or when nested in a csg_group
- connector, arrow: from/to (node id or [x,y,z]); cylinder + cone arrowhead
- node_graph_3d: nodes: [{id, label, pos?, category?, color?, size?}],
  edges: [{from, to, label?}] - auto-arranged when pos is omitted
- bar_chart_3d: items: [{label, value, color?}] -> extruded BoxMesh columns
- callout_pin: clickable Area3D pin (id, label, description, pos)
- ui_attachment: SubViewport + SpatialUiRenderer2D quad (width_m, height_m, pos)
- diorama_terrain: map: {place, lat, lon, zoom?}
- gltf_preview: path/url -> RuntimeMeshLoader (.glb/.gltf/.stl/.obj)
- openscad: scad: string, sidecar_url -> RuntimeMeshLoader.request_openscad_compile

CALLBACK ACTIONS:
- action.type: "callback" | "workspace_action" | "patch_live_json" | "open_file" |
  "open_url" | "dismiss"
- action.event: string (event name)
- action.collectFrom: ["input_id", ...] (ids whose live values are collected)
"""


## Extracts every ```spatial-ui``` / ```kai-ui``` block from a raw answer.
## Falls back to the whole text when it already is a bare JSON object.
static func extract_fences(text: String) -> Array[String]:
	var results: Array[String] = []
	var current: String = ""
	var inside: bool = false

	var lines: PackedStringArray = text.split("\n")
	for line in lines:
		var trimmed: String = line.strip_edges()
		if inside:
			if trimmed == "```":
				inside = false
				results.append(current.strip_edges())
				current = ""
			else:
				if not current.is_empty():
					current += "\n"
				current += line
		else:
			if trimmed.begins_with("```spatial-ui") or trimmed.begins_with("```kai-ui"):
				inside = true
				current = ""

	if results.is_empty():
		var whole: String = text.strip_edges()
		if whole.length() >= 2 and whole.begins_with("{") and whole.ends_with("}"):
			results.append(whole)

	return results


## Cleans a raw LLM answer into something `JSON.parse_string` can digest.
##
## - strips a UTF-8 BOM
## - trims surrounding whitespace
## - removes `//` comments that live outside of string literals
## - removes trailing commas before `}` / `]`
## - re-balances brackets so a truncated answer often recovers
static func sanitize_json(raw: String) -> String:
	var s: String = raw
	if s.length() >= 3 and s.unicode_at(0) == 0xFEFF:
		s = s.substr(1)
	s = s.strip_edges()
	s = _strip_comments(s)
	s = _strip_trailing_commas(s)
	return _balance_brackets(s)


## Removes `//` line comments that are not inside a string literal.
static func _strip_comments(s: String) -> String:
	var out: String = ""
	var in_string: bool = false
	var escaped: bool = false
	var i: int = 0
	while i < s.length():
		var c: String = s.substr(i, 1)
		if in_string:
			out += c
			if escaped:
				escaped = false
			elif c == "\\":
				escaped = true
			elif c == "\"":
				in_string = false
			i += 1
			continue
		if c == "\"":
			in_string = true
			out += c
			i += 1
			continue
		if c == "/" and i + 1 < s.length() and s.substr(i + 1, 1) == "/":
			while i < s.length() and s.substr(i, 1) != "\n":
				i += 1
			continue
		out += c
		i += 1
	return out


## Removes commas that sit right before a closing brace or bracket.
static func _strip_trailing_commas(s: String) -> String:
	var out: String = ""
	var in_string: bool = false
	var escaped: bool = false
	var i: int = 0
	while i < s.length():
		var c: String = s.substr(i, 1)
		if in_string:
			out += c
			if escaped:
				escaped = false
			elif c == "\\":
				escaped = true
			elif c == "\"":
				in_string = false
			i += 1
			continue
		if c == "\"":
			in_string = true
			out += c
			i += 1
			continue
		if c == ",":
			var j: int = i + 1
			while j < s.length() and s.substr(j, 1).strip_edges().is_empty():
				j += 1
			if j < s.length():
				var nc: String = s.substr(j, 1)
				if nc == "}" or nc == "]":
					i += 1
					continue
		out += c
		i += 1
	return out


## Closes whatever brackets the answer left open.
static func _balance_brackets(s: String) -> String:
	var out: String = ""
	var stack: Array[String] = []
	var in_string: bool = false
	var escaped: bool = false
	var i: int = 0
	while i < s.length():
		var c: String = s.substr(i, 1)
		if in_string:
			out += c
			if escaped:
				escaped = false
			elif c == "\\":
				escaped = true
			elif c == "\"":
				in_string = false
			i += 1
			continue
		if c == "\"":
			in_string = true
			out += c
			i += 1
			continue
		if c == "{" or c == "[":
			stack.append(c)
			out += c
			i += 1
			continue
		if c == "}" or c == "]":
			while not stack.is_empty():
				var top: String = stack.pop_back()
				if top == _opener_for(c):
					break
				out += _closer_for(top)
			out += c
			i += 1
			continue
		out += c
		i += 1
	if in_string:
		out += "\""
	while not stack.is_empty():
		out += _closer_for(stack.pop_back())
	return out


## The bracket that `closer` is expected to match.
static func _opener_for(closer: String) -> String:
	return "{" if closer == "}" else "["


## The bracket that closes `opener`.
static func _closer_for(opener: String) -> String:
	return "}" if opener == "{" else "]"


# --- Spec normalization -----------------------------------------------------

## Parses a generative UI answer into a normalized spec.
##
## `input` may be a Dictionary (already parsed) or a String (raw answer with
## or without a ```spatial-ui fence, or NDJSON). The returned dictionary always
## carries the same keys: ok / spec / error / retry_prompt.
static func parse_spec(input: Variant) -> Dictionary:
	if input is Dictionary:
		return _normalize_spec(input as Dictionary)
	if not (input is String):
		return _fail("unsupported payload type: expected Dictionary or String")

	var raw: String = str(input)
	var fences: Array[String] = extract_fences(raw)
	if not fences.is_empty():
		raw = fences[0]

	var whole: Variant = JSON.parse_string(sanitize_json(raw))
	if whole is Dictionary:
		return _normalize_spec(whole as Dictionary)
	if whole is Array:
		return _normalize_spec({ "children": whole as Array })

	var nodes: Array[Dictionary] = []
	var lines: PackedStringArray = raw.split("\n")
	for line in lines:
		var lt: String = line.strip_edges()
		if lt.is_empty():
			continue
		var parsed_line: Variant = JSON.parse_string(sanitize_json(lt))
		if parsed_line is Dictionary:
			nodes.append(parsed_line as Dictionary)
	if nodes.is_empty():
		return _fail("JSON parse failed: expected an object")
	return _normalize_spec({ "children": nodes })


## Builds the failure envelope with the Spanish retry prompt.
static func _fail(reason: String) -> Dictionary:
	var message: String = (
		"El JSON spatial-ui tuvo error (%s). "
		+ "Devuelve SOLO un bloque ```spatial-ui válido con schema_version=1."
	) % reason
	return {
		"ok": false,
		"spec": {},
		"error": reason,
		"retry_prompt": message,
	}


## Normalizes a raw dictionary into the canonical spec shape.
static func _normalize_spec(raw: Dictionary) -> Dictionary:
	var spec: Dictionary = {}

	var schema_version: int = SCHEMA_VERSION
	if raw.has("schema_version"):
		var sv: Variant = raw.get("schema_version")
		if sv is int:
			schema_version = sv as int
		elif sv is float:
			schema_version = int(sv as float)
	spec["schema_version"] = schema_version

	var title: String = "Generative Part"
	if raw.has("title"):
		var tv: Variant = raw.get("title")
		if tv is String and not (tv as String).strip_edges().is_empty():
			title = (tv as String).strip_edges()
	spec["title"] = title

	spec["part_id"] = _make_part_id(raw, title)

	var root_node: Dictionary = _extract_root(raw)
	spec["root"] = root_node
	spec["container"] = _resolve_container(raw, root_node)

	var mode: String = "spawn"
	if raw.has("mode"):
		var mv: Variant = raw.get("mode")
		var ms: String = str(mv).to_lower().strip_edges()
		if ms == "update" or ms == "patch":
			mode = "update"
	spec["mode"] = mode

	spec["bounds_m"] = _extract_bounds(raw)

	for key in ["html", "url", "scad", "map", "attached_to", "anchor", "ornament_actions", "accent"]:
		if raw.has(key):
			spec[key] = raw.get(key)

	return {
		"ok": true,
		"spec": spec,
		"error": "",
		"retry_prompt": "",
	}


## Deterministic part id: a slug of the title, or a hash based fallback.
static func _make_part_id(raw: Dictionary, title: String) -> String:
	if raw.has("part_id"):
		var pv: Variant = raw.get("part_id")
		if pv is String and not (pv as String).strip_edges().is_empty():
			return (pv as String).strip_edges()
	var slug: String = _slugify(title)
	if not slug.is_empty():
		return slug
	return "part_" + str(abs(title.hash()))


## Lowercase alphanumeric slug, underscores between words.
static func _slugify(text: String) -> String:
	var out: String = ""
	var prev_sep: bool = true
	for i in range(text.length()):
		var c: String = text.substr(i, 1).to_lower()
		if c >= "a" and c <= "z" or c >= "0" and c <= "9":
			out += c
			prev_sep = false
		else:
			if not prev_sep and not out.is_empty():
				out += "_"
			prev_sep = true
	while out.ends_with("_"):
		out = out.substr(0, out.length() - 1)
	return out


## Pulls the root node out of the many shapes an answer can take.
static func _extract_root(raw: Dictionary) -> Dictionary:
	if raw.has("root"):
		var rv: Variant = raw.get("root")
		if rv is Dictionary:
			return _normalize_node(rv as Dictionary)
		return { "type": "column", "children": [] }
	if raw.has("tree"):
		var tv: Variant = raw.get("tree")
		if tv is Dictionary:
			return _normalize_node(tv as Dictionary)
		return { "type": "column", "children": [] }
	if raw.has("children"):
		var cv: Variant = raw.get("children")
		if cv is Array:
			return { "type": "column", "children": _normalize_children(cv as Array) }
		return { "type": "column", "children": [] }
	if raw.has("type"):
		return _normalize_node(raw)
	return { "type": "column", "children": [] }


## Chooses the container kind from an explicit field or from the shape.
static func _resolve_container(raw: Dictionary, root_node: Dictionary) -> String:
	if raw.has("container"):
		var cv: Variant = raw.get("container")
		var cs: String = str(cv).to_lower().strip_edges()
		if cs == "volume" or cs == "window" or cs == "ornament" or cs == "web":
			return cs
	var has_3d: bool = _has_3d_hint(raw) or _has_3d_hint(root_node)
	var has_web: bool = raw.has("html") or raw.has("url")
	if has_web:
		return "web"
	if has_3d:
		return "volume"
	return "window"


## True when the dictionary carries any 3D-only marker.
static func _has_3d_hint(data: Dictionary) -> bool:
	var marker_keys: Array = [
		"3d", "nodes", "csg_group", "node_graph_3d", "bar_chart_3d",
		"diorama_terrain", "openscad", "gltf_preview",
	]
	for key in marker_keys:
		if data.has(key):
			return true
	if data.has("type"):
		var tv: Variant = data.get("type")
		var ts: String = str(tv).to_lower().strip_edges()
		var marker_types: Array = [
			"group", "volume_root", "csg_group", "node_graph_3d", "bar_chart_3d",
			"connector", "arrow", "callout_pin", "ui_attachment", "diorama_terrain",
			"gltf_preview", "openscad", "box", "sphere", "cylinder", "capsule",
			"torus", "plane",
		]
		if ts in marker_types:
			return true
	return false


## Reads `bounds_m` as a Vector3 (from a Vector3 or a [w, h, d] array).
static func _extract_bounds(raw: Dictionary) -> Vector3:
	if not raw.has("bounds_m"):
		return Vector3(1.0, 1.0, 1.0)
	var bv: Variant = raw.get("bounds_m")
	if bv is Vector3:
		return bv as Vector3
	if bv is Array:
		var arr: Array = bv as Array
		if arr.size() >= 3:
			return Vector3(_to_float(arr[0]), _to_float(arr[1]), _to_float(arr[2]))
	return Vector3(1.0, 1.0, 1.0)


## Safe float conversion for values that came out of JSON.
static func _to_float(value: Variant) -> float:
	if value is float:
		return value as float
	if value is int:
		return float(value as int)
	if value is String:
		return (value as String).to_float()
	return 0.0


## Normalizes one node: lowercase type, recursive children, kept extra keys.
static func _normalize_node(node: Dictionary) -> Dictionary:
	var out: Dictionary = node.duplicate(true)
	var tv: Variant = out.get("type", out.get("kind", ""))
	out["type"] = str(tv).to_lower().strip_edges()
	out.erase("kind")

	var children: Array[Dictionary] = []
	if out.has("children"):
		var cv: Variant = out.get("children")
		if cv is Array:
			children = _normalize_children(cv as Array)
	out["children"] = children

	if out.has("tabs"):
		var tabs_v: Variant = out.get("tabs")
		if tabs_v is Array:
			var tabs: Array = tabs_v as Array
			var clean_tabs: Array = []
			for tab_v in tabs:
				if tab_v is Dictionary:
					var tab: Dictionary = (tab_v as Dictionary).duplicate(true)
					var tab_children: Array[Dictionary] = []
					if tab.has("children"):
						var tc_v: Variant = tab.get("children")
						if tc_v is Array:
							tab_children = _normalize_children(tc_v as Array)
					tab["children"] = tab_children
					clean_tabs.append(tab)
				else:
					clean_tabs.append(tab_v)
			out["tabs"] = clean_tabs

	return out


## Normalizes a list of child nodes, dropping anything that is not a node.
static func _normalize_children(children: Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for child_v in children:
		if child_v is Dictionary:
			result.append(_normalize_node(child_v as Dictionary))
	return result
