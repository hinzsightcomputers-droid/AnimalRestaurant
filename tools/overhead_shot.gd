extends Node

# A picture from above of part of the outdoors, to see what's where.
#   AT=x,z (the middle, default 0,14) HEIGHT=40 SHOTS=<folder>
#   godot --resolution 1600x900 res://tools/overhead_shot.tscn

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	await get_tree().create_timer(1.0).timeout
	for layer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		layer.visible = false
	var at := OS.get_environment("AT").split(",") if not OS.get_environment("AT").is_empty() else PackedStringArray(["0", "14"])
	var height := float(OS.get_environment("HEIGHT")) if not OS.get_environment("HEIGHT").is_empty() else 40.0
	var camera := Camera3D.new()
	add_child(camera)
	camera.far = 400.0
	camera.position = Vector3(float(at[0]), height, float(at[1]) + 0.01)
	camera.look_at(Vector3(float(at[0]), 0.0, float(at[1])), Vector3.FORWARD)
	camera.make_current()
	for i in 30:
		camera.make_current()
		await get_tree().process_frame
	var file := OS.get_environment("SHOTS").path_join("overhead.png")
	get_viewport().get_texture().get_image().save_png(file)
	print("SHOT ", file)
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
