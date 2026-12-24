class_name SpatialProjectStore
extends RefCounted
## Persistent `.spatialworkspace` project store.
##
## Seed projects live read-only inside the app (`res://projects/<id>.spatialworkspace`).
## On first load they are copied to the writable location (`user://projects/<id>.spatialworkspace`)
## and `workspace.spatial.json` is saved atomically there.

const SCHEMA := "spatial-workspace/v1"
const DEFAULT_PROJECT_ID := "caba-locales"
const PROJECT_EXT := ".spatialworkspace"
const MANIFEST_NAME := "workspace.spatial.json"

var _res_root: String
var _user_root: String


func _init(res_root: String = "res://projects", user_root: String = "user://projects") -> void:
	_res_root = res_root.trim_suffix("/")
	_user_root = user_root.trim_suffix("/")


func get_res_root() -> String:
	return _res_root


func get_user_root() -> String:
	return _user_root


func seed_dir(project_id: String) -> String:
	return "%s/%s%s" % [_res_root, project_id, PROJECT_EXT]


func user_dir(project_id: String) -> String:
	return "%s/%s%s" % [_user_root, project_id, PROJECT_EXT]


static func is_valid_project_id(project_id: String) -> bool:
	var pid: String = project_id.strip_edges()
	if pid.is_empty() or pid.length() > 64:
		return false
	for i in range(pid.length()):
		var code: int = pid.unicode_at(i)
		var is_lower: bool = code >= 97 and code <= 122
		var is_digit: bool = code >= 48 and code <= 57
		var is_sep: bool = code == 45 or code == 95 # - _
		if not (is_lower or is_digit or is_sep):
			return false
	if pid.begins_with("-") or pid.begins_with("_"):
		return false
	return true


## Lists known projects from both seed and user roots (deduplicated by id).
func list_projects() -> Array[Dictionary]:
	var ids: Dictionary = {}
	_collect_project_ids(_res_root, ids)
	_collect_project_ids(_user_root, ids)
	var sorted_ids: Array = ids.keys()
	sorted_ids.sort()
	var out: Array[Dictionary] = []
	for id_v in sorted_ids:
		var pid: String = String(id_v)
		var seed_path: String = seed_dir(pid).path_join(MANIFEST_NAME)
		var user_path: String = user_dir(pid).path_join(MANIFEST_NAME)
		var seed_exists: bool = FileAccess.file_exists(seed_path)
		var user_exists: bool = FileAccess.file_exists(user_path)
		var manifest_path: String = user_path if user_exists else seed_path
		var manifest: Dictionary = _read_manifest(manifest_path)
		out.append({
			"project_id": pid,
			"title": String(manifest.get("title", pid)),
			"subtitle": String(manifest.get("subtitle", "")),
			"seed_exists": seed_exists,
			"user_exists": user_exists,
			"manifest_path": manifest_path,
		})
	return out


func _collect_project_ids(root: String, ids: Dictionary) -> void:
	if root.is_empty():
		return
	var dir := DirAccess.open(root)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != ".." and dir.current_is_dir() and entry.ends_with(PROJECT_EXT):
			var pid: String = entry.substr(0, entry.length() - PROJECT_EXT.length())
			if is_valid_project_id(pid):
				ids[pid] = true
		entry = dir.get_next()
	dir.list_dir_end()


func _read_manifest(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var raw: String = FileAccess.get_file_as_string(path)
	if raw.strip_edges().is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}


