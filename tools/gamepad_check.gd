extends "res://tools/room_look_check.gd"

# Controller check: every menu with nothing but a gamepad. For each screen it
# says what has focus when it opens (a gamepad can do nothing without it),
# which buttons the d-pad can't reach from there, whether A presses and B
# backs out, and takes a picture. Then the chef's phone and photo mode, also
# only with gamepad buttons and sticks. Run (not headless) with APPDATA
# pointing at a copy of a save with an account, at the Steam Deck's size:
#   SHOTS=<folder>  godot --resolution 1280x800 res://tools/gamepad_check.tscn
# Lines start with PAD; trouble with PAD !!.

var problems := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	main = load("res://scenes/main.tscn").instantiate()
	main.process_mode = Node.PROCESS_MODE_PAUSABLE  # This checker isn't: the game still is.
	add_child(main)
	await _wait(3.0)
	for i in 10:  # The start screen, by the gamepad's A.
		if Player.find(get_tree(), 0) != null or _visible_buttons(get_tree().root).size() > 0:
			break
		await _pad(JOY_BUTTON_A)
		await _wait(0.5)
	await _wait(1.0)
	await _audit("start", get_tree().root)
	await _through_start()
	var player: Player = Player.find(get_tree(), 0)
	if player == null:
		_trouble("no chef after the start screens")
		get_tree().quit()
		return
	await _wait(1.0)
	await _pad(JOY_BUTTON_A)  # Takes over player 1 (they haven't moved yet).
	await _wait(0.5)
	print("PAD player 1 is on %s" % InputSetup.device_of(0))
	if InputSetup.device_of(0) != "pad_0":
		_trouble("the gamepad didn't take over player 1")
	await _shot("pad_game.png")

	# Settings, with Start.
	await _pad(JOY_BUTTON_START)
	await _wait(0.5)
	var settings := get_tree().get_first_node_in_group(SettingsScreen.GROUP)
	if settings == null:
		_trouble("Start didn't open Settings")
	else:
		await _audit("settings", settings)
		await _tabs_through("settings", settings)
		await _shot("pad_settings.png")
		await _back_out("settings", settings)

	# Collections.
	var collections := CollectionsScreen.open(get_tree())
	await _wait(0.5)
	await _audit("collections", collections)
	await _tabs_through("collections", collections)
	await _shot("pad_collections.png")
	await _back_out("collections", collections)

	# The chef's looks.
	var customizer := ChefCustomizer.open(main, Accounts.id_of(0))
	await _wait(0.8)
	await _audit("chef looks", customizer)
	await _tabs_through("chef looks", customizer)
	await _shot("pad_chef_looks.png")
	await _back_out("chef looks", customizer)

	# Restaurant slots.
	var slots := SlotPicker.open(main)
	await _wait(0.5)
	await _audit("slots", slots)
	await _shot("pad_slots.png")
	await _back_out("slots", slots)

	# The summary and its shop (as from the host stand after hours).
	var summary: Node = _find(main, func(n): return n.get_script() != null and String(n.get_script().resource_path).ends_with("summary_screen.gd"))[0]
	get_tree().paused = true
	summary._show_summary(DayCycle.summary, true)
	await _wait(0.8)
	await _audit("summary", summary)
	await _shot("pad_summary.png")
	summary.shop_button.grab_focus()
	await _pad(JOY_BUTTON_A)
	await _wait(0.6)
	await _audit("shop", summary)
	await _shot("pad_shop.png")
	await _pad(JOY_BUTTON_LEFT_SHOULDER)
	await _wait(0.4)
	print("PAD summary: LB from the shop goes to '%s'" % summary.title_label.text)
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	await _wait(0.4)
	await _pad(JOY_BUTTON_B)
	await _wait(0.4)
	print("PAD summary: B from the shop goes back to '%s'" % summary.title_label.text)
	if summary.title_label.text == "Shop":
		_trouble("summary: B doesn't leave the shop")
	await _back_out("summary", summary)
	if summary.visible:
		summary.hide()
	get_tree().paused = false
	await _wait(0.5)

	# Photo mode: no keyboard on a Steam Deck.
	await _photo_mode()

	print("PAD done: %d problem(s)" % problems)
	get_tree().quit()


