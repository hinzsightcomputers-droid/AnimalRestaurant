extends "res://tools/room_look_check.gd"

# Floor decor out in the yards round the restaurant (Decor.areas, data/decor.json
# "yards"), at STAGE (default 1): the yards are there (the back garden
# narrower once stage 3 knocks the kitchen through), each takes decor, nothing
# goes on the customers' path, the paths to the houses, the stepping stones,
# a tree's trunk or a forage spot, a bench put out there stands where it was
# put and stays after a reload (settle_on_grid), Decorate mode's cursor goes
# out onto each lawn with the camera after it and puts decor down there, and a
# carried plant can be put down outside. Pictures of each yard decorated, from
# Decorate mode's camera (SHOTS=<folder>). Run (not headless) with APPDATA
# pointing at a copy of a save with an account:
#   STAGE=1 SHOTS=<folder> godot --resolution 1600x900 res://tools/decor_yards_check.tscn

var problems := 0


func _ready() -> void:
	var stage := int(OS.get_environment("STAGE")) if not OS.get_environment("STAGE").is_empty() else 1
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
	GameState.stage = stage
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	GameState.date = GameClock.today()
	day.skip_to(DayCycle.Phase.AFTER_HOURS)
	await get_tree().create_timer(1.0).timeout
	var room := get_tree().get_first_node_in_group(DecorRoom.GROUP) as DecorRoom
	var player: Player = Player.find(get_tree(), 0)
	player.global_position = Vector3(-2.0, 0.0, 0.0)  # Inside, out of the yards.
	GameState.decor_placed = []
	room.refresh()
	room.collect_stations()
	await get_tree().physics_frame

	var areas := Decor.areas()
	var ids := areas.map(func(a): return a["id"])
	_check(ids == ["inside", "front", "east", "back"], "the room and three yards: %s" % [ids])
	var back: Dictionary = areas.filter(func(a): return a["id"] == "back").front()
	if BackGarden.has_deck():  # Stage 3's deck and pond took the old spot: the yard is behind the kitchen.
		_check(back["max"].y <= StageLayout.KITCHEN_BACK - 0.5, "the back garden is behind the kitchen (from z %.2f)" % back["max"].y)
	else:
		_check(back["max"].x <= 0.25 - Stages.kitchen_grown_left() + 0.01, "the back garden stops short of the kitchen (to x %.2f)" % back["max"].x)
	_check(not room.scenery().is_empty(), "%d bits of scenery found in the yards" % room.scenery().size())

	# Every yard takes decor, and never on a path, a trunk or a forage spot.
	var fern := Decor.get_item("potted_fern")
	var bench := Decor.get_item("garden_bench")
	var trunks := main.find_children("*", "WoodPiece", true, false).filter(func(w): return String(w.piece).begins_with("wood_tree"))
	var forage := main.find_children("*", "ForageSpot", true, false)
	var first_spot := {}
	for area: Dictionary in areas.slice(1):
		var free := 0
		var bad := []
		var cells := Decor.grid_cells(area)
		for cx in cells.x:
			for cz in cells.y:
				var at := Decor.snap(fern, Decor.grid_origin(area) + Vector2(cx + 0.5, cz + 0.5) * 0.5, 0)
				if not room.can_go(fern, at, 0):
					continue
				free += 1
				if not first_spot.has(area["id"]):
					first_spot[area["id"]] = at
				if Rect2(3.9, 5.0, 2.2, 3.3).has_point(at):
					bad.append("%s on the customers' path" % at)
				for tree: Node3D in trunks:
					if Vector2(tree.global_position.x, tree.global_position.z).distance_to(at) < 0.5:
						bad.append("%s on a tree at %s" % [at, tree.global_position])
				for spot: Node3D in forage:
					if Vector2(spot.global_position.x, spot.global_position.z).distance_to(at) < 0.6:
						bad.append("%s on a forage spot" % at)
				if area["id"] == "back" and at.distance_to(Geometry2D.get_closest_point_to_segment(at, Vector2(-3.3, -5.4), Vector2(-10.0, -18.6))) < 0.6:
					bad.append("%s on the stepping stones" % at)
		var wanted := 5 if area["id"] == "front" and SeatingLayout.for_stage(GameState.stage).has("patio") else 10  # (From stage 3 the patio has most of the front lawn.)
		_check(free >= wanted, "%s: room for %d potted ferns" % [area["name"], free])
		_check(bad.is_empty(), "%s: nothing on a path, a trunk or a forage spot %s" % [area["name"], bad.slice(0, 4)])

	# Stage 4's front-of-house pieces each fit somewhere on the front lawn.
	if GameState.stage >= 4:
		var front: Array = areas.filter(func(a): return a["id"] == "front")
		for id in ["chalkboard_sign", "topiary_planter", "flower_cart", "cafe_parasol", "patio_heater"]:
			var piece := Decor.get_item(id)
			var spot := Vector2.INF
			if not front.is_empty():
				var cells := Decor.grid_cells(front[0])
				for cx in cells.x:
					for cz in cells.y:
						for turn in [0, 90]:
							var at := Decor.snap(piece, Decor.grid_origin(front[0]) + Vector2(cx + 0.5, cz + 0.5) * 0.5, turn)
							if spot == Vector2.INF and room.can_go(piece, at, turn):
								spot = at
			_check(spot != Vector2.INF, "front of house: the %s fits on the front lawn (%s)" % [piece.get("name", id), spot])

	# A bench in each yard stands where it was put, and stays after a reload.
	GameState.decor_stored["garden_bench"] = 3
	for area: Dictionary in areas.slice(1):
		var placed_at := Vector2.INF
		var cells := Decor.grid_cells(area)
		for cz in cells.y:
			for cx in cells.x:
				var at := Decor.snap(bench, Decor.grid_origin(area) + Vector2(cx + 1.0, cz + 0.5) * 0.5, 0)
				if placed_at == Vector2.INF and room.can_go(bench, at, 0):
					placed_at = at
		_check(placed_at != Vector2.INF, "%s: a bench fits somewhere" % area["name"])
		if placed_at != Vector2.INF:
			GameState.decor_place("garden_bench", placed_at.x, placed_at.y, 0, -1)
	var before := GameState.decor_placed.duplicate(true)
	Decor.settle_on_grid()
	_check(GameState.decor_placed == before, "outside decor stays where it is after a reload")
	room.refresh()
	var outside := room.get_children().filter(func(n): return Decor.area_at(Vector2(n.position.x, n.position.z)).get("id", "inside") != "inside")
	_check(outside.size() == before.size(), "%d benches standing outside" % outside.size())

	# Decorate mode: the cursor goes out onto each lawn, the camera after it, and puts a fern down.
	GameState.decor_stored["potted_fern"] = 6
	day.start_decorating()
	await get_tree().create_timer(0.8).timeout
	var mode: DecorateMode = _find(main, func(n): return n is DecorateMode)[0]
	var rig: CameraRig = main.find_children("*", "CameraRig", true, false).front()
	for area: Dictionary in areas.slice(1):
		if not first_spot.has(area["id"]):
			continue
		mode.held = "potted_fern"
		mode._show_ghost()
		var aim: Vector2 = first_spot[area["id"]]
		if not room.can_go(fern, aim, 0):  # The bench went there: the first square still free (the patio leaves the front lawn only a few).
			var cells := Decor.grid_cells(area)
			for cx in cells.x:
				for cz in cells.y:
					var at := Decor.snap(fern, Decor.grid_origin(area) + Vector2(cx + 0.5, cz + 0.5) * 0.5, 0)
					if aim == first_spot[area["id"]] and room.can_go(fern, at, 0):
						aim = at
		mode._move_cursor(aim)
		await get_tree().create_timer(0.7).timeout
		_check(mode._area_id == area["id"], "decorate: the camera follows the cursor onto the %s" % area["name"])
		_check(mode.can_place(), "decorate: green on the %s at %s" % [area["name"], aim])
		var count := GameState.decor_placed.size()
		mode.use()
		_check(GameState.decor_placed.size() == count + 1, "decorate: a fern put down on the %s" % area["name"])
		mode.held = "potted_fern"
		mode._show_ghost()
		mode._move_cursor(aim + Vector2(1.0, 0.0))
		await get_tree().create_timer(0.3).timeout
		await _shot("yard_%s.png" % area["id"])
	mode._move_cursor(Vector2(-3.0, 3.0))
	await get_tree().create_timer(0.6).timeout
	_check(mode._area_id == "inside", "decorate: back inside, the camera comes back to the room")
	mode.finish()
	await get_tree().create_timer(0.8).timeout

	# Carrying: a chef out on the side lawn puts a fern down there.
	var carry_area: Dictionary = areas.filter(func(a): return a["id"] == "east").front()
	var near: Vector2 = first_spot.get("east", Vector2(11.0, -2.0))
	player.global_position = Vector3(near.x + 1.0, 0.0, near.y)
	await get_tree().create_timer(0.3).timeout
	var snapped := Decor.snap(fern, near, 0)
	_check(Decor.area_at(snapped).get("id", "") == "east", "carrying: next to a chef on the %s it snaps to the lawn (%s)" % [carry_area["name"], snapped])
	_check(room.can_go(fern, snapped, 0) or GameState.decor_placed.any(func(p): return Vector2(p["x"], p["z"]).distance_to(snapped) < 0.3), "carrying: and can go there")

	GameState.decor_placed = []  # (Not saved.)
	room.refresh()
	print("YARDS ", "ALL OK" if problems == 0 else "FAILED (%d)" % problems)
	get_tree().quit(0 if problems == 0 else 1)


func _check(passed: bool, what: String) -> void:
	print("YARDS %s %s" % ["ok  " if passed else "FAIL", what])
	if not passed:
		problems += 1