## Copies any seed files missing from the user directory. Existing user files
## (manifest, notes, generated content) are never overwritten.
func ensure_seeded(project_id: String) -> Dictionary:
	if not is_valid_project_id(project_id):
		return {"ok": false, "error": "invalid_project_id"}
	var s_dir: String = seed_dir(project_id)
	var seed_manifest: String = s_dir.path_join(MANIFEST_NAME)
	if not FileAccess.file_exists(seed_manifest):
		return {"ok": false, "error": "seed_manifest_missing", "project_id": project_id}
	var u_dir: String = user_dir(project_id)
	var copy_res: Dictionary = _copy_missing_tree(s_dir, u_dir)
	if not bool(copy_res.get("ok", false)):
		return {"ok": false, "error": "seed_copy_failed", "detail": str(copy_res.get("error", ""))}
	var user_manifest: String = u_dir.path_join(MANIFEST_NAME)
	if not FileAccess.file_exists(user_manifest):
		return {"ok": false, "error": "seed_copy_failed", "detail": "manifest_missing_after_copy"}
	# Seed schema/revision upgrades: replace an older bundled manifest with the
	# newer seed while preserving the user's current barrio/local selection.
	var seed_m: Dictionary = _read_manifest(seed_manifest)
	var user_m: Dictionary = _read_manifest(user_manifest)
	var seed_rev: int = int(seed_m.get("revision", 1))
	var user_rev: int = int(user_m.get("revision", 1))
	if seed_rev > user_rev:
		# Refresh bundled assets/notes from the newer seed so changed styles,
		# map.html or PDFs actually reach existing user copies. Manifest
		# selection is preserved below; user-created extra files stay untouched.
		var refresh_res: Dictionary = _copy_tree_overwrite(s_dir, u_dir, [MANIFEST_NAME, MANIFEST_NAME + ".tmp"])
		if not bool(refresh_res.get("ok", false)):
			return {"ok": false, "error": "seed_assets_refresh_failed", "detail": str(refresh_res.get("error", ""))}
		var upgraded: Dictionary = seed_m.duplicate(true)
		if user_m.get("selection", null) is Dictionary and upgraded.get("selection", null) is Dictionary:
			var us: Dictionary = user_m["selection"] as Dictionary
			var ss: Dictionary = upgraded["selection"] as Dictionary
			if us.has("barrio_key"):
				ss["barrio_key"] = us["barrio_key"]
			if us.has("local_id"):
				ss["local_id"] = us["local_id"]
			upgraded["selection"] = ss
		var up_res: Dictionary = save_project(upgraded)
		if not bool(up_res.get("ok", false)):
			return {"ok": false, "error": "seed_upgrade_failed", "detail": str(up_res.get("error", ""))}
	return {"ok": true, "project_id": project_id, "user_dir": u_dir, "seed_dir": s_dir}


## Recursively copies seed files over the user directory, overwriting existing
## files with the same relative path. Files whose basename matches [param skip_files]
## are left untouched. Extra user files are preserved.
func _copy_tree_overwrite(src_dir: String, dst_dir: String, skip_files: Array = []) -> Dictionary:
	var abs_dst: String = ProjectSettings.globalize_path(dst_dir)
	var mk: Error = DirAccess.make_dir_recursive_absolute(abs_dst)
	if mk != OK and mk != ERR_ALREADY_EXISTS:
		return {"ok": false, "error": "cannot_create_%s_(%d)" % [dst_dir, mk]}
	var dir := DirAccess.open(src_dir)
	if dir == null:
		return {"ok": false, "error": "cannot_open_%s" % src_dir}
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var src_path: String = src_dir.path_join(entry)
			var dst_path: String = dst_dir.path_join(entry)
			if dir.current_is_dir():
				var sub: Dictionary = _copy_tree_overwrite(src_path, dst_path, skip_files)
				if not bool(sub.get("ok", false)):
					dir.list_dir_end()
					return sub
			elif not skip_files.has(entry):
				var bytes: PackedByteArray = FileAccess.get_file_as_bytes(src_path)
				var out := FileAccess.open(dst_path, FileAccess.WRITE)
				if out == null:
					dir.list_dir_end()
					return {"ok": false, "error": "cannot_write_%s" % dst_path}
				out.store_buffer(bytes)
				out.flush()
				out.close()
		entry = dir.get_next()
	dir.list_dir_end()
	return {"ok": true}


func _copy_missing_tree(src_dir: String, dst_dir: String) -> Dictionary:
	var abs_dst: String = ProjectSettings.globalize_path(dst_dir)
	var mk: Error = DirAccess.make_dir_recursive_absolute(abs_dst)
	if mk != OK and mk != ERR_ALREADY_EXISTS:
		return {"ok": false, "error": "cannot_create_%s_(%d)" % [dst_dir, mk]}
	var dir := DirAccess.open(src_dir)
	if dir == null:
		return {"ok": false, "error": "cannot_open_%s" % src_dir}
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry != "." and entry != "..":
			var src_path: String = src_dir.path_join(entry)
			var dst_path: String = dst_dir.path_join(entry)
			if dir.current_is_dir():
				var sub: Dictionary = _copy_missing_tree(src_path, dst_path)
				if not bool(sub.get("ok", false)):
					dir.list_dir_end()
					return sub
			elif not FileAccess.file_exists(dst_path):
				var bytes: PackedByteArray = FileAccess.get_file_as_bytes(src_path)
				var out := FileAccess.open(dst_path, FileAccess.WRITE)
				if out == null:
					dir.list_dir_end()
					return {"ok": false, "error": "cannot_write_%s" % dst_path}
				out.store_buffer(bytes)
				out.flush()
				out.close()
		entry = dir.get_next()
	dir.list_dir_end()
	return {"ok": true}


