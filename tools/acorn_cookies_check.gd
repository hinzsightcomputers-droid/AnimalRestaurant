extends "res://tools/closeup_steps_check.gd"

# Acorn Cookies' own steps (2026-11-29), played with real presses:
#   crack: let go too soon (nothing happens), on the crack (clean), too late (crushed);
#   grind: too fast for it (meal flies out, scores less);
#   cut: turning the cutter (snaps to an eighth), packing in bonus cookies, and
#     finishing on its own after a wait, leaving "bonus_pieces";
#   dip: too shallow (bald), held in (a blob), then the rest by the reel;
#   and a bonus cookie's extra tip on the bill.
# Pictures of the steps along the way. Run (not headless) with APPDATA pointing
# at a copy of a save with an account, and SHOTS=<folder>:
#   godot --resolution 1280x720 res://tools/acorn_cookies_check.tscn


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
	var dish: Dictionary = {}
	for each in GameData.dishes:
		if each["id"] == "acorn_cookies":
			dish = each
	var station: CookingStation = _find(main, func(n): return n is CookingStation and n.station_id == "oven")[0]
	player.global_position = station.global_position + station.global_transform.basis.z * 0.9
	await get_tree().create_timer(0.6).timeout
	station.reel_cook(player, CookRecipe.for_dish(dish), dish)
	var session := station.session
	await _crack(session)
	await _grind(session)
	await _until(session, AcornCutAction)
	await _cut(session)
	await _until(session, DipAction)
	await _dip(session)
	_bill()
	print("CHECK %d failed" % failed)
	get_tree().quit()


# Lets the reel play on till the step of this kind starts.
func _until(session: CookSession, kind: Script) -> void:
	session.input.scripted = true
	while is_instance_valid(session) and not (session.current != null and session.current.get_script() == kind):
		await get_tree().process_frame
	session.input.scripted = false  # Hands off from here.
	await get_tree().create_timer(0.8).timeout


func _hold(seconds: float) -> void:
	Input.action_press("p0_interact")
	await get_tree().create_timer(seconds).timeout
	Input.action_release("p0_interact")
	await get_tree().create_timer(0.1).timeout


func _crack(session: CookSession) -> void:
	await _until(session, CrackAction)
	var crack: CrackAction = session.current
	session.input.scripted = false
	await get_tree().create_timer(0.6).timeout  # The first acorn rolling in.
	await _hold(0.25)
	_check("let go too soon: nothing (%d done, squeeze %.2f)" % [crack._scores.size(), crack._squeeze], crack._scores.is_empty())
	await get_tree().create_timer(0.4).timeout
	Input.action_press("p0_interact")
	while not crack._split:
		await get_tree().process_frame
	await _shot("acorn_crack_split.png")
	Input.action_release("p0_interact")
	await get_tree().create_timer(0.1).timeout
	_check("let go on the crack: clean (%s)" % [crack._scores], crack._scores == [1.0])
	await get_tree().create_timer(1.0).timeout
	Input.action_press("p0_interact")
	while crack._scores.size() < 2:
		await get_tree().process_frame
	Input.action_release("p0_interact")
	_check("held on past it: crushed (%s)" % [crack._scores], crack._scores.size() == 2 and crack._scores[1] < 0.5)
	await get_tree().create_timer(0.3).timeout


func _grind(session: CookSession) -> void:
	session.input.scripted = true
	while not session.current is GrindAction:
		await get_tree().process_frame
	var grind: GrindAction = session.current
	grind.fast_speed = 0.8  # The reel turns it faster than this: too fast.
	grind.warm_up_turns = 0.2
	await get_tree().create_timer(1.5).timeout
	await _shot("acorn_grind.png")
	while session.current == grind:
		if grind._finishing:  # Hands off as the mortar tips out and goes (it crashed here once).
			session.input.scripted = false
		await get_tree().process_frame
	_check("ground too fast: scores less (%.2f)" % grind.quality, grind.quality < 0.6)


