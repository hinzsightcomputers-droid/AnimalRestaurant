extends Node

# Seating wishes (SeatingWishes) in stage 3: someone from town asks at the host
# stand for a kind of seat that's free; the table prompt points out a match;
# seated there they're pleased (mood, a line), and the bill adds the tip.
#   godot --path . res://tools/seating_wish_check.tscn

var main: Node
var failures := 0
var said: Array[String] = []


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
	var kinds := {}
	for table in manager._tables():
		kinds[table.seat_kind] = int(kinds.get(table.seat_kind, 0)) + 1
	_check("tables know their kind (%s, stage %d)" % [kinds, GameState.stage], kinds.has("table") and kinds.size() >= 3)
	_check("no wish without the chance", SeatingWishes.pick(["table"]) == "")
	SeatingWishes.force = true
	_check("a wish is one of the free kinds", SeatingWishes.pick(["booth", "table"]) == "booth")

	manager.accepting_customers = true
	var spot: Vector3 = manager.order_counter.get_node("CustomerSpot").global_position
	player.global_position = manager.order_counter.global_position + (manager.order_counter.global_position - spot).normalized() * 0.9
	manager._spawn({ "index": -1, "regular": {}, "townsfolk": GameData.get_townsfolk("cody") }, false)
	var cody: Customer = null
	for i in 150:
		await get_tree().create_timer(0.1).timeout
		var found := manager.get_children().filter(func(c): return c is Customer and c.townsfolk_id == "cody")
		if not found.is_empty() and found[0].state == Customer.State.WAITING_TO_BE_SEATED and not found[0].is_walking():
			cody = found[0]
			break
	_check("Cody waits at the host stand", cody != null)
	if cody == null:
		_done()
		return
	SeatingWishes.force = true
	manager._greet(player, cody, cody.interactable)
	await _talk_through(30.0, func(): return cody.state == Customer.State.FOLLOWING and not player.movement_locked)
	_check("Cody asked for a seat (%s)" % cody.seat_wish, not cody.seat_wish.is_empty())
	_check("he said so", said.size() >= 2)
	var matching := manager._tables().filter(func(t): return t.seat_kind == cody.seat_wish and t.is_clean() and manager._free_seat_at(t) != null)
	var other := manager._tables().filter(func(t): return t.seat_kind != cody.seat_wish and t.is_clean() and manager._free_seat_at(t) != null)
	_check("a matching table is free", not matching.is_empty())
	if matching.is_empty():
		_done()
		return
	var prompt := manager._table_prompt(0, matching[0])
	_check("its prompt says so (%s)" % prompt, "as asked" in prompt)
	if not other.is_empty():
		_check("another kind's doesn't (%s)" % manager._table_prompt(0, other[0]), not "as asked" in manager._table_prompt(0, other[0]))
	var mood := cody.visit_mood
	manager._on_table_seat_requested(matching[0], 0)
	await get_tree().create_timer(0.5).timeout
	_check("pleased", cody.seat_wish_met and cody.visit_mood > mood)
	_done()


func _done() -> void:
	print("WISH %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _talk_through(seconds: float, finished: Callable) -> void:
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
		print("WISH     said ", line)
		if box.is_choosing():
			box.pick()
		else:
			box.move_on()


func _check(what: String, ok: bool) -> void:
	print("WISH   %s %s" % ["ok  " if ok else "FAIL", what])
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
