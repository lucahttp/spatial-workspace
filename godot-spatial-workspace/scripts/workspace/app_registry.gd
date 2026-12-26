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
	{"id": "caba_locales", "title": "Proyecto CABA", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Mapa, locales y barrios de CABA"},
	{"id": "notes", "title": "Notas", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Notas espaciales"},
	{"id": "web", "title": "Navegador", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Páginas web y documentos PDF"},
	{"id": "files", "title": "Archivos", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Archivos del proyecto", "dev": false},
	{"id": "diff", "title": "Cambios", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Cambios del proyecto", "dev": false},
	{"id": "terminal", "title": "Terminal", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.WINDOW, "description": "Comandos con dictado", "dev": false},
	{"id": "articles", "title": "Artículos", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.VOLUME, "description": "Noticias y fuentes guardadas"},
	{"id": "map", "title": "Mapa 3D", "category": CATEGORY_PRODUCTIVITY, "kind": Kind.VOLUME, "description": "Mapa tridimensional del entorno"},
	{"id": "ideas", "title": "Ideas", "category": CATEGORY_AI, "kind": Kind.VOLUME, "description": "Mapa de ideas del proyecto"},
	{"id": "generate", "title": "Generar pantalla", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Crear pantallas con IA"},
	{"id": "agent_studio", "title": "Agente IA", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Chat con agentes de código", "dev": false},
	{"id": "side_chat", "title": "Side Chat", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Chat junto a una ventana", "dev": false},
	{"id": "scan", "title": "Escanear", "category": CATEGORY_AI, "kind": Kind.SPACE_ACTION, "description": "Escanear y anclar el espacio"},
	{"id": "sensors", "title": "Sensor Lab", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Cámaras, profundidad y seguimiento", "dev": false},
	{"id": "agents", "title": "Agentes", "category": CATEGORY_AI, "kind": Kind.WINDOW, "description": "Tareas y resultados", "dev": true},
	{"id": "settings", "title": "Ajustes", "category": CATEGORY_SYSTEM, "kind": Kind.WINDOW, "description": "Configuración"},
	{"id": "spotlight", "title": "Spotlight", "category": CATEGORY_SYSTEM, "kind": Kind.WINDOW, "description": "Búsqueda rápida y comandos", "dev": false},
	{"id": "help", "title": "Ayuda", "category": CATEGORY_SYSTEM, "kind": Kind.WINDOW, "description": "Gestos y atajos"},
	{"id": "desktop", "title": "Mostrar escritorio", "category": CATEGORY_SYSTEM, "kind": Kind.SPACE_ACTION, "description": "Mostrar solo el orbe"},
	{"id": "space_mode", "title": "Espacio completo", "category": CATEGORY_SYSTEM, "kind": Kind.SPACE_ACTION, "description": "Cambiar el modo de espacio"},
	{"id": "voice", "title": "Voz", "category": CATEGORY_SYSTEM, "kind": Kind.WINDOW, "description": "Transcripción y voz"},
	{"id": "diagnostics", "title": "Diagnóstico", "category": CATEGORY_ADVANCED, "kind": Kind.WINDOW, "description": "Rendimiento y estado del visor", "dev": true},
	{"id": "gestures", "title": "Gestos Lab", "category": CATEGORY_ADVANCED, "kind": Kind.WINDOW, "description": "Probar gestos de mano", "dev": true},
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
