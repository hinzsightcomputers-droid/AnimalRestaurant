# DebugPanel: a developer tool for testing regulars, opened and closed with F3.
# Pick a regular to see everything they remember, set their relationship (or
# jump to a stage), queue them to visit next, or reset them. It can also fake the
# date forward to test "you've been gone" lines, show and re-roll which regulars
# come in today, ring the phone for any caller or fill the Moober app orders, send a
# regular to Gone and skip through winning them back, and play each big moment
# scene at closing (or set up its trigger), and practice close-up recipes or
# put only one dish on the menu, play a reel scenario in its own window, or wipe
# the save and every chef to start over.
# The game pauses while it's open, and changes are saved when it closes. Built
# in code, since it's only a tool.
extends CanvasLayer

const TOGGLE_KEY := KEY_F3
const PANEL_WIDTH := 460
const DAY_STEPS := [1, 3, 7]
const WIPE_TEXT := "Wipe save and chefs"
const WIPE_CONFIRM_SECONDS := 4.0

var _regular_picker: OptionButton
var _info: Label
var _slider: HSlider
var _slider_label: Label
var _stage_buttons: HBoxContainer
var _date_label: Label
var _queue_label: Label
var _schedule_label: Label
var _caller_picker: OptionButton
var _phone_label: Label
var _gone_label: Label
var _scene_label: Label
var _kitchen_label: Label
var _dish_picker: OptionButton
var _was_paused := false
var _players_label: Label
var _fishing_label: Label
var _forage_label: Label
var _car_label: Label
var _houses_label: Label
var _reel_picker: OptionButton
var _reel_process := -1  # The preview window's process, so a second press doesn't open another.
var _hour_picker: OptionButton
var _fish_picker: OptionButton
var _changed := false     # Something to save when the panel closes.
var _updating := false    # True while _refresh moves the slider, so it isn't treated as an edit.
var _wipe_button: Button
var _wipe_armed := false


func _ready() -> void:
	visible = false
	if not OS.is_debug_build():  # Not in the game players get: only in the editor and debug exports.
		queue_free()
		set_process_input(false)
		return
	_build()


# _input, not _unhandled_input, so F3 works whatever has focus.
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == TOGGLE_KEY:
		get_viewport().set_input_as_handled()
		_set_open(not visible)


func _set_open(open: bool) -> void:
	visible = open
	if open:
		_was_paused = get_tree().paused
		get_tree().paused = true
		_refresh()
	else:
		get_tree().paused = _was_paused
		if _changed:
			SaveGame.save_game()
			_changed = false


func _selected_id() -> String:
	return _regular_picker.get_item_metadata(_regular_picker.selected) if _regular_picker.item_count > 0 else ""


func _selected_record() -> Dictionary:
	return GameState.regulars.get(_selected_id(), {})


# --- Actions ---------------------------------------------------------------

func _skip_days(days: int) -> void:
	GameClock.set_offset_days(GameClock.offset_days() + days)
	_refresh()


# Another player without a gamepad: Player 2 gets the arrow keys (and Enter),
# Players 3 and 4 no device at all (they stand still until "WASD: P3").
# Each gets a "Test chef" account (made once, then reused), with no birthday
# question, so nothing waits on input they can't give.
# Opens the ChefCustomizer for player `index`'s chef (if they've picked one).
func _change_look(index: int) -> void:
	if not Accounts.has_account(index):
		return
	_set_open(false)
	ChefCustomizer.open(get_tree().root, Accounts.id_of(index))


func _add_player() -> void:
	var player_manager := get_tree().root.find_children("*", "PlayerManager", true, false).front() as PlayerManager
	var players := InputSetup.active_players()
	if player_manager == null or players.size() >= InputSetup.MAX_PLAYERS:
		return
	var index := 0
	while index in players:
		index += 1
	var account := Accounts.find_by_name("Test chef %d" % (index + 1))
	if account.is_empty():
		account = Accounts.create("Test chef %d" % (index + 1))
	if Accounts.is_in_use(account["id"]):
		return
	Accounts.assign(index, account["id"])
	GameState.birthdays[account["id"]] = GameState.birthdays.get(account["id"], "")
	_changed = true
	InputSetup.assign_device(index, "keys_right" if not InputSetup.is_device_used("keys_right") else "debug_%d" % index)
	player_manager._spawn(index)
	_refresh()


# Everyone to a different corner of the dining room, so each gets their own view.
func _spread_players() -> void:
	var spots := [Vector3(-6, 0, 4), Vector3(6, 0, 4), Vector3(-6, 0, -4), Vector3(6, 0, -4)]
	for node in get_tree().get_nodes_in_group(Player.GROUP):
		var player := node as Player
		player.global_position = spots[player.player_index % spots.size()]
		player.reset_physics_interpolation()


# WASD (and E) move `index` instead; whoever had them stands still.
func _control_player(index: int) -> void:
	if Player.find(get_tree(), index) == null:
		return
	for other in InputSetup.active_players():
		if other != index and InputSetup.device_of(other) == "keys_left":
			InputSetup.assign_device(other, "debug_%d" % other)
	InputSetup.assign_device(index, "keys_left")
	_refresh()


func _real_date() -> void:
	GameClock.set_offset_days(0)
	_refresh()


# Move the date forward to the next holiday or birthday (see EventCalendar).
# Restart the game (or force a new day) to see its banner on launch.
func _next_special_day() -> void:
	var today := GameClock.calendar_date()
	var next := EventCalendar.next_event_after(today)
	if next.is_empty():
		return
	var days := roundi((Time.get_unix_time_from_datetime_string(next) - Time.get_unix_time_from_datetime_string(today)) / 86400.0)
	_skip_days(days)


# As if a seated regular's birthday were today: their
# cake's ticket goes on the wheel. Nobody regular seated: it says so.
func _cake_ticket() -> void:
	var day := get_tree().current_scene.find_child("DayManager", true, false) as DayManager
	if day == null:
		return
	for customer in day.customer_manager.get_children():
		if customer is Customer and customer.is_regular() and customer.is_seated():
			BirthdayCakes.offer(day.customer_manager.order_board, customer, true)
			_changed = true
			return
	GameEvents.announce("Seat a regular first, then press this for their cake ticket.")


# Every chef gets asked their birthday again.
func _forget_birthdays() -> void:
	GameState.birthdays.clear()
	_changed = true
	_refresh()


func _on_slider_changed(value: float) -> void:
	if _updating:
		return
	RegularMemory.set_relationship(_selected_record(), int(value))
	_changed = true
	_refresh()


# Jump to where a stage starts: its lowest value when friendly, its highest when
# not (so -1 is "just slipped below 0").
func _jump_to_stage(stage: int) -> void:
	_set_stage_of(_selected_id(), stage)


# The same for any regular (the houses section).
func _set_stage_of(regular_id: String, stage: int) -> void:
	var stages: Array = GameData.regular_settings.get("stages", [])
	for i in stages.size():
		if int(stages[i]["stage"]) == stage:
			var value: int = stages[i]["min"] if stage > 0 else stages[i - 1]["min"] - 1
			RegularMemory.set_relationship(GameState.regulars[regular_id], value)
	_changed = true
	_refresh()


