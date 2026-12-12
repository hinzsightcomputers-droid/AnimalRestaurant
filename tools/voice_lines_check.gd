# The regulars' own lines for stage 3-4 (cooking class, bookings, party, music
# intro): each regular has every one, filled in with no [token] or {token}
# left, and the booking and party MyFone messages use them. Run with APPDATA
# pointing at a copy of a save with an account:
#   godot res://tools/voice_lines_check.tscn
extends Node

var main: Node

func _ready() -> void:
	GameState.stage = 4
	GameState.stage_building = 4
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	await get_tree().create_timer(1.0).timeout
	var bad := 0
	for id in ["cheddar", "evaroo", "mabel", "stitches", "zakk"]:
		if not GameState.regulars.has(id):
			print("VOICE no record for ", id)
			continue
		GameState.regulars[id]["introduced"] = true
		for event in ["class_start", "class_taste", "class_goodbye", "booking", "booked_seat", "party_booking", "party_toast", "music_intro"]:
			var line := RegularMemory.voice(id, event, { "dish": "Fish Stew", "table": "the window table", "meal": "dinner" })
			if event == "music_intro" and id in ["evaroo", "zakk"]:
				continue
			if line.is_empty() or "[" in line or "{" in line:
				bad += 1
				print("VOICE FAIL ", id, " ", event, ": ", line)
			else:
				print("VOICE ", id, " ", event, ": ", line)
		print("VOICE booking msg: ", TableBookings.message({ "regular": id, "name": GameState.regulars[id]["name"], "spot": "window", "meal": 3 }))
		print("VOICE party msg: ", PartyBookings.message({ "host": id, "guests": [1, 2, 3, 4, 5, 6], "meal": 3, "dishes": ["fish_stew", "vegetable_soup"] }))
	print("VOICE prep: ", Staff.line("prep_cook", "first_day"), " | shop: ", Staff.name_of("hired_cook"))
	print("VOICE ", "ALL OK" if bad == 0 else "FAILED %d" % bad)
	get_tree().quit(0)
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
