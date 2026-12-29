extends Node

# The prep cook (Staff, PrepCook) in the real game: hires them, sees them walk
# in, puts a soup order on the wheel and checks they take it on (ingredients
# out, a board of their own), chop it and leave it on the board for a chef to
# take; that an order with nothing to chop is left to the chefs; that they give
# up an order whose customer left; that going home mid-chop puts the order back;
# then that they're paid at the end of the day. Headless works, with APPDATA
# pointing at a copy of a save with an account (the week bot's state works):
#   godot --headless res://tools/prep_cook_check.tscn
# Or not headless with SHOTS=<folder> for pictures of them at work.

const SPEED := 3.0  # Game speed while waiting on them.

var main: Node
var failures := 0
var _shots := OS.get_environment("SHOTS")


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
	get_tree().paused = false
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	if not DayCycle.is_open():
		day.skip_to(DayCycle.Phase.MEAL, 0)
		await get_tree().create_timer(3.0).timeout
		await _pick_accounts()
	print("PREP  phase: %s" % DayCycle.phase_name())
	var customers: CustomerManager = get_tree().root.find_children("*", "CustomerManager", true, false).front()
	customers.accepting_customers = false
	customers.send_everyone_home()
	var orders := get_tree().get_first_node_in_group(OrderBoard.GROUP) as OrderBoard
	_check("the order board is in its group", orders != null)
	for order in orders.orders.duplicate():
		orders.remove_order(order)
	var player := Player.find(get_tree(), 0)
	var freezer: Freezer = get_tree().root.find_children("*", "Freezer", true, false).front()
	player.global_position = freezer.global_position + Vector3(-4.0, 0.0, 6.0)  # Out of the way.
	player.reset_physics_interpolation()
	player.set_held_item(null)
	for id in ["busser", "prep_cook"]:
		GameState.upgrades.erase(id)
	GameState.upgrades_changed.emit()
	for helper in get_tree().get_nodes_in_group(Staff.GROUP):
		helper.free()
	Staff.today.clear()

	# Hire them: in they come.
	GameState.upgrades.append("prep_cook")
	GameState.upgrades_changed.emit()
	await get_tree().create_timer(0.5).timeout
	var prep := get_tree().get_first_node_in_group(Staff.GROUP) as PrepCook
	_check("hired: the prep cook comes in", prep != null)
	if prep == null:
		_finish()
		return
	_check("hired staff counted for pacing", ArrivalPacing.staff_count() == 1)
	Engine.time_scale = SPEED
	await _until(func(): return prep.job in [PrepCook.Job.NONE, PrepCook.Job.TO_REST] and prep._path.is_empty() \
		and _flat(prep.global_position - prep._rest_spot(freezer)) < 0.7, 60.0)  # (Round the dining tables from the front door: about 14 s of game time.)
	_check("waiting by the freezer (%.2f m off)" % _flat(prep.global_position - freezer.global_position), _flat(prep.global_position - freezer.global_position) < 2.5)

	# A soup on the wheel: they take it on.
	var soup := GameData.get_dish("vegetable_soup")
	var order := orders.add_delivery(soup, { "kind": "takeout", "name": "Test" })
	orders.clip(order)
	_check("soup needs chopping", Ingredients.new(order).needs_chopping())
	await get_tree().create_timer(1.0).timeout
	_check("they give the chefs a moment first", order.state == Order.State.WAITING and prep._order == null)
	await _until(func(): return prep._order == order, 20.0)
	_check("took it on: ingredients out", order.state == Order.State.GATHERED)
	_check("the freezer hands chefs something else", orders.next_to_gather() != order)
	var board: ChoppingBoard = prep._board
	_check("a board of their own", board != null and board.helper == prep)
	_check("no chop prompt on their board for a chef", board != null and board._prompt_for(0) == "")
	await _until(func(): return prep.carrying != null, 20.0)
	var model_path := prep.carrying.model_path() if prep.carrying != null else ""
	_check("carrying the ingredients' own model (%s), not the box" % model_path.get_file(), \
		prep._look != null and prep._look.visible and not prep._crate.visible)
	Engine.time_scale = 1.0
	await _shot_of(prep, "prep_carrying.png")
	Engine.time_scale = SPEED
	await _until(func(): return prep.job == PrepCook.Job.CHOP and prep._path.is_empty(), 40.0)
	_check("put down to chop: nothing in their hands", prep._look != null and not prep._look.visible and not prep._crate.visible)
	_check("chopping at the board (%.2f m from its front)" % _flat(prep.global_position - prep._in_front_of(board)), _flat(prep.global_position - prep._in_front_of(board)) < 0.6)
	_check("the board's knife is in their hands", not board.knife[0].visible)
	Engine.time_scale = 1.0
	await _shot_of(prep, "prep_chopping.png")
	Engine.time_scale = SPEED
	await _until(func(): return board.prepped != null, 40.0)
	_check("left it on the board, chopped (%s)" % (board.prepped.display_name() if board.prepped != null else "-"), board.prepped != null and board.prepped.chopped and not board.prepped.needs_chopping())
	_check("chopped well, not perfectly", board.prepped != null and is_equal_approx(board.prepped.chop_quality, 0.7))
	_check("the knife's back", board.knife[0].visible)
	Engine.time_scale = 1.0
	await _shot_of(board, "prep_bowl_on_board.png")
	Engine.time_scale = SPEED
	_check("the board's free of them", board.helper == null)
	_check("today's count: 1 prepped", int(Staff.today.get("prep_cook", {}).get("prepped", 0)) == 1)
	var prompt := board._prompt_for(0)
	_check("a chef with free hands is asked to take it: \"%s\"" % prompt, prompt.begins_with("Take "))
	var guide: Guide = get_tree().root.find_children("*", "Guide", true, false).front()
	var step := guide.next_step(player, {})
	_check("the Guide points a free chef at it: %s" % step.get("hint", "-"), step.get("key", "") in ["take_prep", "phone", "app_order", "drink_order", "food_order", "print_bill", "seat", "pick_up", "clip", "open_up"])  # Or something more pressing first.
	board._on_interacted(0)
	var held := player.held_item as Ingredients
	_check("taken: the chef holds the chopped soup", held != null and held.order == order and held.chopped)
	_check("the board's empty again", board.prepped == null and board._prepped_look == null)
	player.set_held_item(null)
	orders.remove_order(order)

	# Pancakes have nothing to chop: theirs to leave alone.
	var cakes := orders.add_delivery(GameData.get_dish("honey_pancakes"), { "kind": "takeout", "name": "Test" })
	orders.clip(cakes)
	await get_tree().create_timer(10.0).timeout
	_check("left an order with nothing to chop", cakes.state == Order.State.WAITING and prep._order != cakes)
	orders.remove_order(cakes)

	# The customer gave up: they drop it.
	var gone := orders.add_delivery(soup, { "kind": "takeout", "name": "Test" })
	orders.clip(gone)
	await _until(func(): return prep.carrying != null, 40.0)
	board = prep._board
	orders.remove_order(gone)
	await get_tree().create_timer(1.0).timeout
	_check("gave up an order that's gone", prep._order == null and prep.carrying == null and board.helper == null and board.prepped == null)

	# A bowl left on a board goes when its order does.
	var left := orders.add_delivery(soup, { "kind": "takeout", "name": "Test" })
	orders.clip(left)
	await _until(func(): return _boards().any(func(b): return b.prepped != null), 60.0)
	var with_bowl: ChoppingBoard = _boards().filter(func(b): return b.prepped != null).front() if _boards().any(func(b): return b.prepped != null) else null
	_check("chopped another", with_bowl != null)
	orders.remove_order(left)
	_check("its bowl goes when the order does", with_bowl != null and with_bowl.prepped == null)

	# Sent home mid-chop: the order waits for a chef again.
	var late := orders.add_delivery(soup, { "kind": "takeout", "name": "Test" })
	orders.clip(late)
	await _until(func(): return prep.job == PrepCook.Job.CHOP, 40.0)
	board = prep._board
	prep.go_home()
	_check("going home puts the order back", late.state == Order.State.WAITING and board.helper == null and board.knife[0].visible)
	orders.remove_order(late)
	var gone_ref: WeakRef = weakref(prep)
	prep = null
	await _until(func(): return gone_ref.get_ref() == null, 60.0)
	_check("walked home", gone_ref.get_ref() == null)

	# Paid at the end of the day.
	var money := GameState.money
	day.skip_to(DayCycle.Phase.AFTER_HOURS)
	await get_tree().create_timer(2.0).timeout
	var summary: Dictionary = DayCycle.summary
	var wage := int(GameData.staff["prep_cook"].get("wage", 0))
	_check("paid $%d (had $%d, now $%d)" % [wage, money, GameState.money], GameState.money == money - wage and summary.has("staff"))
	var screen = get_tree().root.find_children("SummaryScreen", "", true, false).front()
	var lines: PackedStringArray = screen._staff_lines(summary)
	print("PREP  summary line: %s" % "\n".join(lines))
	_check("summary line says what they prepped", lines.size() == 1 and "orders prepped" in lines[0])
	GameState.upgrades.erase("prep_cook")
	_finish()


