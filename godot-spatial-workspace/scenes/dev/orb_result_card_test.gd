extends SceneTree
## Headless contract test for the Orb 3D result card (post-execution card for
## 3D actions of the Orb). Instantiates the card, feeds a chair result and a
## web-search result, and checks visibility, texts, conditional buttons,
## action_selected payloads, hide_card state cleanup and press_for_test.
##
## Run:
##   Godot --headless --xr-mode off --path godot-spatial-workspace \
##     --script res://scenes/dev/orb_result_card_test.gd

const OrbResultCardScript := preload("res://scripts/workspace/orb_result_card.gd")

var _failures: PackedStringArray = PackedStringArray()


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[ORB RESULT CARD FAIL] ", msg)


func _initialize() -> void:
	call_deferred("_run_checks")


func _run_checks() -> void:
	var card: Node3D = OrbResultCardScript.new() as Node3D
	_assert(card != null, "orb_result_card.gd instancia como Node3D")
	if card == null:
		quit(1)
		return
	root.add_child(card)
	await process_frame

	var events: Array[Dictionary] = []
	card.connect("action_selected", func(action: String, result: Dictionary) -> void:
		events.append({"action": action, "result": result})
	)

	var collider := card.find_child("CardCollider", true, false) as Area3D
	var viewport := card.find_child("CardViewport", true, false) as SubViewport
	var title_lbl := card.find_child("ResultTitle", true, false) as Label

	# --- Oculta por defecto -----------------------------------------------
	_assert(not bool(card.call("is_showing")), "La tarjeta arranca oculta")
	_assert(not card.is_visible_in_tree(), "La tarjeta arranca con visible=false")
	_assert(collider != null and collider.collision_layer == 0, "Collider en capa 0 cuando oculta")
	_assert(viewport != null and viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Viewport UPDATE_DISABLED cuando oculta")
	_assert(not card.is_processing(), "Sin _process cuando oculta")
	card.call("press_for_test", "shelve")
	_assert(events.is_empty(), "Oculta no emite action_selected")

	# --- Resultado de silla (create_3d_object) ----------------------------
	var chair_result := {
		"ok": true,
		"part_id": "obj3d_chair_1",
		"node_name": "Gen3D_Chair_1",
		"kind": "chair",
		"title": "Silla 3D",
		"generator": "procedural",
		"provenance": "Procedural multiparte",
		"reply": "Dale",
	}
	card.call("show_result", chair_result)
	await process_frame
	_assert(bool(card.call("is_showing")), "show_result muestra la tarjeta")
	_assert(card.is_visible_in_tree(), "La tarjeta queda visible tras show_result")
	_assert(card.is_processing(), "Pose/_process activo solo cuando visible")
	_assert(collider != null and collider.collision_layer == 2, "Collider en capa 2 cuando visible")
	_assert(viewport != null and viewport.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "Viewport UPDATE_ALWAYS cuando visible")
	_assert(title_lbl != null and title_lbl.text == "Silla 3D", "Título muestra 'Silla 3D'")
	var chair_summary: String = String(card.call("get_summary_text"))
	_assert(chair_summary.contains("Procedural multiparte"), "Subtítulo muestra la procedencia honesta")
	_assert(String(card.call("get_result_part_id")) == "obj3d_chair_1", "get_result_part_id devuelve el part_id")
	var stored: Dictionary = card.call("get_result")
	_assert(String(stored.get("title", "")) == "Silla 3D", "get_result devuelve copia del resultado")
	stored["title"] = "mutado"
	_assert(String((card.call("get_result") as Dictionary).get("title", "")) == "Silla 3D", "get_result devuelve una copia, no la referencia interna")

	var btn_shelve: Button = card.call("get_action_button", "shelve") as Button
	var btn_anchor: Button = card.call("get_action_button", "anchor") as Button
	var btn_variant: Button = card.call("get_action_button", "variant") as Button
	var btn_discard: Button = card.call("get_action_button", "discard") as Button
	_assert(btn_shelve != null and btn_shelve.visible and btn_shelve.text == "Guardar en bandeja", "Botón shelve presente")
	_assert(btn_anchor != null and btn_anchor.visible and btn_anchor.text == "Anclar al proyecto", "Botón anchor presente con part_id")
	_assert(btn_variant != null and btn_variant.visible and btn_variant.text == "Otra variante", "Botón variant presente por defecto")
	_assert(btn_discard != null and btn_discard.visible and btn_discard.text == "Descartar", "Botón discard presente")
	for b: Button in [btn_shelve, btn_anchor, btn_variant, btn_discard]:
		_assert(b != null and b.custom_minimum_size.y >= 66.0, "Botón con hotspot >= 56 px de alto")
	var result_actions := card.find_child("ResultActions", true, false) as HBoxContainer
	_assert(result_actions != null and result_actions.get_theme_constant("separation") >= 22, "Acciones del resultado con separación >= 22 px")
	_assert(result_actions == null or result_actions.get_combined_minimum_size().x <= 788.0, "Acciones del resultado caben en el ancho de la card")
	_assert(card.call("get_action_button", "nope") == null, "get_action_button rechaza acciones desconocidas")

	# Cada botón emite action_selected con su acción y el resultado completo.
	for pair: Array in [["shelve", btn_shelve], ["anchor", btn_anchor], ["variant", btn_variant], ["discard", btn_discard]]:
		var action: String = String(pair[0])
		var button: Button = pair[1] as Button
		events.clear()
		button.emit_signal("pressed")
		_assert(events.size() == 1, "Botón %s emite una señal" % action)
		if events.size() == 1:
			_assert(String(events[0].get("action", "")) == action, "Botón %s emite la acción correcta" % action)
			var payload: Dictionary = events[0].get("result", {})
			_assert(String(payload.get("part_id", "")) == "obj3d_chair_1", "Botón %s incluye el part_id" % action)

	# press_for_test también emite.
	events.clear()
	card.call("press_for_test", "anchor")
	_assert(events.size() == 1 and String(events[0].get("action", "")) == "anchor", "press_for_test('anchor') emite action_selected")
	_assert(String((events[0].get("result", {}) as Dictionary).get("part_id", "")) == "obj3d_chair_1", "press_for_test incluye el part_id")

	# --- hide_card limpia estado -----------------------------------------
	card.call("hide_card")
	await process_frame
	_assert(not bool(card.call("is_showing")), "hide_card oculta la tarjeta")
	_assert((card.call("get_result") as Dictionary).is_empty(), "hide_card limpia el resultado")
	_assert(String(card.call("get_result_part_id")).is_empty(), "hide_card limpia el part_id")
	_assert(collider != null and collider.collision_layer == 0, "Collider vuelve a capa 0")
	_assert(viewport != null and viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED, "Viewport vuelve a UPDATE_DISABLED")
	_assert(not card.is_processing(), "Pose/_process desactivado al ocultar")
	events.clear()
	card.call("press_for_test", "discard")
	_assert(events.is_empty(), "Tras hide_card no emite action_selected")

	# --- Resultado de búsqueda web (search_3d_models_web) -----------------
	var search_result := {
		"ok": true,
		"query": "sillon",
		"count": 2,
		"models": [{"part_id": "web3d_sofa_2", "title": "Sofá"}],
		"part_id": "web3d_sofa_2",
		"node_name": "Web3DModel_sofa_2",
		"kind": "volume",
		"title": "Sofá 3D",
		"provider": "catalogo_cc0",
		"provenance": "Catálogo CC0 (Khronos glTF-Sample-Assets)",
		"can_variant": false,
		"reply": "Dale",
	}
	card.call("show_result", search_result)
	await process_frame
	_assert(bool(card.call("is_showing")), "show_result vuelve a mostrar con otro resultado")
	_assert(title_lbl != null and title_lbl.text == "Sofá 3D", "Título actualizado al resultado de búsqueda")
	_assert(String(card.call("get_summary_text")).contains("Catálogo CC0"), "Subtítulo toma provenance del resultado de búsqueda")
	_assert(btn_anchor != null and btn_anchor.visible, "Anchor visible con part_id de búsqueda")
	_assert(btn_variant != null and not btn_variant.visible, "Variant oculto cuando can_variant=false")

	# Resultado sin part_id: anchor se oculta, shelve/discard siguen.
	card.call("show_result", {"title": "Mapa 3D", "provenance": "OpenStreetMap", "can_variant": false})
	await process_frame
	_assert(not btn_anchor.visible, "Anchor oculto sin part_id")
	_assert(btn_shelve.visible and btn_discard.visible, "Shelve/discard siempre disponibles")
	_assert(String(card.call("get_result_part_id")).is_empty(), "Sin part_id devuelve cadena vacía")
	_assert(String(card.call("get_summary_text")).contains("OpenStreetMap"), "Provenance se muestra aunque no haya part_id")

	card.queue_free()
	await process_frame

	if _failures.is_empty():
		print("ORB_RESULT_CARD_TEST_OK")
		quit(0)
	else:
		printerr("ORB_RESULT_CARD_TEST_FAILED: %d fallas" % _failures.size())
		quit(1)