func load_project(project_id: String) -> Dictionary:
	if not is_valid_project_id(project_id):
		return {"ok": false, "error": "invalid_project_id", "project_id": project_id}
	var seed_res: Dictionary = ensure_seeded(project_id)
	if not bool(seed_res.get("ok", false)):
		return seed_res
	var manifest_path: String = user_dir(project_id).path_join(MANIFEST_NAME)
	if not FileAccess.file_exists(manifest_path):
		return {"ok": false, "error": "manifest_missing", "project_id": project_id}
	var raw: String = FileAccess.get_file_as_string(manifest_path)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return {"ok": false, "error": "manifest_invalid_json", "project_id": project_id}
	var project: Dictionary = (parsed as Dictionary).duplicate(true)
	var validation: Dictionary = validate_manifest(project)
	if not bool(validation.get("ok", false)):
		return {
			"ok": false,
			"error": "manifest_invalid",
			"project_id": project_id,
			"errors": validation.get("errors", []),
		}
	return {
		"ok": true,
		"project_id": project_id,
		"project": project,
		"user_path": manifest_path,
	}


func save_project(project: Dictionary) -> Dictionary:
	if not (project is Dictionary):
		return {"ok": false, "error": "invalid_project"}
	var project_id: String = String(project.get("project_id", "")).strip_edges()
	if not is_valid_project_id(project_id):
		return {"ok": false, "error": "invalid_project_id", "project_id": project_id}
	var validation: Dictionary = validate_manifest(project)
	if not bool(validation.get("ok", false)):
		return {"ok": false, "error": "manifest_invalid", "errors": validation.get("errors", [])}
	var to_save: Dictionary = project.duplicate(true)
	to_save["updated_at"] = Time.get_datetime_string_from_system(true) + "Z"
	var u_dir: String = user_dir(project_id)
	var abs_dir: String = ProjectSettings.globalize_path(u_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var target: String = u_dir.path_join(MANIFEST_NAME)
	var tmp: String = target + ".tmp"
	var text: String = JSON.stringify(to_save, "  ")
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "cannot_write_tmp", "path": tmp}
	file.store_string(text)
	file.flush()
	file.close()
	var abs_tmp: String = ProjectSettings.globalize_path(tmp)
	var abs_target: String = ProjectSettings.globalize_path(target)
	var rename_err: Error = DirAccess.rename_absolute(abs_tmp, abs_target)
	if rename_err != OK:
		# Windows can refuse replacing an existing file; fall back to remove+rename.
		if FileAccess.file_exists(target):
			DirAccess.remove_absolute(abs_target)
		rename_err = DirAccess.rename_absolute(abs_tmp, abs_target)
	if rename_err != OK:
		return {"ok": false, "error": "rename_failed", "detail": str(rename_err)}
	return {"ok": true, "project_id": project_id, "path": target, "updated_at": String(to_save.get("updated_at", ""))}


