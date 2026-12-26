class_name Web3DModelFetcher
extends RefCounted
## Searches public CC0 Khronos glTF-Sample-Assets models and streams them into
## SpatialVolume3D nodes via RuntimeMeshLoader.load_glb_from_buffer().
##
## Always mounts an instant Procedural3DBuilder placeholder first so the user
## never sees an empty volume while downloading (or when offline/headless).

const RuntimeMeshLoaderScript := preload("res://scripts/ui/runtime_mesh_loader.gd")
const Procedural3DBuilderScript := preload("res://scripts/ui/procedural_3d_builder.gd")

const GLB_CATALOG := [
	{
		"id": "sheen_chair",
		"title": "Silla Sheen (GLB)",
		"keywords": ["silla", "chair", "mueble", "furniture", "asiento", "modelo", "3d", "internet"],
		"fallback_kind": "chair",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/SheenChair/glTF-Binary/SheenChair.glb",
	},
	{
		"id": "lantern",
		"title": "Linterna (GLB)",
		"keywords": ["linterna", "lampara", "lamp", "lantern", "luz", "light", "modelo", "3d", "internet"],
		"fallback_kind": "lamp",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/Lantern/glTF-Binary/Lantern.glb",
	},
	{
		"id": "duck",
		"title": "Pato 3D (GLB)",
		"keywords": ["pato", "duck", "juguete", "toy", "figura", "modelo", "3d", "internet"],
		"fallback_kind": "pyramid",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/Duck/glTF-Binary/Duck.glb",
	},
	{
		"id": "avocado",
		"title": "Palta 3D (GLB)",
		"keywords": ["palta", "aguacate", "avocado", "fruta", "comida", "food", "sphere", "esfera"],
		"fallback_kind": "sphere",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/Avocado/glTF-Binary/Avocado.glb",
	},
	{
		"id": "water_bottle",
		"title": "Botella (GLB)",
		"keywords": ["botella", "bottle", "agua", "water", "vaso", "taza", "mug"],
		"fallback_kind": "mug",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/WaterBottle/glTF-Binary/WaterBottle.glb",
	},
	{
		"id": "antique_camera",
		"title": "Cámara Vintage (GLB)",
		"keywords": ["camara", "camera", "foto", "vintage", "retro", "cube", "cubo"],
		"fallback_kind": "cube",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/AntiqueCamera/glTF-Binary/AntiqueCamera.glb",
	},
	{
		"id": "boombox",
		"title": "BoomBox (GLB)",
		"keywords": ["boombox", "radio", "musica", "music", "parlante", "speaker", "audio"],
		"fallback_kind": "cube",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/BoomBox/glTF-Binary/BoomBox.glb",
	},
	{
		"id": "toy_car",
		"title": "Auto 3D (GLB)",
		"keywords": ["auto", "coche", "car", "vehiculo", "toy", "juguete"],
		"fallback_kind": "cube",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/ToyCar/glTF-Binary/ToyCar.glb",
	},
	{
		"id": "damaged_helmet",
		"title": "Casco Sci-Fi (GLB)",
		"keywords": ["casco", "helmet", "scifi", "sci-fi", "armadura", "torus", "anillo"],
		"fallback_kind": "torus",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/DamagedHelmet/glTF-Binary/DamagedHelmet.glb",
	},
	{
		"id": "cesium_milk_truck",
		"title": "Camión 3D (GLB)",
		"keywords": ["camion", "truck", "vehiculo", "transporte"],
		"fallback_kind": "cube",
		"glb_url": "https://raw.githubusercontent.com/KhronosGroup/glTF-Sample-Assets/main/Models/CesiumMilkTruck/glTF-Binary/CesiumMilkTruck.glb",
	},
]

const GENERIC_TOKENS := [
	"buscame", "buscar", "busca", "traeme", "traer", "encontra", "bajame", "descargame", "mostrame",
	"modelos", "modelo", "model", "models", "3d", "en", "de", "la", "el", "un", "una", "unos", "unas",
	"internet", "web", "online", "glb", "gltf", "objetos", "objeto", "por", "favor", "algunos", "varios",
]


static func _fold(text: String) -> String:
	var s := text.strip_edges().to_lower()
	return s.replace("á", "a").replace("é", "e").replace("í", "i").replace("ó", "o").replace("ú", "u").replace("ñ", "n")


