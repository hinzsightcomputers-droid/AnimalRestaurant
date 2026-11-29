extends "res://tools/room_look_check.gd"

# The pond and the woods past the back garden (OutdoorAreas, data/areas.json):
# checks the fence is open at the two trails and closed between them, that the
# docks and forage spots are out there (and none left in the garden but the
# meadow ones), and that the Guide's route to the pond goes down the trail.
# Then pictures: the game camera following a chef along each trail, on a dock
# and by forage spots (no tree should hide them), and wide shots from above.
# Run (not headless) with APPDATA pointing at a copy of a save with an
# account, and SHOTS=<folder>:
#   godot --resolution 1280x720 res://tools/areas_check.tscn

const FOLLOW := [
	# [file, where the chef stands]
	["area_01_trailheads.png", Vector3(0.0, 0.0, -17.0)],
	["area_02_pond_trail.png", Vector3(-10.4, 0.0, -24.0)],
	["area_03_pond_dock.png", Vector3(-15.0, 0.0, -29.4)],
	["area_04_pond_far.png", Vector3(-20.2, 0.0, -35.8)],
	["area_05_woods_trail.png", Vector3(10.4, 0.0, -25.0)],
	["area_06_woods_oaks.png", Vector3(17.0, 0.0, -30.0)],
	["area_07_woods_pines.png", Vector3(6.2, 0.0, -40.0)],
	["area_08_woods_clearing.png", Vector3(17.0, 0.0, -43.0)],
]
const OVERHEAD := [
	["area_10_above.png", Vector3(0.0, 46.0, -10.0), Vector3(0.0, 0.0, -34.0)],
	["area_11_pond.png", Vector3(-4.0, 11.0, -26.0), Vector3(-15.0, 0.0, -35.0)],
	["area_12_woods.png", Vector3(26.0, 12.0, -30.0), Vector3(13.0, 0.0, -38.0)],
	["area_13_garden.png", Vector3(6.0, 9.0, -4.0), Vector3(-3.0, 0.0, -16.0)],
]

var problems := 0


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
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	var guide: Guide = _find(main, func(n): return n is Guide)[0]
	GameState.date = GameClock.today()
	day.skip_to(DayCycle.Phase.AFTER_HOURS)
	await get_tree().create_timer(1.0).timeout

	# The fence: open down each trail, closed between and round the far sides.
	var space := player.get_world_3d().direct_space_state
	for test in [[Vector3(-10.0, 1.0, -18.5), Vector3(-10.0, 1.0, -26.0), false, "the pond trail"],
			[Vector3(10.0, 1.0, -18.5), Vector3(10.0, 1.0, -26.0), false, "the woods trail"],
			[Vector3(0.0, 1.0, -18.5), Vector3(0.0, 1.0, -22.0), true, "the fence between the trails"],
			[Vector3(-18.0, 1.0, -18.5), Vector3(-18.0, 1.0, -22.0), true, "the fence behind the garden, west"],
			[Vector3(-15.0, 1.0, -44.0), Vector3(-15.0, 1.0, -48.0), true, "the pond's far fence"],
			[Vector3(26.0, 1.0, -40.0), Vector3(30.0, 1.0, -40.0), true, "the woods' east fence"]]:
		var query := PhysicsRayQueryParameters3D.create(test[0], test[1])
		query.exclude = [player.get_rid()]
		var hit := space.intersect_ray(query)
		_check(hit.is_empty() != test[2], "%s is %s" % [test[3], "closed" if test[2] else "open"])

	# Docks and forage spots.
	var docks := _find(main, func(n): return n is FishingSpot and OutdoorAreas.area_at(n.global_position) == "pond")
	var other_docks := _find(main, func(n): return n is FishingSpot and OutdoorAreas.area_at(n.global_position) != "pond" and n.global_position.length() < 200.0)
	_check(docks.size() == 4, "4 docks at the pond (%d)" % docks.size())
	_check(other_docks.is_empty(), "no docks left in the garden (%d)" % other_docks.size())
	for kind in ["pond", "woods", ""]:
		var spots := _find(main, func(n): return n is ForageSpot and n.global_position.length() < 200.0 and OutdoorAreas.area_at(n.global_position) == kind)
		print("AREAS forage spots in %s: %d" % [kind if kind != "" else "the garden", spots.size()])
	_check(_find(main, func(n): return n is ForageSpot and OutdoorAreas.area_at(n.global_position) == "woods").size() >= 12, "the woods have their oak, pine and clearing spots")

	# The Guide's way to the pond from inside: out the back, then down the trail.
	guide._build_grid(get_tree().get_nodes_in_group(Player.GROUP))
	var route: Array = guide._route(Vector3(-1.5, 0.0, 0.0), docks[0].global_position)
	var by_trail := route.any(func(p: Vector2): return p.distance_to(Vector2(-10.4, -24.6)) < 0.5)
	_check(route.size() > 4 and by_trail, "the Guide's route to a dock goes down the pond trail (%d points)" % route.size())
	route = guide._route(Vector3(17.0, 0.0, -30.0), docks[0].global_position)
	by_trail = route.any(func(p: Vector2): return p.distance_to(Vector2(10.6, -26.6)) < 0.5)
	_check(by_trail, "from the woods it backs up the woods trail first")

	# Pictures.
	for view in FOLLOW:
		player.global_position = view[1]
		await get_tree().create_timer(1.6).timeout
		await _shot(view[0])
		print("AREAS %s: %d draw calls, %d fps" % [view[0], RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), Engine.get_frames_per_second()])
	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	player.global_position = Vector3(2.0, 0.0, 0.0)
	camera.fov = 55.0
	camera.far = 300.0
	for wide in OVERHEAD:
		camera.global_position = wide[1]
		camera.look_at(wide[2])
		await get_tree().create_timer(0.5).timeout
		await _shot(wide[0])
	print("AREAS done, %d problem(s)" % problems)
	get_tree().quit()


func _check(ok: bool, what: String) -> void:
	print("AREAS %s: %s" % ["ok" if ok else "PROBLEM", what])
	if not ok:
		problems += 1
