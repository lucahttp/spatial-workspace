class_name SpatialObjectController
extends RefCounted

## Voice-driven 3D object controller for the spatial workspace.
##
## Resolves natural-language targets through the egocentric scene registry and
## applies spatial manipulations (open/close, move, place, scale, rotate,
## pin, delete) while never fighting the user's hands.
##
## Headless friendly: transformations are applied synchronously when the
## display server is "headless" or when `params.animate` is false, so tests can
## assert the exact new transform right after a manipulation.

const VisionOSMotionScript := preload("res://scripts/ui/visionos_motion.gd")
const SpatialAudioScript := preload("res://scripts/audio/spatial_audio.gd")
const SpatialSceneRegistryScript := preload("res://scripts/workspace/spatial_scene_registry.gd")

const MAX_HISTORY := 20
const DEFAULT_ANIMATE_DURATION := 0.28
const ERGONOMIC_DIST := 1.25
const TABLE_FALLBACK_Y := 0.85
const WALL_MAX_DIST := 3.2
const WALL_OFFSET_M := 0.05
const WALL_FALLBACK_DIST := 1.45
const PHYSICS_LAYER_WORLD := 0x0001
const AREA_LAYER_ACTIVE := 2
const PINNED_META := "pinned"
const SURFACE_LOCKED_META := "surface_locked"
const LAST_INTENT_META := "last_explicit_intent_ms"
const SURFACE_KIND_META := "surface_kind"

## T7 — hand > voice > automation arbitration.
const AUTO_SUSPEND_AFTER_INTENT_MS := 800
const VOICE_DEFER_GRACE_MS := 200
const KEEP_OUT_DOOR_WINDOW_M := 0.30
const KEEP_OUT_HUMAN_M := 0.60
const DEFERRED_EXPIRE_MS := 3000
const UNDO_WINDOW_SEC := 6.0
const DEICTIC_PLACE_OFFSET_M := 0.02

const SETTINGS_BLOCKLIST_NORM := [
	"sensibilidad", "sensitivity", "sensible",
	"pinza", "pellizc", "pinch", "agarre", "puno", "grip", "grasp",
	"suavizado", "smoothing", "estabiliz", "temblor", "jitter",
	"pinch lock", "pinch-lock", "bloqueo de pinza", "bloqueo del rayo",
	"rayo", "laser", "reticula", "reticle",
	"toque directo", "poke", "near field", "near-field",
	"menu palma", "menu de palma", "palm menu",
	"recentrado bimanual", "auto recentrado", "autorecentrado", "dos palmas",
	"haptica", "vibracion", "haptic",
	"esqueleto", "huesos", "articulaciones", "opacidad de manos", "visibilidad de manos",
	"oculta las manos", "muestra las manos", "mostra las manos",
	"barra inferior", "barrita", "grab bar",
	"snap", "iman", "paredes",
	"auto orientar", "autoorientar", "orientar ventanas", "auto face",
	"movimiento reducido", "reduced motion",
	"passthrough", "realidad mixta", "modo mr", "modo vr",
	"malla", "wireframe", "neon", "oclusion",
	"sfx", "pitido", "sonido", "efectos", "mute sfx", "unmute sfx",
	"umbral", "vad", "pausa silencio", "tiempo de silencio",
	"arrastre", "radio directo", "agarre directo",
	"ajustes", "configuracion", "settings",
	"modo preciso", "preset preciso", "modo rapido", "preset rapido",
	"modo balanceado", "preset balanceado", "modo minimalista", "preset minimalista",
	"modo accesible",
	"gauge", "gauges", "mano derecha", "live json", "json live", "reglas de interaccion",
	"escalado bimanual", "escala bimanual", "rotacion bimanual",
	"prioridad toque", "prioridad poke",
	"velocidad de profundidad", "velocidad profundidad",
	"giro de ventanas", "giro al mover", "ventanas giren",
	"separacion pared", "elevacion al apuntar", "brillo de ventanas", "brillo ventanas",
	"oscurecer inactivas", "retencion palma",
	"tiembla", "tembloroso", "arrastra sin querer", "al hacer clic",
	"cuesta agarrar", "no agarra", "clics accidentales", "clicks accidentales",
]

const HARD_PREFIX_BLOCKLIST_NORM := [
	"busca ", "buscar ", "search ", "googlea ", "investiga ",
	"corre wzed", "ejecuta ", "compila ", "crea tarjeta", "crea componente",
	"simula ", "simula un ", "delega ", "navega ",
]

const ACTION_VERBS_NORM := [
	"abre", "abri", "cierra", "cerra", "oculta", "muestra", "mostra",
	"agranda", "achica", "escala", "acerca", "aleja", "sube", "subi", "baja",
	"mueve", "move", "lleva", "pon", "pone", "trae", "gira", "rota", "orienta",
	"apoya", "pega", "fija", "suelta", "elimina", "borra", "ordena",
	"modo foco", "deshacer", "rehacer", "undo", "redo",
]

const OBJECT_CUES_NORM := [
	"esto", "eso", "esa", "ese", "ventana", "panel", "codigo", "studio",
	"preview", "navegador", "browser", "transcripcion", "orquestador",
	"spatial lab", "orbe", "nota", "volumen", "mapa", "imagen", "web",
	"todo", "todas", "arco", "mesa", "pared", "izquierda", "derecha",
	"frente", "cerca", "lejos", "grados",
]

var _registry: RefCounted
var _host_node: Node
var _xr_manager: Node
var _undo_stack: Array[Dictionary] = []
var _redo_stack: Array[Dictionary] = []
var _deferred_queue: Array[Dictionary] = []


static func normalize_text(text: String) -> String:
	var s: String = text.strip_edges().to_lower()
	var pairs := [
		["á", "a"], ["à", "a"], ["ä", "a"], ["â", "a"],
		["é", "e"], ["è", "e"], ["ë", "e"], ["ê", "e"],
		["í", "i"], ["ì", "i"], ["ï", "i"], ["î", "i"],
		["ó", "o"], ["ò", "o"], ["ö", "o"], ["ô", "o"],
		["ú", "u"], ["ù", "u"], ["ü", "u"], ["û", "u"],
		["ñ", "n"],
		["¿", " "], ["?", " "], ["¡", " "], ["!", " "], [";", " "],
	]
	for p in pairs:
		s = s.replace(str(p[0]), str(p[1]))
	while s.contains("  "):
		s = s.replace("  ", " ")
	return s.strip_edges()


static func looks_like_spatial_command(utterance: String) -> bool:
	var norm: String = normalize_text(utterance)
	if norm.is_empty():
		return false
	for pref in HARD_PREFIX_BLOCKLIST_NORM:
		if norm.begins_with(pref):
			return false
	if norm.contains("429") or norm.contains("revolver") or norm.contains("opencode") or norm.contains("t3code") or norm.contains("orca"):
		return false
	if (norm.contains("micro") or norm.contains("microfono")) and not norm.contains("umbral") and not norm.contains("sensibilidad") and not norm.contains("silencio") and not norm.contains("vad") and not norm.contains("pausa") and not norm.contains("sensible"):
		return false
	for bl in SETTINGS_BLOCKLIST_NORM:
		if norm.contains(bl):
			return false
	var has_action: bool = false
	var has_object: bool = false
	for v in ACTION_VERBS_NORM:
		if norm.contains(v):
			has_action = true
			break
	for c in OBJECT_CUES_NORM:
		if norm.contains(c):
			has_object = true
			break
	if norm.contains("undo") or norm.contains("redo") or norm.contains("deshacer") or norm.contains("rehacer"):
		has_action = true
	if norm.contains("arco") or norm.contains("arc"):
		has_object = true
	if norm.contains("modo foco") or norm.contains("focus mode"):
		has_action = true
	if norm.contains("lado a lado") or norm.contains("side by side"):
		has_action = true
	if norm.contains("undo") or norm.contains("redo") or norm.contains("deshacer") or norm.contains("rehacer"):
		return true
	if norm.contains("modo foco") or norm.contains("focus mode"):
		return true
	if norm.contains("lado a lado") or norm.contains("side by side"):
		return true
	return has_action and (has_object or norm.contains("todo") or norm.contains("todas") or norm.contains("ordena"))


func configure(registry: RefCounted, host_node: Node, xr_manager: Node = null) -> void:
	_registry = registry
	_host_node = host_node
	_xr_manager = xr_manager
	_undo_stack.clear()
	_redo_stack.clear()
	_deferred_queue.clear()


func get_registry() -> RefCounted:
	return _registry


