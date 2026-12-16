extends "res://tools/closeup_steps_check.gd"

# The birthday cake (BirthdayCakes, 2026-12-15): a cake for Mabel cooked at the
# oven, every step playing itself (batter, bake, ice, pipe "MABEL", candle),
# with a picture of each; then the ticket and hand-over rules: offered on her
# birthday only, once a year, friendship by quality. Run (not headless) with
# APPDATA pointing at a copy of a save with an account, and SHOTS=<folder>:
#   godot --resolution 1280x720 res://tools/cake_check.tscn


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
	await _cook()
	_rules()
	print("CHECK %d failed" % failed)
	get_tree().quit()


func _cook() -> void:
	var dish := BirthdayCakes.dish()
	_check("the cake's recipe loads", CookRecipe.for_dish(dish) != null)
	var station: CookingStation = _find(main, func(n): return n is CookingStation and n.station_id == "oven")[0]
	_check("it's made at the oven", station.makes(dish))
	player.global_position = station.global_position + station.global_transform.basis.z * 0.9
	await get_tree().create_timer(0.6).timeout
	station.reel_cook(player, CookRecipe.for_dish(dish), dish)
	var session := station.session
	session.ingredients.order.caller["pipe_name"] = "Mabel"
	var shot := 0
	var seen := []
	while is_instance_valid(session) and not session.is_finished:
		if session.current != null and not session.current in seen:
			seen.append(session.current)
			await get_tree().create_timer(1.5).timeout
			if is_instance_valid(session) and session.current != null:
				shot += 1
				await _shot("cake_%d_%s.png" % [shot, session.current.title.to_snake_case()])
		await get_tree().process_frame
		if is_instance_valid(session) and session.current is PipeAction and (session.current as PipeAction)._stroke == 3 and not "pipe_mid" in seen:
			seen.append("pipe_mid")
			await _shot("cake_pipe_mid.png")
	_check("all five steps ran (%d)" % (seen.size() - (1 if "pipe_mid" in seen else 0)), seen.size() >= 5)
	if is_instance_valid(session):
		var pipe := session.step_of(PipeAction) as PipeAction
		_check("piped MABEL (%s, %d strokes)" % [pipe._name if pipe != null else "?", pipe._strokes.size() if pipe != null else 0], pipe != null and pipe._name == "MABEL")
		await _shot("cake_done.png")
		print("CAKE quality %.2f" % session.quality)
		for step in session.steps:
			print("CAKE step %s: %.2f" % [step.title, step.quality])
		_check("it came out (%.2f)" % session.quality, session.quality > 0.3)
		var look := session.snapshot("Tray")
		_check("the carried cake shows the cake, icing, name and candle (%d parts)" % look.size(), look.size() > 40)


func _rules() -> void:
	var record: Dictionary = GameState.regulars.get("mabel", {})
	if record.is_empty():
		_check("Mabel's record is there", false)
		return
	var was_birthday: String = record.get("birthday", "")
	var was_year = record.get("cake_year", null)
	var was_points: int = int(record.get("relationship", 0))
	record.erase("cake_year")
	record["birthday"] = "01-01" if GameClock.calendar_date().substr(5) != "01-01" else "01-02"
	_check("not her birthday: no cake", not BirthdayCakes.is_birthday(record))
	record["birthday"] = GameClock.calendar_date().substr(5)
	_check("her birthday", BirthdayCakes.is_birthday(record) and not BirthdayCakes.had_cake(record))
	var points := BirthdayCakes.given(record, 1.0)
	_check("a perfect cake: %d friendship" % points, points == int(BirthdayCakes.data()["max_friendship"]))
	_check("had her cake this year", BirthdayCakes.had_cake(record))
	_check("a wobbly cake earns less (%d)" % BirthdayCakes.points_for(0.2), BirthdayCakes.points_for(0.2) < points)
	record["birthday"] = was_birthday
	record["relationship"] = was_points
	if was_year == null:
		record.erase("cake_year")
	else:
		record["cake_year"] = was_year
