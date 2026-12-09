extends "res://tools/room_look_check.gd"

# Picking something up after hours: the chef turns to the camera holding it up,
# a first find (new in the Forage Log) gets the camera in close and sparkles,
# a repeat a quick hold-up without the camera, hands full just the hop. Then
# the chef can move again. Run (not headless) with APPDATA pointing at a copy
# of a save with an account, and SHOTS=<folder> for pictures:
#   godot --resolution 1280x720 res://tools/forage_show_check.tscn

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
	var player: Player = Player.find(get_tree(), 0)
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	GameState.date = GameClock.today()
	day.skip_to(DayCycle.Phase.AFTER_HOURS)
	await get_tree().create_timer(1.0).timeout
	# Something growing at a few spots: reroll until there are three.
	var spots: Array = []
	for salt in 40:
		GameState.forage_today = { "date": Forage.today(), "picked": [], "salt": salt }
		spots = _find(main, func(n): return n is ForageSpot and not Forage.item_at(n.spot_index).is_empty())
		if spots.size() >= 3:
			break
	for spot in spots:
		spot._refresh()
	_check(spots.size() >= 3, "%d spots with something growing" % spots.size())
	if spots.size() < 3:
		_finish()
		return
	# 1. A first find.
	var first: ForageSpot = spots[0]
	var first_id: String = Forage.item_at(first.spot_index)["id"]
	GameState.forage_log.erase(first_id)
	player.global_position = first.global_position + Vector3(0.6, 0.0, 0.0)
	await get_tree().create_timer(0.8).timeout
	var started := Time.get_ticks_msec()
	first._on_interacted(0)
	_check(player.movement_locked, "the chef stops to show it off")
	await first.shown_off
	var held := player.visual.get_children().filter(func(n): return n is Node3D and n.position.is_equal_approx(ForageSpot.HOLD_UP))
	_check(not held.is_empty(), "it's in their hands")
	var facing := Vector2(sin(player.visual.rotation.y), cos(player.visual.rotation.y))
	var toward := Vector2(sin(deg_to_rad(CameraRig.VIEW_YAW)), cos(deg_to_rad(CameraRig.VIEW_YAW)))
	_check(facing.dot(toward) > 0.95, "they face the camera")
	var rig: CameraRig = main.find_children("*", "CameraRig", true, false).front()
	_check(rig.focus_requested, "the camera comes in for a first find")
	_check(not held.is_empty() and held[0].find_children("*", "GPUParticles3D", true, false).size() > 0, "sparkles for a first find")
	await get_tree().create_timer(0.4).timeout
	await _shot("forage_show_new.png")
	while player.movement_locked and Time.get_ticks_msec() - started < 5000:
		await get_tree().process_frame
	var took := (Time.get_ticks_msec() - started) / 1000.0
	_check(not player.movement_locked and took < 2.6, "free to move again after %.1f s" % took)
	_check(GameState.forage_log.has(first_id), "in the Forage Log")
	await get_tree().create_timer(0.6).timeout
	# 2. A repeat: quick, no camera.
	var second: ForageSpot = spots[1]
	var second_id: String = Forage.item_at(second.spot_index)["id"]
	if not GameState.forage_log.has(second_id):
		GameState.forage_log[second_id] = { "found": 1, "first_date": Forage.today(), "first_by": "", "by": {} }
	player.global_position = second.global_position + Vector3(0.6, 0.0, 0.0)
	await get_tree().create_timer(0.8).timeout
	started = Time.get_ticks_msec()
	second._on_interacted(0)
	await second.shown_off
	held = player.visual.get_children().filter(func(n): return n is Node3D and n.position.is_equal_approx(ForageSpot.HOLD_UP))
	_check(not held.is_empty() and held[0].find_children("*", "GPUParticles3D", true, false).is_empty(), "a repeat: held up, no sparkles")
	await _shot("forage_show_repeat.png")
	while player.movement_locked and Time.get_ticks_msec() - started < 5000:
		await get_tree().process_frame
	took = (Time.get_ticks_msec() - started) / 1000.0
	_check(took < 1.4, "a repeat is quick (%.1f s)" % took)
	# 3. Hands full: no show, no stopping.
	var third: ForageSpot = spots[2]
	player.global_position = third.global_position + Vector3(0.6, 0.0, 0.0)
	await get_tree().create_timer(0.8).timeout
	player.held_item = RefCounted.new()  # (Something in their hands.)
	third._on_interacted(0)
	_check(not player.movement_locked, "hands full: it just goes in the basket")
	player.held_item = null
	_finish()


func _finish() -> void:
	print("FORAGESHOW ", "ALL OK" if problems == 0 else "FAILED (%d)" % problems)
	get_tree().quit(0 if problems == 0 else 1)


func _check(passed: bool, what: String) -> void:
	print("FORAGESHOW %s %s" % ["ok  " if passed else "FAIL", what])
	if not passed:
		problems += 1
