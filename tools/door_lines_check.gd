# The doorstep delivery lines: every regular has 10 of their own for each
# friendship stage (1-4, -1, -2), all filled in with no [token] or {token} left;
# a line with a "gift" hands that keepsake over once (into decor storage) and
# is never picked again after; the keepsakes build. Run with APPDATA pointing at
# a copy of a save with an account: godot res://tools/door_lines_check.tscn
extends Node

var main: Node

func _ready() -> void:
	GameState.stage = 4
	GameState.stage_building = 4
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(3.0).timeout
	for i in 10:
		if Player.find(get_tree(), 0) != null:
			break
		await _key(KEY_ENTER, 0.1)
		await get_tree().create_timer(0.5).timeout
	await _pick_accounts()
	await get_tree().create_timer(1.0).timeout
	await get_tree().create_timer(1.0).timeout
	var bad := 0
	var chef_id := Accounts.id_of(0)
	var gift_ids := {}
	for id in ["cheddar", "evaroo", "mabel", "stitches", "zakk"]:
		for line in GameData.characters.get(id, {}).get("lines", []):
			if line.get("event", "") == "delivery_door" and line.has("gift"):
				gift_ids[String(line["gift"])] = true
	for gift in gift_ids:  # Start with none of the keepsakes.
		GameState.decor_stored.erase(gift)
		GameState.decor_placed = GameState.decor_placed.filter(func(p): return p["id"] != gift)
	for gift in gift_ids:
		var item := Decor.get_item(gift)
		var node := Decor.build(item) if not item.is_empty() else null
		if node == null:
			bad += 1
			print("DOOR FAIL keepsake ", gift, " doesn't build")
		else:
			node.free()
	for id in ["cheddar", "evaroo", "mabel", "stitches", "zakk"]:
		if not GameState.regulars.has(id):
			print("DOOR no record for ", id)
			bad += 1
			continue
		var record: Dictionary = GameState.regulars[id]
		record["introduced"] = true
		RegularMemory.learn_name(record, chef_id)  # By stage 2 they know you; [name] lines need it.
		for stage in [1, 2, 3, 4, -1, -2]:
			record["relationship"] = { 1: 10, 2: 30, 3: 60, 4: 90, -1: -10, -2: -30 }[stage]
			record["seen_lines"] = []
			var heard := {}
			var gifts_given := []
			for i in 60:
				var context := RegularMemory.dialogue_context(record, chef_id, { "dish": "Fish Stew", "restaurant": "the restaurant" })
				var line := RegularMemory.pick_line(record, "delivery_door", context)
				var text := DialoguePicker.fill(line.get("text", ""), context)
				if line.get("event", "") != "delivery_door" or text.is_empty() or "[" in text or "{" in text:
					bad += 1
					print("DOOR FAIL ", id, " stage ", stage, ": ", line.get("id", "?"), " -> ", text)
					break
				if int(line.get("conditions", {}).get("stage", 99)) != stage:
					bad += 1
					print("DOOR FAIL ", id, " stage ", stage, " picked a stage ", line.get("conditions", {}).get("stage", "?"), " line")
				if line.has("gift"):  # Picking it handed the keepsake over (RegularMemory.pick_line).
					if not Decor.owned(String(line["gift"])):
						bad += 1
						print("DOOR FAIL ", id, " said ", line["id"], " but ", line["gift"], " isn't in storage")
					gifts_given.append(line["gift"])
				heard[line["id"]] = text
			print("DOOR ", id, " stage ", stage, ": ", heard.size(), " different lines", (", gave " + ", ".join(gifts_given)) if not gifts_given.is_empty() else "", " | e.g. ", heard.values()[0])
			if heard.size() < 7:
				bad += 1
				print("DOOR FAIL ", id, " stage ", stage, " only ", heard.size(), " lines heard")
	for who in ["stitches", "cheddar", "evaroo", "mabel", "zakk"]:
		bad += _visit(chef_id, who, who == "stitches")
	bad += _birthdays(chef_id)
	bad += _townsfolk_gifts(chef_id)
	bad += _ziggy_cases(chef_id)
	for who in GameState.regulars:
		if GameData.characters.has(who) and GameData.characters[who].get("lines", []).any(func(l): return l.get("conditions", {}).has("holiday")):
			bad += _christmas(chef_id, who)
			bad += _new_year(chef_id, who)
			bad += _christmas(chef_id, who, "halloween", "2026-10-25", "2026-10-31")
			bad += _christmas(chef_id, who, "easter", "2026-04-01", "2026-04-05")
			bad += _christmas(chef_id, who, "valentines", "2027-02-10", "2027-02-14")
			bad += _christmas(chef_id, who, "dinner_time_day", "2027-04-09", "2027-04-11")
			bad += _christmas(chef_id, who, "harvest", "2027-09-19", "2027-09-22")
	for gift in gift_ids:
		if int(GameState.decor_stored.get(gift, 0)) != 1:
			bad += 1
			print("DOOR FAIL keepsake ", gift, " in storage ", GameState.decor_stored.get(gift, 0), " times")
	print("DOOR ", "ALL OK" if bad == 0 else "FAILED %d" % bad)
	get_tree().quit(0)
