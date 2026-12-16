extends Node

# Watches the Squared Steak's sear step play itself (scripted, as in the week
# bot and reels) and prints its state every half second: each face's doneness,
# which faces are down and up, the toss meter and aim, the status line.
#   APPDATA=<copy> godot --resolution 1280x720 res://tools/sear_probe.tscn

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
	var dish: Dictionary = GameData.dishes.filter(func(d): return d["id"] == "squared_steak")[0]
	var station: CookingStation = _find(main, func(n): return n is CookingStation and n.station_id == "stove")[0]
	player.global_position = station.global_position + station.global_transform.basis.z * 0.9
	await get_tree().create_timer(0.6).timeout
	station.reel_cook(player, CookRecipe.for_dish(dish), dish)
	var session := station.session
	session.input.scripted = true
	var clock := 0.0
	var next := 0.0
	var began := -1.0
	while is_instance_valid(session) and not session.is_finished and clock < 90.0:
		await get_tree().process_frame
		clock += get_process_delta_time()
		var sear := session.current as SearAction
		if sear == null:
			continue
		if began < 0.0:
			began = clock
		if clock >= next:
			next = clock + 0.5
			print("SEAR %5.1f done %s down %d up %d winding %s power %.2f aim %s flying %s counter %s offset %.3f status '%s'" % [clock - began,
				str(sear._doneness.map(func(x): return snappedf(x, 0.01))), sear._down_side(), sear._up_side(), sear._winding, sear._power, sear._scripted_aim, sear._flying, sear._on_counter, sear._offset.length(), session._status])
	print("SEAR end after %.1f s" % (clock - began))
	get_tree().quit()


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
