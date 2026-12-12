extends Node

# Stage 4's party room. The stairs are up the dining room's back wall with a
# route to their foot from the door; the room upstairs has eight chairs that
# walk-ins can't be given; a chef goes up and comes down again; a party
# booked now walks in, goes up, sits, and its tickets go on the wheel; served
# and finished, the cake comes out and they pay, with a photo kept. Pictures
# in SHOTS: party_stairs.png, party_stairs_play.png, party_room.png,
# party_guests.png, party_cake.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/party_check.tscn

var main: Node


func _ready() -> void:
	GameState.stage = 4
	GameState.stars = maxi(GameState.stars, 4)
	GameState.party = { "date": "", "day": -999 }
	for record in GameState.regulars.values():  # Friends enough to book the room.
		record["introduced"] = true
		record["relationship"] = maxi(int(record["relationship"]), 30)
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
	var customers := day.customer_manager
	var player := Player.find(get_tree(), 0)
	customers.send_everyone_home()
	customers.accepting_customers = false
	var room := main.find_child("PartyRoom", true, false) as PartyRoom
	ok = _check("the party room's built", room != null) and ok
	if room == null:
		get_tree().quit(1)
		return
	ok = _check("the stairs are in the dining room", main.find_child("PartyStairs", true, false) != null) and ok
	ok = _check("8 chairs upstairs", room.seats.size() == 8) and ok
	ok = _check("walk-ins can't be given them", room.seats.all(func(s): return not s.is_in_group(CustomerManager.SEAT_GROUP))) and ok
	var door := customers.door_point.global_position
	var bottom := room._stairs_bottom()
	var path := customers.routes().route(door, bottom)
	ok = _check("a route from the door to the stairs", not path.is_empty() and (path.back() as Vector3).distance_to(bottom) < 0.3) and ok
	ok = _check("decor keeps off the stairs", Decor.kept_clear(Vector2(-2.0, -4.6))) and ok

	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	player.global_position = bottom + Vector3(0.3, 0.0, 0.5)
	player.reset_physics_interpolation()
	await get_tree().create_timer(1.5).timeout
	await _shot("party_stairs_play.png")
	var focused: Interactable = player.interactor.focused
	ok = _check("at the foot of the stairs it says '%s'" % (focused.prompt_for(0) if focused != null else ""), focused != null and focused.prompt_for(0) == PartyBookings.text("go_up")) and ok
	# Up (by the interact button) and back down.
	player.interactor.try_interact(0)
	await get_tree().create_timer(1.5).timeout
	ok = _check("the chef went upstairs, on the floor", room.is_upstairs(player.global_position) and absf(player.global_position.y) < 0.2) and ok
	await _shot("party_room.png")
	room._go(0, false)
	await get_tree().create_timer(1.5).timeout
	ok = _check("and came back down", player.global_position.distance_to(bottom) < 1.5) and ok

	# A party, during a meal.
	DayCycle.force(DayCycle.Phase.MEAL, PartyBookings._meal_index())
	await get_tree().create_timer(0.5).timeout
	customers.accepting_customers = false
	room.party_now()
	ok = _check("a party got booked (%s)" % PartyBookings.message(room.party), room.party.has("host")) and ok
	var waited := 0.0
	while waited < 60.0 and (room.guests.is_empty() or not room._walking.is_empty() or room.guests.any(func(c): return is_instance_valid(c) and not c.is_seated())):
		await get_tree().create_timer(0.5).timeout
		waited += 0.5
	ok = _check("%d guests sat upstairs (%.0f s)" % [room.guests.size(), waited], not room.guests.is_empty() and room.guests.all(func(c): return c.is_seated() and room.is_upstairs(c.global_position))) and ok
	var tickets := customers.order_board.orders.filter(func(o): return o.customer in room.guests)
	ok = _check("their %d tickets are on the wheel" % tickets.size(), tickets.size() == room.guests.size() and tickets.all(func(o): return o.on_wheel)) and ok
	room._go(0, true)
	await get_tree().create_timer(1.5).timeout
	await _shot("party_guests.png")
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	camera.global_position = room._origin + Vector3(5.5, 4.5, 0.0)
	camera.look_at(room._origin + Vector3(-0.5, 0.6, 0.0))
	await get_tree().create_timer(0.3).timeout
	await _shot("party_guests_wide.png")
	for c in room.guests:
		for o in customers.order_board.orders.filter(func(o): return o.customer == c):
			customers.order_board.remove_order(o)
		c.eat_duration = 1.0
		c.serve(0.9)
	await get_tree().create_timer(2.5).timeout
	ok = _check("everyone's eaten: cake time", room._cake_called) and ok
	var money := GameState.money
	var photos := GameState.party_photos.size()
	room._on_cake(0)
	await get_tree().create_timer(1.2).timeout
	await _shot("party_cake.png")
	await get_tree().create_timer(5.0).timeout
	ok = _check("they paid $%d" % (GameState.money - money), GameState.money > money) and ok
	ok = _check("a party photo's kept", GameState.party_photos.size() == photos + 1) and ok
	ok = _check("they've gone", room.guests.is_empty() and String(room.party.get("state", "")) == "done") and ok
	ok = _check("the photo's on the board (%d up)" % room.photos.shown_count(), room.photos != null and room.photos.shown_count() >= 1) and ok
	camera.global_position = room.photos.global_position + Vector3(0.0, 0.1, 2.3)
	camera.look_at(room.photos.global_position)
	await get_tree().create_timer(1.0).timeout
	await _shot("party_photos.png")

	# Music night: this week's musician plays in the corner.
	var corner := main.find_child("MusicCorner", true, false) as MusicCorner
	ok = _check("the music corner's there", corner != null) and ok
	ok = _check("decor keeps off the music corner", Decor.kept_clear(Vector2(-5.3, -2.35))) and ok
	if corner != null:
		corner.stop_now()  # (The check's clock may say it's music night already.)
		await get_tree().create_timer(1.5).timeout
		var tip_before := GameState.upgrade_bonus("tip_percent")
		corner.play_now()
		await get_tree().create_timer(2.5).timeout
		ok = _check("%s is playing" % corner._name(), MusicCorner.playing and corner._figure != null) and ok
		ok = _check("tips +%.0f%% while they play" % (GameState.upgrade_bonus("tip_percent") - tip_before), GameState.upgrade_bonus("tip_percent") > tip_before) and ok
		ok = _check("their song's on", Music.current_path() == String(corner.musician.get("song", ""))) and ok
		camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
		camera.global_position = corner.global_position + Vector3(2.6, 1.9, 1.2)
		camera.look_at(corner.global_position + Vector3(0, 0.8, 0))
		await get_tree().create_timer(0.6).timeout
		await _shot("music_night.png")
		corner.stop_now()
		await get_tree().create_timer(1.5).timeout
		ok = _check("and stops", not MusicCorner.playing and GameState.upgrade_bonus("tip_percent") == tip_before) and ok

	# From above, the stairs in the dining room.
	camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
	camera.global_position = Vector3(3.0, 4.0, 0.5)
	camera.look_at(Vector3(-2.0, 1.0, -4.6))
	await get_tree().create_timer(0.3).timeout
	await _shot("party_stairs.png")
	print("PARTY ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _check(what: String, passed: bool) -> bool:
	print("PARTY %s %s" % ["ok  " if passed else "FAIL", what])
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
