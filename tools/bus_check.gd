extends Node

# Stage 5's visitors from out of town (BusVisitors, GuestBook,
# data/visitors.json): the bus stop and the guest book lectern are there; the
# bus pulls up, a group from one town walks in as extra customers, the bus
# drives off; a visitor who ate signs a happy line and one who never got served
# a sorry one; a postcard comes days later and is kept in the book; the book
# opens and closes. Pictures in SHOTS: bus_stop.png, bus_visitors.png, guest_book.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/bus_check.tscn

var main: Node
var ok := true


func _ready() -> void:
	GameState.stage = 5
	GameState.stage_building = 5
	GameState.stars = maxi(GameState.stars, 5)
	GameState.guest_book = []
	GameState.postcards_due = []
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
	var day := main.find_child("DayManager", true, false) as DayManager
	var customers := day.customer_manager
	customers.send_everyone_home()
	customers.accepting_customers = false
	await get_tree().create_timer(1.0).timeout
	var visitors := main.find_child("BusVisitors", true, false) as BusVisitors
	_check("the bus stop's there at stage 5", visitors != null and visitors.find_child("BusStop", true, false) != null)
	if visitors == null:
		_finish()
		return
	var lectern := visitors.find_child("GuestBookLectern", true, false) as Node3D
	_check("the guest book's on its lectern", lectern != null and lectern.find_child("Interactable", true, false) != null)
	_check("visitors tip more (+%.0f%%)" % BusVisitors.tip_percent(), BusVisitors.tip_percent() > 0.0)
	var group := BusVisitors.new_group()
	_check("a group of %d, all from %s" % [group.size(), group[0]["town"]], group.size() >= 3 and group.all(func(v): return v["town"] == group[0]["town"]))
	var camera := _camera()
	var rig := _find(main, func(n): return n is CameraRig or n is PlayerView or n is ViewManager)
	for mover in rig:
		mover.set_process(false)
		mover.set_physics_process(false)
	camera.cull_mask = camera.cull_mask | (1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
	camera.look_at_from_position(Vector3(4.0, 3.2, 17.0), Vector3(1.0, 1.0, 9.5), Vector3.UP)
	var before := customers.get_children().filter(func(c): return c is Customer).size()
	visitors.bus_now()
	await get_tree().create_timer(5.5).timeout
	await _shot("bus_stop.png")
	await get_tree().create_timer(3.0).timeout
	var came := customers.get_children().filter(func(c): return c is Customer and not c.visitor.is_empty())
	_check("%d visitors got off the bus" % came.size(), came.size() >= 3 and came.size() == visitors.group.size())
	_check("they came on top of the cap (not paced)", came.all(func(c): return not c.paced))
	_check("named from out of town", came.all(func(c): return c.display_name != "" and c.visitor.has("town")))
	await get_tree().create_timer(2.0).timeout
	camera.look_at_from_position(Vector3(8.0, 3.6, 9.0), Vector3(4.0, 0.8, 3.0), Vector3.UP)
	await get_tree().create_timer(0.6).timeout
	await _shot("bus_visitors.png")
	await get_tree().create_timer(5.0).timeout
	_check("the bus drove off", visitors.bus != null and not visitors.bus.visible)
	_check("only once a day", GameState.bus_last_day == GameState.day_number)
	# One eats well and leaves; another leaves without being served.
	var happy: Customer = came[0]
	var hungry: Customer = came[1]
	happy.serve(0.95)
	await get_tree().create_timer(1.0).timeout
	happy._set_state(Customer.State.LEAVING)
	hungry._set_state(Customer.State.LEAVING)
	await get_tree().create_timer(1.5).timeout
	_check("two signed the book (%d)" % GameState.guest_book.size(), GameState.guest_book.size() == 2)
	var kinds := GameState.guest_book.map(func(e): return e["kind"])
	_check("a great line and a sorry one: %s" % [kinds], "great" in kinds and "sorry" in kinds)
	for entry in GameState.guest_book:
		print("BUS     %s from %s: %s" % [entry["name"], entry["town"], entry["line"]])
	_check("one postcard on its way", GameState.postcards_due.size() == 1)
	if not GameState.postcards_due.is_empty():
		_check("it comes days later", int(GameState.postcards_due[0]["day"]) > GameState.day_number)
		GameState.postcards_due[0]["day"] = GameState.day_number
	_check("it arrives", GuestBook.deliver_postcards() == 1 and GameState.postcards_due.is_empty())
	_check("and is kept in the book", GameState.guest_book.any(func(e): return String(e.get("postcard", "")) != ""))
	for i in 9:  # A few pages' worth.
		GuestBook.sign({ "name": "Test %d" % i, "town": "Saltwick" }, "Frog", "Mochi", 0.6)
	var book := GuestBook.open(main)
	await get_tree().create_timer(0.6).timeout
	_check("the book opens, paused, %d pages" % book.pages(), get_tree().paused and book.pages() == 3)
	book._turn(1)
	await get_tree().process_frame
	book._turn(-1)
	await get_tree().create_timer(0.4).timeout
	await _shot("guest_book.png")
	book._toggle_map()
	await get_tree().create_timer(0.4).timeout
	var tally := TownMapView.tally()
	_check("the map page: %d towns pinned (%s)" % [tally.size(), ", ".join(PackedStringArray(tally.keys()))], book._map.visible and not book._entries.visible and tally.has("Saltwick") and int(tally["Saltwick"]["visitors"]) >= 9)
	_check("  with the postcard counted", tally.values().any(func(c): return int(c["postcards"]) >= 1))
	await _shot("town_map.png")
	book._toggle_map()
	await get_tree().process_frame
	_check("and back to the book", not book._map.visible and book._entries.visible)
	book._finish()
	await get_tree().process_frame
	_check("and closes", not get_tree().paused)
	_finish()


func _camera() -> Camera3D:  # The last current one: the view on screen.
	var found: Camera3D = null
	for cam in get_tree().root.find_children("*", "Camera3D", true, false):
		if (cam as Camera3D).current:
			found = cam
	return found


func _check(what: String, good: bool) -> bool:
	print("BUS   %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
	return good


func _finish() -> void:
	print("BUS   ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_tree().root.get_texture().get_image().save_png(OS.get_environment("SHOTS") + "/" + file)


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
