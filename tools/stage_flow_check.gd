extends Node

# The stage flow (StageFlow), each part played for real in the restaurant at
# stage 1 with 2 stars: the star letter (its text names the next stage, its
# button goes to the Renovation), the construction crew's visit after hours
# once stage 2 is bought (three dogs walk in to the chef, talk, and leave;
# crew_came is set and not due again), the reveal's curtains, and the welcome
# lines (once per character per stage, filled in, none for an old save).
# Pictures in SHOTS: flow_letter.png, flow_crew_walk.png, flow_crew_talk.png,
# flow_reveal_shut.png, flow_reveal_open.png. Run (not headless) with APPDATA
# pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/stage_flow_check.tscn

var main: Node


func _ready() -> void:
	GameState.stage = 1
	GameState.stage_building = 0
	GameState.stars = 2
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
	var player := Player.find(get_tree(), 0)
	ok = _check("a chef and the day manager", player != null and day != null) and ok
	if player == null or day == null:
		get_tree().quit(1)
		return
	day.customer_manager.send_everyone_home()
	day.customer_manager.accepting_customers = false

	# The letter.
	GameState.star_awarded_on = GameState.date
	GameState.star_letter_read = ""
	ok = _check("the letter's due on the day a star's won", StageFlow.letter_due()) and ok
	var text := "\n".join(StageFlow.letter_paragraphs())
	ok = _check("it offers the Cozy Bistro: '%s...'" % text.substr(0, 60).replace("\n", " "), StageFlow.can_renovate() and "Cozy Bistro" in text and not "[" in text) and ok
	var letter := StarLetter.open(main)
	var renovation := [false]
	letter.see_renovation.connect(func(): renovation[0] = true)
	await get_tree().create_timer(1.2).timeout
	await _shot("flow_letter.png")
	ok = _check("reading it marks it read", not StageFlow.letter_due()) and ok
	var focused := get_viewport().gui_get_focus_owner() as Button
	ok = _check("its first button is '%s'" % (focused.text if focused != null else "-"), focused != null and "renovation" in focused.text.to_lower()) and ok
	if focused != null:
		focused.pressed.emit()
	await get_tree().create_timer(0.3).timeout
	ok = _check("it went to the Renovation and closed", renovation[0] and not is_instance_valid(letter)) and ok

	# The crew.
	GameState.money = maxi(GameState.money, 1000)
	ok = _check("stage 2 bought", GameState.buy_stage() and StageFlow.crew_due()) and ok
	player.global_position = Vector3(1.5, 0.0, 0.5)
	await get_tree().physics_frame
	day.crew.visit(player)
	await get_tree().create_timer(2.5).timeout
	var dogs := day.crew.get_children().filter(func(n): return n is RegularFigure)
	ok = _check("%d dogs walking in" % dogs.size(), dogs.size() == 3) and ok
	ok = _check("each in a hard hat and vest", dogs.all(func(d): return not d.find_children("HardHat", "", true, false).is_empty() and d.find_child("Vest", true, false) != null)) and ok
	await _shot("flow_crew_walk.png")
	var talked := 0
	var saw_talk := false
	for i in 300:  # Up to 30 s: through the talk.
		await get_tree().create_timer(0.1).timeout
		var boxes := get_tree().get_nodes_in_group(ConversationBox.GROUP).filter(func(b): return not b.is_queued_for_deletion())
		if boxes.is_empty():
			if talked > 0:
				break
			continue
		var box: ConversationBox = boxes[0]
		if box.is_typing():
			continue
		if not saw_talk:
			saw_talk = true
			var near := dogs.all(func(d): return d.global_position.distance_to(player.global_position) < 3.2)
			ok = _check("the dogs stand by the chef to talk", near) and ok
			await _shot("flow_crew_talk.png")
		box.move_on()
		talked += 1
	ok = _check("%d lines said" % talked, talked == StageFlow.section("crew").get("lines", []).size()) and ok
	ok = _check("crew_came set, not due again", GameState.crew_came and not StageFlow.crew_due()) and ok
	ok = _check("the chef can move again", not player.movement_locked) and ok
	for i in 200:
		if not day.crew.is_visiting():
			break
		await get_tree().create_timer(0.1).timeout
	ok = _check("they walked out and are gone", not day.crew.is_visiting() and day.crew.get_children().filter(func(n): return n is RegularFigure and not n.is_queued_for_deletion()).is_empty()) and ok

	# The reveal.
	var reveal := StageReveal.open(main, 2)
	var done := [false]
	reveal.finished.connect(func(): done[0] = true)
	await get_tree().create_timer(1.5).timeout
	ok = _check("the chef waits behind the curtains", player.movement_locked) and ok
	await _shot("flow_reveal_shut.png")
	reveal.open_curtains()
	await get_tree().create_timer(1.3).timeout
	await _shot("flow_reveal_open.png")
	await get_tree().create_timer(4.0).timeout
	ok = _check("the curtains opened and it's done", done[0] and not player.movement_locked) and ok

	# Welcome lines.
	GameState.stage = 2
	GameState.stage_welcomed = {}
	var cheddar := StageFlow.welcome_line("cheddar")
	ok = _check("Cheddar has a stage 2 line", not cheddar.is_empty()) and ok
	ok = _check("filled, no brackets left: '%s'" % StageFlow.fill(cheddar.replace("[nickname]", "Chef"), "Alex").substr(0, 50), not "[" in StageFlow.fill(cheddar.replace("[nickname]", "Chef"), "Alex")) and ok
	StageFlow.mark_welcomed("cheddar")
	ok = _check("said once, not again", StageFlow.welcome_line("cheddar").is_empty() and not StageFlow.welcome_line("amy").is_empty()) and ok
	GameState.stage_welcomed = { "*": 2 }
	ok = _check("an old save already at stage 2 doesn't say them", StageFlow.welcome_line("amy").is_empty()) and ok
	var missing := []
	for id in StageFlow.welcome_data().keys():
		if String(id).begins_with("_"):
			continue
		if GameData.get_townsfolk(id).is_empty() and not GameData.characters.has(id):
			missing.append(id)
	ok = _check("every welcome line is someone's (%s)" % ", ".join(missing), missing.is_empty()) and ok
	print("FLOW ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


func _check(what: String, passed: bool) -> bool:
	print("FLOW %s %s" % ["ok  " if passed else "FAIL", what])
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