func _visit_next() -> void:
	GameState.forced_visitors.append(_selected_id())
	_refresh()


# They come in next, as if it were their birthday: once they sit down, their
# cake's ticket goes on the wheel (any day, even if they've had one this year).
func _birthday_visit() -> void:
	GameState.forced_visitors.append(_selected_id())
	GameState.forced_birthdays.append(_selected_id())
	GameEvents.announce("%s comes in next, and it's their birthday." % GameState.regulars[_selected_id()]["name"])
	_refresh()


# They walk in now with a friend (their first friend), as a pair visit
# (RegularPairs), whatever their stages.
func _pair_visit() -> void:
	var day := get_tree().current_scene.find_child("DayManager", true, false)
	var friends: Array = _selected_record().get("friends", [])
	if day == null or friends.is_empty():
		GameEvents.announce("%s has no friends to bring yet." % _selected_record()["name"])
		return
	day.customer_manager.pair_walks_in(_selected_id(), String(friends[0]))
	GameEvents.announce("%s walks in with %s." % [_selected_record()["name"], GameState.regulars[friends[0]]["name"]])


# The next regular who's close enough asks you to pick their dish.
func _force_pick_for_me() -> void:
	GameState.force_pick_for_me = true
	_refresh()


# They forget every chef's name (and nicknames, and Mabel's name test), so the
# name moment plays again next time they're at stage 2 or higher.
func _forget_names() -> void:
	var record := _selected_record()
	record["known_players"].clear()
	if record.has("nicknames"):
		record["nicknames"].clear()
	if record.has("name_test_passed"):
		record["name_test_passed"] = false
	_changed = true
	_refresh()


func _reset_character() -> void:
	GameState.reset_regular(_selected_id())
	GameState.forced_visitors.erase(_selected_id())
	_changed = true
	_refresh()


func _replan_today() -> void:
	GameState.replan_today()
	_refresh()


func _add_money() -> void:
	GameState.add_money(100)
	_changed = true


# Clears the name, so the start screen asks for one again (next time it shows).
func _rename_restaurant() -> void:
	GameState.restaurant_name = ""
	_changed = true
	GameEvents.announce("The restaurant will be renamed on the start screen.")


# The phone rings for the picked caller as soon as the panel closes.
func _ring_phone() -> void:
	GameState.forced_caller = _caller_picker.get_item_metadata(_caller_picker.selected)
	_refresh()


func _fill_app_orders() -> void:
	PhoneCalls.fill_app_orders()
	_changed = true
	_refresh()


func _clear_app_orders() -> void:
	GameState.app_orders.clear()
	_changed = true
	_refresh()


# Gone: they phone in one last order right away, and its courier brings their goodbye note.
func _final_call() -> void:
	var record := _selected_record()
	RegularMemory.set_relationship(record, -80)
	record["goodbye_given"] = false
	record["last_called"] = ""
	GameState.forced_caller = record["id"]
	_changed = true
	_refresh()


# Straight to Gone, skipping the last order and note.
func _gone_now() -> void:
	var record := _selected_record()
	RegularMemory.set_relationship(record, -80)
	Redemption.say_goodbye(record)
	_changed = true
	_refresh()


# The letter you sent has been with them long enough: the reply (or the
# silence, if it wasn't sincere) comes now.
func _letter_due() -> void:
	var record := _selected_record()
	if not String(record["letter_date"]).is_empty():
		record["letter_date"] = Redemption.add_days(GameState.date, -int(Redemption.settings().get("letter_reply_days", 3)))
		_changed = true
	_refresh()


# They come in at closing this shift, as if a letter or a friend had worked.
func _back_at_closing() -> void:
	var record := _selected_record()
	if Redemption.is_gone(record):
		record["returns_on"] = GameState.date
		_changed = true
	_refresh()


func _close_now() -> void:
	_skip_to_phase(DayCycle.Phase.CLOSING)


# Straight to a meal (`meal`), closing, the night shift or After Hours,
# sending everyone in the restaurant home (see DayManager.skip_to).
func _skip_to_phase(phase: DayCycle.Phase, meal := 0) -> void:
	var reloads := DayCycle.is_after_hours() or phase == DayCycle.Phase.MEAL and not DayCycle.is_open()
	if reloads:
		_set_open(false)
	for day in get_tree().root.find_children("*", "DayManager", true, false):
		day.skip_to(phase, meal)
	if not reloads:
		_refresh()


# 5 AM comes: the clock jumps a day ahead, as if the night had gone by.
func _five_am() -> void:
	_skip_days(1)
	DayCycle.check_clock()


# After hours: today's summary again, as the host stand shows it.
func _reopen_summary() -> void:
	_set_open(false)
	for day in get_tree().root.find_children("*", "DayManager", true, false):
		day.open_summary()


# Today counts as over (even if it isn't), and the restaurant reopens for a new
# day straight away: a fresh plan at the first meal.
func _force_new_day() -> void:
	GameState.date = ""
	SaveGame.save_game()
	_set_open(false)
	get_tree().paused = false
	get_tree().reload_current_scene()


# The scene plays at closing this shift, once the last customer has left.
func _play_scene(scene_id: String) -> void:
	GameState.forced_scene = scene_id
	_refresh()


# Everything its trigger needs: 90 relationship, 3 visits at stage 4, and its
# setup (Cheddar knowing your favorite food, Mabel's story told), not played yet.
func _meet_trigger(scene_id: String) -> void:
	var scene := GameData.get_scene(scene_id)
	var record: Dictionary = GameState.regulars[scene["regular"]]
	RegularMemory.set_relationship(record, 90)
	record["visits_by_stage"]["4"] = maxi(3, int(record["visits_by_stage"].get("4", 0)))
	record["big_moment_done"] = false
	if record.has("player_favorite") and String(record["player_favorite"]).is_empty():
		record["player_favorite"] = GameData.dishes[0]["id"]
	if record.has("story_part"):
		record["story_part"] = maxi(3, int(record["story_part"]))
	_changed = true
	_refresh()


func _clear_unlocks() -> void:
	GameState.unlocks.clear()
	GameState.unlocks_changed.emit()
	_changed = true
	_refresh()


# --- Display ---------------------------------------------------------------

func _refresh() -> void:
	_players_label.text = "  ".join(PackedStringArray(InputSetup.active_players().map(func(i): return "P%d %s (%s)" % [
		i + 1, Accounts.name_of(i), { "keys_left": "WASD", "keys_right": "arrows" }.get(InputSetup.device_of(i), "pad" if InputSetup.device_of(i).begins_with("pad_") else "idle")])))
	var offset := GameClock.offset_days()
	var events: Array = EventCalendar.events_on(GameClock.calendar_date()).map(func(e): return e["banner"])
	var birthdays: Array = GameState.birthdays.keys().map(func(id): return "%s: %s" % [
		Accounts.get_account(id).get("name", "?"), EventCalendar.describe(GameState.birthdays[id]) if GameState.birthdays[id] != "" else "rather not say"])
	_date_label.text = "Game date: %s%s
