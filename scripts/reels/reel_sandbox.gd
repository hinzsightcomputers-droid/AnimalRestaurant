# ReelSandbox: keeps a reel recording away from the real game files. When the
# game was started to play a reel (reel_player.tscn, or --scenario=<name> after
# the --), nothing is read from or written to save.json, accounts.json,
# settings.json or debug.json: SaveGame, Accounts, Settings and GameClock all
# ask active() first. The reel's state only ever lives in memory, so it's gone
# when the game closes, even after a crash. set_up() builds that state from a
# scenario (see ReelScenario). Only a fresh launch can be in the sandbox, so the
# real game is never switched over while it's running.
class_name ReelSandbox
extends RefCounted

const PLAYER_SCENE := "reel_player.tscn"
const SCENARIO_ARG := "--scenario="
const REAL_FILES := ["user://save.json", "user://accounts.json", "user://settings.json", "user://debug.json"]
const VISITS_BEFORE := 3      # A regular who isn't on their first visit has been in this many times.
const DAYS_SINCE_VISIT := 2   # And was last in this long ago.
const DAY_NUMBER := 30        # Far enough in that no first-days events happen.

static var _active := -1  # -1 = not worked out yet.


static func active() -> bool:
	if _active < 0:
		_active = 0
		for arg in OS.get_cmdline_args():
			if arg.ends_with(PLAYER_SCENE):
				_active = 1
		if not _scenario_arg().is_empty():
			_active = 1
	return _active == 1


# The scenario asked for on the command line, else `preferred`, else the first
# in res://reels/.
static func scenario_name(preferred := "") -> String:
	var asked := _scenario_arg()
	if not asked.is_empty():
		return asked
	if not preferred.is_empty():
		return preferred
	var all := ReelScenario.names()
	return all[0] if not all.is_empty() else ""


static func _scenario_arg() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(SCENARIO_ARG):
			return arg.trim_prefix(SCENARIO_ARG)
	return ""


# A fingerprint of the real files, to check afterwards that they didn't change.
static func fingerprint() -> Dictionary:
	var prints := {}
	for path in REAL_FILES:
		prints[path] = FileAccess.get_md5(path) if FileAccess.file_exists(path) else ""
	return prints


# GameState, Accounts and DayCycle as the scenario says, in memory only. A quiet
# restaurant: nobody planned, no phone, no new-chef guide or birthday question.
static func set_up(scenario: Dictionary) -> void:
	if not active():
		push_error("ReelSandbox.set_up outside the sandbox: this would overwrite the real game state.")
		return
	if scenario.has("date"):  # Pretend it's that day, at the real time of day (in memory only, see GameClock).
		GameClock.pretend_date(String(scenario["date"]))
	var today := GameClock.today()
	var chef := Accounts.create(String(scenario.get("chef", "Chef")))
	Accounts.assign(0, chef["id"])
	GameState.mark_guided(chef["id"])
	GameState.evening_learned[chef["id"]] = Guide.EVENING_STEPS.duplicate()  # No after-hours walk-through hints.
	GameState.birthdays[chef["id"]] = ""
	GameState.restaurant_name = String(scenario.get("restaurant", "Dinner Time"))
	GameState.date = today
	GameState.day_number = DAY_NUMBER
	GameState.day_plan = { "date": today, "phases": GameData.day_settings.get("phases", []).map(func(_p): return []) }
	DayCycle.phase = DayCycle.Phase.AFTER_HOURS if scenario.get("phase", "") == "after_hours" else DayCycle.Phase.MEAL  # After Hours: closed, lit by the real clock.
	DayCycle.meal = ReelScenario.meal_index(scenario["meal"])
	DayCycle.reset_date = today
	GameState.menu_written_meal = DayCycle.meal  # The chalkboard's done: no "Write the menu!" over it.
	GameState.stage = int(scenario.get("stage", 1))
	GameState.stars = maxi(GameState.stars, GameState.stage)
	GameState.stage_welcomed["*"] = GameState.stage  # Everyone's seen the place as it is.
	# Stage 5's signature look: the scenario's "makeover", else the first, so its picker doesn't come up mid-reel.
	GameState.makeover = String(scenario.get("makeover", Makeover.keys().front() if not Makeover.keys().is_empty() else ""))
	for wanted in ReelScenario.regulars_of(scenario):
		_set_up_regular(wanted, chef["id"])
	if not scenario.get("music", true):  # Quiet, for adding music of your own.
		AudioServer.set_bus_mute(AudioServer.get_bus_index(Settings.MUSIC_BUS), true)
	var regular_id: String = scenario["regular"]["id"]
	RegularMemory.reel_lines.clear()
	for event in scenario["regular"].get("lines", {}):  # { "farewell": "Goodnight, dear. Turn" }: that line, the first time.
		RegularMemory.reel_lines["%s/%s" % [regular_id, event]] = String(scenario["regular"]["lines"][event])
	for beat in scenario["beats"]:
		if beat.get("do", "") == "regular":
			regular_id = beat["id"]
		if beat.has("carry") and not beat["carry"] in GameState.unlocks:
			GameState.unlocks.append(beat["carry"])
		if beat.has("dish") and not beat["dish"] in GameState.unlocks:
			GameState.unlocks.append(beat["dish"])
		if beat.get("do", "") == "service" or beat.get("job", "") == "serve":  # Their favorite on the menu, and anything else the beat lists.
			for dish_id in [String(GameState.regulars[String(beat.get("regular", regular_id))].get("favorite_dish", ""))] + Array(beat.get("menu", [])):
				if not dish_id.is_empty() and not dish_id in GameState.unlocks:
					GameState.unlocks.append(dish_id)
		if beat.get("do", "") in ["cook", "job"] and beat.has("recipe"):  # Its dish on the menu, so its station is in the kitchen (the microwave with Mochi).
			for dish in GameData.dishes.filter(func(d): return d.get("recipe", "") == beat["recipe"]):
				if not dish["id"] in GameState.unlocks:
					GameState.unlocks.append(dish["id"])


static func _set_up_regular(wanted: Dictionary, chef_id: String) -> void:
	var record: Dictionary = GameState.regulars[wanted["id"]]
	RegularMemory.set_relationship(record, int(wanted["relationship"]))
	if not wanted.get("first_visit", false):
		record["times_visited"] = VISITS_BEFORE
		record["last_seen"] = Time.get_datetime_string_from_unix_time(GameClock.now_unix() - DAYS_SINCE_VISIT * GameClock.SECONDS_PER_DAY)
		record["known_players"] = [chef_id]
		record["introduced"] = true
		record["restaurant_name_heard"] = GameState.restaurant_name
	var memory: Dictionary = wanted.get("memory", {})
	for field in memory:
		record[field] = memory[field]
