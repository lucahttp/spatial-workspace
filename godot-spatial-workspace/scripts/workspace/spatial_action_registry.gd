extends RefCounted
## Single declarative registry for workspace actions reachable from several
## modalities (Orb voice, Spotlight quick actions, palm menus, controller,
## gestures, keyboard). Pure static data + resolvers so every entry point can
## share the same ids, risk class and handlers instead of duplicating strings.

const ACTIONS := {
	# --- Orb / generative actions -------------------------------------------
	"orb.search_3d_models": {
		"label": "Buscar modelos 3D",
		"risk": "low",
		"needs_confirm_by_voice": true,
		"intent": "search_3d_models",
		"quick_action_id": "search_3d_models",
		"bindings": {"voice": ["buscame modelos 3D en internet"], "gesture": "thumb_tap", "controller": "trigger"},
	},
	"orb.create_object_3d": {
		"label": "Armar objeto 3D",
		"risk": "low",
		"needs_confirm_by_voice": true,
		"intent": "create_object_3d",
		"quick_action_id": "create_3d_chair",
		"bindings": {"voice": ["armame una silla en 3D"], "gesture": "thumb_tap", "controller": "trigger"},
	},
	"orb.confirm_proposal": {
		"label": "Dale (confirmar propuesta)",
		"risk": "low",
		"needs_confirm_by_voice": false,
		"intent": "confirm",
		"quick_action_id": "",
		"bindings": {"voice": ["dale", "confirmar", "listo"], "gesture": "thumbs_up", "controller": "trigger_on_card"},
	},
	"orb.cancel_proposal": {
		"label": "Cancelar propuesta",
		"risk": "low",
		"needs_confirm_by_voice": false,
		"intent": "cancel",
		"quick_action_id": "",
		"bindings": {"voice": ["cancelar", "para", "stop"], "gesture": "open_palm", "controller": "by_button"},
	},
	# --- Workspace quick actions -------------------------------------------
	"workspace.recenter": {"label": "Recentrar espacio", "risk": "low", "handler": "recenter", "quick_action_id": "recenter"},
	"workspace.show_desktop": {"label": "Mostrar escritorio", "risk": "low", "handler": "show_desktop", "quick_action_id": "show_desktop"},
	"workspace.scan_room": {"label": "Escanear habitacion", "risk": "medium", "handler": "start_quick_room_scan", "quick_action_id": "scan_room"},
	"workspace.toggle_space_mode": {"label": "Cambiar Shared MR / Full VR", "risk": "low", "handler": "toggle_space_mode", "quick_action_id": "toggle_space_mode"},
	"history.undo": {"label": "Deshacer", "risk": "low", "handler": "undo", "quick_action_id": "undo"},
	"history.redo": {"label": "Rehacer", "risk": "low", "handler": "redo", "quick_action_id": "redo"},
	"agent.new_thread": {"label": "Nuevo hilo OpenCode", "risk": "low", "handler": "new_thread", "quick_action_id": "new_thread"},
	"audio.toggle_mic_mute": {"label": "Silenciar / Activar Mic IA", "risk": "low", "handler": "toggle_mic_mute", "quick_action_id": "toggle_mic_mute"},
	# --- Palm / dock actions -----------------------------------------------
	"ui.toggle_launcher": {"label": "Menu", "risk": "low", "handler": "toggle_launcher", "palm_action": "menu"},
	"ui.toggle_spotlight": {"label": "Spotlight", "risk": "low", "handler": "toggle_spotlight", "palm_action": "spotlight"},
	"ui.toggle_mr": {"label": "MR/VR", "risk": "low", "handler": "toggle_mr", "palm_action": "toggle_mr"},
	"ui.spawn_note": {"label": "+ Nota", "risk": "low", "handler": "spawn_note", "palm_action": "spawn_note"},
	"agent.open_studio": {"label": "Agente", "risk": "low", "handler": "open_agent_studio", "palm_action": "agent_studio"},
}

const QUICK_ACTION_TO_ID := {
	"recenter": "workspace.recenter",
	"show_desktop": "workspace.show_desktop",
	"scan_room": "workspace.scan_room",
	"toggle_space_mode": "workspace.toggle_space_mode",
	"undo": "history.undo",
	"redo": "history.redo",
	"new_thread": "agent.new_thread",
	"toggle_mic_mute": "audio.toggle_mic_mute",
	"search_3d_models": "orb.search_3d_models",
	"create_3d_chair": "orb.create_object_3d",
}

const PALM_ACTION_TO_ID := {
	"menu": "ui.toggle_launcher",
	"spotlight": "ui.toggle_spotlight",
	"toggle_mr": "ui.toggle_mr",
	"spawn_note": "ui.spawn_note",
	"agent": "agent.open_studio",
	"agent_studio": "agent.open_studio",
}


static func get_action(action_id: String) -> Dictionary:
	var key: String = action_id.strip_edges()
	if ACTIONS.has(key):
		return (ACTIONS[key] as Dictionary).duplicate(true)
	return {}


static func has_action(action_id: String) -> bool:
	return ACTIONS.has(action_id.strip_edges())


static func get_action_for_quick_action(qid: String) -> Dictionary:
	var key: String = String(QUICK_ACTION_TO_ID.get(qid.strip_edges(), ""))
	return get_action(key) if not key.is_empty() else {}


static func get_action_for_palm_action(palm_id: String) -> Dictionary:
	var key: String = String(PALM_ACTION_TO_ID.get(palm_id.strip_edges(), ""))
	return get_action(key) if not key.is_empty() else {}


static func get_action_for_intent(intent: String) -> Dictionary:
	for id in ACTIONS.keys():
		var a: Dictionary = ACTIONS[id] as Dictionary
		if String(a.get("intent", "")) == intent:
			return a.duplicate(true)
	return {}


## Resolves a Spotlight quick action id into either a direct handler name or a
## generative intent with args. Unknown ids return {ok:false}.
static func resolve_quick_action(qid: String) -> Dictionary:
	var clean: String = qid.strip_edges()
	var action: Dictionary = get_action_for_quick_action(clean)
	if action.is_empty():
		return {"ok": false, "error": "unknown_quick_action", "id": clean}
	if action.has("intent"):
		var intent: String = String(action.get("intent", ""))
		var args: Dictionary = {}
		if intent == "search_3d_models":
			args = {"query": "modelos 3D en internet", "count": 3}
		elif intent == "create_object_3d":
			args = {"description": "silla en 3D", "title": "Silla 3D"}
		return {"ok": true, "mode": "orb_intent", "intent": intent, "args": args, "direct": true, "action_id": String(action.get("id", clean))}
	if action.has("handler"):
		return {"ok": true, "mode": "handler", "handler": String(action.get("handler", "")), "direct": true, "action_id": String(action.get("id", clean))}
	return {"ok": false, "error": "unmapped_quick_action", "id": clean}