# The start screens (chef pickers, birthdays...) with A on whatever has focus.
func _through_start() -> void:
	for round in 30:
		if Player.find(get_tree(), 0) != null and get_tree().get_nodes_in_group(ConversationBox.GROUP).is_empty() and _visible_buttons(get_tree().root).is_empty():
			return
		var focus := get_viewport().gui_get_focus_owner()
		if focus == null and not _visible_buttons(get_tree().root).is_empty():
			_trouble("start screens: nothing has focus with %s showing" % _names(_visible_buttons(get_tree().root)))
			await _pick_accounts()
			return
		if focus != null and round < 29:
			print("PAD start: A on '%s'" % _name(focus))
		await _pad(JOY_BUTTON_A)
		await _wait(0.6)


func _photo_mode() -> void:
	var hud: CanvasLayer = _find(main, func(n): return n.name == "HUD")[0]
	await _pad(JOY_BUTTON_START)  # It starts from Settings: a button there.
	await _wait(0.5)
	var settings := get_tree().get_first_node_in_group(SettingsScreen.GROUP)
	var photo_button: Array = [] if settings == null else _find(settings, func(n): return n is Button and n.is_visible_in_tree() and "hoto" in n.text)
	if photo_button.is_empty():
		_trouble("no photo mode button in Settings")
		if settings != null:
			await _pad(JOY_BUTTON_B)
		return
	photo_button[0].grab_focus()
	await _pad(JOY_BUTTON_A)
	await _wait(0.5)
	print("PAD photo on: active=%s paused=%s hud_hidden=%s settings_gone=%s" % [PhotoMode.active, get_tree().paused, not hud.visible, get_tree().get_first_node_in_group(SettingsScreen.GROUP) == null])
	if not PhotoMode.active:
		_trouble("the photo mode button didn't start it")
		return
	await _shot("pad_photo_1.png")
	var start: Vector3 = PhotoMode._camera.global_position
	var yaw: float = PhotoMode._yaw
	var pitch: float = PhotoMode._pitch
	var distance: float = PhotoMode._distance
	await _stick(JOY_AXIS_LEFT_Y, -1.0, 0.6)
	var moved := PhotoMode._camera.global_position.distance_to(start)
	await _stick(JOY_AXIS_RIGHT_X, 1.0, 0.5)
	await _stick(JOY_AXIS_RIGHT_Y, -1.0, 0.4)
	await _stick(JOY_AXIS_TRIGGER_RIGHT, 1.0, 0.4)
	print("PAD photo stick: moved %.2f m, turned %.2f, tilted %.2f, zoomed %.2f m" % [moved, PhotoMode._yaw - yaw, PhotoMode._pitch - pitch, PhotoMode._distance - distance])
	if moved < 0.1 or absf(PhotoMode._yaw - yaw) < 0.05 or absf(PhotoMode._pitch - pitch) < 0.02 or absf(PhotoMode._distance - distance) < 0.05:
		_trouble("photo mode didn't follow the sticks and triggers")
	await _pad(JOY_BUTTON_Y)
	await _wait(0.3)
	print("PAD photo Y hides the help: %s" % (not PhotoMode._help.visible))
	await _shot("pad_photo_2.png")
	var before := DirAccess.get_files_at(PhotoMode.FOLDER).size() if DirAccess.dir_exists_absolute(PhotoMode.FOLDER) else 0
	await _pad(JOY_BUTTON_A)
	await _wait(0.8)
	var after := DirAccess.get_files_at(PhotoMode.FOLDER).size() if DirAccess.dir_exists_absolute(PhotoMode.FOLDER) else 0
	print("PAD photo A saved %d picture(s)" % (after - before))
	if after <= before:
		_trouble("A in photo mode saved nothing")
	await _shot("pad_photo_3_toast.png")
	await _pad(JOY_BUTTON_B)
	await _wait(0.5)
	print("PAD photo off by B: active=%s paused=%s hud_visible=%s" % [PhotoMode.active, get_tree().paused, hud.visible])
	if PhotoMode.active:
		_trouble("B didn't leave photo mode")
		PhotoMode.set_active(false)


