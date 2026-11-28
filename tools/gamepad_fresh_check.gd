extends "res://tools/gamepad_check.gd"

# Controller check for a brand-new player: from the logo, with no save at all,
# through the street intro, naming the restaurant and the chef on the
# on-screen letters, the chef's looks and the birthday, into the restaurant,
# all with gamepad buttons only. Pictures of each new screen go to SHOTS. Run
# (not headless) with APPDATA pointing at an empty folder:
#   SHOTS=<folder>  godot --resolution 1280x800 res://tools/gamepad_fresh_check.tscn

var driver := false
var _shots := {}


func _ready() -> void:
	if not driver:  # The scenes change under us: the checking goes on from a node of its own.
		var d: Node = get_script().new()
		d.driver = true
		get_tree().root.add_child.call_deferred(d)
		get_tree().change_scene_to_file.call_deferred(ProjectSettings.get_setting("application/run/main_scene"))
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	await _wait(2.0)
	for step in 140:
		var scene := get_tree().current_scene
		var scene_name := String(scene.name) if scene != null else "?"
		var setup := _find(get_tree().root, func(n): return n is RestaurantSetup)
		var picker := _find(get_tree().root, func(n): return n.get_script() != null and String(n.get_script().resource_path).ends_with("account_picker.gd") and n.visible)
		var looks := _find(get_tree().root, func(n): return n is ChefCustomizer and not n.is_queued_for_deletion())
		var birthday := _find(get_tree().root, func(n): return n is BirthdayPicker and not n.is_queued_for_deletion())
		var screen := "setup" if not setup.is_empty() else "picker" if not picker.is_empty() else "looks" if not looks.is_empty() else "birthday" if not birthday.is_empty() else scene_name
		if not _shots.has(screen):
			_shots[screen] = true
			await _wait(0.6)
			print("PAD screen '%s', focus on '%s'" % [screen, _name(get_viewport().gui_get_focus_owner()) if get_viewport().gui_get_focus_owner() != null else "-"])
			await _shot("fresh_%02d_%s.png" % [_shots.size(), screen])
		if screen == "setup":
			await _type_name("restaurant", func(): return setup[0]._name_edit.text)
			await _pad(JOY_BUTTON_START)
			await _wait(0.8)
			print("PAD restaurant named '%s'" % GameState.restaurant_name)
			if GameState.restaurant_name != "Ab Cd":
				_trouble("the restaurant's name came out '%s', not 'Ab Cd'" % GameState.restaurant_name)
		elif screen == "picker":
			await _type_name("chef", func(): return picker[0].name_edit.text)
			await _pad(JOY_BUTTON_START)
			await _wait(0.8)
		elif screen == "looks":
			await _press_until(["Done", "Next: Body"], 40)
			await _wait(0.6)
		elif screen == "birthday":
			await _press_until(["rather not say", "OK"], 60)
			await _wait(0.6)
		elif scene_name == "Main" and Player.find(get_tree(), 0) != null and _visible_buttons(get_tree().root).is_empty() and get_tree().get_nodes_in_group(ConversationBox.GROUP).is_empty() and not get_tree().paused:
			await _wait(1.0)
			print("PAD in the restaurant: chef '%s', player 1 on %s" % [Accounts.name_of(0), InputSetup.device_of(0)])
			if InputSetup.device_of(0) != "pad_0":
				_trouble("player 1 isn't on the gamepad")
			await _shot("fresh_%02d_restaurant.png" % (_shots.size() + 1))
			break
		else:
			await _pad(JOY_BUTTON_A)
			await _wait(0.5)
		if step == 139:
			_trouble("didn't reach the restaurant (stuck on '%s')" % screen)
	print("PAD done: %d problem(s)" % problems)
	get_tree().quit()


# A, A on the first letter, along two, A ("Aab"... no: capitals per word),
# B deletes one, X a space, more letters: checks every shortcut.
func _type_name(what: String, text: Callable) -> void:
	await _pad(JOY_BUTTON_A)  # A
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	await _pad(JOY_BUTTON_A)  # b
	await _pad(JOY_BUTTON_A)  # b
	await _pad(JOY_BUTTON_B)  # (deleted)
	await _pad(JOY_BUTTON_X)  # space
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	await _pad(JOY_BUTTON_A)  # C (or c)
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	await _pad(JOY_BUTTON_A)  # d
	print("PAD typed the %s's name: '%s'" % [what, text.call()])
	await _shot("fresh_typed_%s.png" % what)


# Steers the focus with the d-pad to a button with one of `texts` (the
# shortest way by the focus neighbors), then A.
func _press_until(texts: Array, most: int) -> void:
	var sides := {SIDE_LEFT: JOY_BUTTON_DPAD_LEFT, SIDE_TOP: JOY_BUTTON_DPAD_UP, SIDE_RIGHT: JOY_BUTTON_DPAD_RIGHT, SIDE_BOTTOM: JOY_BUTTON_DPAD_DOWN}
	for i in most:
		var focus := get_viewport().gui_get_focus_owner()
		if focus == null:
			break
		if focus is Button and texts.any(func(t): return t in focus.text):
			print("PAD pressing '%s' after %d move(s)" % [_name(focus), i])
			await _pad(JOY_BUTTON_A)
			return
		var first := {focus: -1}  # Control -> the first d-pad side taken to get there.
		var queue: Array = [focus]
		var way := -1
		while not queue.is_empty() and way < 0:
			var control: Control = queue.pop_front()
			for side in sides:
				var next := control.find_valid_focus_neighbor(side)
				if next != null and not first.has(next):
					first[next] = side if control == focus else first[control]
					if next is Button and next.is_visible_in_tree() and texts.any(func(t): return t in next.text):
						way = first[next]
						break
					queue.append(next)
		if way < 0:
			break
		await _pad(sides[way])
	var at := get_viewport().gui_get_focus_owner()
	_trouble("couldn't get to %s with the d-pad (focus on '%s'; showing %s)" % [str(texts), _name(at) if at != null else "-", _names(_visible_buttons(get_tree().root))])
	var buttons := _find(get_tree().root, func(n): return n is Button and n.is_visible_in_tree() and texts.any(func(t): return t in n.text))
	if not buttons.is_empty():
		buttons[0].pressed.emit()