Today: %s
Next special day: %s
Chef birthdays: %s" % [GameClock.now_string().left(10),
		"  (real date + %d days)" % offset if offset > 0 else "  (real date)",
		" / ".join(PackedStringArray(events)) if not events.is_empty() else "nothing special",
		EventCalendar.next_event_after(GameClock.calendar_date()),
		", ".join(PackedStringArray(birthdays)) if not birthdays.is_empty() else "none yet"]

	var meals := PackedStringArray()
	var plan := GameState.todays_plan()
	for i in plan.size():
		var regulars := PackedStringArray()
		for entry in plan[i]:
			if entry.has("regular"):
				var visitor: Dictionary = GameState.regulars.get(entry["regular"], {})
				regulars.append("%s%s" % [visitor.get("name", entry["regular"]), " (came)" if RegularMemory.visited_today(visitor) else ""])
			elif entry.has("critic"):
				regulars.append("the critic")
		var now := " <- now" if DayCycle.is_open() and i == DayCycle.meal else ""
		meals.append("%s: %s%s" % [GameState.phase_info(i).get("name", "?"), ", ".join(regulars) if not regulars.is_empty() else "townsfolk only", now])
	var state := DayCycle.phase_name().to_lower()
	if DayCycle.is_night():
		state = "night, %d of %d calls" % [GameState.night_calls_used, GameState.night_calls_total]
	elif DayCycle.is_open():
		var day := get_tree().current_scene.find_child("DayManager", true, false) as DayManager
		state = ArrivalPacing.debug_line(day.customer_manager.status()) if day != null else "open"
	elif DayCycle.is_new_day_waiting():
		state += ", new day waiting"
	var in_town := PackedStringArray()
	for person in GameData.townsfolk:
		if Townsfolk.is_in_town(person["id"]):
			in_town.append(person["name"])
	meals.append("In town: %s" % (", ".join(in_town) if not in_town.is_empty() else "nobody named yet"))
	_schedule_label.text = "Day %d, %s (%s)
%s" % [GameState.day_number, GameClock.describe_date(GameState.date), state, "
".join(meals)]

	_fishing_label.text = "%s (%s hemisphere%s), %s%s. Biting at the pond: %s
Fish Log: %d of %d. Pantry: %s" % [
		GameClock.season().capitalize(), GameState.hemisphere, ", pretend" if not GameState.debug_season.is_empty() else "",
		Fishing.hour_block(), " (pretend)" if not GameState.debug_hour_block.is_empty() else "",
		", ".join(Fishing.biting("pond").map(func(f): return f["name"])),
		GameState.fish_log.size(), GameData.fish.size(), Pantry.describe()]
	var out := PackedStringArray()
	for i in Forage.spots().size():
		var item := Forage.item_at(i)
		if not item.is_empty():
			out.append(item["name"])
	_forage_label.text = "Out today (%d spots, %d picked): %s
Forage Log: %d of %d." % [
		Forage.spots().size(), GameState.forage_today.get("picked", []).size(), ", ".join(out) if not out.is_empty() else "nothing",
		GameState.forage_log.size(), GameData.forage.size()]
	var trip := _car_trip()
	if trip != null:
		var cheddar: Dictionary = trip.record()
		_car_label.text = "Car %s%s; Cheddar at stage %d (%s), %s. Beach trips: %d (drive skippable after %d). At the beach: %s" % [
			"unlocked" if trip.is_unlocked() else "locked (his invite scene plays at closing once he's at stage %d)" % int(GameData.trips.get("car", {}).get("min_stage", 2)),
			" (he drove off after today's trip, back after 5 AM)" if trip.left_today() else "",
			RegularMemory.stage_of(cheddar), RegularMemory.stage_name(cheddar), "up for trips" if trip.cheddar_ready() else "not up for trips",
			GameState.car_trips, int(GameData.trips.get("drive", {}).get("skip_after_trips", 3)),
			", ".join(get_tree().get_nodes_in_group(Player.GROUP).filter(func(p): return trip.at_beach(p)).map(func(p): return "P%d" % (p.player_index + 1))) ]
	var town := _town()
	if town != null:
		var lines: Array[String] = []
		for house in town.houses:
			var regular := house.record()
			if regular.is_empty():
				continue
			lines.append("%s's house: %s, stage %d (%s), door: %s%s. Gifts today +%d (cap %d)." % [
				house.regular_name(), "unlocked" if house.is_unlocked() else "locked", RegularMemory.stage_of(regular), RegularMemory.stage_name(regular),
				House.Door.keys()[house.door_state()].to_lower().replace("_", " "), ", visit going on" if house.is_visiting() else "",
				int(Town.today().get("gift_points", {}).get(house.regular_id, 0)), int(Town.settings().get("gifts", {}).get("daily_cap", 3))])
		_houses_label.text = "\n".join(lines)
	if GameState.forced_fish.is_empty() and _fish_picker.selected != 0:
		_fish_picker.select(0)  # The forced fish was caught.
	_phone_label.text = "Phone: %s.  App orders: %d%s" % [
		"on the wall" if GameState.phone_unlocked else ("goes up tomorrow" if GameState.delivery_asked else "not yet (a townsfolk asks at the bill on day 3+)"),
		GameState.app_orders.size(),
		"   Rings next: %s" % GameState.forced_caller if not GameState.forced_caller.is_empty() else ""]

	var record := _selected_record()
	if record.is_empty():
		_info.text = "No regulars found in data/characters/."
		return
	_updating = true
	_slider.value = record["relationship"]
	_updating = false
	_slider_label.text = "%+d  (stage %d: %s)" % [record["relationship"], RegularMemory.stage_of(record), RegularMemory.stage_name(record)]
	_update_stage_buttons(record)
	_info.text = _info_text(record)

	var names := PackedStringArray()
	for regular_id in GameState.forced_visitors:
		names.append(GameState.regulars[regular_id]["name"])
	_gone_label.text = _gone_text(record)
	var scene_lines := PackedStringArray()
	for scene in GameData.scenes:
		var scene_record: Dictionary = GameState.regulars.get(scene["regular"], {})
		var status := "done" if scene_record.get("big_moment_done", false) else ("due at closing" if BigMoments.is_ready(scene) else "not yet")
		if GameState.forced_scene == scene["id"]:
			status = "playing at closing (forced)"
		scene_lines.append("%s: %s" % [scene["name"], status])
	scene_lines.append("Unlocked: %s" % (", ".join(GameState.unlocks.map(BigMoments.reward_name)) if not GameState.unlocks.is_empty() else "nothing yet"))
	_scene_label.text = "\n".join(scene_lines)
	_queue_label.text = "Coming next: %s (at the next free seat)" % ", ".join(names) if not names.is_empty() else ""


# Every memory field, plus a few things worked out from them.
func _info_text(record: Dictionary) -> String:
	var lines := PackedStringArray()
	var days := RegularMemory.days_away(record, GameClock.now_unix())
	lines.append("Days since last visit: %s" % (str(days) if days >= 0 else "never visited"))
	lines.append("Visits in person: %s" % ("yes" if RegularMemory.visits_in_person(record) else "no (stays away)"))
	var known := PackedStringArray()
	for account_id in record["known_players"]:
		known.append(Accounts.get_account(account_id).get("name", account_id))
	lines.append("Knows the names of: %s" % (", ".join(known) if not known.is_empty() else "nobody"))
	lines.append("")
	for field in GameData.memory_fields(record["id"]):
		if field in ["relationship", "known_players"]:
			continue
		var value = record[field]
		lines.append("%s: %s" % [field, JSON.stringify(value) if value is Array or value is Dictionary or value is String else str(value)])
	return "\n".join(lines)


