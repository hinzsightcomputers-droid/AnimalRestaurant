extends Node

# The Guide between floors, and the late-game things found reading for the
# stage 4 and 5 week bot (docs/week_bot):
# - a plate for a party guest points at the party room's stairs, then at the
#   guest once upstairs; a job in the dining room points at the way down; once
#   everyone's eaten it says to bring out the cake; the party's plates come back;
# - nobody's led up the party stairs; the roof's tables go by the roof's
#   stairs; a regular who seats themselves never picks a table on the roof;
# - a plate for a class or show that's over goes in the bin; the ON AIR banner
#   goes with the show;
# - regulars come to the café (never one who's somewhere else tonight), and
#   the way back to work from there is out of its door;
# - the weekly things go by the restaurant's day, not the clock's.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/guide_floors_check.tscn

var main: Node
var ok := true
var guide: Guide
var player: Player
var customers: CustomerManager


func _ready() -> void:
	GameState.stage = 5
	GameState.makeover = "lodge"  # (Unpicked, the picker opens and holds the chef.)
	GameState.stars = 5
	GameState.party = { "date": "", "day": -999 }
	for record in GameState.regulars.values():
		record["introduced"] = true
		record["relationship"] = maxi(int(record["relationship"]), 45)
		record["times_visited"] = maxi(int(record["times_visited"]), 1)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	await _wait(1.0)
	player = Player.find(get_tree(), 0)
	guide = _find(get_tree().root, func(n): return n is Guide)[0]
	customers = (main.find_child("DayManager", true, false) as DayManager).customer_manager
	customers.send_everyone_home()
	customers.accepting_customers = false
	var room := main.find_child("PartyRoom", true, false) as PartyRoom
	var roof := main.find_child("Rooftop", true, false) as Rooftop
	var cafe := Cafe.find(get_tree())
	_check("the party room, the roof and the café are there", room != null and roof != null and cafe != null)

	await _party(room)
	await _roof(room, roof)
	await _over(roof)
	await _cafe(cafe, roof)
	_weekdays()
	print("FLOORS %s" % ("ALL OK" if ok else "SOME FAILED"))
	get_tree().quit(0 if ok else 1)


func _party(room: PartyRoom) -> void:
	DayCycle.force(DayCycle.Phase.MEAL, PartyBookings._meal_index())
	await _wait(0.5)
	customers.accepting_customers = false
	var sink := get_tree().get_first_node_in_group(Sink.GROUP) as Sink
	var plates := sink.plates
	room.party_now()
	var waited := 0.0
	while waited < 60.0 and (room.guests.is_empty() or not room._walking.is_empty() or room.guests.any(func(c): return not c.is_seated())):
		await _wait(0.5)
		waited += 0.5
	var town: Array = room.party["guests"].filter(func(g): return g.has("townsfolk")).map(func(g): return g["townsfolk"])
	var walked_in: Array = []
	var before := GameState.townsfolk.duplicate(true)
	for i in 60:
		var person := Townsfolk.pick_walk_in(1.0)
		if person.is_empty():
			person = Townsfolk.pick_again([])
		walked_in.append(person.get("id", ""))
	GameState.townsfolk = before
	_check("%d of the guests are from town; none of them walks in downstairs too" % town.size(), not town.is_empty() and not walked_in.any(func(id): return id in town))
	var guest: Customer = room.guests[0]
	var order: Order = customers.order_board.orders.filter(func(o): return o.customer == guest)[0]
	player.set_held_item(CookedDish.new(order, 0.9))
	var step := _step()
	_check("a plate for a party guest: '%s', at the stairs" % step.get("hint", ""), step.get("key", "") == "serve" and step.get("target") == room.stairs_up)
	await _go_up(room)
	step = _step()
	_check("once upstairs: '%s', at the guest" % step.get("hint", ""), step.get("target") == guest.interactable)
	player.set_held_item(null)
	step = _step()  # Their other tickets want ingredients from the freezer.
	_check("hands free upstairs: '%s', at the way down" % step.get("hint", ""), step.get("key", "") == "freezer" and step.get("target") == room.stairs_down)
	for c in room.guests:
		for o in customers.order_board.orders.filter(func(o): return o.customer == c):
			customers.order_board.remove_order(o)
			sink.take_plate()
			c.eat_duration = 1.0
			c.serve(0.9, CookedDish.new(o, 0.9))
	_check("%d of the %d plates are upstairs" % [plates - sink.plates, plates], sink.plates == plates - room.guests.size())
	await _wait(2.5)
	step = _step()
	_check("everyone's eaten: '%s'" % step.get("hint", ""), step.get("key", "") == "cake" and step.get("target") == room._cake_spot)
	room._go(0, false)
	await _wait(1.5)
	step = _step()
	_check("...and from downstairs: '%s'" % step.get("hint", ""), step.get("key", "") == "cake" and step.get("target") == room.stairs_up)
	room._on_cake(0)
	await _wait(7.0)
	_check("the party's gone and its plates are back (%d)" % sink.plates, room.guests.is_empty() and sink.plates == plates)
	_check("the cake's not asked for twice", _step().get("key", "") != "cake")