# Stitches' restaurant lines: every moment has at least 3 (mostly 5) for each stage, all
# filled in (as a regular who knows the chef, hot chocolate wanted, each quality).
func _visit(chef_id: String, who: String, strict: bool) -> int:
	var bad := 0
	var record: Dictionary = GameState.regulars[who]
	var date_was := GameState.date
	var bday_was: String = record.get("birthday", "")
	var chef_was: String = GameState.birthdays.get(chef_id, "")
	GameState.date = "2026-07-07"  # No holiday season, nobody's birthday.
	record["birthday"] = "07-08"
	GameState.birthdays[chef_id] = "07-08"
	RegularMemory.learn_name(record, chef_id)
	var quality_was = record.get("last_service_quality", -1.0)
	record["last_service_quality"] = 0.55  # An ordinary last meal: neither the "last time was great" nor "burnt" greeting.
	var story_was = record.get("story_part")
	if story_was != null:
		record["story_part"] = 99  # Past Mabel's storm story, which otherwise fills her eating chat.
	record["times_visited"] = maxi(int(record.get("times_visited", 0)), 5)  # Not a first visit.
	record["last_seen"] = Time.get_datetime_string_from_unix_time(GameClock.now_unix())  # Not back after time away.
	for stage in [1, 2, 3, 4, -1, -2]:
		record["relationship"] = { 1: 10, 2: 30, 3: 60, 4: 90, -1: -10, -2: -30 }[stage]
		for event in ["greeting", "seating", "drink_order", "order", "served", "eating_chat", "farewell"]:
			record["seen_lines"] = []
			var heard := {}
			for quality in ([0.9, 0.5, 0.2] if event == "served" else [0.6]):
				for i in (8 if event == "served" else 16):
					var context := RegularMemory.dialogue_context(record, chef_id, { "dish": "Fish Stew", "drink": "Lemonade", "wants_favorite": true, "served_quality": quality })
					var line := RegularMemory.pick_line(record, event, context)
					var text := DialoguePicker.fill(line.get("text", ""), context)
					if line.is_empty() or "[" in text or "{" in text:
						bad += 1 if strict or not line.is_empty() else 0
						print("DOOR FAIL ", who, " ", event, " stage ", stage, ": ", line.get("id", "none"), " -> ", text)
						break
					if line.has("gift") and not Decor.owned(String(line["gift"])):
						bad += 1
						print("DOOR FAIL ", who, " ", line["id"], " didn't give ", line["gift"])
					heard[DialoguePicker.line_key(line)] = text
			print("DOOR VISIT ", who, " ", event, " stage ", stage, ": ", heard.size(), " lines")
			if strict and heard.size() < 3:
				bad += 1
				print("DOOR FAIL ", who, " ", event, " stage ", stage, " only ", heard.size())
	record["last_service_quality"] = quality_was
	if story_was != null:
		record["story_part"] = story_was
	GameState.date = date_was
	record["birthday"] = bday_was
	GameState.birthdays[chef_id] = chef_was
	return bad