func _gone_text(record: Dictionary) -> String:
	var permanent_after := int(Redemption.settings().get("permanent_after", 2))
	var state := "Gone%s" % (" for good" if Redemption.is_permanent(record) else "") if Redemption.is_gone(record) \
		else ("fallen to Gone: last order (with the note) still to come" if Redemption.goodbye_due(record) else "not Gone")
	var lines := PackedStringArray(["%s %s. Times gone: %d of %d." % [record["name"], state, int(record["times_gone"]), permanent_after]])
	if not String(record["letter_date"]).is_empty():
		lines.append("Letter sent %s (%s). Answer due %s." % [record["letter_date"], "sincere" if record["letter_sincere"] else "not sincere",
			Redemption.add_days(record["letter_date"], int(Redemption.settings().get("letter_reply_days", 3)))])
	if not String(record["returns_on"]).is_empty():
		lines.append("Comes back at closing on %s." % record["returns_on"])
	return "\n".join(lines)


# One button per stage, named for this regular (e.g. "Nervous").
func _update_stage_buttons(record: Dictionary) -> void:
	for child in _stage_buttons.get_children():
		child.queue_free()
	var names: Dictionary = GameData.characters.get(record["id"], {}).get("stage_names", {})
	for entry in GameData.regular_settings.get("stages", []):
		var stage := int(entry["stage"])
		var button := Button.new()
		button.text = "%+d" % stage
		button.tooltip_text = names.get(str(stage), "")
		button.disabled = stage == RegularMemory.stage_of(record)
		button.pressed.connect(_jump_to_stage.bind(stage))
		_stage_buttons.add_child(button)


# --- Layout ----------------------------------------------------------------