func _cut(session: CookSession) -> void:
	var cut: AcornCutAction = session.current
	session.input.scripted = false
	await _hold(0.75)  # Turns it...
	var off_eighth := fposmod(cut._angle, PI / 4.0)
	_check("held: the cutter turned to an eighth (%.2f)" % cut._angle, cut._angle != 0.0 and (off_eighth < 0.01 or off_eighth > PI / 4.0 - 0.01))
	_check("held: nothing cut", cut._cut.is_empty())
	cut._angle = 0.0
	# Packed close, as a careful player would: each the first spot it fits,
	# scanning across and down, trying the cutter upright, then turned.
	var target := 8
	var tries := 0
	while cut._cut.size() < target and tries < 30 and not cut._moving:
		tries += 1
		var spot := Vector2.INF
		for angle in [0.0, PI, PI / 2.0, -PI / 2.0, PI / 4.0, -PI / 4.0, 3.0 * PI / 4.0, -3.0 * PI / 4.0]:
			cut._angle = angle
			var area := cut.cursor_area()
			var z := area.position.y
			while z <= area.end.y and spot == Vector2.INF:
				var x := area.position.x
				while x <= area.end.x:
					if not cut._blocked(Vector2(x, z)):
						spot = Vector2(x, z)
						break
					x += 0.004
				z += 0.004
			if spot != Vector2.INF:
				break
		if spot == Vector2.INF:
			break
		var at := Vector3(spot.x, session.input.cursor.y, spot.y)
		for frame in 12:  # Kept there through the press: it cuts as the button comes up.
			session.input.cursor = at
			if frame == 3:
				Input.action_press("p0_interact")
			if frame == 8:
				Input.action_release("p0_interact")
			await get_tree().process_frame
		await get_tree().create_timer(0.05).timeout
	await _shot("acorn_cut_packed.png")
	var cut_count := cut._cut.size()
	print("CHECK cut %d with %d rerolls, %d misses" % [cut_count, cut._rerolls, cut._misses])
	_check("packed in more than six (%d)" % cut_count, cut_count > cut.cookies)
	while not cut.done:
		await get_tree().process_frame
	_check("finished with bonus pieces (%d)" % session.context.get("bonus_pieces", -1), session.context.get("bonus_pieces", -1) == cut_count - cut.cookies)


func _dip(session: CookSession) -> void:
	var dip: DipAction = session.current
	session.input.scripted = false
	while dip._phase != 1:
		await get_tree().process_frame
	await _shot("acorn_dip_ready.png")
	await _hold(0.1)
	while dip._scores.size() < 1:
		await get_tree().process_frame
	_check("let go at once: bald, scores low (%.2f)" % dip._scores[0], dip._scores[0] < 0.6)
	while dip._phase != 1:
		await get_tree().process_frame
	Input.action_press("p0_interact")
	while dip._scores.size() < 2:
		await get_tree().process_frame
	Input.action_release("p0_interact")
	await get_tree().create_timer(0.2).timeout
	await _shot("acorn_dip_strand.png")
	_check("held all the way in: a blob, scores low (%.2f)" % dip._scores[1], dip._scores[1] < 0.6)
	session.input.scripted = true
	var shot_in := false
	while not dip.done:
		if not shot_in and dip._phase == 2 and dip._depth > 0.012:
			shot_in = true
			await _shot("acorn_dip_in.png")
		await get_tree().process_frame
	_check("the reel dips the rest just right (%s)" % [dip._scores.slice(2)], dip._scores.slice(2).all(func(s): return s >= 0.95))
	await get_tree().create_timer(0.8).timeout
	await _shot("acorn_tray_dipped.png")
	while is_instance_valid(session) and not session.is_finished:
		await get_tree().process_frame


func _bill() -> void:
	var cookies := {}
	for each in GameData.dishes:
		if each["id"] == "acorn_cookies":
			cookies = each
	cookies = cookies.duplicate()
	cookies["base_price"] = 20  # Big enough that a few percent shows in whole dollars (at $5 it rounds away).
	var happy := { "payment_percent": 110 }
	var plain := Satisfaction.bill_for(cookies, {}, happy)
	var with_two := Satisfaction.bill_for(cookies, {}, happy, 2 * float(GameData.service.get("bonus_piece_tip_percent", 5)))
	_check("two bonus cookies tip more ($%d, not $%d)" % [with_two, plain], with_two > plain)
	var dish := CookedDish.new(Order.new(null, cookies), 1.0)
	dish.bonus_pieces = 2
	_check("a dish carries its bonus pieces", dish.bonus_pieces == 2)