func _shot_of(who: Node3D, file: String) -> void:
	if _shots.is_empty() or DisplayServer.get_name() == "headless":
		return
	var rig: Node = get_tree().root.find_children("*", "CameraRig", true, false).front()
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = rig.find_children("*", "Camera3D", true, false).front()
	var point := who.global_position + Vector3(0.0, 0.6, 0.0)
	for view in [["", Vector3(0.8, 2.2, 2.6)], ["far_", Vector3(2.0, 3.6, 4.5)]]:  # From the room side of the kitchen.
		camera.global_position = point + view[1]
		camera.look_at(point)
		camera.current = true
		await get_tree().create_timer(0.2).timeout
		await RenderingServer.frame_post_draw
		get_tree().root.get_texture().get_image().save_png(_shots + "/" + view[0] + file)
	rig.process_mode = Node.PROCESS_MODE_INHERIT



func _boards() -> Array:
	return get_tree().root.find_children("*", "ChoppingBoard", true, false).filter(func(b): return b.is_inside_tree())


func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


func _finish() -> void:
	Engine.time_scale = 1.0
	print("PREP %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)



func _until(test: Callable, seconds: float) -> void:
	var left := seconds
	while left > 0.0 and not test.call():
		await get_tree().create_timer(0.25).timeout
		left -= 0.25 * Engine.time_scale


func _check(what: String, ok: bool) -> void:
	print("PREP  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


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


func _find(root: Node, test: Callable) -> Array:
	var found := []
	for child in root.get_children():
		if test.call(child):
			found.append(child)
		found.append_array(_find(child, test))
	return found