func _build() -> void:
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.custom_minimum_size.x = PANEL_WIDTH
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.1, 0.92)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)

	_add_label(box, "Debug panel  (F3 to close)", 22)

	_add_label(box, "Date", 18, true)
	_date_label = _add_label(box, "")
	var date_row := _add_row(box)
	for days in DAY_STEPS:
		_add_button(date_row, "+%d day%s" % [days, "" if days == 1 else "s"], _skip_days.bind(days))
	_add_button(date_row, "Real date", _real_date)
	var event_row := _add_row(box)
	_add_button(event_row, "Next special day", _next_special_day)
	_add_button(event_row, "Show today's banner", func(): EventBanner.show_today(get_tree().current_scene))
	_add_button(event_row, "Forget birthdays", _forget_birthdays)
	_add_button(event_row, "Birthday cake ticket", _cake_ticket)

	_add_label(box, "Today", 18, true)
	_schedule_label = _add_label(box, "")
	var phase_row := _add_row(box)
	for i in GameState.phase_count():
		_add_button(phase_row, GameState.phase_info(i).get("name", "?"), _skip_to_phase.bind(DayCycle.Phase.MEAL, i))
	_add_button(phase_row, "Closing", _skip_to_phase.bind(DayCycle.Phase.CLOSING))
	_add_button(phase_row, "Night", _skip_to_phase.bind(DayCycle.Phase.NIGHT))
	var after_row := _add_row(box)
	_add_button(after_row, "After Hours", _skip_to_phase.bind(DayCycle.Phase.AFTER_HOURS))
	_add_button(after_row, "5 AM now", _five_am)
	_add_button(after_row, "Reopen summary", _reopen_summary)
	var today_row := _add_row(box)
	_add_button(today_row, "Re-roll today", _replan_today)
	_add_button(today_row, "Force a new day", _force_new_day)
	_add_label(box, "Decor", 18, true)
	var decor_row := _add_row(box)
	_add_button(decor_row, "One of each", func():
		for item in Decor.items():
			GameState.decor_stored[item["id"]] = int(GameState.decor_stored.get(item["id"], 0)) + 1
		_changed = true
		_refresh())
	_add_button(decor_row, "Clear decor", func():
		GameState.decor_stored = {}
		GameState.decor_placed = []
		var day := get_tree().current_scene.find_child("DayManager", true, false) as DayManager
		if day != null:
			day.decor_room.refresh()
		_changed = true
		_refresh())
	_add_label(box, "Star rating", 18, true)
	var rating_row := _add_row(box)
	_add_button(rating_row, "Critic next", func(): GameState.forced_critic = true; _refresh())
	_add_button(rating_row, "Star at closing", func(): GameState.star_earned = true; _changed = true; _refresh())
	_add_button(rating_row, "Back to 1 star", func(): GameState.stars = 1; GameState.star_earned = false; GameState.critic_last_day = 0; _changed = true; _refresh())
	_add_label(box, "Restaurant stage", 18, true)
	var flow_row := _add_row(box)
	_add_button(flow_row, "Star letter", func():
		GameState.star_awarded_on = GameState.date
		GameState.star_letter_read = ""
		StarLetter.open(get_tree().current_scene))
	_add_button(flow_row, "Crew now", func():
		var day := get_tree().current_scene.find_child("DayManager", true, false) as DayManager
		if GameState.stage_building <= GameState.stage:
			GameState.stage_building = GameState.stage + 1  # As if bought.
		GameState.crew_came = false
		if day != null:
			day.crew.visit(Player.find(get_tree(), 0))
		_changed = true)
	_add_button(flow_row, "Reveal now", func(): StageReveal.open(get_tree().current_scene, maxi(GameState.stage, 2)))
	var garden_row := _add_row(box)
	_add_button(garden_row, "Garden: plant all", func():
		var garden := get_tree().current_scene.find_child("KitchenGarden", true, false) as KitchenGarden
		if garden == null:
			GameEvents.announce("No kitchen garden yet (stage 3).")
			return
		for i in KitchenGarden.beds().size():
			garden.plant(i, String(KitchenGarden.crops()[i % KitchenGarden.crops().size()]["id"]))
		_changed = true)
	_add_button(garden_row, "Garden: ripen all", func():
		for bed in KitchenGarden.beds():
			if not bed.is_empty():
				bed["grown"] = int(KitchenGarden.crop(bed["crop"]).get("days", 1))
		_changed = true)
	_add_button(garden_row, "Garden: grow a day", func():
		for bed in KitchenGarden.beds():
			if not bed.is_empty():
				bed["watered_on"] = "yesterday"
		KitchenGarden.grow_overnight("yesterday")
		_changed = true)
	_add_button(flow_row, "Welcomes again", func(): GameState.stage_welcomed.clear(); GameState.stage_welcomed["*"] = 1; _changed = true)
	_add_button(flow_row, "Party now", func():  # Stage 4: a party books the room and walks in for this meal.
		var room := get_tree().current_scene.find_child("PartyRoom", true, false) as PartyRoom
		if room == null:
			GameEvents.announce("No party room yet (stage 4).")
			return
		room.party_now()
		_changed = true)
	_add_button(flow_row, "Music night on/off", func():  # Stage 4: this week's musician plays now (or stops).
		var corner := get_tree().current_scene.find_child("MusicCorner", true, false) as MusicCorner
		if corner == null:
			GameEvents.announce("No music corner yet (stage 4).")
			return
		if MusicCorner.playing:
			corner.stop_now()
		else:
			corner.play_now()
		_changed = true)
	var stage5_row := _add_row(box)
	_add_button(stage5_row, "Event night on/off", func():  # Stage 5: this week's themed night starts now (or stops).
		var nights := get_tree().current_scene.find_child("EventNights", true, false) as EventNights
		if nights == null:
			GameEvents.announce("No event nights yet (stage 5).")
			return
		if EventNights.on:
			nights.stop_now()
		else:
			nights.start_now()
		_changed = true)
	_add_button(stage5_row, "Bus now", func():  # Stage 5: the visitors' bus pulls up now.
		var visitors := get_tree().current_scene.find_child("BusVisitors", true, false) as BusVisitors
		if visitors == null:
			GameEvents.announce("No bus stop yet (stage 5).")
			return
		visitors.bus_now()
		_set_open(false)
		_changed = true)
	_add_button(stage5_row, "Postcards now", func():  # Stage 5: any postcard on its way arrives now.
		for due in GameState.postcards_due:
			due["day"] = GameState.day_number
		if GuestBook.deliver_postcards() == 0:
			GameEvents.announce("No postcards on their way.")
		_changed = true)
	_add_button(stage5_row, "Famous guest now", func():  # Stage 5: this season's famous guest walks in now.
		var famous := get_tree().current_scene.find_child("FamousGuests", true, false) as FamousGuests
		if famous == null:
			GameEvents.announce("No famous guests yet (stage 5).")
			return
		famous.guest_now()
		_set_open(false)
		_changed = true)
	_add_button(stage5_row, "TV show now", func():  # Stage 5: the TV crew sets up now.
		var show := get_tree().current_scene.find_child("TvShow", true, false) as TvShow
		if show == null:
			GameEvents.announce("No TV show yet (stage 5).")
			return
		show.show_now()
		_set_open(false)
		_changed = true)
	_add_button(stage5_row, "Makeover pick", func():  # Stage 5: pick (or change) the signature look.
		var makeover := get_tree().current_scene.find_child("Makeover", true, false) as Makeover
		if makeover == null:
			GameEvents.announce("No makeover yet (stage 5).")
			return
		_set_open(false)
		makeover.open_picker())
	var roof_row := _add_row(box)
	for pair in [["Rooftop: dine now", "dine_now"], ["Rooftop: hangout now", "hangout_now"]]:  # Stage 5: the roof takes diners now, or the friends come up.
		_add_button(roof_row, pair[0], func():
			if Rooftop.current == null or not is_instance_valid(Rooftop.current):
				GameEvents.announce("No rooftop yet (stage 5).")
				return
			Rooftop.current.call(pair[1]))
	_add_button(roof_row, "Go up to the roof", func():
		if Rooftop.current != null and is_instance_valid(Rooftop.current):
			_set_open(false)
			Rooftop.current._go(0, true))
	var pip_row := _add_row(box)  # Stage 5: the apprentice (Apprentice).
	for pair in [["Apprentice: mishap now", "mishap"], ["Apprentice: fully trained", "train"], ["Apprentice: party now", "party"], ["Apprentice: away 3 days", "away"]]:
		_add_button(pip_row, pair[0], func():
			var pip := Apprentice.current
			if pip == null or not is_instance_valid(pip):
				GameEvents.announce("No apprentice yet (stage 5).")
				return
			if pair[1] == "mishap":
				pip.mishap = {}
				pip.start_mishap()
			elif pair[1] == "train":
				pip.debug_train()
				GameEvents.announce("%s is fully trained: talk to her after hours." % Apprentice.name_of())
			elif pair[1] == "party":
				_set_open(false)
				pip.debug_party(0)
			else:  # As if three days went by with nobody playing (needs the party done).
				GameState.apprentice["party_done"] = true
				Apprentice.cover_missed_days(3))
	var cafe_row := _add_row(box)  # The 24-Hour Café (Cafe).
	for pair in [["Café: open it now", "open"], ["Café: go there", "go"], ["Café: a customer now", "guest"], ["Café: fill the case", "fill"]]:
		_add_button(cafe_row, pair[0], func():
			var cafe := Cafe.find(get_tree())
			if cafe == null:
				return
			if pair[1] == "open":
				cafe.debug_open()
				GameEvents.announce("The café's open (after hours, across the street).")
			elif pair[1] == "go":
				_set_open(false)
				cafe.debug_go_inside(0)
			elif pair[1] == "guest":
				if cafe.spawn_guest().is_empty():
					GameEvents.announce("No free seat (or nobody to come).")
			else:
				cafe.debug_fill_case())
	var be_row := _add_row(box)
	for stage in [1, 2, 3, 4, 5]:  # Straight to a stage (built overnight as if bought), then a reload to see it.
		_add_button(be_row, "Be stage %d" % stage, func():
			GameState.stage = stage
			GameState.stage_building = stage
			GameState.stars = maxi(GameState.stars, stage)
			SaveGame.save_game()
			_set_open(false)
			get_tree().paused = false
			get_tree().reload_current_scene())
	var class_row := _add_row(box)
	_add_button(class_row, "Cooking class now", func():  # Stage 4: this week's class comes in now, any time.
		var lesson := get_tree().current_scene.find_child("CookingClass", true, false) as CookingClass
		if lesson == null:
			GameEvents.announce("No cooking classes yet (stage 4).")
			return
		_set_open(false)
		lesson.class_now()
		_changed = true)
	var van_row := _add_row(box)
	_add_button(van_row, "Van: across-town order", func():  # Stage 4: a basket from across town waits on the phone (night only).
		if not DeliveryCar.has_van():
			GameEvents.announce("No van yet (stage 4).")
			return
		var caller: Dictionary = GameData.callers.pick_random()
		GameState.app_orders.push_front(MooberOrders.make_far({ "kind": "townsfolk", "id": caller["id"] }))
		GameEvents.announce("%s has a basket order waiting on the phone.%s" % [caller.get("name", "?"), "" if DayCycle.is_night() else " Across town is night only: skip to Night."])
		_changed = true)
	_add_label(box, "Arrivals", 18, true)
	var pacing_row := _add_row(box)
	_add_button(pacing_row, "Pacing line on/off", func(): ArrivalPacing.show_debug_line = not ArrivalPacing.show_debug_line; _refresh())
	_add_label(box, "Staff", 18, true)
	var staff_row := _add_row(box)
	_add_button(staff_row, "Hire / let go the busser", func():  # In they come (while open) or off home, at once.
		if GameState.has_upgrade("busser"):
			GameState.upgrades.erase("busser")
		else:
			GameState.upgrades.append("busser")
		GameState.upgrades_changed.emit()
		_changed = true
		_refresh())
	_add_button(staff_row, "Hire / let go the line cook", func():  # Stage 4's hired cook, at the second stove.
		if GameState.has_upgrade("hired_cook"):
			GameState.upgrades.erase("hired_cook")
		else:
			GameState.upgrades.append("hired_cook")
		GameState.upgrades_changed.emit()
		_changed = true
		_refresh())

	_add_label(box, "Outdoors and fishing", 18, true)
	_fishing_label = _add_label(box, "")
	var season_row := _add_row(box)
	for season in ["", "spring", "summer", "autumn", "winter"]:
		_add_button(season_row, season.capitalize() if not season.is_empty() else "Real season", func(): GameState.debug_season = season; _refresh())
	var hour_row := _add_row(box)
	_hour_picker = OptionButton.new()
	_hour_picker.add_item("Real hour")
	for block in GameData.time_settings.get("hour_blocks", []):
		_hour_picker.add_item(block["id"])
	_hour_picker.item_selected.connect(func(index): GameState.debug_hour_block = "" if index == 0 else _hour_picker.get_item_text(index); _refresh())
	hour_row.add_child(_hour_picker)
	_add_button(hour_row, "Hemisphere", func(): GameState.hemisphere = "south" if GameState.hemisphere == "north" else "north"; _changed = true; _refresh())
	var next_fish_row := _add_row(box)
	_fish_picker = OptionButton.new()
	_fish_picker.add_item("Next cast: any fish")
	for fish in GameData.fish:
		_fish_picker.add_item("Next cast: %s" % fish["name"])
		_fish_picker.set_item_metadata(_fish_picker.item_count - 1, fish["id"])
	_fish_picker.item_selected.connect(func(index): GameState.forced_fish = "" if index == 0 else String(_fish_picker.get_item_metadata(index)); _refresh())
	next_fish_row.add_child(_fish_picker)
	var log_row := _add_row(box)
	_add_button(log_row, "Fill Fish Log", func(): Fishing.debug_fill_log(); _refresh())
	_add_button(log_row, "Clear Fish Log", func(): Fishing.debug_clear_log(); _refresh())

	_add_label(box, "Foraging and collections", 18, true)
	_forage_label = _add_label(box, "")
	var forage_row := _add_row(box)
	_add_button(forage_row, "Regrow forage", func(): Forage.debug_respawn(); _refresh())
	_add_button(forage_row, "Fill Forage Log", func(): Forage.debug_fill_log(); _refresh())
	_add_button(forage_row, "Clear Forage Log", func(): Forage.debug_clear_log(); _refresh())
	_add_button(forage_row, "Collections", func(): _set_open(false); CollectionsScreen.open(get_tree()))

	_add_label(box, "Cheddar's car and the beach", 18, true)
	_car_label = _add_label(box, "")
	var car_row := _add_row(box)
	_add_button(car_row, "Unlock car", _set_car_unlocked.bind(true))
	_add_button(car_row, "Lock car", _set_car_unlocked.bind(false))
	_add_button(car_row, "Invite scene tonight", func(): GameState.forced_scene = "cheddar_car_invite"; _refresh())
	_add_button(car_row, "Cheddar back today", func(): GameState.cheddar_left_on = ""; _changed = true; _refresh())
	var stage_row := _add_row(box)
	for stage in [4, 3, 2, 1, -1, -2]:
		_add_button(stage_row, "Cheddar %d" % stage, _set_cheddar_stage.bind(stage))
	var beach_row := _add_row(box)
	_add_button(beach_row, "Trips: 0", func(): GameState.car_trips = 0; _changed = true; _refresh())
	_add_button(beach_row, "Trips: 3", func(): GameState.car_trips = 3; _changed = true; _refresh())
	_add_button(beach_row, "Everyone to the beach", func(): _car_trip().debug_send_everyone(true); _refresh())
	_add_button(beach_row, "Everyone home", func(): _car_trip().debug_send_everyone(false); _refresh())

	_add_label(box, "Regulars' houses", 18, true)
	_houses_label = _add_label(box, "")
	for entry: Dictionary in GameData.houses.get("houses", []):
		var regular_id := String(entry.get("regular", ""))
		var regular_name := String(GameState.regulars.get(regular_id, {}).get("name", regular_id))
		var house_row := _add_row(box)
		_add_label(house_row, regular_name).custom_minimum_size.x = 80
		_add_button(house_row, "Unlock house", _set_house_unlocked.bind(entry, true))
		_add_button(house_row, "Lock house", _set_house_unlocked.bind(entry, false))
		_add_button(house_row, "Invite scene tonight", func(): GameState.forced_scene = regular_id + "_house_invite"; _refresh())
		_add_button(house_row, "Everyone to the door", _go_to_house.bind(regular_id))
		var house_stage_row := _add_row(box)
		for stage in [4, 3, 2, 1, -1, -2, -3]:
			_add_button(house_stage_row, "%s %d" % [regular_name, stage], _set_stage_of.bind(regular_id, stage))
	var visits_row := _add_row(box)
	_add_button(visits_row, "Reset today's visits", func(): Town.reset_today(); _changed = true; _refresh())

	_add_label(box, "Regulars", 18, true)
	_regular_picker = OptionButton.new()
	for regular_id in GameState.regulars:
		_regular_picker.add_item(GameState.regulars[regular_id]["name"])
		_regular_picker.set_item_metadata(_regular_picker.item_count - 1, regular_id)
	_regular_picker.item_selected.connect(func(_index): _refresh())
	box.add_child(_regular_picker)

	_slider_label = _add_label(box, "")
	_slider = HSlider.new()
	_slider.min_value = GameData.regular_settings.get("relationship_min", -100)
	_slider.max_value = GameData.regular_settings.get("relationship_max", 100)
	_slider.step = 1
	_slider.value_changed.connect(_on_slider_changed)
	box.add_child(_slider)
	_stage_buttons = _add_row(box)

	var actions := _add_row(box)
	_add_button(actions, "Visit next", _visit_next)
	_add_button(actions, "Birthday visit", _birthday_visit)
	_add_button(actions, "Walk in with a friend", _pair_visit)
	_add_button(actions, "Reset character", _reset_character)
	_add_button(actions, "Next order: pick for me", _force_pick_for_me)
	_add_button(actions, "Small request next", func(): SmallRequests.force = true; GameEvents.announce("The next regular after their big moment asks for something."))
	_add_button(actions, "Seat wish next", func(): SeatingWishes.force = true; GameEvents.announce("The next one from town asks for a kind of seat."))
	_add_button(actions, "Forget names", _forget_names)
	_queue_label = _add_label(box, "")
	_info = _add_label(box, "")

	_add_label(box, "Gone and redemption", 18, true)
	_add_label(box, "For the regular picked above.")
	var gone_row := _add_row(box)
	_add_button(gone_row, "Final call now", _final_call)
	_add_button(gone_row, "Gone now", _gone_now)
	var gone_row_2 := _add_row(box)
	_add_button(gone_row_2, "Letter answer now", _letter_due)
	_add_button(gone_row_2, "Back at closing", _back_at_closing)
	_add_button(gone_row_2, "Close now", _close_now)
	_gone_label = _add_label(box, "")

	_add_label(box, "Reels", 18, true)
	var reel_row := _add_row(box)
	_reel_picker = OptionButton.new()
	for reel in ReelScenario.names():
		_reel_picker.add_item(reel)
	reel_row.add_child(_reel_picker)
	_add_button(reel_row, "Play reel scenario", _play_reel)

	_add_label(box, "Scenes", 18, true)
	for scene in GameData.scenes:
		var scene_row := _add_row(box)
		_add_label(scene_row, scene["name"]).custom_minimum_size.x = 170
		_add_button(scene_row, "Play at closing", _play_scene.bind(scene["id"]))
		_add_button(scene_row, "Meet trigger", _meet_trigger.bind(scene["id"]))
	var scene_row_2 := _add_row(box)
	_add_button(scene_row_2, "Close now", _close_now)
	_add_button(scene_row_2, "Clear unlocks", _clear_unlocks)
	_scene_label = _add_label(box, "")

	_add_label(box, "Kitchen", 18, true)
	var kitchen_row := _add_row(box)
	_add_button(kitchen_row, "Practice pancakes (P1)", _practice.bind("pancakes"))
	_add_button(kitchen_row, "Practice soup (P1)", _practice_dish.bind("vegetable_soup"))
	_add_button(kitchen_row, "Only serve pancakes", _only_serve.bind("honey_pancakes"))
	var chopping_row := _add_row(box)
	_add_button(chopping_row, "Practice chopping (P1)", _practice_chopping)
	_add_button(chopping_row, "Only serve vegetable soup", _only_serve.bind("vegetable_soup"))
	_add_button(kitchen_row, "Whole menu", _only_serve.bind(""))
	var fish_row := _add_row(box)
	_add_button(fish_row, "Practice filleting (P1)", _practice_chopping.bind("filleting"))
	_add_button(fish_row, "Practice fish stew (P1)", _practice_dish.bind("fish_stew"))
	var cookie_row := _add_row(box)
	_add_button(cookie_row, "Practice acorn cookies (P1)", _practice.bind("acorn_cookies", "oven"))
	_add_button(cookie_row, "Unlock all dishes", _unlock_all_dishes)
	_add_button(cookie_row, "Unlock all drinks", _unlock_all_drinks)
	var any_dish_row := _add_row(box)
	_dish_picker = OptionButton.new()
	for dish in GameData.dishes:
		_dish_picker.add_item(dish["name"])
		_dish_picker.set_item_metadata(_dish_picker.item_count - 1, dish["id"])
	any_dish_row.add_child(_dish_picker)
	_add_button(any_dish_row, "Practice it (P1)", _practice_picked)
	_add_button(any_dish_row, "Only serve it", func(): _only_serve(_picked_dish()["id"]))
	var dishes_row := _add_row(box)
	_add_button(dishes_row, "Make tables messy", _make_tables_messy)
	_add_button(dishes_row, "Empty the plate rack", _empty_rack)
	_kitchen_label = _add_label(box, "")

	_add_label(box, "Players", 18, true)
	_players_label = _add_label(box, "")
	var players_row := _add_row(box)
	_add_button(players_row, "Add a player", _add_player)
	_add_button(players_row, "Spread players out", _spread_players)
	var control_row := _add_row(box)
	for i in InputSetup.MAX_PLAYERS:
		_add_button(control_row, "WASD: P%d" % (i + 1), _control_player.bind(i))
	var look_row := _add_row(box)
	for i in InputSetup.MAX_PLAYERS:
		_add_button(look_row, "Look: P%d" % (i + 1), _change_look.bind(i))

	_add_label(box, "Phone", 18, true)
	_caller_picker = OptionButton.new()
	for caller in GameData.callers:
		_caller_picker.add_item("%s (%s)" % [caller["name"], caller["species"]])
		_caller_picker.set_item_metadata(_caller_picker.item_count - 1, caller["id"])
	for regular_id in GameState.regulars:  # They only call when Withdrawn (to order) or at their top stage (to chat).
		_caller_picker.add_item("%s (regular)" % GameState.regulars[regular_id]["name"])
		_caller_picker.set_item_metadata(_caller_picker.item_count - 1, regular_id)
	box.add_child(_caller_picker)
	var phone_row := _add_row(box)
	_add_button(phone_row, "Ring now", _ring_phone)
	_add_button(phone_row, "Fill app orders", _fill_app_orders)
	_add_button(phone_row, "Clear app orders", _clear_app_orders)
	_add_button(phone_row, "Try the delivery drive", _try_drive)
	_add_button(phone_row, "Try a navigator drive", _try_drive.bind(true))  # Co-op directions: with a 2nd chef they navigate, alone you see the note yourself.
	var phone_row_2 := _add_row(box)
	_add_button(phone_row_2, "Unlock the phone", _unlock_phone)
	_add_button(phone_row_2, "Remove the phone", _remove_phone)
	_phone_label = _add_label(box, "")

	_add_label(box, "Money", 18, true)
	_add_button(_add_row(box), "+$100", _add_money)

	_add_label(box, "Restaurant", 18, true)
	_add_button(_add_row(box), "Rename restaurant", _rename_restaurant)

	_add_label(box, "Start over", 18, true)
	_add_label(box, "Deletes the restaurant save, every chef account and the debug date, then restarts as a brand-new game. Settings are kept.")
	_wipe_button = _add_button(_add_row(box), WIPE_TEXT, _wipe_pressed)


