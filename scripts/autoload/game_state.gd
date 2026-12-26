# GameState (autoload): the restaurant's progress. Money, today's restaurant
# day and how far through it we are (which meal, who's been in), the upgrades
# bought, what each regular remembers, and a record of every customer served
# today (for the end-of-day summary). Loads the save file on startup and saves
# as the day goes, so quitting mid-day carries on where it left off.
extends Node

signal money_changed(money: int)
signal unlocks_changed  # A big moment reward or a dish was unlocked (or the debug panel cleared them).
signal upgrades_changed  # An upgrade was bought (or the debug panel cleared them).

const SAVE_VERSION := 6
# phase_info(NIGHT) is the night shift's settings. Saves before version 6 kept
# the day's phase here as a meal index, NIGHT or CLOSED (see DayCycle).
const NIGHT := 98
const CLOSED := 99
const SERVICE_HISTORY_DAYS := 30  # More than data/rating.json is ever likely to ask for.

var money := 0
# What the players named their restaurant and the color it's written in (on the
# sign, and when regulars say it). Empty until named on the start screen.
var restaurant_name := ""
var restaurant_color := "#d1453b"
# The restaurant day of the current (or last) day open, e.g. "2026-10-27" (see
# GameClock.today), and how many days the restaurant has opened (1 = the first).
var date := ""
var day_number := 0
# The restaurant day it first opened (for holidays like Dinner Time Day that
# wait for a year open: EventCalendar). Older saves work it out on load.
var opened_on := ""
# How hard it is: an id from data/difficulty.json (easy, normal or hard). See difficulty_value.
var difficulty := "normal"
# Today's customers, one list per meal: { regular: id } or { walk_in: true }
# (see DayPlan), and which of this meal's are done (their indexes), so a day
# picked up again doesn't send them twice.
var day_plan := { "date": "", "phases": [] }
var phase_done: Array = []
# Ids of upgrades bought (see data/upgrades.json), in the order they were bought.
var upgrades: Array[String] = []
# One entry per customer served today:
# { species, regular, dish, drink?, price, quality, wait_seconds, satisfaction, reaction, payment }
# (price: the menu price of everything they had, so payment above it is the tip).
var services_today: Array[Dictionary] = []
# What each chef did today, for the summary: account id -> { chopped, cooked, served, cleaned }.
var chef_actions_today: Dictionary = {}
var facts_seen: Dictionary = {}  # Chef's tips: how many of a recipe's facts have come up, and which steps' tips (see CookFacts).
# Regular id -> that regular's current record (see GameData.regulars). Only the
# memory fields (GameData.memory_fields) are saved; the profile (name, tastes...)
# always comes from their character file, so editing it still takes effect.
# known_players and served_by use account ids (see Accounts).
var regulars: Dictionary = {}
# The named walk-ins: who's in town, who they've met (see Townsfolk).
var townsfolk: Dictionary = {}
# Regular ids the debug panel asked to visit next, in order. Not saved.
var forced_visitors: Array[String] = []
# Debug panel's "Birthday visit": regulars whose next visit counts as their birthday (a cake ticket once they sit). Not saved.
var forced_birthdays: Array[String] = []
# Debug panel: the next regular who can asks "What do you recommend?" / "Surprise me". Not saved.
var force_pick_for_me := false
# Moober Treats orders waiting on the chefs' phones, oldest first: { kind, id }
# (see MooberOrders, PhoneCalls). Saved, so they keep until someone views them.
var app_orders: Array = []
# Debug panel: who rings the phone next (a caller or regular id). Not saved.
var forced_caller := ""
# Rewards from big moment scenes, e.g. "patchwork_apron", "mabel_bell" (see
# data/scenes.json), and the ids of dishes bought in the shop or unlocked by a
# scene (see GameData.is_unlocked). Just flags for now. Saved.
var unlocks: Array[String] = []
# Debug panel: a big moment scene to play at closing today, whatever its trigger. Not saved.
var forced_scene := ""
# The phone: a townsfolk asked "Do you deliver?" (on day 3+, see data/service.json),
# so the next morning the phone is on the wall. Until then there are no phone
# orders and no night shift. Saved.
var delivery_asked := false
var phone_unlocked := false
var phone_news := false  # The phone went up this morning: say so once the day starts. Not saved.
# The restaurant's stage (see Stages, data/stages.json): the one built, and
# the one the crew builds tonight (0 when none). Saved.
var stage := 1
var stage_building := 0
var stage_news := false  # A stage was finished overnight: announce it once the day starts. Not saved.
var crew_came := false  # The construction crew came by tonight to say they'd build it (StageFlow). Saved.
var stage_welcomed := {}  # Character id -> the highest stage they've said their welcome line for (StageFlow). Saved.
var garden: Array = []  # The kitchen garden's beds (KitchenGarden): { crop, grown, watered_on } or {}. Saved.
var party := {}  # Today's (or the last) party booked upstairs (PartyBookings). Saved.
var party_photos: Array = []  # Every party's photo: { date, host, guests: [ids] } (PartyRoom). Saved.
var guest_book: Array = []  # Out-of-town visitors' entries, oldest first: { name, town, species, dish, line, day, date, postcard? } (GuestBook). Saved.
var postcards_due: Array = []  # Postcards on their way: { entry (index in guest_book), day (GameState.day_number it arrives) }. Saved.
var bus_last_day := -1  # The day the visitors' bus last came (BusVisitors): once a day at most. Saved.
var famous_visits: Array = []  # Each season's famous guest (FamousGuests): { id, season (e.g. "spring-2027"), quality (-1 never served), day }. Saved.
var cooking_class := {}  # The last cooking class: { date, done } (CookingClass). Saved.
var apprentice := {}  # The apprentice's training and the party: { started, days, last_day, growth, scolds_in_row, mishaps_today, trained, party_done, photos } (Apprentice). Saved.
var away_days := 0  # Restaurant days missed between the last day open and today (set as the day opens; the apprentice ran them once she's trained).
var cafe := {}  # The 24-Hour Café: { case: { pastry id: count }, told_open, served } (Cafe). Saved.
var tv_show := {}  # The last TV show: { date, started?, done?, viewers?, buzz_day?, buzz? } (TvShow). Saved.
var makeover := ""  # Stage 5's signature look, a key of data/makeovers.json ("" not picked yet) (Makeover). Saved.
var star_letter_read := ""  # The date the star letter was last read (StageFlow): it shows once. Saved.
var town_news: Array[String] = []  # Townsfolk who moved in or away this morning, said once the day starts. Not saved.
# Tonight's night shift: how many calls it gets (picked when it starts) and how
# many have rung so far. Saved, so a night picked up again doesn't start over.
var night_calls_total := 0
var night_calls_used := 0
var menu_written_meal := -1  # Which of today's meals has its menu up on the chalkboard (MenuBoard).
# Each chef's birthday, by account id: "MM-DD", or "" if they'd rather not say
# (then they aren't asked again). Asked on their first day; see EventCalendar. Saved.
var birthdays: Dictionary = {}
# Debug panel: a dish id that's the only thing on the menu (e.g. to test its recipe). Not saved.
var forced_dish := ""
# Which half of the world the players are in, for the seasons (see
# GameClock.season): "north" or "south". Saved.
var hemisphere := "north"
# The kitchen's pantry: what the chefs caught or gathered after hours, by item
# id (a fish id...) -> how many. Dishes that need them take from it (see
# Pantry). Never sold for money. Saved.
var pantry: Dictionary = {}
# The Fish Log, by fish id: { caught, biggest_cm, biggest_by, first_date,
# first_by, by: { account id: count } } (account ids; dates are restaurant
# days). Saved.
var fish_log: Dictionary = {}
# The Forage Log, by item id: { found, first_date, first_by, by: { account id:
# count } }. Saved.
var forage_log: Dictionary = {}
# Collection sets finished (CollectionSets), their keepsakes given. Saved.
var sets_done: Array = []
# The radio's station (Radio, data/radio.json): "" is the hour's song. Saved.
var radio_station := ""
# Decor sets every piece of which has been out at once (Decor.check_sets): announced once each. Saved.
var decor_sets_done: Array = []
# Today's foraging: { date (the restaurant day), picked: [spot indexes],
# salt (the debug panel's re-roll) }. A new day starts it fresh. Saved.
var forage_today: Dictionary = {}
# How many times the chefs have gone to the beach in Cheddar's car (the drive
# can be skipped after a few). Saved.
var car_trips := 0
# The restaurant day Cheddar last drove off after bringing everyone home: he
# doesn't come back until the next day. Saved.
var cheddar_left_on := ""
# Something a regular hid in the restaurant (a line with "hides"): { item, seat
# (the chair's node name), found }. Empty until they hide it. Saved.
var hidden_secret: Dictionary = {}
# Today's house visits: { date (the restaurant day), visited: [regular ids],
# gift_points: { regular id: friendship from gifts today } }. A new day starts
# it fresh (see Town.today). Saved.
var house_day: Dictionary = {}
var staff_days: Dictionary = {}  # Hired helper id -> { days (they've come in), last (date) } (see Staff).
var guided: Array = []  # Account ids done with the Guide's arrow (after their first customer, or a whole shift); it's only shown to new chefs.
var guide_old_save := false  # Loaded from before the guide: the Guide counts everyone already here as shown.
# The first evening's walk-through (Guide): account id -> the after-hours things
# they've done ("shop", "fish", "forage"), with "all" once it's over for them.
var evening_learned: Dictionary = {}
var evening_old_save := false  # Loaded from before it: everyone already here counts as shown.
# The star rating (see Rating): the stars earned, the average satisfaction of
# each recent day open (oldest first), the day the critic last came, whether
# they've earned a star that's given out at closing, and the restaurant day the
# last star was. Saved.
var stars := 1
var service_history: Array = []
var critic_last_day := 0
var star_earned := false
var star_awarded_on := ""
var forced_critic := false  # Debug panel: the critic comes in next. Not saved.
var burner_tip := {}  # A regular told you to turn the left burner down (a line with "burner_tip"): that line, till a chef does it at a stove. Not saved.
# Decor bought (see Decor): how many of each id are in storage, and what's
# placed: { id, x, z, turn, spot }. Saved.
var decor_stored: Dictionary = {}
var decor_placed: Array = []
# Debug panel: pretend it's this season ("" = the real one) or hour block
# outdoors (for fishing), and the fish that bites on the next cast. Not saved.
var debug_season := ""
var debug_hour_block := ""
var debug_outings := {}  # Debug (not saved): outing id -> true/false, forcing whether it happens today (Outings).
var forced_fish := ""


