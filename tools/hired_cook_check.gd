extends Node

# Stage 4's hired cook (Staff, HiredCook) in the real game: hires them, sees
# them come in and wait by the second stove; puts an order for the stove on the
# wheel and checks they give the chefs a moment, then take it on (ingredients
# out, the stove theirs: a chef there gets no prompt), cook it and set the
# plate on the pass, ready to serve; that letting them go mid-cook puts the
# order back for a chef and frees the stove; and that the summary counts what
# they cooked. Run with APPDATA pointing at a copy of a save with an account,
# not headless with SHOTS=<folder> for pictures:
#   godot --resolution 1600x900 res://tools/hired_cook_check.tscn

const SPEED := 3.0

var main: Node
var failures := 0
var _shots := OS.get_environment("SHOTS")


func _ready() -> void:
	GameState.stage = 4
	GameState.stage_building = 4
	GameState.stars = maxi(GameState.stars, 4)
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
	var customers: CustomerManager = get_tree().root.find_children("*", "CustomerManager", true, false).front()
	customers.accepting_customers = false
	customers.send_everyone_home()
	var orders := get_tree().get_first_node_in_group(OrderBoard.GROUP) as OrderBoard
	for order in orders.orders.duplicate():
		orders.remove_order(order)
	var player := Player.find(get_tree(), 0)
	player.set_held_item(null)
	for id in ["busser", "prep_cook", "hired_cook"]:
		GameState.upgrades.erase(id)
	GameState.upgrades_changed.emit()
	for helper in get_tree().get_nodes_in_group(Staff.GROUP):
		helper.free()
	Staff.today.clear()
	var pass_counter: PassCounter = _find(main, func(n): return n is PassCounter)[0]
	for slot in pass_counter._slots:
		pass_counter._set_slot(slot, null)

	GameState.upgrades.append("hired_cook")
	GameState.upgrades_changed.emit()
	await get_tree().create_timer(0.5).timeout
	var cook := get_tree().get_first_node_in_group(Staff.GROUP) as HiredCook
	_check("hired: the line cook comes in", cook != null)
	if cook == null:
		_finish()
		return
	_check("their stove is the second one (%s)" % (cook._stove.name if cook._stove != null else "none"), cook._stove != null and cook._stove.name == "CookingStation2")
	var stove := cook._stove
	Engine.time_scale = SPEED
	await _until(func(): return cook.job in [HiredCook.Job.NONE, HiredCook.Job.TO_REST] and cook._path.is_empty() and _flat(cook.global_position - cook._rest_spot()) < 0.7, 30.0)
	_check("waiting by their stove (%.2f m off)" % _flat(cook.global_position - stove.global_position), _flat(cook.global_position - stove.global_position) < 2.5)

	var plain := GameData.dishes.filter(func(d): return GameData.is_unlocked(d["id"]) and CookingStation.station_of(d) == "stove" \
		and not Ingredients.new(Order.new(null, d, {})).needs_chopping())
	_check("a stove dish with nothing to chop (%s)" % (plain[0]["name"] if not plain.is_empty() else "none"), not plain.is_empty())
	if plain.is_empty():
		_finish()
		return
	var order := orders.add_delivery(plain[0], { "kind": "takeout", "name": "Test" })
	orders.clip(order)
	await get_tree().create_timer(1.0).timeout
	_check("they give the chefs a moment first", order.state == Order.State.WAITING and cook._order == null)
	await _until(func(): return cook._order == order, 30.0)
	_check("took it on: ingredients out", order.state == Order.State.GATHERED)
	_check("the stove's theirs", stove.hired_cook == cook)
	player.global_position = stove.interactable.global_position
	player.reset_physics_interpolation()
	_check("a chef at it gets no prompt", stove._prompt_for(0) == "")
	player.global_position = stove.global_position + Vector3(-4.0, 0.0, 5.0)
	player.reset_physics_interpolation()
	await _until(func(): return order.state == Order.State.COOKING, 30.0)
	_check("cooking it", order.state == Order.State.COOKING)
	await _shot_of(cook, "hired_cook_cooking.png")
	await _until(func(): return pass_counter.holds_order(order), 60.0)
	_check("the plate's on the pass", pass_counter.holds_order(order))
	_check("ready to serve", order.state == Order.State.READY)
	var plate: CookedDish = pass_counter.items().filter(func(i): return i is CookedDish and i.order == order)[0] if pass_counter.holds_order(order) else null
	_check("Good, not Perfect (%.2f)" % (plate.quality if plate != null else -1.0), plate != null and plate.quality >= 0.6 and plate.quality < 0.9)
	_check("the stove's free again", stove.hired_cook == null)
	await _shot_of(pass_counter, "hired_cook_pass.png")

	# Let go mid-cook: the order goes back to the chefs.
	var second := orders.add_delivery(plain[0], { "kind": "takeout", "name": "Test 2" })
	orders.clip(second)
	await _until(func(): return second.state == Order.State.COOKING, 60.0)
	_check("cooking the second", second.state == Order.State.COOKING)
	GameState.upgrades.erase("hired_cook")
	GameState.upgrades_changed.emit()
	await get_tree().create_timer(1.0).timeout
	_check("let go: the order's back for a chef", second.state == Order.State.WAITING)
	_check("and the stove's free", stove.hired_cook == null)
	var summary := {}
	Staff.pay_wages(summary)
	_check("the summary counts what they cooked (%s)" % str(summary.get("staff", {}).get("hired_cook", {})), int(summary.get("staff", {}).get("hired_cook", {}).get("cooked", 0)) == 1)
	_finish()


func _check(what: String, ok: bool) -> void:
	print("COOK  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _finish() -> void:
	Engine.time_scale = 1.0
	print("COOK %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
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



func _flat(v: Vector3) -> float:
	return Vector2(v.x, v.z).length()


func _until(test: Callable, seconds: float) -> void:
	var left := seconds
	while left > 0.0 and not test.call():
		await get_tree().create_timer(0.25).timeout
		left -= 0.25 * Engine.time_scale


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


