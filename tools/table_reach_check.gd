extends Node

# Can a chef with a dish bin clear every table? For each dining table (the
# stage the save is at), a dirty plate goes on it and the chef walks up from
# each side the way the week bot does (to 0.8 m off its interactable), presses
# E and checks the clearing close-up opened. Lists any table and side that
# doesn't. Run with APPDATA pointing at a copy of a save:
#   godot --path . res://tools/table_reach_check.tscn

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
	await get_tree().create_timer(2.0).timeout
	var player: Player = Player.find(get_tree(), 0)
	print("REACH stage %d" % GameState.stage)
	var tables := _find(main, func(n): return n is DiningTable and n.is_visible_in_tree())
	for table: DiningTable in tables:
		var bad := []
		for side in 8:
			var dir := Vector3(cos(side * TAU / 8.0), 0.0, sin(side * TAU / 8.0))
			table.dishes.clear()
			table.spills.clear()
			table.make_dirty(table.global_position, {}, false)
			var to := table.interactable.global_position
			player.set_held_item(DishBin.new())
			player.global_position = Vector3(to.x, player.global_position.y, to.z) + dir * 0.8
			player.reset_physics_interpolation()
			for f in 4:
				await get_tree().physics_frame
			var focused := player.interactor.focused
			var opened := false
			if focused == table.interactable:
				await _key(KEY_E, 0.05)
				for f in 6:
					await get_tree().physics_frame
				opened = table.session != null
			if opened:
				table.session.finished.emit(1.0)
				await get_tree().create_timer(2.5).timeout
			else:
				bad.append("%d:%s" % [side, "focus " + (focused.get_parent().name if focused != null else "none") if focused != table.interactable else "no close-up (locked %s)" % player.movement_locked])
			player.movement_locked = false
			player.interactor.unlock()
			player.set_held_item(null)
		var where := "%s at (%.1f, %.1f)" % [table.get_parent().name + "/" + table.name, table.global_position.x, table.global_position.z]
		if bad.size() >= 8:
			failures += 1
			print("REACH   FAIL %s: from no side  %s" % [where, ", ".join(bad)])
		else:
			print("REACH   ok   %s%s" % [where, ("  (not from " + ", ".join(bad) + ")") if not bad.is_empty() else ""])
	print("REACH %s (%d tables, %d unreachable)" % ["ok" if failures == 0 else "FAIL", tables.size(), failures])
	get_tree().quit(0 if failures == 0 else 1)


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