static func validate_manifest(project: Dictionary) -> Dictionary:
	var errors: Array[String] = []
	if String(project.get("schema", "")) != SCHEMA:
		errors.append("schema_mismatch")
	var pid: String = String(project.get("project_id", "")).strip_edges()
	if not is_valid_project_id(pid):
		errors.append("invalid_project_id")
	if not (project.get("items", null) is Array):
		errors.append("items_not_array")
	var ids: Dictionary = {}
	var items_v: Variant = project.get("items", [])
	if items_v is Array:
		for item_v in (items_v as Array):
			if not (item_v is Dictionary):
				errors.append("item_not_object")
				continue
			var item: Dictionary = item_v as Dictionary
			var iid: String = String(item.get("id", "")).strip_edges()
			if iid.is_empty():
				errors.append("item_missing_id")
			elif ids.has(iid):
				errors.append("duplicate_item_id:" + iid)
			else:
				ids[iid] = true
			if String(item.get("type", "")).strip_edges().is_empty():
				errors.append("item_missing_type:%s" % iid)
	var idea_v: Variant = project.get("idea_map", null)
	if idea_v != null:
		if not (idea_v is Dictionary):
			errors.append("idea_map_not_object")
		else:
			var nodes_v: Variant = (idea_v as Dictionary).get("nodes", [])
			if not (nodes_v is Array):
				errors.append("idea_map_nodes_not_array")
			else:
				for node_v in (nodes_v as Array):
					if not (node_v is Dictionary):
						errors.append("idea_node_not_object")
						continue
					var node: Dictionary = node_v as Dictionary
					var nid: String = String(node.get("id", "")).strip_edges()
					if nid.is_empty():
						errors.append("idea_node_missing_id")
					for target_v in (node.get("targets", []) as Array if node.get("targets", []) is Array else []):
						var tid: String = String(target_v)
						if not ids.has(tid):
							errors.append("idea_target_unknown:%s->%s" % [nid, tid])
	return {"ok": errors.is_empty(), "errors": errors}


static func is_safe_relative_path(rel_path: String) -> bool:
	var raw: String = rel_path.strip_edges().replace("\\", "/")
	if raw.is_empty() or raw.begins_with("/") or raw.begins_with("~"):
		return false
	if raw.contains(":") or raw.contains("\n") or raw.contains("\r"):
		return false
	var parts: PackedStringArray = raw.split("/", false)
	if parts.is_empty():
		return false
	for part in parts:
		if part == "." or part == "..":
			return false
	return true


## Resolves a project asset path, preferring the writable user copy and
## falling back to the bundled seed.
func resolve_asset_path(project_id: String, rel_path: String) -> String:
	if not is_valid_project_id(project_id) or not is_safe_relative_path(rel_path):
		return ""
	var clean: String = rel_path.strip_edges().replace("\\", "/")
	var user_candidate: String = user_dir(project_id).path_join(clean)
	if FileAccess.file_exists(user_candidate):
		return user_candidate
	var seed_candidate: String = seed_dir(project_id).path_join(clean)
	if FileAccess.file_exists(seed_candidate):
		return seed_candidate
	return ""


func read_asset_text(project_id: String, rel_path: String) -> String:
	var path: String = resolve_asset_path(project_id, rel_path)
	if path.is_empty():
		return ""
	return FileAccess.get_file_as_string(path)


func read_asset_bytes(project_id: String, rel_path: String) -> PackedByteArray:
	var path: String = resolve_asset_path(project_id, rel_path)
	if path.is_empty():
		return PackedByteArray()
	return FileAccess.get_file_as_bytes(path)


## Extracts every declared data source from the manifest. Currently supports
## `full_data_html`: a JSON object embedded in `<script id="full-data">`.
func load_project_data(project: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var pid: String = String(project.get("project_id", ""))
	var sources_v: Variant = project.get("data_sources", {})
	if not (sources_v is Dictionary):
		return out
	for key_v in (sources_v as Dictionary).keys():
		var key: String = String(key_v)
		var spec_v: Variant = (sources_v as Dictionary)[key_v]
		if not (spec_v is Dictionary):
			continue
		var spec: Dictionary = spec_v as Dictionary
		var kind: String = String(spec.get("kind", "")).strip_edges().to_lower()
		if kind == "full_data_html":
			var asset: String = String(spec.get("asset", ""))
			var html: String = read_asset_text(pid, asset)
			var parsed: Dictionary = extract_full_data(html)
			if not parsed.is_empty():
				out[key] = parsed
	return out


## Reads the embedded `<script id="full-data" type="application/json">`
## payload from the CABA 48-barrios explorer HTML.
static func extract_full_data(html: String) -> Dictionary:
	if html.is_empty():
		return {}
	var marker: int = html.find("id=\"full-data\"")
	if marker < 0:
		marker = html.find("id='full-data'")
	if marker < 0:
		return {}
	var tag_start: int = html.rfind("<script", marker)
	if tag_start < 0:
		tag_start = marker
	var gt: int = html.find(">", marker)
	if gt < 0:
		return {}
	var close_idx: int = html.find("</script>", gt)
	if close_idx < 0:
		close_idx = html.find("<\\/script>", gt)
	if close_idx < 0:
		return {}
	var raw: String = html.substr(gt + 1, close_idx - gt - 1).strip_edges()
	if raw.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(raw)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}
