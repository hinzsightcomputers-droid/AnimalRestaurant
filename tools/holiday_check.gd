extends "res://tools/room_look_check.gd"

# Holiday seasons (design/calendar/calendar.json, EventCalendar.season_on,
# HolidayDecor): the season worked out for dates around each holiday, then the
# restaurant on a date in each season: its decor there, its special on the
# menu (and walk-ins choosing it often), the "holiday" dialogue condition, and
# a picture of the room from above and from the play camera. Run (not
# headless) with APPDATA pointing at a copy of a save with an account, and
# SHOTS=<folder>:
#   godot --resolution 1600x900 res://tools/holiday_check.tscn

const DATES := { "christmas": "2026-12-20", "halloween": "2026-10-28", "easter": "2027-03-26", "new_years_day": "2026-12-31", "valentines": "2027-02-12", "dinner_time_day": "2027-04-10", "harvest": "2027-09-20" }
const OPENED := "2026-03-01"  # A year before the 2027 Dinner Time Day, so it counts.
var problems := 0


func _ready() -> void:
	# The dates first (no restaurant needed).
	for pair in [["2026-12-01", "christmas"], ["2026-11-30", ""], ["2026-12-26", "christmas"], ["2026-12-27", ""], ["2026-12-31", "new_years_day"], ["2027-01-01", "new_years_day"], ["2027-01-02", "new_years_day"], ["2027-01-03", ""], ["2026-10-18", "halloween"], ["2026-11-01", ""], ["2027-03-28", "easter"], ["2027-03-20", ""]]:
		var got := String(EventCalendar.season_on(pair[0]).get("id", ""))
		_check(got == pair[1], "%s is in season '%s' (got '%s')" % [pair[0], pair[1], got])
	# Dinner Time Day waits for a year open.
	GameState.opened_on = "2026-11-01"
	_check(EventCalendar.season_on("2027-04-11").is_empty(), "Dinner Time Day in the first year: not yet")
	_check(EventCalendar.events_on("2027-04-11").is_empty(), "no anniversary banner in the first year")
	GameState.opened_on = OPENED
	_check(String(EventCalendar.season_on("2027-04-11").get("id", "")) == "dinner_time_day", "Dinner Time Day a year on")
	for holiday_id in DATES:
		await _visit(holiday_id, DATES[holiday_id])
	print("HOLIDAY done: %d problem(s)" % problems)
	get_tree().quit()


func _visit(holiday_id: String, date: String) -> void:
	GameState.date = date
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	GameState.date = date  # (Loading the save put its own date back.)
	GameState.opened_on = OPENED
	for old in _find(main, func(n): return n is HolidayDecor):  # Built for the save's own date: dress it as a load on this day would.
		old.free()
	HolidayDecor.build(_find(main, func(n): return n is RestaurantGrounds)[0])
	var decor: Array = _find(main, func(n): return n is HolidayDecor)
	var season := EventCalendar.season_today()
	_check(String(season.get("id", "")) == holiday_id, "%s: in %s's season" % [date, holiday_id])
	_check(not decor.is_empty() and decor[0].get_child_count() == season.get("decor", []).size(), "%s: %d decor piece(s)" % [holiday_id, decor[0].get_child_count() if not decor.is_empty() else 0])
	var special := EventCalendar.special_dish()
	_check(GameData.menu().any(func(d): return d["id"] == special), "%s: the special (%s) is on the menu" % [holiday_id, special])
	var picks := 0
	for i in 200:
		if GameData.random_dish().get("id", "") == special:
			picks += 1
	print("HOLIDAY %s: walk-ins chose the special %d of 200 times" % [holiday_id, picks])
	_check(picks > 30 and picks < 120, "%s: the special is popular" % holiday_id)
	_check(DialoguePicker.conditions_met({ "holiday": holiday_id }, {}), "%s: the holiday condition" % holiday_id)
	_check(not DialoguePicker.conditions_met({ "holiday": "nothing_like_it" }, {}), "%s: another holiday's condition isn't met" % holiday_id)
	var player: Player = Player.find(get_tree(), 0)
	player.global_position = Vector3(-4.0, 0.0, 2.5)
	await get_tree().create_timer(1.5).timeout
	await _shot("holiday_%s_play.png" % holiday_id)
	var rig: Node = _find(main, func(n): return n is CameraRig)[0]
	rig.process_mode = Node.PROCESS_MODE_DISABLED
	var camera: Camera3D = _find(rig, func(n): return n is Camera3D)[0]
	camera.global_position = Vector3(1.5, 6.5, 9.5)
	camera.look_at(Vector3(-1.0, 0.8, 0.5))
	camera.cull_mask &= ~(1 << (RestaurantGrounds.TALL_FRONT_LAYER - 1))
	await get_tree().create_timer(0.6).timeout
	await _shot("holiday_%s_room.png" % holiday_id)
	camera.cull_mask = 0xFFFFF
	camera.global_position = Vector3(5.5, 2.2, 9.5)
	camera.look_at(Vector3(5.0, 1.2, 5.2))
	await get_tree().create_timer(0.6).timeout
	await _shot("holiday_%s_door.png" % holiday_id)
	main.queue_free()
	await get_tree().create_timer(0.5).timeout


func _check(ok: bool, what: String) -> void:
	print("HOLIDAY %s %s" % ["ok  " if ok else "FAIL", what])
	if not ok:
		problems += 1
