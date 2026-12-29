extends Node

# Stage 5's TV cooking show (TvShow, data/tv_show.json): the crew's set goes
# up, "Go on air" puts the episode's ticket in your pocket with an ON AIR
# banner counting down; presenting a good plate pays the sponsor money and
# books tomorrow's buzz (more customers at once); it's once a show day; a
# second show where time runs out pays less. Pictures in SHOTS: tv_set.png, tv_on_air.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/tv_check.tscn

var main: Node
var ok := true


func _ready() -> void:
	GameState.stage = 5
	GameState.makeover = "lodge"  # (Unpicked, the picker opens and holds the chef.)
	GameState.stage_building = 5
	GameState.stars = maxi(GameState.stars, 5)
	GameState.tv_show = {}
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
	var day := main.find_child("DayManager", true, false) as DayManager
	day.customer_manager.send_everyone_home()
	day.customer_manager.accepting_customers = false
	var player := Player.find(get_tree(), 0)
	var show := main.find_child("TvShow", true, false) as TvShow
	_check("stage 5 has the TV show", show != null)
	if show == null:
		_finish()
		return
	_check("viewers grow with a better plate", TvShow.viewers_for(0.9, 60) > TvShow.viewers_for(0.4, 60))
	_check("and with time to spare", TvShow.viewers_for(0.8, 90) > TvShow.viewers_for(0.8, 10))
	show.show_now()
	await get_tree().create_timer(1.5).timeout
	_check("the crew set up for %s" % show.dish.get("name", "?"), show._set != null and show.interactable.enabled)
	player.set_held_item(null)
	player.tickets.clear()
	player.global_position = show.interactable.global_position
	player.reset_physics_interpolation()
	var camera := _camera()
	for mover in _find(main, func(n): return n is CameraRig or n is PlayerView or n is ViewManager):
		mover.set_process(false)
		mover.set_physics_process(false)
	camera.look_at_from_position(show._set.global_position + Vector3(2.4, 2.4, 2.6), show._set.global_position + Vector3(-0.6, 1.0, -1.2), Vector3.UP)
	await get_tree().create_timer(0.8).timeout
	await _shot("tv_set.png")
	_check("it says '%s'" % show._prompt_for(0), show._prompt_for(0) == TvShow.text("prompt_start"))
	show._on_interacted(0)
	await get_tree().create_timer(1.0).timeout
	for i in 12:
		if not show._busy:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.4).timeout
	_check("on air: the ticket's in the pocket", show.order != null and show.order in player.tickets)
	_check("its ticket says '%s'" % (show.order.for_name() if show.order != null else ""), show.order != null and show.order.for_name() == TvShow.text("order_name"))
	_check("the ON AIR banner is up", show._banner != null and show._banner_label.text.contains("ON AIR"))
	var left := show.time_left
	await get_tree().create_timer(1.5).timeout
	_check("the clock runs (%.1f -> %.1f)" % [left, show.time_left], show.time_left < left)
	await _shot("tv_on_air.png")
	player.tickets.clear()
	var money := GameState.money
	player.set_held_item(CookedDish.new(show.order, 0.95))
	_check("with the plate it says '%s'" % show._prompt_for(0), show._prompt_for(0).begins_with("Present"))
	show._on_interacted(0)
	await get_tree().create_timer(0.5).timeout
	var watched := int(GameState.tv_show.get("viewers", 0))
	_check("%d watched; the sponsor paid $%d" % [watched, GameState.money - money], watched > 0 and GameState.money - money == int(watched / 100.0 * float(TvShow.data()["pay_per_100"])))
	_check("the banner's gone", show._banner == null)
	_check("done for today", TvShow.done_today())
	_check("tomorrow's buzz booked (+%d)" % int(GameState.tv_show.get("buzz", 0)), int(GameState.tv_show.get("buzz_day", -1)) == GameState.day_number + 1 and int(GameState.tv_show.get("buzz", 0)) > 0)
	var cap := ArrivalPacing.bonus()
	GameState.day_number += 1
	_check("tomorrow: more customers at once (+%d)" % (ArrivalPacing.bonus() - cap), ArrivalPacing.bonus() - cap == int(GameState.tv_show["buzz"]))
	GameState.day_number -= 1
	await get_tree().create_timer(3.5).timeout
	_check("the crew packs up", show._set == null and not show.interactable.enabled)
	# Again, and let the clock run out.
	show.show_now()
	await get_tree().create_timer(1.5).timeout
	show._on_interacted(0)
	await get_tree().create_timer(1.0).timeout
	for i in 12:
		if not show._busy:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.4).timeout
	money = GameState.money
	show.time_left = 0.2
	await get_tree().create_timer(1.0).timeout
	_check("time's up: the ticket's gone", show.order == null and not player.tickets.any(func(t): return t.caller.get("kind", "") == "tv"))
	_check("fewer watched (%d), paid less" % int(GameState.tv_show.get("viewers", 0)), int(GameState.tv_show.get("viewers", 0)) < watched and GameState.money - money < int(watched / 100.0 * float(TvShow.data()["pay_per_100"])))
	_finish()


func _camera() -> Camera3D:
	var found: Camera3D = null
	for cam in get_tree().root.find_children("*", "Camera3D", true, false):
		if (cam as Camera3D).current:
			found = cam
	return found


func _check(what: String, good: bool) -> bool:
	print("TV    %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
	return good


func _finish() -> void:
	print("TV    ", "ALL OK" if ok else "FAILED")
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