func _ready() -> void:
	reset_regulars()
	SaveGame.load_game()


# Closing the window mid-day keeps everything since the last save: what
# regulars remember (a rude reply, a new friend, a letter on its way),
# app orders, money, which meal it is and who's been in. A brand-new game that
# was never named doesn't get a save file.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and (SaveGame.has_save() or not restaurant_name.is_empty()):
		SaveGame.save_game()


# Back to the starting regulars from their character files.
func reset_regulars() -> void:
	regulars.clear()
	for record in GameData.regulars:
		reset_regular(record["id"])


# One regular back to how their character file starts them (debug panel).
func reset_regular(regular_id: String) -> void:
	for record in GameData.regulars:
		if record["id"] == regular_id:
			regulars[regular_id] = record.duplicate(true)
			_whole_number_counters(regulars[regular_id])


# The restaurant is opening (or reopening): on a new restaurant day it starts
# again at the first meal with a fresh plan; the same day carries on where it
# was, including after closing (then it's After Hours, see DayCycle).
func begin_day() -> void:
	var today := GameClock.today()
	if today == date:
		return
	KitchenGarden.grow_overnight(date)  # Beds watered yesterday grow a day.
	away_days = 0
	if date.length() >= 10:  # Days nobody opened up, between the last day and today.
		away_days = maxi(0, roundi((Time.get_unix_time_from_datetime_string(today.left(10) + "T12:00:00") - Time.get_unix_time_from_datetime_string(date.left(10) + "T12:00:00")) / 86400.0) - 1)
	Apprentice.cover_missed_days(away_days)  # Once she's trained, she ran them.
	date = today
	day_number += 1
	if opened_on.is_empty():
		opened_on = today
	if stage_building > stage:  # The crew worked through the night.
		stage = stage_building
		stage_news = true
		crew_came = false
		Decor.settle_on_grid()  # The new seating takes room: floor decor in its way moves aside or goes into storage.
	stage_building = 0
	DayCycle.start_day()
	phase_done.clear()
	menu_written_meal = -1
	night_calls_total = 0
	night_calls_used = 0
	if delivery_asked and not phone_unlocked:
		phone_unlocked = true
		phone_news = true
	services_today.clear()
	chef_actions_today.clear()
	# After Hours goes by the real date too, but a new day forced on the same
	# date (debug) should still regrow the forage, reopen the houses and bring Cheddar back.
	forage_today = {}
	house_day = {}
	cheddar_left_on = ""
	ServiceStreak.reset()
	LineBag.reset()
	town_news = Townsfolk.rotate(day_number)
	replan_today()


