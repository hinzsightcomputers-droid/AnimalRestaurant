extends Node

# Playtest 2's fixes in the real game with four chefs: medals and the
# leaderboard, handing things over, slipping on spills, the wardrobe in your own
# view without pausing (only your own pad works it), the Moober badge keeping
# off close-ups, and the critic in disguise. Prints CHECK lines, then
# P2 PASS or P2 FAIL <n>. Run (not headless) with APPDATA pointing at a copy of
# a save with an account, and SHOTS=<folder> for pictures (PLAYERS=<n> chefs,
# 4; CHALK_ONLY=1 just pictures the chalkboard close-up, SPONGE_ONLY=1 the
# sponge washing bowls):
#   godot --resolution 1920x1080 res://tools/playtest2_check.tscn

var main: Node
var fails := 0
var _heard: Array[String] = []


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	GameEvents.message.connect(func(text: String): _heard.append(text))
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	var manager: PlayerManager = _find(main, func(n): return n is PlayerManager)[0]
	var count := int(OS.get_environment("PLAYERS")) if not OS.get_environment("PLAYERS").is_empty() else 4
	for index in range(1, count):
		InputSetup.assign_device(index, "pad_%d" % index)
		manager._spawn(index)
	await get_tree().create_timer(1.0).timeout
	await _pick_accounts()
	await get_tree().create_timer(1.0).timeout
	if not OS.get_environment("SPONGE_ONLY").is_empty():  # Washing two bowls: the sponge rides on them, for pictures.
		await _sponge_on_bowls()
		get_tree().quit()
		return
	if not OS.get_environment("CHALK_ONLY").is_empty():  # Just the chalkboard close-up, e.g. PLAYERS=1 or 2, for pictures.
		var board := MenuBoard.find(get_tree())
		var writer: Player = Player.find(get_tree(), count - 1)
		writer.global_position = board.interactable.global_position
		await get_tree().create_timer(0.5).timeout
		board.open_closeup(writer)
		await get_tree().create_timer(3.0).timeout
		await _shot("p2_chalk_%d.png" % count)
		get_tree().quit()
		return
	_medals()
	await _hand_off()
	await _slip()
	await _wardrobe()
	await _badge()
	await _chalkboard()
	await _critic()
	await _through_wall()
	await _leaderboard()
	print("P2 %s" % ("PASS" if fails == 0 else "FAIL %d" % fails))
	get_tree().quit()


