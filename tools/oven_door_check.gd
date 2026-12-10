extends Node

# The oven door (OvenDoor, 2026-12-10): baking a dish by script at the oven,
# checks the door opens before the tray goes in, the tray ends up on the rack
# inside the oven (not out in front of the door) with the door shut while it
# bakes, the door opens again to take it out, and once the close-up's done the
# door's gone and the oven model has its own look back. Acorn cookies, and soft
# pretzels (left in while the dip's made, then taken out). Run (not headless)
# with APPDATA pointing at a copy of a save with an account; SHOTS=<folder> for
# pictures of the door open, the bake and the door open again:
#   godot --resolution 1280x720 res://tools/oven_door_check.tscn
# Prints DOOR ALL OK, or DOOR FAIL lines.

var main: Node
var player: Player
var fails := 0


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
	player = Player.find(get_tree(), 0)
	var oven: CookingStation = _find(main, func(n): return n is CookingStation and n.station_id == "oven")[0]
	var fit := oven.get_node("Visual/OvenModel") as ModelFit
	var before := _looks(fit)
	for id in ["acorn_cookies", "soft_pretzel"]:
		var dish: Dictionary = GameData.dishes.filter(func(d): return d["id"] == id).front()
		player.global_position = oven.global_position + oven.global_transform.basis.z * 0.9
		await get_tree().create_timer(0.6).timeout
		oven.reel_cook(player, CookRecipe.for_dish(dish), dish)
		await _watch(id, oven.session, fit)
		await get_tree().create_timer(3.5).timeout
		_expect(fit.find_children("*", "OvenDoor", true, false).is_empty() and _find(fit, func(n): return n is OvenDoor).is_empty(), "%s: the door's gone after" % id)
		_expect(_looks(fit) == before, "%s: the oven model has its own look back" % id)
	print("DOOR ALL OK" if fails == 0 else "DOOR FAIL (%d)" % fails)
	get_tree().quit()


func _watch(id: String, session: CookSession, fit: ModelFit) -> void:
	var opened_before_in := false
	var baked_inside := false
	var baked_shut := true
	var baking_seen := false
	var opened_to_take_out := false
	var shots := {}
	var clock := 0.0
	while is_instance_valid(session) and not session.is_finished and clock < 180.0:
		await get_tree().process_frame
		clock += get_process_delta_time()
		var bake := session.step_of(BakeAction) as BakeAction if is_instance_valid(session) else null
		if bake == null or bake._door == null or not is_instance_valid(bake._door):
			continue
		var door: OvenDoor = bake._door
		var tray := fit.to_local(bake._tray.global_position)
		var in_oven := tray.z < OvenDoor.FACE and tray.z > OvenDoor.BACK and absf(tray.x) < OvenDoor.INNER.size.x * 0.5
		match bake._phase:
			0:
				if door.open_amount > 0.95:
					opened_before_in = true
					if not shots.has("open"):
						shots["open"] = true
						await _shot("%s_door_open.png" % id)
			1:
				baking_seen = true
				baked_inside = in_oven if not baked_inside else baked_inside
				if not in_oven or door.open_amount > 0.01:
					baked_shut = false
				if not shots.has("bake") and door.hot > 0.6 and session.current == bake:
					shots["bake"] = true
					await _shot("%s_baking.png" % id)
			2:
				if door.open_amount > 0.95:
					opened_to_take_out = true
					if not shots.has("out"):
						shots["out"] = true
						await _shot("%s_taking_out.png" % id)
	_expect(opened_before_in, "%s: the door opens before the tray goes in" % id)
	_expect(baking_seen and baked_inside, "%s: the tray bakes on the rack inside" % id)
	_expect(baked_shut, "%s: the door stays shut and the tray inside while it bakes" % id)
	_expect(opened_to_take_out, "%s: the door opens to take it out" % id)


# Every material the oven model draws with, mesh by mesh.
func _looks(fit: ModelFit) -> Array:
	var looks := []
	for mesh: MeshInstance3D in fit.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			looks.append(mesh.get_surface_override_material(surface))
	return looks


func _expect(ok: bool, what: String) -> void:
	print(("CHECK ok   " if ok else "DOOR FAIL  ") + what)
	if not ok:
		fails += 1


func _shot(file: String) -> void:
	if OS.get_environment("SHOTS").is_empty():
		return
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
