extends Node

# Collection sets (CollectionSets): finishing a set (the last fish or find of
# it) gives its keepsake once, the save remembers it, seasonal sets only show
# in their season, and the Collections screen has a Sets tab. Run (not
# headless) with APPDATA pointing at a copy of a save with an account, and
# SHOTS=<folder> for pictures of the Sets tab:
#   godot --path . res://tools/collection_sets_check.tscn

var main: Node
var failures := 0


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	_check("a chef", Player.find(get_tree(), 0) != null)
	for entry in CollectionSets.all():  # Every id is a real fish or find, and every keepsake real.
		var known: bool = entry["ids"].all(func(id): return not (GameData.get_fish(id) if entry["log"] == "fish" else GameData.get_forage(id)).is_empty())
		_check("%s: real ids, keepsake %s" % [entry["id"], entry["reward"]], known and not Decor.get_item(entry["reward"]).is_empty() and Decor.get_item(entry["reward"]).get("gift", false))
	GameState.forage_log.clear()
	GameState.fish_log.clear()
	GameState.sets_done.clear()
	for id in ["harvest_basket", "pond_fish_plaque"]:
		GameState.decor_stored.erase(id)
	var autumn := CollectionSets.get_set("autumn_basket")
	var ids: Array = autumn["ids"]
	for id in ids.slice(0, ids.size() - 1):
		Forage.record_find(id, 0)
	_check("not done one short (%s)" % [CollectionSets.progress(autumn)], not CollectionSets.is_done("autumn_basket") and not Decor.owned("harvest_basket"))
	Forage.record_find(ids[-1], 0)
	_check("done with the last", CollectionSets.is_done("autumn_basket"))
	_check("its keepsake in storage", int(GameState.decor_stored.get("harvest_basket", 0)) == 1)
	Forage.record_find(ids[-1], 0)
	CollectionSets.check()
	_check("only once", int(GameState.decor_stored.get("harvest_basket", 0)) == 1 and GameState.sets_done.count("autumn_basket") == 1)
	_check("saved", GameState.to_save_data().get("sets_done", []) == GameState.sets_done)
	for fish in CollectionSets.get_set("pond_life")["ids"]:
		Fishing.record_catch(fish, 20, 0)
	_check("a fish set too", CollectionSets.is_done("pond_life") and Decor.owned("pond_fish_plaque"))
	GameState.debug_season = "spring"
	var shown := CollectionSets.shown().map(func(s): return s["id"])
	_check("spring shows the spring set (%s)" % [shown], "spring_basket" in shown and not "winter_basket" in shown)
	_check("a done set always shows", "autumn_basket" in shown)
	var screen := CollectionsScreen.open(get_tree(), CollectionsScreen.Tab.SETS)
	await get_tree().create_timer(1.0).timeout
	_check("the Sets tab has a card per set shown (%d)" % screen._cards.size(), screen._cards.size() == shown.size())
	_check("its button counts done sets (%s)" % screen._sets_button.text, "2/" in screen._sets_button.text)
	screen._cards[0].grab_focus()
	await get_tree().create_timer(0.3).timeout
	_check("a card's details (%s)" % screen._details.text, "Pond Life" in screen._details.text)
	await _shot("sets_tab.png")
	screen._show_tab(CollectionsScreen.Tab.FISH)
	await get_tree().create_timer(0.3).timeout
	_check("fish tab still works (%d)" % screen._cards.size(), screen._cards.size() == GameData.fish.size())
	screen.close()
	GameState.debug_season = ""
	print("SETS %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _shot(name: String) -> void:
	var folder := OS.get_environment("SHOTS")
	if folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder.path_join(name))


func _check(what: String, ok: bool) -> void:
	print("SETS   %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _pick_accounts() -> void:
	for round in 30:
		var buttons := _find(get_tree().root, func(n): return n is Button and n.is_visible_in_tree() and ("played)" in n.text or n.text == "Done" or "rather not say" in n.text))
		if buttons.is_empty():
			var focus := get_viewport().gui_get_focus_owner()
			if focus is Button and focus.is_visible_in_tree():
				buttons = [focus]
			else:
				return
		buttons[0].pressed.emit()
		await get_tree().create_timer(0.5).timeout


func _key(code: Key, hold: float) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = true
	Input.parse_input_event(e)
	await get_tree().create_timer(hold).timeout
	e = e.duplicate()
	e.pressed = false
	Input.parse_input_event(e)


func _find(root: Node, test: Callable) -> Array:
	var found := []
	for child in root.get_children():
		if test.call(child):
			found.append(child)
		found.append_array(_find(child, test))
	return found
