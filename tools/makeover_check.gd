extends Node

# Stage 5's signature makeover (Makeover, MakeoverPicker, data/makeovers.json):
# with no look picked the picker comes up by itself and the game waits; each
# card tries its look on the room (colours and pieces); choosing keeps it and
# saves; a re-pick can be cancelled back. Pictures in SHOTS: look_<key>.png, picker.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/makeover_check.tscn

var main: Node
var ok := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameState.stage = 5
	GameState.stage_building = 5
	GameState.stars = maxi(GameState.stars, 5)
	GameState.makeover = ""
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	var makeover := main.find_child("Makeover", true, false) as Makeover
	_check("stage 5 has the makeover", makeover != null)
	if makeover == null:
		_finish()
		return
	var picker: MakeoverPicker = null
	for i in 20:
		await get_tree().create_timer(0.5).timeout
		picker = _picker()
		if picker != null:
			break
	_check("with no look the picker comes up by itself", picker != null)
	if picker == null:
		_finish()
		return
	await get_tree().create_timer(0.3).timeout
	_check("the chef is held still", Player.find(get_tree(), 0).movement_locked)
	_check("%d looks to pick from" % picker._cards.size(), picker._cards.size() == Makeover.keys().size() and picker._cards.size() >= 3)
	var camera := _camera()
	for mover in _find(main, func(n): return n is CameraRig or n is PlayerView or n is ViewManager):
		mover.set_process(false)
		mover.set_physics_process(false)
	camera.look_at_from_position(Vector3(9.5, 6.5, 0.6), Vector3(-3.0, 1.2, 0.8), Vector3.UP)
	var wall := RoomPanel.material_for(RoomPanel.Kind.WALL)
	var floor := RoomPanel.material_for(RoomPanel.Kind.FLOOR)
	for card in picker._cards:
		card.grab_focus()
		await get_tree().create_timer(0.6).timeout
		var key := String(card.name)
		var pieces := makeover.find_child("MakeoverPieces", true, false)
		_check("trying '%s' shows it on the room" % key, makeover.shown == key and floor.get_shader_parameter("tint") == Makeover._vector(Makeover.look(key)["floor"]) and wall.get_shader_parameter("wall_paint") != null)
		_check("  with its pieces (%d) and name board" % (pieces.get_child_count() if pieces != null else 0), pieces != null and pieces.get_child_count() > 10 and pieces.find_child("NameBoard", true, false) != null)
		await _shot("look_%s.png" % key)
		picker.visible = false
		camera.look_at_from_position(Vector3(-4.0, 1.9, 1.0), Vector3(-11.0, 1.7, 1.5), Vector3.UP)
		await get_tree().create_timer(0.4).timeout
		await _shot("wall_%s.png" % key)
		camera.look_at_from_position(Vector3(9.5, 6.5, 0.6), Vector3(-3.0, 1.2, 0.8), Vector3.UP)
		picker.visible = true
	picker._cards[1].grab_focus()
	await get_tree().create_timer(0.4).timeout
	await _shot("picker.png")
	var pick := String(picker._cards[1].name)
	picker._cards[1].emit_signal("pressed")
	await get_tree().create_timer(0.5).timeout
	_check("picked '%s': kept and saved" % pick, GameState.makeover == pick and makeover.shown == pick)
	_check("the picker's gone and the chef can move", _picker() == null and not Player.find(get_tree(), 0).movement_locked)
	await get_tree().create_timer(2.5).timeout
	_check("it doesn't come up again", _picker() == null)
	# Re-pick from the debug panel, try another, then cancel back.
	makeover.open_picker()
	await get_tree().create_timer(0.5).timeout
	picker = _picker()
	picker._cards[2].grab_focus()
	await get_tree().create_timer(0.3).timeout
	_check("re-pick tries '%s'" % makeover.shown, makeover.shown == String(picker._cards[2].name))
	var cancel := InputEventAction.new()
	cancel.action = "ui_cancel"
	cancel.pressed = true
	picker._unhandled_input(cancel)
	await get_tree().create_timer(0.5).timeout
	_check("cancel puts '%s' back" % pick, makeover.shown == pick and GameState.makeover == pick and _picker() == null and not Player.find(get_tree(), 0).movement_locked)
	main.queue_free()
	await get_tree().create_timer(0.5).timeout
	_check("leaving puts the shared walls back as built", floor.get_shader_parameter("tint") == null and wall.get_shader_parameter("wall_paint") == null)
	_finish()


func _picker() -> MakeoverPicker:
	for child in get_tree().root.get_children():
		if child is MakeoverPicker and not child.is_queued_for_deletion():
			return child
	return null


func _camera() -> Camera3D:
	var found: Camera3D = null
	for cam in get_tree().root.find_children("*", "Camera3D", true, false):
		if (cam as Camera3D).current:
			found = cam
	return found


func _check(what: String, good: bool) -> bool:
	print("LOOK  %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
	return good


func _finish() -> void:
	print("LOOK  ", "ALL OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)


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
