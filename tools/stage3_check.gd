extends Node

# Stage 3's patio and kitchen garden. The patio: its three tables (six seats)
# are there with no pendant lamps, the front door stays open to chefs, a
# customer's route from the door reaches each patio chair, decor keeps off the
# deck; pictures from above, from the play camera and lit at night. The
# garden: six beds; plant, water, a night's growing (only watered beds grow),
# ripe, harvest into the pantry; a dish it freshens takes a crop when ordered
# (order.fresh) and one it doesn't, doesn't. Pictures in SHOTS:
# s3_patio_top.png, s3_patio_play.png, s3_patio_night.png, s3_garden.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/stage3_check.tscn

var main: Node


func _ready() -> void:
	GameState.stage = 3
	GameState.stars = maxi(GameState.stars, 3)
	GameState.garden = []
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
	var ok := true
	var day := main.find_child("DayManager", true, false) as DayManager
	var player := Player.find(get_tree(), 0)
	day.customer_manager.send_everyone_home()
	day.customer_manager.accepting_customers = false

	# The patio.
	var patio_seats := get_tree().get_nodes_in_group(CustomerManager.SEAT_GROUP).filter(func(s): return s.table != null and String(s.table.spot).begins_with("patio"))
	ok = _check("%d patio seats" % patio_seats.size(), patio_seats.size() == 8) and ok
	var deck_seats := get_tree().get_nodes_in_group(CustomerManager.SEAT_GROUP).filter(func(s): return s.table != null and String(s.table.spot).begins_with("deck"))
	ok = _check("%d back deck seats" % deck_seats.size(), deck_seats.size() == 6) and ok
	ok = _check("back deck built", _find(get_tree().root, func(n): return n is BackDeck).size() == 1) and ok
	ok = _check("the patio's built", main.find_child("Patio", true, false) != null) and ok
	var lamps := get_tree().get_nodes_in_group("pendant_lamps").filter(func(l): return l.global_position.z > 5.2)
	ok = _check("no pendant lamps out on the patio", lamps.is_empty()) and ok
	var routes := day.customer_manager.routes()
	var door := day.customer_manager.door_point.global_position
	for seat in patio_seats:
		var approach: Vector3 = seat.get_node("ApproachPoint").global_position
		var path := routes.route(door, approach)
		var reaches: bool = not path.is_empty() and (path.back() as Vector3).distance_to(approach) < 0.05
		var length := 0.0
		var last := door
		for point in path:
			length += last.distance_to(point)
			last = point
		ok = _check("a route from the door to %s (%.1f m)" % [seat.name, length], reaches and length < 22.0) and ok
	ok = _check("decor keeps off the deck", Decor.kept_clear(Vector2(-4.6, 6.0)) and Decor.kept_clear(Vector2(-7.6, 7.8))) and ok
	ok = _check("the patio isn't indoors", RestaurantGrounds.outdoors(Vector3(-4.6, 0.0, 7.0))) and ok
	# The chef walks out the front door to the patio during service.
	DayCycle.force(DayCycle.Phase.MEAL, 0)
	await get_tree().create_timer(0.5).timeout
	player.global_position = Vector3(5.0, 0.0, 3.6)
	var walk := 0.0
	while walk < 3.0:
		player.velocity = Vector3(0, 0, 1) * player.move_speed
		player.move_and_slide()
		await get_tree().physics_frame
		walk += get_physics_process_delta_time()
	ok = _check("a chef can walk out the front door in service (z %.2f)" % player.global_position.z, player.global_position.z > 5.6) and ok
	player.global_position = Vector3(-3.0, 0.0, 6.2)
	await get_tree().create_timer(1.5).timeout
	await _shot("s3_patio_play.png")
	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	camera.global_position = Vector3(-3.0, 16.0, 6.0)
	camera.look_at(Vector3(-3.0, 0.0, 5.9), Vector3(0, 0, -1))
	camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
	await get_tree().create_timer(0.5).timeout
	await _shot("s3_patio_top.png")
	var patio := main.find_child("Patio", true, false) as Patio
	camera.cull_mask = 0xFFFFF
	camera.global_position = Vector3(4.5, 4.2, 11.5)
	camera.look_at(Vector3(-3.5, 1.2, 6.5))
	main.find_child("DayManager", true, false)._light(GameData.day_settings.get("closing", {}).get("lighting", {}), 0.0)
	patio._lit = 0
	patio._bulb_material.emission_energy_multiplier = 2.4
	for light in patio._lights:
		light.visible = true
	await get_tree().create_timer(1.0).timeout
	await _shot("s3_patio_night.png")

	# The garden.
	var garden := main.find_child("KitchenGarden", true, false) as KitchenGarden
	ok = _check("the kitchen garden's there with 6 beds", garden != null and KitchenGarden.beds().size() == 6) and ok
	if garden != null:
		garden.plant(0, "carrot")
		garden.plant(1, "strawberry")
		ok = _check("planted two", KitchenGarden.beds()[0].get("crop", "") == "carrot" and KitchenGarden.beds()[1].get("crop", "") == "strawberry") and ok
		garden.water(0)
		ok = _check("bed 0 watered today", KitchenGarden.watered_today(KitchenGarden.beds()[0])) and ok
		KitchenGarden.grow_overnight(GameState.date)
		ok = _check("only the watered bed grew", int(KitchenGarden.beds()[0]["grown"]) == 1 and int(KitchenGarden.beds()[1]["grown"]) == 0) and ok
		KitchenGarden.beds()[0]["watered_on"] = GameState.date
		KitchenGarden.grow_overnight(GameState.date)
		ok = _check("carrots ripe after 2 watered days", KitchenGarden.is_ripe(KitchenGarden.beds()[0])) and ok
		KitchenGarden.beds()[2] = { "crop": "tomato", "grown": 1, "watered_on": GameState.date }
		garden._refresh()
		var before := int(GameState.pantry.get("carrot", 0))
		camera.global_position = Vector3(-4.5, 4.5, -4.8)
		camera.look_at(Vector3(-7.7, 0.2, -8.0))
		await get_tree().create_timer(1.0).timeout
		await _shot("s3_garden.png")
		garden.harvest(0)
		ok = _check("harvested 2 carrots into the pantry", int(GameState.pantry.get("carrot", 0)) == before + 2 and KitchenGarden.beds()[0].is_empty()) and ok
		ok = _check("the pantry names them: '%s'" % Pantry.item_name("carrot"), Pantry.item_name("carrot") == "Carrots") and ok
		var soup := Order.new(null, GameData.get_dish("vegetable_soup"))
		ok = _check("vegetable soup takes a fresh carrot", KitchenGarden.freshen(soup) and soup.fresh and int(GameState.pantry.get("carrot", 0)) == before + 1) and ok
		var cake := Order.new(null, GameData.get_dish("honey_pancakes"))
		ok = _check("honey pancakes don't", not KitchenGarden.freshen(cake) and not cake.fresh) and ok
	# Bookings: a fresh plan with two regulars gets one or two booked tables.
	var ids: Array = GameState.regulars.keys().slice(0, 3)
	var plan := [[{ "regular": ids[0] }, { "regular": ids[1] }], [{ "regular": ids[2] }]]
	TableBookings.book(plan)
	var booked := 0
	for meal in plan:
		for entry in meal:
			booked += 1 if entry.has("booking") else 0
	ok = _check("bookings are open at stage 3", TableBookings.is_open()) and ok
	ok = _check("%d of 3 planned regulars booked" % booked, booked >= 1 and booked <= 2) and ok
	var booked_entry := { "regular": ids[0], "booking": "window" }
	day.customer_manager.start_phase([booked_entry], [])
	var window: DiningTable = null
	for table in day.customer_manager._tables():
		if table.spot == "window":
			window = table
	ok = _check("the window table shows Reserved", window != null and window.is_reserved()) and ok
	var other_tables := day.customer_manager._tables().filter(func(t): return t.is_reserved())
	ok = _check("only that one", other_tables.size() == 1) and ok
	print("   message: ", TableBookings.message({ "name": "Mabel", "spot": "window", "meal": 0 }))
	if window != null:
		camera.global_position = window.global_position + Vector3(2.2, 1.8, 0.0)
		camera.look_at(window.global_position + Vector3(0, 0.8, 0))
		await get_tree().create_timer(0.6).timeout
		await _shot("s3_reserved.png")
	day.customer_manager._unbook(String(ids[0]))
	ok = _check("unbooked: the card's gone", window != null and not window.is_reserved()) and ok
	# The photo wall: two best friends pinned up.
	for i in 2:
		GameState.regulars[ids[i]]["relationship"] = 90
	var old_wall := main.find_child("PhotoWall", true, false)
	ok = _check("the photo wall's up", old_wall != null) and ok
	if old_wall != null:
		var wall := PhotoWall.make(old_wall.record)
		var holder := old_wall.get_parent()
		print("   the game's photo wall was at ", old_wall.global_position)
		old_wall.free()
		holder.add_child(wall)
		await get_tree().create_timer(0.3).timeout
		ok = _check("best friends pinned: %d" % wall.shown.size(), wall.shown.size() >= 2) and ok
		print("   photo wall at ", wall.global_position, " turn ", wall.rotation_degrees.y)
		await get_tree().create_timer(2.0).timeout
		camera.global_position = wall.global_position + wall.global_basis.z * 3.2 + Vector3(0, 0.1, 0)
		camera.look_at(wall.global_position)
		await get_tree().create_timer(0.3).timeout
		await _shot("s3_photo_wall.png")
	print("STAGE3 ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _check(what: String, passed: bool) -> bool:
	print("STAGE3 %s %s" % ["ok  " if passed else "FAIL", what])
	return passed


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
