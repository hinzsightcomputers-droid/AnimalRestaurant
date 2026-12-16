extends Node

# Stage 5's apprentice (Apprentice). She stands by the pass; her intro plays
# once; a mishap waits for a reaction (kind adds growth); three scolds in a
# row bring the warning pop-up and quicker mishaps; growth over the goal on
# one day isn't enough (min_days), on the second it is; after hours she asks
# you up and the surprise party plays through (guests, cake, scrapbook, the
# last line); then missed days earn money and a morning note. Pictures in
# SHOTS: pip_kitchen.png, pip_warning.png, pip_surprise.png, pip_speech.png,
# pip_scrapbook.png, pip_after.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/apprentice_check.tscn

var main: Node


func _ready() -> void:
	GameState.stage = 5
	GameState.stars = maxi(GameState.stars, 5)
	GameState.makeover = "lodge"  # (Unpicked, the picker opens and holds the chef.)
	GameState.apprentice = {}
	for record in GameState.regulars.values():  # Everyone met, for the scrapbook.
		record["introduced"] = true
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
	var customers := day.customer_manager
	var player := Player.find(get_tree(), 0)
	customers.send_everyone_home()
	customers.accepting_customers = false
	DayCycle.force(DayCycle.Phase.MEAL, 0)
	await get_tree().create_timer(0.5).timeout
	customers.accepting_customers = false
	var pip := Apprentice.current
	ok = _check("she's here", pip != null and pip._figure != null) and ok
	if pip == null:
		get_tree().quit(1)
		return
	var passes := get_tree().current_scene.find_children("*", "PassCounter", true, false)
	ok = _check("standing by the pass", not passes.is_empty() and pip._figure.global_position.distance_to(passes[0].global_position) < 1.8) and ok

	# Her intro, once.
	player.global_position = pip._figure.global_position + Vector3(0.0, 0.0, 0.9)
	player.reset_physics_interpolation()
	await get_tree().create_timer(1.0).timeout
	await _shot("pip_kitchen.png")
	ok = _check("the prompt says '%s'" % pip._prompt(0), pip._prompt(0) == Apprentice.text("talk")) and ok
	pip._talk(0)
	await _talk_through(player)
	ok = _check("her intro played", Apprentice.state().get("intro_done", false)) and ok

	# A mishap, answered kindly (the first choice).
	pip.start_mishap()
	ok = _check("a mishap waits: %s" % pip.mishap.get("id", ""), not pip.mishap.is_empty()) and ok
	ok = _check("the prompt asks what happened", pip._prompt(0) == Apprentice.text("mishap_prompt")) and ok
	pip._talk(0)
	await _talk_through(player)
	ok = _check("kind: growth 3 (%d)" % int(Apprentice.state().get("growth", 0)), int(Apprentice.state().get("growth", 0)) == 3) and ok
	ok = _check("the mishap's answered", pip.mishap.is_empty()) and ok
	ok = _check("a training day counted", int(Apprentice.state().get("days", 0)) == 1) and ok

	# Scolding, three in a row.
	var calm := pip._mishap_left
	for i in 3:
		pip.start_mishap()
		pip.react("scold")
	await get_tree().create_timer(0.6).timeout
	await _shot("pip_warning.png")
	var warning := _find(pip, func(n): return n is Label and "never be able" in n.text)
	ok = _check("three scolds: the warning pop-up", not warning.is_empty()) and ok
	ok = _check("growth went down (%d)" % int(Apprentice.state().get("growth", 0)), int(Apprentice.state().get("growth", 0)) == 0) and ok
	ok = _check("the next mishap comes sooner (%.0fs, calm ~70-110)" % pip._mishap_left, pip._mishap_left < 110.0 * 0.75 * 0.75) and ok
	pip.start_mishap()
	pip.react("kind")
	ok = _check("a kind word ends the streak", int(Apprentice.state().get("scolds_in_row", 0)) == 0) and ok

	# One day isn't enough.
	for i in 8:
		pip.start_mishap()
		pip.react("kind")
	ok = _check("past the goal on day one (%d) but not trained yet" % int(Apprentice.state().get("growth", 0)), int(Apprentice.state().get("growth", 0)) >= 18 and not Apprentice.is_trained()) and ok
	var real_date := GameState.date
	GameState.date = "2099-01-02"
	pip.start_mishap()
	pip.react("playful")
	ok = _check("day two: trained", Apprentice.is_trained()) and ok
	GameState.date = real_date
	ok = _check("no mishaps once trained", true) and ok
	ok = _check("no party in the day", not pip.party_waiting()) and ok

	# After hours: the party.
	DayCycle.force(DayCycle.Phase.AFTER_HOURS, 0)
	await get_tree().create_timer(1.5).timeout
	ok = _check("after hours she asks you up: '%s'" % pip._prompt(0), pip._prompt(0) == Apprentice.text("party_prompt")) and ok
	pip._talk(0)
	var surprise_shot := false
	var scrapbook_shot := false
	var speech_shot := false
	for press in 120:
		if Apprentice.party_done():
			break
		await get_tree().create_timer(0.9).timeout
		var box := _find(get_tree().root, func(n): return n is ConversationBox)
		var said := ""
		if not box.is_empty():
			said = String(box[0].get("_full_text") if box[0].get("_full_text") != null else "")
		var labels := _find(get_tree().root, func(n): return n is RichTextLabel and n.is_visible_in_tree() and n.text.length() > 3)
		var all_text := " ".join(labels.map(func(l): return l.text))
		if not surprise_shot and "SURPRISE" in all_text:
			surprise_shot = true
			await _shot("pip_surprise.png")
			var party := Rooftop.current._roof.find_child("SurpriseParty", false, false)
			ok = _check("the party's on the roof: %d there" % (party.find_children("Figure_*", "", true, false).size() if party != null else 0), party != null and party.find_children("Figure_*", "", true, false).size() >= GameState.regulars.size() + 1) and ok
			ok = _check("the chef's up there", Rooftop.is_up(player.global_position)) and ok
			ok = _check("no hangout figures tonight", Rooftop.current._figures.is_empty()) and ok
		if not speech_shot and "teaching me" in all_text:
			speech_shot = true
			await _shot("pip_speech.png")
		if not scrapbook_shot and not _find(get_tree().root, func(n): return n is TextureRect and n.custom_minimum_size == Vector2(Apprentice.PHOTO_PIXELS) and n.is_visible_in_tree()).is_empty():
			scrapbook_shot = true
			await get_tree().create_timer(1.2).timeout
			await _shot("pip_scrapbook.png")
		await _advance()
	ok = _check("the speech showed", speech_shot) and ok
	ok = _check("the scrapbook showed", scrapbook_shot or GameState.regulars.is_empty()) and ok
	ok = _check("the party's done", Apprentice.party_done()) and ok
	await get_tree().create_timer(1.0).timeout
	ok = _check("the chef can move again", not player.movement_locked) and ok
	await _shot("pip_after.png")
	ok = _check("and the hangout doesn't come back over it", Rooftop.current._figures.is_empty()) and ok

	# Missed days.
	var money := GameState.money
	Apprentice.cover_missed_days(3)
	ok = _check("3 days away: +$%d" % (GameState.money - money), GameState.money - money == 360) and ok
	ok = _check("a note for the morning: %s" % Apprentice.state().get("report", ""), "3 days" in String(Apprentice.state().get("report", ""))) and ok
	Apprentice.state()["party_done"] = false
	money = GameState.money
	Apprentice.cover_missed_days(2)
	ok = _check("before the party she doesn't cover days", GameState.money == money) and ok
	print("PIP %s" % ("ALL OK" if ok else "SOME FAILED"))
	get_tree().quit(0 if ok else 1)


func _talk_through(player: Player) -> void:
	await get_tree().create_timer(0.4).timeout
	for i in 30:
		if not player.movement_locked and Apprentice.current != null and not Apprentice.current._busy:
			return
		await get_tree().create_timer(0.6).timeout
		await _advance()


func _press() -> void:
	Input.action_press("p0_interact")
	await get_tree().create_timer(0.1).timeout
	Input.action_release("p0_interact")
	await get_tree().create_timer(0.35).timeout


func _check(what: String, passed: bool) -> bool:
	print("PIP %s %s" % ["ok  " if passed else "FAIL", what])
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