static func search_catalog(query: String = "", limit: int = 3) -> Array[Dictionary]:
	var max_n := clampi(limit, 1, 4)
	var folded := _fold(query)
	var raw_tokens := folded.split(" ", false)
	var specific_tokens: Array[String] = []
	for tok in raw_tokens:
		var clean := tok.strip_edges()
		if clean.length() >= 2 and not GENERIC_TOKENS.has(clean):
			specific_tokens.append(clean)

	if specific_tokens.is_empty():
		var defaults: Array[Dictionary] = []
		for i in range(mini(max_n, GLB_CATALOG.size())):
			defaults.append((GLB_CATALOG[i] as Dictionary).duplicate(true))
		return defaults

	var scored: Array[Dictionary] = []
	for entry_v in GLB_CATALOG:
		var entry: Dictionary = entry_v as Dictionary
		var hay: String = _fold(String(entry.get("title", "")) + " " + String(entry.get("id", "")))
		var kw: Array = entry.get("keywords", [])
		var score := 0
		for tok in specific_tokens:
			if hay.contains(tok):
				score += 4
			for k_v in kw:
				var ks := String(k_v)
				if ks == tok:
					score += 5
				elif ks.contains(tok) or tok.contains(ks):
					score += 2
		if score > 0:
			scored.append({"score": score, "entry": entry})

	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a.get("score", 0)) > int(b.get("score", 0))
	)
	var out: Array[Dictionary] = []
	for item in scored:
		if out.size() >= max_n:
			break
		out.append((item["entry"] as Dictionary).duplicate(true))
	# Backfill with diverse default models if fewer than requested matched.
	if out.size() < max_n:
		for entry_v in GLB_CATALOG:
			if out.size() >= max_n:
				break
			var entry: Dictionary = entry_v as Dictionary
			var exists := false
			for picked in out:
				if String(picked.get("id", "")) == String(entry.get("id", "")):
					exists = true
					break
			if not exists:
				out.append(entry.duplicate(true))
	return out


static func fetch_and_attach_glb(host: Node, entry: Dictionary, target_vol: Node3D, on_done: Callable = Callable()) -> void:
	if target_vol == null or not is_instance_valid(target_vol):
		return
	var title := String(entry.get("title", "Modelo 3D"))
	var url := String(entry.get("glb_url", "")).strip_edges()
	var fallback_kind := String(entry.get("fallback_kind", "cube"))

	# 1. Mount immediate procedural placeholder so the volume is never empty.
	var built: Dictionary = Procedural3DBuilderScript.build_object_node(fallback_kind)
	var placeholder: Variant = built.get("node", null)
	if placeholder is Node3D and target_vol.has_method("set_content_node"):
		target_vol.call("set_content_node", placeholder as Node3D, true)
	target_vol.set_meta("source_url", url)
	target_vol.set_meta("glb_loaded", false)
	target_vol.set_meta("glb_fallback", true)

	if host == null or not is_instance_valid(host) or url.is_empty() or DisplayServer.get_name() == "headless":
		if on_done.is_valid():
			on_done.call({"ok": true, "glb_loaded": false, "fallback": true, "url": url, "title": title})
		return

	# 2. Stream real public .glb asset asynchronously via HTTPRequest.
	var req := HTTPRequest.new()
	req.name = "GlbFetch_%s" % String(entry.get("id", "model"))
	req.timeout = 12.0
	req.accept_gzip = true
	host.add_child(req)
	req.request_completed.connect(func(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
		if is_instance_valid(req):
			req.queue_free()
		var loaded := false
		if result == HTTPRequest.RESULT_SUCCESS and response_code >= 200 and response_code < 300 and body.size() > 64:
			if is_instance_valid(target_vol):
				var glb_node: Node3D = RuntimeMeshLoaderScript.load_glb_from_buffer(body, title)
				if glb_node != null:
					if target_vol.has_method("set_content_node"):
						target_vol.call("set_content_node", glb_node, true)
					target_vol.set_meta("glb_loaded", true)
					target_vol.set_meta("glb_fallback", false)
					target_vol.set_meta("glb_bytes", body.size())
					loaded = true
		if on_done.is_valid():
			on_done.call({"ok": loaded, "glb_loaded": loaded, "fallback": not loaded, "url": url, "title": title, "code": response_code, "bytes": body.size()})
	)
	var err: Error = req.request(url)
	if err != OK:
		if is_instance_valid(req):
			req.queue_free()
		if on_done.is_valid():
			on_done.call({"ok": false, "glb_loaded": false, "fallback": true, "url": url, "title": title, "error": "request_failed_%d" % err})