func _roof(room: PartyRoom, roof: Rooftop) -> void:
	roof.dine_now()
	await _wait(0.3)
	var before := customers.get_children()
	customers._spawn({ "index": -1, "regular": {} }, false)
	var customer: Customer = customers.get_children().filter(func(c): return c is Customer and not c in before)[0]
	customers._queue.erase(customer)
	customers._leading[0] = customer
	customer.follow(player)
	_check("leading someone, the party stairs don't offer to go up", room._stairs_prompt(0).is_empty())
	var step := _step()
	_check("a table downstairs is free: '%s'" % step.get("hint", ""), step.get("key", "") == "lead" and step.get("target") != roof.stairs_up)
	# Every chair downstairs is taken: only the roof's are left.
	var taken: Array = customers._free_seats().filter(func(s): return not Rooftop.is_up(s.global_position))
	for seat in taken:
		customers._seat_owners[seat] = customer
	step = _step()
	_check("only the roof's left: '%s', at its stairs" % step.get("hint", ""), step.get("key", "") == "lead" and step.get("target") == roof.stairs_up)
	_check("someone who seats themselves doesn't go up there", not customers._seat_self(customer, 1.0))
	roof._go(0, true)
	await _wait(1.6)
	step = _step()
	_check("up there with them: '%s', at a table" % step.get("hint", ""), step.get("target") != null and step["target"].get_parent() is DiningTable and Rooftop.is_up(step["target"].global_position))
	await _shot("floors_roof.png")
	customers._leading.erase(0)
	customer.queue_free()
	for seat in taken:
		customers._seat_owners.erase(seat)
	roof._go(0, false)
	await _wait(1.6)


# Up the party stairs, once nothing's holding the chef.
func _go_up(room: PartyRoom) -> void:
	for i in 40:
		if room.is_upstairs(player.global_position) and not player.movement_locked:
			return
		if not player.movement_locked and not room._moving.has(0):
			room._go(0, true)
		await _wait(0.25)
	print("FLOORS      not upstairs: moving %s, menu board %s, boxes %s, screens %s" % [room._moving, MenuBoard.find(get_tree()).session, get_tree().get_nodes_in_group(ConversationBox.GROUP), _find(get_tree().root, func(n): return n is CanvasLayer and n.visible).map(func(n): return n.name)])


# Too late for the class or the show.
func _over(_roof_unused: Rooftop) -> void:
	for kind in ["class", "tv"]:
		var order: Order = customers.order_board.add_delivery(GameData.menu()[0], { "kind": kind, "name": "Test", "regular_id": "" })
		player.set_held_item(CookedDish.new(order, 0.9))
		_check("a plate for the %s: '%s'" % [kind, _step().get("hint", "")], _step().get("key", "") == kind)
		customers.order_board.remove_order(order)
		var step := _step()
		_check("...when it's over: '%s'" % step.get("hint", ""), step.get("key", "") == "trash" and step.get("target") != null and step["target"].get_parent() is TrashBin)
		player.set_held_item(null)
	var show := main.find_child("TvShow", true, false) as TvShow
	show._show_banner()
	var banner := show._banner
	var parent := show.get_parent()
	parent.remove_child(show)
	await _wait(0.2)
	_check("the ON AIR banner goes with the show", not is_instance_valid(banner))
	parent.add_child(show)


func _cafe(cafe: Cafe, roof: Rooftop) -> void:
	var met := GameState.regulars.keys()
	var came := {}
	for i in 200:
		came[cafe._pick_person(true)] = true
	var regulars := came.keys().filter(func(id): return id in met)
	_check("regulars come to the café: %s" % ", ".join(PackedStringArray(regulars)), not regulars.is_empty())
	roof.hangout_now()
	came.clear()
	for i in 200:
		came[cafe._pick_person(true)] = true
	_check("but not %s, up on the roof" % " or ".join(PackedStringArray(roof.friends)), not roof.friends.is_empty() and not came.keys().any(func(id): return id in roof.friends))
	await cafe.debug_go_inside(0)
	var step := guide._by_the_stairs(player, { "target": customers.order_counter.interactable, "key": "open_up", "hint": "Open up" })
	_check("from the café to work: '%s', at its door" % step.get("hint", ""), step.get("target") == cafe._exit)


func _weekdays() -> void:
	var real := GameState.date
	for pair in [["2027-01-01", 5], ["2027-01-02", 6], ["2027-01-03", 0], ["2026-12-29", 2]]:
		GameState.date = pair[0]
		_check("%s is weekday %d in the restaurant" % pair, GameClock.restaurant_weekday() == pair[1])
	GameState.date = "2027-01-01"
	_check("Friday's still music night (and the roof's open) after midnight", MusicCorner.is_music_night() and Rooftop.dining_day() and not EventNights.is_event_day())
	GameState.date = real


func _step() -> Dictionary:
	return guide._by_the_stairs(player, guide.next_step(player, {}))


func _check(what: String, passed: bool) -> void:
	print("FLOORS %s %s" % ["ok  " if passed else "FAIL", what])
	ok = ok and passed


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _shot(file: String) -> void:
	var folder := OS.get_environment("SHOTS")
	if folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder.path_join(file))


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


func _find(n: Node, f: Callable, out := []) -> Array:
	if f.call(n):
		out.append(n)
	for c in n.get_children():
		_find(c, f, out)
	return out