# They did one of the evening walk-through's things (see Guide), or "all".
func learn_evening(account_id: String, what: String) -> void:
	if account_id.is_empty():
		return
	var done: Array = evening_learned.get_or_add(account_id, [])
	if not what in done:
		done.append(what)


func knows_evening(account_id: String, what := "all") -> bool:
	return what in evening_learned.get(account_id, [])


func mark_guided(account_id: String) -> void:
	if not account_id.is_empty() and not account_id in guided:
		guided.append(account_id)


# The day's over: on to the summary (built from today's services, and kept by
# DayCycle to reopen after hours). Saves, so quitting from the summary keeps it.
func close_day(summary: Dictionary) -> void:
	Medals.award(summary)
	for account_id in chef_actions_today:
		mark_guided(account_id)
	if int(summary.get("customers_served", 0)) > 0:
		service_history.append(float(summary.get("average_satisfaction", 0.0)))
		service_history = service_history.slice(-SERVICE_HISTORY_DAYS)
	services_today.clear()
	chef_actions_today.clear()
	DayCycle.to_summary(summary)


# Customer `index` of this meal's list (see todays_plan) is done, and saved.
func mark_done(index: int) -> void:
	if index >= 0 and not index in phase_done:
		phase_done.append(index)
		SaveGame.save_game()


