extends Node

# Stage 4's cooking class, start to finish: after hours this week's students
# (friends) stand by the kitchen; talking to them starts it (the class dish's
# ticket in the chef's pocket); bringing the cooked plate shares it: each gains
# friendship, the class pays its fees, and they go home, done for the day.
# Pictures in SHOTS: class_here.png, class_start.png, class_share.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/class_check.tscn

var main: Node


func _ready() -> void:
	GameState.stage = 4
	GameState.stage_building = 4
	GameState.stars = maxi(GameState.stars, 4)
	GameState.cooking_class = {}
	for record in GameState.regulars.values():  # Friends enough for a class.
		record["introduced"] = true
		RegularMemory.set_relationship(record, maxi(int(record["relationship"]), 40))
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
	var player := Player.find(get_tree(), 0)
	var lesson := main.find_child("CookingClass", true, false) as CookingClass
	ok = _check("stage 4 has cooking classes", lesson != null) and ok
	if lesson == null:
		get_tree().quit(1)
		return
	lesson.class_now()
	await get_tree().create_timer(1.5).timeout
	ok = _check("%d students came (%s) to learn %s" % [lesson.students.size(), ", ".join(PackedStringArray(lesson.students)), lesson.dish.get("name", "?")], lesson.students.size() >= 2 and lesson._figures.size() == lesson.students.size()) and ok
	var before := {}
	for id in lesson.students:
		before[id] = int(GameState.regulars[id]["relationship"])

	var interact := InputSetup.action_name(0, "interact")
	player.set_held_item(null)
	player.tickets.clear()
	player.global_position = lesson._middle() + Vector3(0.0, 0.0, -1.1)
	player.reset_physics_interpolation()
	await get_tree().create_timer(1.0).timeout
	await _shot("class_here.png")
	ok = _check("it says '%s'" % lesson._prompt_for(0), lesson._prompt_for(0) == CookingClass.text("prompt_start")) and ok
	lesson._on_interacted(0)
	await get_tree().create_timer(1.6).timeout
	await _shot("class_start.png")
	await _press_through(lesson, interact)
	ok = _check("the class dish is ordered", lesson.order != null) and ok
	ok = _check("its ticket's in the pocket", lesson.order != null and lesson.order in player.tickets) and ok
	ok = _check("its ticket says '%s'" % (lesson.order.for_name() if lesson.order != null else ""), lesson.order != null and lesson.order.for_name() == CookingClass.text("order_name")) and ok
	if lesson.order == null:
		get_tree().quit(1)
		return

	# As if it's been cooked: the plate comes to the class.
	player.tickets.clear()
	var money := GameState.money
	player.set_held_item(CookedDish.new(lesson.order, 0.9))
	ok = _check("with the plate it says '%s'" % lesson._prompt_for(0), lesson._prompt_for(0).begins_with("Share")) and ok
	lesson._on_interacted(0)
	await get_tree().create_timer(1.6).timeout
	await _shot("class_share.png")
	await _press_through(lesson, interact)
	var fee := int(CookingClass.data().get("fee", 10)) * before.size()
	ok = _check("paid the class fees (+$%d of %d)" % [GameState.money - money, fee], GameState.money - money == fee) and ok
	var points := int(CookingClass.data().get("friendship", 3))
	ok = _check("each student +%d friendship" % points, before.keys().all(func(id): return int(GameState.regulars[id]["relationship"]) >= before[id] + points)) and ok
	ok = _check("the class is done today", CookingClass.done_today()) and ok
	ok = _check("they've gone home", lesson._figures.is_empty() and not lesson._shown) and ok
	ok = _check("the chef can move again", not player.movement_locked) and ok
	await get_tree().create_timer(1.5).timeout
	ok = _check("and they don't come back tonight", not lesson._shown) and ok
	print("CLASS ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


# Presses interact till the class is free again (each box line, the ticket).
func _press_through(lesson: CookingClass, interact: String) -> void:
	for i in 150:
		if not lesson._busy:
			return
		Input.action_press(interact)
		await get_tree().create_timer(0.3).timeout
		Input.action_release(interact)
		await get_tree().create_timer(0.3).timeout
	print("CLASS still busy after pressing")


func _check(what: String, passed: bool) -> bool:
	print("CLASS %s %s" % ["ok  " if passed else "FAIL", what])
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
