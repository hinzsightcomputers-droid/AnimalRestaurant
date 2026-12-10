extends "res://tools/room_look_check.gd"

# The Moober Treats badge keeps off an open dialogue box (it used to sit on top
# of a customer's words): with an app order waiting, the badge's rect and the
# box's don't overlap, alone and in 2-player split screen (P2=1). Pictures with SHOTS:
#   godot --resolution 1600x900 res://tools/moober_badge_check.tscn

var problems := 0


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
	GameState.phone_unlocked = true
	GameState.app_orders.append({ "kind": "townsfolk", "id": "amy" })
	var moober: MooberOrders = _find(main, func(n): return n is MooberOrders)[0]
	await get_tree().create_timer(0.5).timeout
	var before: Rect2 = moober._badge.get_global_rect()
	var managers := get_tree().root.find_children("*", "ViewManager", true, false)
	var box := ConversationBox.open(ConversationBox.parent_for(managers[0], 0, main), 0, "")
	box.ask("Amy", "This is a long line from a customer at the table, to see the badge stays clear of the box. It goes on a bit so it wraps.", ["Sounds great!", "Hmm, maybe the soup?", "Tell me more about the specials", "Not today"])
	for i in 100:  # Till the choices show (the box is tallest then).
		if box.is_choosing():
			break
		await get_tree().create_timer(0.1).timeout
	await get_tree().create_timer(0.3).timeout
	await _shot("moober_badge_talk.png")
	var badge: Rect2 = moober._badge.get_screen_transform() * Rect2(Vector2.ZERO, moober._badge.size)
	var talk: Rect2 = box._panel.get_screen_transform() * Rect2(Vector2.ZERO, box._panel.size)
	_check(moober._badge.visible, "the badge still shows (%s, was %s)" % [badge, before])
	_check(not badge.intersects(talk), "clear of the box (badge %s, box %s)" % [badge, talk])
	box.close()
	await get_tree().create_timer(0.5).timeout
	_check(moober._badge.get_global_rect().position.is_equal_approx(before.position), "back where it was after")
	GameState.app_orders.clear()
	print("BADGE ", "ALL OK" if problems == 0 else "FAILED (%d)" % problems)
	get_tree().quit(0 if problems == 0 else 1)


func _check(passed: bool, what: String) -> void:
	print("BADGE %s %s" % ["ok  " if passed else "FAIL", what])
	if not passed:
		problems += 1