# Birthdays: on Stitches' own he always comes and says his birthday lines (and
# hands over his little cake); on the chef's, his greeting is for them.
func _birthdays(chef_id: String) -> int:
	var bad := 0
	var record: Dictionary = GameState.regulars["stitches"]
	var today := GameClock.calendar_date().substr(5)
	var was: String = record.get("birthday", "")
	var chef_was: String = GameState.birthdays.get(chef_id, "")
	record["relationship"] = 60
	record["birthday"] = today
	record["last_seen"] = Time.get_datetime_string_from_unix_time(GameClock.now_unix() - 3 * 86400)  # Not in yet today.
	GameState.birthdays[chef_id] = "01-01" if today != "01-01" else "01-02"
	for i in 5:
		if not "stitches" in VisitSchedule.choose():
			bad += 1
			print("DOOR FAIL birthday: Stitches wasn't picked to come on his birthday")
			break
	for event in ["greeting", "served", "farewell"]:
		record["seen_lines"] = []
		var heard := {}
		for i in 12:
			var context := RegularMemory.dialogue_context(record, chef_id, { "dish": "Fish Stew", "served_quality": 0.8 })
			var line := RegularMemory.pick_line(record, event, context)
			if not line.get("conditions", {}).get("own_birthday", false):
				bad += 1
				print("DOOR FAIL birthday ", event, ": ", line.get("id", "none"))
				break
			heard[line["id"]] = DialoguePicker.fill(line["text"], context)
		print("DOOR birthday ", event, ": ", heard.size(), " lines, e.g. ", heard.values()[0] if not heard.is_empty() else "")
	if not Decor.owned("stitches_little_cake"):
		bad += 1
		print("DOOR FAIL birthday: no little cake")
	record["birthday"] = "01-01" if today != "01-01" else "01-02"
	GameState.birthdays[chef_id] = today
	record["seen_lines"] = []
	var heard := {}
	for i in 12:
		var context := RegularMemory.dialogue_context(record, chef_id)
		var line := RegularMemory.pick_line(record, "greeting", context)
		if not line.get("conditions", {}).get("chef_birthday", false):
			bad += 1
			print("DOOR FAIL chef birthday greeting: ", line.get("id", "none"))
			break
		heard[line["id"]] = DialoguePicker.fill(line["text"], context)
	print("DOOR chef birthday greeting: ", heard.size(), " lines, e.g. ", heard.values()[0] if not heard.is_empty() else "")
	if not Decor.owned("stitches_coat_button"):
		bad += 1
		print("DOOR FAIL chef birthday: no coat button")
	record["birthday"] = was
	GameState.birthdays[chef_id] = chef_was
	return bad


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


