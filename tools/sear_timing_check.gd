extends Node

# Where the time goes in "Sear every side" (Squared Steak) when it plays itself
# (SearAction.scripted_hold, as the week bot and reels play it): seconds spent
# cooking each face (and how hot the pan was where it sat), steering back to
# the middle before a toss, winding up, and in the air. RUNS times, on the
# difficulty in the save (printed). Run with APPDATA at a save with an account:
#   godot --headless res://tools/sear_timing_check.tscn

var main: Node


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
	var player := Player.find(get_tree(), 0)
	print("SEAR difficulty %s, closeup_pace %.2f" % [GameState.difficulty, GameState.difficulty_value("closeup_pace")])
	var dish: Dictionary = {}
	for d in GameData.dishes:
		if d["id"] == "squared_steak":
			dish = d
	var recipe: CookRecipe = CookRecipe.for_dish(dish)
	var station: CookingStation = _find(main, func(n): return n is CookingStation and n.station_id == dish.get("station", "stove"))[0]
	for run in int(OS.get_environment("RUNS")) if not OS.get_environment("RUNS").is_empty() else 3:
		player.global_position = station.global_position + station.global_transform.basis.z * 0.9
		await get_tree().create_timer(0.6).timeout
		station.reel_cook(player, recipe, dish)
		await _time(station.session)
		await get_tree().create_timer(2.5).timeout
	get_tree().quit()


func _time(session: CookSession) -> void:
	session.input.scripted = true
	while is_instance_valid(session) and not (session.current is SearAction):
		await get_tree().process_frame
	if not is_instance_valid(session):
		return
	var sear: SearAction = session.current
	var buckets := {"cooking": 0.0, "to middle": 0.0, "winding": 0.0, "in the air": 0.0, "other": 0.0}
	var face_time := {}   # Face down -> seconds it cooked...
	var face_heat := {}   # ...and heat x seconds, for the average.
	var total := 0.0
	while is_instance_valid(session) and session.current == sear and not sear.done:
		await get_tree().process_frame
		var dt := get_process_delta_time()
		total += dt
		var down := sear._down_side()
		if sear._flying:
			buckets["in the air"] += dt
		elif sear._winding:
			buckets["winding"] += dt
		elif sear._doneness[down] < 1.0:
			buckets["cooking"] += dt
			face_time[down] = face_time.get(down, 0.0) + dt
			face_heat[down] = face_heat.get(down, 0.0) + dt * sear._heat()
		elif sear._offset.length() > sear._room() * 0.4:
			buckets["to middle"] += dt
		else:
			buckets["other"] += dt
	var faces := []
	for side in face_time:
		faces.append("%d: %.1fs at heat %.2f" % [side, face_time[side], face_heat[side] / face_time[side]])
	print("SEAR total %.1fs  tosses %d  drops %d  | %s" % [total, sear._tosses, sear._drops, "  ".join(buckets.keys().map(func(k): return "%s %.1fs" % [k, buckets[k]]))])
	print("SEAR   faces  %s" % "  |  ".join(faces))
	print("SEAR   doneness at the end %s" % [sear._doneness.map(func(a): return snappedf(a, 0.01))])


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
