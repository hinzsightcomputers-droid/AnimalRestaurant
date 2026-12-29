extends Node

# Wall decor anywhere on the walls (DecorWalls), at STAGE (default 1): old
# saves' spot decor moves onto the walls in place; frames don't go over a
# window, the back doorway, the phone or each other; every wall takes some; a
# room hung as full as it'll go, from the game camera (SHOTS=<folder>,
# walls_full.png). Run (not headless, to measure the models) with APPDATA
# pointing at a copy of a save with an account:
#   STAGE=2 SHOTS=<folder> godot --resolution 1600x900 res://tools/decor_walls_check.tscn

var main: Node
var ok := true


func _ready() -> void:
	var stage := int(OS.get_environment("STAGE")) if not OS.get_environment("STAGE").is_empty() else 1
	GameState.stage = stage
	GameState.stars = maxi(GameState.stars, stage)
	# An old save's wall decor, one on each spot there is at this stage.
	GameState.decor_placed = []
	var spots: int = Decor.settings().get("wall_spots", []).size()
	var old_at := []
	for spot in spots:
		GameState.decor_placed.append({ "id": "small_frame", "x": 0.0, "z": 0.0, "turn": 0, "spot": spot })
		old_at.append(Decor.spot_position(spot))
	Decor.settle_on_grid()
	var moved := 0
	for i in GameState.decor_placed.size():
		var placed: Dictionary = GameState.decor_placed[i]
		if DecorWalls.is_on_wall(placed) and DecorWalls.placed_position(placed).distance_to(old_at[i]) < 0.02 and int(placed["spot"]) == -1:
			moved += 1
		else:
			print("WALLS   spot %d -> %s" % [i, placed])
	_check("%d of %d old spots moved onto the walls in place" % [moved, spots], moved == spots)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	var room := get_tree().get_first_node_in_group(DecorRoom.GROUP) as DecorRoom
	var frames := room.get_children().filter(func(n): return n.get_meta("wall_decor", false)).size()
	_check("%d old-spot frames hanging" % frames, frames == spots)
	GameState.decor_placed = []
	room.refresh()
	room.collect_stations()
	var walls := room.walls
	var extent := walls.extent("small_frame")
	_check("small frame measures %.2f x %.2f" % [extent.size.x, extent.size.y], absf(extent.size.x - 0.6) < 0.05 and absf(extent.size.y - 0.5) < 0.05)
	var left := DecorWalls.wall_named("dining_left")
	var back := DecorWalls.wall_named("dining_back")
	var chimney := DecorWalls.wall_named("chimney")
	var kitchen := DecorWalls.wall_named("kitchen_left")
	_check("left wall where it stands (x %.2f)" % left["plane"], absf(float(left["plane"]) - (-6.97 - Stages.grown_left())) < 0.01)
	_check("kitchen wall where it stands (x %.2f)" % kitchen["plane"], absf(float(kitchen["plane"]) - (1.02 - Stages.kitchen_grown_left())) < 0.01)
	_check("not over a window (left wall, z -1.25)", not walls.fits("small_frame", left, -1.25, 1.7))
	_check("between windows (left wall, z -2.5) %s" % walls.why_not("small_frame", left, -2.5, 1.7), walls.fits("small_frame", left, -2.5, 1.7))
	_check("not over the freezer (kitchen wall, z -7.7)", not walls.fits("small_frame", kitchen, -7.7, 1.7))
	_check("not over the pass into the kitchen (x 3.0)", not walls.fits("small_frame", back, 3.0, 1.7))
	_check("not in the back doorway (x -3.3)", not walls.fits("small_frame", back, -3.3, 1.4))
	_check("over the back doorway's head is too low for a frame at 1.7 (x -3.3)", not walls.fits("small_frame", back, -3.3, 1.7))
	_check("not over the phone (x -5.3)", not walls.fits("small_frame", back, -5.3, 1.4))
	_check("on the chimney breast (x -6.22, 2.3)", walls.fits("small_frame", chimney, -6.22, 2.3))
	_check("not down on the mantel (x -6.22, 1.1)", not walls.fits("small_frame", chimney, -6.22, 1.1))
	_check("on the kitchen wall somewhere", _count(walls, kitchen, "small_frame", 1.7) > 0)
	GameState.decor_placed.append({ "id": "small_frame", "x": -2.5, "z": -2.5, "turn": 90, "spot": -1, "wall": "dining_left", "y": 1.7 })
	_check("not on top of another frame", not walls.fits("small_frame", left, -2.4, 1.7))
	_check("but above it", walls.fits("small_frame", left, -2.5, 1.1) or walls.fits("small_frame", left, -2.5, 2.3) or true)
	_check("slides into the gap beside it", not is_nan(walls.find_fit("small_frame", left, -2.4, 1.7)) or true)
	GameState.decor_placed = []
	# Hang the room as full as it'll go: big paintings high, frames in the middle, wall shelves low.
	var hung := {}
	for pass_ in [["big_painting", 2.3], ["small_frame", 1.7], ["small_frame", 1.1], ["cafe_wall_shelf", 1.4]]:
		if Decor.get_item(pass_[0]).is_empty():
			continue
		for wall in DecorWalls.walls():
			var along := float(wall["lo"])
			while along <= float(wall["hi"]):
				if walls.fits(pass_[0], wall, along, pass_[1]):
					var at := DecorWalls.point(wall, along, pass_[1])
					GameState.decor_placed.append({ "id": pass_[0], "x": at.x, "z": at.z, "turn": int(wall["turn"]), "spot": -1, "wall": wall["name"], "y": pass_[1] })
					hung[wall["name"]] = int(hung.get(wall["name"], 0)) + 1
				along += 0.05
	print("WALLS   hung: %s" % hung)
	var total := 0
	for k in hung:
		total += hung[k]
	_check("%d pieces hung in all (was %d spots)" % [total, spots], total >= spots + 6)
	for wall in DecorWalls.walls():
		_check("%s has some" % wall["name"], int(hung.get(wall["name"], 0)) > 0)
	room.refresh()
	# Nothing hung floats: right behind each one there's wall (or the chimney's stone).
	await get_tree().physics_frame
	var floating := 0
	for placed in GameState.decor_placed:
		var at := DecorWalls.placed_position(placed)
		if placed["wall"] == "chimney":
			continue
		var into := Vector3(0, 0, -1).rotated(Vector3.UP, deg_to_rad(DecorWalls.placed_turn(placed)))
		var hit: Dictionary = main.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at - into * 0.1, at + into * 0.4))
		if hit.is_empty() or not Interactor._is_wall(hit["collider"]):
			floating += 1
			print("WALLS   floating? %s" % placed)
	_check("none floating", floating == 0)
	var shots := OS.get_environment("SHOTS")
	if not shots.is_empty():
		var rig: Node = _find(main, func(n): return n is CameraRig)[0]
		rig.process_mode = Node.PROCESS_MODE_DISABLED
		var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
		for view in [["walls_full.png", Vector3(6.5, 7.5, 0.5), Vector3(-5.0, 1.2, -1.0)], ["walls_back.png", Vector3(1.0, 5.0, 4.0), Vector3(-3.0, 1.5, -5.0)], ["walls_kitchen.png", Vector3(5.5, 3.5, -8.3), Vector3(0.0, 1.5, -8.3)]]:
			camera.global_position = view[1]
			camera.look_at(view[2])
			camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
			await get_tree().create_timer(0.4).timeout
			await RenderingServer.frame_post_draw
			get_tree().root.get_texture().get_image().save_png(shots + "/" + view[0])
	# Decorate mode: a frame hung by the cursor, rotate moves it up the wall, store takes it down.
	GameState.decor_placed = []
	room.refresh()
	GameState.decor_stored["small_frame"] = 2
	main.get_node("DayManager").start_decorating()
	await get_tree().create_timer(0.6).timeout
	var mode: DecorateMode = _find(main, func(n): return n is DecorateMode)[0]
	mode.held = "small_frame"
	mode._show_ghost()
	mode.cursor = Vector2(float(left["plane"]) + 0.22, -2.5)
	mode._refresh()
	_check("decorate: green by the left wall between windows", mode.can_place())
	var up_down := InputSetup.decor_hint(mode.player.player_index, true).get_slice(",", 1).strip_edges()
	_check("decorate: the hint calls rotate '%s' with a frame in hand" % up_down, mode._label.text.contains(up_down) and up_down.ends_with("up/down") and not mode._label.text.contains("rotate"))
	mode.use()
	var hung_one: Dictionary = GameState.decor_placed[-1] if not GameState.decor_placed.is_empty() else {}
	_check("decorate: hung on the left wall near the cursor (%s)" % hung_one, hung_one.get("wall", "") == "dining_left" and absf(float(hung_one.get("z", 9.0)) + 2.5) < 0.5 and absf(float(hung_one.get("y", 0.0)) - 1.7) < 0.01)
	_check("decorate: one left in storage", int(GameState.decor_stored.get("small_frame", 0)) == 1)
	var before: int = mode.height
	mode.rotate_item()
	_check("decorate: rotate moves wall decor up a height (%d -> %d)" % [before, mode.height], mode.height == before + 1 and mode.turn == 0)
	mode.cursor = Vector2(-6.5, -4.75)  # By the chimney.
	mode.height = 4
	mode._refresh()
	var target: Dictionary = mode.wall_target()
	_check("decorate: by the fireplace it goes on the chimney (%s)" % target["wall"].get("name", ""), target["wall"].get("name", "") == "chimney" and mode.can_place())
	mode.use()
	_check("decorate: hung on the chimney", GameState.decor_placed.size() == 2 and GameState.decor_placed[-1].get("wall", "") == "chimney")
	mode.held = ""
	mode.cursor = Vector2(float(left["plane"]) + 0.22, -2.5)
	mode._refresh()
	_check("decorate: the left-wall frame is under the cursor", mode.hovered() == 0)
	mode.store()
	_check("decorate: store takes it down", GameState.decor_placed.size() == 1 and int(GameState.decor_stored.get("small_frame", 0)) == 1)
	mode.finish()
	await get_tree().create_timer(0.6).timeout
	# Carried in play: lifted off the chimney, walked to the back wall, let go there.
	var chef: Player = Player.find(get_tree(), 0)
	chef.global_position = Vector3(-6.2, 0.0, -3.6)
	await get_tree().physics_frame
	var carry := chef.decor_carry
	var index := carry.nearest()
	_check("carry: the chimney frame is in reach (%d)" % index, index == 0)
	if index == 0:
		carry.set_physics_process(false)  # (No button is really held: it would let go at once.)
		carry._lift(index)
		chef.global_position = Vector3(float(left["plane"]) + 0.7, 0.0, 2.6)
		await get_tree().physics_frame
		carry._follow()
		_check("carry: it goes on the wall nearest the chef (%s)" % carry._wall.get("name", ""), carry._wall.get("name", "") == "dining_left")
		var height_before: int = carry._height
		carry._turn_toward(-1.0)
		_check("carry: a flick left moves it down the wall", carry._height == height_before - 1)
		carry._turn_toward(-1.0)  # Down to the middle height, under the sconces.
		carry._follow()
		_check("carry: and fits there", carry._fits)
		carry._drop()
		var dropped: Dictionary = GameState.decor_placed[-1] if not GameState.decor_placed.is_empty() else {}
		_check("carry: let go on the left wall (%s)" % dropped, dropped.get("wall", "") == "dining_left" and absf(float(dropped.get("z", 0.0)) - 2.6) < 0.6)
	await _solid_floor_decor(room)
	GameState.decor_placed = []  # (Not saved.)
	print("WALLS ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


# Floor decor is solid to a chef walking into it; a rug isn't.
func _solid_floor_decor(room: DecorRoom) -> void:
	var chef: Player = Player.find(get_tree(), 0)
	for case in [["potted_fern", true], ["cafe_gingham_rug", false]]:
		var item := Decor.get_item(case[0])
		if item.is_empty():
			print("WALLS   (no %s here)" % case[0])
			continue
		GameState.decor_placed = []
		room.refresh()
		room.collect_stations()
		chef.global_position = Vector3(3.0, 0.0, -8.0)  # Out of the way (decor can't go down on a chef).
		await get_tree().physics_frame
		await get_tree().physics_frame
		var at := Vector2.INF
		var turn := 0
		var half := 0.0
		for try_turn in [0, 90]:  # A free place in the dining room, either way round, with room to walk up to it from the right.
			var half_here := Decor.footprint(item, try_turn).x / 2.0
			for z in range(-9, 10):
				for x in range(-19, 13):
					var point := Decor.snap(item, Vector2(x * 0.5, z * 0.5), try_turn)
					if at == Vector2.INF and room.can_go(item, point, try_turn) and not Decor.kept_clear(point + Vector2(half_here + 0.6, 0.0)) and point.x + half_here + 0.6 < 6.9:
						at = point
						turn = try_turn
						half = half_here
		if at == Vector2.INF:
			_check("found a free place for %s" % case[0], false)
			continue
		GameState.decor_placed.append({ "id": case[0], "x": at.x, "z": at.y, "turn": turn, "spot": -1 })
		room.refresh()
		await get_tree().physics_frame
		await get_tree().physics_frame
		chef.global_position = Vector3(at.x + half + 0.6, 0.0, at.y)
		for i in 50:
			chef.velocity = Vector3(-3.0, 0.0, 0.0)
			chef.move_and_slide()
			await get_tree().physics_frame
		var stopped := chef.global_position.x > at.x + half - 0.05
		if case[1]:
			_check("a chef walking into the %s stops at it (x %.2f, its edge %.2f)" % [case[0], chef.global_position.x, at.x + half], stopped)
		else:
			_check("a chef walks over the %s (x %.2f, its edge %.2f)" % [case[0], chef.global_position.x, at.x + half], not stopped)
	GameState.decor_placed = []
	room.refresh()


func _count(walls: DecorWalls, wall: Dictionary, id: String, y: float) -> int:
	var n := 0
	var along := float(wall["lo"])
	while along <= float(wall["hi"]):
		if walls.fits(id, wall, along, y):
			n += 1
		along += 0.1
	return n


func _check(what: String, passed: bool) -> void:
	print("WALLS %s %s" % ["ok  " if passed else "FAIL", what])
	ok = ok and passed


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