# What has focus, and which buttons the d-pad can't get to from it.
func _audit(screen: String, root: Node) -> void:
	await get_tree().process_frame
	var controls := _visible_buttons(root)
	var focus := get_viewport().gui_get_focus_owner()
	if controls.is_empty():
		print("PAD %s: no buttons" % screen)
		return
	if focus == null or not focus.is_visible_in_tree():
		_trouble("%s: nothing has focus (%d buttons: %s)" % [screen, controls.size(), _names(controls)])
		return
	var reached := {focus: true}
	var queue: Array = [focus]
	while not queue.is_empty():
		var control: Control = queue.pop_front()
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			var next := control.find_valid_focus_neighbor(side)
			if next != null and not reached.has(next):
				reached[next] = true
				queue.append(next)
	var missed := controls.filter(func(c): return not reached.has(c))
	print("PAD %s: focus on '%s', the d-pad reaches %d of %d" % [screen, _name(focus), controls.size() - missed.size(), controls.size()])
	if not missed.is_empty():
		_trouble("%s: the d-pad can't reach %s" % [screen, _names(missed)])
	# And really with the d-pad: down a few times, then back up.
	var seen := {}
	for button in [JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_LEFT]:
		await _pad(button)
		var now := get_viewport().gui_get_focus_owner()
		if now != null:
			seen[now] = true
			if now.get_parent() is Container and _scroll_of(now) != null and not _in_view(now):
				_trouble("%s: '%s' has focus but is scrolled out of view" % [screen, _name(now)])
	print("PAD %s: the d-pad walked over %d control(s)" % [screen, seen.size()])
	if seen.size() < 2 and controls.size() > 1:
		_trouble("%s: the d-pad doesn't move the focus" % screen)


# Tab pages, by the shoulder buttons (LB / RB), if the screen has tabs.
func _tabs_through(screen: String, root: Node) -> void:
	var labels := func(): return _find(root, func(n): return n is Label and n.is_visible_in_tree()).map(func(l): return l.text).hash()
	var before: int = labels.call()
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	await _wait(0.3)
	var after: int = labels.call()
	print("PAD %s: RB changes the page: %s" % [screen, before != after])
	if before != after:
		await _pad(JOY_BUTTON_LEFT_SHOULDER)
		await _wait(0.3)


# B, and the screen's gone (freed, or hidden).
func _back_out(screen: String, node: Node) -> void:
	var ref: WeakRef = weakref(node)
	await _pad(JOY_BUTTON_B)
	await _wait(0.6)
	var left: Node = ref.get_ref()
	var closed: bool = left == null or left.is_queued_for_deletion() or (left is CanvasItem and not left.visible) or (left is CanvasLayer and not left.visible)
	print("PAD %s: B closes it: %s" % [screen, closed])
	if not closed:
		_trouble("%s: B doesn't close it" % screen)


func _visible_buttons(root: Node) -> Array:
	return _find(root, func(n): return n is Control and n.is_visible_in_tree() and n.focus_mode == Control.FOCUS_ALL \
		and (n is BaseButton or n is Range or n is LineEdit or n is ItemList or n is TabBar) and not (n is BaseButton and n.disabled) \
		and not _under_debug(n))


func _under_debug(n: Node) -> bool:
	while n != null:
		if n.get_script() != null and String(n.get_script().resource_path).ends_with("debug_panel.gd"):
			return true
		n = n.get_parent()
	return false


func _scroll_of(n: Node) -> ScrollContainer:
	while n != null:
		if n is ScrollContainer:
			return n
		n = n.get_parent()
	return null


func _in_view(c: Control) -> bool:
	var scroll := _scroll_of(c)
	return scroll.get_global_rect().grow(2.0).encloses(c.get_global_rect())


func _name(c: Node) -> String:
	if c is Button and not c.text.is_empty():
		return c.text.replace("\n", " ").left(30)
	return "%s %s" % [c.get_class(), c.name]


func _names(list: Array) -> String:
	return ", ".join(list.slice(0, 12).map(func(c): return "'%s'" % _name(c))) + (" (+%d)" % (list.size() - 12) if list.size() > 12 else "")


func _trouble(text: String) -> void:
	problems += 1
	print("PAD !! " + text)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout


func _pad(button: JoyButton, hold := 0.08) -> void:
	var e := InputEventJoypadButton.new()
	e.device = 0
	e.button_index = button
	e.pressed = true
	e.pressure = 1.0
	Input.parse_input_event(e)
	await _wait(hold)
	e = e.duplicate()
	e.pressed = false
	e.pressure = 0.0
	Input.parse_input_event(e)
	await _wait(0.15)


func _stick(axis: JoyAxis, value: float, hold: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = 0
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)
	await _wait(hold)
	e = e.duplicate()
	e.axis_value = 0.0
	Input.parse_input_event(e)
	await _wait(0.1)