# --- Start over ------------------------------------------------------------

# Asks first: the first press arms it for WIPE_CONFIRM_SECONDS, the second wipes.
func _wipe_pressed() -> void:
	if not _wipe_armed:
		_wipe_armed = true
		_wipe_button.text = "Really wipe everything? Press again"
		await get_tree().create_timer(WIPE_CONFIRM_SECONDS).timeout
		_wipe_armed = false
		if is_instance_valid(_wipe_button):
			_wipe_button.text = WIPE_TEXT
		return
	wipe_files()
	OS.set_restart_on_exit(true)
	get_tree().quit()  # Not a window close, so nothing saves on the way out.


# The save, the chefs and the debug date are gone; settings stay.
static func wipe_files() -> void:
	if ReelSandbox.active():
		return
	SaveGame.delete_save()  # This restaurant (into the backups folder, in case).
	for path in [Accounts.SAVE_PATH, Accounts.SAVE_PATH + ".tmp", Accounts.SAVE_PATH + ".bak", GameClock.DEBUG_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


# --- Kitchen ---------------------------------------------------------------

# Player 1 cooks the recipe at the stove right away, with no order. Closes the panel.
func _practice(recipe_id: String, station_id := "stove") -> void:
	var stations := get_tree().root.find_children("*", "CookingStation", true, false).filter(func(s): return s.station_id == station_id)
	var stove: CookingStation = stations.front() if not stations.is_empty() else null
	var recipe := CookRecipe.for_dish({ "recipe": recipe_id })
	if stove == null or recipe == null:
		return
	_set_open(false)
	stove.practice(Player.find(get_tree(), 0), recipe)


func _picked_dish() -> Dictionary:
	return GameData.get_dish(_dish_picker.get_item_metadata(_dish_picker.selected))


# The dish picked in the Kitchen section, at its own station (dishes without a
# close-up recipe have nothing to practice).
func _practice_picked() -> void:
	var dish := _picked_dish()
	if not dish.has("recipe"):
		_kitchen_label.text = "%s has no close-up recipe." % dish["name"]
		return
	_practice_dish(dish["id"])


# A whole dish from the start: whatever has to be chopped (or filleted) first at
# the board, then the cooking, with what was chopped. Closes the panel.
func _practice_dish(dish_id: String) -> void:
	var dish := GameData.get_dish(dish_id)
	var player := Player.find(get_tree(), 0)
	var at := CookingStation.station_of(dish)
	var stations := get_tree().root.find_children("*", "CookingStation", true, false).filter(func(s): return s.station_id == at)
	var boards := get_tree().root.find_children("*", "ChoppingBoard", true, false)
	if stations.is_empty() or player == null or player.movement_locked:
		return
	_set_open(false)
	var ingredients := Ingredients.new(Order.new(null, dish))
	if ingredients.needs_chopping() and not boards.is_empty() and boards.front().session == null:
		await boards.front().practice_chopping(player, ingredients)
		if not is_inside_tree() or not is_instance_valid(player):
			return
	stations.front().practice(player, CookRecipe.for_dish(dish), ingredients)


# Player 1 chops at the board right away, with nothing to hand back. Closes the panel.
func _practice_chopping(recipe_id := "chopping") -> void:
	var boards := get_tree().root.find_children("*", "ChoppingBoard", true, false)
	if boards.is_empty():
		return
	_set_open(false)
	boards.front().practice(Player.find(get_tree(), 0), CookRecipe.for_dish({ "recipe": recipe_id }))


# Every table gets a dirty dish (a plate or a soup bowl) at each of its chairs.
func _make_tables_messy() -> void:
	var dishes := [{}, GameData.get_dish("vegetable_soup")]
	var i := 0
	for seat in get_tree().root.find_children("*", "Seat", true, false):
		if seat.table != null and seat.table.session == null:
			seat.table.make_dirty(seat.meal_position(), dishes[i % dishes.size()])
			i += 1
	_kitchen_label.text = "Made %d dirty dishes." % i


func _empty_rack() -> void:
	var sink := get_tree().get_first_node_in_group(Sink.GROUP) as Sink
	if sink != null:
		while sink.take_plate():
			pass
		_kitchen_label.text = "No clean plates left."


# Every dish on the menu, as if they were all bought (and the scene ones played).
func _unlock_all_drinks() -> void:
	for drink in GameData.shop_drinks():
		if not drink["id"] in GameState.unlocks:
			GameState.unlocks.append(drink["id"])
	GameState.unlocks_changed.emit()
	_changed = true
	_refresh()


# The phone goes up right away (as if a customer had asked yesterday).
func _unlock_phone() -> void:
	GameState.delivery_asked = true
	GameState.phone_unlocked = true
	_changed = true
	_refresh()


# The night delivery drive now, any time of day: two pretend orders from
# townsfolk in the cart, and player 1 climbs in (DeliveryCar). Pays like a real one.
func _try_drive(navigated := false) -> void:
	var player := Player.find(get_tree(), 0)
	var cars := get_tree().root.find_children("*", "DeliveryCar", true, false)
	if player == null or cars.is_empty() or (cars[0] as DeliveryCar).driver >= 0:
		return
	var car := cars[0] as DeliveryCar
	var people := GameData.townsfolk.duplicate()
	people.shuffle()
	for person: Dictionary in people.slice(0, 2):
		var caller := { "kind": "townsfolk", "id": person["id"], "name": person.get("name", "?"), "species": person.get("species", ""), "regular_id": "" }
		car.loaded.append(TakeoutBag.of_dish(CookedDish.new(Order.new(null, GameData.random_dish(), caller), 0.9)))
	if DeliveryCar.has_van():  # With the van: a basket from across town too.
		var person: Dictionary = people[2]
		var far := { "kind": "townsfolk", "id": person["id"], "name": person.get("name", "?"), "species": person.get("species", ""), "regular_id": "", "far": true, "basket_id": "debug" }
		for i in 2:
			car.loaded.append(TakeoutBag.of_dish(CookedDish.new(Order.new(null, GameData.random_dish(), far.duplicate()), 0.9)))
	_set_open(false)
	player.set_held_item(null)
	if navigated:
		var second := Player.find(get_tree(), 1)
		car._drive(player, second if second != null else player)
		return
	car._drive(player)


# Back to no phone, and nobody's asked yet (to see the unlock again).
func _remove_phone() -> void:
	GameState.delivery_asked = false
	GameState.phone_unlocked = false
	_changed = true
	_refresh()


func _unlock_all_dishes() -> void:
	for dish in GameData.dishes:
		if not GameData.is_unlocked(dish["id"]):
			GameState.unlocks.append(dish["id"])
	GameState.unlocks_changed.emit()
	_changed = true
	_kitchen_label.text = "All %d dishes are on the menu." % GameData.dishes.size()


func _only_serve(dish_id: String) -> void:
	GameState.forced_dish = dish_id
	_kitchen_label.text = "Only %s on the menu (until you restart)." % GameData.get_dish(dish_id).get("name", dish_id) if not dish_id.is_empty() else "The whole menu again."


# In its own window: nothing here is touched (see ReelPlayer.preview).
func _play_reel() -> void:
	if _reel_picker.item_count == 0 or (_reel_process > 0 and OS.is_process_running(_reel_process)):
		return
	_reel_process = ReelPlayer.preview(_reel_picker.get_item_text(_reel_picker.selected))


func _add_label(parent: Control, text: String, font_size := 15, heading := false) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	if heading:
		label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.45))
	parent.add_child(label)
	return label


