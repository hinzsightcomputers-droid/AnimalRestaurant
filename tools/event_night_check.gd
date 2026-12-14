extends Node

# Stage 5's event nights (EventNights, data/event_nights.json): the night's
# bunting and chalkboard sign go up, starting it turns on the hooks (walk-ins
# mostly order its dishes, a bigger cap, bigger tips) and stopping turns them
# off. Pictures in SHOTS: event_room.png, event_sign.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/event_night_check.tscn

var main: Node
var ok := true


func _ready() -> void:
	GameState.stage = 5
	GameState.stage_building = 5
	GameState.stars = maxi(GameState.stars, 5)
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
	var nights := main.find_child("EventNights", true, false) as EventNights
	_check("event nights are there at stage 5", nights != null)
	if nights == null:
		_finish()
		return
	var ready: Array = EventNights.data().get("nights", []).filter(func(n): return EventNights.dishes_of(n).size() >= 2)
	_check("%d themes have enough dishes on the menu" % ready.size(), ready.size() >= 1)
	_check("not on before it starts", not EventNights.on and EventNights.bonus("tip_percent") == 0.0 and EventNights.arrival_bonus() == 0)
	var cap_before := ArrivalPacing.bonus()
	var tips_before := GameState.upgrade_bonus("tip_percent")
	_check("starts on the button", nights.start_now())
	await get_tree().create_timer(1.5).timeout
	_check("on now: %s" % nights.night.get("name", "?"), EventNights.on)
	var dressing := nights.get_node_or_null("Dressing")
	_check("bunting up", dressing != null and dressing.find_children("Bunting*", "", true, false).size() == EventNights.data()["bunting"].size())
	var words := nights.find_child("Words", true, false) as Label3D
	_check("the sign says the night's name", words != null and String(nights.night["name"]) in words.text)
	_check("a bigger cap (+%d)" % (ArrivalPacing.bonus() - cap_before), ArrivalPacing.bonus() - cap_before == int(EventNights.data()["arrival_bonus"]))
	_check("bigger tips (+%.0f%%)" % (GameState.upgrade_bonus("tip_percent") - tips_before), GameState.upgrade_bonus("tip_percent") - tips_before == float(EventNights.data()["tip_percent"]))
	var ids: Array = nights.night["dishes"]
	var featured := 0
	for i in 400:
		if String(GameData.random_dish().get("id", "")) in ids:
			featured += 1
	_check("walk-ins mostly order the night's dishes (%d of 400)" % featured, featured > 400 * float(EventNights.data()["featured_chance"]) * 0.8)
	var sign := nights.find_child("EventSign", true, false) as Node3D
	var camera: Camera3D = null
	for cam in get_tree().root.find_children("*", "Camera3D", true, false):
		if (cam as Camera3D).current:
			camera = cam
	var rig := _find(main, func(n): return n is CameraRig or n is PlayerView or n is ViewManager)
	for mover in rig:
		mover.set_process(false)
		mover.set_physics_process(false)
	camera.look_at_from_position(Vector3(-1.0, 3.4, 4.6), Vector3(-1.5, 1.8, -2.5), Vector3.UP)
	await get_tree().create_timer(0.6).timeout
	await _shot("event_room.png")
	if sign != null:
		camera.cull_mask = camera.cull_mask | (1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
		camera.look_at_from_position(sign.global_position + Vector3(0.6, 1.4, 2.6), sign.global_position + Vector3(0, 0.7, 0), Vector3.UP)
		await get_tree().create_timer(0.6).timeout
		await _shot("event_sign.png")
	nights.stop_now()
	await get_tree().create_timer(1.5).timeout
	_check("off again", not EventNights.on and ArrivalPacing.bonus() == cap_before and GameState.upgrade_bonus("tip_percent") == tips_before)
	featured = 0
	for i in 400:
		if String(GameData.random_dish().get("id", "")) in ids:
			featured += 1
	var usual := float(GameData.meal_menu().filter(func(d): return d["id"] in ids).size()) / maxf(GameData.meal_menu().size(), 1.0)
	_check("orders back to usual (%d of 400, about %.0f by the menu)" % [featured, usual * 400], absf(featured - usual * 400) < 60)
	_finish()


func _check(what: String, good: bool) -> bool:
	print("EVENT %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
	return good


func _finish() -> void:
	print("EVENT ", "ALL OK" if ok else "FAILED")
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
