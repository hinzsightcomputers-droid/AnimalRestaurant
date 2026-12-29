extends Node

# Regulars who are friends coming in together (RegularPairs): today's plan puts
# them in one entry, the friend walks in behind, both say hello at the host
# stand (and a duo together), follow the chef, and only a table with two free
# chairs takes them; at the table a chat with either is a duo with both.
# Run with APPDATA pointing at a copy of a save with an account:
#   godot --path . res://tools/pair_visit_check.tscn

var main: Node
var failures := 0
var said: Array[String] = []  # Every line the boxes showed, as "speaker: text".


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

	# The rules.
	for id in ["cheddar", "mabel", "zakk", "evaroo", "stitches"]:
		var record: Dictionary = GameState.regulars[id]
		record["last_seen"] = ""
		RegularMemory.set_relationship(record, 30)
	_check("Cheddar and Mabel are friends", Gossip.are_friends("cheddar", "mabel"))
	_check("they can come together", RegularPairs.can_pair("cheddar", "mabel"))
	_check("not Cheddar and Stitches", not RegularPairs.can_pair("cheddar", "stitches"))
	RegularMemory.set_relationship(GameState.regulars["mabel"], 10)
	_check("not with Mabel still at stage 1", not RegularPairs.can_pair("cheddar", "mabel"))
	RegularMemory.set_relationship(GameState.regulars["mabel"], 30)
	var plan := [[{ "regular": "cheddar" }, { "regular": "stitches" }], [{ "regular": "mabel" }]]
	var pair := RegularPairs.pair_up(plan, true)
	_check("a pair picked (%s)" % [pair], pair.size() == 2 and "cheddar" in pair and "mabel" in pair)
	var entries := []
	for meal in plan:
		entries.append_array(meal)
	var together := entries.filter(func(e): return e.has("with"))
	_check("one entry for the two of them", together.size() == 1 and entries.filter(func(e): return e.get("regular", "") in ["cheddar", "mabel"]).size() == 1)
	_check("Stitches still comes alone", entries.any(func(e): return e.get("regular", "") == "stitches" and not e.has("with")))
	var lonely := [[{ "regular": "stitches" }]]
	_check("no pair for someone without friends", RegularPairs.pair_up(lonely, true).is_empty())
	var only_zakk := [[{ "regular": "zakk" }]]
	_check("a friend not planned comes along", RegularPairs.pair_up(only_zakk, true) == ["zakk", "evaroo"] and only_zakk[0][0].get("with", "") == "evaroo")
	GameState.regulars["cheddar"].erase("duos_heard")
	GameState.regulars["mabel"].erase("duos_heard")
	var first := RegularPairs.duo("mabel", "cheddar", "greeting")
	_check("the first hello comes first", first.get("first", false))
	RegularPairs.heard("cheddar", "mabel", first)
	var next := RegularPairs.duo("cheddar", "mabel", "greeting")
	_check("then another one", not next.is_empty() and not next.get("first", false))
	GameState.regulars["cheddar"].erase("duos_heard")
	GameState.regulars["mabel"].erase("duos_heard")
	for i in 3:
		DayPlan.plan()  # Runs without errors.

	# A visit together.
	manager.accepting_customers = true
	var spot: Vector3 = manager.order_counter.get_node("CustomerSpot").global_position
	player.global_position = manager.order_counter.global_position + (manager.order_counter.global_position - spot).normalized() * 0.9  # Behind the host stand.
	manager.pair_walks_in("cheddar", "mabel")
	var cheddar: Customer = null
	for i in 100:
		await get_tree().create_timer(0.1).timeout
		var found := manager.get_children().filter(func(c): return c is Customer and c.regular_id == "cheddar")
		if not found.is_empty() and found[0].state == Customer.State.WAITING_TO_BE_SEATED and not found[0].is_walking():
			cheddar = found[0]
			break
	_check("Cheddar walked in and waits", cheddar != null)
	if cheddar == null:
		_done()
		return
	manager._greet(player, cheddar, cheddar.interactable)
	await _talk_through(120.0, func(): return cheddar.state == Customer.State.FOLLOWING and not player.movement_locked and cheddar.partner != null and cheddar.partner.state == Customer.State.FOLLOWING)
	var mabel: Customer = cheddar.partner
	_check("Mabel's with him", mabel != null and mabel.regular_id == "mabel" and mabel.partner == cheddar)
	if mabel == null:
		_done()
		return
	_check("both follow the chef", cheddar.state == Customer.State.FOLLOWING and mabel.state == Customer.State.FOLLOWING)
	_check("both said hello", said.any(func(s): return s.begins_with(cheddar.display_name)) and said.any(func(s): return s.begins_with(mabel.display_name)))
	_check("their first duo at the host stand", said.any(func(s): return "the legend" in s))
	_check("a visit together counted", int(GameState.regulars["cheddar"].get("pair_visits", 0)) >= 1)
	var step := guide.next_step(player, {})
	_check("the Guide says lead both (%s)" % step.get("hint", ""), step.get("key", "") == "lead" and "and" in String(step.get("hint", "")))
	# Only a table with two free chairs.
	var twos := manager._tables().filter(func(t): return t.is_clean() and manager._free_seats_at(t) >= 2 and not manager._reserved_for_other(t, cheddar))
	_check("a table for two free", not twos.is_empty())
	if twos.is_empty():
		_done()
		return
	var table: DiningTable = twos[0]
	_check("its prompt names both (%s)" % manager._table_prompt(0, table), " and " in manager._table_prompt(0, table))
	var taken: Array = manager._free_seats().filter(func(s): return s.table == table)
	var dummy := Node.new()
	for seat in taken.slice(1):
		manager._seat_owners[seat] = dummy  # All but one chair taken.
	_check("no prompt with one chair free", manager._table_prompt(0, table) == "")
	for seat in taken.slice(1):
		manager._seat_owners.erase(seat)
	dummy.free()
	manager._on_table_seat_requested(table, 0)
	_check("both seated at the same table", cheddar.seat != null and mabel.seat != null and cheddar.seat.table == table and mabel.seat.table == table and cheddar.seat != mabel.seat)
	_check("nobody left following", manager.leading(0) == null and manager._leading_partner.is_empty())
	for i in 300:  # Mabel takes her time.
		if cheddar.state == Customer.State.WAITING_DRINK_ORDER and mabel.state == Customer.State.WAITING_DRINK_ORDER:
			break
		await get_tree().create_timer(0.1).timeout
	_check("both at the table, ready to order", cheddar.state == Customer.State.WAITING_DRINK_ORDER and mabel.state == Customer.State.WAITING_DRINK_ORDER)
	# A chat at the table: the two of them.
	said.clear()
	cheddar._set_state(Customer.State.EATING)
	mabel._set_state(Customer.State.EATING)
	manager._eating_chat(player, mabel)
	await _talk_through(20.0, func(): return not player.movement_locked)
	_check("a duo at the table (%d lines)" % said.size(), said.size() >= 2 and said.any(func(s): return s.begins_with(cheddar.display_name)) and said.any(func(s): return s.begins_with(mabel.display_name)))
	_check("both chatted", cheddar.duo_chatted and mabel.duo_chatted and mabel.chatted)
	said.clear()
	manager._eating_chat(player, cheddar)
	await _talk_through(20.0, func(): return not player.movement_locked)
	_check("then his own chat (%d lines)" % said.size(), said.size() >= 1 and not said.any(func(s): return s.begins_with(mabel.display_name)))
	_check("their duos remembered", GameState.regulars["mabel"].get("duos_heard", []).size() >= 2)
	# He pays while she's still eating: a goodbye from both.
	said.clear()
	var farewells: Array = RegularPairs.data()["duos"].filter(func(d): return d["moment"] == "farewell" and "cheddar" in d["pair"]).map(func(d): return String(d["beats"][0]["text"]))
	cheddar._set_state(Customer.State.WANTS_BILL)
	player.set_held_item(Receipt.new(1))
	manager._settle_bill(player, cheddar)
	await _talk_through(30.0, func(): return not player.movement_locked and not cheddar in manager._busy)
	_check("a goodbye from the two of them", said.any(func(s): return farewells.any(func(f): return f.left(20) in s)))
	_check("she stays at the table (%s)" % Customer.State.keys()[mabel.state], mabel.state in CustomerManager.SITTING_STATES)
	# A pair who find their own table (the first one's seating line "seats_self").
	await get_tree().create_timer(1.0).timeout
	for id in ["zakk", "evaroo"]:
		GameState.regulars[id]["last_seen"] = ""
	manager.pair_walks_in("zakk", "evaroo")
	var zakk: Customer = null
	for i in 100:
		await get_tree().create_timer(0.1).timeout
		var found := manager.get_children().filter(func(c): return c is Customer and c.regular_id == "zakk")
		if not found.is_empty() and found[0].state == Customer.State.WAITING_TO_BE_SEATED and not found[0].is_walking():
			zakk = found[0]
			break
	_check("Zakk walked in", zakk != null)
	if zakk != null:
		manager._greet(player, zakk, zakk.interactable)
		await _talk_through(40.0, func(): return zakk.state != Customer.State.WAITING_TO_BE_SEATED and not player.movement_locked and zakk.partner != null and zakk.partner.state != Customer.State.WAITING_TO_BE_SEATED)
		var evaroo := zakk.partner
		if zakk.state == Customer.State.FOLLOWING:  # Led: have them find their own instead.
			_check("they find their own table", manager._seat_pair_self(0, 1.0))
		_check("both off to one table", evaroo != null and zakk.seat != null and evaroo.seat != null and zakk.seat.table == evaroo.seat.table and zakk.seat != evaroo.seat)
		_check("nobody following the chef", manager.leading(0) == null and manager._leading_partner.is_empty())
	_done()


func _done() -> void:
	print("PAIR %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


# Moves every dialogue box on (first choice for questions), noting what was
# said, until `finished` or `seconds` pass.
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
		print("PAIR     said ", line)
		if box.is_choosing():
			box.pick()
		else:
			box.move_on()


func _check(what: String, ok: bool) -> void:
	print("PAIR   %s %s" % ["ok  " if ok else "FAIL", what])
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