func _is_dragging(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if node.has_method("is_dragging"):
		var raw: Variant = node.call("is_dragging")
		return bool(raw)
	return false


# --- T7: hand > voice > automation helpers --------------------------------

func _scene_tree() -> SceneTree:
	if is_instance_valid(_host_node) and _host_node.is_inside_tree():
		return _host_node.get_tree()
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return loop as SceneTree
	return null


func _hand_to_index(raw: Variant) -> int:
	if raw is int or raw is float:
		return 0 if int(raw) <= 0 else 1
	if raw is String or raw is StringName:
		var s: String = str(raw).strip_edges().to_lower()
		if s.contains("left") or s.contains("izq"):
			return 0
		if s.contains("right") or s.contains("der"):
			return 1
	return 1


## Dominant hand index (0 = left, 1 = right), resolved from XR/settings.
func _dominant_hand_index() -> int:
	if not is_instance_valid(_xr_manager):
		return 1
	if _xr_manager.has_method("get_dominant_hand"):
		var direct: Variant = _xr_manager.call("get_dominant_hand")
		if direct != null:
			return _hand_to_index(direct)
	if "dominant_hand" in _xr_manager:
		var prop: Variant = _xr_manager.get("dominant_hand")
		if prop != null:
			return _hand_to_index(prop)
	if _xr_manager.has_method("get_settings_manager"):
		var mgr_raw: Variant = _xr_manager.call("get_settings_manager")
		if mgr_raw is Object and is_instance_valid(mgr_raw as Object):
			var mgr: Object = mgr_raw as Object
			if mgr.has_method("get_rule"):
				var rule: Variant = mgr.call("get_rule", "dominant_hand", null)
				if rule != null:
					return _hand_to_index(rule)
			elif mgr.has_method("get_string"):
				var txt: Variant = mgr.call("get_string", "dominant_hand")
				if txt != null and not str(txt).is_empty():
					return _hand_to_index(txt)
	return 1


## World-space aim ray of the active (dominant first) hand.
func _active_hand_ray() -> Dictionary:
	if not is_instance_valid(_xr_manager):
		return {}
	if not _xr_manager.has_method("get_aim_origin") or not _xr_manager.has_method("get_aim_direction"):
		return {}
	var primary: int = _dominant_hand_index()
	var order: Array[int] = [primary, 1 - primary]
	for hand in order:
		var o_raw: Variant = _xr_manager.call("get_aim_origin", hand)
		var d_raw: Variant = _xr_manager.call("get_aim_direction", hand)
		if not (o_raw is Vector3) or not (d_raw is Vector3):
			continue
		var o: Vector3 = o_raw as Vector3
		var d: Vector3 = d_raw as Vector3
		if d.length_squared() < 0.000001:
			continue
		return {"valid": true, "origin": o, "direction": d.normalized(), "hand": hand}
	return {}


func _target_needs_deictic(text: String) -> bool:
	var norm: String = normalize_text(text)
	if norm.is_empty():
		return false
	for tok in SpatialSceneRegistryScript.DEICTIC_TOKENS:
		var st: String = str(tok)
		if norm == st or norm.contains(st):
			return true
	var extra: Array[String] = ["surface", "superficie", "punto", "point", "alli", "ahi"]
	for e in extra:
		if norm == e or norm.contains(e):
			return true
	return false


func _mark_explicit_intent(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.set_meta(LAST_INTENT_META, Time.get_ticks_msec())


## True while automations (auto-face, orbit, arrange) must stay quiet because
## the user just manipulated this node by hand or voice.
func is_auto_suspended(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if not node.has_meta(LAST_INTENT_META):
		return false
	var last_ms: int = int(node.get_meta(LAST_INTENT_META, 0))
	return (Time.get_ticks_msec() - last_ms) < AUTO_SUSPEND_AFTER_INTENT_MS


func _normalize_surface_kind(value: String) -> String:
	return value.strip_edges().to_lower()


func _surface_kind_matches(kind: String, target: String) -> bool:
	var k: String = _normalize_surface_kind(kind)
	var t: String = _normalize_surface_kind(target)
	if k.is_empty() or t.is_empty():
		return false
	if t == "table":
		return k.contains("table") or k.contains("mesa") or k.contains("desk")
	if t == "wall":
		return k.contains("wall") or k.contains("pared") or k.contains("door") or k.contains("window") or k.contains("puerta") or k.contains("ventana")
	return k.contains(t) or t.contains(k)


func _env_node() -> Node:
	var tree: SceneTree = _scene_tree()
	if tree == null:
		return null
	return tree.get_first_node_in_group("spatial_environment")


func _env_pico_mesh_manager() -> Node:
	var env: Node = _env_node()
	if env == null or not env.has_method("get_pico_mesh_manager"):
		return null
	var raw: Variant = env.call("get_pico_mesh_manager")
	if raw is Node and is_instance_valid(raw as Node):
		return raw as Node
	return null


func _normalize_surface_hit(hit: Dictionary, kind_hint: String) -> Dictionary:
	if hit.has("ok") and not bool(hit.get("ok", false)):
		return {}
	var pos_raw: Variant = hit.get("position", hit.get("point", hit.get("center", null)))
	var pos: Vector3 = Vector3.ZERO
	var has_pos: bool = false
	if pos_raw is Vector3:
		pos = pos_raw as Vector3
		has_pos = true
	else:
		var collider_raw: Variant = hit.get("collider", null)
		if collider_raw is Node3D and is_instance_valid(collider_raw as Node3D):
			pos = (collider_raw as Node3D).global_position
			has_pos = true
	if not has_pos:
		return {}
	var normal_raw: Variant = hit.get("normal", null)
	var normal: Vector3 = Vector3.ZERO
	if normal_raw is Vector3 and (normal_raw as Vector3).length_squared() > 0.000001:
		normal = (normal_raw as Vector3).normalized()
	var extents_raw: Variant = hit.get("extents", Vector3.ZERO)
	var extents: Vector3 = Vector3.ZERO
	if extents_raw is Vector3:
		extents = extents_raw as Vector3
	var kind_raw: Variant = hit.get("kind", hit.get("semantic_name", hit.get("surface_kind", kind_hint)))
	var label_raw: Variant = hit.get("label", "")
	var kind: String = _normalize_surface_kind(str(label_raw))
	if kind.is_empty() or kind == "unknown" or kind == "scene" or kind == "keep_out":
		kind = _normalize_surface_kind(str(kind_raw))
	if kind.is_empty():
		kind = _normalize_surface_kind(kind_hint)
	var dist: float = -1.0
	var dist_raw: Variant = hit.get("distance_m", hit.get("distance", -1.0))
	if dist_raw is float or dist_raw is int:
		dist = float(dist_raw)
	return {
		"ok": true,
		"position": pos,
		"normal": normal,
		"extents": extents,
		"kind": kind,
		"distance_m": dist,
		"source": "environment",
	}


## Calls `SpatialEnvironment.find_nearest_surface(...)` when present, filling
## its arguments from the declared types so the helper stays compatible.
func _env_nearest_surface(kind: String, from_pos: Vector3) -> Dictionary:
	var env: Node = _env_node()
	if env == null or not env.has_method("find_nearest_surface"):
		return {}
	var call_args: Array = []
	for method_raw in env.get_method_list():
		var method: Dictionary = method_raw as Dictionary
		if str(method.get("name", "")) != "find_nearest_surface":
			continue
		var method_args: Array = method.get("args", [])
		for arg_raw in method_args:
			var arg: Dictionary = arg_raw as Dictionary
			var arg_type: int = int(arg.get("type", TYPE_NIL))
			if arg_type == TYPE_VECTOR3:
				call_args.append(from_pos)
			elif arg_type == TYPE_STRING or arg_type == TYPE_STRING_NAME:
				call_args.append(kind)
			elif arg_type == TYPE_ARRAY or arg_type == TYPE_PACKED_STRING_ARRAY:
				call_args.append([kind])
			elif arg_type == TYPE_FLOAT:
				call_args.append(4.0)
			elif arg_type == TYPE_INT:
				call_args.append(1)
			elif arg_type == TYPE_BOOL:
				call_args.append(true)
			else:
				call_args.append(kind)
		break
	var raw: Variant = env.callv("find_nearest_surface", call_args)
	var hit: Dictionary = {}
	if raw is Dictionary:
		hit = raw as Dictionary
	elif raw is Array:
		var arr: Array = raw as Array
		if not arr.is_empty() and arr[0] is Dictionary:
			hit = arr[0] as Dictionary
	if hit.is_empty():
		return {}
	return _normalize_surface_hit(hit, kind)


## Semantic room blocks from the PICO spatial mesh manager (kind + position).
func _env_mesh_surfaces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var mgr: Node = _env_pico_mesh_manager()
	if mgr == null or not mgr.has_method("get_mesh_blocks_snapshot"):
		return out
	var raw: Variant = mgr.call("get_mesh_blocks_snapshot")
	if not (raw is Array):
		return out
	var blocks: Array = raw as Array
	for block_raw in blocks:
		if not (block_raw is Dictionary):
			continue
		var block: Dictionary = block_raw as Dictionary
		var kind: String = _normalize_surface_kind(str(block.get("dominant_semantic_name", "")))
		if kind.is_empty() or kind == "unknown" or kind == "none":
			continue
		var xf_raw: Variant = block.get("transform", null)
		if not (xf_raw is Transform3D):
			continue
		var xf: Transform3D = xf_raw as Transform3D
		var normal: Vector3 = Vector3.UP
		var basis_normal: Vector3 = xf.basis.y
		if basis_normal.length_squared() > 0.000001:
			normal = basis_normal.normalized()
		out.append({
			"kind": kind,
			"position": xf.origin,
			"normal": normal,
			"extents": Vector3.ZERO,
			"source": "mesh",
		})
	return out


## Semantic surfaces reported by `SpatialEnvironment`, with the mesh block
## snapshot as fallback. Each entry: `{kind, position, normal, extents}`.
func _env_semantic_surfaces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var env: Node = _env_node()
	if env != null and env.has_method("get_semantic_surfaces"):
		var raw: Variant = env.call("get_semantic_surfaces")
		if raw is Array:
			var entries: Array = raw as Array
			for entry_raw in entries:
				if not (entry_raw is Dictionary):
					continue
				var entry: Dictionary = entry_raw as Dictionary
				var label: String = _normalize_surface_kind(str(entry.get("label", "")))
				var entry_kind: String = _normalize_surface_kind(str(entry.get("kind", "")))
				var kind: String = label
				if kind.is_empty() or kind == "unknown":
					kind = entry_kind
				if kind.is_empty() or kind == "unknown":
					continue
				var pos_raw: Variant = entry.get("position", Vector3.ZERO)
				var pos: Vector3 = Vector3.ZERO
				if pos_raw is Vector3:
					pos = pos_raw as Vector3
				var n_raw: Variant = entry.get("normal", Vector3.UP)
				var normal: Vector3 = Vector3.UP
				if n_raw is Vector3 and (n_raw as Vector3).length_squared() > 0.000001:
					normal = (n_raw as Vector3).normalized()
				var ext_raw: Variant = entry.get("extents", Vector3.ZERO)
				var extents: Vector3 = Vector3.ZERO
				if ext_raw is Vector3:
					extents = ext_raw as Vector3
				out.append({
					"kind": kind,
					"position": pos,
					"normal": normal,
					"extents": extents,
					"is_human": bool(entry.get("is_human", false)),
					"source": "environment",
				})
	if not out.is_empty():
		return out
	return _env_mesh_surfaces()


func _wall_hit_to_placement(hit: Dictionary, source: String) -> Dictionary:
	if hit.is_empty():
		return {}
	var n_raw: Variant = hit.get("normal", null)
	var p_raw: Variant = hit.get("position", null)
	if not (n_raw is Vector3) or not (p_raw is Vector3):
		return {}
	var n: Vector3 = n_raw as Vector3
	if n.length_squared() < 0.000001:
		return {}
	n = n.normalized()
	if absf(n.y) > 0.5:
		return {}
	var p: Vector3 = p_raw as Vector3
	return {
		"ok": true,
		"position": p + n * WALL_OFFSET_M,
		"normal": n,
		"kind": "wall",
		"locked": true,
		"source": source,
	}


## Table plane: active hand ray, then semantic surface/mesh, then head ray.
## `TABLE_FALLBACK_Y` is only used when nothing else was detected.
func _resolve_table_surface(camera: Camera3D) -> Dictionary:
	var head_pos: Vector3 = _head_position(camera)
	var basis: Basis = _head_basis(camera)
	var forward: Vector3 = -basis.z
	var probe: Vector3 = head_pos + forward * ERGONOMIC_DIST
	var hand: Dictionary = _active_hand_ray()
	if bool(hand.get("valid", false)):
		var hand_origin: Vector3 = hand.get("origin", Vector3.ZERO)
		var hand_dir: Vector3 = hand.get("direction", Vector3.ZERO)
		if hand_dir.length_squared() > 0.000001:
			var query_dir: Vector3 = hand_dir.normalized()
			if query_dir.y > -0.15:
				query_dir = (query_dir + Vector3.DOWN * 0.8).normalized()
			var hand_hit: Dictionary = _raycast_forward(hand_origin, query_dir)
			if not hand_hit.is_empty():
				var hn_raw: Variant = hand_hit.get("normal", null)
				var hp_raw: Variant = hand_hit.get("position", null)
				if hn_raw is Vector3 and hp_raw is Vector3 and (hn_raw as Vector3).y >= 0.85:
					var hp: Vector3 = hp_raw as Vector3
					return {
						"ok": true,
						"position": Vector3(probe.x, hp.y + 0.02, probe.z),
						"normal": Vector3.UP,
						"kind": "table",
						"locked": false,
						"source": "hand",
					}
	var env_hit: Dictionary = _env_nearest_surface("table", probe)
	if not env_hit.is_empty() and _surface_kind_matches(str(env_hit.get("kind", "")), "table"):
		var ev_n: Vector3 = env_hit.get("normal", Vector3.UP)
		if ev_n.y < 0.0:
			ev_n = -ev_n
		if ev_n.y >= 0.85:
			var ev_p: Vector3 = env_hit.get("position", Vector3.ZERO)
			var ev_ext: Vector3 = env_hit.get("extents", Vector3.ZERO)
			var ev_top: float = ev_p.y
			if ev_ext.y > 0.01:
				ev_top = ev_p.y + ev_ext.y * 0.5
			return {
				"ok": true,
				"position": Vector3(probe.x, ev_top + 0.02, probe.z),
				"normal": Vector3.UP,
				"kind": "table",
				"locked": false,
				"source": "environment",
			}
	for surf in _env_semantic_surfaces():
		if not _surface_kind_matches(str(surf.get("kind", "")), "table"):
			continue
		var surf_p: Vector3 = surf.get("position", Vector3.ZERO)
		var surf_ext: Vector3 = surf.get("extents", Vector3.ZERO)
		var surf_top: float = surf_p.y
		if surf_ext.y > 0.01:
			surf_top = surf_p.y + surf_ext.y * 0.5
		if surf_top <= 0.05:
			continue
		return {
			"ok": true,
			"position": Vector3(probe.x, surf_top + 0.02, probe.z),
			"normal": Vector3.UP,
			"kind": "table",
			"locked": false,
			"source": "semantic",
		}
	var origin: Vector3 = head_pos + Vector3(0.0, 0.4, 0.0)
	if is_instance_valid(_host_node) and _host_node.is_inside_tree() and _host_node is Node3D:
		var hn: Node3D = _host_node as Node3D
		origin = hn.global_position + Vector3(0.0, 1.4, 0.0)
	var down_hit: Dictionary = _raycast_down(origin)
	if not down_hit.is_empty():
		var dn_raw: Variant = down_hit.get("normal", null)
		var dp_raw: Variant = down_hit.get("position", null)
		if dn_raw is Vector3 and dp_raw is Vector3 and (dn_raw as Vector3).y >= 0.85:
			var dp: Vector3 = dp_raw as Vector3
			return {
				"ok": true,
				"position": Vector3(probe.x, dp.y + 0.02, probe.z),
				"normal": Vector3.UP,
				"kind": "table",
				"locked": false,
				"source": "head",
			}
	return {
		"ok": false,
		"position": Vector3(probe.x, TABLE_FALLBACK_Y, probe.z),
		"normal": Vector3.UP,
		"kind": "table_fallback",
		"locked": false,
		"source": "fallback",
	}


## Wall plane: active hand ray, then semantic surface/mesh, then head ray.
func _resolve_wall_surface(camera: Camera3D) -> Dictionary:
	var head_pos: Vector3 = _head_position(camera)
	var basis: Basis = _head_basis(camera)
	var forward: Vector3 = -basis.z
	var hand: Dictionary = _active_hand_ray()
	if bool(hand.get("valid", false)):
		var hand_origin: Vector3 = hand.get("origin", Vector3.ZERO)
		var hand_dir: Vector3 = hand.get("direction", Vector3.ZERO)
		if hand_dir.length_squared() > 0.000001:
			var hand_hit: Dictionary = _raycast_forward(hand_origin, hand_dir.normalized())
			var hand_placed: Dictionary = _wall_hit_to_placement(hand_hit, "hand")
			if not hand_placed.is_empty():
				return hand_placed
	var env_hit: Dictionary = _env_nearest_surface("wall", head_pos + forward * WALL_FALLBACK_DIST)
	if not env_hit.is_empty() and _surface_kind_matches(str(env_hit.get("kind", "")), "wall"):
		var en_raw: Variant = env_hit.get("normal", null)
		if en_raw is Vector3 and (en_raw as Vector3).length_squared() > 0.000001:
			var en: Vector3 = (en_raw as Vector3).normalized()
			var ep: Vector3 = env_hit.get("position", Vector3.ZERO)
			var to_user: Vector3 = head_pos - ep
			if to_user.dot(en) < 0.0:
				en = -en
			if absf(en.y) <= 0.5:
				var env_ext: Vector3 = env_hit.get("extents", Vector3.ZERO)
				var env_half: float = 0.0
				if env_ext.length_squared() > 0.000001:
					env_half = minf(env_ext.x, minf(env_ext.y, env_ext.z)) * 0.5
					if env_half > 0.6:
						env_half = 0.0
				return {
					"ok": true,
					"position": ep + en * (env_half + WALL_OFFSET_M),
					"normal": en,
					"kind": str(env_hit.get("kind", "wall")),
					"locked": true,
					"source": "environment",
				}
	var probe: Vector3 = head_pos + forward * WALL_FALLBACK_DIST
	var best: Dictionary = {}
	var best_dist: float = INF
	for surf in _env_semantic_surfaces():
		if not _surface_kind_matches(str(surf.get("kind", "")), "wall"):
			continue
		var sp: Vector3 = surf.get("position", Vector3.ZERO)
		var to_head: Vector3 = head_pos - sp
		to_head.y = 0.0
		if to_head.length_squared() < 0.0001:
			continue
		var dist: float = sp.distance_to(probe)
		if dist >= best_dist:
			continue
		best_dist = dist
		var inward: Vector3 = to_head.normalized()
		var surf_ext: Vector3 = surf.get("extents", Vector3.ZERO)
		var half_thick: float = 0.0
		if surf_ext.length_squared() > 0.000001:
			half_thick = minf(surf_ext.x, minf(surf_ext.y, surf_ext.z)) * 0.5
			if half_thick > 0.6:
				half_thick = 0.0
		best = {
			"ok": true,
			"position": sp + inward * (half_thick + WALL_OFFSET_M),
			"normal": inward,
			"kind": str(surf.get("kind", "wall")),
			"locked": true,
			"source": "semantic",
		}
	if not best.is_empty():
		return best
	var head_hit: Dictionary = _raycast_forward(head_pos, forward)
	var head_placed: Dictionary = _wall_hit_to_placement(head_hit, "head")
	if not head_placed.is_empty():
		return head_placed
	return {
		"ok": false,
		"position": head_pos + forward * WALL_FALLBACK_DIST,
		"normal": -forward,
		"kind": "wall_fallback",
		"locked": true,
		"source": "fallback",
	}


## Pushes a placement point out of DOOR/WINDOW (0.30 m) and HUMAN (0.60 m)
## keep-out zones using the semantic room blocks.
func _apply_keepout(world_pos: Vector3) -> Vector3:
	var out: Vector3 = world_pos
	for surf in _env_semantic_surfaces():
		var kind: String = _normalize_surface_kind(str(surf.get("kind", "")))
		var radius: float = -1.0
		if bool(surf.get("is_human", false)) or kind.contains("human") or kind.contains("person") or kind.contains("persona"):
			radius = KEEP_OUT_HUMAN_M
		elif kind.contains("door") or kind.contains("window") or kind.contains("puerta") or kind.contains("ventana"):
			radius = KEEP_OUT_DOOR_WINDOW_M
		if radius <= 0.0:
			continue
		var center: Vector3 = surf.get("position", Vector3.ZERO)
		var flat_delta: Vector3 = Vector3(out.x - center.x, 0.0, out.z - center.z)
		var dist: float = flat_delta.length()
		if dist >= radius:
			continue
		var push_dir: Vector3 = Vector3.FORWARD
		if dist > 0.001:
			push_dir = flat_delta / dist
		out += push_dir * (radius - dist + 0.02)
	return out


func _deictic_place_target(deictic: Dictionary, fallback: Vector3) -> Dictionary:
	if deictic.is_empty() or not bool(deictic.get("ok", false)):
		return {
			"ok": false,
			"position": fallback,
			"normal": Vector3.ZERO,
			"kind": "free",
			"locked": false,
			"source": "deictic_miss",
		}
	var pos_raw: Variant = deictic.get("world_point", fallback)
	var pos: Vector3 = fallback
	if pos_raw is Vector3:
		pos = pos_raw as Vector3
	var n_raw: Variant = deictic.get("normal", Vector3.ZERO)
	var normal: Vector3 = Vector3.ZERO
	if n_raw is Vector3 and (n_raw as Vector3).length_squared() > 0.000001:
		normal = (n_raw as Vector3).normalized()
		pos += normal * DEICTIC_PLACE_OFFSET_M
	var kind: String = str(deictic.get("surface_kind", ""))
	if kind.is_empty():
		kind = str(deictic.get("target_type", ""))
	var locked: bool = str(deictic.get("target_type", "")) == "surface"
	return {
		"ok": true,
		"position": pos,
		"normal": normal,
		"kind": kind,
		"locked": locked,
		"source": "deictic",
	}


## Resolves a placement spec to `{ok, position, normal, kind, locked, source}`.
func _resolve_place_target(place: String, camera: Camera3D, deictic: Dictionary = {}) -> Dictionary:
	var head_pos: Vector3 = _head_position(camera)
	var basis: Basis = _head_basis(camera)
	var forward: Vector3 = -basis.z
	var right: Vector3 = basis.x
	var up: Vector3 = basis.y
	var place_norm: String = normalize_text(place)
	if place_norm.is_empty():
		place_norm = "front"
	var result: Dictionary = {}
	if place_norm == "left":
		result = {"ok": true, "position": head_pos + right * -0.85 + forward * 0.5, "normal": -forward, "kind": "free", "locked": false, "source": "ergonomic"}
	elif place_norm == "right":
		result = {"ok": true, "position": head_pos + right * 0.85 + forward * 0.5, "normal": -forward, "kind": "free", "locked": false, "source": "ergonomic"}
	elif place_norm == "upper_left":
		result = {"ok": true, "position": head_pos + right * -0.85 + forward * 0.95 + up * 0.25, "normal": -forward, "kind": "free", "locked": false, "source": "ergonomic"}
	elif place_norm == "upper_right":
		result = {"ok": true, "position": head_pos + right * 0.85 + forward * 0.95 + up * 0.25, "normal": -forward, "kind": "free", "locked": false, "source": "ergonomic"}
	elif place_norm == "near_hand_left":
		result = {"ok": true, "position": head_pos + right * -0.45 + forward * 0.55, "normal": -forward, "kind": "free", "locked": false, "source": "ergonomic"}
	elif place_norm == "near_hand_right":
		result = {"ok": true, "position": head_pos + right * 0.45 + forward * 0.55, "normal": -forward, "kind": "free", "locked": false, "source": "ergonomic"}
	elif place_norm == "table" or place_norm == "snap_table" or place_norm == "mesa":
		result = _resolve_table_surface(camera)
	elif place_norm == "wall" or place_norm == "snap_wall" or place_norm == "pared":
		result = _resolve_wall_surface(camera)
	elif place_norm == "surface" or place_norm == "superficie" or place_norm == "deictic" or place_norm == "hovered" or place_norm == "point" or place_norm == "punto" or place_norm == "here" or place_norm == "aqui":
		result = _deictic_place_target(deictic, head_pos + forward * ERGONOMIC_DIST)
	else:
		result = {"ok": true, "position": head_pos + forward * ERGONOMIC_DIST, "normal": -forward, "kind": "free", "locked": false, "source": "ergonomic"}
	var pos_raw: Variant = result.get("position", head_pos + forward * ERGONOMIC_DIST)
	var pos: Vector3 = head_pos + forward * ERGONOMIC_DIST
	if pos_raw is Vector3:
		pos = pos_raw as Vector3
	result["position"] = _apply_keepout(pos)
	return result


func _lock_node_to_surface(node: Node3D, normal: Vector3, kind: String) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.set_meta(SURFACE_LOCKED_META, true)
	node.set_meta(SURFACE_KIND_META, kind)
	if normal.length_squared() > 0.000001:
		node.set_meta("surface_locked_normal", normal.normalized())
	var flat_normal: Vector3 = Vector3(normal.x, 0.0, normal.z)
	if flat_normal.length_squared() < 0.0025:
		return
	# Wall normals point into the room (toward the user), so the object's +Z
	# front must follow the normal to stay readable.
	var facing: Vector3 = flat_normal.normalized()
	if not node.is_inside_tree():
		return
	node.look_at(node.global_position + facing, Vector3.UP, true)


# --- T7: deferred voice queue (hand wins, voice waits) --------------------

func _queue_deferred(id: String, params: Dictionary) -> void:
	var now_ms: int = Time.get_ticks_msec()
	for entry in _deferred_queue:
		if str(entry.get("id", "")) == id:
			entry["params"] = params.duplicate(true)
			entry["queued_ms"] = now_ms
			entry["release_ms"] = -1
			return
	_deferred_queue.append({
		"id": id,
		"params": params.duplicate(true),
		"queued_ms": now_ms,
		"release_ms": -1,
	})


func get_deferred_count() -> int:
	return _deferred_queue.size()


## Applies voice actions that waited for the hand to release an object.
## Entries older than 3000 ms are discarded.
func process_deferred_queue(camera: Camera3D = null) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if _deferred_queue.is_empty():
		return results
	var registry: RefCounted = _registry
	if registry == null:
		_deferred_queue.clear()
		return results
	var now_ms: int = Time.get_ticks_msec()
	var pending: Array[Dictionary] = []
	for entry in _deferred_queue:
		var id: String = str(entry.get("id", ""))
		var queued_ms: int = int(entry.get("queued_ms", now_ms))
		if now_ms - queued_ms > DEFERRED_EXPIRE_MS:
			results.append({
				"ok": false,
				"id": id,
				"expired": true,
				"summary": "Acción diferida expirada",
			})
			continue
		var ent: Dictionary = registry.call("get_object", id)
		var node: Node = null
		if not ent.is_empty():
			var raw_node: Variant = ent.get("node", null)
			if raw_node is Node:
				node = raw_node as Node
		if node == null or not is_instance_valid(node):
			results.append({
				"ok": false,
				"id": id,
				"summary": "Objeto no disponible",
			})
			continue
		if _is_dragging(node):
			entry["release_ms"] = -1
			pending.append(entry)
			continue
		var release_ms: int = int(entry.get("release_ms", -1))
		if release_ms < 0:
			entry["release_ms"] = now_ms
			pending.append(entry)
			continue
		if now_ms - release_ms < VOICE_DEFER_GRACE_MS:
			pending.append(entry)
			continue
		var params: Dictionary = {}
		var raw_params: Variant = entry.get("params", {})
		if raw_params is Dictionary:
			params = (raw_params as Dictionary).duplicate(true)
		var res: Dictionary = _apply_manipulation(params, [id], camera, true)
		res["id"] = id
		res["deferred_applied"] = true
		results.append(res)
	_deferred_queue = pending
	return results


func _set_area_enabled_deep(node: Node, active: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Area3D:
		var area: Area3D = node as Area3D
		area.collision_layer = AREA_LAYER_ACTIVE if active else 0
		area.monitorable = active
	for child in node.get_children():
		_set_area_enabled_deep(child, active)


func _set_node_visible(node: Node, visible: bool) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node.has_method("set_panel_visible"):
		node.call("set_panel_visible", visible)
	elif node.has_method("set_menu_open"):
		node.call("set_menu_open", visible)
	elif node is CanvasItem:
		var ci: CanvasItem = node as CanvasItem
		ci.visible = visible
	elif node is Node3D:
		var n3d: Node3D = node as Node3D
		n3d.visible = visible
	if not visible:
		_set_area_enabled_deep(node, false)


func _capture_object_snapshot(id: String, registry: RefCounted) -> Dictionary:
	var ent: Dictionary = registry.call("get_object", id)
	if ent.is_empty():
		return {}
	var node: Node = ent.get("node", null)
	if not is_instance_valid(node):
		return {}
	var extra: Dictionary = ent.get("extra", {})
	var snap: Dictionary = {
		"id": id,
		"title": str(ent.get("title", "")),
	}
	if node.is_in_group("dynamic_spatial_object"):
		snap["dynamic"] = true
	if bool(extra.get("dynamic", false)):
		snap["dynamic"] = true
	var pinned: bool = bool(extra.get("pinned", false))
	if node.has_meta(PINNED_META):
		pinned = bool(node.get_meta(PINNED_META, false))
	snap["pinned"] = pinned
	snap["surface_locked"] = bool(node.get_meta(SURFACE_LOCKED_META, false))
	snap["surface_kind"] = str(node.get_meta(SURFACE_KIND_META, ""))
	if node is Node3D:
		var n3d: Node3D = node as Node3D
		snap["position"] = n3d.position
		snap["rotation"] = n3d.rotation
		snap["scale"] = n3d.scale
		snap["visible"] = bool(n3d.visible)
	elif node is CanvasItem:
		var ci: CanvasItem = node as CanvasItem
		snap["position"] = ci.position
		snap["rotation"] = float(ci.rotation)
		snap["scale"] = ci.scale
		snap["visible"] = bool(ci.visible)
	return snap


func _apply_snapshot(snap: Dictionary, registry: RefCounted, animate: bool = true) -> void:
	var id: String = str(snap.get("id", ""))
	if id.is_empty():
		return
	var ent: Dictionary = registry.call("get_object", id)
	if ent.is_empty():
		return
	var node: Node = ent.get("node", null)
	if not is_instance_valid(node):
		return
	var do_animate: bool = animate and _should_animate(node)
	if snap.has("pinned") and node.has_method("set_pinned"):
		node.call("set_pinned", bool(snap.get("pinned", false)))
	if snap.has("pinned"):
		node.set_meta(PINNED_META, bool(snap.get("pinned", false)))
	if snap.has("surface_locked"):
		node.set_meta(SURFACE_LOCKED_META, bool(snap.get("surface_locked", false)))
	if snap.has("surface_kind"):
		node.set_meta(SURFACE_KIND_META, str(snap.get("surface_kind", "")))
	if snap.has("visible"):
		_set_node_visible(node, bool(snap.get("visible", true)))
	if node is Node3D:
		var n3d: Node3D = node as Node3D
		if snap.has("position"):
			var pos: Vector3 = snap.get("position", Vector3.ZERO)
			if do_animate:
				VisionOSMotionScript.spring_to(n3d, "position", pos, DEFAULT_ANIMATE_DURATION)
			else:
				n3d.position = pos
		if snap.has("rotation") and not do_animate:
			var rot: Vector3 = snap.get("rotation", Vector3.ZERO)
			n3d.rotation = rot
		if snap.has("scale"):
			var scl: Vector3 = snap.get("scale", Vector3.ONE)
			if do_animate:
				VisionOSMotionScript.spring_to(n3d, "scale", scl, DEFAULT_ANIMATE_DURATION)
			else:
				n3d.scale = scl
	elif node is CanvasItem:
		var ci: CanvasItem = node as CanvasItem
		if snap.has("position"):
			var pos2: Vector2 = snap.get("position", Vector2.ZERO)
			ci.position = pos2
		if snap.has("rotation"):
			ci.rotation = float(snap.get("rotation", 0.0))
		if snap.has("scale"):
			var scl2: Vector2 = snap.get("scale", Vector2.ONE)
			ci.scale = scl2


func _should_animate(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	if not node.is_inside_tree():
		return false
	if Engine.get_main_loop() == null:
		return false
	return DisplayServer.get_name() != "headless"


func _mark_intent_for_id(id: String, registry: RefCounted) -> void:
	if id.is_empty():
		return
	var ent: Dictionary = registry.call("get_object", id)
	if ent.is_empty():
		return
	var raw_node: Variant = ent.get("node", null)
	if raw_node is Node and is_instance_valid(raw_node as Node):
		_mark_explicit_intent(raw_node as Node)


func _push_undo(ids: Array[String], registry: RefCounted) -> void:
	var snapshots: Array[Dictionary] = []
	for id in ids:
		var snap: Dictionary = _capture_object_snapshot(id, registry)
		if not snap.is_empty():
			snapshots.append(snap)
	if snapshots.is_empty():
		return
	var entry: Dictionary = {
		"snapshots": snapshots,
	}
	_undo_stack.append(entry)
	while _undo_stack.size() > MAX_HISTORY:
		_undo_stack.pop_front()
	_redo_stack.clear()


func undo() -> Dictionary:
	if _undo_stack.is_empty():
		return {
			"ok": false,
			"error": "Nothing to undo",
			"affected_ids": [],
		}
	var registry: RefCounted = _registry
	if registry == null:
		return {
			"ok": false,
			"error": "No registry configured",
			"affected_ids": [],
		}
	var entry: Dictionary = _undo_stack.pop_back()
	var snapshots_before: Array[Dictionary] = []
	for snap in entry.get("snapshots", []):
		var s: Dictionary = snap as Dictionary
		var before: Dictionary = _capture_object_snapshot(str(s.get("id", "")), registry)
		if not before.is_empty():
			snapshots_before.append(before)
		_apply_snapshot(s, registry, false)
		_mark_intent_for_id(str(s.get("id", "")), registry)
	if not snapshots_before.is_empty():
		var redo_entry: Dictionary = {
			"snapshots": snapshots_before,
		}
		_redo_stack.append(redo_entry)
		while _redo_stack.size() > MAX_HISTORY:
			_redo_stack.pop_front()
	var affected: Array[String] = []
	for snap in entry.get("snapshots", []):
		var s: Dictionary = snap as Dictionary
		affected.append(str(s.get("id", "")))
	return {
		"ok": true,
		"affected_ids": affected,
		"summary": "Undo applied to %d object(s)" % affected.size(),
		"undo_available": not _undo_stack.is_empty(),
		"redo_available": not _redo_stack.is_empty(),
		"undo_window_sec": UNDO_WINDOW_SEC,
	}


func redo() -> Dictionary:
	if _redo_stack.is_empty():
		return {
			"ok": false,
			"error": "Nothing to redo",
			"affected_ids": [],
		}
	var registry: RefCounted = _registry
	if registry == null:
		return {
			"ok": false,
			"error": "No registry configured",
			"affected_ids": [],
		}
	var entry: Dictionary = _redo_stack.pop_back()
	var snapshots_before: Array[Dictionary] = []
	for snap in entry.get("snapshots", []):
		var s: Dictionary = snap as Dictionary
		var before: Dictionary = _capture_object_snapshot(str(s.get("id", "")), registry)
		if not before.is_empty():
			snapshots_before.append(before)
		_apply_snapshot(s, registry, false)
		_mark_intent_for_id(str(s.get("id", "")), registry)
	if not snapshots_before.is_empty():
		var undo_entry: Dictionary = {
			"snapshots": snapshots_before,
		}
		_undo_stack.append(undo_entry)
		while _undo_stack.size() > MAX_HISTORY:
			_undo_stack.pop_front()
	var affected: Array[String] = []
	for snap in entry.get("snapshots", []):
		var s: Dictionary = snap as Dictionary
		affected.append(str(s.get("id", "")))
	return {
		"ok": true,
		"affected_ids": affected,
		"summary": "Redo applied to %d object(s)" % affected.size(),
		"undo_available": not _undo_stack.is_empty(),
		"redo_available": not _redo_stack.is_empty(),
		"undo_window_sec": UNDO_WINDOW_SEC,
	}


func get_undo_depth() -> int:
	return _undo_stack.size()


func get_redo_depth() -> int:
	return _redo_stack.size()


func _head_basis(camera: Camera3D) -> Basis:
	if is_instance_valid(camera):
		return camera.global_basis
	return Basis.IDENTITY


func _head_position(camera: Camera3D) -> Vector3:
	if is_instance_valid(camera):
		return camera.global_position
	return Vector3(0.0, 1.4, 0.0)


func _raycast_down(from_pos: Vector3) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = null
	if is_instance_valid(_host_node) and _host_node.is_inside_tree() and _host_node is Node3D:
		var hn: Node3D = _host_node as Node3D
		if hn.get_world_3d() != null:
			space = hn.get_world_3d().direct_space_state
	if space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from_pos, from_pos + Vector3.DOWN * 2.0)
	query.collision_mask = PHYSICS_LAYER_WORLD
	var result: Dictionary = space.intersect_ray(query)
	return result


func _raycast_forward(from_pos: Vector3, forward: Vector3) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = null
	if is_instance_valid(_host_node) and _host_node.is_inside_tree() and _host_node is Node3D:
		var hn: Node3D = _host_node as Node3D
		if hn.get_world_3d() != null:
			space = hn.get_world_3d().direct_space_state
	if space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from_pos, from_pos + forward * WALL_MAX_DIST)
	query.collision_mask = PHYSICS_LAYER_WORLD
	var result: Dictionary = space.intersect_ray(query)
	return result


func _compute_place_position(place: String, camera: Camera3D, deictic: Dictionary = {}) -> Vector3:
	var target: Dictionary = _resolve_place_target(place, camera, deictic)
	var pos_raw: Variant = target.get("position", _head_position(camera))
	var pos: Vector3 = _head_position(camera)
	if pos_raw is Vector3:
		pos = pos_raw as Vector3
	return pos


func _resolve_scale_target(scale_arg: Variant) -> float:
	if scale_arg is float or scale_arg is int:
		return clampf(float(scale_arg), 0.40, 2.40)
	var s: String = str(scale_arg).strip_edges().to_lower()
	if s.is_valid_float():
		return clampf(float(s), 0.40, 2.40)
	if s == "larger":
		return 1.22
	if s == "smaller":
		return 0.82
	if s == "compact":
		return 0.72
	if s == "medium":
		return 1.0
	if s == "cinema":
		return 1.65
	if s == "hero":
		return 1.4
	return 1.0


func _apply_aspect(node: Node, aspect: String) -> bool:
	var mode: String = aspect.strip_edges().to_lower()
	if mode == "":
		return false
	if node.has_method("set_panel_aspect"):
		node.call("set_panel_aspect", mode)
		return true
	if node is Node3D:
		var n3d: Node3D = node as Node3D
		var current: Vector3 = n3d.scale
		var uniform: float = (current.x + current.y + current.z) / 3.0
		if uniform < 0.001:
			uniform = 1.0
		var factor: Vector3 = Vector3.ONE
		if mode == "wide":
			factor = Vector3(1.16, 0.90, 1.0)
		elif mode == "tall":
			factor = Vector3(0.88, 1.18, 1.0)
		elif mode == "square":
			factor = Vector3(1.0, 1.0, 1.0)
		n3d.scale = Vector3(uniform * factor.x, uniform * factor.y, uniform * factor.z)
		return true
	return false


func manipulate(params: Dictionary, camera: Camera3D = null, record_undo: bool = true) -> Dictionary:
	var registry: RefCounted = _registry
	if registry == null:
		return {
			"ok": false,
			"error": "No registry configured",
			"affected_ids": [],
		}
	var target_ref: String = str(params.get("target", ""))
	var ids: Array[String] = registry.call("resolve_target_ids", target_ref, camera)
	if ids.is_empty():
		return {
			"ok": false,
			"error": "No objects resolved for target: %s" % target_ref,
			"affected_ids": [],
		}
	var actionable: Array[String] = []
	var dragging: Array[String] = []
	for id in ids:
		var ent: Dictionary = registry.call("get_object", id)
		if ent.is_empty():
			continue
		var node: Node = ent.get("node", null)
		if not is_instance_valid(node):
			continue
		if _is_dragging(node):
			dragging.append(id)
			continue
		actionable.append(id)
	if not dragging.is_empty():
		for did in dragging:
			_queue_deferred(did, params)
		if actionable.is_empty():
			return {
				"ok": true,
				"deferred_to_hand": true,
				"affected_ids": [],
				"skipped_ids": dragging,
				"summary": "Esperando a que sueltes el objeto para aplicar el cambio",
			}
	var result: Dictionary = _apply_manipulation(params, actionable, camera, record_undo)
	if not dragging.is_empty():
		result["deferred_to_hand"] = true
		result["skipped_ids"] = dragging
		result["summary"] = "%s (%d en espera de tu mano)" % [
			str(result.get("summary", "")),
			dragging.size(),
		]
	return result


func _apply_manipulation(params: Dictionary, ids: Array[String], camera: Camera3D = null, record_undo: bool = true) -> Dictionary:
	var registry: RefCounted = _registry
	if registry == null:
		return {
			"ok": false,
			"error": "No registry configured",
			"affected_ids": [],
		}
	var animate: bool = bool(params.get("animate", true))
	if DisplayServer.get_name() == "headless":
		animate = false
	var action: String = str(params.get("action", "")).strip_edges().to_lower()
	var wants_snap_wall: bool = action in ["snap_wall", "snap_to_wall"]
	var wants_snap_table: bool = action in ["snap_table", "snap_to_table"]
	var wants_open: bool = action in ["open", "show"]
	var wants_close: bool = action in ["close", "hide"]
	var wants_toggle: bool = action in ["toggle"]
	var wants_focus: bool = action in ["focus"]
	var wants_pin: bool = action in ["pin"]
	var wants_unpin: bool = action in ["unpin"]
	var wants_delete: bool = action in ["delete"]
	var wants_move: bool = action in ["move", "place"] or wants_snap_wall or wants_snap_table
	var relative_to: String = normalize_text(str(params.get("relative_to", "")))
	var place_spec: String = ""
	if params.has("place"):
		place_spec = str(params.get("place", "front")).strip_edges().to_lower()
	elif wants_snap_wall:
		place_spec = "wall"
	elif wants_snap_table:
		place_spec = "table"
	elif wants_move:
		place_spec = "front"
	if place_spec.is_empty() and not relative_to.is_empty():
		if relative_to == "wall" or relative_to == "table" or relative_to == "hovered" or relative_to == "surface":
			place_spec = relative_to
		elif wants_move:
			place_spec = "front"
	if params.has("distance_m") and wants_move and not place_spec.is_empty():
		var distance_m: float = float(params.get("distance_m", 0.0))
		if distance_m > 0.05 and (place_spec == "front" or relative_to == "head" or relative_to == "world"):
			params = params.duplicate(true)
			params["_place_distance_m"] = clampf(distance_m, 0.35, 3.2)
	var wants_place: bool = not place_spec.is_empty()
	var effective_scale: Variant = null
	if params.has("scale_factor"):
		effective_scale = params.get("scale_factor")
	elif params.has("scale"):
		effective_scale = params.get("scale")
	var has_yaw: bool = params.has("rotate_yaw_deg") or params.has("yaw_deg")
	var yaw_deg: float = float(params.get("rotate_yaw_deg", params.get("yaw_deg", 0.0)))
	var wants_scale: bool = action in ["scale", "resize"] or effective_scale != null
	var wants_rotate: bool = action in ["rotate"] or has_yaw
	if params.has("pinned") and not wants_pin and not wants_unpin:
		if bool(params.get("pinned", false)):
			wants_pin = true
		else:
			wants_unpin = true
	var wants_face_user: bool = bool(params.get("face_user", false))
	var deictic: Dictionary = {}
	if _target_needs_deictic(str(params.get("target", ""))) or _target_needs_deictic(relative_to) or place_spec == "surface" or place_spec == "hovered":
		var hand_ray: Dictionary = _active_hand_ray()
		var hand_origin: Vector3 = hand_ray.get("origin", Vector3.ZERO)
		var hand_dir: Vector3 = hand_ray.get("direction", Vector3.ZERO)
		var raw_deictic: Variant = registry.call("resolve_deictic_target", camera, hand_origin, hand_dir)
		if raw_deictic is Dictionary:
			deictic = raw_deictic as Dictionary
	var place_target: Dictionary = {}
	if wants_place and not place_spec.begins_with("beside:"):
		place_target = _resolve_place_target(place_spec, camera, deictic)
	var affected: Array[String] = []
	if record_undo and not ids.is_empty():
		_push_undo(ids, registry)
	for id in ids:
		var ent2: Dictionary = registry.call("get_object", id)
		if ent2.is_empty():
			continue
		var node2: Node = ent2.get("node", null)
		if not is_instance_valid(node2):
			continue
		affected.append(id)
		var did_mutate: bool = false
		var do_animate: bool = animate and _should_animate(node2)
		var current_visible: bool = true
		if node2 is Node3D:
			var n3d0: Node3D = node2 as Node3D
			current_visible = bool(n3d0.visible)
		elif node2 is CanvasItem:
			var ci0: CanvasItem = node2 as CanvasItem
			current_visible = bool(ci0.visible)
		var needs_visible: bool = current_visible
		if wants_open or wants_focus:
			needs_visible = true
		if wants_close:
			needs_visible = false
		if wants_toggle:
			needs_visible = not current_visible
		if (wants_place or wants_move or wants_scale or wants_rotate) and (wants_open or not wants_close) and not current_visible:
			needs_visible = true
		if needs_visible != current_visible:
			_set_node_visible(node2, needs_visible)
			did_mutate = true
		if wants_pin or wants_unpin:
			var pinned: bool = wants_pin
			if node2.has_method("set_pinned"):
				node2.call("set_pinned", pinned)
			node2.set_meta(PINNED_META, pinned)
			registry.call("set_pinned", id, pinned)
			did_mutate = true
		if wants_focus:
			registry.call("set_focused", id)
			did_mutate = true
		if wants_delete:
			var is_dynamic: bool = node2.is_in_group("dynamic_spatial_object")
			var extra2: Dictionary = ent2.get("extra", {})
			if bool(extra2.get("dynamic", false)):
				is_dynamic = true
			if is_dynamic:
				_mark_explicit_intent(node2)
				registry.call("unregister_object", id)
				node2.queue_free()
		if wants_face_user and node2 is Node3D:
			var n3d1: Node3D = node2 as Node3D
			var look_target: Vector3 = _head_position(camera)
			if node2.is_inside_tree() and n3d1.global_position.distance_to(look_target) > 0.01:
				n3d1.look_at(look_target, Vector3.UP, true)
				did_mutate = true
		if wants_scale and effective_scale != null:
			var target_scale: float = _resolve_scale_target(effective_scale)
			if node2 is Node3D:
				var n3d2: Node3D = node2 as Node3D
				var new_scale: Vector3 = n3d2.scale.normalized() * target_scale
				if new_scale.length() < 0.001:
					new_scale = Vector3.ONE * target_scale
				if do_animate:
					VisionOSMotionScript.spring_to(n3d2, "scale", new_scale, DEFAULT_ANIMATE_DURATION)
				else:
					n3d2.scale = new_scale
				did_mutate = true
		if params.has("aspect"):
			if _apply_aspect(node2, str(params.get("aspect", ""))):
				did_mutate = true
		if wants_rotate and has_yaw:
			var relative_yaw: bool = bool(params.get("rotate_relative", true))
			if node2 is Node3D:
				var n3d3: Node3D = node2 as Node3D
				if relative_yaw:
					n3d3.rotation.y = n3d3.rotation.y + deg_to_rad(yaw_deg)
				else:
					n3d3.rotation.y = deg_to_rad(yaw_deg)
				did_mutate = true
		if params.has("move_delta") and node2 is Node3D:
			var delta: Dictionary = params.get("move_delta", {})
			var right_m: float = float(delta.get("right_m", 0.0))
			var up_m: float = float(delta.get("up_m", 0.0))
			var closer_m: float = float(delta.get("closer_m", 0.0))
			var cam_basis: Basis = _head_basis(camera)
			var world_delta: Vector3 = cam_basis.x * right_m + cam_basis.y * up_m + (-cam_basis.z) * closer_m
			var n3d4: Node3D = node2 as Node3D
			var new_pos: Vector3 = n3d4.position + _world_delta_to_local(n3d4, world_delta)
			if do_animate:
				VisionOSMotionScript.spring_to(n3d4, "position", new_pos, DEFAULT_ANIMATE_DURATION)
			else:
				n3d4.position = new_pos
			did_mutate = true
		if wants_place and node2 is Node3D:
			var target_pos: Vector3 = Vector3.ZERO
			var target_normal: Vector3 = Vector3.ZERO
			var target_kind: String = "free"
			var target_locked: bool = false
			if place_spec.begins_with("beside:"):
				var head_pos_b: Vector3 = _head_position(camera)
				target_pos = head_pos_b + (-_head_basis(camera).z) * ERGONOMIC_DIST
				target_normal = -(-_head_basis(camera).z)
				var beside_id: String = place_spec.substr("beside:".length()).strip_edges()
				var beside_ids: Array[String] = registry.call("resolve_target_ids", beside_id, camera)
				if not beside_ids.is_empty():
					var ref_ent: Dictionary = registry.call("get_object", beside_ids[0])
					var ref_node: Node = ref_ent.get("node", null)
					if is_instance_valid(ref_node) and ref_node is Node3D:
						var ref_n3d: Node3D = ref_node as Node3D
						var offset: Vector3 = _head_basis(camera).x * 0.95
						target_pos = ref_n3d.global_position + offset
			else:
				var raw_pos: Variant = place_target.get("position", _head_position(camera))
				if raw_pos is Vector3:
					target_pos = raw_pos as Vector3
				if params.has("_place_distance_m"):
					var head_pos_p: Vector3 = _head_position(camera)
					var forward_p: Vector3 = -_head_basis(camera).z
					target_pos = head_pos_p + forward_p * float(params.get("_place_distance_m", ERGONOMIC_DIST))
					target_pos = _apply_keepout(target_pos)
				var raw_normal: Variant = place_target.get("normal", Vector3.ZERO)
				if raw_normal is Vector3:
					target_normal = raw_normal as Vector3
				target_kind = str(place_target.get("kind", "free"))
				target_locked = bool(place_target.get("locked", false))
			var n3d5: Node3D = node2 as Node3D
			var local_pos: Vector3 = _world_to_local(n3d5, target_pos)
			if do_animate:
				VisionOSMotionScript.spring_to(n3d5, "position", local_pos, DEFAULT_ANIMATE_DURATION)
			else:
				n3d5.position = local_pos
			did_mutate = true
			if target_locked and (wants_snap_wall or wants_snap_table or place_spec == "surface" or place_spec == "wall" or place_spec == "table"):
				_lock_node_to_surface(n3d5, target_normal, target_kind)
		if did_mutate:
			_mark_explicit_intent(node2)
	return {
		"ok": true,
		"affected_ids": affected,
		"skipped_ids": [],
		"summary": "%d object(s) %s" % [affected.size(), action],
		"undo_available": not _undo_stack.is_empty(),
		"undo_window_sec": UNDO_WINDOW_SEC,
		"intent_suspend_ms": AUTO_SUSPEND_AFTER_INTENT_MS,
	}


func _world_to_local(node: Node3D, world_pos: Vector3) -> Vector3:
	if node == null or not node.is_inside_tree():
		return world_pos
	var parent: Node3D = node.get_parent_node_3d()
	if parent == null:
		return world_pos
	return parent.global_transform.affine_inverse() * world_pos


func _world_delta_to_local(node: Node3D, world_delta: Vector3) -> Vector3:
	if node == null or not node.is_inside_tree():
		return world_delta
	var parent: Node3D = node.get_parent_node_3d()
	if parent == null:
		return world_delta
	return parent.global_transform.basis.inverse() * world_delta


func _play_voice_response(at_pos: Vector3 = Vector3.ZERO) -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return
	var tree: SceneTree = loop as SceneTree
	SpatialAudioScript.play_voice_response(tree, at_pos)


func _visible_entries(registry: RefCounted) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = registry.call("list_objects", true)
	if not (raw is Array):
		return out
	var arr: Array = raw as Array
	for e in arr:
		var ent: Dictionary = e as Dictionary
		var node: Node = ent.get("node", null)
		if not is_instance_valid(node):
			continue
		if not (node is Node3D):
			continue
		if not bool((node as Node3D).visible):
			continue
		out.append(ent)
	return out


func _node_of(ent: Dictionary) -> Node3D:
	var node: Node = ent.get("node", null)
	if is_instance_valid(node) and node is Node3D:
		return node as Node3D
	return null


func _place_node(node: Node3D, target_pos: Vector3, target_scale: float, animate: bool) -> void:
	var do_animate: bool = animate and _should_animate(node)
	var current: Vector3 = node.scale
	var uniform: float = (current.x + current.y + current.z) / 3.0
	if uniform < 0.001:
		uniform = 1.0
	var new_scale: Vector3 = Vector3(uniform, uniform, uniform) * target_scale
	var local_target: Vector3 = _world_to_local(node, target_pos)
	if do_animate:
		VisionOSMotionScript.spring_to(node, "position", local_target, DEFAULT_ANIMATE_DURATION)
		VisionOSMotionScript.spring_to(node, "scale", new_scale, DEFAULT_ANIMATE_DURATION)
	else:
		node.position = local_target
		node.scale = new_scale


func _dim_node(node: Node, dimmed: bool) -> void:
	if node.has_method("set_focus_dim"):
		node.call("set_focus_dim", dimmed)


func arrange_workspace(mode: String, params: Dictionary = {}, camera: Camera3D = null) -> Dictionary:
	var registry: RefCounted = _registry
	if registry == null:
		return {
			"ok": false,
			"error": "No registry configured",
			"affected_ids": [],
		}
	var mode_norm: String = normalize_text(mode)
	var animate: bool = bool(params.get("animate", true))
	if DisplayServer.get_name() == "headless":
		animate = false
	if mode_norm == "undo":
		return undo()
	if mode_norm == "redo":
		return redo()
	var head_pos: Vector3 = _head_position(camera)
	var basis: Basis = _head_basis(camera)
	var forward: Vector3 = -basis.z
	var right: Vector3 = basis.x
	var visible: Array[Dictionary] = _visible_entries(registry)
	var affected: Array[String] = []
	var arrange_ids: Array[String] = []
	for ent_pre: Dictionary in visible:
		var id_pre: String = str(ent_pre.get("id", ""))
		if not id_pre.is_empty():
			arrange_ids.append(id_pre)
	if not arrange_ids.is_empty():
		_push_undo(arrange_ids, registry)
	if mode_norm == "arc":
		var count: int = visible.size()
		if count == 0:
			return {"ok": false, "error": "No visible objects to arrange", "affected_ids": []}
		var spread: float = deg_to_rad(50.0)
		for i in count:
			var ent: Dictionary = visible[i]
			var node: Node3D = _node_of(ent)
			if node == null:
				continue
			if _is_dragging(node):
				continue
			var t: float = 0.0
			if count > 1:
				t = float(i) / float(count - 1)
			var angle: float = -spread + spread * 2.0 * t
			var pos: Vector3 = head_pos + forward * (ERGONOMIC_DIST * cos(angle)) + right * (ERGONOMIC_DIST * sin(angle))
			pos.y = head_pos.y - 0.05
			_place_node(node, pos, 1.0, animate)
			affected.append(str(ent.get("id", "")))
	elif mode_norm == "focus_mode":
		var hero_id: String = ""
		var target_ref: String = str(params.get("target", ""))
		if not target_ref.is_empty():
			var hero_ids: Array[String] = registry.call("resolve_target_ids", target_ref, camera)
			if not hero_ids.is_empty():
				hero_id = hero_ids[0]
		if hero_id.is_empty():
			var focused: String = str(registry.call("get_focused_id"))
			if not focused.is_empty():
				hero_id = focused
		var hero_ent: Dictionary = {}
		if not hero_id.is_empty():
			hero_ent = registry.call("get_object", hero_id)
		if hero_ent.is_empty() and not visible.is_empty():
			hero_ent = visible[0]
			hero_id = str(hero_ent.get("id", ""))
		if hero_ent.is_empty():
			return {"ok": false, "error": "No hero object for focus mode", "affected_ids": []}
		var hero_node: Node3D = _node_of(hero_ent)
		if hero_node != null and not _is_dragging(hero_node):
			var hero_pos: Vector3 = head_pos + forward * 1.10
			hero_pos.y = head_pos.y - 0.02
			_place_node(hero_node, hero_pos, 1.18, animate)
			_dim_node(hero_node, false)
			affected.append(str(hero_ent.get("id", "")))
		for ent in visible:
			var id: String = str(ent.get("id", ""))
			if id == hero_id:
				continue
			var node: Node3D = _node_of(ent)
			if node == null:
				continue
			if _is_dragging(node):
				continue
			var push: Vector3 = node.global_position + forward * -0.35
			_place_node(node, push, 0.88, animate)
			_dim_node(node, true)
			affected.append(id)
	elif mode_norm == "side_by_side":
		var chosen: Array[Dictionary] = []
		var target_ref2: String = str(params.get("target", ""))
		if not target_ref2.is_empty():
			var sel: Array[String] = registry.call("resolve_target_ids", target_ref2, camera)
			for sid in sel:
				var ent2: Dictionary = registry.call("get_object", sid)
				if not ent2.is_empty() and _node_of(ent2) != null:
					chosen.append(ent2)
		if chosen.is_empty():
			for ent3 in visible:
				if str(ent3.get("kind", "")) == "window":
					chosen.append(ent3)
					if chosen.size() >= 2:
						break
		if chosen.is_empty():
			for ent4 in visible:
				chosen.append(ent4)
				if chosen.size() >= 2:
					break
		if chosen.is_empty():
			return {"ok": false, "error": "No windows to place side by side", "affected_ids": []}
		var spacing: float = 0.55
		for i in chosen.size():
			var ent5: Dictionary = chosen[i]
			var node2: Node3D = _node_of(ent5)
			if node2 == null:
				continue
			if _is_dragging(node2):
				continue
			var offset: float = 0.0
			if chosen.size() > 1:
				offset = -spacing + spacing * 2.0 * (float(i) / float(chosen.size() - 1))
			var pos2: Vector3 = head_pos + forward * ERGONOMIC_DIST + right * offset
			pos2.y = head_pos.y - 0.02
			_place_node(node2, pos2, 1.0, animate)
			affected.append(str(ent5.get("id", "")))
	elif mode_norm == "tabletop":
		var table_surface: Dictionary = _resolve_table_surface(camera)
		var table_y: float = TABLE_FALLBACK_Y
		var table_pos_raw: Variant = table_surface.get("position", Vector3.ZERO)
		if table_pos_raw is Vector3:
			table_y = (table_pos_raw as Vector3).y
		var picked: Array[Dictionary] = []
		for ent6 in visible:
			var kind: String = str(ent6.get("kind", ""))
			if kind == "volume" or kind == "artifact":
				picked.append(ent6)
		if picked.is_empty():
			picked = visible
		if picked.is_empty():
			return {"ok": false, "error": "Nothing to snap onto the table", "affected_ids": []}
		var cols: int = 3
		for i in picked.size():
			var ent7: Dictionary = picked[i]
			var node3: Node3D = _node_of(ent7)
			if node3 == null:
				continue
			if _is_dragging(node3):
				continue
			var cx: int = i % cols
			var cz: int = int(floor(float(i) / float(cols)))
			var pos3: Vector3 = head_pos + forward * ERGONOMIC_DIST + right * (float(cx) * 0.55 - 0.55) + Vector3(0.0, 0.0, float(cz) * 0.45)
			pos3.y = table_y
			_place_node(node3, pos3, 1.0, animate)
			affected.append(str(ent7.get("id", "")))
	elif mode_norm == "clear_desk":
		for ent8 in visible:
			var id2: String = str(ent8.get("id", ""))
			var node4: Node3D = _node_of(ent8)
			if node4 == null:
				continue
			if _is_dragging(node4):
				continue
			var extra: Dictionary = ent8.get("extra", {})
			var pinned: bool = bool(extra.get("pinned", false))
			if node4.has_meta(PINNED_META):
				pinned = bool(node4.get_meta(PINNED_META, false))
			if pinned:
				continue
			_set_node_visible(node4, false)
			affected.append(id2)
	else:
		return {
			"ok": false,
			"error": "Unknown arrange mode: %s" % mode,
			"affected_ids": [],
		}
	return {
		"ok": true,
		"affected_ids": affected,
		"summary": "%s applied to %d object(s)" % [mode_norm, affected.size()],
	}


const TARGET_CUES_NORM := [
	"spatial lab", "escaneo", "transcripcion", "orquestador", "preview",
	"navegador", "browser", "codigo", "studio", "mapa", "imagen",
	"orbe", "nota", "volumen", "web", "todo", "todas",
]


func _extract_target(norm: String) -> String:
	for cue in TARGET_CUES_NORM:
		if norm.contains(cue):
			return cue
	return ""


func _extract_action(norm: String) -> Dictionary:
	var result: Dictionary = {
		"action": "",
		"scale": null,
		"has_scale": false,
		"place": "",
		"rotate_yaw_deg": 0.0,
		"has_rotate": false,
		"face_user": false,
		"pin": false,
	}
	if norm.contains("deshacer") or norm.contains("undo"):
		result["action"] = "undo"
		return result
	if norm.contains("rehacer") or norm.contains("redo"):
		result["action"] = "redo"
		return result
	if norm.contains("modo foco") or norm.contains("focus mode"):
		result["action"] = "focus_mode"
		return result
	if norm.contains("lado a lado") or norm.contains("side by side"):
		result["action"] = "side_by_side"
		return result
	if norm.contains("enfoca") or norm.contains("enfocar") or norm.contains("focaliza"):
		result["action"] = "focus"
	elif norm.contains("desfija") or norm.contains("desfijar"):
		result["action"] = "unpin"
	elif norm.contains("fija") or norm.contains("fijar") or norm.contains("ancla"):
		result["action"] = "pin"
	elif norm.contains("elimina") or norm.contains("eliminar") or norm.contains("borra") or norm.contains("borrar"):
		result["action"] = "delete"
	elif norm.contains("abre") or norm.contains("abri") or norm.contains("muestra") or norm.contains("mostra") or norm.contains("abrelo"):
		result["action"] = "open"
	elif norm.contains("cierra") or norm.contains("cerra") or norm.contains("oculta"):
		result["action"] = "close"
	elif norm.contains("agranda") or norm.contains("agrandar") or norm.contains("amplia") or norm.contains("acerca"):
		result["action"] = "scale"
		result["scale"] = "larger"
		result["has_scale"] = true
	elif norm.contains("achica") or norm.contains("achicar") or norm.contains("reduce") or norm.contains("aleja") or norm.contains("reduc"):
		result["action"] = "scale"
		result["scale"] = "smaller"
		result["has_scale"] = true
	elif norm.contains("escala") or norm.contains("escalar"):
		result["action"] = "scale"
		result["scale"] = "medium"
		result["has_scale"] = true
	elif norm.contains("gira") or norm.contains("rota") or norm.contains("girar"):
		result["action"] = "rotate"
	elif norm.contains("orienta") or norm.contains("mirame") or norm.contains("mira"):
		result["action"] = "face_user"
		result["face_user"] = true
	elif norm.contains("mueve") or norm.contains("move") or norm.contains("desplaza") or norm.contains("lleva"):
		result["action"] = "move"
	elif norm.contains("pon") or norm.contains("pone") or norm.contains("coloca") or norm.contains("trae") or norm.contains("llama"):
		result["action"] = "place"
		result["place"] = "front"
	if str(result.get("place", "")) == "":
		if norm.contains("mesa") or norm.contains("table"):
			result["place"] = "table"
		elif norm.contains("pared") or norm.contains("wall") or norm.contains("pega") or norm.contains("apoya"):
			result["place"] = "wall"
		elif norm.contains("superficie") or norm.contains("surface") or norm.contains("aqui") or norm.contains("aca") or norm.contains("alli"):
			result["place"] = "surface"
		elif norm.contains("izquierda") or norm.contains("left"):
			result["place"] = "left"
		elif norm.contains("derecha") or norm.contains("right"):
			result["place"] = "right"
		elif norm.contains("arriba") or norm.contains("superior"):
			result["place"] = "upper_left"
		elif norm.contains("frente") or norm.contains("front") or norm.contains("delante"):
			result["place"] = "front"
	if norm.contains("compacto"):
		result["action"] = "scale"
		result["scale"] = "compact"
		result["has_scale"] = true
	elif norm.contains("mediano") or norm.contains("normal"):
		result["action"] = "scale"
		result["scale"] = "medium"
		result["has_scale"] = true
	elif norm.contains("cine"):
		result["action"] = "scale"
		result["scale"] = "cinema"
		result["has_scale"] = true
	elif norm.contains("hero"):
		result["action"] = "scale"
		result["scale"] = "hero"
		result["has_scale"] = true
	var number: float = _extract_number(norm)
	var scale_words: bool = norm.contains("escala") or norm.contains("escalar") or norm.contains("tamano") or norm.contains("size")
	if scale_words and number > 0.0:
		result["scale"] = number
		result["has_scale"] = true
		result["action"] = "scale"
	if norm.contains("grado") or norm.contains("degree"):
		result["has_rotate"] = true
		result["rotate_yaw_deg"] = number
		if str(result.get("action", "")) != "rotate":
			result["action"] = "rotate"
	return result


func _extract_number(norm: String) -> float:
	var best: float = 0.0
	var digits: String = ""
	var has_dot: bool = false
	for i in norm.length():
		var ch: String = norm[i]
		if ch >= "0" and ch <= "9":
			digits += ch
		elif ch == "." and digits != "" and not has_dot:
			digits += ch
			has_dot = true
		else:
			if digits != "":
				var value: float = float(digits)
				if value > best:
					best = value
			digits = ""
			has_dot = false
	if digits != "":
		var value2: float = float(digits)
		if value2 > best:
			best = value2
	return best


func parse_and_execute_voice(utterance: String, camera: Camera3D = null, animate: bool = true) -> Dictionary:
	var norm: String = normalize_text(utterance)
	if norm.is_empty():
		return {
			"handled": false,
			"ok": false,
			"summary": "",
			"affected_ids": [],
		}
	if not looks_like_spatial_command(utterance):
		return {
			"handled": false,
			"ok": false,
			"summary": "",
			"affected_ids": [],
		}
	if norm.contains("arco") or norm.contains("arc"):
		var arc_res: Dictionary = arrange_workspace("arc", {"animate": animate}, camera)
		return {
			"handled": true,
			"ok": bool(arc_res.get("ok", false)),
			"summary": str(arc_res.get("summary", "")),
			"affected_ids": arc_res.get("affected_ids", []),
			"undo_available": not _undo_stack.is_empty(),
			"undo_window_sec": UNDO_WINDOW_SEC,
		}
	var parsed: Dictionary = _extract_action(norm)
	var action: String = str(parsed.get("action", ""))
	if action.is_empty():
		return {
			"handled": false,
			"ok": false,
			"summary": "",
			"affected_ids": [],
		}
	if action == "undo":
		var undo_res: Dictionary = undo()
		return {
			"handled": true,
			"ok": bool(undo_res.get("ok", false)),
			"summary": str(undo_res.get("summary", undo_res.get("error", ""))),
			"affected_ids": undo_res.get("affected_ids", []),
			"undo_available": bool(undo_res.get("undo_available", false)),
			"undo_window_sec": float(undo_res.get("undo_window_sec", UNDO_WINDOW_SEC)),
		}
	if action == "redo":
		var redo_res: Dictionary = redo()
		return {
			"handled": true,
			"ok": bool(redo_res.get("ok", false)),
			"summary": str(redo_res.get("summary", redo_res.get("error", ""))),
			"affected_ids": redo_res.get("affected_ids", []),
			"undo_available": bool(redo_res.get("undo_available", false)),
			"undo_window_sec": float(redo_res.get("undo_window_sec", UNDO_WINDOW_SEC)),
		}
	if action == "focus_mode" or action == "side_by_side":
		var mode_res: Dictionary = arrange_workspace(action, {"animate": animate}, camera)
		return {
			"handled": true,
			"ok": bool(mode_res.get("ok", false)),
			"summary": str(mode_res.get("summary", mode_res.get("error", ""))),
			"affected_ids": mode_res.get("affected_ids", []),
			"undo_available": not _undo_stack.is_empty(),
			"undo_window_sec": UNDO_WINDOW_SEC,
		}
	var target: String = _extract_target(norm)
	var params: Dictionary = {
		"target": target,
		"action": action,
		"animate": animate,
	}
	if target.is_empty() and _target_needs_deictic(norm):
		params["target"] = "this"
	if parsed.has("scale") and parsed.get("scale") != null:
		params["scale"] = parsed.get("scale")
	if str(parsed.get("place", "")) != "":
		params["place"] = parsed.get("place")
	if bool(parsed.get("has_rotate", false)):
		params["rotate_yaw_deg"] = float(parsed.get("rotate_yaw_deg", 0.0))
	if bool(parsed.get("face_user", false)):
		params["face_user"] = true
	var res: Dictionary = manipulate(params, camera, true)
	if bool(res.get("ok", false)):
		_play_voice_response()
	var out: Dictionary = {
		"handled": true,
		"ok": bool(res.get("ok", false)),
		"summary": str(res.get("summary", res.get("error", ""))),
		"affected_ids": res.get("affected_ids", []),
		"undo_available": bool(res.get("undo_available", false)),
		"undo_window_sec": float(res.get("undo_window_sec", UNDO_WINDOW_SEC)),
	}
	if bool(res.get("deferred_to_hand", false)):
		out["deferred_to_hand"] = true
		out["skipped_ids"] = res.get("skipped_ids", [])
	return out