func _check(ok: bool, what: String) -> void:
	print("CHECK %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		fails += 1


func _medals() -> void:
	var a := Accounts.id_of(0)
	var b := Accounts.id_of(1)
	var summary := DaySummary.build([], { a: { "washed": 5, "served": 2, "cooked": 1 }, b: { "washed": 5, "served": 4, "slipped": 1 } })
	var medals := {}
	for medal in summary["medals"]:
		medals[medal["id"]] = medal["winners"]
	_check(medals.get("dishwasher", []).size() == 2, "a tie shares the dishwasher medal")
	_check(medals.get("server", []) == [b], "most served gets Top Server")
	_check(medals.has("slippy") and not medals.has("mopper"), "only stats someone did have medals")
	_check(summary["leaderboard"].size() == 4 and summary["leaderboard"][0]["account"] == b, "leaderboard: all four chefs, most points first")
	print(Medals.page_text(summary))
	var solo := DaySummary.build([], { a: { "washed": 3 } })
	_check(Accounts.ids_in_play().size() > 1 or solo["medals"].is_empty(), "no medals alone")


func _hand_off() -> void:
	var giver: Player = Player.find(get_tree(), 0)
	var taker: Player = Player.find(get_tree(), 1)
	giver.global_position = Vector3(2.2, 0.0, 0.7)
	taker.global_position = giver.global_position + Vector3(0.8, 0.0, 0.0)
	await get_tree().create_timer(0.3).timeout
	giver.visual.rotation.y = atan2(1.0, 0.0)  # Facing the taker (+x).
	giver.set_held_item(Drink.new(GameData.drinks[0]))
	taker.set_held_item(null)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var prompt := taker.hand_off.prompt_for(0)
	_check(prompt.begins_with("Hand "), "facing a friend with a drink: \"%s\"" % prompt)
	_check(taker.hand_off.prompt_for(1).is_empty(), "no prompt to hand to yourself")
	await _shot("p2_hand_prompt.png")
	taker.hand_off.interact(0)
	_check(giver.held_item == null and taker.held_item is Drink, "the drink went over")
	_check(int(GameState.chef_actions_today.get(Accounts.id_of(0), {}).get("handed", 0)) == 1, "handing counted for the leaderboard")
	taker.set_held_item(null)
	giver.set_held_item(Drink.new(GameData.drinks[0]))
	giver.visual.rotation.y = atan2(-1.0, 0.0)  # Turned away.
	_check(taker.hand_off.prompt_for(0).is_empty(), "turned away: no prompt")
	giver.set_held_item(null)


func _slip() -> void:
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	var runner: Player = Player.find(get_tree(), 0)
	var spot := Vector3(1.6, FloorCare.FLOOR_Y, 0.4)
	var stander: Player = Player.find(get_tree(), 2)
	stander.global_position = Vector3(spot.x, 0.0, spot.z)
	var mess := FloorMess.new()
	mess.kind = "spill"
	mess.position = spot
	day.floor_care.add_child(mess)
	runner.global_position = spot - CameraRig.screen_to_world(Vector3.RIGHT) * 1.6 + Vector3.UP * 0.05
	await get_tree().create_timer(0.4).timeout
	_check(not stander.is_slipping(), "a spill that appears under you doesn't trip you")
	stander.global_position = spot + Vector3(0.0, 0.0, 2.0)
	var slipped := false
	Input.action_press("p0_move_right")
	for i in 90:
		await get_tree().physics_frame
		if runner.is_slipping():
			slipped = true
			if i % 4 == 0:
				await _shot("p2_slip.png")
	Input.action_release("p0_move_right")
	_check(slipped, "walking over a spill slips")
	_check(int(GameState.chef_actions_today.get(Accounts.id_of(0), {}).get("slipped", 0)) == 1, "once, not over and over")
	await get_tree().create_timer(1.0).timeout
	_check(not runner.is_slipping() and not runner.movement_locked, "back on their feet")
	mess.queue_free()


func _wardrobe() -> void:
	var wardrobe: ChefWardrobe = _find(main, func(n): return n is ChefWardrobe)[0]
	var views: ViewManager = _find(main, func(n): return n is ViewManager)[0]
	var first := wardrobe.open_for(1)
	var second := wardrobe.open_for(3)
	await get_tree().create_timer(0.8).timeout
	_check(first != null and second != null, "two chefs at the wardrobe at once")
	_check(not get_tree().paused, "the game keeps going")
	_check(first.get_viewport() is SubViewport and views.view_for(1).is_ancestor_of(first), "player 2's opens in their own view")
	_check(Player.find(get_tree(), 1).movement_locked and not Player.find(get_tree(), 0).movement_locked, "only that chef stands still")
	await _shot("p2_wardrobe.png")
	await _pad_button(2, JOY_BUTTON_B)  # Player 3's pad: not theirs.
	_check(is_instance_valid(first) and not first.is_queued_for_deletion(), "someone else's B doesn't close it")
	await _pad_button(1, JOY_BUTTON_B)
	await get_tree().process_frame
	_check(not is_instance_valid(first) or first.is_queued_for_deletion(), "their own B closes it")
	await get_tree().create_timer(0.3).timeout
	_check(not Player.find(get_tree(), 1).movement_locked, "and they can walk again")
	await _pad_button(3, JOY_BUTTON_B)
	await get_tree().create_timer(0.3).timeout


func _badge() -> void:
	var stove: CookingStation = _find(main, func(n): return n is CookingStation and n.station_id == "stove")[0]
	var sink: Node = _find(main, func(n): return n is Sink)[0]
	var orders: MooberOrders = get_tree().get_first_node_in_group(MooberOrders.GROUP)
	var views: ViewManager = _find(main, func(n): return n is ViewManager)[0]
	GameState.phone_unlocked = true
	GameState.app_orders.append({ "kind": "townsfolk", "id": "amy" })
	for job in [[0, stove, "soup"], [2, sink, "wash_dishes"]]:
		var player: Player = Player.find(get_tree(), job[0])
		player.global_position = job[1].global_position + job[1].global_transform.basis.z * 0.9
	await get_tree().create_timer(0.6).timeout
	stove.reel_cook(Player.find(get_tree(), 0), load("res://data/recipes/soup.tres"), {})
	sink.reel_cook(Player.find(get_tree(), 2), null, {})
	await get_tree().create_timer(2.5).timeout
	var badge: PanelContainer = orders._badge
	var rect := Rect2(badge.position, badge.size * badge.scale)
	var close_ups := views.close_up_rects()
	_check(close_ups.size() == 2, "two chefs in close-ups (%d)" % close_ups.size())
	_check(badge.visible and not close_ups.any(func(r: Rect2): return r.intersects(rect)), "the Moober badge is on screen and off both close-ups (%s)" % rect)
	await _shot("p2_badge.png")
	GameState.app_orders.clear()
	for station in [stove, sink]:
		if is_instance_valid(station.session):
			station.session.input.scripted = true


# The menu board: its nudge out of the way of the prompt, and the close-up in a quarter.
func _chalkboard() -> void:
	var board := MenuBoard.find(get_tree())
	var writer: Player = Player.find(get_tree(), 1)
	writer.global_position = board.interactable.global_position
	await get_tree().create_timer(0.6).timeout
	_check(board.is_waiting(), "the board wants writing")
	_check(not board._nudge.visible, "its nudge hides while a prompt is up over it")
	await _shot("p2_board_prompt.png")
	board.open_closeup(writer)
	await get_tree().create_timer(3.0).timeout
	await _shot("p2_chalk.png")
	board.session.input.scripted = true
	for i in 1800:
		await get_tree().physics_frame
		if board.session == null:
			break
	_check(not board.is_waiting(), "written")
	_check(int(GameState.chef_actions_today.get(Accounts.id_of(1), {}).get("menus", 0)) == 1, "writing it counts for the leaderboard")


func _critic() -> void:
	_check(Rating.critic_incognito(), "the critic comes in disguise")
	GameState.critic_last_day = 0
	GameState.day_plan = { "date": GameState.date, "phases": [[{ "critic": true }], [], []] }
	_check(Rating.critic_coming_today(), "the morning knows a critic is coming")
	var manager: CustomerManager = _find(main, func(n): return n is CustomerManager)[0]
	var critic: Customer = null
	var customers_before := get_tree().get_nodes_in_group(Customer.GROUP).size()
	GameState.forced_critic = true
	_heard.clear()
	for i in 600:
		await get_tree().physics_frame
		for node in get_tree().get_nodes_in_group(Customer.GROUP):
			if node.is_critic:
				critic = node
		if critic != null:
			break
	_check(critic != null, "the critic walked in (%d customers before)" % customers_before)
	if critic == null:
		return
	await get_tree().create_timer(0.5).timeout
	var said := "\n".join(_heard)
	_check(not said.to_lower().contains("critic"), "nobody's told it's the critic: %s" % said.replace("\n", " | "))
	_check(critic.display_name != String(Rating.critic_person().get("name", "~")), "they don't look like %s" % Rating.critic_person().get("name", "?"))
	print("CHECK critic came as: %s" % critic.display_name)


func _sponge_on_bowls() -> void:
	var sink: Sink = _find(main, func(n): return n is Sink)[0]
	var washer: Player = Player.find(get_tree(), 0)
	washer.global_position = sink.global_position + sink.global_transform.basis.z * 0.9
	var bin := DishBin.new()
	bin.dishes.append_array(["res://design/restaurant/bowl_dirty.glb", "res://design/restaurant/bowl_dirty.glb"])
	washer.set_held_item(bin)
	await get_tree().create_timer(0.5).timeout
	sink.reel_cook(washer, null, {})
	var shots := 0
	var lowest := INF
	for i in 2400:
		await get_tree().process_frame
		if not is_instance_valid(sink.session) or sink.session.is_finished:
			break
		var wash := sink.session.current as WashAction
		if wash == null or wash._phase != WashAction.Phase.SCRUB or wash._dish == null:
			continue
		if wash._profile.size() > 0 and lowest == INF:
			print("CHECK bowl shape (top at each ring out): ", Array(wash._profile).map(func(v): return snappedf(v, 0.001)))
		var friend: Player = Player.find(get_tree(), 1)
		if friend != null and lowest == INF:  # A friend steps in front of the close-up camera: left out of that view.
			var vm: ViewManager = _find(main, func(n): return n is ViewManager)[0]
			var rig := vm.rig_for(0)
			await get_tree().create_timer(1.0).timeout
			var spot := rig.camera.global_position.lerp(rig.focus_point, 0.45)
			friend.global_position = Vector3(spot.x, washer.global_position.y, spot.z)
			await get_tree().process_frame
			await get_tree().process_frame
			_check(not rig.camera.get_cull_mask_value(friend.own_view_layer()), "a chef in front of the close-up camera is left out of it")
			var friends_rig := vm.rig_for(1)
			_check(friends_rig == null or friends_rig.camera.get_cull_mask_value(friend.own_view_layer()), "but still seen in their own view")
			await _shot("p2_in_the_way.png")
		var under := wash._dish_top_under(wash._sponge.position)
		lowest = minf(lowest, wash._sponge.position.y - wash._dish.position.y - under)
		if i % 40 == 0 and shots < 4:
			shots += 1
			await _shot("p2_sponge_%d.png" % shots)
	_check(lowest > -0.001, "the sponge never sank into the bowl (lowest gap %.3f m)" % lowest)


# The sink from in front, then from just behind it, past the kitchen wall.
func _through_wall() -> void:
	var sink: Sink = _find(main, func(n): return n is Sink)[0]
	var chef: Player = Player.find(get_tree(), 0)
	chef.set_held_item(null)
	chef.interactor.unlock()  # (Left on a stove by an earlier step.)
	chef.global_position = sink.global_position + sink.global_transform.basis.z * 0.9
	for i in 4:
		await get_tree().physics_frame
	print("CHECK front: focus %s, sink prompt '%s', wall %s" % [chef.interactor.focused.get_parent().name if chef.interactor.focused != null else "none", sink.interactable.prompt_for(0), chef.interactor._wall_between(sink.interactable.global_position)])
	_check(chef.interactor.focused == sink.interactable, "in front of the sink: the sink")
	chef.global_position = sink.global_position - sink.global_transform.basis.z * 0.75
	for i in 4:
		await get_tree().physics_frame
	var wall := chef.interactor._wall_between(sink.interactable.global_position)
	print("CHECK behind the sink a wall is between: %s (focus %s)" % [wall, chef.interactor.focused.get_parent().name if chef.interactor.focused != null else "none"])
	_check(wall and chef.interactor.focused != sink.interactable, "behind the kitchen wall: not the sink")
	if chef.interactor.focused != null:
		var f := chef.interactor.focused
		print("CHECK behind: %s at %s, chef at %s, sink at %s, wall to it %s" % [f.get_parent().name, f.global_position, chef.global_position, sink.global_position, chef.interactor._wall_between(f.global_position)])


# The day ends: the summary has a Leaderboard page, and the medals are kept.
func _leaderboard() -> void:
	var day: DayManager = _find(main, func(n): return n is DayManager)[0]
	var a := Accounts.id_of(0)
	var before := Medals.total(a)
	GameState.chef_actions_today[a] = { "washed": 9, "served": 5 }
	GameState.chef_actions_today[Accounts.id_of(1)] = { "washed": 2, "cooked": 3 }
	day._end_day()
	await get_tree().create_timer(1.5).timeout
	var summary: Node = _find(main, func(n): return n.get_script() != null and n.get_script().resource_path.ends_with("summary_screen.gd"))[0]
	_check(summary._leaderboard_button.visible, "the summary has a Leaderboard button")
	_check(Medals.total(a) > before, "medals kept on the account (%d -> %d)" % [before, Medals.total(a)])
	summary._leaderboard_button.pressed.emit()
	await get_tree().create_timer(0.5).timeout
	_check(summary.title_label.text == "Leaderboard", "it opens the Leaderboard page")
	await _shot("p2_leaderboard.png")


func _pad_button(device: int, button: JoyButton) -> void:
	var press := InputEventJoypadButton.new()
	press.device = device
	press.button_index = button
	press.pressed = true
	Input.parse_input_event(press)
	await get_tree().process_frame
	var release := press.duplicate()
	release.pressed = false
	Input.parse_input_event(release)
	await get_tree().process_frame


func _shot(file: String) -> void:
	if OS.get_environment("SHOTS").is_empty():
		return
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
