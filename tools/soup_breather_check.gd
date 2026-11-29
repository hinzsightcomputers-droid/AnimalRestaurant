extends "res://tools/closeup_steps_check.gd"

# Hearty Vegetable Soup, the two things from Alex's play (2026-11-29):
#   - skinning the onion at the board shows the peeler;
#   - right after the vegetables are pushed into the pot, the butter step can't
#     be set off by E held over, mashed or pressed while it settles in: its
#     meter only starts rising after the breather, and a press in the green then
#     still scores full marks. Also times the board going back before it starts.
# Run (not headless) with APPDATA pointing at a copy of a save with an account
# and SHOTS=<folder>:
#   godot --resolution 1600x900 res://tools/soup_breather_check.tscn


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
	player = Player.find(get_tree(), 0)
	var dishes := {}
	for dish in GameData.dishes:
		dishes[dish["id"]] = dish
	await _onion(dishes)
	await _butter(dishes["vegetable_soup"])
	print("CHECK %d failed" % failed)
	get_tree().quit()


func _station(id: String) -> CookingStation:
	var stations := _find(main, func(n): return n is CookingStation and n.station_id == id)
	var station: CookingStation = stations[0]
	player.global_position = station.global_position + station.global_transform.basis.z * 0.9
	return station


func _onion(dishes: Dictionary) -> void:
	var board: Node = _find(main, func(n): return n is ChoppingBoard)[0]
	player.global_position = board.global_position + board.global_transform.basis.z * 0.9
	await get_tree().create_timer(0.8).timeout
	board._open_closeup(player, Ingredients.new(Order.new(null, dishes["vegetable_soup"])))
	var session: CookSession = board.session
	session.input.scripted = true
	while is_instance_valid(session) and not session.is_finished:
		await get_tree().process_frame
		var step := session.current
		if step is PeelAction and (step as PeelAction).vegetable == "onion":
			await get_tree().create_timer(1.2).timeout
			var peeler: Node3D = (step as PeelAction)._peeler
			_check("the onion is skinned with a peeler you can see (%d parts)" % peeler.get_child_count(), peeler.get_child_count() > 0)
			await _shot("breather_onion_peeler.png")
			break
	while is_instance_valid(session) and not session.is_finished:
		await get_tree().process_frame
	await get_tree().create_timer(2.0).timeout


func _butter(dish: Dictionary) -> void:
	var recipe: CookRecipe = CookRecipe.for_dish(dish)
	var station := _station(dish.get("station", "stove"))
	await get_tree().create_timer(0.6).timeout
	station.reel_cook(player, recipe, dish)
	var session := station.session
	var scrape_ended := -1.0
	var clock := 0.0
	while is_instance_valid(session) and not (session.current is SauteAction):
		await get_tree().process_frame
		clock += get_process_delta_time()
		if session.current is ScrapeAction and (session.current as ScrapeAction)._phase == ScrapeAction.Phase.DONE and scrape_ended < 0.0:
			scrape_ended = clock
	if not is_instance_valid(session):
		_check("got to the butter", false)
		return
	_check("the board's back down before the butter starts (%.2f s after the last piece went in)" % (clock - scrape_ended), scrape_ended >= 0.0 and clock - scrape_ended >= 0.5)
	var saute: SauteAction = session.current
	session.input.scripted = false
	session.input.new_step(session.input.cursor, false, saute.breather_seconds)  # As it starts for a real cook (a reel's skips the breather).
	saute._amount = 0.0
	Input.action_press("p0_interact")  # Still holding from the push...
	var presses := 0
	var t := 0.0
	while t < saute.breather_seconds - 0.05:
		await get_tree().process_frame
		t += get_process_delta_time()
		if int(t / 0.12) % 2 == 1:  # ...then mashing it.
			Input.action_release("p0_interact")
		else:
			Input.action_press("p0_interact")
		if session.input.just_pressed:
			presses += 1
	_check("no press counts in the breather (%d)" % presses, presses == 0)
	_check("the butter's still going", session.current == saute and not saute.done)
	_check("its meter waited (%.2f)" % saute._amount, saute._amount == 0.0)
	await _shot("breather_butter_start.png")
	Input.action_press("p0_interact")  # Held on past the breather: still mustn't count till let go.
	await get_tree().create_timer(0.5).timeout
	_check("a press held on past it doesn't count", session.current == saute and not saute.done)
	Input.action_release("p0_interact")
	var middle := (saute.band.x + saute.band.y) / 2.0
	while is_instance_valid(session) and session.current == saute and saute._amount < middle:
		await get_tree().process_frame
	_check("the meter rose to the green", saute._amount >= middle)
	Input.action_press("p0_interact")
	await get_tree().create_timer(0.15).timeout
	Input.action_release("p0_interact")
	await get_tree().create_timer(0.2).timeout
	_check("a press in the green scores full marks (%.2f)" % saute.quality, saute.done and saute.quality > 0.95)
	session.input.scripted = true
	while is_instance_valid(session) and not session.is_finished:
		await get_tree().process_frame
