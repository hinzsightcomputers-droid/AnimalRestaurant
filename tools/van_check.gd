extends Node

# Stage 4's delivery van. At night the cart out front is the van; an
# across-town Moober order is a basket of dishes (one ticket each) with no
# courier, it holds the night up till it's delivered, the van won't leave with
# half a basket, and the drive stops once for the whole basket and pays the
# trip's fee on top. Pictures in SHOTS: van_parked.png, van_phone.png,
# van_cab.png, van_door.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/van_check.tscn

var main: Node


func _ready() -> void:
	GameState.stage = 4
	GameState.stage_building = 4
	GameState.stars = maxi(GameState.stars, 4)
	GameState.phone_unlocked = true
	GameState.app_orders.clear()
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
	day.customer_manager.send_everyone_home()
	day.customer_manager.accepting_customers = false
	day.skip_to(DayCycle.Phase.NIGHT)
	await get_tree().create_timer(2.0).timeout
	var player := Player.find(get_tree(), 0)
	var car: DeliveryCar = _find(main, func(n): return n is DeliveryCar)[0]
	var deliveries := car.manager
	var phone: Phone = _find(main, func(n): return n is Phone)[0]
	phone.set_process(false)  # No calls of its own in the middle of this.
	ok = _check("it's night", DayCycle.is_night()) and ok
	ok = _check("stage 4 has the van", DeliveryCar.has_van()) and ok
	ok = _check("the cart out front is the van", car._is_van) and ok

	# Parked out front.
	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	rig.set_process(false)
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
	camera.global_position = car.global_position + Vector3(4.5, 2.6, 4.5)
	camera.look_at(car.global_position + Vector3(0, 1.0, 0))
	await get_tree().create_timer(0.5).timeout
	await _shot("van_parked.png")
	rig.set_process(true)

	# An across-town order on the phone: the tag and the basket.
	var call := MooberOrders.make_far({ "kind": "townsfolk", "id": GameData.callers[0]["id"] })
	call["basket"] = 2
	GameState.app_orders = [call]
	# The wheel with one clip free: a basket of two can't be opened, so the Guide doesn't say to.
	var stand_ins: Array[Order] = []
	while TicketWheel.free_clips(get_tree()) > 1:
		stand_ins.append(Order.new(null, GameData.random_dish(), {}))
		stand_ins.back().on_wheel = true
		deliveries.order_board.orders.append(stand_ins.back())
	var app_guide: Guide = _find(get_tree().root, func(n): return n is Guide)[0]
	var instead := String(app_guide.next_step(player, {}).get("key", ""))
	ok = _check("one clip free: the Guide cooks before opening a basket of two (%s)" % instead, instead not in ["", "app_order"]) and ok
	for order in stand_ins:
		deliveries.order_board.orders.erase(order)
	ok = _check("room for it: the Guide says to open it", app_guide.next_step(player, {}).get("key", "") == "app_order") and ok
	var interact := InputSetup.action_name(0, "interact")
	phone.moober._view(player)
	await get_tree().create_timer(2.5).timeout
	await _shot("van_phone.png")
	Input.action_press(interact)
	await get_tree().create_timer(0.2).timeout
	Input.action_release(interact)
	for i in 30:  # The two tickets write themselves (a press hurries each).
		if not phone.moober._viewing.has(0):
			break
		await get_tree().create_timer(0.5).timeout
		Input.action_press(interact)
		await get_tree().create_timer(0.1).timeout
		Input.action_release(interact)
	var far_orders := deliveries.order_board.orders.filter(func(o): return DeliveryCar.is_far(o))
	ok = _check("the basket is two tickets (%d)" % far_orders.size(), far_orders.size() == 2) and ok
	ok = _check("no courier comes for it", far_orders.all(func(o): return deliveries.courier_for(o) == null)) and ok
	ok = _check("it holds the night up", deliveries.has_deliveries()) and ok
	if far_orders.size() < 2:
		get_tree().quit(1)
		return

	# Half the basket in the van: it won't drive yet.
	player.set_held_item(null)
	player.tickets.clear()
	player.global_position = car.global_position + car.global_transform.basis.x * -1.8
	player.set_held_item(TakeoutBag.of_dish(CookedDish.new(far_orders[0], 0.9)))
	car._on_interacted(0)
	ok = _check("the first bag's in the van", car.loaded.size() == 1) and ok
	var guide: Guide = _find(get_tree().root, func(n): return n is Guide)[0]
	ok = _check("the Guide doesn't say to drive with half a basket", car.job_for(0) == "" and guide.next_step(player, {}).get("target") != car.interactable) and ok
	ok = _check("it won't drive with half a basket", car._waiting_basket() != "" and car._prompt_for(0).begins_with("Drive")) and ok
	car._on_interacted(0)
	ok = _check("so it doesn't", car.driver < 0) and ok
	player.set_held_item(TakeoutBag.of_dish(CookedDish.new(far_orders[1], 0.9)))
	car._on_interacted(0)
	ok = _check("the whole basket's in", car.loaded.size() == 2 and car._waiting_basket() == "") and ok

	var step := guide.next_step(player, {})
	ok = _check("the Guide says to climb in and drive (\"%s\")" % step.get("hint", ""), step.get("target") == car.interactable and String(step.get("hint", "")).begins_with("The van")) and ok

	# The drive: the cab, the door, paid once with the fee.
	DeliveryDrive.test_autopilot = true
	var money := GameState.money
	car._on_interacted(0)
	await get_tree().create_timer(4.0).timeout
	var drive: DeliveryDrive = _find(car, func(n): return n is DeliveryDrive)[0]
	ok = _check("one stop for the basket", drive._stops().size() == 1) and ok
	await _shot("van_cab.png")
	var shot_door := false
	for i in 240:
		if not is_instance_valid(drive):
			break
		if not shot_door and drive._box != null and is_instance_valid(drive._box):
			await get_tree().create_timer(0.8).timeout
			await _shot("van_door.png")
			shot_door = true
		if drive._box != null and is_instance_valid(drive._box):
			Input.action_press(interact)
			await get_tree().create_timer(0.1).timeout
			Input.action_release(interact)
		await get_tree().create_timer(0.5).timeout
	ok = _check("the drive's done", car.driver < 0) and ok
	var fee := int(DeliveryCar.van_settings().get("far_fee", 0))
	ok = _check("paid with the trip's fee (+$%d, fee %d)" % [GameState.money - money, fee], GameState.money - money > fee) and ok
	ok = _check("the basket's off the board", not deliveries.order_board.orders.any(func(o): return DeliveryCar.is_far(o))) and ok
	ok = _check("nothing holds the night now", not deliveries.has_deliveries()) and ok
	print("VAN ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _check(what: String, passed: bool) -> bool:
	print("VAN %s %s" % ["ok  " if passed else "FAIL", what])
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
