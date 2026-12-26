extends "res://tools/room_look_check.gd"

# Holiday hats (HolidayHat): on a holiday, customers come in dressed up. Spawns
# regulars and townsfolk with every hat kind in turn and takes a picture of
# each (SHOTS=<folder>); checks the hat rides up on the head, and that nobody
# wears one on an ordinary day.
#   godot --resolution 1280x720 res://tools/holiday_hat_check.tscn

const KINDS := ["party", "witch", "santa", "bunny_ears", "heart_band", "chef", "leaf_crown"]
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
	var manager: Node = _find(get_tree().root, func(n): return n.has_method("pair_walks_in"))[0]
	var calendar := EventCalendar.data()
	calendar["hat_chance"] = 1.0
	var christmas: Dictionary = calendar["holidays"].filter(func(h): return h["id"] == "christmas")[0]
	var real_date: String = christmas["date"]
	christmas["date"] = GameClock.calendar_date().substr(5)  # Today is Christmas, for the pictures.
	var rig := _find(main, func(n): return n is CameraRig)[0] as Node3D
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	player.global_position = Vector3(0.0, 0.0, 9.0)
	camera.fov = 40.0
	for kind in KINDS:
		christmas["hat"] = { "kind": kind, "color": "#3b2a4f" if kind == "witch" else "#cf3b35", "accent": "#e9842c" if kind == "witch" else "#fbf7ef" }
		var people: Array[Customer] = []
		var who := [{ "regular": GameState.regulars["zakk"] }, { "regular": GameState.regulars["mabel"] }, { "regular": GameState.regulars["cheddar"] }, { "regular": {}, "townsfolk": GameData.get_townsfolk("cody") }, { "regular": {}, "townsfolk": GameData.get_townsfolk("penny") }]
		for i in who.size():
			var next: Dictionary = who[i]
			next["index"] = -1
			next["from"] = Vector3(-2.0 + i * 1.0, 0.0, 3.0)
			manager._spawn(next, false)
			var spawned: Customer = manager.get_children().filter(func(c): return c is Customer)[-1]
			spawned.state = Customer.State.WAITING_TO_BE_SEATED
			spawned.global_position = next["from"]
			spawned.rotation.y = 0.0
			people.append(spawned)
		await get_tree().create_timer(1.2).timeout
		camera.global_position = Vector3(0.0, 1.5, 0.2)
		camera.look_at(Vector3(0.0, 1.0, 3.0))
		for person in people:
			var hat := person.find_child("HolidayHat", true, false) as HolidayHat
			_check(hat != null, "%s wears a %s hat" % [person.display_name, kind])
			if hat != null:
				_check(hat.global_position.y > person.global_position.y + 0.5, "%s's hat is up on their head (%.2f m)" % [person.display_name, hat.global_position.y - person.global_position.y])
		await _shot("hat_%s.png" % kind)
		for person in people:
			person.queue_free()
		await get_tree().create_timer(0.3).timeout
	christmas["date"] = "01-01" if GameClock.calendar_date().substr(5) != "01-01" else "02-02"  # Today's no holiday...
	var others: Array = calendar["holidays"].filter(func(h): return h.get("date", "") == GameClock.calendar_date().substr(5))
	if others.is_empty():
		manager._spawn({ "index": -1, "regular": GameState.regulars["zakk"] }, false)
		await get_tree().create_timer(0.5).timeout
		var plain: Customer = manager.get_children().filter(func(c): return c is Customer)[-1]
		_check(plain.find_child("HolidayHat", true, false) == null, "no hat on an ordinary day")
	christmas["date"] = real_date
	print("HATS done: %d problem(s)" % problems)
	get_tree().quit(0 if problems == 0 else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		problems += 1
		print("HATS !! not so: ", what)
	else:
		print("HATS ok ", what)
