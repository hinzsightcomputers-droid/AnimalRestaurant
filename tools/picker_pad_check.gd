extends "res://tools/gamepad_check.gd"

# The chef picker with more saved chefs than fit: pressing down on a real
# d-pad has to walk every one of them, scrolled into view, and on to the
# letters below. Run (not headless) with APPDATA pointing at a copy of a save
# with 5 or more chefs:
#   godot --resolution 1280x800 res://tools/picker_pad_check.tscn


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	main = load("res://scenes/main.tscn").instantiate()
	main.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(main)
	await _wait(3.0)
	for i in 10:
		if Player.find(get_tree(), 0) != null or _visible_buttons(get_tree().root).size() > 0:
			break
		await _pad(JOY_BUTTON_A)
		await _wait(0.5)
	await _wait(1.0)
	var picker: Node = _find(get_tree().root, func(n): return n.get_script() != null and String(n.get_script().resource_path).ends_with("account_picker.gd"))[0]
	var chefs: Array = picker.account_list.get_children().filter(func(c): return not c.is_queued_for_deletion())
	var seen := []
	for i in chefs.size() + 2:
		var now := get_viewport().gui_get_focus_owner()
		print("PAD down %d: on '%s'" % [i, _name(now) if now != null else "-"])
		if now in chefs and not now in seen:
			seen.append(now)
			if not _in_view(now):
				_trouble("'%s' has focus but is scrolled out of view" % _name(now))
		await _pad(JOY_BUTTON_DPAD_DOWN)
	if seen.size() < chefs.size():
		_trouble("down reached %d of %d chefs" % [seen.size(), chefs.size()])
	if get_viewport().gui_get_focus_owner() in chefs:
		_trouble("down never got from the chefs to the letters")
	await _shot("picker.png")
	print("PAD done: %d problem(s)" % problems)
	get_tree().quit()
