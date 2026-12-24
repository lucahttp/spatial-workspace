class_name SpatialAppRegistry
extends RefCounted
## Declarative catalogue of the spatial desktop apps, grouped by the visionOS
## model (Windows / Volumes / Spaces).
##
## The launcher volume and the workspace window manager read this list so every
## app has one clear kind, category and description.

enum Kind { WINDOW, VOLUME, SPACE_ACTION }

const CATEGORY_PRODUCTIVITY := "Productividad"
const CATEGORY_AI := "IA espacial"
const CATEGORY_SYSTEM := "Sistema"
const CATEGORY_ADVANCED := "Avanzado"

const APPS := [
	{"id": "caba_locales", "title": "Proyecto CABA", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Workspace espacial · 48 barrios · 254 locales"},
	{"id": "notes", "title": "Notas", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Notas espaciales"},
	{"id": "web", "title": "Browser", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Navegador WebView real y PDF"},
	{"id": "files", "title": "Archivos", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Explorador de archivos del proyecto", "dev": false},
	{"id": "diff", "title": "Diff", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Cambios de la sesión y git", "dev": false},
	{"id": "terminal", "title": "Terminal", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Comandos con dictado y SafetyGate", "dev": false},
	{"id": "articles", "title": "Artículos", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.VOLUME, "description": "Gestor giratorio de fuentes"},
	{"id": "map", "title": "Mapa 3D", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.VOLUME, "description": "Diorama del entorno"},
	{"id": "ideas", "title": "Ideas", "category": CATEGORY_AI, "kind": Kind.VOLUME, "description": "Grafo de conocimiento"},
	{"id": "generate", "title": "Generar UI", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Interfaz declarativa por IA"},
	{"id": "agent_studio", "title": "Agente IA", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "OpenCode v2 con streaming y superficies", "dev": false},
	{"id": "side_chat", "title": "Side Chat", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Chat contextual junto a una superficie", "dev": false},
	{"id": "scan", "title": "Escanear", "category": CATEGORY_AI, "kind": Kind.SPACE_ACTION, "description": "Escanear y anclar el espacio"},
	{"id": "sensors", "title": "Sensor Lab", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Cámaras, profundidad y tracking PICO", "dev": false},
	{"id": "agents", "title": "Agentes", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Tareas y artefactos", "dev": true},
	{"id": "settings", "title": "Ajustes", "category": CATEGORY_SYSTEM, "kind": Kind.WINDOW, "description": "Configuración"},
	{"id": "spotlight", "title": "Spotlight", "category": CATEGORY_SYSTEM, "kind": Kind.WINDOW, "description": "Búsqueda rápida y comandos", "dev": false},
	{"id": "help", "title": "Ayuda", "category": CATEGORY_SYSTEM, "kind": Kind.WINDOW, "description": "Gestos y atajos"},
	{"id": "desktop", "title": "Mostrar escritorio", "category": CATEGORY_SYSTEM, "kind": Kind.SPACE_ACTION, "description": "Solo orbe y menú"},
	{"id": "space_mode", "title": "Espacio completo", "category": CATEGORY_SYSTEM, "kind": Kind.SPACE_ACTION, "description": "Cambiar Shared / Full Space"},
	{"id": "voice", "title": "Voz", "category": CATEGORY_SYSTEM, "kind": Kind.WINDOW, "description": "Transcripción y voz"},
	{"id": "diagnostics", "title": "Diagnóstico", "category": CATEGORY_ADVANCED, "kind": Kind.WINDOW, "description": "FPS y estado XR", "dev": true},
	{"id": "gestures", "title": "Gestos Lab", "category": CATEGORY_ADVANCED, "kind": Kind.WINDOW, "description": "Poses manuales y grabación", "dev": true},
	{"id": "code", "title": "Código", "category": CATEGORY_ADVANCED, "kind": Kind.WINDOW, "description": "Editor integrado", "dev": true},
]


static func get_app(app_id: String) -> Dictionary:
	for app_v in APPS:
		var app: Dictionary = app_v as Dictionary
		if String(app.get("id", "")) == app_id:
			return app
	return {}


static func get_kind_label(kind: int) -> String:
	match kind:
		Kind.WINDOW:
			return "Ventana"
		Kind.VOLUME:
			return "Volumen"
		_:
			return "Espacio"


static func get_launcher_entries(include_dev: bool = true) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for app_v in APPS:
		var app: Dictionary = app_v as Dictionary
		if bool(app.get("dev", false)) and not include_dev:
			continue
		entries.append({
			"id": String(app.get("id", "")),
			"title": String(app.get("title", "")),
			"category": String(app.get("category", "")),
			"kind": get_kind_label(int(app.get("kind", 0))),
			"description": String(app.get("description", "")),
		})
	return entries
