extends Node

# The restaurant at a stage (STAGE=2 by default): the room from above and
# from the play camera, plus checks on the new tables and walls. STAGE=3 also
# checks the bigger kitchen (its strip indoors, two freezers, the counters
# along the old wall stepped out, its new wall solid) and pictures it from
# above, in play and from outside. Run (not
# headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> STAGE=2 godot --resolution 1920x1080 res://tools/stage_check.tscn

var main: Node


func _ready() -> void:
	var stage := int(OS.get_environment("STAGE")) if not OS.get_environment("STAGE").is_empty() else 2
	GameState.stage = stage
	GameState.stars = maxi(GameState.stars, stage)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	var ok := true
	var seats := get_tree().get_nodes_in_group(CustomerManager.SEAT_GROUP)
	var new_seats := seats.filter(func(s): return s.table != null and s.table.spot in ["nook", "bay"])
	ok = _check("%d seats, %d at the new tables" % [seats.size(), new_seats.size()], new_seats.size() == (4 if stage >= 2 else 0)) and ok
	ok = _check("the new strip is indoors", not RestaurantGrounds.outdoors(Vector3(-8.5, 0, 0)) == (stage >= 2)) and ok
	var lamps := get_tree().get_nodes_in_group("pendant_lamps").filter(func(l): return String(l.name).begins_with("PendantLampStage")).size()
	ok = _check("%d pendant lamps over the new tables" % lamps, lamps == (2 if stage >= 2 else 0)) and ok
	ok = _check("the old left wall's spot moved", Decor.spot_position(3).x < -9.0 == (stage >= 2)) and ok
	var player: Node3D = Player.find(get_tree(), 0)
	if player != null:
		player.global_position = Vector3(-6.0, 0.0, 0.5)
	await get_tree().create_timer(2.0).timeout
	await _shot("stage_play.png")
	# Walk the chef into the new strip and against its wall: it should stop at the wall.
	if player != null:
		player.global_position = Vector3(-8.5, 0.0, 0.5)
		await get_tree().create_timer(0.2).timeout
		var start := player.global_position
		for i in 60:
			player.velocity = Vector3(-4.0, 0.0, 0.0)
			player.move_and_slide()
			await get_tree().physics_frame
		ok = _check("the chef stops at the new left wall (x %.2f)" % player.global_position.x, player.global_position.x > -10.2 and player.global_position.x < start.x) and ok
	var big_kitchen := stage >= 3
	ok = _check("the kitchen strip is indoors", not RestaurantGrounds.outdoors(Vector3(-1.0, 0, -8.0)) == big_kitchen) and ok
	var freezers := _find(main, func(n): return n is Freezer)
	ok = _check("%d freezer(s)" % freezers.size(), freezers.size() == (2 if big_kitchen else 1)) and ok
	var boards := _find(main, func(n): return n is ChoppingBoard and n.name == "ChoppingBoardStage")
	ok = _check("the stage's chopping board is there", boards.size() == (1 if big_kitchen else 0)) and ok
	var oven: Node3D = main.get_node("Furniture/Oven")
	ok = _check("the oven by the kitchen's left wall (x %.2f)" % oven.position.x, (oven.position.x < 0.0) == big_kitchen) and ok
	if big_kitchen and player != null:
		player.global_position = Vector3(-0.3, 0.0, -8.0)
		await get_tree().create_timer(0.2).timeout
		for i in 60:
			player.velocity = Vector3(-4.0, 0.0, 0.0)
			player.move_and_slide()
			await get_tree().physics_frame
		ok = _check("the chef stops by the kitchen's new wall (x %.2f)" % player.global_position.x, player.global_position.x > -2.2 and player.global_position.x < -0.3) and ok
		for station_name in ["FreezerStage", "ChoppingBoardStage"]:  # Walk up to each: its prompt should be the one showing.
			var station: Node3D = main.get_node("Furniture/" + station_name)
			player.global_position = station.global_position + station.global_basis.z * 1.0
			player.visual.rotation.y = atan2(-station.global_basis.z.x, -station.global_basis.z.z)
			await get_tree().create_timer(0.6).timeout
			var spot: Interactable = station.interactable
			var reach := Vector2(player.global_position.x - spot.global_position.x, player.global_position.z - spot.global_position.z).length()
			# Free hands: the freezer offers ingredients; the board has nothing to chop, so just in reach.
			var focused: Interactable = player.interactor.focused
			ok = _check("%s in reach (%.2f m of %.2f), prompt '%s'" % [station_name, reach, spot.radius, focused.prompt_for(0) if focused != null else "-"], reach <= spot.radius and (station_name != "FreezerStage" or focused == spot)) and ok
		player.global_position = Vector3(-0.3, 0.0, -8.0)
		await get_tree().create_timer(2.0).timeout
		await _shot("stage_kitchen_play.png")
	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	if big_kitchen:
		camera.global_position = Vector3(2.5, 14.0, -8.3)
		camera.look_at(Vector3(2.5, 0.0, -8.3), Vector3(0, 0, -1))
		camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))  # (Not the roof.)
		await get_tree().create_timer(0.5).timeout
		await _shot("stage_kitchen_top.png")
		camera.cull_mask = 0xFFFFF
		camera.global_position = Vector3(-6.5, 7.0, -4.0)
		camera.look_at(Vector3(0.0, 1.5, -9.0))
		await get_tree().create_timer(0.5).timeout
		await _shot("stage_kitchen_outside.png")
		camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
	camera.global_position = Vector3(-2.0, 22.0, 0.5)
	camera.look_at(Vector3(-2.0, 0.0, 0.0), Vector3(0, 0, -1))
	await get_tree().create_timer(0.5).timeout
	await _shot("stage_top.png")
	print("STAGE ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _check(what: String, passed: bool) -> bool:
	print("STAGE %s %s" % ["ok  " if passed else "FAIL", what])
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
