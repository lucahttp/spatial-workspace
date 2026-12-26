extends RefCounted
## Deterministic, offline-friendly Spanish/English intent parser for the Orb.
## Used before any LLM so core workspace voice flows work without network.

const ACCENT_MAP := {
	"á": "a", "à": "a", "ä": "a", "â": "a",
	"é": "e", "è": "e", "ë": "e", "ê": "e",
	"í": "i", "ì": "i", "ï": "i", "î": "i",
	"ó": "o", "ò": "o", "ö": "o", "ô": "o",
	"ú": "u", "ù": "u", "ü": "u", "û": "u",
	"ñ": "n", "ç": "c",
	"¿": " ", "?": " ", "¡": " ", "!": " ", ".": " ", ",": " ", ";": " ", ":": " ",
}

const CONFIRM_PHRASES := [
	"dale", "confirma", "confirmar", "confirmalo", "confirmame", "listo", "hacelo", "hazlo",
	"si", "ok", "okay", "de una", "adelante", "correcto", "perfecto", "va", "vamos",
	"mandale", "tiralo", "hace", "hacete", "afirmativo", "yes", "confirm", "do it", "go ahead",
]

const CANCEL_PHRASES := [
	"cancelar", "cancela", "cancelalo", "cancelame", "no", "nope", "parar", "para", "stop",
	"dejalo", "olvidalo", "olvidate", "descartar", "descartalo", "atras", "volve", "cancel",
	"abort", "abortar", "nunca",
]

const SEARCH_VERBS := [
	"busc", "trae", "traer", "traeme", "encontr", "encontra", "encontrame", "baja", "bajame",
	"descarg", "descarga", "descargame", "mostra", "mostrame", "consegui", "conseguime", "search", "find", "fetch",
]

const BUILD_VERBS := [
	"arm", "arma", "armame", "crea", "creame", "crear", "hace", "hacelo", "haceme", "genera",
	"generame", "generar", "constru", "construi", "construime", "disen", "disena", "disename",
	"build", "make", "create", "modela", "modelame",
]

const OBJECT_WORDS := [
	"silla", "chair", "mesa", "table", "escritorio", "desk", "lampara", "lamp", "linterna", "lantern",
	"estanteria", "shelf", "estante", "taza", "mug", "vaso", "piramide", "pyramid", "cubo", "cube",
	"toroide", "torus", "anillo", "esfera", "sphere", "pelota", "objeto", "object",
]

const MODEL_WORDS := ["modelo", "modelos", "model", "models", "glb", "gltf", "objeto", "objetos", "asset", "assets"]
const WEB_3D_WORDS := ["3d", "3 d", "internet", "web", "online", "glb", "gltf"]


static func normalize(text: String) -> String:
	var s: String = text.strip_edges().to_lower()
	for k in ACCENT_MAP.keys():
		s = s.replace(String(k), String(ACCENT_MAP[k]))
	while s.contains("  "):
		s = s.replace("  ", " ")
	return s.strip_edges()


static func _contains_any(hay: String, needles: Array) -> bool:
	for n in needles:
		if hay.contains(String(n)):
			return true
	return false


static func _has_confirm(norm: String) -> bool:
	if CONFIRM_PHRASES.has(norm):
		return true
	for phrase in CONFIRM_PHRASES:
		if norm.begins_with(String(phrase) + " ") and norm.length() <= String(phrase).length() + 14:
			return true
	return false


static func _has_cancel(norm: String) -> bool:
	if CANCEL_PHRASES.has(norm):
		return true
	for phrase in CANCEL_PHRASES:
		if norm == String(phrase) or (norm.begins_with(String(phrase) + " ") and norm.length() <= String(phrase).length() + 18):
			return true
	return false


static func is_search_3d(norm: String) -> bool:
	if not _contains_any(norm, SEARCH_VERBS):
		return false
	var mentions_model: bool = _contains_any(norm, MODEL_WORDS)
	var mentions_object: bool = _contains_any(norm, OBJECT_WORDS)
	var mentions_web_or_3d: bool = _contains_any(norm, WEB_3D_WORDS)
	return (mentions_model or mentions_object) and (mentions_web_or_3d or mentions_model)


static func is_create_3d(norm: String) -> bool:
	if is_search_3d(norm):
		return false
	if not _contains_any(norm, BUILD_VERBS):
		return false
	return _contains_any(norm, OBJECT_WORDS) or norm.contains("3d")


static func parse(utterance: String) -> Dictionary:
	var raw: String = utterance.strip_edges()
	var norm: String = normalize(raw)
	if norm.is_empty():
		return {"intent": "none", "args": {}, "normalized": "", "reply": ""}
	if _has_confirm(norm):
		return {"intent": "confirm", "args": {}, "normalized": norm, "reply": "Confirmado"}
	if _has_cancel(norm):
		return {"intent": "cancel", "args": {}, "normalized": norm, "reply": "Cancelado"}
	if is_search_3d(norm):
		var count: int = 3
		if norm.contains("uno") or norm.contains(" un ") or norm.ends_with(" un"):
			count = 1
		elif norm.contains("dos"):
			count = 2
		elif norm.contains("cuatro"):
			count = 4
		return {
			"intent": "search_3d_models",
			"args": {"query": raw, "count": count},
			"normalized": norm,
			"reply": "¿Dale?",
		}
	if is_create_3d(norm):
		return {
			"intent": "create_object_3d",
			"args": {"description": raw, "title": ""},
			"normalized": norm,
			"reply": "¿Dale?",
		}
	return {"intent": "none", "args": {}, "normalized": norm, "reply": ""}