# A regular's Christmas lines: in the weeks before he talks about Christmas at
# every moment, and on the day he greets you for it and hands over his stocking.
func _christmas(chef_id: String, who: String, holiday := "christmas", season_date := "2026-12-15", day_date := "2026-12-25") -> int:
	if not GameData.characters[who]["lines"].any(func(l): return l.get("conditions", {}).get("holiday_day", "") == holiday):
		return 0
	var bad := 0
	var record: Dictionary = GameState.regulars[who]
	var date_was := GameState.date
	var bday_was: String = record.get("birthday", "")
	var chef_was: String = GameState.birthdays.get(chef_id, "")
	var opened_was := GameState.opened_on
	GameState.opened_on = "2020-01-01"  # Open for years: Dinner Time Day (the anniversary) counts.
	record["birthday"] = "07-07"
	GameState.birthdays[chef_id] = "07-07"
	record["last_seen"] = Time.get_datetime_string_from_unix_time(GameClock.now_unix())  # Not back from a long time away.
	record["times_visited"] = maxi(int(record.get("times_visited", 0)), 5)  # Not a first visit.
	record["relationship"] = 60
	GameState.date = season_date
	for event in ["greeting", "served", "farewell"]:
		record["seen_lines"] = []
		var heard := {}
		for i in 12:
			var context := RegularMemory.dialogue_context(record, chef_id, { "dish": "Fish Stew", "served_quality": 0.8 })
			var line := RegularMemory.pick_line(record, event, context)
			if not holiday in [line.get("conditions", {}).get("holiday", ""), line.get("conditions", {}).get("holiday_ahead", "")]:
				bad += 1
				print("DOOR FAIL ", holiday, " season ", who, " ", event, ": ", line.get("text", "none"))
				break
			heard[line["id"]] = line["text"]
		print("DOOR ", who, " ", holiday, " season ", event, ": ", heard.size(), " lines")
	GameState.date = day_date
	for event in ["greeting", "farewell"]:
		record["seen_lines"] = []
		var context := RegularMemory.dialogue_context(record, chef_id)
		var line := RegularMemory.pick_line(record, event, context)
		var conditions: Dictionary = line.get("conditions", {})
		var gift_given: bool = GameData.characters[who]["lines"].any(func(l): return l.has("gift") and l.get("conditions", {}).get("holiday_day", "") == holiday and Decor.owned(l["gift"]))
		var fits: bool = conditions.get("holiday_day", "") == holiday or (gift_given and conditions.get("holiday", "") == holiday)  # (Once the day's gift is given, the season's lines.)
		if not fits or conditions.get("holiday_ahead", "") == holiday:  # Never "when it comes" on the day.
			bad += 1
			print("DOOR FAIL ", holiday, " day ", who, " ", event, ": ", line.get("text", "none"))
		else:
			print("DOOR ", who, " ", holiday, " day ", event, ": ", line["text"])
	for l in GameData.characters[who]["lines"]:
		if l.has("gift") and l.get("conditions", {}).get("holiday_day", "") == holiday and not Decor.owned(l["gift"]):
			bad += 1
			print("DOOR FAIL christmas: ", who, " never gave ", l["gift"])
	GameState.date = date_was
	record["birthday"] = bday_was
	GameState.birthdays[chef_id] = chef_was
	GameState.opened_on = opened_was
	return bad


# New Year's: a regular with New Year lines greets and says goodbye with them
# on Dec 31, and greets you for it on Jan 1.
func _new_year(chef_id: String, who: String) -> int:
	var bad := 0
	var record: Dictionary = GameState.regulars[who]
	if not GameData.characters[who]["lines"].any(func(l): return "new_years_day" in [l.get("conditions", {}).get("holiday", ""), l.get("conditions", {}).get("holiday_ahead", "")]):
		return 0
	var date_was := GameState.date
	var bday_was: String = record.get("birthday", "")
	var chef_was: String = GameState.birthdays.get(chef_id, "")
	record["birthday"] = "07-07"
	GameState.birthdays[chef_id] = "07-07"
	record["relationship"] = 60
	record["times_visited"] = maxi(int(record.get("times_visited", 0)), 5)
	record["last_seen"] = Time.get_datetime_string_from_unix_time(GameClock.now_unix())
	for check in [["2026-12-31", "greeting", "holiday"], ["2026-12-31", "farewell", "holiday"], ["2027-01-01", "greeting", "holiday_day"]]:
		GameState.date = check[0]
		record["seen_lines"] = []
		var line := RegularMemory.pick_line(record, check[1], RegularMemory.dialogue_context(record, chef_id))
		if line.get("conditions", {}).get(check[2], "") != "new_years_day" and not (check[2] == "holiday" and line.get("conditions", {}).get("holiday_ahead", "") == "new_years_day"):
			bad += 1
			print("DOOR FAIL new year ", who, " ", check, ": ", line.get("text", "none"))
		else:
			print("DOOR ", who, " new year ", check[0], " ", check[1], ": ", line["text"])
	GameState.date = date_was
	record["birthday"] = bday_was
	GameState.birthdays[chef_id] = chef_was
	return bad


