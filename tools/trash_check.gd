extends Node

# The kitchen trash bin, plus the other fixes from the 2026-12-01 play notes:
# throwing out a plate, a drink and ingredients (a still-wanted order goes back
# to waiting, a dine-in plate goes back on the rack); customers' walk along the
# front of the room clears the menu board; dirty dishes in a bin show their
# leftovers; the Sharp Knife widens the perfect window instead of cutting chops.
# A picture of a chef holding a plate at the bin. Run (not headless) with
# APPDATA pointing at a copy of a save with an account, and SHOTS=<folder>:
#   godot --resolution 1280x720 res://tools/trash_check.tscn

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
	var bin: TrashBin = get_tree().get_first_node_in_group(TrashBin.GROUP)
	var sink: Sink = get_tree().get_first_node_in_group(Sink.GROUP)
	var board: OrderBoard = bin.order_board
	_check("the bin is in the kitchen", bin != null and board != null)
	var dish: Dictionary = GameData.menu()[0]

	# In front of it: nothing to offer empty-handed, a prompt with a plate.
	player.global_position = bin.global_position + bin.global_transform.basis.z * 0.6
	player.set_held_item(null)
	_check("no prompt with empty hands", bin._prompt_for(0) == "")
	var customer_order := board.add_delivery(dish, {})
	customer_order.customer = Customer.new()  # Dine-in, as far as the plate goes.
	board.set_state(customer_order, Order.State.READY)
	player.set_held_item(CookedDish.new(customer_order, 0.9))
	_check("prompt names the dish", bin._prompt_for(0) == "Throw out the %s" % dish.get("name", ""))
	await get_tree().create_timer(0.5).timeout
	_check("the bin's prompt shows for a chef by it", player.interactor.focused == bin.interactable)
	await _look_at(bin.global_position + Vector3(0.0, 0.6, 0.0), Vector3(0.0, 1.0, 2.4))
	await _shot("trash_bin.png")

	# A plate still wanted: back to waiting, and the plate back on the rack.
	var plates_before := sink.plates
	bin.throw_out(0)
	_check("plate thrown out", player.held_item == null)
	_check("its order needs making again", customer_order.state == Order.State.WAITING and customer_order in board.orders)
	_check("the plate goes back on the rack", sink.plates == plates_before + 1)
	customer_order.customer.free()
	customer_order.customer = null

	# A plate nobody wants any more (its order's gone): just thrown out.
	var gone := Order.new(null, dish)
	player.set_held_item(CookedDish.new(gone, 0.9))
	plates_before = sink.plates
	bin.throw_out(0)
	_check("a gone order's plate thrown out", player.held_item == null and not gone in board.orders and sink.plates == plates_before)

	# Ingredients: their order back to waiting.
	board.set_state(customer_order, Order.State.GATHERED)
	player.set_held_item(Ingredients.new(customer_order))
	_check("prompt for ingredients", bin._prompt_for(0) == "Throw out the ingredients")
	bin.throw_out(0)
	_check("ingredients thrown out, order waiting", player.held_item == null and customer_order.state == Order.State.WAITING)
	board.remove_order(customer_order)

	# It asks first, "keep it" picked to start: pressing through keeps it.
	var keep := Drink.new(GameData.drink_menu()[0])
	player.set_held_item(keep)
	bin._on_interacted(0)
	await get_tree().create_timer(1.5).timeout
	var boxes := _find(get_tree().root, func(n): return n is ConversationBox)
	var ask: ConversationBox = boxes[0] if not boxes.is_empty() else null
	_check("it asks before throwing out", ask != null and ask.is_choosing() and ask.highlighted() == 0 and player.movement_locked)
	await _shot("trash_confirm.png")
	if ask != null:
		ask.pick()
	await get_tree().create_timer(0.3).timeout
	_check("keeping it keeps it", player.held_item == keep and not player.movement_locked)
	bin._on_interacted(0)
	await get_tree().create_timer(1.5).timeout
	ask = _find(get_tree().root, func(n): return n is ConversationBox)[0]
	ask.highlight(1)
	ask.pick()
	await get_tree().create_timer(0.3).timeout
	_check("saying yes throws it out", player.held_item == null)

	# Drinks off a tray one at a time.
	var drinks := GameData.drink_menu()
	player.take(Drink.new(drinks[0]))
	player.take(Drink.new(drinks[0]))
	_check("prompt for a drink", bin._prompt_for(0) == "Throw out the %s" % drinks[0].get("name", ""))
	bin.throw_out(0)
	_check("one drink thrown, the next to hand", player.carrying() == 1 and player.held_item is Drink)
	bin.throw_out(0)
	_check("both drinks thrown", player.carrying() == 0)

	# A dish bin can't go in.
	player.set_held_item(DishBin.new())
	_check("no prompt for a dish bin", bin._prompt_for(0) == "")
	player.set_held_item(null)

	# The walk along the front of the room clears the menu board.
	var manager: CustomerManager = _find(main, func(n): return n is CustomerManager)[0]
	var menu_board := MenuBoard.find(get_tree())
	var shape: CollisionShape3D = _find(menu_board, func(n): return n is CollisionShape3D)[0]
	var box := (shape.shape as BoxShape3D).size
	var lane_z := manager.door_point.global_position.z
	var nearest := INF
	for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, 1)]:
		var at: Vector3 = shape.global_transform * (corner * box * 0.5)
		nearest = minf(nearest, at.z - lane_z)
	print("TRASH  the board's nearest corner is %.2f m in front of the lane (z %.2f)" % [nearest, lane_z])
	_check("the front lane clears the menu board by a customer's width", nearest >= 0.25)
	var door_x := manager.door_point.global_position.x
	var board_right := -INF
	for corner in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(-1, 0, 1), Vector3(1, 0, 1)]:
		board_right = maxf(board_right, (shape.global_transform * (corner * box * 0.5)).x)
	_check("coming in at the door doesn't cross the board", door_x - board_right >= 0.3)

	# Dirty dishes show their leftovers.
	var bin_model := DishBinModel.new()
	add_child(bin_model)
	bin_model.set_dishes([DiningTable.PLATE_MODEL, DiningTable.PLATE_MODEL])
	var grime := _find(bin_model, func(n): return String(n.name).begins_with("Grime"))
	_check("every dirty dish has its splotches", grime.size() == DishBinModel.GRIME_SPLOTCHES * 2)
	bin_model.queue_free()
	# In a bowl they sit on its inside, not under it (its floor is about 4 cm up).
	var bowl_bin := DishBinModel.new()
	add_child(bowl_bin)
	player.global_position = bin.global_position + Vector3(0.0, 0.0, 3.0)  # Out of the picture.
	bowl_bin.global_position = bin.global_position + bin.global_transform.basis.z * 0.7
	var started := Time.get_ticks_msec()
	bowl_bin.set_dishes([DiningTable.PLATE_MODEL, "res://design/restaurant/bowl_dirty.glb", "res://design/restaurant/bowl_dirty.glb"])
	print("TRASH  measuring the dishes took %d ms" % (Time.get_ticks_msec() - started))
	var bowl: Node3D = bowl_bin.contents.get_child(1)
	var lowest := INF
	for splotch: Node3D in _find(bowl, func(n): return String(n.name).begins_with("Grime")):
		lowest = minf(lowest, splotch.position.y)
	print("TRASH  the lowest splotch in a bowl is %.3f m up" % lowest)
	_check("a bowl's leftovers sit on its inside", lowest > 0.036 and lowest < 0.08)
	var plate_y := INF
	for splotch: Node3D in _find(bowl_bin.contents.get_child(0), func(n): return String(n.name).begins_with("Grime")):
		plate_y = minf(plate_y, splotch.position.y)
	_check("a plate's leftovers sit on it", plate_y > 0.004 and plate_y < 0.015)
	await _look_at(bowl_bin.global_position + Vector3(0.0, 0.05, 0.0), Vector3(0.0, 0.45, 0.25))
	await _shot("dirty_bowls.png")
	bowl_bin.queue_free()

	# The Sharp Knife: same chops, a wider perfect window.
	var chop := ChopAction.new()
	var plain := chop.perfect_seconds
	chop._sharpen(1.0)
	_check("sharp knife widens the perfect window", chop.perfect_seconds > plain * 2.0 and chop.beat_tolerance > 0.25)
	_check("sharp knife no longer takes chops away", float(GameData.get_upgrade("sharp_knife").get("bonus", {}).get("chops", 0.0)) == 0.0)

	# Stitches wipes his own table: the call catches itself.
	var said: Array[String] = []
	var listen := func(text: String): said.append(text)
	GameEvents.message.connect(listen)
	var table: DiningTable = _find(main, func(n): return n is DiningTable)[0]
	var was_spills := table.spills.size()
	table.make_dirty(table.global_position + Vector3(0.2, 0.82, 0.0), {}, false, "Stitches")
	await get_tree().create_timer(1.6).timeout
	GameEvents.message.disconnect(listen)
	print("TRASH  said: ", said)
	_check("the call starts, then catches itself", said.size() >= 2 and said[0].ends_with("—") and "Stitches really did wipe it" in said[1])
	_check("no spills from a wiped table", table.spills.size() == was_spills)

	# Moober orders stick to the meal being served: nothing off the lunch menu at breakfast.
	var saved_phase := DayCycle.phase
	var saved_meal := DayCycle.meal
	DayCycle.phase = DayCycle.Phase.MEAL
	DayCycle.meal = 0  # Breakfast.
	var on := GameData.meal_menu().map(func(d): return d["id"])
	var wrong := []
	for i in 40:
		for caller in GameData.callers:
			var built := PhoneCalls.build({ "kind": "townsfolk", "id": caller["id"] }, "")
			if not built["dish"].is_empty() and not built["dish"]["id"] in on:
				wrong.append("%s: %s" % [caller["id"], built["dish"]["id"]])
		for regular_id in GameState.regulars:
			var built := PhoneCalls.build({ "kind": "order", "id": regular_id }, "")
			if not built["dish"].is_empty() and not built["dish"]["id"] in on:
				wrong.append("%s: %s" % [regular_id, built["dish"]["id"]])
	DayCycle.phase = saved_phase
	DayCycle.meal = saved_meal
	print("TRASH  breakfast menu %s, off-menu Moober orders: %s" % [on, wrong.slice(0, 5)])
	_check("Moober orders at breakfast are all breakfast dishes", wrong.is_empty())

	print("TRASH  done, %d failure(s)" % failures)
	get_tree().quit()


func _check(what: String, ok: bool) -> void:
	print("TRASH  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _look_at(point: Vector3, offset: Vector3) -> void:
	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	camera.global_position = point + CameraRig.screen_to_world(offset)
	camera.look_at(point)
	await get_tree().create_timer(0.4).timeout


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


func _find(root: Node, test: Callable) -> Array:
	var found := []
	for child in root.get_children():
		if test.call(child):
			found.append(child)
		found.append_array(_find(child, test))
	return found
