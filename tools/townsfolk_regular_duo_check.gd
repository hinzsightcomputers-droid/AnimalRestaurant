extends Node

# Semi-regulars' duos with a regular friend (TownsfolkFriends): Cody (or Yaniv)
# eating while Zakk sits in the room plays a duo with both speaking, once a day.
#   godot --path . res://tools/townsfolk_regular_duo_check.tscn

var main: Node
var failures := 0
var said: Array[String] = []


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
	var manager: Node = get_tree().get_first_node_in_group("customer_manager")
	if manager == null:
		manager = _find(get_tree().root, func(n): return n.has_method("pair_walks_in"))[0]
	_check("Cody's duo friends include Zakk", "zakk" in TownsfolkFriends.duo_friends("cody"))
	_check("Rush's include Evaroo", "evaroo" in TownsfolkFriends.duo_friends("rush"))
	var duo := TownsfolkFriends.duo("cody", ["zakk"])
	_check("a duo with Zakk (%s)" % duo.get("friend", ""), duo.get("friend", "") == "zakk")

	manager._spawn({ "index": -1, "regular": {}, "townsfolk": GameData.get_townsfolk("cody") }, false)
	manager._spawn({ "index": -1, "regular": GameState.regulars["zakk"] }, false)
	await get_tree().create_timer(0.5).timeout
	var cody: Customer = null
	var zakk: Customer = null
	for child in manager.get_children():
		if child is Customer and child.townsfolk_id == "cody":
			cody = child
		elif child is Customer and child.regular_id == "zakk":
			zakk = child
	_check("both in", cody != null and zakk != null)
	if cody == null or zakk == null:
		_done()
		return
	cody.state = Customer.State.EATING
	zakk.state = Customer.State.EATING
	_check("Zakk found as Cody's friend in", manager._friends_in(cody).has("zakk"))
	player.global_position = cody.global_position + Vector3(0.8, 0, 0)
	manager._townsfolk_eating_chat(player, cody)
	await _talk_through(20.0, func(): return not cody.talking)
	var zakk_said := said.any(func(l): return l.begins_with("Zakk"))
	var cody_said := said.any(func(l): return l.begins_with("Cody"))
	_check("Zakk spoke in it", zakk_said)
	_check("Cody spoke in it", cody_said)
	_check("no more duos today", TownsfolkFriends.duo("cody", ["zakk"]).is_empty())
	_check("Cody has met Zakk now", "zakk" in TownsfolkTalk._state("cody").get("friends_met", []))
	_done()


func _done() -> void:
	print("FRIEND %s (%d failed)" % ["ok" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)


func _talk_through(seconds: float, finished: Callable) -> void:
	var left := seconds
	var talked := false
	while left > 0.0:
		await get_tree().create_timer(0.1).timeout
		left -= 0.1
		var boxes := get_tree().get_nodes_in_group(ConversationBox.GROUP).filter(func(b): return not b.is_queued_for_deletion())
		if boxes.is_empty():
			if talked and finished.call():
				return
			continue
		talked = true
		var box: ConversationBox = boxes[0]
		if box.is_typing():
			continue
		var line := "%s: %s" % [box._speaker.text, box._plain]
		said.append(line)
		print("FRIEND     said ", line)
		if box.is_choosing():
			box.pick()
		else:
			box.move_on()


func _check(what: String, ok: bool) -> void:
	print("FRIEND   %s %s" % ["ok  " if ok else "FAIL", what])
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
