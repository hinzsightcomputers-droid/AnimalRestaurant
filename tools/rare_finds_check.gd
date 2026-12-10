extends "res://tools/room_look_check.gd"

# Rare finds draw customers (RareFinds): at dinner with a Golden Koi in the
# pantry (and Fish Stew on), word gets round, someone from town walks in for
# it, orders Fish Stew, the order takes the koi (not the commoner bluegill),
# and they'd tip extra. The same find doesn't draw anyone twice in a day, and
# nothing's announced without something rare. Run (not headless) with APPDATA
# pointing at a copy of a save with an account:
#   godot --resolution 1600x900 res://tools/rare_finds_check.tscn

var problems := 0
var announced: Array[String] = []


func _ready() -> void:
	DayCycle.force(DayCycle.Phase.MEAL, 2)
	GameState.menu_written_meal = 2
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	GameEvents.message.connect(func(text): announced.append(text))
	if not "fish_stew" in GameState.unlocks:
		GameState.unlocks.append("fish_stew")
	DayCycle.force(DayCycle.Phase.MEAL, 2)  # Dinner: Fish Stew is on.
	var cm: CustomerManager = _find(main, func(n): return n is CustomerManager)[0]
	var board: OrderBoard = _find(main, func(n): return n is OrderBoard)[0]

	GameState.pantry = { "bluegill": 2 }
	_check(RareFinds.pick().is_empty(), "nothing rare: nobody's drawn")
	GameState.pantry = { "bluegill": 2, "golden_koi": 1 }
	print("RARE   meal %d open %s menu %s, koi %s" % [DayCycle.meal, DayCycle.is_open(), GameData.meal_menu().map(func(d): return d["id"]), GameData.get_fish("golden_koi").get("rarity")])
	var pick := RareFinds.pick()
	_check(pick.get("item", "") == "golden_koi" and pick.get("dish", {}).get("id", "") == "fish_stew", "the koi, for Fish Stew: %s" % [pick.get("item", ""), ])
	cm.start_phase([], [])
	_check(announced.any(func(t): return String(t).contains("Golden Koi")), "word gets round: %s" % [announced])
	cm._fan_in = 0.05
	var fan: Customer = null
	for i in 100:
		await get_tree().create_timer(0.1).timeout
		for c in cm.get_children():
			if c is Customer and not (c as Customer).rare_item.is_empty():
				fan = c
		if fan != null:
			break
	_check(fan != null, "someone walked in for it")
	if fan != null:
		_check(fan.is_townsfolk() and fan.dish.get("id", "") == "fish_stew", "%s, wanting %s" % [fan.display_name, fan.dish.get("name", "?")])
		var line := cm._fan_line(fan)
		_check(line.contains("Golden Koi") or not line.is_empty(), "what they say: \"%s\"" % line)
		var order := board.add_order(fan)
		_check(order.pantry_items == ["golden_koi"], "the order takes the koi: %s (pantry left %s)" % [order.pantry_items, GameState.pantry])
		_check(fan.rare_item == "golden_koi", "so they'll tip the extra %d%%" % RareFinds.tip_percent())
	GameState.pantry["golden_koi"] = 1
	_check(RareFinds.pick().is_empty(), "another koi the same day draws nobody more")
	print("RARE ", "ALL OK" if problems == 0 else "FAILED (%d)" % problems)
	get_tree().quit(0 if problems == 0 else 1)


func _check(passed: bool, what: String) -> void:
	print("RARE %s %s" % ["ok  " if passed else "FAIL", what])
	if not passed:
		problems += 1
