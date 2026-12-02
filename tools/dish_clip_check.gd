extends Node

# Dishes don't clip into the dish bin or each other: every table cleared in its
# close-up (a dirty dish at each chair, played by itself like a reel), then a
# full bin washed at the sink, with pictures of each. Checks no plate on the
# table starts under the bin or on another plate. Run (not headless) with
# APPDATA pointing at a copy of a save with an account, and SHOTS=<folder>:
#   godot --resolution 1280x720 res://tools/dish_clip_check.tscn

var main: Node
var failures := 0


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
	var player: Player = Player.find(get_tree(), 0)
	var tables := _find(main, func(n): return n is DiningTable)
	var t := 0
	for table: DiningTable in tables:
		player.global_position = table.global_position + Vector3(0.0, 0.0, 1.0)
		player.set_held_item(DishBin.new())
		table.reel_cook(player, table.clear_recipe, {})
		await get_tree().create_timer(1.2).timeout
		var session := table.session
		var bus := session.current as BusAction
		var bin := session.surface("Bin")
		var keep_out := Rect2(bin.position.x - bin.size.x * 0.5, bin.position.z - bin.size.y * 0.5, bin.size.x, bin.size.y).grow(bus.dish_size * 0.5)
		var clear := true
		var apart := true
		for dish: Node3D in bus._dishes:
			var at := Vector2(dish.position.x, dish.position.z)
			clear = clear and not keep_out.has_point(at)
			for other: Node3D in bus._dishes:
				if other != dish and at.distance_to(Vector2(other.position.x, other.position.z)) < bus.dish_size * 0.8:
					apart = false
		_check("table %d: no plate starts under the bin" % t, clear)
		_check("table %d: no plate starts on another" % t, apart)
		await _shot("table_%d_start.png" % t)
		await get_tree().create_timer(2.5).timeout
		await _shot("table_%d_mid.png" % t)
		while table.session != null:
			await get_tree().create_timer(0.3).timeout
		t += 1
		if t >= 3 and OS.get_environment("ALL").is_empty():
			break
	# A full bin at the sink.
	var sink: Sink = get_tree().get_first_node_in_group(Sink.GROUP)
	player.global_position = sink.global_position + sink.global_transform.basis.z * 0.9
	var full := DishBin.new()
	for i in 6:
		full.dishes.append(DiningTable.PLATE_MODEL if i % 2 == 0 else "res://design/restaurant/bowl_dirty.glb")
	player.set_held_item(full)
	sink.reel_cook(player, sink.recipe, {})
	await get_tree().create_timer(1.5).timeout
	await _shot("sink_start.png")
	await get_tree().create_timer(3.0).timeout
	await _shot("sink_mid.png")
	print("CLIP  done, %d failure(s)" % failures)
	get_tree().quit()


func _check(what: String, ok: bool) -> void:
	print("CLIP  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


func _shot(file: String) -> void:
	var folder := OS.get_environment("SHOTS")
	if folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder.path_join(file))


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
