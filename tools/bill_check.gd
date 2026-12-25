extends Node

# A bill for someone who's already paying: a customer stays WANTS_BILL while
# they say goodbye (and while Stitches wipes his place), so the host stand
# mustn't print them another bill; a spare bill in hand goes back at the host
# stand, and the Guide points there instead of going blank (the week bot sat
# stuck through a whole lunch on 2026-12-24, holding one).
# Run with APPDATA pointing at a copy of a save with an account:
#   godot --path . res://tools/bill_check.tscn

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
	var player: Player = Player.find(get_tree(), 0)
	var manager: CustomerManager = _find(main, func(n): return n is CustomerManager)[0]
	var guide: Guide = _find(main, func(n): return n is Guide)[0]
	_check("a chef", player != null)
	var customer: Customer = CustomerManager.CUSTOMER_SCENE.instantiate()
	customer.setup(GameData.random_species(), GameData.random_dish(), null)
	manager.add_child(customer)
	customer.global_position = player.global_position + Vector3(2.0, 0.0, 0.0)
	customer._set_state(Customer.State.WANTS_BILL)
	_check("one bill to print", manager.bills_to_print() == 1)
	manager._busy.append(customer)  # Paying: saying goodbye, or wiping his place.
	_check("none for someone already paying", manager.bills_to_print() == 0)
	player.set_held_item(null)
	manager._on_order_counter_used(null, 0)
	_check("the host stand prints nothing for them", player.held_item == null)
	manager._busy.erase(customer)
	customer._set_state(Customer.State.LEAVING)
	player.set_held_item(Receipt.new(1))  # The spare from before the fix.
	_check("one spare bill", manager.bills_to_print() == -1)
	var step := guide.next_step(player, {})
	_check("the Guide says put it back (%s)" % step.get("key", "nothing"), step.get("key", "") == "bill_back" and step.get("target") == manager.order_counter.interactable)
	manager._on_order_counter_used(null, 0)
	_check("put back at the host stand", player.held_item == null)
	# Two in hand, one still wanted: one goes back, one stays.
	var other: Customer = CustomerManager.CUSTOMER_SCENE.instantiate()
	other.setup(GameData.random_species(), GameData.random_dish(), null)
	manager.add_child(other)
	other._set_state(Customer.State.WANTS_BILL)
	player.set_held_item(Receipt.new(2))
	manager._on_order_counter_used(null, 0)
	_check("keeps the one still wanted", player.held_item is Receipt and (player.held_item as Receipt).count == 1)
	_check("the Guide says bring it", guide.next_step(player, {}).get("key", "") == "give_bill")
	print("BILL %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _check(what: String, ok: bool) -> void:
	print("BILL   %s %s" % ["ok  " if ok else "FAIL", what])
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
