extends Node

# Regulars notice what's changed since their last visit (SinceLastVisit: a new
# star, dish or decor, said at the host stand) and, after their big moment,
# make small requests (SmallRequests: the chef picks a dish; one that fits pays
# off when served). Run with APPDATA pointing at a copy of a save with an account:
#   godot --path . res://tools/since_visit_check.tscn

var main: Node
var failures := 0
var said: Array[String] = []
var choose := -1  # The option to pick in a question (-1: the first).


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
	var player: Player = Player.find(get_tree(), 0)
	var manager: CustomerManager = _find(main, func(n): return n is CustomerManager)[0]
	_check("a chef", player != null)

	# Noticing.
	var mabel: Dictionary = GameState.regulars["mabel"]
	RegularMemory.set_relationship(mabel, 40)
	mabel.erase("seen_place")
	_check("first time: nothing to notice", SinceLastVisit.notice(mabel) == "" and not mabel.get("seen_place", {}).is_empty())
	_check("nothing changed: nothing said", SinceLastVisit.notice(mabel) == "")
	GameState.stars += 1
	var star_change := SinceLastVisit.change(mabel)
	var star_line := SinceLastVisit.notice(mabel)
	_check("a new star noticed (%s)" % star_line, star_change.get("kind", "") == "new_star" and star_line in SinceLastVisit.data()["lines"]["mabel"]["new_star"].map(func(l): return l.replace("[stars]", str(GameState.stars))))
	GameState.stars -= 1
	SinceLastVisit.notice(mabel, true)
	var locked: Array = GameData.dishes.filter(func(d): return not GameData.is_unlocked(d["id"]))
	_check("a dish still to unlock", not locked.is_empty())
	var dish: Dictionary = locked[0]
	GameState.unlocks.append(dish["id"])
	var dish_line := SinceLastVisit.notice(mabel)
	_check("a new dish noticed (%s)" % dish_line, dish["name"] in dish_line)
	var placed: Array = mabel["seen_place"]["decor"]
	var unplaced: Array = Decor.items().filter(func(item): return not item["id"] in placed)
	var decor_id: String = unplaced[0]["id"] if not unplaced.is_empty() else ""
	_check("some decor to put out (%s)" % decor_id, not decor_id.is_empty())
	GameState.decor_placed.append({ "id": decor_id, "x": 0.0, "z": 0.0, "turn": 0, "spot": "" })
	var decor_line := SinceLastVisit.notice(mabel)
	_check("new decor noticed (%s)" % decor_line, String(Decor.get_item(decor_id).get("name", "?")).to_lower() in decor_line)
	GameState.stars += 1
	_check("a new stage's welcome comes instead", SinceLastVisit.notice(mabel, true) == "")
	GameState.stars += 1
	RegularMemory.set_relationship(mabel, 10)
	_check("not at stage 1", SinceLastVisit.notice(mabel) == "")
	_check("but remembered all the same", int(mabel["seen_place"]["stars"]) == GameState.stars)
	GameState.stars -= 2

	# At the host stand.
	RegularMemory.set_relationship(mabel, 40)
	SinceLastVisit.notice(mabel, true)
	GameState.stars += 1
	var customer := manager.reel_walk_in("mabel", "window", true, true)
	await get_tree().create_timer(1.0).timeout
	said.clear()
	manager._regular_greets(player, customer, customer.interactable)
	await _talk_through(30.0, func(): return not player.movement_locked)
	var star_lines: Array = SinceLastVisit.data()["lines"]["mabel"]["new_star"].map(func(l): return String(l).replace("[stars]", str(GameState.stars)).left(20))
	_check("she says it at the host stand", said.any(func(s): return star_lines.any(func(l): return l in s)))
	GameState.stars -= 1

	# Small requests.
	var record: Dictionary = GameState.regulars["mabel"]
	var soup_request: Dictionary = SmallRequests.data()["asks"]["mabel"][0]
	var menu := GameData.menu()
	var fitting := menu.filter(func(d): return SmallRequests.fits(soup_request, d))
	_check("a soup on the menu (%d)" % fitting.size(), not fitting.is_empty())
	_check("cheese doesn't fit soup", not SmallRequests.fits({ "match": { "tag": "soup" } }, GameData.get_dish("four_cheese_mac")))
	_check("cinnamon fits churros", SmallRequests.fits({ "match": { "ingredient": "cinnamon" } }, GameData.get_dish("churros")))
	record["big_moment_done"] = false
	SmallRequests.force = true
	_check("none before the big moment", SmallRequests.pick(record, menu).is_empty())
	record["big_moment_done"] = true
	_check("none when nothing on the menu fits", SmallRequests.pick(record, [GameData.get_dish("soft_pretzel")]).is_empty())
	var request := SmallRequests.pick(record, menu)
	_check("one after it (%s)" % request.get("text", ""), not request.is_empty())
	SmallRequests.force = true
	customer._set_state(Customer.State.WAITING_FOOD_ORDER)
	manager._regular_orders(player, customer)
	var asked := customer
	choose = -2  # A dish that fits whatever she asks.
	said.clear()
	await _talk_through(30.0, func(): return not player.movement_locked, asked)
	_check("she asked (%s)" % [said], not asked.request.is_empty())
	_check("a dish that fits (%s)" % asked.dish.get("name", ""), SmallRequests.fits(asked.request, asked.dish))
	_check("her 'hit' reply", said.any(func(s): return String(asked.request.get("hit", "?")).left(12) in s))
	var before := int(record["relationship"])
	asked.served_quality = 0.9
	asked.served_by_account = Accounts.id_of(0)
	var served := manager._request_served(asked)
	_check("her 'served' line (%s)" % served.get("text", ""), String(served.get("text", "")) != "" and asked.request_met)
	_check("she likes you more (%d -> %d)" % [before, record["relationship"]], int(record["relationship"]) == before + int(SmallRequests.data()["relationship"]))
	_check("only once", manager._request_served(asked).is_empty())
	_check("asked remembered", record.get("requests_asked", []).size() >= 1)
	# Seasonal chats after the big moment.
	GameState.debug_season = "autumn"
	RegularMemory.set_relationship(record, 90)
	var context := RegularMemory.dialogue_context(record, Accounts.id_of(0))
	var fitting_chats: Array = GameData.dialogue.filter(func(l): return l["event"] == "eating_chat" and DialoguePicker.conditions_met(l.get("conditions", {}), context) and DialoguePicker.fits_mood(l, context))
	var top: float = fitting_chats.map(func(l): return float(l.get("priority", 0))).max()
	var autumn := fitting_chats.filter(func(l): return String(l.get("id", "")) == "seasonal_mabel_autumn")
	_check("her autumn chat is in with her everyday chats (%d chats, top %s)" % [fitting_chats.size(), top], not autumn.is_empty() and float(autumn[0]["priority"]) == 200.0)
	_check("not her winter one", not fitting_chats.any(func(l): return String(l.get("id", "")) == "seasonal_mabel_winter"))
	record["big_moment_done"] = false
	context = RegularMemory.dialogue_context(record, Accounts.id_of(0))
	_check("none before the big moment", not GameData.dialogue.any(func(l): return String(l.get("id", "")).begins_with("seasonal_mabel") and DialoguePicker.conditions_met(l.get("conditions", {}), context)))
	GameState.debug_season = ""
	_done()


