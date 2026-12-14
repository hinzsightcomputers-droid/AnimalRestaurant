extends Node

# Stage 5's famous guest each season (FamousGuests, data/famous_guests.json):
# the Wall of Fame is up; this season's guest walks in with their own name and
# species and orders something they love; served really well they leave a big
# tip, their line, a guest book entry and a signed photo on the wall; then
# they don't come again this season. A second, unserved visit is a "missed"
# line with no photo. Pictures in SHOTS: famous_guest.png, wall_of_fame.png.
# Run (not headless) with APPDATA pointing at a copy of a save with an account:
#   APPDATA=<copy> SHOTS=<folder> godot --resolution 1600x900 res://tools/famous_check.tscn

var main: Node
var ok := true


func _ready() -> void:
	GameState.stage = 5
	GameState.stage_building = 5
	GameState.stars = maxi(GameState.stars, 5)
	GameState.famous_visits = []
	GameState.guest_book = []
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
	var customers := day.customer_manager
	customers.send_everyone_home()
	customers.accepting_customers = false
	await get_tree().create_timer(1.0).timeout
	var famous := main.find_child("FamousGuests", true, false) as FamousGuests
	_check("famous guests at stage 5, with the Wall of Fame", famous != null and famous.find_child("WallOfFame", true, false) != null)
	if famous == null:
		_finish()
		return
	var season_guest := FamousGuests.season_guest()
	_check("a guest for %s: %s" % [GameClock.season(), season_guest.get("name", "?")], not season_guest.is_empty())
	_check("all four seasons have one", ["spring", "summer", "autumn", "winter"].all(func(s): return FamousGuests.data()["guests"].has(s)))
	_check("each guest's species has a model", FamousGuests.data()["guests"].values().all(func(g): return not GameData.get_species(g["species"]).get("models", []).is_empty()))
	_check("winter spans the new year", FamousGuests.season_key("2027-01-15") == FamousGuests.season_key("2026-12-20") or GameClock.season("2027-01-15") != "winter")
	var money := GameState.money
	famous.guest_now()
	await get_tree().create_timer(2.0).timeout
	var guest: Customer = customers.get_children().filter(func(c): return c is Customer and c.visitor.has("famous")).front() if customers.get_children().any(func(c): return c is Customer and c.visitor.has("famous")) else null
	_check("they walked in", guest != null)
	if guest == null:
		_finish()
		return
	var record: Dictionary = famous.guest
	_check("as %s the %s" % [guest.display_name, guest.species.get("name", "?")], guest.display_name == record["name"] and guest.species.get("id", "") == record["species"])
	var loves_on := GameData.meal_menu().filter(func(d): return d["id"] in record["loves"])
	_check("ordering something they love (%s)" % guest.dish.get("name", "?"), loves_on.is_empty() or guest.dish.get("id", "") in record["loves"])
	var camera := _camera()
	var rig := _find(main, func(n): return n is CameraRig or n is PlayerView or n is ViewManager)
	for mover in rig:
		mover.set_process(false)
		mover.set_physics_process(false)
	await get_tree().create_timer(4.0).timeout
	camera.look_at_from_position(guest.global_position + Vector3(-1.6, 1.8, -2.0), guest.global_position + Vector3(0, 0.8, 0), Vector3.UP)
	await get_tree().create_timer(0.5).timeout
	await _shot("famous_guest.png")
	guest.serve(0.95)
	await get_tree().create_timer(1.0).timeout
	guest._set_state(Customer.State.LEAVING)
	await get_tree().create_timer(1.5).timeout
	_check("a visit this season, loved", GameState.famous_visits.size() == 1 and float(GameState.famous_visits[0]["quality"]) >= 0.8)
	_check("a big tip ($%d)" % (GameState.money - money), GameState.money - money == int(FamousGuests.data()["tip"]))
	_check("in the guest book with their line", GameState.guest_book.size() == 1 and GameState.guest_book[0]["line"] == record["loved"])
	var wall := famous.find_child("WallOfFame", true, false) as Node3D
	_check("a signed photo on the Wall of Fame", wall.get_children().filter(func(c): return String(c.name).begins_with("Frame")).size() == 1)
	_check("not again this season", FamousGuests.came_this_season() and not FamousGuests.is_visiting_day())
	camera.look_at_from_position(wall.global_position + wall.global_basis.z * 1.8 + Vector3(0, 0.2, 0), wall.global_position, Vector3.UP)
	await get_tree().create_timer(0.5).timeout
	await _shot("wall_of_fame.png")
	# Again, never served: a "missed" line, no new photo.
	famous.guest_now()
	await get_tree().create_timer(2.0).timeout
	var again: Customer = customers.get_children().filter(func(c): return c is Customer and c.visitor.has("famous") and c.state != Customer.State.LEAVING and c.state != Customer.State.GONE).back()
	for i in 30:  # In line first (leaving while still walking in gets undone when they reach it).
		if again.state != Customer.State.ARRIVING:
			break
		await get_tree().create_timer(0.5).timeout
	again._set_state(Customer.State.LEAVING)
	await get_tree().create_timer(1.5).timeout
	_check("missed: their missed line", GameState.guest_book.size() == 2 and GameState.guest_book[1]["line"] == record["missed"])
	_check("and no new photo", wall.get_children().filter(func(c): return String(c.name).begins_with("Frame")).size() == 1)
	_finish()


func _camera() -> Camera3D:  # The last current one: the view on screen.
	var found: Camera3D = null
	for cam in get_tree().root.find_children("*", "Camera3D", true, false):
		if (cam as Camera3D).current:
			found = cam
	return found


func _check(what: String, good: bool) -> bool:
	print("FAMOUS %s %s" % ["ok  " if good else "FAIL", what])
	ok = ok and good
	return good


func _finish() -> void:
	print("FAMOUS ", "ALL OK" if ok else "FAILED")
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
