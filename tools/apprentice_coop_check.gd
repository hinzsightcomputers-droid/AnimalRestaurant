extends Node

# The apprentice's surprise party with three chefs: the one she asks and a free
# one go up and hold still to watch (cameras and all); one who's in the middle
# of something isn't pulled out of it; afterwards everyone can move. The town's
# regulars aren't in the café meanwhile; and the Guide points at a mishap.
# Pictures in SHOTS: coop_party.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/apprentice_coop_check.tscn

var main: Node


func _ready() -> void:
	GameState.stage = 5
	GameState.stars = maxi(GameState.stars, 5)
	GameState.makeover = "lodge"  # (Unpicked, the picker opens and holds the chef.)
	GameState.apprentice = { "intro_done": true }
	for record in GameState.regulars.values():
		record["introduced"] = true
		record["times_visited"] = maxi(int(record["times_visited"]), 1)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	var pm: PlayerManager = _find(main, func(n): return n is PlayerManager)[0]
	for n in 2:
		var index := pm._first_free_index()
		InputSetup.assign_device(index, "pad_%d" % (index + 4))
		pm._spawn(index)
		await get_tree().create_timer(0.5).timeout
		await _pick_accounts()
	await get_tree().create_timer(1.0).timeout
	var ok := true
	var customers := (main.find_child("DayManager", true, false) as DayManager).customer_manager
	customers.send_everyone_home()
	customers.accepting_customers = false
	DayCycle.force(DayCycle.Phase.MEAL, 0)
	await get_tree().create_timer(0.5).timeout
	customers.accepting_customers = false
	var pip := Apprentice.current
	var chefs: Array = [0, 1, 2].map(func(i): return Player.find(get_tree(), i))
	ok = _check("three chefs are in", chefs.all(func(c): return c != null)) and ok

	var guide: Guide = _find(main, func(n): return n is Guide)[0]
	pip.start_mishap()
	var seen: Array[String] = []
	var claimed := {}
	for i in 12:  # Down the list of jobs till it comes up.
		var step := guide.next_step(chefs[0], claimed)
		if step.is_empty():
			break
		seen.append(String(step.get("key", "")))
		claimed[step.get("claim")] = true
		if step["key"] == "mishap":
			ok = _check("the Guide: '%s'" % step["hint"], step["target"] == pip._talk_spot) and ok
			break
	ok = _check("a mishap's among the jobs (%s)" % ", ".join(seen), "mishap" in seen) and ok
	pip.react("kind")
	ok = _check("and not once it's answered", pip.mishap_job() == null) and ok

	Apprentice.state()["trained"] = true
	DayCycle.force(DayCycle.Phase.AFTER_HOURS, 0)
	await get_tree().create_timer(1.5).timeout
	chefs[2].movement_locked = true  # In the middle of something.
	var stayed: Vector3 = chefs[2].global_position
	pip.surprise_party(0)
	await get_tree().create_timer(2.5).timeout
	await _shot("coop_party.png")
	ok = _check("the chef she asked and the free one are on the roof", Rooftop.is_up(chefs[0].global_position) and Rooftop.is_up(chefs[1].global_position)) and ok
	ok = _check("both hold still to watch", chefs[0].movement_locked and chefs[1].movement_locked) and ok
	var rig: CameraRig = pip.view_manager.rig_for(1)
	ok = _check("the second chef's camera came too", Rooftop.is_up(rig.global_position)) and ok
	ok = _check("the busy one stayed where they were", chefs[2].global_position.distance_to(stayed) < 0.5) and ok
	var cafe := Cafe.find(get_tree())
	var there := {}
	for i in 100:
		there[cafe._pick_person(true)] = true
	ok = _check("no regulars in the café during it", not there.keys().any(func(id): return GameState.regulars.has(id))) and ok
	chefs[2].movement_locked = false
	for i in 200:
		if Apprentice.party_done():
			break
		await _advance()
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(1.0).timeout
	ok = _check("the party's done", Apprentice.party_done()) and ok
	ok = _check("everyone can move again", chefs.all(func(c): return not c.movement_locked)) and ok
	print("PIPCO %s" % ("ALL OK" if ok else "SOME FAILED"))
	get_tree().quit(0 if ok else 1)


func _press() -> void:
	Input.action_press("p0_interact")
	await get_tree().create_timer(0.1).timeout
	Input.action_release("p0_interact")
	await get_tree().create_timer(0.35).timeout


func _check(what: String, passed: bool) -> bool:
	print("PIPCO %s %s" % ["ok  " if passed else "FAIL", what])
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


# Moves the box on: finishes typing, takes the highlighted choice, or goes to the next line.
func _advance() -> void:
	var boxes := _find(get_tree().root, func(n): return n is ConversationBox and not n.is_queued_for_deletion())
	if boxes.is_empty():
		await _press()
		return
	var box: ConversationBox = boxes[0]
	if box._mode == ConversationBox.Mode.CHOOSING:
		box.pick()
	elif box._mode == ConversationBox.Mode.WAITING:
		box.move_on()
	else:
		await _press()
	await get_tree().create_timer(0.2).timeout
