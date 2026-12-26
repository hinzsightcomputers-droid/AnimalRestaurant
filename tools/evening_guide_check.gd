extends "res://tools/room_look_check.gd"

# The Guide's first-evening walk-through: after hours, a chef who has served
# but hasn't been shown round is pointed at the shop, then a fishing spot (out
# the back door: the route should go through the building, not the wall),
# then something growing outside, and gets the "first evening" box at the end.
# Each step is done for real: the shop page opened on the summary screen, a
# scripted cast at the pond, a forage pick. Also times the walking grid, now
# that it covers the back garden. Run (not headless) with APPDATA pointing at a
# copy of a save with an account, and SHOTS=<folder> for pictures:
#   godot --resolution 1280x720 res://tools/evening_guide_check.tscn

const SUMMARY_SCRIPT := preload("res://scripts/ui/summary_screen.gd")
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
	var account := Accounts.id_of(0)
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	var guide: Guide = _find(main, func(n): return n is Guide)[0]
	GameState.date = GameClock.today()  # (Test saves can be dated ahead: no new day waiting.)
	GameState.mark_guided(account)
	GameState.evening_learned = {}
	day.skip_to(DayCycle.Phase.AFTER_HOURS)
	await get_tree().create_timer(1.0).timeout
	print("EVENING phase after hours: %s, evening: %s, new to it: %s" % [DayCycle.is_after_hours(), Guide.is_evening(), Guide.new_to_evening(0)])

	var players: Array = get_tree().get_nodes_in_group(Player.GROUP)
	var started := Time.get_ticks_usec()
	guide._build_grid(players)
	print("EVENING walking grid (%d x %d squares): %.1f ms all at once" % [guide._grid.region.size.x, guide._grid.region.size.y, (Time.get_ticks_usec() - started) / 1000.0])
	started = Time.get_ticks_usec()
	guide._fill_columns(guide._new_grid(), 40, Guide.GRID_COLUMNS_A_FRAME, players)
	print("EVENING one frame's share (%d columns): %.1f ms" % [Guide.GRID_COLUMNS_A_FRAME, (Time.get_ticks_usec() - started) / 1000.0])

	# 1. The shop.
	player.global_position = Vector3(-1.5, 0.0, 0.0)
	await get_tree().create_timer(1.0).timeout
	_expect(guide, "evening_shop")
	await _shot("evening_1_shop.png")
	day.open_summary()
	await get_tree().create_timer(0.5).timeout
	var summary: Node = _find(get_tree().root, func(n): return n.get_script() == SUMMARY_SCRIPT)[0]
	summary._toggle_page(summary.Page.SHOP)
	await get_tree().create_timer(0.5).timeout
	summary._toggle_page(summary.Page.SHOP)
	summary._on_next_pressed()
	await get_tree().create_timer(1.0).timeout
	_check(GameState.knows_evening(account, "shop"), "the shop page counted")

	# 2. Fishing, from the kitchen: the route should go out the back door.
	player.global_position = Vector3(2.0, 0.0, -8.0)
	await get_tree().create_timer(1.0).timeout
	_expect(guide, "evening_fish")
	var route: Dictionary = guide._routes.get(0, {})
	var points: Array = route.get("points", [])
	print("EVENING route to the pond: %d points, from %s to %s" % [points.size(), points.front() if not points.is_empty() else "-", points.back() if not points.is_empty() else "-"])
	_check(points.size() > 4, "a walking route to the pond")
	await _shot("evening_2_fish.png")
	var spot: FishingSpot = guide.steps[0]["target"].get_parent()
	player.global_position = spot.global_position
	await get_tree().create_timer(0.5).timeout
	spot.reel_start(player)
	for i in 120:
		if spot.session == null:
			break
		await get_tree().create_timer(0.5).timeout
	await get_tree().create_timer(1.0).timeout
	_check(GameState.knows_evening(account, "fish"), "a go at fishing counted")

	# 3. Something growing (if anything is today), then the box.
	var step: Dictionary = guide.steps.get(0, {})
	if step.get("key", "") == "evening_forage":
		await _shot("evening_3_forage.png")
		var forage: ForageSpot = step["target"].get_parent()
		player.global_position = forage.global_position
		await get_tree().create_timer(0.5).timeout
		forage._on_interacted(0)
		await get_tree().create_timer(1.0).timeout
		_check(GameState.knows_evening(account, "forage"), "picking something up counted")
	else:
		print("EVENING nothing growing to pick just now (step: '%s')" % step.get("key", ""))
	await get_tree().create_timer(1.5).timeout
	_check(GameState.knows_evening(account), "the walk-through is over")
	var box := _find(get_tree().root, func(n): return n is ConversationBox)
	_check(not box.is_empty(), "the first-evening box showed")
	await _shot("evening_4_done.png")
	for i in 60:  # Read it through: wait for the typing, then move on (the box, not a key: Enter started the game, so this chef's interact is Enter, not E).
		var open_boxes := _find(get_tree().root, func(n): return n is ConversationBox and not n.is_queued_for_deletion())
		if open_boxes.is_empty():
			break
		if open_boxes[0].is_waiting():
			open_boxes[0].move_on()
		await get_tree().create_timer(0.3).timeout
	await get_tree().create_timer(1.0).timeout
	_check(guide.steps.get(0, {}).is_empty(), "no arrow afterwards")
	_check(not player.movement_locked, "the chef can move again")
	print("EVENING done: %d problem(s)" % problems)
	get_tree().quit()


func _expect(guide: Guide, key: String) -> void:
	var step: Dictionary = guide.steps.get(0, {})
	print("EVENING step: '%s'  %s" % [step.get("key", ""), step.get("hint", "")])
	_check(step.get("key", "") == key and step.get("target") != null, "the arrow points at '%s'" % key)


func _check(ok: bool, what: String) -> void:
	if not ok:
		problems += 1
		print("EVENING !! not so: %s" % what)
