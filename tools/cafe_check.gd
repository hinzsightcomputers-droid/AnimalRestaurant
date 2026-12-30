extends Node

# The 24-Hour Café (Cafe, data/cafe.json): a night there, played by script.
# Opens it, walks over the crossing to it, goes in, a guest comes in and is
# served a drink (its close-up plays itself) and a pastry (baked at the oven
# for the case), pays and settles in with their book or laptop; a chat; they
# leave; back out. Takes pictures. Run (not headless) with APPDATA pointing at
# a copy of a save and SHOTS=<folder>:
#   godot --resolution 1600x900 res://tools/cafe_check.tscn

var main: Node
var ok := true
var player: Player
var cafe: Cafe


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
	await get_tree().create_timer(1.0).timeout
	player = Player.find(get_tree(), 0)
	cafe = Cafe.find(get_tree())
	_check("the café's there", cafe != null)
	if cafe == null:
		_finish()
		return
	DayCycle.force(DayCycle.Phase.AFTER_HOURS, 0)
	await get_tree().create_timer(0.5).timeout
	_check("not open before stage 5 (stage %d)" % GameState.stage, GameState.stage >= 5 or not Cafe.is_open())
	cafe.debug_open()
	await get_tree().create_timer(0.8).timeout
	_check("open now", Cafe.is_open())
	_check("the town's told it's open", bool(GameState.cafe.get("told_open", false)))

	# Across the street: the chef can stand on the lot (it's ground, not a fall).
	player.global_position = Vector3(29.0, 0.3, 13.0)
	await get_tree().create_timer(1.0).timeout
	_check("on the crossing (y %.2f)" % player.global_position.y, player.global_position.y > -0.5)
	await _walk_to(Vector3(29.0, 0.0, 18.6), 6.0)
	_check("walked to the café door (%.1f m off)" % _flat(player.global_position - cafe._door.global_position), _flat(player.global_position - cafe._door.global_position) < 1.3)
	await _shot("cafe_01_outside.png")
	_check("door prompt: '%s'" % cafe._door.prompt_for_player.call(0), cafe._door.prompt_for_player.call(0) == Cafe.text("door_in"))
	cafe._on_door(0)
	await get_tree().create_timer(1.4).timeout
	_check("inside", cafe.is_inside(player))
	if OS.get_environment("STOP_AT") == "1":
		_finish()
		return
	await _shot("cafe_02_inside.png")

	# A guest: in line, order, sit.
	seed(7)
	var guest := cafe.spawn_guest()
	while guest.is_empty() or guest["visit_only"]:
		if not guest.is_empty():
			cafe._remove(guest)
		guest = cafe.spawn_guest()
	if guest["needs"].size() < 2:  # A pastry too, to bake one.
		guest["needs"].append({ "kind": "pastry", "id": "starlight_scone", "claimed": false })
	_check("%s comes in for %s" % [guest["name"], cafe._order_words(guest)], not guest["needs"].is_empty())
	await _until(func(): return guest["state"] == "wait_order", 15.0)
	_check("at the counter, ready to order", guest["state"] == "wait_order")
	player.global_position = guest["figure"].global_position + Vector3(0.0, 0.0, 1.0)
	await get_tree().create_timer(0.4).timeout
	await _shot("cafe_03_ordering.png")
	_check("prompt: '%s'" % cafe._guest_prompt(0, guest), cafe._guest_prompt(0, guest) == Cafe.text("take_order", { "name": guest["name"] }))
	cafe._on_guest(0, guest)
	await _until(func(): return guest["state"] == "waiting", 15.0)
	_check("they've gone to sit and wait", guest["state"] == "waiting")
	if OS.get_environment("STOP_AT") == "2":
		_finish()
		return
	await _shot("cafe_04_waiting.png")

	# The drink, in its close-up.
	cafe.autoplay = true
	player.global_position = cafe._machine.global_position
	await get_tree().create_timer(0.4).timeout
	_check("machine: '%s'" % cafe._machine_prompt(0), cafe._machine_prompt(0).begins_with("Make a"))
	cafe._on_machine(0)
	var shots := 0
	var clock := 0.0
	while not player.held_item is Drink and clock < 60.0:
		await get_tree().create_timer(0.5).timeout
		clock += 0.5
		if int(clock * 2) % 5 == 0 and shots < 6:
			shots += 1
			await _shot("cafe_05_drink_%d.png" % shots)
	_check("a %s in hand (%.0f%%, %.0f s)" % [player.held_item.display_name() if player.held_item is Drink else "nothing", (player.held_item.quality * 100.0) if player.held_item is Drink else 0.0, clock], player.held_item is Drink)
	if OS.get_environment("STOP_AT") == "3":
		_finish()
		return
	await get_tree().create_timer(0.4).timeout
	await _shot("cafe_06_holding.png")
	var money := GameState.money
	player.global_position = guest["figure"].global_position + Vector3(0.0, 0.0, 0.9)
	await get_tree().create_timer(0.3).timeout
	_check("serve prompt: '%s'" % cafe._guest_prompt(0, guest), cafe._guest_prompt(0, guest).begins_with("Give"))
	cafe._on_guest(0, guest)
	await get_tree().create_timer(0.3).timeout
	if not guest["needs"].is_empty():  # A pastry too: bake a batch, then one from the case.
		player.global_position = cafe._case.global_position
		await get_tree().create_timer(0.3).timeout
		_check("case says bake first: '%s'" % cafe._case_prompt(0), cafe._case_prompt(0).begins_with("Bake some"))
		player.global_position = cafe._oven.global_position
		await get_tree().create_timer(0.3).timeout
		_check("oven: '%s'" % cafe._oven_prompt(0), cafe._oven_prompt(0).begins_with("Bake"))
		var before := Cafe.case_total()
		cafe._on_oven(0)
		clock = 0.0
		while Cafe.case_total() == before and clock < 150.0:
			await get_tree().create_timer(0.5).timeout
			clock += 0.5
			if int(clock * 2) % 20 == 0 and shots < 12:
				shots += 1
				await _shot("cafe_07_bake_%d.png" % shots)
		await get_tree().create_timer(0.5).timeout
		_check("baked a batch for the case (%d in it, %.0f s)" % [Cafe.case_total(), clock], Cafe.case_total() > before)
		await _shot("cafe_08_case.png")
		player.global_position = cafe._case.global_position
		await get_tree().create_timer(0.3).timeout
		cafe._on_case(0)
		_check("a pastry in hand", player.held_item is CookedDish)
		player.global_position = guest["figure"].global_position + Vector3(0.0, 0.0, 0.9)
		await get_tree().create_timer(0.3).timeout
		cafe._on_guest(0, guest)
	await get_tree().create_timer(0.5).timeout
	_check("all served: they paid ($%d)" % (GameState.money - money), GameState.money > money and guest["needs"].is_empty())
	if OS.get_environment("STOP_AT") == "4":
		_finish()
		return
	_check("settled in: %s" % guest["activity"].get("id", ""), guest["state"] == "staying")
	await _shot("cafe_09_staying.png")

	# A chat.
	cafe._on_guest(0, guest)
	await get_tree().create_timer(0.6).timeout
	await _shot("cafe_10_chat.png")
	for i in 6:
		if not guest["figure"].talking:
			break
		await _advance()
	_check("chatted", guest["chatted"] and not guest["figure"].talking and not player.movement_locked)
	if OS.get_environment("STOP_AT") == "5":
		_finish()
		return

	# Home time.
	guest["stay"] = 0.0
	await _until(func(): return not guest in cafe.guests(), 20.0)
	_check("they went home", not guest in cafe.guests())
	if OS.get_environment("STOP_AT") == "6":
		_finish()
		return

	# Someone else, at the counter stools, just to see you.
	var visitor := {}
	for i in 30:
		visitor = cafe.spawn_guest()
		if not visitor.is_empty() and visitor["visit_only"]:
			break
		if not visitor.is_empty():
			cafe._remove(visitor)
			visitor = {}
	if not visitor.is_empty():
		await _until(func(): return visitor["state"] == "staying", 20.0)
		_check("%s came just to see you, sat and stays" % visitor["name"], visitor["state"] == "staying" and visitor["needs"].is_empty())
		await _shot("cafe_11_visitor.png")

	# Fill the room for a picture.
	for i in 5:
		var extra := cafe.spawn_guest()
		if extra.is_empty():
			continue
		extra["needs"].clear()
		extra["path"] = [cafe._seat_point(extra)]
		extra["state"] = "to_seat"
		extra["visit_only"] = true
	await get_tree().create_timer(8.0).timeout
	player.global_position = cafe._room.global_position + Vector3(0.5, 0.05, 2.6)
	await get_tree().create_timer(1.0).timeout
	await _shot("cafe_12_full.png")

	# Full, stools too: the machine, the case and the oven can still be used.
	var stools := range(Cafe.data()["seats"].size()).filter(func(i): return Cafe.data()["seats"][i]["kind"] == "counter")
	for i in mini(stools.size(), cafe.guests().size()):
		var sitter: Dictionary = cafe.guests()[i]
		sitter["seat"] = stools[i]
		sitter["path"] = []
		sitter["state"] = "waiting"
		sitter["needs"] = [{ "kind": "drink", "id": Cafe.data()["drinks"][0]["id"], "claimed": false }, { "kind": "pastry", "id": Cafe.data()["pastries"][0]["id"], "claimed": false }]
		sitter["figure"].position = cafe._seat_point(sitter)
	player.set_held_item(null)
	for pair in [["machine", cafe._machine], ["case", cafe._case], ["oven", cafe._oven]]:
		player.global_position = pair[1].global_position + Vector3(0.0, 0.05, 0.0)
		await get_tree().create_timer(0.4).timeout
		var focus: Interactable = player.interactor.focused
		_check("someone on every stool: at the %s it's '%s'" % [pair[0], focus.prompt_for(0) if focus != null else "nothing"], focus == pair[1])

	cafe._on_exit(0)
	await get_tree().create_timer(1.4).timeout
	_check("back outside", not cafe.is_inside(player) and _flat(player.global_position - cafe._door.global_position) < 2.0)
	if OS.get_environment("STOP_AT") == "7":
		_finish()
		return
	DayCycle.force(DayCycle.Phase.MEAL, 0)
	await get_tree().create_timer(1.0).timeout
	_check("the guests go when the day starts", cafe.guests().is_empty())
	_finish()


func _walk_to(target: Vector3, seconds: float) -> void:
	var clock := 0.0
	while clock < seconds and _flat(player.global_position - target) > 0.4:
		var way := (target - player.global_position)
		way.y = 0.0
		player.velocity = way.normalized() * 3.0
		player.move_and_slide()
		await get_tree().physics_frame
		clock += get_physics_process_delta_time()


func _until(done: Callable, seconds: float) -> void:
	var clock := 0.0
	while not done.call() and clock < seconds:
		await get_tree().create_timer(0.2).timeout
		clock += 0.2


func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


func _check(what: String, passed: bool) -> void:
	print("CAFE %s %s" % ["ok  " if passed else "FAIL", what])
	ok = ok and passed


func _finish() -> void:
	print("CAFE %s" % ("ALL OK" if ok else "SOME FAILED"))
	get_tree().quit(0 if ok else 1)


func _press() -> void:
	Input.action_press("p0_interact")
	await get_tree().create_timer(0.1).timeout
	Input.action_release("p0_interact")
	await get_tree().create_timer(0.35).timeout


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