# How many meals a day has (data/day.json).
static func phase_count() -> int:
	return GameData.day_settings.get("phases", []).size()


# The meal's settings from data/day.json (the night shift's for NIGHT, {} for CLOSED).
static func phase_info(index: int) -> Dictionary:
	if index == NIGHT:
		return GameData.day_settings.get("night", { "name": "Night" })
	var phases: Array = GameData.day_settings.get("phases", [])
	return phases[index] if index >= 0 and index < phases.size() else {}


# Count one thing a player did this shift, e.g. record_chef_action(1, "cooked").
func record_chef_action(player_index: int, action: String) -> void:
	var account_id := Accounts.id_of(player_index)
	if account_id.is_empty():
		return
	var actions: Dictionary = chef_actions_today.get_or_add(account_id, {})
	actions[action] = actions.get(action, 0) + 1


func add_money(amount: int) -> void:
	money += amount
	money_changed.emit(money)


func has_upgrade(upgrade_id: String) -> bool:
	return upgrade_id in upgrades


# Spend money on an upgrade and save. Returns false if it's owned, not in the shop yet, or too pricey.
func buy_upgrade(upgrade_id: String) -> bool:
	var upgrade := GameData.get_upgrade(upgrade_id)
	if upgrade.is_empty() or has_upgrade(upgrade_id) or not GameData.in_stock(upgrade_id) or money < upgrade["price"]:
		return false
	upgrades.append(upgrade_id)
	add_money(-int(upgrade["price"]))
	upgrades_changed.emit()
	SaveGame.save_game()
	return true


# Pay for the next stage: the crew builds it overnight. False if it can't be
# bought yet (see Stages.why_not).
func buy_stage() -> bool:
	var record := Stages.next()
	if not Stages.why_not(record).is_empty():
		return false
	stage_building = int(record["stage"])
	add_money(-int(record.get("fee", 0)))
	SaveGame.save_game()
	return true


# Spend a shop dish's unlock_cost to put it on the menu, and save. Returns
# false if it isn't sold (or not yet), is already unlocked, or is too pricey.
func buy_dish(dish_id: String) -> bool:
	var dish := GameData.get_dish(dish_id)
	if dish.get("unlock", "") != "upgrade" or GameData.is_unlocked(dish_id) or not GameData.in_stock(dish_id) or money < int(dish["unlock_cost"]):
		return false
	unlocks.append(dish_id)
	unlocks_changed.emit()
	add_money(-int(dish["unlock_cost"]))
	SaveGame.save_game()
	return true


