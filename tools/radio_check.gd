extends Node

# The radio (Radio): out in the restaurant, a chef with free hands switches its
# station; it plays through Music (and wins over the hour's song), a regular's
# song comes on air after their big moment, off is quiet, the save keeps the
# station, and Evaroo's radio lines only fit while it's on.
# Run with APPDATA pointing at a copy of a save with an account:
#   godot --path . res://tools/radio_check.tscn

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
	_check("a chef", player != null)
	var room: DecorRoom = get_tree().get_first_node_in_group(DecorRoom.GROUP)
	GameState.decor_placed = GameState.decor_placed.filter(func(p): return p["id"] != "cafe_radio_table")
	GameState.radio_station = ""
	room.refresh()
	var evaroo: Dictionary = GameState.regulars["evaroo"]
	RegularMemory.set_relationship(evaroo, 30)
	_check("no radio: not on", not Radio.placed() and not Radio.is_on())
	_check("no radio: Evaroo's radio lines don't fit", _radio_lines_fit(evaroo) == 0)
	var hour_song := Music.current_path()
	_check("the hour's song playing (%s)" % hour_song.get_file(), hour_song.contains("hour_themes"))

	GameState.decor_placed.append({ "id": "cafe_radio_table", "x": 1.0, "z": 1.0, "turn": 0, "spot": -1 })
	room.refresh()
	_check("a radio out", Radio.placed() and Radio.is_on())
	_check("Evaroo's radio lines fit now (%d)" % _radio_lines_fit(evaroo), _radio_lines_fit(evaroo) > 0)
	var dial: Interactable = room.find_child("RadioDial", true, false)
	_check("it has a dial", dial != null)
	if dial == null:
		_done()
		return
	player.set_held_item(null)
	_check("free hands: %s" % dial.prompt_for(0), dial.prompt_for(0) == "Radio: Dinner Time FM")
	player.set_held_item(Receipt.new(1))
	_check("hands full: no prompt", dial.prompt_for(0) == "")
	player.set_held_item(null)
	GameState.regulars["cheddar"]["big_moment_done"] = false
	GameState.regulars["stitches"]["big_moment_done"] = false
	GameState.regulars["mabel"]["big_moment_done"] = false
	_check("no regular's song yet (%s)" % [Radio.stations().map(func(s): return s["id"])], Radio.stations().size() == 3)
	dial.interact(0)
	await get_tree().create_timer(0.5).timeout
	_check("on the main theme (%s)" % Music.current_path().get_file(), GameState.radio_station == "main_theme" and Music.current_path() == Music.MAIN_THEME)
	Music.play_hour_themes()  # The day starting a meal, a scene ending...
	await get_tree().create_timer(0.3).timeout
	_check("still the radio's song after", Music.current_path() == Music.MAIN_THEME)
	_check("saved", GameState.to_save_data().get("radio_station", "") == "main_theme")
	GameState.regulars["mabel"]["big_moment_done"] = true
	dial.interact(0)
	await get_tree().create_timer(0.5).timeout
	_check("Storm Soup after Mabel's big moment (%s)" % GameState.radio_station, GameState.radio_station == "storm_soup" and Music.current_path().contains("Storm Soup"))
	dial.interact(0)
	await get_tree().create_timer(1.5).timeout
	_check("off: quiet", GameState.radio_station == "off" and not Music.is_playing())
	_check("off: Evaroo's lines don't fit", _radio_lines_fit(evaroo) == 0)
	Music.play_hour_themes()
	await get_tree().create_timer(0.3).timeout
	_check("off stays off", not Music.is_playing())
	dial.interact(0)
	await get_tree().create_timer(0.5).timeout
	_check("round to the hour's song", GameState.radio_station == "hours" and Music.current_path().contains("hour_themes"))
	GameState.decor_placed = GameState.decor_placed.filter(func(p): return p["id"] != "cafe_radio_table")
	GameState.radio_station = "main_theme"
	room.refresh()
	await get_tree().create_timer(0.5).timeout
	_check("packed away: the hour's song again", Music.current_path().contains("hour_themes"))
	_done()


func _radio_lines_fit(record: Dictionary) -> int:
	var context := RegularMemory.dialogue_context(record, Accounts.id_of(0))
	return GameData.dialogue.filter(func(l): return l.get("conditions", {}).get("unlocked", "") == "radio" and DialoguePicker.conditions_met(l["conditions"], context)).size()


func _done() -> void:
	print("RADIO %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _check(what: String, ok: bool) -> void:
	print("RADIO  %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		failures += 1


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