func _add_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	return row


func _add_button(parent: Control, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _car_trip() -> CarTrip:
	var found := get_tree().root.find_children("*", "CarTrip", true, false)
	return found.front() as CarTrip if not found.is_empty() else null


# Unlocked as if his invite scene had played (or locked again, so it can play again).
func _set_car_unlocked(unlocked: bool) -> void:
	var unlock := String(GameData.trips.get("car", {}).get("unlock", "cheddar_car"))
	GameState.unlocks.erase(unlock)
	if unlocked:
		GameState.unlocks.append(unlock)
	GameState.regulars.get("cheddar", {})["car_invited"] = unlocked
	GameState.unlocks_changed.emit()
	_changed = true
	_refresh()



func _town() -> Town:
	var found := get_tree().root.find_children("*", "Town", true, false)
	return found.front() as Town if not found.is_empty() else null


# Unlocked as if their invite scene had played (or locked again, so it can play again).
func _set_house_unlocked(entry: Dictionary, unlocked: bool) -> void:
	var unlock := String(entry.get("unlock", ""))
	GameState.unlocks.erase(unlock)
	if unlocked:
		GameState.unlocks.append(unlock)
	GameState.regulars.get(entry.get("regular", ""), {})["house_invited"] = unlocked
	GameState.unlocks_changed.emit()
	_changed = true
	_refresh()


func _go_to_house(regular_id: String) -> void:
	var town := _town()
	if town != null and town.house_of(regular_id) != null:
		town.house_of(regular_id).debug_send_everyone()
	_refresh()

# Cheddar's relationship at the bottom of a stage.
func _set_cheddar_stage(stage: int) -> void:
	for entry in GameData.regular_settings.get("stages", []):
		if int(entry["stage"]) == stage:
			RegularMemory.set_relationship(GameState.regulars["cheddar"], int(entry["min"]))
	_changed = true
	_refresh()
