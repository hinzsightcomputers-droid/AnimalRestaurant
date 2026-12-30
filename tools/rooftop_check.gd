extends Node

# Stage 5's rooftop terrace (Rooftop). The stairs climb the back wall off the
# deck; a chef goes up and comes down; the roof's tables aren't for walk-ins
# till it's serving; then a customer being led goes up with the chef, sits,
# and leaves by the stairs; the busser and self-seating regulars stay down;
# capacity goes up while it serves. After hours, friends round the fire pit:
# a chat is friendship, once a night. Pictures in SHOTS: roof_stairs.png,
# roof_stairs_play.png, roof_dining.png, roof_hangout.png, roof_wide.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/rooftop_check.tscn

var main: Node


func _ready() -> void:
	GameState.stage = 5
	GameState.stars = maxi(GameState.stars, 5)
	GameState.makeover = "lodge"  # (Unpicked, the picker opens and holds the chef.)
	for record in GameState.regulars.values():  # Friends enough for the hangout.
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
	var roof := Rooftop.current
	ok = _check("the rooftop's built", roof != null) and ok
	if roof == null:
		get_tree().quit(1)
		return
	ok = _check("4 tables, 8 chairs up there", roof.seats.size() == 8) and ok
	ok = _check("walk-ins can't be given them yet", roof.seats.all(func(s): return not s.is_in_group(CustomerManager.SEAT_GROUP))) and ok
	var bottom := roof._stairs_bottom()
	var path := customers.routes().route(customers.door_point.global_position, bottom + Vector3(0.4, 0.0, -0.5))
	ok = _check("a route from the front door to the stairs out back", not path.is_empty() and (path.back() as Vector3).distance_to(bottom + Vector3(0.4, 0.0, -0.5)) < 0.5) and ok

	player.global_position = bottom + Vector3(0.5, 0.0, -0.6)
	player.reset_physics_interpolation()
	await get_tree().create_timer(1.5).timeout
	await _shot("roof_stairs_play.png")
	var focused: Interactable = player.interactor.focused
	ok = _check("at the foot of the stairs it says '%s'" % (focused.prompt_for(0) if focused != null else ""), focused != null and focused.prompt_for(0) == Rooftop.text("go_up")) and ok
	player.interactor.try_interact(0)
	await get_tree().create_timer(1.5).timeout
	ok = _check("the chef went up, standing on the roof", Rooftop.is_up(player.global_position) and absf(player.global_position.y) < 0.2) and ok
	roof._go(0, false)
	await get_tree().create_timer(1.5).timeout
	ok = _check("and came back down", player.global_position.distance_to(bottom) < 1.8) and ok

	# Dining: open now, a customer led up and seated, then leaving.
	DayCycle.force(DayCycle.Phase.MEAL, Rooftop.meal_index())
	await get_tree().create_timer(0.5).timeout
	customers.accepting_customers = false
	var cap_before := ArrivalPacing.bonus()
	roof.dine_now()
	ok = _check("the tables take customers now", roof.seats.all(func(s): return s.is_in_group(CustomerManager.SEAT_GROUP))) and ok
	ok = _check("more can be in at once (%d -> %d)" % [cap_before - Rooftop.arrival_bonus(), cap_before + Rooftop.arrival_bonus()], Rooftop.arrival_bonus() > 0) and ok
	var guest: Customer = CustomerManager.CUSTOMER_SCENE.instantiate()
	guest.setup(GameData.random_species(), GameData.random_dish(), null)
	customers.add_child(guest)
	guest.interactable.interacted.connect(customers._on_customer_interacted.bind(guest))
	guest.state_changed.connect(customers._on_customer_state_changed)
	guest.global_position = bottom + Vector3(1.2, 0.0, -0.8)
	guest.reset_physics_interpolation()
	player.global_position = bottom + Vector3(0.5, 0.0, -0.6)
	player.reset_physics_interpolation()
	guest.follow(player)
	customers._leading[0] = guest
	await get_tree().create_timer(0.5).timeout
	ok = _check("leading them, the stairs say '%s'" % roof._up_prompt(0), roof._up_prompt(0) == Rooftop.text("go_up_leading", { "name": guest.display_name })) and ok
	roof._go(0, true)
	await get_tree().create_timer(1.6).timeout
	ok = _check("they came up too", Rooftop.is_up(guest.global_position) and guest.state == Customer.State.FOLLOWING) and ok
	var table: DiningTable = roof.seats[0].table
	player.global_position = table.global_position + Vector3(0.0, 0.0, 1.1)
	player.reset_physics_interpolation()
	await get_tree().create_timer(1.0).timeout
	ok = _check("the table offers to seat them ('%s')" % customers._table_prompt(0, table), not customers._table_prompt(0, table).is_empty()) and ok
	customers._on_table_seat_requested(table, 0)
	var waited := 0.0
	while waited < 10.0 and not guest.is_seated():
		await get_tree().create_timer(0.25).timeout
		waited += 0.25
	ok = _check("seated on the roof (%.1f s)" % waited, guest.is_seated() and Rooftop.is_up(guest.global_position)) and ok
	await get_tree().create_timer(1.0).timeout
	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	await _shot("roof_dining.png")
	var out := customers._route_out(guest.global_position)
	ok = _check("leaving, they head for the top of the stairs", out.size() == 1 and out[0].distance_to(roof._top_of_stairs()) < 0.1) and ok
	ok = _check("the busser keeps downstairs", not _find(main, func(n): return n is Busser).any(func(b): return b._tables().any(func(t): return Rooftop.is_up(t.global_position)))) and ok
	guest.queue_free()
	customers._leading.erase(0)

	# The hangout, after hours.
	for i in 7:  # Not a night when everyone's at the class or on an outing.
		if not roof._pick_friends().is_empty():
			break
		GameClock.set_offset_days(GameClock.offset_days() + 1)
	roof.hangout_now()
	await get_tree().create_timer(1.0).timeout
	ok = _check("%d friends round the fire pit (%s)" % [roof.friends.size(), ", ".join(roof.friends)], roof.friends.size() >= 1) and ok
	await _shot("roof_hangout.png")
	if not roof.friends.is_empty():
		var who: String = roof.friends[0]
		var record: Dictionary = GameState.regulars[who]
		var before := int(record["relationship"])
		player.global_position = roof._figures[0].global_position + Vector3(0.9, 0.0, 0.0)
		player.reset_physics_interpolation()
		await get_tree().create_timer(0.6).timeout
		print("ROOF talk prompt: '%s' locked %s held %s convo %s" % [roof._talk_prompt(0, who), player.movement_locked, player.held_item, player.in_conversation()])
		roof._talk(0, who)
		await get_tree().create_timer(1.2).timeout
		await _shot("roof_chat.png")
		for i in 30:
			if not player.movement_locked:
				break
			await _press()
		await get_tree().create_timer(0.6).timeout
		ok = _check("chatting with %s: friendship %d -> %d" % [who, before, int(record["relationship"])], int(record["relationship"]) > before) and ok
		before = int(record["relationship"])
		roof._talk(0, who)
		await get_tree().create_timer(1.0).timeout
		for i in 30:
			if not player.movement_locked:
				break
			await _press()
		await get_tree().create_timer(0.6).timeout
		ok = _check("but only once a night", int(record["relationship"]) == before) and ok
	roof._look(0)
	# Wide, from above.
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	camera.global_position = roof._origin + Vector3(9.0, 8.0, 0.0)
	camera.look_at(roof._origin)
	await get_tree().create_timer(0.4).timeout
	await _shot("roof_wide.png")
	camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
	camera.global_position = Vector3(1.5, 4.5, -10.5)
	camera.look_at(Vector3(-6.0, 1.2, -5.6))
	await get_tree().create_timer(0.4).timeout
	await _shot("roof_stairs.png")
	print("ROOF ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _press() -> void:
	Input.action_press("p0_interact")
	await get_tree().create_timer(0.1).timeout
	Input.action_release("p0_interact")
	await get_tree().create_timer(0.35).timeout


func _check(what: String, passed: bool) -> bool:
	print("ROOF %s %s" % ["ok  " if passed else "FAIL", what])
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