# Same for a drink from the shop.
func buy_drink(drink_id: String) -> bool:
	var drink := GameData.get_drink(drink_id)
	if drink.get("unlock", "") != "upgrade" or GameData.is_unlocked(drink_id) or not GameData.in_stock(drink_id) or money < int(drink["unlock_cost"]):
		return false
	unlocks.append(drink_id)
	unlocks_changed.emit()
	add_money(-int(drink["unlock_cost"]))
	SaveGame.save_game()
	return true


# Spend money on one decor item from today's shop, into storage, and save.
func buy_decor(item_id: String) -> bool:
	var item := Decor.get_item(item_id)
	if item.is_empty() or money < int(item["price"]) or not Decor.stock().any(func(i): return i["id"] == item_id):
		return false
	decor_stored[item_id] = int(decor_stored.get(item_id, 0)) + 1
	add_money(-int(item["price"]))
	SaveGame.save_game()
	return true


# One out of storage and into the room (spot -1: on the floor at x, z).
# Wall decor also says which wall (DecorWalls) and how high its middle is.
func decor_place(item_id: String, x: float, z: float, turn: int, spot: int, wall := "", y := 0.0) -> void:
	decor_stored[item_id] = int(decor_stored.get(item_id, 0)) - 1
	var placed := { "id": item_id, "x": x, "z": z, "turn": turn, "spot": spot }
	if not wall.is_empty():
		placed["wall"] = wall
		placed["y"] = y
	decor_placed.append(placed)
	Decor.check_sets()  # The last piece of a set: said once.


# Placed decor `index` back into storage.
func decor_take_back(index: int) -> void:
	var id: String = decor_placed[index]["id"]
	decor_stored[id] = int(decor_stored.get(id, 0)) + 1
	decor_placed.remove_at(index)


# What owned upgrades add to a number, e.g. upgrade_bonus("patient_seconds").
# Keys: chops, patient_seconds, tip_percent.
func upgrade_bonus(key: String) -> float:
	var total := 0.0
	for upgrade_id in upgrades:
		total += GameData.get_upgrade(upgrade_id).get("bonus", {}).get(key, 0.0)
	return total + MusicCorner.bonus(key) + EventNights.bonus(key)  # Music night (stage 4): more patient, bigger tips while someone plays; event night (stage 5): bigger tips.


# What owned upgrades scale a number by, e.g. upgrade_multiplier("stir_speed").
# Keys: stir_window (the stirring close-up), stir_speed (the timing minigame), arrival_interval.
func upgrade_multiplier(key: String) -> float:
	var factor := 1.0
	for upgrade_id in upgrades:
		factor *= GameData.get_upgrade(upgrade_id).get("multiplier", {}).get(key, 1.0)
	return factor


# What every price is multiplied by when someone pays: data/service.json
# pay_scale, and more or less for the difficulty.
func pay_scale() -> float:
	return float(GameData.service.get("pay_scale", 1.0)) * difficulty_value("pay")


# A number from the difficulty level being played (data/difficulty.json), e.g.
# difficulty_value("closeup_pace"); 1.0 if it doesn't set it.
func difficulty_value(key: String) -> float:
	for level in GameData.difficulty.get("levels", []):
		if level["id"] == difficulty:
			return float(level.get(key, 1.0))
	return 1.0


# Whether Hard can be picked: once hard_unlock_day is done.
func hard_unlocked() -> bool:
	return day_number >= int(GameData.difficulty.get("hard_unlock_day", 7))


# Pick a difficulty (by id) and save. Hard only once it's unlocked.
func set_difficulty(level_id: String) -> void:
	if level_id == "hard" and not hard_unlocked():
		return
	difficulty = level_id
	SaveGame.save_game()


# Today's customers, one list per meal, planning (and saving) them on the first ask.
func todays_plan() -> Array:
	if day_plan["date"] != date:
		replan_today()
	return day_plan["phases"]


# A fresh plan for today, e.g. from the debug panel. Regulars already in today
# aren't sent again (CustomerManager skips them).
func replan_today() -> void:
	day_plan = { "date": date, "phases": DayPlan.plan() }
	phase_done.clear()
	SaveGame.save_game()


func record_service(service: Dictionary) -> void:
	services_today.append(service)


