extends Node

# The Guide with every stove busy (co-op, w-p4-cant-reach): a chef holding a
# stove dish's ingredients is told to wait by one ("cook_wait"), not sent to
# cook at a stove that won't take it; with a stove free it's "cook" again.
#   APPDATA=<copy> godot --resolution 1280x720 res://tools/guide_wait_check.tscn

var main: Node
var ok := true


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
	await get_tree().create_timer(1.0).timeout
	var player := Player.find(get_tree(), 0)
	var guide := _find(get_tree().root, func(n): return n is Guide)[0] as Guide
	var plain := GameData.dishes.filter(func(d): return CookingStation.station_of(d) == "stove" and not Ingredients.new(Order.new(null, d, {})).needs_chopping())
	var held := Ingredients.new(Order.new(null, plain[0], {}))
	player.set_held_item(held)
	await get_tree().physics_frame
	var step := guide.next_step(player, {})
	_check("a stove free: '%s' (%s)" % [step.get("hint", ""), step.get("key", "")], step.get("key", "") == "cook")
	var stoves := _find(get_tree().root, func(n): return n is CookingStation and n.station_id == "stove" and n.is_inside_tree())
	var busy := CookSession.new()
	for stove in stoves:
		stove.session = busy
	step = guide.next_step(player, {})
	_check("all %d stoves busy: '%s' (%s)" % [stoves.size(), step.get("hint", ""), step.get("key", "")], step.get("key", "") == "cook_wait" and step.get("target") != null)
	stoves[0].session = null
	step = guide.next_step(player, {})
	_check("one frees up: '%s' and it points there" % step.get("hint", ""), step.get("key", "") == "cook" and step.get("target") == stoves[0].interactable)
	for stove in stoves:
		stove.session = null
	busy.free()
	print("WAIT %s" % ("ALL OK" if ok else "SOME FAILED"))
	get_tree().quit(0 if ok else 1)


func _check(what: String, passed: bool) -> void:
	print("WAIT %s %s" % ["ok  " if passed else "FAIL", what])
	ok = ok and passed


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