func _done() -> void:
	print("SINCE %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


# Moves every dialogue box on, noting what was said, until `finished` or
# `seconds` pass. A question: the first option, or (choose -2) the first dish
# that fits `who`'s request.
func _talk_through(seconds: float, finished: Callable, who: Customer = null) -> void:
	var left := seconds
	var talked := false
	while left > 0.0:
		await get_tree().create_timer(0.1).timeout
		left -= 0.1
		var boxes := get_tree().get_nodes_in_group(ConversationBox.GROUP).filter(func(b): return not b.is_queued_for_deletion())
		if boxes.is_empty():
			if talked and finished.call():
				return
			continue
		talked = true
		var box: ConversationBox = boxes[0]
		if box.is_typing():
			continue
		var line := "%s: %s" % [box._speaker.text, box._plain]
		said.append(line)
		print("SINCE     said ", line)
		if box.is_choosing():
			if choose == -2 and who != null:
				var menu := GameData.menu()
				var request: Dictionary = {}
				for r in SmallRequests.data()["asks"].get(who.regular_id, []):
					if String(r["text"]).left(15) in box._plain:
						request = r
				for i in menu.size():
					if not request.is_empty() and SmallRequests.fits(request, menu[i]):
						box.highlight(i)
						break
			box.pick()
		else:
			box.move_on()


func _check(what: String, ok: bool) -> void:
	print("SINCE  %s %s" % ["ok  " if ok else "FAIL", what])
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