# Townsfolk holiday lines that hand you something ({ "text", "gift" } in their
# talk "seasons"): on the day they say it and the keepsake lands in storage.
func _townsfolk_gifts(chef_id: String) -> int:
	var bad := 0
	var dates := { "christmas": "12-25", "valentines": "02-14" }
	var chef_was: String = GameState.birthdays.get(chef_id, "")
	for entry in GameData.townsfolk:
		var who: String = entry["id"]
		var seasons: Dictionary = GameData.get_townsfolk(who).get("talk", {}).get("seasons", {})
		for key in seasons:
			if not seasons[key] is Dictionary:
				continue
			GameClock._offset_days = 0
			var today := GameClock.calendar_date()
			if key == "chef_birthday":
				GameState.birthdays[chef_id] = today.substr(5)
			else:
				GameState.birthdays[chef_id] = "07-07"
				var target := Time.get_unix_time_from_datetime_string("%s-%sT12:00:00" % [today.left(4), dates[key]])
				var now := Time.get_unix_time_from_datetime_string(today + "T12:00:00")
				if target < now:
					target = Time.get_unix_time_from_datetime_string("%d-%sT12:00:00" % [int(today.left(4)) + 1, dates[key]])
				GameClock._offset_days = roundi((target - now) / 86400.0)
			TownsfolkTalk._state(who).erase("holiday_said")
			var said := TownsfolkTalk._season_line(who, chef_id, TownsfolkTalk.context(who, chef_id))
			if said != seasons[key]["text"] or not Decor.owned(seasons[key]["gift"]):
				bad += 1
				print("DOOR FAIL townsfolk gift ", who, " ", key, " on ", GameClock.calendar_date(), ": '", said, "' owned=", Decor.owned(seasons[key]["gift"]))
			else:
				print("DOOR townsfolk gift ", who, " ", key, ": ", seasons[key]["gift"])
	# The simpler townsfolk ("lines", no talk block): their host-stand line on Christmas.
	GameState.birthdays[chef_id] = "07-07"
	GameClock._offset_days = 0
	var day := GameClock.calendar_date()
	var xmas := Time.get_unix_time_from_datetime_string(day.left(4) + "-12-25T12:00:00")
	var from := Time.get_unix_time_from_datetime_string(day + "T12:00:00")
	if xmas < from:
		xmas = Time.get_unix_time_from_datetime_string("%d-12-25T12:00:00" % (int(day.left(4)) + 1))
	GameClock._offset_days = roundi((xmas - from) / 86400.0)
	for entry in GameData.townsfolk:
		var holidays: Dictionary = entry.get("lines", {}).get("holidays", {})
		if holidays.is_empty():
			continue
		var said := Townsfolk.line(entry["id"], "host_stand", {}, chef_id)
		if not said in holidays["christmas"]["host_stand"]:
			bad += 1
			print("DOOR FAIL townsfolk christmas host stand ", entry["id"], ": ", said)
		else:
			print("DOOR townsfolk christmas ", entry["id"], ": ", said)
	GameClock._offset_days = 0
	GameState.birthdays[chef_id] = chef_was
	return bad


# Ziggy's cases: a clue each visit, then case closed with its evidence.
func _ziggy_cases(chef_id: String) -> int:
	var bad := 0
	var cases: Array = GameData.get_townsfolk("ziggy").get("talk", {}).get("cases", [])
	var state := TownsfolkTalk._state("ziggy")
	state.erase("case")
	for c in cases:
		for part in c["parts"]:
			var said := TownsfolkSpecials.case_note("ziggy", TownsfolkTalk.context("ziggy", chef_id))
			if not String(said.get("text", "")).ends_with(part):
				bad += 1
				print("DOOR FAIL ziggy clue: '", said.get("text", ""), "'")
			if not TownsfolkSpecials.case_note("ziggy", {}).is_empty():
				bad += 1
				print("DOOR FAIL ziggy told two clues in one visit")
			state["visits"] = int(state.get("visits", 0)) + 1
		var closed := TownsfolkSpecials.case_note("ziggy", TownsfolkTalk.context("ziggy", chef_id))
		state["visits"] = int(state.get("visits", 0)) + 1
		if closed.get("text", "") != TownsfolkTalk.fill(c["solved"], TownsfolkTalk.context("ziggy", chef_id)) or not Decor.owned(c["gift"]):
			bad += 1
			print("DOOR FAIL ziggy case ", c["title"], ": '", closed.get("text", ""), "' owned=", Decor.owned(c["gift"]))
		else:
			print("DOOR ziggy case closed: ", c["title"], " -> ", c["gift"])
	if not TownsfolkSpecials.case_note("ziggy", {}).is_empty():
		bad += 1
		print("DOOR FAIL ziggy has a case after all are closed")
	return bad
