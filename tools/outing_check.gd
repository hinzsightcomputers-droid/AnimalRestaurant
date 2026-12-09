extends "res://tools/room_look_check.gd"

# Regulars out and about after hours (Outing, data/outings.json): with both
# outings on and the hour right, Zakk is fishing by the pond and Mabel walking,
# Mabel's door goes unanswered, talking to Zakk adds friendship once a day,
# a chef's catch beside him gets a word from him (and the "together"
# friendship), walking with Mabel keeps the chef beside her to the far end of
# her walk, then frees them, and out of their hours they're gone. Pictures with
# SHOTS=<folder>. Run (not headless) with APPDATA pointing at a copy of a save
# with an account:
#   godot --resolution 1600x900 res://tools/outing_check.tscn

var problems := 0
var heard: Array[String] = []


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
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	GameState.date = GameClock.today()
	day.skip_to(DayCycle.Phase.AFTER_HOURS)
	GameState.debug_hour_block = "evening"
	GameState.debug_outings = { "zakk_fishing": true, "mabel_walk": true }
	for id in ["zakk", "mabel"]:
		var record: Dictionary = GameState.regulars.get(id, {})
		_check(not record.is_empty(), "%s is a regular in this save" % id)
		for i in 200:
			if record.is_empty() or RegularMemory.stage_of(record) >= 2:
				break
			RegularMemory.change_relationship(record, 1)
	if not "mabel_house" in GameState.unlocks:
		GameState.unlocks.append("mabel_house")
	GameState.house_day = {}
	await get_tree().create_timer(1.5).timeout
	var town: Town = _find(main, func(n): return n is Town)[0]
	var zakk: Outing = town.outings.filter(func(o): return o.regular_id == "zakk").front()
	var mabel: Outing = town.outings.filter(func(o): return o.regular_id == "mabel").front()
	zakk.said.connect(func(e): heard.append(e))
	mabel.said.connect(func(e): heard.append(e))
	_check(zakk.is_shown() and mabel.is_shown(), "both out: Zakk fishing, Mabel walking")
	_check(town.house_of("mabel").door_state() == House.Door.OUT, "Mabel's door goes unanswered while she's out")

	# Zakk: talk, chat, goodbye.
	player.global_position = zakk.figure.global_position + Vector3(0.0, 0.0, 1.0).rotated(Vector3.UP, zakk.figure.rotation.y) * -1.0 + Vector3(1.0, 0.0, 0.0)
	await get_tree().create_timer(0.6).timeout
	await _shot("outing_zakk.png")
	_check(not zakk._prompt(0).is_empty(), "a chef by him gets \"%s\"" % zakk._prompt(0))
	var zakk_record: Dictionary = GameState.regulars["zakk"]
	var before := int(zakk_record.get("relationship", 0))
	zakk._on_talk(0)
	await _answer(0)  # Chat.
	await _answer(1)  # Say goodbye.
	await _answer(-1)  # Their farewell.
	await get_tree().create_timer(0.5).timeout
	_check(heard.slice(0, 3) == ["outing_greeting", "outing_chat", "outing_farewell"], "greeting, chat, farewell: %s" % [heard])
	_check(int(zakk_record.get("relationship", 0)) == before + 1, "talking added friendship (%d -> %d)" % [before, int(zakk_record.get("relationship", 0))])
	_check(not player.movement_locked, "the chef's free after")
	zakk._on_talk(0)
	await _answer(1)
	await _answer(-1)
	await get_tree().create_timer(0.3).timeout
	_check(int(zakk_record.get("relationship", 0)) == before + 1, "talking again today adds no more")

	# A catch beside him.
	heard.clear()
	var fish_id: String = GameData.fish[0]["id"]
	var entry: Dictionary = GameState.fish_log.get_or_add(fish_id, { "caught": 0, "biggest_cm": 0, "biggest_by": "", "first_date": GameClock.today(), "first_by": "", "by": {} })
	entry["caught"] = int(entry["caught"]) + 1
	GameEvents.done("fish", 0)
	await get_tree().create_timer(0.3).timeout
	_check(heard == ["outing_catch"], "a catch beside him gets a word: %s" % [heard])
	await _answer(-1)
	await get_tree().create_timer(0.3).timeout
	_check(int(zakk_record.get("relationship", 0)) == before + 2, "and the friendship for doing something together")

	# Mabel: walk together.
	heard.clear()
	var mabel_record: Dictionary = GameState.regulars["mabel"]
	var mabel_before := int(mabel_record.get("relationship", 0))
	player.global_position = mabel.figure.global_position + Vector3(1.0, 0.0, 0.0)
	await get_tree().create_timer(0.5).timeout
	mabel._on_talk(0)
	await _answer(1)  # Walk together.
	await _answer(-1)  # Off we go.
	await get_tree().create_timer(0.3).timeout
	_check(mabel.is_walking_with(player), "walking with Mabel")
	Engine.time_scale = 3.0
	var farthest := 0.0
	var started := Time.get_ticks_msec()
	var shot_taken := false
	while mabel.is_walking_with(player) and not "outing_walk_end" in heard and Time.get_ticks_msec() - started < 40000:
		await get_tree().physics_frame
		var off := Vector2(player.global_position.x - mabel.figure.global_position.x, player.global_position.z - mabel.figure.global_position.z).length()
		if off > farthest:
			farthest = off
			print("OUTING   %.2f m off at %.1f s: chef %s, Mabel %s" % [off, (Time.get_ticks_msec() - started) / 1000.0, player.global_position, mabel.figure.global_position])
		if not shot_taken and Time.get_ticks_msec() - started > 4000:
			shot_taken = true
			Engine.time_scale = 1.0
			await _shot("outing_mabel_walk.png")
			Engine.time_scale = 3.0
		for box in get_tree().root.find_children("*", "ConversationBox", true, false):
			if (box as ConversationBox).is_waiting() and not "outing_walk_end" in heard:
				(box as ConversationBox).continued.emit()  # (Lines along the way.)
	Engine.time_scale = 1.0
	_check("outing_walk_end" in heard, "she says something at the far end")
	_check(farthest < 2.0, "the chef kept beside her all the way (at most %.2f m off)" % farthest)
	await _answer(-1)
	await get_tree().create_timer(0.5).timeout
	_check(not mabel.is_walking_with(player) and not player.movement_locked, "then the chef's free")
	_check(int(mabel_record.get("relationship", 0)) == mabel_before + 2, "talking and walking added friendship (%d -> %d)" % [mabel_before, int(mabel_record.get("relationship", 0))])

	# Out of their hours, and on a day they stay in.
	GameState.debug_hour_block = "midday"
	await get_tree().create_timer(1.5).timeout
	_check(not zakk.is_shown() and mabel.is_shown(), "at midday Zakk's gone home, Mabel's still out")
	GameState.debug_outings = { "zakk_fishing": false, "mabel_walk": false }
	await get_tree().create_timer(1.5).timeout
	_check(not mabel.is_shown(), "on a day she stays in, she isn't out")
	_check(town.house_of("mabel").door_state() != House.Door.OUT, "and her door's answered again")
	GameState.debug_outings = {}
	GameState.debug_hour_block = ""
	print("OUTING ", "ALL OK" if problems == 0 else "FAILED (%d)" % problems)
	get_tree().quit(0 if problems == 0 else 1)


# Answers the open conversation box: picks `choice`, or (-1) carries on past what's said.
func _answer(choice: int) -> void:
	for i in 200:
		for box in get_tree().root.find_children("*", "ConversationBox", true, false):
			var conversation := box as ConversationBox
			if choice >= 0 and conversation.is_choosing():
				conversation.chosen.emit(choice)
				await get_tree().process_frame
				return
			if choice < 0 and conversation.is_waiting():
				conversation.continued.emit()
				await get_tree().process_frame
				return
		await get_tree().create_timer(0.05).timeout
	_check(false, "a conversation box to answer (%d)" % choice)


func _check(passed: bool, what: String) -> void:
	print("OUTING %s %s" % ["ok  " if passed else "FAIL", what])
	if not passed:
		problems += 1