func earnings_today() -> int:
	var total := 0
	for service in services_today:
		total += service["payment"]
	return total


# Everything that needs saving, as plain JSON-friendly data.
func to_save_data() -> Dictionary:
	var regular_memory := {}
	for id in regulars:
		var memory := {}
		for field in GameData.memory_fields(id):
			memory[field] = regulars[id][field]
		regular_memory[id] = memory
	return {
		"version": SAVE_VERSION,
		"saved_at": Time.get_datetime_string_from_system(true),
		"money": money,
		"restaurant_name": restaurant_name,
		"restaurant_color": restaurant_color,
		"date": date,
		"day_number": day_number,
		"opened_on": opened_on,
		"difficulty": difficulty,
		"day_cycle": DayCycle.to_save_data(),
		"phase_done": phase_done,
		"day_plan": day_plan,
		"services_today": services_today,
		"chef_actions_today": chef_actions_today,
		"facts_seen": facts_seen,
		"upgrades": upgrades,
		"stage": stage,
		"stage_building": stage_building,
		"crew_came": crew_came,
		"stage_welcomed": stage_welcomed,
		"star_letter_read": star_letter_read,
		"party": party,
		"party_photos": party_photos,
		"guest_book": guest_book,
		"postcards_due": postcards_due,
		"bus_last_day": bus_last_day,
		"famous_visits": famous_visits,
		"cooking_class": cooking_class,
		"apprentice": apprentice,
		"cafe": cafe,
		"tv_show": tv_show,
		"makeover": makeover,
		"garden": garden,
		"app_orders": app_orders,
		"unlocks": unlocks,
		"delivery_asked": delivery_asked,
		"phone_unlocked": phone_unlocked,
		"night_calls_total": night_calls_total,
		"guided": guided,
		"evening_learned": evening_learned,
		"night_calls_used": night_calls_used,
		"menu_written_meal": menu_written_meal,
		"birthdays": birthdays,
		"hemisphere": hemisphere,
		"pantry": pantry,
		"fish_log": fish_log,
		"forage_log": forage_log,
		"sets_done": sets_done,
		"radio_station": radio_station,
		"decor_sets_done": decor_sets_done,
		"forage_today": forage_today,
		"car_trips": car_trips,
		"cheddar_left_on": cheddar_left_on,
		"hidden_secret": hidden_secret,
		"house_day": house_day,
		"staff_days": staff_days,
		"regulars": regular_memory,
		"townsfolk": townsfolk,
		"stars": stars,
		"service_history": service_history,
		"critic_last_day": critic_last_day,
		"star_earned": star_earned,
		"star_awarded_on": star_awarded_on,
		"decor_stored": decor_stored,
		"decor_placed": decor_placed,
	}


