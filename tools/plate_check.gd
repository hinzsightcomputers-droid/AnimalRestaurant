extends Node

# Out of clean plates (a big dining room on a busy lunch): the Guide puts the
# washing up first. Free hands: take a bin before getting more ingredients. A
# bin with dishes in it: wash before clearing another table. Dine-in
# ingredients in hand: park them on the pass (they wait there till there's a
# plate). The week bot cooked at an empty rack through stage 3's lunches
# (2026-12-25). Run with APPDATA pointing at a copy of a save:
#   godot --path . res://tools/plate_check.tscn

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
	await get_tree().create_timer(1.0).timeout
	var player: Player = Player.find(get_tree(), 0)
	var manager: CustomerManager = _find(main, func(n): return n is CustomerManager)[0]
	var guide: Guide = _find(main, func(n): return n is Guide)[0]
	var sink: Sink = _find(main, func(n): return n is Sink)[0]
	var tables := _find(main, func(n): return n is DiningTable and n.is_visible_in_tree())
	var customer: Customer = CustomerManager.CUSTOMER_SCENE.instantiate()
	var dish: Dictionary = GameData.menu().filter(func(d): return not Ingredients.new(Order.new(null, d)).needs_chopping())[0]
	customer.setup(GameData.random_species(), dish, null)
	manager.add_child(customer)
	customer.global_position = Vector3(50, 0, 50)
	for t: DiningTable in tables:
		t.dishes.clear()
		t.spills.clear()
	(tables[0] as DiningTable).make_dirty(tables[0].global_position, {}, false)
	(tables[1] as DiningTable).make_dirty(tables[1].global_position, {}, false)
	player.set_held_item(null)
	sink.plates = 3
	_check("plates on the rack: no rush to wash", not guide._out_of_plates())
	sink.plates = 0
	_check("rack empty, dirty plates out: out of plates", guide._out_of_plates())
	var step := guide.next_step(player, {})
	_check("free hands: take a bin first (%s)" % step.get("key", "nothing"), step.get("key", "") == "take_bin")
	var bin := DishBin.new()
	bin.dishes.append(DiningTable.PLATE_MODEL)
	player.set_held_item(bin)
	step = guide.next_step(player, {})
	_check("a bin with a dish in it: wash, not clear more (%s)" % step.get("key", "nothing"), step.get("key", "") == "wash")
	player.set_held_item(DishBin.new())
	step = guide.next_step(player, {})
	_check("an empty bin: clear a table (%s)" % step.get("key", "nothing"), step.get("key", "") == "clear")
	player.set_held_item(Ingredients.new(Order.new(customer, dish)))
	step = guide.next_step(player, {})
	var pass_counter: PassCounter = _find(main, func(n): return n is PassCounter)[0]
	_check("dine-in ingredients: park them on the pass (%s)" % step.get("key", "nothing"), step.get("key", "") == "park" and step.get("target") == pass_counter.interactable)
	pass_counter._use(0, false)
	_check("parked", player.held_item == null and pass_counter.has_items())
	step = guide.next_step(player, {})
	_check("then the washing, not picking them back up (%s)" % step.get("key", "nothing"), step.get("key", "") == "take_bin")
	player.set_held_item(Ingredients.new(Order.new(null, dish, { "name": "Test" })))
	_check("a delivery needs no plate: cook it (%s)" % guide.next_step(player, {}).get("key", "nothing"), guide.next_step(player, {}).get("key", "") in ["cook", "cook_wait"])
	player.set_held_item(null)
	sink.plates = 2
	step = guide.next_step(player, {})
	_check("plates back: pick the parked ones up (%s)" % step.get("key", "nothing"), step.get("key", "") == "pick_up")
	print("PLATES %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _check(what: String, ok: bool) -> void:
	print("PLATES %s %s" % ["ok  " if ok else "FAIL", what])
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