# Restore from to_save_data(). Missing values keep their defaults, and regulars
# without a character file any more are ignored.
func apply_save_data(data: Dictionary) -> void:
	money = int(data.get("money", money))
	restaurant_name = data.get("restaurant_name", restaurant_name)
	restaurant_color = data.get("restaurant_color", restaurant_color)
	date = data.get("date", date)  # Saves from before real dates had a "day" number instead; it's dropped.
	day_number = int(data.get("day_number", day_number))
	opened_on = String(data.get("opened_on", ""))
	if opened_on.is_empty() and date.length() >= 10 and day_number > 0:  # From before it was kept: as if opened every day since.
		opened_on = Time.get_date_string_from_unix_time(Time.get_unix_time_from_datetime_string(date.left(10) + "T12:00:00") - (day_number - 1) * 86400)
	difficulty = String(data.get("difficulty", "normal"))
	stage = int(data.get("stage", 1))
	stage_building = int(data.get("stage_building", 0))
	crew_came = bool(data.get("crew_came", false))
	stage_welcomed = {}
	var welcomed = data.get("stage_welcomed", {})
	if welcomed is Dictionary:
		for id in welcomed:
			stage_welcomed[String(id)] = int(welcomed[id])
	if not data.has("stage_welcomed"):  # A save from before the welcome lines: everyone's seen the place as it is.
		stage_welcomed["*"] = stage
	star_letter_read = String(data.get("star_letter_read", ""))
	party = data.get("party", {}) if data.get("party", {}) is Dictionary else {}
	party_photos = data.get("party_photos", []) if data.get("party_photos", []) is Array else []
	guest_book = data.get("guest_book", []) if data.get("guest_book", []) is Array else []
	postcards_due = data.get("postcards_due", []) if data.get("postcards_due", []) is Array else []
	bus_last_day = int(data.get("bus_last_day", -1))
	famous_visits = data.get("famous_visits", []) if data.get("famous_visits", []) is Array else []
	cooking_class = data.get("cooking_class", {}) if data.get("cooking_class", {}) is Dictionary else {}
	apprentice = data.get("apprentice", {}) if data.get("apprentice", {}) is Dictionary else {}
	cafe = data.get("cafe", {}) if data.get("cafe", {}) is Dictionary else {}
	tv_show = data.get("tv_show", {}) if data.get("tv_show", {}) is Dictionary else {}
	makeover = String(data.get("makeover", ""))
	garden = data.get("garden", []) if data.get("garden", []) is Array else []
	if data.get("day_cycle") is Dictionary:
		DayCycle.apply_save_data(data["day_cycle"])
	elif data.has("phase"):  # Saves from before version 6: one number for the phase.
		DayCycle.apply_old_phase(int(data["phase"]))
	else:  # Saves from before one-day-a-day had shifts instead: that day starts over.
		date = ""
	phase_done.assign(data.get("phase_done", []).map(func(i): return int(i)))
	menu_written_meal = int(data.get("menu_written_meal", DayCycle.meal if not phase_done.is_empty() else -1))
	var saved_plan = data.get("day_plan", {})
	if saved_plan is Dictionary and saved_plan.get("phases") is Array:
		day_plan = { "date": saved_plan.get("date", ""), "phases": saved_plan["phases"] }
	services_today.assign(data.get("services_today", []))
	chef_actions_today = data.get("chef_actions_today", {})
	facts_seen = data.get("facts_seen", {}) if data.get("facts_seen", {}) is Dictionary else {}
	# Ignore upgrades that were removed from data/upgrades.json.
	upgrades.assign(data.get("upgrades", []).filter(func(id): return GameData.upgrades.any(func(u): return u["id"] == id)))
	upgrades_changed.emit()
	unlocks.assign(data.get("unlocks", []).map(func(id): return "walters_storm_soup" if id == "storm_soup" else id))  # Its old id.
	stars = clampi(int(data.get("stars", 1)), 1, Rating.MAX_STARS)
	service_history = data.get("service_history", []) if data.get("service_history", []) is Array else []
	critic_last_day = int(data.get("critic_last_day", 0))
	star_earned = bool(data.get("star_earned", false))
	star_awarded_on = String(data.get("star_awarded_on", ""))
	decor_stored = {}
	var saved_decor = data.get("decor_stored", {})
	if saved_decor is Dictionary:
		for id in saved_decor:
			decor_stored[id] = int(saved_decor[id])
	decor_placed = data.get("decor_placed", []).filter(func(p): return p is Dictionary and p.has("id")) if data.get("decor_placed", []) is Array else []
	Decor.settle_on_grid()
	delivery_asked = bool(data.get("delivery_asked", false))
	townsfolk = data.get("townsfolk", {}) if data.get("townsfolk", {}) is Dictionary else {}
	phone_unlocked = bool(data.get("phone_unlocked", false))  # Saves from before the phone had to be unlocked start without it.
	night_calls_total = int(data.get("night_calls_total", 0))
	guided = data.get("guided", [])
	guide_old_save = not data.has("guided") and day_number > 1
	evening_learned = data.get("evening_learned", {}) if data.get("evening_learned", {}) is Dictionary else {}
	evening_old_save = not data.has("evening_learned") and day_number > 1
	night_calls_used = int(data.get("night_calls_used", 0))
	birthdays = data.get("birthdays", {}) if data.get("birthdays", {}) is Dictionary else {}
	hemisphere = "south" if data.get("hemisphere", "north") == "south" else "north"
	pantry = {}
	var saved_pantry = data.get("pantry", {})
	if saved_pantry is Dictionary:
		for item in saved_pantry:
			if int(saved_pantry[item]) > 0:
				pantry[item] = int(saved_pantry[item])
	fish_log = data.get("fish_log", {}) if data.get("fish_log", {}) is Dictionary else {}
	for entry in fish_log.values():
		entry["caught"] = int(entry.get("caught", 0))
		entry["biggest_cm"] = int(entry.get("biggest_cm", 0))
		for account_id in entry.get("by", {}):
			entry["by"][account_id] = int(entry["by"][account_id])
	car_trips = int(data.get("car_trips", 0))
	cheddar_left_on = String(data.get("cheddar_left_on", ""))
	hidden_secret = data.get("hidden_secret", {}) if data.get("hidden_secret", {}) is Dictionary else {}
	house_day = data.get("house_day", {}) if data.get("house_day", {}) is Dictionary else {}
	staff_days = data.get("staff_days", {}) if data.get("staff_days", {}) is Dictionary else {}
	var gift_points: Dictionary = house_day.get("gift_points", {}) if house_day.get("gift_points", {}) is Dictionary else {}
	for regular_id in gift_points:
		gift_points[regular_id] = int(gift_points[regular_id])
	house_day["gift_points"] = gift_points
	forage_log = data.get("forage_log", {}) if data.get("forage_log", {}) is Dictionary else {}
	sets_done = data.get("sets_done", []) if data.get("sets_done", []) is Array else []
	radio_station = String(data.get("radio_station", ""))
	decor_sets_done = data.get("decor_sets_done", []) if data.get("decor_sets_done", []) is Array else []
	for entry in forage_log.values():
		entry["found"] = int(entry.get("found", 0))
		for account_id in entry.get("by", {}):
			entry["by"][account_id] = int(entry["by"][account_id])
	forage_today = data.get("forage_today", {}) if data.get("forage_today", {}) is Dictionary else {}
	forage_today["picked"] = forage_today.get("picked", []).map(func(i): return int(i))
	forage_today["salt"] = int(forage_today.get("salt", 0))
	# Old saves had voicemails: townsfolk orders among them become app orders
	# (regulars just call again another day).
	var saved_orders: Array = data.get("app_orders", data.get("voicemails", []))
	app_orders = saved_orders.filter(func(v): return v is Dictionary and v.get("kind", "") == "townsfolk" and v.has("id"))
	app_orders.resize(mini(app_orders.size(), int(GameData.phone_settings.get("max_app_orders", 3))))
	var legacy_account_id := _account_from_old_save(data)
	var saved_regulars: Dictionary = data.get("regulars", {})
	for id in saved_regulars:
		if not regulars.has(id):
			continue
		for field in GameData.memory_fields(id):
			if saved_regulars[id].has(field):
				regulars[id][field] = saved_regulars[id][field]
		# Saves from before introductions: anyone who'd visited has told you their name.
		if not saved_regulars[id].has("introduced"):
			regulars[id]["introduced"] = int(regulars[id]["times_visited"]) > 0
		# Old saves only knew one chef: "knows_player_name" meant that chef.
		if saved_regulars[id].get("knows_player_name", false) and not legacy_account_id.is_empty():
			if not legacy_account_id in regulars[id]["known_players"]:
				regulars[id]["known_players"].append(legacy_account_id)
		_whole_number_counters(regulars[id])
	# Friends from the start stay friends, even in a save from before they were.
	for id in regulars:
		for friend_id in GameData.characters.get(id, {}).get("memory", {}).get("friends", []):
			Gossip.befriend(id, friend_id)
	money_changed.emit(money)


# Saves from before accounts had one "player_name". Turn it into an account
# (once) so regulars who knew that name still do. Returns its id, or "".
func _account_from_old_save(data: Dictionary) -> String:
	if not data.get("has_chosen_name", false):
		return ""
	var old_name: String = data.get("player_name", "")
	if old_name.is_empty():
		return ""
	var account := Accounts.find_by_name(old_name)
	if account.is_empty():
		account = Accounts.create(old_name)
	return account["id"]


# JSON stores every number as a float; keep a regular's counters whole (the
# number fields, except last_service_quality, plus the counts in served_by and
# visits_by_stage).
func _whole_number_counters(record: Dictionary) -> void:
	for field in GameData.memory_fields(record["id"]):
		if record[field] is float and field != "last_service_quality":
			record[field] = int(record[field])
	for counts in [record["served_by"], record["visits_by_stage"]]:
		for key in counts:
			counts[key] = int(counts[key])
